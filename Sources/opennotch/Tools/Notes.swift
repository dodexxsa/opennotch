import SwiftUI

struct Note: Codable, Equatable, Identifiable { var id = UUID(), text = "", date = Date.now
    var title: String { text.split(whereSeparator: \.isNewline).first.map { String($0.prefix(60)) } ?? T("New note") } }

@MainActor final class Notes: ObservableObject {
    @Published var notes: [Note] = []
    @Published var chosen: UUID?
    @Published private(set) var deleted: (note: Note, at: Int)?
    private let file: URL
    private var pending: DispatchWorkItem?
    init(folder: URL = Prefs.folder) { file = folder.appending(path: "Notes.json"); notes = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([Note].self, from: $0) } ?? []; chosen = notes.first?.id }
    var text: String {
        get { notes.first { $0.id == chosen }?.text ?? "" }
        set {
            if let i = notes.firstIndex(where: { $0.id == chosen }) { guard notes[i].text != newValue else { return }; notes[i].text = newValue; notes[i].date = .now }
            else if !newValue.isEmpty { let n = Note(text: newValue); notes.insert(n, at: 0); chosen = n.id }
            save()
        }
    }
    func add() { if let e = notes.first(where: { $0.text.isEmpty }) { chosen = e.id; return }; let n = Note(); notes.insert(n, at: 0); chosen = n.id }
    func delete(_ id: UUID) { guard let i = notes.firstIndex(where: { $0.id == id }) else { return }; let n = notes.remove(at: i); deleted = n.text.isEmpty ? nil : (n, i); if chosen == id { chosen = notes.first?.id }; save() }
    func undo() { guard let d = deleted else { return }; notes.insert(d.note, at: min(d.at, notes.count)); chosen = d.note.id; deleted = nil; save() }
    private func save() { pending?.cancel(); let w = DispatchWorkItem { [weak self] in self?.saveNow() }; pending = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: w) }
    func saveNow() {
        do { try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true); try JSONEncoder().encode(notes.filter { !$0.text.isEmpty }).write(to: file, options: [.atomic]) } catch { NSLog("opennotch: notes not saved: \(error)") }
    }

    // MARK: Obsidian

    static func vaults() -> [URL] {
        let f = URL.applicationSupportDirectory.appending(path: "obsidian/obsidian.json")
        guard let d = try? Data(contentsOf: f), let v = (try? JSONSerialization.jsonObject(with: d) as? [String: Any])?["vaults"] as? [String: [String: Any]] else { return [] }
        return v.values.sorted { ($0["ts"] as? Double ?? 0) > ($1["ts"] as? Double ?? 0) }.compactMap { $0["path"] as? String }.filter { FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }
    /// A new Markdown file in the vault; an existing one is never touched.
    @discardableResult static func send(_ n: Note, to vault: URL) throws -> URL {
        let folder = vault.appending(path: "opennotch"); try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = String(n.title.components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|#^[]")).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " .")).prefix(60)), base = name.isEmpty ? "Note" : name
        var u = folder.appending(path: base + ".md"), k = 2
        while FileManager.default.fileExists(atPath: u.path) { if (try? String(contentsOf: u, encoding: .utf8)) == n.text { return u }; u = folder.appending(path: "\(base) \(k).md"); k += 1 }
        try n.text.write(to: u, atomically: true, encoding: .utf8); return u
    }
}
