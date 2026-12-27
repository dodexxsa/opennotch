import SwiftUI

enum Page: String, CaseIterable, Codable, Identifiable { case home, music, timer, calendar, shelf, clipboard, claude, todos, notes, tools, launcher, switches, convert, downloads, stats, mirror, pet
    var id: String { rawValue }
    var icon: String { switch self { case .home: "house"; case .music: "music.note"; case .timer: "timer"; case .calendar: "calendar"; case .shelf: "tray"; case .clipboard: "doc.on.clipboard"; case .claude: "asterisk"
        case .todos: "checklist"; case .notes: "note.text"; case .tools: "plus.forwardslash.minus"; case .launcher: "square.grid.2x2"; case .switches: "switch.2"; case .convert: "arrow.triangle.2.circlepath"; case .downloads: "arrow.down.circle"; case .stats: "gauge.with.dots.needle.50percent"; case .mirror: "web.camera"; case .pet: "face.smiling" } }
    var label: String { switch self { case .home: "Home"; case .music: "Music"; case .timer: "Timer"; case .calendar: "Calendar"; case .shelf: "Files"; case .clipboard: "Clipboard"; case .claude: "Claude"
        case .todos: "To-dos"; case .notes: "Notes"; case .tools: "Tools"; case .launcher: "Apps"; case .switches: "Switches"; case .convert: "Converter"; case .downloads: "Downloads"; case .stats: "Mac stats"; case .mirror: "Mirror"; case .pet: "Notchi" } }
}
extension Page {
    /// Switching this feature off also takes the page away.
    var feature: Feature? { switch self { case .music: .music; case .calendar: .calendar; case .clipboard: .clipboard; case .claude: .claude; case .todos: .todos; case .downloads: .downloads; default: nil } }
}
enum NoticeAction: Equatable { case open(URL, String), reveal(URL, String) }
/// A short message the notch shows by itself: battery, a device, Claude.
struct Notice: Equatable {
    var event: Event
    var icon: String, tint: Color, title: String, detail: String = ""
    /// 0...1 draws the meter with a percentage.
    var level: Double?
    var page: Page?
    var action: NoticeAction?
    var seconds = 3.5
    /// Set when it does not follow the style of its event.
    var own: EventStyle?
    var chime = ""
}
enum HUDKind: Equatable { case volume, brightness, notice(Notice)
    var event: Event { switch self { case .volume: .volume; case .brightness: .brightness; case .notice(let n): n.event } } }
enum NotchMode: Equatable { case closed, open, hud(HUDKind), drop, snap }

/// What the notch is showing. Services change it only through the functions below.
@MainActor final class NotchState: ObservableObject {
    @Published private(set) var mode: NotchMode = .closed
    @Published var page: Page = .home { didSet { if showAll { showAll = false } } }
    /// The grid with the pages that have no button in the bar.
    @Published var showAll = false
    @Published var showLyrics = false
    /// The Mac's own camera notch on this screen, or zero.
    @Published var hardware = CGSize.zero
    /// True while a text field or a drag from the shelf needs the notch to stay open.
    @Published var holdOpen = false
    /// While the Mac is locked the notch stays closed and shows only music and the timer.
    @Published private(set) var locked = false
    func setLocked(_ on: Bool) {
        guard on != locked else { return }
        locked = on
        if on { holdOpen = false; waiting = waiting.filter { Self.keeps($0) }; hudTimer?.invalidate(); set(.closed) } else { showWaiting(after: 1.5) }
    }
    /// Messages worth showing late, after the Mac was locked or busy.
    private static func keeps(_ n: Notice) -> Bool { [.claudeDone, .claudeWaiting, .claudeLimit, .download, .progress, .meeting, .recording, .custom].contains(n.event) }
    private var hudTimer: Timer?
    static var spring: Animation? { switch Ink.look.motion { case .none: nil; case .calm: .smooth(duration: 0.5); case .normal: .spring(response: 0.38, dampingFraction: 0.74); case .bouncy: .spring(response: 0.42, dampingFraction: 0.58) } }

    /// Opened by a key or by the app itself: stays until the pointer has been inside, a click elsewhere, or Escape.
    var pinned = false
    func open(_ p: Page? = nil, hover: Bool = false) {
        guard !locked else { return }
        if mode != .open { pinned = !hover }
        if mode != .open, showAll { showAll = false }
        hudTimer?.invalidate(); if let p { page = p } else if !Prefs.shared.pages.contains(page) { page = Prefs.shared.pages[0] }
        set(.open)
    }
    func close() { guard !holdOpen else { return }; pinned = false; set(.closed); showWaiting() }
    private(set) var waiting: [Notice] = []
    /// Shows a message now, or as soon as the notch is free. None are lost: several wait in line.
    func show(_ n: Notice) {
        guard Prefs.shared.style(n).on else { return }
        if locked { if Self.keeps(n) { line(n) }; return }
        if case .hud(.notice(let now)) = mode, now != n { line(n); return }
        if mode == .open || mode == .drop || mode == .snap || holdOpen { line(n) } else { showHUD(.notice(n)) }
    }
    private func line(_ n: Notice) { waiting.removeAll { $0 == n || (!Self.keeps($0) && $0.event == n.event) }; waiting.append(n); if waiting.count > 12 { waiting.removeFirst() } }
    private func showWaiting(after s: Double = 0.5) {
        guard !waiting.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + s) { [weak self] in
            guard let self, self.mode == .closed, !self.locked, !self.waiting.isEmpty else { return }
            self.show(self.waiting.removeFirst())
        }
    }
    func showHUD(_ k: HUDKind, preview: Bool = false) {
        let s = Prefs.shared.style(of: k)
        guard !locked, !holdOpen, mode != .drop, mode != .snap, s.on || preview else { return }
        var time = 1.4; if case .notice(let n) = k { time = n.seconds; if case .hud(k) = mode {} else if s.sound { Chime.play(n.chime.isEmpty ? "Pop" : n.chime) } }
        // Changing the volume must not swallow a message that was still up.
        if case .hud(.notice(let up)) = mode, Self.keeps(up) { if case .notice = k {} else { waiting.insert(up, at: 0) } }
        if s.seconds > 0 { time = s.seconds }
        set(.hud(k)); hudTimer?.invalidate()
        hudTimer = Timer.scheduledTimer(withTimeInterval: time, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { if case .hud = self?.mode { self?.set(.closed); self?.showWaiting() } } }
    }
    /// A file drag began anywhere on screen (true) or ended without landing here (false).
    func fileDrag(_ active: Bool) {
        guard !locked else { return }
        if active { if mode != .open { set(.drop) } } else if mode == .drop { set(.closed); showWaiting() }
    }
    /// A window is being dragged near the notch, or was let go.
    func snapping(_ on: Bool) { guard !locked else { return }; if on { if mode != .open { set(.snap) } } else if mode == .snap { set(.closed); showWaiting() } }
    /// The drag ended in something other than the shelf.
    func endDrop() { if mode == .drop { set(.closed) } }
    private func set(_ m: NotchMode) { guard m != mode else { return }; withAnimation(Self.spring) { mode = m } }
}
