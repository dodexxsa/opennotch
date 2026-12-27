import SwiftUI

/// Testing: `opennotch --lock compact|big|lyrics --snapshot out.png` draws the lock panels with sample data into a PNG and quits.
@MainActor enum LockPreview {
    private static var window: NSWindow?
    private(set) static var active = false
    static func runIfAsked() -> Bool {
        let a = CommandLine.arguments
        guard a.contains("--snapshot"), let i = a.firstIndex(of: "--lock"), i + 1 < a.count, let mode = LockMode(rawValue: a[i + 1]) else { return false }
        active = true
        NSApp.windows.forEach { $0.orderOut(nil) }
        let m = AppModel(), ui = LockUI(), size = NSScreen.screens.first?.frame.size ?? .init(width: 1637, height: 1024)
        ui.mode = mode
        m.spotify.track = .init(id: "sample", title: "Paper Lanterns", artist: "Sola Vey", album: "", duration: 221, artworkURL: nil)
        m.spotify.isPlaying = true
        m.spotify.artwork = NSImage(size: .init(width: 300, height: 300), flipped: false) {
            NSGradient(colors: [.systemOrange, .systemPurple, .black])?.draw(in: $0, angle: 80); return true }
        m.weather.now = .init(temp: 18, high: 19, low: 11, summary: "Partly cloudy", symbol: "cloud.sun.fill", place: nil,
            hours: (1...6).map { HourWeather(hour: Date.now.addingTimeInterval(Double($0) * 3600), temp: 18 - $0, symbol: "cloud.sun.fill") }, rain: nil)
        m.lyrics.lines = ["First sample line", "Second sample line", "The line being sung", "A line still to come", "Another one after it", "And the last one"]
            .enumerated().map { LyricLine(id: $0.offset, time: Double($0.offset) * 4, text: $0.element) }
        m.lyrics.state = .synced
        let host = NSHostingView(rootView: LockStage(screen: size)
            .environmentObject(ui).inject(m))
        let w = LockPanel(contentRect: .init(origin: .init(x: -20000, y: -20000), size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.isOpaque = false; w.backgroundColor = .clear; w.appearance = NSAppearance(named: .darkAqua)
        w.contentView = host; window = w; w.orderFrontRegardless() // far outside every display
        Snapshot.runIfAsked { host }
        return true
    }
}
