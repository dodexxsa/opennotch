import SwiftUI

/// Size and shape before the look's scale is applied.
struct NotchLayout: Equatable {
    var width: CGFloat, height: CGFloat, flare: CGFloat = 14, radius: CGFloat = 30, open = true
    static let widest: CGFloat = 900
    /// The island floats a little below the edge. A real camera notch reaches the edge, so nothing floats there.
    @MainActor static func gap(_ hw: CGSize) -> CGFloat { Ink.look.form == .island && hw == .zero ? 7 : 0 }
    @MainActor static func form(_ hw: CGSize) -> NotchForm { Ink.look.form == .island && hw != .zero ? .flared : Ink.look.form }
    /// The person's size for one part, held back where it would no longer fit on the screen.
    @MainActor static func fit(_ key: String, _ base: CGSize = SnapLayout.size) -> CGFloat {
        let s = AppModel.shared.screen.frame.size, k = Ink.look.scale
        return max(0.5, min(Prefs.shared.mode.size(key), (s.width - 60) / k / max(1, base.width), (s.height * 0.86) / k / max(1, base.height)))
    }
    @MainActor static func popup(_ k: HUDKind) -> CGFloat { min(1.8, max(0.6, Prefs.shared.style(k.event).size)) }
    /// Content sizes include the flares, which do not grow.
    @MainActor private static func grown(_ s: CGSize, _ k: CGFloat) -> CGSize { .init(width: (s.width - 28) * k + 28, height: s.height * k) }
    /// The largest thing that can open, for the size of the window.
    @MainActor static func largest() -> CGSize {
        var all = Prefs.shared.pages.map { p in let s = size(p, lyrics: true); return open(s, "page.\(p.rawValue)") }
        all.append(open(MorePages.size, "tabs"))
        all += [grown(.init(width: 760, height: 176), fit("drop", .init(width: 760, height: 176))), grown(SnapLayout.size, fit("snap")), .init(width: 460 * 1.8, height: 140 * 1.8)]
        return .init(width: all.map(\.width).max() ?? widest, height: all.map(\.height).max() ?? 400)
    }
    @MainActor static func open(_ s: CGSize, _ key: String) -> CGSize { let k = fit(key, s), h = fit("tabs", .init(width: NotchHeader.width, height: 42)); return .init(width: max((s.width - 28) * k + 28, (NotchHeader.width - 28) * h + 28), height: 42 * h + (s.height - 42) * k) }
    @MainActor static func current(_ m: AppModel, mode: NotchMode? = nil, hardware: CGSize? = nil) -> NotchLayout {
        let hw = hardware ?? m.notch.hardware, r = Ink.look.radius, small = min(r, 26)
        var l: NotchLayout
        switch mode ?? m.notch.mode {
        case .drop: let b = CGSize(width: LocalSend.app == nil ? 600 : 760, height: 176), s = grown(b, fit("drop", b)); l = .init(width: s.width, height: s.height, radius: r)
        case .snap: let k = fit("snap"); l = .init(width: SnapLayout.size.width * k + 28, height: SnapLayout.size.height * k, radius: small)
        case .hud(let k): let s = grown(PopupSize.of(k, playing: m.spotify.isPlaying && !Prefs.shared.mode.hideNames), popup(k)); l = .init(width: s.width, height: s.height, flare: s.height < 50 ? 9 : 12, radius: small)
        case .open: let s = m.notch.showAll ? open(MorePages.size, "tabs") : open(size(m.notch.page, lyrics: m.notch.showLyrics), "page.\(m.notch.page.rawValue)"); l = .init(width: s.width, height: s.height, radius: r)
        case .closed:
            let c = ClosedContent.current(m), look = Ink.look, h = hw.height > 0 ? hw.height : look.closedHeight, k = ClosedView.shrink(h)
            let w = hw.width > 0 ? hw.width + 2 * max(c.left.width, c.right.width) * k + 40 : max(look.closedWidth > 0 ? look.closedWidth : 250 * k, (c.left.width + c.right.width) * k + 62)
            return .init(width: w, height: h, flare: 9, radius: min(r, 14), open: false)
        }
        if hw.height > 0 { l.height += hw.height; l.width = max(l.width, hw.width + 40) }
        return l
    }
    @MainActor static func size(_ p: Page, lyrics: Bool) -> CGSize {
        switch p {
        case .home: HomePage.size(Prefs.shared.mode.home)
        case .music: lyrics ? .init(width: 680, height: 308) : .init(width: 560, height: AppModel.shared.spotify.track == nil || AppModel.shared.spotify.buttons.isEmpty ? 232 : 256)
        case .timer: .init(width: 520, height: 246); case .calendar: .init(width: 760, height: 356); case .shelf: .init(width: 720, height: 212); case .clipboard: .init(width: 620, height: 370); case .claude: .init(width: 780, height: 400)
        case .todos: .init(width: 480, height: 310); case .notes: .init(width: 660, height: 330); case .tools: .init(width: 700, height: 338); case .launcher: .init(width: 640, height: 280); case .switches: .init(width: 740, height: 350)
        case .convert: .init(width: 640, height: 322); case .downloads: .init(width: 560, height: 290); case .stats: .init(width: 660, height: 236); case .mirror: .init(width: 500, height: 352); case .pet: .init(width: 540, height: 262)
        }
    }
}

// MARK: Closed

extension Slot {
    /// Room it takes in the closed notch.
    @MainActor var width: CGFloat { switch self {
        case .auto: 0; case .event: 190; case .music: 48; case .weather, .pet: 26; case .date: 62; case .time: 58; case .recording: 70; case .timer: AppModel.shared.timer.remaining > 3599 ? 82 : 68; case .minutes: 54; case .battery: 62; case .download, .claude, .processor: 60; case .bars: 22; case .game: 74; case .awake: 62; case .files, .todos: 42; case .temperature: 56; case .network: 84 } }
    /// Whether it has something to show right now.
    @MainActor func ready(_ m: AppModel) -> Bool {
        let shown = !m.notch.locked, names = shown && !Prefs.shared.mode.hideNames
        switch self {
        case .auto: return false
        case .event: return names && m.calendar.soon != nil; case .minutes: return shown && m.calendar.soon != nil
        case .music: return m.spotify.track != nil && !Prefs.shared.mode.hideNames; case .bars: return m.spotify.isPlaying
        case .weather, .temperature: return m.weather.now != nil
        case .date, .time, .pet: return true
        case .recording: return m.tools.recording != nil; case .timer: return m.timer.state != .idle; case .battery: return m.power.now != nil
        case .download: return shown && m.downloads.top != nil; case .claude: return shown && m.claude.active != nil; case .game: return shown && m.steam.playing != nil; case .awake: return m.awake.on
        case .files: return shown && !m.shelf.items.isEmpty; case .todos: return shown && !m.todos.items.isEmpty; case .processor, .network: return true
        }
    }
}
/// What the closed notch shows on each side. Neither side is ever empty.
struct ClosedContent: Equatable {
    var left: Slot, right: Slot
    @MainActor static func current(_ m: AppModel) -> ClosedContent {
        let s = Prefs.shared.mode.slots
        // On its own the battery takes a place only when it is nearly empty; picked by hand it always shows.
        func auto(_ order: [Slot], not other: Slot?, last: Slot) -> Slot { order.first { $0 != other && $0 != .auto && $0.ready(m) && ($0 != .battery || m.power.critical) && !($0 == .temperature && other == .temperature) } ?? last }
        let left = s.left != .auto && s.left.ready(m) ? s.left : auto(s.leftOrder, not: s.right == .auto ? nil : s.right, last: .date)
        let right = s.right != .auto && s.right.ready(m) ? s.right : auto(s.rightOrder, not: left, last: left == .time ? .date : .time)
        return .init(left: left, right: right)
    }
}
struct ClosedView: View {
    var hardware: CGSize
    @EnvironmentObject var notch: NotchState
    /// Smaller in a low notch; the person's own size may grow until it touches the edges.
    @MainActor static func shrink(_ h: CGFloat) -> CGFloat { min(max(0.6, h / 22), max(0.72, min(1, h / 29)) * Prefs.shared.mode.size("closed")) }
    var body: some View {
        let c = ClosedContent.current(.shared), h = hardware.height > 0 ? hardware.height : Ink.look.closedHeight, k = Self.shrink(h)
        HStack(spacing: 0) {
            HStack(spacing: 8) { SlotView(slot: c.left, right: c.right, leading: true) }.scaleEffect(k, anchor: .leading).frame(maxWidth: .infinity, alignment: .leading).layoutPriority(c.left == .event ? 1 : 0)
            if hardware.width > 0 { Color.clear.frame(width: hardware.width) }
            HStack(spacing: 7) { SlotView(slot: c.right, right: c.left, leading: false); if !notch.locked { PrivacyLights() } }.scaleEffect(k, anchor: .trailing).frame(maxWidth: .infinity, alignment: .trailing)
        }.fontWeight(.semibold).monospacedDigit().lineLimit(1).padding(.leading, 9).padding(.trailing, 11).frame(height: h)
    }
}
struct SlotView: View {
    /// `right` is what the other side shows, so nothing is said twice.
    var slot: Slot, right: Slot, leading: Bool
    @EnvironmentObject var power: PowerService
    @EnvironmentObject var claude: ClaudeService
    @EnvironmentObject var spotify: PlayerService
    @EnvironmentObject var timer: TimerService
    @EnvironmentObject var calendar: CalendarService
    @EnvironmentObject var shelf: ShelfService
    @EnvironmentObject var weather: WeatherService
    @EnvironmentObject var downloads: Downloads
    @EnvironmentObject var steam: Steam
    @EnvironmentObject var awake: Awake
    @EnvironmentObject var tools: ScreenTools
    @EnvironmentObject var todos: Todos
    var body: some View {
        switch slot {
        case .auto: EmptyView()
        case .event: if let e = calendar.soon { Circle().fill(e.color).frame(width: 8, height: 8); Text(e.title).truncationMode(.tail) }
        case .minutes: if let e = calendar.soon { Text(T("%@ min", "\(max(0, Int(ceil(e.start.timeIntervalSinceNow / 60))))")).foregroundStyle(Ink.blue).fixedSize() }
        case .music: ArtworkView(size: 21, radius: 6); if !spotify.isPlaying { Image(systemName: "pause.fill").font(.icon(size: 10)).foregroundStyle(Ink.second).accessibilityLabel(T("Paused")) } else if right != .bars { MusicBars() }
        case .bars: MusicBars()
        case .weather: if let w = weather.now { WeatherIcon(symbol: w.symbol, size: 15) }
        case .temperature: if let w = weather.now { if right != .weather { WeatherIcon(symbol: w.symbol, size: 14) }; Text("\(w.temp)°").fixedSize() }
        case .date: TimelineView(.everyMinute) { t in Text(t.date, format: .dateTime.weekday(.abbreviated).day()).fixedSize() }
        case .time: TimelineView(.everyMinute) { t in Text(t.date, format: .dateTime.hour().minute()).fixedSize() }
        case .timer: ClosedTimer()
        case .recording: if let s = tools.recording { Button { tools.stopRecording() } label: { HStack(spacing: 5) { Circle().fill(Ink.red).frame(width: 9, height: 9); Text(s, style: .timer).fixedSize() } }.buttonStyle(.plain) }
        case .battery: if let p = power.now { HStack(spacing: 5) { Image(systemName: p.plugged ? "bolt.fill" : PowerService.symbol(p.percent)); Text("\(p.percent)%") }.foregroundStyle(p.plugged ? Ink.green : PowerService.tint(p.percent)).fixedSize() }
        case .download: if let d = downloads.top { if let f = d.fraction { ProgressRing(value: f, tint: Ink.accent); Text("\(Int(f * 100))%").foregroundStyle(Ink.accent).fixedSize() } else { Image(systemName: "arrow.down.circle.fill").foregroundStyle(Ink.accent) } }
        case .claude: if let p = claude.progress { ProgressRing(value: Double(p.done) / Double(max(1, p.of)), tint: Ink.coral); Text("\(p.done)/\(p.of)").foregroundStyle(Ink.coral).fixedSize() } else { ClaudeMark().fill(Ink.coral).frame(width: 16, height: 16).accessibilityLabel(T("Claude is working")) }
        case .game: if let g = steam.playing { Image(systemName: "gamecontroller.fill").foregroundStyle(Ink.accent); Text(g.since, style: .timer).fixedSize() }
        case .awake: if awake.on { Image(systemName: "cup.and.saucer.fill").foregroundStyle(Ink.accent); if let u = awake.until { TimelineView(.everyMinute) { t in Text(T("%@ min", "\(max(1, Int(ceil(u.timeIntervalSince(t.date) / 60))))")).fixedSize() } } }
        case .files: Image(systemName: "tray").foregroundStyle(Ink.blue); Text("\(shelf.items.count)")
        case .todos: Image(systemName: "checklist").foregroundStyle(Ink.accent); Text("\(todos.items.count)")
        case .processor, .network: LiveSlot(network: slot == .network)
        case .pet: Notchi(size: 18).frame(width: 22, height: 20)
        }
    }
}
private struct LiveSlot: View {
    var network: Bool
    @EnvironmentObject var stats: Stats
    var body: some View {
        HStack(spacing: 5) { Image(systemName: network ? "arrow.down" : "cpu").foregroundStyle(Ink.accent); Text(network ? Stats.speed(stats.now.down) : "\(Int((stats.now.cpu * 100).rounded()))%").fixedSize() }.onAppear { stats.watch(true) }.onDisappear { stats.watch(false) }
    }
}

// MARK: Root

struct NotchRoot: View {
    /// Set on the extra screens, which only ever show the closed notch.
    var only: CGSize?
    @EnvironmentObject var prefs: Prefs
    @EnvironmentObject var notch: NotchState
    // The layout depends on all of these.
    @EnvironmentObject var power: PowerService
    @EnvironmentObject var claude: ClaudeService
    @EnvironmentObject var weather: WeatherService
    @EnvironmentObject var spotify: PlayerService
    @EnvironmentObject var timer: TimerService
    @EnvironmentObject var calendar: CalendarService
    @EnvironmentObject var shelf: ShelfService
    @EnvironmentObject var downloads: Downloads
    @EnvironmentObject var steam: Steam
    @EnvironmentObject var awake: Awake
    @EnvironmentObject var tools: ScreenTools
    @EnvironmentObject var todos: Todos
    var body: some View {
        let hw = only ?? notch.hardware, mode = only == nil ? notch.mode : .closed, l = NotchLayout.current(.shared, mode: mode, hardware: hw), look = prefs.look
        let shape = NotchShape(form: NotchLayout.form(hw), flare: l.flare, radius: l.radius)
        ZStack(alignment: .top) {
            content(mode, hw, l).padding(.top, mode == .closed ? 0 : hw.height)
                .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: look.motion == .none ? 1 : 0.88, anchor: .top)).animation(NotchState.spring?.delay(0.06)), removal: .opacity.animation(look.motion == .none ? nil : .easeOut(duration: 0.1))))
        }.id(look)
        .padding(.horizontal, l.flare).frame(width: l.width, height: l.height, alignment: .top)
        .clipShape(shape).notchGlass(shape, look: look)
        .scaleEffect(look.scale, anchor: .top).offset(y: NotchLayout.gap(hw)).animation(NotchState.spring, value: l)
        .onChange(of: l, initial: true) { if only == nil { AppModel.shared.layoutChanged() } }
        .foregroundStyle(Ink.text).font(.ui(size: 13)).fontDesign(look.font.design).tint(Ink.accent).environment(\.colorScheme, look.isLight ? .light : .dark)
    }
    @ViewBuilder private func content(_ mode: NotchMode, _ hw: CGSize, _ l: NotchLayout) -> some View {
        let w = l.width - l.flare * 2, h = l.height - (mode == .closed ? 0 : hw.height)
        switch mode {
        case .closed: ClosedView(hardware: hw).id("closed")
        case .hud(.notice(let n)): PopupView(kind: .notice(n)).zoom(NotchLayout.popup(.notice(n)), w, h).id(n.title + n.detail)
        case .hud(let k): PopupView(kind: k).zoom(NotchLayout.popup(k), w, h).id("hud")
        case .drop: DropView().zoom(NotchLayout.fit("drop", .init(width: LocalSend.app == nil ? 600 : 760, height: 176)), w, h).id("drop")
        case .snap: SnapPicker().zoom(NotchLayout.fit("snap"), w, h).id("snap")
        case .open:
            let t = NotchLayout.fit("tabs", .init(width: NotchHeader.width, height: 42)), k = NotchLayout.fit("page.\(notch.page.rawValue)", NotchLayout.size(notch.page, lyrics: notch.showLyrics))
            VStack(spacing: 0) { NotchHeader().zoom(t, w, 42 * t); 
                if notch.showAll { MorePages().zoom(NotchLayout.fit("tabs", MorePages.size), w, h - 42 * t).transition(.opacity) }
                else { NotchPage(page: notch.page).zoom(k, w, h - 42 * t).id(notch.page).transition(.opacity) }
            }.id("open")
        }
    }
}
extension View {
    /// Lays the content out at its normal size and then draws it `k` times as large in a space of w × h.
    func zoom(_ k: CGFloat, _ w: CGFloat, _ h: CGFloat) -> some View { frame(width: max(0, w / k), height: max(0, h / k), alignment: .top).scaleEffect(k, anchor: .topLeading).frame(width: max(0, w), height: max(0, h), alignment: .topLeading) }
}
struct NotchPage: View {
    var page: Page
    @EnvironmentObject var notch: NotchState
    var body: some View {
        switch page {
        case .home: HomePage(); case .music: if notch.showLyrics { LyricsPage() } else { MusicPage() }; case .timer: TimerPage(); case .calendar: CalendarPage(); case .shelf: ShelfPage(); case .clipboard: ClipboardPage(); case .claude: ClaudePage()
        case .todos: TodosPage(); case .notes: NotesPage(); case .tools: ToolsPage(); case .launcher: LauncherPage(); case .switches: SwitchesPage(); case .convert: ConvertPage(); case .downloads: DownloadsPage(); case .stats: StatsPage(); case .mirror: MirrorPage(); case .pet: PetPage()
        }
    }
}
struct NotchHeader: View {
    @EnvironmentObject var notch: NotchState
    @EnvironmentObject var prefs: Prefs
    @EnvironmentObject var levels: LevelsService
    private static var tab: CGFloat { Prefs.shared.tabs.count > 12 ? 30 : 34 }
    /// Leaves room for "All" and for the open page when it is not a favourite.
    static var width: CGFloat { let p = Prefs.shared; return CGFloat(p.tabs.count) * tab + 24 + 28 + 78 + (p.more.isEmpty ? 0 : tab + 96) }
    /// The favourites, plus the open page while it is one of the others.
    private var shown: [Page] { let t = prefs.tabs; return t.contains(notch.page) || !prefs.pages.contains(notch.page) ? t : t + [notch.page] }
    var body: some View {
        HStack(spacing: 2) {
            ForEach(shown) { p in
                let on = p == notch.page && !notch.showAll
                Button { withAnimation(NotchState.spring) { notch.page = p } } label: {
                    PageIcon(page: p).frame(width: Self.tab - 2, height: 26).foregroundStyle(on ? Ink.text : Ink.second)
                        .background { if on { Capsule().fill(Ink.text.opacity(0.2)) } }.contentShape(Capsule())
                }.buttonStyle(.plain).help(T(p.label)).accessibilityLabel(T(p.label)).accessibilityAddTraits(on ? .isSelected : [])
            }
            if !prefs.more.isEmpty {
                Button { withAnimation(NotchState.spring) { notch.showAll.toggle() } } label: {
                    HStack(spacing: 5) { Image(systemName: "circle.grid.3x3.fill").font(.icon(size: 11, weight: .medium)); Text(T("All")).font(.ui(size: 12, weight: .medium)).lineLimit(1).fixedSize() }
                        .padding(.horizontal, 10).frame(height: 26).foregroundStyle(notch.showAll ? Ink.text : Ink.second)
                        .background { if notch.showAll { Capsule().fill(Ink.text.opacity(0.2)) } }.contentShape(Capsule())
                }.buttonStyle(.plain).help(T("All pages")).accessibilityLabel(T("All pages")).accessibilityAddTraits(notch.showAll ? .isSelected : [])
            }
            Spacer(minLength: 0)
            Menu {
                ForEach(prefs.c.modes) { m in Button { prefs.pick(m.id) } label: { Label { Text(T(m.name)) } icon: { Image(systemName: m.id == prefs.mode.id ? "checkmark" : m.icon) } } }
                if levels.needsAccessibility, prefs.c.has(.levels) { Divider(); Button(T("Allow volume and brightness keys…")) { Permission.accessibility.request() } }
                Divider(); Button(T("Quit opennotch")) { NSApp.terminate(nil) }
            } label: { Image(systemName: prefs.mode.icon).font(.icon(size: 13, weight: .medium)) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).frame(width: 32, height: 26).help(T("Mode: %@", T(prefs.mode.name))).accessibilityLabel(T("Mode"))
            Button { SettingsWindow.show() } label: { Image(systemName: "gearshape").font(.icon(size: 13, weight: .medium)).frame(width: 32, height: 26).contentShape(Rectangle()) }.buttonStyle(.plain).help(T("Settings")).accessibilityLabel(T("Settings"))
        }.padding(.init(top: 9, leading: 12, bottom: 0, trailing: 12)).frame(height: 42, alignment: .top)
    }
}
/// The pages that are not favourites, with their names.
struct MorePages: View {
    @EnvironmentObject var notch: NotchState
    @EnvironmentObject var prefs: Prefs
    private static let cell = CGSize(width: 90, height: 64), gap: CGFloat = 6
    private static var columns: Int { let n = Prefs.shared.more.count; return n > 10 ? 7 : max(4, min(5, n)) }
    static var size: CGSize {
        let c = columns, r = max(1, (Prefs.shared.more.count + c - 1) / c)
        return .init(width: CGFloat(c) * (cell.width + gap) - gap + 32 + 28, height: 42 + CGFloat(r) * (cell.height + gap) - gap + 22)
    }
    var body: some View {
        LazyVGrid(columns: Array(repeating: .init(.fixed(Self.cell.width), spacing: Self.gap), count: Self.columns), alignment: .leading, spacing: Self.gap) {
            ForEach(prefs.more) { p in Cell(page: p, size: Self.cell, on: p == notch.page) { withAnimation(NotchState.spring) { notch.page = p } } }
        }.padding(.horizontal, 16).padding(.top, 6)
    }
    private struct Cell: View {
        var page: Page, size: CGSize, on: Bool, act: () -> Void
        @State private var over = false
        var body: some View {
            Button(action: act) {
                VStack(spacing: 7) { PageIcon(page: page, size: 17).frame(height: 22); Text(T(page.label)).font(.ui(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7) }
                    .padding(.horizontal, 6).frame(width: size.width, height: size.height)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Ink.text.opacity(on ? 0.2 : over ? 0.15 : 0.07))).contentShape(Rectangle())
            }.buttonStyle(.plain).onHover { over = $0 }.accessibilityAddTraits(on ? .isSelected : [])
        }
    }
}
