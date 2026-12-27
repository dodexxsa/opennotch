import SwiftUI

/// One or two rows of blocks, in the order and sizes the person chose.
struct HomePage: View {
    @EnvironmentObject var prefs: Prefs
    static let row: CGFloat = 130, between: CGFloat = 41, side: CGFloat = 44, room: CGFloat = NotchLayout.widest - 28
    static func width(_ r: [HomeBlock]) -> CGFloat { r.reduce(0) { $0 + $1.width } + CGFloat(max(0, r.count - 1)) * between + side }
    static func size(_ rows: [[HomeBlock]]) -> CGSize {
        let r = rows.filter { !$0.isEmpty }; return .init(width: min(NotchLayout.widest, max(420, (r.map(width).max() ?? 0) + 28)), height: 76 + max(row, r.reduce(0) { $0 + tall($1) }) + 20 * CGFloat(max(0, r.count - 1)))
    }
    static func tall(_ r: [HomeBlock]) -> CGFloat { row * (r.map(\.zoom).max() ?? 1) }
    /// Whether another block still fits in a row.
    static func fits(_ r: [HomeBlock]) -> Bool { width(r) <= room * 1.08 }
    var body: some View {
        let rows = prefs.mode.home.filter { !$0.isEmpty }
        VStack(spacing: 10) {
            if rows.isEmpty { EmptyNote(title: "Nothing on the home page", detail: "Add blocks in Settings, under Layout.", button: "Open Settings") { SettingsWindow.show(.layout) } }
            ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                if i > 0 { Rectangle().fill(Ink.line).frame(height: 1).padding(.horizontal, 6) }
                let k = min(1, (Self.room - Self.side - CGFloat(r.count - 1) * Self.between) / max(1, r.reduce(0) { $0 + $1.width }))
                HStack(spacing: 20) { ForEach(Array(r.enumerated()), id: \.element.id) { j, b in
                    if j > 0 { VLine() }
                    GeometryReader { g in HomeTile(block: b).zoom(b.zoom, g.size.width, g.size.height) }.frame(minWidth: b.width * k, maxWidth: b.kind == .music && b.size == .large ? b.width : .infinity).frame(height: Self.tall(r)).clipped()
                } }.frame(height: Self.tall(r))
            }
        }.padding(.horizontal, 22).padding(.top, 10)
    }
}
struct HomeTile: View {
    var block: HomeBlock
    @EnvironmentObject var notch: NotchState
    private var large: Bool { block.size == .large }
    private var small: Bool { block.size == .small }
    var body: some View {
        content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).contentShape(Rectangle())
            .onTapGesture { if let p = block.kind.page { withAnimation(NotchState.spring) { notch.page = p } } }
    }
    @ViewBuilder private var content: some View {
        switch block.kind {
        case .music: if large { HomeMusicTile().frame(maxHeight: .infinity) } else { SmallMusic(small: small) }
        case .calendar: HomeAgenda(small: small)
        case .weather: HomeWeather(size: block.size)
        case .timer: HomeTimer(small: small)
        case .todos: HomeTodos(small: small)
        case .files: HomeFiles(small: small)
        case .notes: HomeNote()
        case .stats: HomeStats(small: small)
        case .launcher: LauncherGrid(columns: small ? 1 : large ? 5 : 3, limit: small ? 1 : large ? 10 : 6)
        case .switches: HomeSwitches(count: small ? 2 : large ? 8 : 4)
        case .downloads: HomeDownloads()
        case .battery: HomeBattery()
        case .clock: HomeClock(small: small)
        case .claude: HomeClaude(small: small)
        case .pet: Notchi(size: 84, live: true).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
private struct Titled<C: View>: View {
    var title: String, side = "", content: C
    init(_ t: String, _ s: String = "", @ViewBuilder _ c: () -> C) { title = t; side = s; content = c() }
    var body: some View { VStack(alignment: .leading, spacing: 9) { HStack { Text(T(title)).fontWeight(.semibold); Spacer(minLength: 0); if !side.isEmpty { Text(side).foregroundStyle(Ink.second) } }.lineLimit(1); content; Spacer(minLength: 0) } }
}
private struct SmallMusic: View {
    var small: Bool
    @EnvironmentObject var spotify: PlayerService
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) { ArtworkView(size: small ? 74 : 62, radius: 14); if !small { VStack(alignment: .leading, spacing: 2) { Text(spotify.track?.title ?? T("Nothing playing")).fontWeight(.semibold).lineLimit(2); Text(spotify.track?.artist ?? "").font(.ui(size: 12)).foregroundStyle(Ink.second).lineLimit(1) } } }
            if !small, spotify.track != nil { ScrubBar(showTimes: false) }
            TransportControls(size: 16, gap: small ? 6 : 24)
        }.frame(maxHeight: .infinity)
    }
}
private struct HomeAgenda: View {
    var small: Bool
    @EnvironmentObject var calendar: CalendarService
    var body: some View {
        let next = Array(calendar.today.filter { $0.end > .now && Calendar.current.isDateInToday($0.start) || $0.end > .now && $0.start < .now }.sorted { ($0.allDay ? 1 : 0, $0.start) < ($1.allDay ? 1 : 0, $1.start) }.prefix(2))
        Titled("Today", small ? "" : Date.now.formatted(.dateTime.day().month(.abbreviated))) {
            if calendar.access != .granted { Text(T(calendar.access == .denied ? "Calendar access is off" : "Calendar is not connected")).foregroundStyle(Ink.second); Button(T("Allow…")) { Permission.calendar.request() }.buttonStyle(PillStyle(height: 26)) }
            else if next.isEmpty { Text(T("Nothing else today")).foregroundStyle(Ink.second) }
            ForEach(next) { e in
                HStack(spacing: 9) {
                    Circle().fill(e.color).frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 0) { Text(Prefs.shared.mode.hideNames ? T("Next event") : e.title).fontWeight(.semibold).lineLimit(1); Text(small ? PlannerFormat.time(e.start) : PlannerFormat.range(e)).font(.ui(size: 12)).monospacedDigit().foregroundStyle(Ink.second).lineLimit(1) }
                    if let l = e.link, !small { Spacer(minLength: 0); Button(T("Join")) { NSWorkspace.shared.open(l) }.buttonStyle(PillStyle(height: 24, fill: Ink.accent.opacity(0.32))) }
                }
            }
        }
    }
}
private struct HomeWeather: View {
    var size: BlockSize
    @EnvironmentObject var weather: WeatherService
    var body: some View {
        if let w = weather.now {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) { Text("\(w.temp)°").font(.ui(size: 36, weight: .medium)).fixedSize(); WeatherIcon(symbol: w.symbol, size: 20) }.frame(height: 36)
                    Text(T(w.summary)).fontWeight(.semibold).lineLimit(2).minimumScaleFactor(0.85)
                    Text(T("H %@  L %@", "\(w.high)°", "\(w.low)°")).font(.ui(size: 12)).foregroundStyle(Ink.second).lineLimit(1).minimumScaleFactor(0.8)
                }
                if size != .small { Spacer(minLength: 0); ForEach(w.hours.filter { $0.hour > .now }.prefix(size == .large ? 4 : 2)) { h in VStack(spacing: 7) { Text(PlannerFormat.hour(h.hour)).lineLimit(1).minimumScaleFactor(0.7); WeatherIcon(symbol: h.symbol, size: 15).frame(height: 18); Text("\(h.temp)°") }.font(.ui(size: 12, weight: .semibold)).frame(width: 36) } }
            }.frame(maxHeight: .infinity).accessibilityElement(children: .combine).help(w.place ?? "")
        } else { WeatherMissing().frame(maxHeight: .infinity) }
    }
}
private struct HomeTimer: View {
    var small: Bool
    @EnvironmentObject var timer: TimerService
    @EnvironmentObject var focus: FocusService
    var body: some View {
        Titled(focus.phase == .off ? "Timer" : focus.phase.label, focus.phase == .off || small ? "" : "\(focus.round)/\(Prefs.shared.c.rounds)") {
            Text(timer.text).font(.ui(size: small ? 28 : 38, weight: .light)).monospacedDigit().foregroundStyle(Ink.amber).lineLimit(1).minimumScaleFactor(0.6)
            HStack(spacing: 6) {
                switch timer.state {
                case .idle: Button(T("Start")) { timer.begin() }.buttonStyle(PillStyle(height: 28)); if !small { Button(T("Focus")) { focus.begin() }.buttonStyle(PillStyle(height: 28)) }
                case .running: Button(T("Pause")) { timer.pause() }.buttonStyle(PillStyle(height: 28)); if !small { Button(T("Cancel")) { timer.cancel() }.buttonStyle(PillStyle(height: 28)) }
                case .paused: Button(T("Resume")) { timer.resume() }.buttonStyle(PillStyle(height: 28))
                case .finished: Button(T("Done")) { timer.cancel() }.buttonStyle(PillStyle(height: 28)) }
            }
        }
    }
}
private struct HomeTodos: View {
    var small: Bool
    @EnvironmentObject var todos: Todos
    var body: some View {
        Titled("To-dos", todos.items.isEmpty ? "" : "\(todos.items.count)") {
            if !todos.allowed { Button(T("Allow…")) { Permission.reminders.request() }.buttonStyle(PillStyle(height: 28)) } else if todos.items.isEmpty { Text(T("All done")).foregroundStyle(Ink.second) }
            VStack(spacing: 2) { ForEach(todos.items.prefix(4)) { TodoRow(t: $0, compact: true) } }
        }
    }
}
private struct HomeFiles: View {
    var small: Bool
    @EnvironmentObject var shelf: ShelfService
    var body: some View {
        Titled("Files", shelf.items.isEmpty ? "" : "\(shelf.items.count)") {
            if shelf.items.isEmpty { Text(T("Drag one here from anywhere")).foregroundStyle(Ink.second) }
            HStack(alignment: .top, spacing: 6) { ForEach(shelf.items.prefix(small ? 1 : 2)) { i in VStack(spacing: 5) { Image(nsImage: NSWorkspace.shared.icon(forFile: i.url.path)).resizable().frame(width: 48, height: 48); Text(i.name).font(.ui(size: 11.5)).lineLimit(1).truncationMode(.middle) }.frame(width: 88) } }
        }
    }
}
private struct HomeNote: View {
    @EnvironmentObject var notes: Notes
    var body: some View { Titled("Notes") { Text(notes.notes.first?.text ?? T("Write something…")).foregroundStyle(notes.notes.isEmpty ? Ink.second : Ink.text).lineLimit(5) } }
}
private struct HomeStats: View {
    var small: Bool
    @EnvironmentObject var stats: Stats
    var body: some View {
        let s = stats.now, rows = [("Processor", s.cpu), ("Memory", s.memory), ("Storage", s.disk)]
        VStack(spacing: 11) { ForEach(rows, id: \.0) { r in VStack(spacing: 4) { HStack { Text(T(r.0)).lineLimit(1).minimumScaleFactor(0.8); Spacer(minLength: 2); Text("\(Int((r.1 * 100).rounded()))%").fontWeight(.semibold).monospacedDigit() }; Meter(style: .slim, level: r.1, ink: r.1 > 0.9 ? Ink.red : Ink.accent).frame(height: 5) } } }.frame(maxHeight: .infinity).onAppear { stats.watch(true) }.onDisappear { stats.watch(false) }
    }
}
private struct HomeSwitches: View {
    var count: Int
    @State private var states: [QuickSwitch: Bool] = [:]
    private let usable = QuickSwitch.allCases.filter(SwitchBoard.works)
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: count / 2), spacing: 8) { ForEach(usable.prefix(count)) { q in
            let on = states[q] ?? false
            Button { SwitchBoard.flip(q); DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: read) } label: { Image(systemName: q.icon).font(.icon(size: 17)).foregroundStyle(on ? Ink.inverse : Ink.text).frame(width: 52, height: 52).background(Circle().fill(on ? Ink.accent : Ink.fill)).contentShape(Circle()) }.buttonStyle(.plain).help(T(q.label)).accessibilityLabel(T(q.label))
        } }.frame(maxHeight: .infinity).onAppear(perform: read)
    }
    private func read() { for q in usable.prefix(count) { states[q] = SwitchBoard.state(q) } }
}
private struct HomeDownloads: View {
    @EnvironmentObject var downloads: Downloads
    var body: some View { Titled("Downloads") { if downloads.items.isEmpty && downloads.recent.isEmpty { Text(T("Nothing is downloading")).foregroundStyle(Ink.second) }; ForEach((downloads.active + downloads.recent).prefix(3)) { ProgressRow(i: $0, compact: true) } } }
}
private struct HomeBattery: View {
    @EnvironmentObject var power: PowerService
    var body: some View {
        if let p = power.now { VStack(alignment: .leading, spacing: 6) { Image(systemName: p.plugged ? "bolt.fill" : PowerService.symbol(p.percent)).font(.icon(size: 22)).foregroundStyle(p.plugged ? Ink.green : PowerService.tint(p.percent)); Text("\(p.percent)%").font(.ui(size: 30, weight: .medium)).monospacedDigit(); Text(p.minutes.map { T(p.plugged ? "%@ to full" : "%@ left", PowerService.length($0)) } ?? T(p.plugged ? "Charging" : "On battery")).font(.ui(size: 12)).foregroundStyle(Ink.second).lineLimit(2) }.frame(maxHeight: .infinity) }
        else { Text(T("No battery")).foregroundStyle(Ink.second).frame(maxHeight: .infinity) }
    }
}
private struct HomeClock: View {
    var small: Bool
    var body: some View { TimelineView(.everyMinute) { t in VStack(alignment: .leading, spacing: 4) { Text(t.date, format: .dateTime.hour().minute()).font(.ui(size: small ? 30 : 50, weight: .light)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5); Text(t.date, format: .dateTime.weekday(.wide).day().month()).foregroundStyle(Ink.second).lineLimit(2) }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading) } }
}
private struct HomeClaude: View {
    var small: Bool
    @EnvironmentObject var claude: ClaudeService
    var body: some View {
        Titled("Claude") {
            if let s = claude.active { HStack(spacing: 8) { ClaudeMark().fill(Ink.coral).frame(width: 17, height: 17); Text(s.name).lineLimit(1) }
                if let p = claude.progress { Meter(style: .slim, level: Double(p.done) / Double(max(1, p.of)), ink: Ink.coral).frame(height: 5); Text(T("%@ of %@", "\(p.done)", "\(p.of)")).foregroundStyle(Ink.second) } else { Text(T("Working")).foregroundStyle(Ink.coral) } }
            else { Text(T(claude.sessions.isEmpty ? "No session is open" : "Nothing is running")).foregroundStyle(Ink.second) }
            if !small { ForEach(claude.limits.prefix(1)) { l in HStack { Text(l.name.prefix(1).uppercased() + l.name.dropFirst()); Spacer(); Text("\(Int(l.percent))%").monospacedDigit() }.font(.ui(size: 12)).foregroundStyle(Ink.second) } }
        }
    }
}
