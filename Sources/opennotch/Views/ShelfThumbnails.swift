import AppKit
import QuickLookThumbnailing

/// Small previews, made once per version of a file; the Finder icon when there is no preview.
@MainActor final class ShelfThumbnails {
    static let shared = ShelfThumbnails()
    private let cache: NSCache<NSString, NSImage> = { let c = NSCache<NSString, NSImage>(); c.countLimit = 80; return c }()
    private func key(_ u: URL) -> NSString {
        let d = (try? FileManager.default.attributesOfItem(atPath: u.path)[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return "\(u.path)|\(d)" as NSString
    }
    func ready(_ u: URL) -> NSImage? { cache.object(forKey: key(u)) }
    func load(_ u: URL) async -> NSImage {
        let k = key(u)
        if let hit = cache.object(forKey: k) { return hit }
        let r = QLThumbnailGenerator.Request(fileAt: u, size: .init(width: 72, height: 64), scale: 2, representationTypes: .thumbnail)
        r.iconMode = true
        let made = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: r).nsImage
        let image = made ?? NSWorkspace.shared.icon(forFile: u.path)
        cache.setObject(image, forKey: k); return image
    }
}
