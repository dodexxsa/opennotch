import AppKit

/// Testing: `--snapshot out.png` draws one of opennotch's own views into a PNG and quits. Glass is approximated by a flat dark colour.
@MainActor enum Snapshot {
    static let asked = CommandLine.arguments.contains("--snapshot") || CommandLine.arguments.contains("--snapshot-look")
    static func runIfAsked(_ view: @escaping () -> NSView?) {
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: "--snapshot"), i + 1 < a.count else { return }
        let wait = a.firstIndex(of: "--wait").flatMap { $0 + 1 < a.count ? Double(a[$0 + 1]) : nil } ?? 2
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
            guard let v = view(), let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { exit(2) }
            v.cacheDisplay(in: v.bounds, to: rep)
            let img = NSImage(size: v.bounds.size, flipped: false) { r in
                NSColor(red: 0.07, green: 0.09, blue: 0.2, alpha: 1).setFill(); r.fill(); rep.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil); return true }
            guard let t = img.tiffRepresentation, let b = NSBitmapImageRep(data: t), let d = b.representation(using: .png, properties: [:]) else { exit(3) }
            do { try d.write(to: URL(fileURLWithPath: a[i + 1])) } catch { exit(4) }
            exit(0)
        }
    }
}
