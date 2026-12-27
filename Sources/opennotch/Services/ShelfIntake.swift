import AppKit
import UniformTypeIdentifiers

/// Reads what a drag carries: files, promised files, or images, links and text from a browser.
enum ShelfIntake {
    typealias PType = NSPasteboard.PasteboardType
    /// Marks drags that started on the shelf, so they do not open the drop panel.
    static let own = PType("app.opennotch.shelf-item")
    private static let promises = NSFilePromiseReceiver.readableDraggedTypes.map { PType($0) }
    private static let images: [(PType, String)] = [(.init("com.compuserve.gif"), "gif"), (.init("public.jpeg"), "jpg"), (.png, "png"), (.init("org.webmproject.webp"), "webp"), (.init("public.heic"), "heic"), (.tiff, "tiff")]
    static let accepted: [PType] = [.fileURL, .URL, .string] + promises + images.map(\.0)
    private static let browsers = ["com.apple.Safari", "com.google.Chrome", "org.chromium.", "company.thebrowser.", "org.mozilla.", "com.microsoft.edgemac", "com.brave.Browser", "com.operasoftware.", "com.vivaldi.", "com.duckduckgo.", "ai.perplexity.", "com.kagi.", "app.zen-browser."]

    /// Decides from the type names alone; the contents are not touched until something is dropped on opennotch.
    static func isWorthCatching(_ types: [PType], from app: String?) -> Bool {
        let t = Set(types)
        if t.contains(own) { return false }
        if t.contains(.fileURL) || t.contains(.URL) || !t.isDisjoint(with: promises) || !t.isDisjoint(with: images.map(\.0)) { return true }
        // Moving a sentence around inside a document is an ordinary drag; text counts only when it comes from a browser.
        return t.contains(.string) && browsers.contains { app?.hasPrefix($0) == true }
    }
    static func canRead(_ pb: NSPasteboard) -> Bool { let t = Set(pb.types ?? []); return !t.contains(own) && !t.isDisjoint(with: accepted) }

    static func files(_ pb: NSPasteboard) -> [URL] {
        (pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []).map { ($0 as NSURL).filePathURL ?? $0 }
    }
    static func promised(_ pb: NSPasteboard) -> [NSFilePromiseReceiver] { pb.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] ?? [] }

    /// Something without a file behind it, turned into one.
    static func loose(_ pb: NSPasteboard) -> (name: String, data: Data)? {
        let text = pb.string(forType: .string), link = pb.string(forType: .URL).flatMap { URL(string: $0) } ?? text.flatMap(webLink)
        if text == nil || text.flatMap(webLink) != nil || pb.string(forType: .URL) != nil {
            for (type, ext) in images {
                guard var data = pb.data(forType: type), !data.isEmpty else { continue }
                var ext = ext
                if type == .tiff, let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]) { data = png; ext = "png" }
                let base = (link?.lastPathComponent as NSString?)?.deletingPathExtension ?? ""
                return ((base.isEmpty || base == "/" ? "Image" : base) + "." + ext, data)
            }
        }
        if let link, !link.isFileURL, let d = try? PropertyListSerialization.data(fromPropertyList: ["URL": link.absoluteString], format: .xml, options: 0) {
            let title = pb.string(forType: .init("public.url-name")).flatMap { $0.isEmpty ? nil : $0 } ?? link.host() ?? "Link"
            return (title.replacingOccurrences(of: ".", with: " ") + ".webloc", d)
        }
        if let text, let d = text.data(using: .utf8), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let words = text.split(whereSeparator: \.isWhitespace).prefix(6).joined(separator: " ")
            return (words.replacingOccurrences(of: ".", with: "").prefix(50) + ".txt", d)
        }
        return nil
    }
    private static func webLink(_ s: String) -> URL? {
        guard !s.contains(where: \.isWhitespace), let u = URL(string: s), let scheme = u.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        return u
    }
}

/// Writes a shelf file to a drag exactly as Finder would, plus opennotch's own mark.
final class ShelfWriter: NSObject, NSPasteboardWriting {
    let url: NSURL
    init(_ u: URL) { url = u as NSURL }
    func writableTypes(for pb: NSPasteboard) -> [NSPasteboard.PasteboardType] { url.writableTypes(for: pb) + [ShelfIntake.own] }
    func writingOptions(forType t: NSPasteboard.PasteboardType, pasteboard pb: NSPasteboard) -> NSPasteboard.WritingOptions { t == ShelfIntake.own ? [] : url.writingOptions(forType: t, pasteboard: pb) }
    func pasteboardPropertyList(forType t: NSPasteboard.PasteboardType) -> Any? { t == ShelfIntake.own ? "1" : url.pasteboardPropertyList(forType: t) }
}
