import SwiftUI

/// Everything that can stand on the lock screen. macOS draws its own clock, picture and password field; those cannot be changed.
enum LockKind: String, Codable, CaseIterable, Identifiable { case player, weather, clock, event, timer, battery, todos, claude, downloads, note, pet
    var id: String { rawValue }
    var label: String { switch self { case .player: "Player"; case .weather: "Weather"; case .clock: "Clock"; case .event: "Next event"; case .timer: "Timer and focus"; case .battery: "Battery"; case .todos: "To-dos"; case .claude: "Claude"; case .downloads: "Downloads"; case .note: "A line of your own"; case .pet: "Notchi" } }
    var icon: String { switch self { case .player: "music.note"; case .weather: "cloud.sun.fill"; case .clock: "clock.fill"; case .event: "calendar"; case .timer: "timer"; case .battery: "battery.75percent"; case .todos: "checklist"; case .claude: "asterisk"; case .downloads: "arrow.down.circle.fill"; case .note: "text.quote"; case .pet: "face.smiling.inverse" } }
    /// Size before the piece's own scale.
    var size: CGSize { switch self { case .player: .init(width: 440, height: 116); case .weather: .init(width: 440, height: 96); case .clock: .init(width: 300, height: 116); case .event: .init(width: 320, height: 74); case .timer: .init(width: 230, height: 70); case .battery: .init(width: 150, height: 58); case .todos: .init(width: 290, height: 156); case .claude: .init(width: 300, height: 74); case .downloads: .init(width: 300, height: 74); case .note: .init(width: 340, height: 70); case .pet: .init(width: 150, height: 130) } }
}
struct LockPiece: Codable, Equatable, Identifiable {
    var kind: LockKind, on = false
    /// The middle of the piece, as a part of the screen from the top left.
    var x = 0.5, y = 0.5, scale = 1.0
    /// Empty means the look's own colour. `plain` draws no panel behind it.
    var text = "", back = "", plain = false
    var id: String { kind.rawValue }
}
struct LockStyle: Codable, Equatable {
    var pieces = LockStyle.usual, ownLook = false, look = Look(), corners = 1.0, start = "compact", lyrics = 1.0, pill = false, names = false, note = "", notch = true
    static let usual: [LockPiece] = [.init(kind: .player, on: true, y: 0.766), .init(kind: .weather, on: true, y: 0.303), .init(kind: .clock, x: 0.13, y: 0.13), .init(kind: .event, x: 0.13, y: 0.3), .init(kind: .timer, x: 0.87, y: 0.12), .init(kind: .battery, x: 0.92, y: 0.79),
        .init(kind: .todos, x: 0.13, y: 0.47), .init(kind: .claude, x: 0.87, y: 0.24), .init(kind: .downloads, x: 0.87, y: 0.34), .init(kind: .note, y: 0.42), .init(kind: .pet, x: 0.08, y: 0.76, plain: true)]
    func piece(_ k: LockKind) -> LockPiece { pieces.first { $0.kind == k } ?? Self.usual.first { $0.kind == k } ?? .init(kind: k) }
    mutating func change(_ k: LockKind, _ f: (inout LockPiece) -> Void) { var p = piece(k); f(&p); if let i = pieces.firstIndex(where: { $0.kind == k }) { pieces[i] = p } else { pieces.append(p) } }
    var startMode: LockMode { LockMode(rawValue: start) ?? .compact }

    /// Where a piece is, in points from the screen's top left. Nothing covers the password field.
    func rect(_ k: LockKind, _ mode: LockMode, _ screen: CGSize) -> CGRect {
        let p = piece(k), s = p.scale
        func at(_ w: CGFloat, _ h: CGFloat, _ cx: CGFloat, _ cy: CGFloat) -> CGRect {
            let w = min(w, screen.width - 16), floor = screen.height - LockLayout.bottomFree - LockLayout.margin
            return .init(x: min(max(8, cx - w / 2), max(8, screen.width - w - 8)).rounded(), y: min(max(8, cy - h / 2), max(8, floor - h)).rounded(), width: w, height: h) }
        let cx = p.x * screen.width, cy = p.y * screen.height
        switch k {
        case .player where mode != .compact:
            let l = Self.layout(screen, mode, s).player; return at(l.width * s, l.height * s, cx, l.midY * s)
        case .weather where mode != .compact || pill:
            var r = at(250 * s, 48 * s, cx, cy); let b = rect(.player, mode, screen)
            if mode != .compact, piece(.player).on, r.intersects(b.insetBy(dx: -8, dy: -8)) { r.origin.y = max(8, b.minY - r.height - 12) }; return r
        default: return at(k.size.width * s, k.size.height * s, cx, cy) }
    }
    /// The player's inside, laid out as if the screen were smaller or larger, so a scaled player still fits.
    static func layout(_ screen: CGSize, _ mode: LockMode, _ s: CGFloat) -> LockLayout { .init(screen: .init(width: screen.width / s, height: screen.height / s), mode: mode, free: LockLayout.bottomFree / s) }
    /// The big player pushes aside whatever it would cover.
    func hidden(_ k: LockKind, _ mode: LockMode, _ screen: CGSize) -> Bool { mode != .compact && k != .player && k != .weather && piece(.player).on && rect(k, mode, screen).intersects(rect(.player, mode, screen)) }
}

@MainActor extension LockKind {
    /// Whether there is something to show at the moment.
    func ready(_ m: AppModel) -> Bool { switch self {
        case .player: m.spotify.track != nil; case .weather: m.weather.now != nil; case .clock, .pet: true; case .event: LockEvent.next(m.calendar) != nil; case .timer: m.timer.state != .idle; case .battery: m.power.now != nil
        case .todos: !m.todos.items.isEmpty; case .claude: m.claude.active != nil; case .downloads: m.downloads.top != nil; case .note: !Prefs.shared.c.lock.note.isEmpty } }
}

extension View {
    @ViewBuilder func lockPanel(_ p: LockPiece, _ style: LockStyle, _ base: Look, radius: CGFloat) -> some View {
        let s = RoundedRectangle(cornerRadius: radius * style.corners, style: .continuous)
        if p.plain { self } else { clipShape(s).notchGlass(s, tint: base.fill == .glass ? min(1, base.opacity * 0.9) : nil, look: { var l = base; if !p.back.isEmpty { l.one = p.back; l.two = p.back }; return l }()) }
    }
}
/// One piece in full-screen coordinates. Its window shows only the part around it.
struct LockPieceView: View {
    var kind: LockKind, screen: CGSize
    @EnvironmentObject var ui: LockUI
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        let st = prefs.c.lock, p = st.piece(kind), base = st.ownLook ? st.look : prefs.mode.look, r = st.rect(kind, ui.mode, screen), s = p.scale
        Group {
            switch kind {
            case .player: LockPlayer(layout: LockStyle.layout(screen, ui.mode, s), corners: st.corners, lyricSize: st.lyrics)
            case .weather: LockWeather(small: ui.mode != .compact || st.pill)
            default: LockSmall(kind: kind, style: st).frame(width: kind.size.width, height: kind.size.height)
            }
        }
        .frame(width: r.width / s, height: r.height / s).lockPanel(p, st, base, radius: kind == .player ? (ui.mode == .compact ? 32 : 46) : kind == .weather && r.height / s < 60 ? 24 : 26)
        .foregroundStyle(Color(hex: p.text.isEmpty ? base.text : p.text)).fontDesign(base.font.design).environment(\.colorScheme, base.isLight && !p.plain ? .light : .dark)
        .scaleEffect(s, anchor: .topLeading).frame(width: r.width, height: r.height, alignment: .topLeading)
        .opacity(st.hidden(kind, ui.mode, screen) ? 0 : 1)
        .offset(x: r.minX, y: r.minY).frame(width: screen.width, height: screen.height, alignment: .topLeading)
    }
}
private struct LockWeather: View {
    var small: Bool
    var body: some View { ZStack { WeatherStrip().opacity(small ? 0 : 1).scaleEffect(small ? 0.7 : 1); WeatherPill().opacity(small ? 1 : 0).scaleEffect(small ? 1 : 1.3) } }
}
@MainActor enum LockEvent { static func next(_ c: CalendarService) -> CalEvent? { c.soon ?? c.today.filter { !$0.allDay && $0.end > .now }.min { $0.start < $1.start } } }
/// The simple pieces. In the editor they show an example while they have nothing real.
private struct LockSmall: View {
    var kind: LockKind, style: LockStyle
    @EnvironmentObject var calendar: CalendarService
    @EnvironmentObject var timer: TimerService
    @EnvironmentObject var focus: FocusService
    @EnvironmentObject var power: PowerService
    @EnvironmentObject var todos: Todos
    @EnvironmentObject var claude: ClaudeService
    @EnvironmentObject var downloads: Downloads
    var body: some View {
        switch kind {
        case .player, .weather: EmptyView()
        case .clock: TimelineView(.everyMinute) { t in VStack(spacing: 0) { Text(t.date, format: .dateTime.hour().minute()).font(.system(size: 62, weight: .light)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6); Text(t.date, format: .dateTime.weekday(.wide).day().month(.wide)).font(.system(size: 15, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7) }.padding(.horizontal, 16) }
        case .event: let e = LockEvent.next(calendar)
            row(Circle().fill(e?.color ?? .blue).frame(width: 11, height: 11), style.names ? e?.title ?? T("Next event") : T("Next event"), e.map { PlannerFormat.range($0) } ?? PlannerFormat.time(.now))
        case .timer: HStack(spacing: 14) { ProgressRing(value: timer.total > 0 ? timer.remaining / timer.total : 1, tint: Color(red: 1, green: 0.71, blue: 0.18), size: 34, line: 4); VStack(alignment: .leading, spacing: 0) { Text(timer.text).font(.system(size: 26, weight: .medium)).monospacedDigit(); if focus.phase != .off { Text(T(focus.phase.label)).font(.system(size: 12)).opacity(0.75) } } }
        case .battery: let p = power.now; HStack(spacing: 10) { Image(systemName: p?.plugged == true ? "bolt.fill" : PowerService.symbol(p?.percent ?? 80)).font(.system(size: 18)); Text("\(p?.percent ?? 80)%").font(.system(size: 20, weight: .semibold)).monospacedDigit() }
        case .todos: VStack(alignment: .leading, spacing: 9) { HStack { Text(T("To-dos")).fontWeight(.semibold); Spacer(); Text("\(todos.items.count)").opacity(0.75) }.font(.system(size: 15))
            if style.names { ForEach(todos.items.prefix(3)) { t in HStack(spacing: 9) { Image(systemName: "circle").opacity(0.7); Text(t.title).lineLimit(1) } } } else { Text(T("Names are hidden")).opacity(0.75) }; Spacer(minLength: 0) }.font(.system(size: 14)).padding(18)
        case .claude: let s = claude.active
            row(Group { if let p = claude.progress { ProgressRing(value: Double(p.done) / Double(max(1, p.of)), tint: Color(hex: "#FF9D7A"), size: 28, line: 4) } else { ClaudeMark().fill(Color(hex: "#FF9D7A")).frame(width: 26, height: 26) } }, T(s == nil ? "Claude" : "Claude is working"), style.names ? s?.name ?? "" : claude.progress.map { T("%@ of %@", "\($0.done)", "\($0.of)") } ?? "")
        case .downloads: let d = downloads.top
            row(ProgressRing(value: d?.fraction ?? 0.4, tint: Color(hex: "#74B8FF"), size: 30, line: 4), style.names ? d?.name ?? T("Downloads") : T("Downloads"), d?.fraction.map { "\(Int($0 * 100))%" } ?? "")
        case .note: Text(style.note.isEmpty ? T("A line of your own") : style.note).font(.system(size: 19, weight: .medium)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.6).padding(.horizontal, 18)
        case .pet: Notchi(size: 92, live: true)
        }
    }
    private func row<I: View>(_ icon: I, _ title: String, _ detail: String) -> some View { HStack(spacing: 14) { icon; VStack(alignment: .leading, spacing: 2) { Text(title).font(.system(size: 15, weight: .semibold)); if !detail.isEmpty { Text(detail).font(.system(size: 13)).monospacedDigit().opacity(0.78) } }.lineLimit(1); Spacer(minLength: 0) }.padding(.horizontal, 20) }
}

/// All pieces together on a stand-in for the lock screen: the editor, the full-screen preview and the test pictures use it.
struct LockStage: View {
    var screen: CGSize
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(red: 0.16, green: 0.24, blue: 0.5), Color(red: 0.5, green: 0.36, blue: 0.62), Color(red: 0.86, green: 0.55, blue: 0.5)], startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(spacing: 2) { Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide)).font(.system(size: 24, weight: .semibold)); Text(Date.now, format: .dateTime.hour().minute()).font(.system(size: 104, weight: .semibold)) }.foregroundStyle(.white.opacity(0.55)).frame(width: screen.width).offset(y: screen.height * 0.075)
            VStack(spacing: 10) { Image(systemName: "person.crop.circle.fill").font(.system(size: 48)); Capsule().fill(.white.opacity(0.25)).frame(width: 170, height: 28) }.foregroundStyle(.white.opacity(0.55)).frame(width: screen.width).offset(y: screen.height - 132)
            ForEach(LockKind.allCases) { k in if prefs.c.lock.piece(k).on { LockPieceView(kind: k, screen: screen) } }
        }.frame(width: screen.width, height: screen.height).clipped()
    }
}
/// The whole lock screen on the real screen, without locking the Mac. A click, any key or half a minute ends it.
@MainActor enum LockShow {
    private static var window: NSWindow?, monitor: Any?, others: Any?, limit: DispatchWorkItem?
    static func show() {
        guard window == nil else { return }
        let s = AppModel.shared.screen, ui = LockUI(); ui.mode = Prefs.shared.c.lock.startMode
        let w = NotchPanel(frame: s.frame); w.level = .screenSaver; w.ignoresMouseEvents = false
        w.contentView = NSHostingView(rootView: LockStage(screen: s.frame.size).allowsHitTesting(false).overlay(alignment: .bottom) { Text(T("Click anywhere to go back")).foregroundStyle(.white).padding(10) }.environmentObject(ui).inject(.shared))
        w.makeKeyAndOrderFront(nil); window = w
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]) { _ in close(); return nil }
        others = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { _ in MainActor.assumeIsolated { close() } } // in case another app is in front
        let l = DispatchWorkItem { close() }; limit = l; DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: l)
    }
    static func close() { limit?.cancel(); limit = nil; for m in [monitor, others] { if let m { NSEvent.removeMonitor(m) } }; monitor = nil; others = nil; window?.close(); window = nil }
}
