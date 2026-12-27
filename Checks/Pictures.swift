import SwiftUI

/// Sample content, so pictures never show anybody's real data.
@MainActor enum Sample {
    static func fill(_ m: AppModel) {
        let c = Calendar.current, day = c.startOfDay(for: .now)
        func at(_ h: Double) -> Date { day.addingTimeInterval(h * 3600) }
        m.spotify.track = .init(id: "sample", title: "Paper Lanterns", artist: "Sola Vey", album: "Harbour Lights", duration: 221); m.spotify.isPlaying = true; m.spotify.accent = Color(hex: "#FFB27A"); m.spotify.isRunning = true; m.spotify.extras = .init(key: m.spotify.extrasKey, liked: true, volume: 0.7)
        m.spotify.artwork = NSImage(size: .init(width: 300, height: 300), flipped: false) { r in
            NSGradient(colors: [NSColor(hex: "#1B1D4D")!, NSColor(hex: "#7A3E8E")!, NSColor(hex: "#FF9A62")!])?.draw(in: r, angle: -70)
            for (x, y, s) in [(70.0, 190.0, 46.0), (150, 150, 74), (228, 205, 38)] { NSColor(hex: "#FFD9A0")!.withAlphaComponent(0.92).setFill(); NSBezierPath(roundedRect: .init(x: x - s / 2, y: y - s * 0.65, width: s, height: s * 1.3), xRadius: s * 0.4, yRadius: s * 0.4).fill() }
            NSColor(hex: "#0E1030")!.withAlphaComponent(0.8).setFill(); NSBezierPath(rect: .init(x: 0, y: 0, width: 300, height: 62)).fill(); return true }
        m.weather.now = .init(temp: 18, high: 21, low: 11, summary: "Partly cloudy", symbol: "cloud.sun.fill", place: "Harbour", hours: (1...8).map { HourWeather(hour: .now.addingTimeInterval(Double($0) * 3600), temp: 19 - $0, symbol: $0 < 4 ? "cloud.sun.fill" : "cloud.rain.fill") }, rain: nil)
        m.lyrics.lines = ["Low tide, and the lights come on", "One by one along the pier", "Paper lanterns, paper sails", "Carry me until it's clear", "Hold the string and let it go", "Somewhere out there someone knows"].enumerated().map { LyricLine(id: $0.offset, time: Double($0.offset) * 4, text: $0.element) }; m.lyrics.state = .synced
        m.calendar.access = .granted
        let e = [CalEvent(id: "1", title: "Design review", start: .now.addingTimeInterval(2400), end: .now.addingTimeInterval(6000), allDay: false, color: Color(hex: "#5AA9FF"), editable: true, link: URL(string: "https://meet.google.com/abc-defg-hij")),
                 CalEvent(id: "2", title: "Lunch with Ana", start: .now.addingTimeInterval(9000), end: .now.addingTimeInterval(12600), allDay: false, color: Color(hex: "#FF8A5A"), editable: true), CalEvent(id: "3", title: "Ship the update", start: day, end: at(24), allDay: true, color: Color(hex: "#7BD88F"), editable: true)]
        m.calendar.today = e; m.calendar.dayEvents = e; m.calendar.busyDays = [day, day.addingTimeInterval(86400 * 2), day.addingTimeInterval(-86400 * 3)]
        m.power.now = .init(percent: 76, plugged: false, charging: false, full: false, minutes: 412)
        m.levels.volume = 0.62; m.levels.brightness = 0.7; m.levels.canSetVolume = true; m.levels.canSetBrightness = true
        m.todos.access = .fullAccess; m.todos.items = [.init(id: "1", title: "Send the poster to print", due: at(17), timed: true, color: .orange, late: false), .init(id: "2", title: "Water the plants", due: nil, timed: false, color: .green, late: false), .init(id: "3", title: "Book the train", due: at(-10), timed: false, color: .blue, late: true)]
        m.notes.notes = [.init(text: "Ideas for the trip\n- night market\n- ferry at 9:40\n- ask Ana about the cabin"), .init(text: "Shopping\nlemons, rice, basil")]; m.notes.chosen = m.notes.notes[0].id
        m.clipboard.clips = [.init(kind: .text("Meet at the north gate, 18:30"), app: "Notes", pinned: true), .init(kind: .link(URL(string: "https://en.wikipedia.org/wiki/Notch")!), app: "Safari"), .init(kind: .text("#FF9A62"), app: "Preview"), .init(kind: .files([URL(fileURLWithPath: "/System/Applications/Chess.app")]), app: "Finder"), .init(kind: .text("let gap = width / 2"), app: "Xcode")]
        m.shelf.items = ["/System/Applications/Chess.app", "/System/Library/CoreServices/Finder.app", "/System/Library/Fonts/Helvetica.ttc"].map { .init(id: UUID(), url: URL(fileURLWithPath: $0), name: ($0 as NSString).lastPathComponent) }
        m.downloads.items = [.init(id: "a", kind: .browser, name: "holiday-photos.zip", fraction: 0.64, bytes: 6.4e8, total: 1e9, speed: 1.2e7, left: 30), .init(id: "b", kind: .steam, name: "Tide Runner", detail: "Steam", fraction: 0.31, bytes: 3.1e9, total: 1e10, speed: 4.1e7, left: 170)]
        m.downloads.recent = [.init(id: "c", kind: .browser, name: "manual.pdf", fraction: 1, bytes: 4e6, total: 4e6, finished: true)]
        m.stats.now = .init(cpu: 0.34, memory: 0.61, memoryUsed: 4.9e9, memoryTotal: 8e9, disk: 0.47, diskFree: 1.31e11, down: 2.4e6, up: 1.2e5, health: 98, cycles: 41, uptime: 190000, history: (0..<40).map { 0.3 + 0.18 * sin(Double($0) / 4) + 0.06 * cos(Double($0)) })
        if let s = ClaudeSession(["sessionId": "s1", "pid": 1, "cwd": "/Users/me/Projects/harbour", "status": "busy", "statusUpdatedAt": Date.now.timeIntervalSince1970 * 1000 - 400_000]), let t = ClaudeSession(["sessionId": "s2", "pid": 2, "cwd": "/Users/me/Projects/website", "status": "idle"]) {
            m.claude.sessions = [s, t]; m.claude.chosen = "s1"; var w = ClaudeTranscript(); w.steps = [.init(text: "Read the old layout", state: .completed), .init(text: "Move the header", state: .completed), .init(text: "Fix the phone view", state: .in_progress), .init(text: "Run the tests", state: .pending)]
            w.actions = [.init(id: 0, icon: "doc.text", text: "Read header.css"), .init(id: 1, icon: "pencil", text: "Edited layout.css"), .init(id: 2, icon: "terminal", text: "npm test")]; m.claude.work["s1"] = w }
        m.claude.limits = [.init(id: "5h", name: "session", percent: 42, resets: .now.addingTimeInterval(7000)), .init(id: "wk", name: "week", percent: 18, resets: .now.addingTimeInterval(300000))]; m.claude.limitState = .ready
        m.rates.saved = .init(date: .now, rates: ["USD": 1, "EUR": 0.86, "GBP": 0.75, "GEL": 2.7, "JPY": 151])
        m.convert.files = [URL(fileURLWithPath: "/System/Library/Desktop Pictures/Tahoe.heic")]
    }
}
@MainActor enum Pictures {
    static var folder = URL(fileURLWithPath: "/tmp")
    static func spin(_ s: Double) { RunLoop.main.run(until: .now.addingTimeInterval(s)) }
    static func draw<V: View>(_ name: String, _ size: CGSize, wait: Double = 0.35, scale: CGFloat = 1, _ v: V) {
        let host = NSHostingView(rootView: v.frame(width: size.width, height: size.height))
        let w = NSWindow(contentRect: .init(x: -20000, y: -20000, width: size.width, height: size.height), styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false; w.contentView = host; w.orderFrontRegardless(); spin(wait)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = size; host.cacheDisplay(in: host.bounds, to: rep); try? rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "\(name).png")); w.contentView = nil; w.close()
    }
    static let wall = LinearGradient(colors: [Color(hex: "#2C4A86"), Color(hex: "#8A5A94"), Color(hex: "#E58E6E")], startPoint: .topLeading, endPoint: .bottomTrailing)
    static func notch(_ name: String, scale: CGFloat = 1, wait: Double = 0.35) {
        let m = AppModel.shared, l = NotchLayout.current(m), k = Ink.look.scale
        draw(name, .init(width: l.width * k + 60, height: l.height * k + 40), wait: wait, scale: scale, NotchRoot().inject(m).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).background(wall))
    }
    static func pick(_ look: String) { Prefs.shared.mode.look = Look.named(look) }
    static func all(_ want: [String]) {
        let m = AppModel.shared, p = Prefs.shared; func on(_ g: String) -> Bool { want.isEmpty || want.contains(g) }
        if on("pages") { for g in Page.allCases { m.notch.open(g); notch("page-\(g.rawValue)") }; m.notch.showLyrics = true; m.notch.open(.music); notch("page-lyrics"); m.notch.showLyrics = false }
        if on("bar") { p.c = Config(); m.notch.open(.home); notch("bar-home", scale: 2); m.notch.showAll = true; notch("bar-all", scale: 2); m.notch.open(.stats); notch("bar-other", scale: 2); m.notch.showAll = true; notch("bar-all-other", scale: 2)
            for l in ["Paper", "Black"] { pick(l); notch("bar-all-\(l)", scale: 2) }; pick("Liquid Glass"); p.mode.sizes = ["tabs": 1.8]; notch("bar-all-big"); p.mode.sizes = [:]
            p.pick("work"); m.notch.open(.home); m.notch.showAll = true; notch("bar-work", scale: 2); p.pick("movie"); m.notch.open(.home); notch("bar-movie", scale: 2); p.pick("everyday"); m.notch.close() }
        if on("custom") { p.c = Config(); m.notch.close(); func show(_ name: String, _ n: Custom) { m.notch.close(); m.notch.showHUD(.notice(n.notice), preview: true); notch("custom-\(name)", scale: 2) }
            for (i, n) in NotifyPane.ideas.enumerated() { show("\(i)", n) }; var n = Custom(); n.title = "Call the dentist"; n.detail = "Ask about Thursday morning and whether they still need the old pictures"; n.icon = "🦷"; n.color = "#FF7AB6"; n.go = .link; n.target = "example.com"; n.button = "Call"; show("long", n); n.pill = true; show("long-pill", n); n.pill = false; n.size = 1.5; show("big", n); pick("Paper"); n.size = 1; show("paper", n); pick("Liquid Glass"); m.notch.close()
            pair("notifications", ["0", "4", "2", "long"].map { "custom-\($0)" }, columns: 2, width: 760)
            p.c.custom = NotifyPane.ideas; p.c.custom[3].on = false; draw("notify", .init(width: 660, height: 1500), wait: 0.8, NotifyPane(chosen: p.c.custom[0].id).formStyle(.grouped).inject(m).background(Color(nsColor: .windowBackgroundColor))); p.c.custom = [] }
        if on("looks") { for l in Look.presets { pick(l.preset); m.notch.open(.home); notch("look-\(l.preset)"); m.notch.open(.timer); notch("look-\(l.preset)-timer"); m.notch.close(); notch("look-\(l.preset)-closed") }; pick("Liquid Glass") }
        if on("popups") { for s in MeterStyle.allCases { p.changeAll { $0.style = s; $0.on = true }; for e in [Event.volume, .low, .claudeDone, .meeting] { m.notch.close(); p.preview(e); notch("popup-\(s.rawValue)-\(e.rawValue)") } }; p.changeAll { $0.style = .ticks }; m.notch.close() }
        if on("closed") { m.notch.close(); for s in Slot.allCases where s != .auto { p.mode.slots.right = s; notch("closed-\(s.rawValue)") }; p.mode.slots = .init(); m.notch.hardware = .init(width: 190, height: 33); notch("closed-hardware"); m.notch.open(.home); notch("open-hardware"); m.notch.hardware = .zero; m.notch.close() }
        if on("modes") { for x in Mode.presets { p.pick(x.id); m.notch.open(.home); notch("mode-\(x.id)"); m.notch.close(); notch("mode-\(x.id)-closed") }; p.pick("everyday") }
        if on("sizes") {
            p.mode.sizes = ["page.home": 1.3, "tabs": 1.2, "closed": 1.5]; p.mode.look.closedHeight = 44; m.notch.open(.home); notch("size-big"); m.notch.close(); notch("size-big-closed")
            p.mode.sizes = ["page.home": 0.7, "tabs": 0.7, "closed": 0.7]; m.notch.open(.home); notch("size-small"); p.mode.sizes = [:]; p.mode.look = Look(); p.mode.look.textSize = 1.25; p.mode.look.iconSize = 1.3; for g in [Page.home, .calendar, .tools, .claude] { m.notch.open(g); notch("size-text-\(g.rawValue)") }; p.mode.look = Look(); m.notch.close() }
        if on("lock") { let s = CGSize(width: 1637, height: 1024); for mode in [LockMode.compact, .big, .lyrics] { let ui = LockUI(); ui.mode = mode; draw("lock-\(mode.rawValue)", s, LockStage(screen: s).environmentObject(ui).inject(m)) }
            for k in LockKind.allCases { p.c.lock.change(k) { $0.on = true } }; p.c.lock.note = "If found, please call the harbour office"; p.c.lock.names = true; let ui = LockUI(); draw("lock-all", s, LockStage(screen: s).environmentObject(ui).inject(m)); p.c.lock.ownLook = true; p.c.lock.look = Look.named("Paper"); draw("lock-paper", s, LockStage(screen: s).environmentObject(ui).inject(m)); ui.mode = .big; p.c.lock.change(.player) { $0.scale = 1.4; $0.x = 0.7 }; draw("lock-bigger", s, LockStage(screen: s).environmentObject(ui).inject(m)); p.c.lock = LockStyle() }
        if on("settings") { for t in SettingsTab.allCases { draw("settings-\(t.rawValue)", .init(width: 660, height: 900), wait: 0.6, SettingsPane(tab: t).inject(m).background(Color(nsColor: .windowBackgroundColor))) } }
        if want.contains("readme") { readme(m, p) }
        if on("setup") { for s in SetupView.Step.allCases { draw("setup-\(s.rawValue)", .init(width: 720, height: 600), wait: 0.6, SetupView(step: s).inject(m).background(Color(nsColor: .windowBackgroundColor))) } }
    }
}
/// The pictures in the README. Everything in them is drawn by the app, with sample content.
extension Pictures {
    static func pair(_ name: String, _ files: [String], columns: Int, width: CGFloat, labels: [String] = []) {
        let images = files.compactMap { NSImage(contentsOf: folder.appending(path: "\($0).png")) }, gap: CGFloat = 28, text: CGFloat = labels.isEmpty ? 0 : 34
        let rows = stride(from: 0, to: images.count, by: columns).map { Array(images[$0..<min($0 + columns, images.count)]) }, heights = rows.map { r in (r.map { width * $0.size.height / $0.size.width }.max() ?? 0) + text }
        let size = CGSize(width: CGFloat(columns) * (width + gap) + gap, height: heights.reduce(gap) { $0 + $1 + gap })
        let v = ZStack(alignment: .topLeading) { Color(hex: "#0E1020"); ForEach(rows.indices, id: \.self) { r in ForEach(rows[r].indices, id: \.self) { c in let i = rows[r][c], n = r * columns + c
            VStack(alignment: .leading, spacing: 8) { Image(nsImage: i).resizable().interpolation(.high).frame(width: width, height: width * i.size.height / i.size.width).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)); if n < labels.count { Text(labels[n]).font(.system(size: 17, weight: .medium)).foregroundStyle(.white.opacity(0.8)) } }
                .offset(x: gap + CGFloat(c) * (width + gap), y: gap + heights[0..<r].reduce(0) { $0 + $1 + gap }) } } }
        draw(name, size, v)
    }
    static func readme(_ m: AppModel, _ p: Prefs) {
        for g in [Page.music, .timer, .calendar, .tools, .claude, .downloads, .clipboard, .todos, .stats] { m.notch.open(g); notch("r-\(g.rawValue)", scale: 2) }
        m.notch.showLyrics = true; m.notch.open(.music); notch("r-lyrics", scale: 2); m.notch.showLyrics = false
        pair("pages", ["music", "timer", "tools", "claude", "calendar", "downloads", "todos", "clipboard"].map { "r-\($0)" }, columns: 2, width: 760)
        for l in Look.presets { pick(l.preset); m.notch.open(.home); notch("l-\(l.preset)", scale: 2) }; pair("looks", Look.presets.map { "l-\($0.preset)" }, columns: 2, width: 760, labels: Look.presets.map(\.preset)); pick("Liquid Glass")
        for s in MeterStyle.allCases { p.changeAll { $0.style = s; $0.on = true }; m.notch.close(); p.preview(.volume); notch("s-\(s.rawValue)", scale: 3) }; pair("popups", MeterStyle.allCases.map { "s-\($0.rawValue)" }, columns: 4, width: 370, labels: MeterStyle.allCases.map(\.label)); p.changeAll { $0.style = .ticks }
        p.mode.look.scale = 1.55; m.notch.open(.home); m.notch.showLyrics = false
        let poster = ZStack {
            LinearGradient(stops: [.init(color: Color(hex: "#171C46"), location: 0), .init(color: Color(hex: "#5A3F86"), location: 0.42), .init(color: Color(hex: "#E2655C"), location: 0.78), .init(color: Color(hex: "#FFB457"), location: 1)], startPoint: .topTrailing, endPoint: .bottomLeading)
            NotchRoot().inject(m).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            VStack(alignment: .leading, spacing: 14) {
                Text(verbatim: "opennotch").font(.system(size: 148, weight: .bold)).kerning(-6)
                Text(verbatim: "The top of your Mac's screen, made useful. Free and open source.").font(.system(size: 33, weight: .medium)).opacity(0.92)
            }.foregroundStyle(.white).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(.leading, 84).padding(.bottom, 74)
            Notchi(size: 210).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(.trailing, 96).padding(.bottom, 62)
        }.inject(m)
        draw("poster", .init(width: 1600, height: 840), wait: 1.2, scale: 1.5, poster); p.mode.look.scale = 1
        let ui = LockUI(); draw("lock", .init(width: 1637, height: 1024), LockStage(screen: .init(width: 1637, height: 1024)).environmentObject(ui).inject(m))
        draw("settings", .init(width: 660, height: 720), wait: 0.6, scale: 2, SettingsPane(tab: .look).inject(m).background(Color(nsColor: .windowBackgroundColor)))
    }
}
@MainActor enum Checks {
    static func run() -> Bool {
        let a = CommandLine.arguments; guard let i = a.firstIndex(of: "--checks") else { return false }
        let rest = a[(i + 1)...].filter { !$0.hasPrefix("--") }; NSApp.finishLaunching()
        switch rest.first {
        case "pictures": Pictures.folder = URL(fileURLWithPath: rest.dropFirst().first ?? "pictures", relativeTo: URL(fileURLWithPath: FileManager.default.currentDirectoryPath)); try? FileManager.default.createDirectory(at: Pictures.folder, withIntermediateDirectories: true); Sample.fill(.shared); Pictures.all(Array(rest.dropFirst(2)))
        case "stress": exit(Stress.run() ? 0 : 1)
        default: exit(Logic.run() ? 0 : 1) }
        exit(0)
    }
}
