import Foundation

/// What is on disk: `Shelf.json` with one bookmark per file, and `Shelf/<id>/` for the copies opennotch made itself.
struct ShelfStore: Sendable {
    struct Entry: Codable, Sendable { var id: UUID, name: String, path: String, bookmark: Data?, owned: Bool }
    var root: URL
    /// Files in these places vanish by themselves, so they are copied instead of referenced.
    var temporary = ["/private/var/folders/", "/private/tmp/", "/private/var/tmp/"]
    /// Copies go to the Trash so a mistaken "Remove" can be undone.
    var useTrash = true

    static var standard: ShelfStore {
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--shelf-store"), i + 1 < a.count { return .init(root: URL(fileURLWithPath: a[i + 1], isDirectory: true), useTrash: false) }
        return .init(root: Prefs.folder)
    }
    var copies: URL { root.appending(path: "Shelf", directoryHint: .isDirectory) }
    private var list: URL { root.appending(path: "Shelf.json") }

    func load() -> [Entry] {
        guard let d = try? Data(contentsOf: list) else { return [] }
        do { return try JSONDecoder().decode([Entry].self, from: d) } catch {
            // Keep an unreadable list instead of overwriting it with an empty one.
            NSLog("opennotch: shelf list unreadable: \(error)")
            try? FileManager.default.moveItem(at: list, to: root.appending(path: "Shelf-unreadable-\(Int(Date().timeIntervalSince1970)).json")); return []
        }
    }
    func save(_ e: [Entry]) {
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try JSONEncoder().encode(e).write(to: list, options: .atomic)
        } catch { NSLog("opennotch: could not save the shelf: \(error)") }
    }

    func isTemporary(_ u: URL) -> Bool {
        // resolvingSymlinksInPath drops "/private", so compare the real path.
        let p = realpath(u.path, nil).map { c in defer { free(c) }; return String(cString: c) } ?? u.path
        return temporary.contains { p.hasPrefix($0) }
    }
    func newFolder(_ id: UUID) throws -> URL {
        let f = copies.appending(path: id.uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true); return f
    }
    /// Copies a vanishing file in (instant on the same disk), or takes over one opennotch just received.
    func adopt(_ u: URL, move: Bool = false) throws -> Entry {
        let id = UUID(), to = try newFolder(id).appending(path: u.lastPathComponent)
        if move { try FileManager.default.moveItem(at: u, to: to) } else { try FileManager.default.copyItem(at: u, to: to) }
        return entry(to, id: id, owned: true)
    }
    func write(_ d: Data, name: String) throws -> Entry {
        let id = UUID(), to = try newFolder(id).appending(path: Self.safeName(name))
        try d.write(to: to); return entry(to, id: id, owned: true)
    }
    func entry(_ u: URL, id: UUID = UUID(), owned: Bool = false) -> Entry {
        .init(id: id, name: Self.label(u), path: u.path, bookmark: try? u.bookmarkData(), owned: owned)
    }
    /// Deletes opennotch's own copy. A referenced original can never get here: the path is built from the id, not from the file.
    func discard(_ e: Entry) {
        guard e.owned else { return }
        let folder = copies.appending(path: e.id.uuidString, directoryHint: .isDirectory), fm = FileManager.default
        if useTrash { for f in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] { try? fm.trashItem(at: f, resultingItemURL: nil) } }
        try? fm.removeItem(at: folder)
    }
    /// Finds the file again after it was renamed or moved. Nil when it is gone, in the Trash, or on a disk that is not connected.
    func resolve(_ e: Entry) -> Entry? {
        var e = e, stale = false, url = URL(fileURLWithPath: e.path)
        if let b = e.bookmark, let u = try? URL(resolvingBookmarkData: b, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &stale) { url = u }
        guard FileManager.default.fileExists(atPath: url.path), !url.path.contains("/.Trash/"), !url.path.contains("/.Trashes/") else { return nil }
        if stale || e.path != url.path || e.bookmark == nil { e.path = url.path; e.name = Self.label(url); e.bookmark = (try? url.bookmarkData()) ?? e.bookmark }
        return e
    }
    /// The name Finder shows; saved links read better without ".webloc".
    private static func label(_ u: URL) -> String {
        let n = FileManager.default.displayName(atPath: u.path)
        return n.hasSuffix(".webloc") ? String(n.dropLast(7)) : n
    }
    static func safeName(_ s: String) -> String {
        let ext = (s as NSString).pathExtension, bad = CharacterSet(charactersIn: "/:\\").union(.newlines).union(.controlCharacters)
        var base = (ext.isEmpty ? s : (s as NSString).deletingPathExtension).components(separatedBy: bad).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        while base.hasPrefix(".") { base.removeFirst() }
        base = String(base.prefix(60)).trimmingCharacters(in: .whitespaces)
        return (base.isEmpty ? "Untitled" : base) + (ext.isEmpty ? "" : "." + ext)
    }
}
