import SwiftUI
import AVFoundation
import PDFKit

@MainActor enum Logic {
    static var good = 0, bad: [String] = []
    static func ok(_ c: Bool, _ what: @autoclosure () -> String) { if c { good += 1 } else { bad.append(what()); print("FAILED:", what()) } }
    static func same<V: Equatable>(_ a: V, _ b: V, _ what: String) { ok(a == b, "\(what): got \(a), wanted \(b)") }
    /// Runs something asynchronous while the main run loop keeps turning.
    static func wait<V>(_ limit: Double = 40, _ f: @escaping @MainActor () async -> V) -> V? {
        var r: V?; Task { @MainActor in r = await f() }; let end = Date.now.addingTimeInterval(limit); while r == nil, Date.now < end { Pictures.spin(0.02) }; return r }
    static func until(_ s: Double = 6, _ f: () -> Bool) -> Bool { let end = Date.now.addingTimeInterval(s); while !f(), Date.now < end { Pictures.spin(0.05) }; return f() }
    static let tmp: URL = { let u = FileManager.default.temporaryDirectory.appending(path: "opennotch-logic-\(getpid())"); try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u }()

    static func run() -> Bool {
        let all: [(String, () -> Void)] = [("calculator", calculator), ("planner", planner), ("settings", settings), ("modes", modes), ("reopening", reopening), ("picker", picker), ("pace", pace), ("bar", bar), ("custom", custom), ("notices", notices), ("snapping", snapping), ("alerts", alerts), ("lock", lock), ("sizes", sizes), ("notes", notes), ("clipboard", clipboard), ("players", players), ("spotify", spotify), ("downloads", downloads), ("converter", converter), ("languages", languages)]
        let only = CommandLine.arguments.drop { $0 != "logic" }.dropFirst().filter { !$0.hasPrefix("--") }
        for (n, f) in all where only.isEmpty || only.contains(n) { let g = good, b = bad.count; f(); print("\(n): \(good - g) passed, \(bad.count - b) failed") }
        try? FileManager.default.removeItem(at: tmp); print("TOTAL \(good) passed, \(bad.count) failed"); return bad.isEmpty
    }

    static func calculator() {
        func v(_ s: String, _ w: Double?) { let a = Calculator.answer(s, rates: ["USD": 1, "EUR": 0.8, "GEL": 2.7])?.value; ok(a == nil && w == nil || (a != nil && w != nil && abs(a! - w!) < 1e-6 * max(1, abs(w!))), "\(s) = \(String(describing: a)), wanted \(String(describing: w))") }
        v("1+2*3", 7); v("(1+2)*3", 9); v("2^3^2", 512); v("-2^2", -4); v("10/4", 2.5); v("200 + 10%", 220); v("200 - 10%", 180); v("50% * 80", 40); v("5!", 120); v("sqrt(16)", 4); v("√9", 3); v("2 pi", 2 * .pi); v("3 x 4", 12); v("7 mod 4", 3); v("1.5e3", 1500); v("2**4", 16)
        v("1/0", nil); v("abc", nil); v("2+", nil); v("(2+3", 5); v("", nil); v("()", nil); v(String(repeating: "(", count: 500), nil); v("1..2", nil)
        v("20 usd in eur", 16); v("8 eur to usd", 10); v("10 usd in gel", 27); v("5 km in m", 5000); v("100 c in f", 212); v("1 mi to km", 1.609344); v("1 kg in lb", 2.2046226); v("10 km in kg", nil); v("0 c in k", 273.15)
    }
    static func planner() {
        let c = Calendar.current, day = c.date(from: .init(year: 2027, month: 3, day: 10))!
        func at(_ s: String, _ h: Int?, _ m: Int = 0) { let q = QuickAdd.parse(s, day: day, calendar: c); if let h { ok(q?.allDay == false && q.map { c.component(.hour, from: $0.start) } == h && q.map { c.component(.minute, from: $0.start) } == m, "\(s) -> \(String(describing: q))") } else { ok(q?.allDay == true, "\(s) all day -> \(String(describing: q))") } }
        at("Lunch with Ana 13:00", 13); at("Call at 5pm", 17); at("Gym 7:30 am", 7, 30); at("Dinner at 6", 18); at("Holiday", nil); same(QuickAdd.parse("   ", day: day, calendar: c) == nil, true, "empty event")
        same(QuickAdd.parse("Lunch with Ana 13:00", day: day, calendar: c)?.title, "Lunch with Ana", "event title")
        let now = c.date(from: .init(year: 2027, month: 3, day: 10, hour: 9))!
        same(Todos.parse("Buy milk", now: now).0, "Buy milk", "todo without a day"); let t = Todos.parse("Buy milk tomorrow 5pm", now: now); same(t.0, "Buy milk", "todo title"); same(t.1?.hour, 17, "todo hour"); ok(Todos.parse("Buy milk", now: now).1?.hour == nil, "todo without a time")
        same(CalendarService.grid(for: day, calendar: c).count % 7, 0, "whole weeks")
        for m in stride(from: 1.0, through: 60, by: 1) { same(TimerScale.whole(TimerScale.minutes(at: TimerScale.position(of: m))), m, "ruler minute \(m)") }
        var last = -1.0, jump = 0.0; for i in 0...2000 { let m = TimerScale.minutes(at: Double(i) / 2000 * 26); if last >= 0 { jump = max(jump, m - last) }; ok(m >= last, "ruler goes forward"); last = m }; ok(jump < 0.2, "ruler never jumps: \(jump)")
    }
    static func settings() {
        let d = Config(); guard let e = try? Prefs.encode(d) else { ok(false, "encode"); return }; same(Prefs.decode(e), d, "settings survive saving")
        ok(Prefs.decode(Data("nonsense".utf8)) == nil, "nonsense refused"); ok(Prefs.readExport(e) == nil, "a file without the mark is refused")
        same(Prefs.decode(Data(#"{"version":1,"work":40}"#.utf8))?.work, 40, "old file keeps its value"); same(Prefs.decode(Data(#"{"version":1,"work":40}"#.utf8))?.rest, 5, "old file gets new defaults")
        same(Prefs.decode(Data(#"{"version":1,"work":"x","rest":9}"#.utf8))?.rest, 9, "one broken value does not lose the rest")
        let p = Prefs.shared, before = p.c; p.c.jellyfin = "http://secret.local"; p.c.spotifyClient = "abc"; p.c.vault = "/Users/me/Vault"; p.c.launcher.append(NSHomeDirectory() + "/Private.app"); p.c.work = 33; p.mode.look = Look.named("Neon")
        let x = p.exported(), s = String(decoding: x, as: UTF8.self); for w in ["secret.local", "spotifyClient", "Vault", NSHomeDirectory(), "setupDone", "setupStep"] { ok(!s.contains(w), "export holds \(w)") }
        guard var n = Prefs.readExport(x) else { ok(false, "export reads back"); return }; same(n.work, 33, "export keeps work"); n.work = 50; let was = p.c; p.apply(imported: n); same(p.c.work, 50, "import"); same(p.c.jellyfin, "http://secret.local", "import keeps the server"); same(p.c.spotifyClient, "abc", "import keeps the client"); p.undoImport(); same(p.c, was, "undo import"); p.c = before
        let f = tmp.appending(path: "prefs"); try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true); try? Data("{broken".utf8).write(to: f.appending(path: "Settings.json")); let q = Prefs(folder: f); same(q.c.work, 25, "damaged file starts fresh"); ok(FileManager.default.fileExists(atPath: f.appending(path: "Settings damaged.json").path), "damaged file is kept")
    }
    /// A tiny window from a program called ColorSampler stands in for the real picker, which would cover the screen.
    static func pace() { paced() }
    static func custom() {
        let cal = Calendar.current, p = Prefs.shared, notch = AppModel.shared.notch, before = p.c; defer { p.c = before; notch.waiting = []; notch.close() }
        func at(_ d: Int, _ h: Int, _ m: Int = 0, _ s: Int = 0) -> Date { cal.date(from: .init(year: 2027, month: 3, day: d, hour: h, minute: m, second: s))! } // the 10th is a Wednesday
        var n = Custom(); n.when = .daily; n.time = 9 * 60
        same(n.next(after: at(10, 8)), at(10, 9), "today"); same(n.next(after: at(10, 9)), at(11, 9), "not twice"); n.days = [2]; same(n.next(after: at(10, 8)), at(15, 9), "next Monday"); same(n.next(after: at(15, 9)), at(22, 9), "a week later"); n.days = []; ok(n.next(after: at(10, 8)) == nil, "no days")
        n.days = Array(1...7); ok(n.due(seen: at(10, 8), now: at(10, 9)), "due"); ok(!n.due(seen: at(10, 9), now: at(10, 9, 0, 5)), "said already"); ok(!n.due(seen: at(10, 8), now: at(10, 12)), "hours late is dropped"); ok(n.due(seen: at(10, 8), now: at(10, 9, 10)), "a little late still counts")
        n.when = .every; n.every = 60; n.to = 11 * 60; var seen: [Date] = [], t = at(10, 0); for _ in 0..<4 { t = n.next(after: t)!; seen.append(t) }; same(seen, [at(10, 9), at(10, 10), at(10, 11), at(11, 9)], "every hour from nine to eleven")
        n.time = 23 * 60; n.to = 60; n.days = [4]; seen = []; t = at(10, 0); for _ in 0..<4 { t = n.next(after: t)!; seen.append(t) }; same(seen, [at(10, 23), at(11, 0), at(11, 1), at(17, 23)], "past midnight"); same(n.next(after: at(11, 0, 30)), at(11, 1), "after midnight")
        n.time = 0; n.to = 0; n.every = 720; n.days = Array(1...7); same(n.next(after: at(10, 1)), at(10, 12), "all day"); same(n.next(after: at(10, 13)), at(11, 0), "and the next")
        n.when = .once; n.set = at(9, 0); n.date = at(10, 9); same(n.next(after: at(10, 8)), at(10, 9), "once"); ok(n.due(seen: at(12, 0), now: at(12, 1)), "missed while the Mac was off"); n.set = at(10, 10); ok(!n.due(seen: at(10, 8), now: at(10, 11)), "a past time is not a missed one"); ok(n.next(after: at(10, 8)) == nil, "nor planned")
        func pw(_ x: Int, _ on: Bool) -> PowerReading { .init(percent: x, plugged: on, charging: on, full: false, minutes: nil) }
        n.when = .above; n.percent = 80; ok(n.crossed(from: pw(79, true), to: pw(80, true)), "charged"); ok(!n.crossed(from: pw(80, true), to: pw(81, true)), "only once"); ok(!n.crossed(from: pw(79, false), to: pw(80, false)), "not on battery")
        n.when = .below; n.percent = 30; ok(n.crossed(from: pw(31, false), to: pw(29, false)), "falls"); ok(!n.crossed(from: pw(30, false), to: pw(29, false)), "falls once"); ok(!n.crossed(from: pw(31, true), to: pw(29, true)), "not while plugged in")
        for (s, w) in [("example.com", "https://example.com"), (" http://a.b/c ", "http://a.b/c")] { same(Custom.web(s)?.absoluteString, w, "address") }; for s in ["", "file:///etc/hosts", "javascript:alert(1)", "opennotch://notify/x", "https://", "ssh://a.b"] { ok(Custom.web(s) == nil, "not a web address: \(s)") }
        ok(Custom.isEmoji("🎉") && !Custom.isEmoji("bell.fill") && !Custom.isEmoji(""), "emoji"); for i in Custom.icons { ok(NSImage(systemSymbolName: i, accessibilityDescription: nil) != nil, "no symbol \(i)") }; for s in Custom.sounds { ok(NSSound(named: s) != nil, "no sound \(s)") }
        // Saving, broken files, exports.
        p.c = Config(); var a = Custom(); a.title = "secret note"; a.date = at(10, 9); a.set = at(9, 9); a.modes = ["work"]; p.c.custom = [a]; same((try? Prefs.encode(p.c)).flatMap(Prefs.decode)?.custom, [a], "saved")
        let odd = Prefs.decode(Data(#"{"version":1,"custom":[{"id":"x","title":"Tea","every":"often","color":5}]}"#.utf8))?.custom.first; same(odd?.title, "Tea", "a broken value keeps the rest"); same(odd?.every, 60, "and gets the usual one")
        ok(!String(decoding: p.exported(), as: UTF8.self).contains("secret note"), "never exported"); var other = Config(); other.custom = [Custom()]; p.apply(imported: other); same(p.c.custom, [a], "an import keeps them")
        // Modes.
        var hidden = Mode(); hidden.hideNames = true; hidden.id = "h"; a.modes = []; ok(a.wanted(in: Mode()) && !a.wanted(in: hidden), "hidden while presenting"); a.modes = ["h"]; ok(a.wanted(in: hidden) && !a.wanted(in: Mode()), "chosen modes only")
        // In the notch.
        p.c = Config(); notch.waiting = []; notch.close(); let c = Customs(), power = PowerService(); c.notch = notch
        var once = Custom(); once.title = "Once"; once.when = .once; once.set = .now.addingTimeInterval(-100); once.date = .now.addingTimeInterval(-50); var app = Custom(); app.title = "App"; app.when = .app; app.apps = ["a.b"]; app.pill = true; app.size = 1.4; var link = Custom(); link.title = "Link"; link.when = .link; link.on = false; p.c.custom = [once, app, link]
        func title() -> String? { if case .hud(.notice(let x)) = notch.mode { x.title } else { nil } }
        c.check(); same(title(), "Once", "shown"); same(p.c.custom[0].on, false, "and switched off"); notch.close(); c.check(); same(title(), nil, "never again"); c.opened("other"); same(title(), nil, "another app")
        c.opened("a.b"); same(title(), "App", "by app"); same(p.style(of: .notice(app.notice)).style, .pill, "own style"); same(NotchLayout.popup(.notice(app.notice)), 1.4, "own size"); p.mode.popups["custom"] = .init(on: false); notch.close(); c.opened("a.b"); same(title(), "App", "alert switches do not touch it")
        notch.showHUD(.volume); ok(notch.waiting.first?.title == "App", "volume does not swallow it"); notch.waiting = []; notch.close()
        ok(c.open(URL(string: link.link)!), "our link"); same(title(), nil, "switched off"); p.c.custom[2].on = true; c.open(URL(string: link.link)!); same(title(), "Link", "by link"); notch.close(); ok(c.open(URL(string: "opennotch://notify/none?title=Evil")!), "unknown link"); same(title(), nil, "a link brings no text of its own"); ok(!c.open(URL(string: "opennotch://spotify?code=1")!), "other links pass"); _ = power
        // The real timer.
        var soon = Custom(); soon.title = "Soon"; soon.when = .once; soon.set = .now; soon.date = .now.addingTimeInterval(1.2); p.c.custom = [soon]; c.seen = .now; c.check(); same(title(), nil, "not yet"); ok(until(5) { title() == "Soon" }, "the timer shows it"); notch.close()
        soon.sound = "Glass"; notch.show(soon.notice); same(Chime.played, 0, "checks make no sound"); notch.close()
        var long = Custom(); long.detail = String(repeating: "word ", count: 14); ok(PopupSize.of(.notice(long.notice), playing: false).height > 70, "room for two lines")
    }
    static func bar() {
        let p = Prefs.shared, m = AppModel.shared, n = m.notch, before = p.c; defer { p.c = before; n.close() }
        p.c = Config(); same(p.tabs, [.home, .music, .timer, .shelf], "favourites"); same(p.more.count, 13, "the rest"); same(Set(p.tabs + p.more), Set(p.pages), "no page is lost")
        p.mode.favorites = [.pet, .notes]; same(p.tabs, [.notes, .pet], "in the order of the pages"); p.mode.favorites = []; same(p.tabs.count, 4, "never without buttons")
        p.mode.allTabs = true; same(p.tabs, p.pages, "one row"); same(p.more, [], "nothing hidden"); p.mode.allTabs = false
        p.mode.favorites = [.notes, .home]; p.mode.hideNames = true; same(p.tabs, [.home], "hidden pages leave the bar"); ok(!p.more.contains(.notes), "nor in the grid"); p.mode.hideNames = false
        p.mode.pages = Mode.pages([.home, .music, .pet, .mirror, .stats, .tools]); same(p.more, [], "six pages all stay")
        for x in Mode.presets { p.pick(x.id); same(Set(p.tabs + p.more), Set(p.pages), "\(x.id) keeps every page"); same(p.tabs.count + p.more.count, p.pages.count, "\(x.id) shows none twice") }
        p.c = Config(); n.open(.music); n.showAll = true; n.page = .stats; ok(!n.showAll, "choosing closes the grid"); n.showAll = true; n.page = .stats; ok(!n.showAll, "the same page too")
        n.showAll = true; n.close(); n.open(); ok(!n.showAll, "opens on the page, not the grid")
        let s = m.screen.frame.size
        for z in [0.6, 1, 1.8] { for k in 1...17 { p.mode.sizes["tabs"] = z; p.mode.favorites = Array(Page.allCases.prefix(k)); n.showAll = true; let l = NotchLayout.current(m), w = NotchLayout.largest(); ok(l.width * Ink.look.scale <= s.width && l.height * Ink.look.scale <= s.height, "grid \(k) at \(z) leaves the screen"); ok(l.width <= w.width + 1 && l.height <= w.height + 1, "grid \(k) at \(z) is larger than its window") } }
        n.showAll = false
        // A file from before there were favourites keeps its pages and gets the ones of its preset.
        if var o = (try? JSONSerialization.jsonObject(with: Prefs.encode(Config()))) as? [String: Any], var all = o["modes"] as? [[String: Any]] { for i in all.indices { all[i]["favorites"] = nil; all[i]["allTabs"] = nil }; o["modes"] = all
            same((try? JSONSerialization.data(withJSONObject: o)).flatMap(Prefs.decode), Config(), "old file") } else { ok(false, "old file") }
    }
    static func paced() {
        let t = Throttle(0.1); var seen: [Int] = []
        t.run { seen.append(0) }; ok(seen == [0], "the first change is not held back")
        for i in 1...50 { t.run { seen.append(i) }; RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        ok(seen.last == 50, "the last change always arrives"); ok(seen.count > 3 && seen.count < 12, "about ten a second, got \(seen.count)"); ok(seen == seen.sorted(), "in order")
        let n = seen.count; RunLoop.main.run(until: Date().addingTimeInterval(0.2)); ok(seen.count == n, "nothing runs afterwards")
        t.run { seen.append(99) }; ok(seen.last == 99, "at once again after a pause")
    }
    static func picker() {
        let d = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), src = d.appending(path: "main.swift"), bin = d.appending(path: "ColorSampler")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: d) }
        try? "import AppKit\nsignal(SIGTERM, SIG_IGN)\nlet a = NSApplication.shared; a.setActivationPolicy(.accessory)\nlet w = NSWindow(contentRect: .init(x: 0, y: 0, width: 2, height: 2), styleMask: .borderless, backing: .buffered, defer: false); w.ignoresMouseEvents = true; w.orderFrontRegardless(); a.run()".write(to: src, atomically: true, encoding: .utf8)
        func start(_ path: String, _ a: [String]) -> Process { let p = Process(); p.executableURL = URL(fileURLWithPath: path); p.arguments = a; try? p.run(); return p }
        func wait(_ s: Double, _ done: () -> Bool) { let e = Date().addingTimeInterval(s); while !done(), Date() < e { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) } }
        let c = start("/usr/bin/swiftc", [src.path, "-o", bin.path]); wait(60) { !c.isRunning }
        SamplerGuard.limit = 3; let g = SamplerGuard.shared; defer { SamplerGuard.limit = 12 }
        let p = start(bin.path, []); wait(5) { SamplerGuard.open().contains(p.processIdentifier) }; ok(SamplerGuard.open().contains(p.processIdentifier), "stand-in is seen")
        g.watch(); wait(1.5) { !p.isRunning }; ok(p.isRunning, "a short pick is left alone"); wait(9) { !p.isRunning }; ok(!p.isRunning, "a stuck picker is ended"); if p.isRunning { kill(p.processIdentifier, SIGKILL) }
        let q = start(bin.path, []); wait(5) { SamplerGuard.open().contains(q.processIdentifier) }; g.watch(); g.leave(); wait(3) { !q.isRunning }; ok(!q.isRunning, "quitting leaves none behind"); if q.isRunning { kill(q.processIdentifier, SIGKILL) }
    }
    static func reopening() {
        let ps = "/System/Library/ExtensionKit/Extensions/SecurityPrivacyExtension.appex/Contents/MacOS/SecurityPrivacyExtension"
        ok(Relaunch.comesBack(ps, asked: false), "System Settings brings it back"); ok(Relaunch.comesBack("/System/Applications/System Settings.app/Contents/MacOS/System Settings", asked: false), "System Settings app brings it back")
        ok(!Relaunch.comesBack("/System/Library/CoreServices/loginwindow.app/Contents/MacOS/loginwindow", asked: true), "logging out must not"); ok(!Relaunch.comesBack("/usr/bin/osascript", asked: true), "a script must not")
        ok(!Relaunch.comesBack("/System/Library/CoreServices/Other", asked: false), "nothing was asked"); ok(Relaunch.comesBack("/System/Library/CoreServices/Other", asked: true), "asked just now")
        let f = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), a = Prefs(folder: f); a.c.setupStep = SetupView.Step.permissions.rawValue; a.saveNow()
        let b = Prefs(folder: f); ok(!b.c.setupDone && SetupView.Step(rawValue: b.c.setupStep) == .permissions, "setup continues at its step"); try? FileManager.default.removeItem(at: f)
    }
    static func modes() {
        var a = Mode.presets[0], b = Mode.presets[1]; a.triggers = .init(); b.triggers = .init(); b.triggers.on = true; b.triggers.apps = ["game"]
        let c = Calendar.current, t = c.date(from: .init(year: 2027, month: 3, day: 10, hour: 23))! // a Wednesday
        func m(_ x: [Mode], _ front: String = "", _ now: Date? = nil, wifi: String = "", plugged: Bool = true, game: Bool = false) -> String? { Automation.match(x, front: front, game: game, now: now ?? t, wifi: wifi, plugged: plugged) }
        same(m([a, b], "game"), b.id, "by app"); same(m([a, b], "other"), nil, "other app"); b.triggers.apps = []; b.triggers.timed = true; b.triggers.from = 22 * 60; b.triggers.to = 7 * 60; b.triggers.days = [4]
        same(m([a, b]), b.id, "in the evening"); same(m([a, b], "", t.addingTimeInterval(5 * 3600)), b.id, "over midnight"); same(m([a, b], "", t.addingTimeInterval(24 * 3600)), nil, "another day"); same(m([a, b], "", t.addingTimeInterval(-3600 * 3)), nil, "too early")
        b.triggers.timed = false; b.triggers.wifi = "Home"; same(m([a, b], wifi: "Home"), b.id, "by Wi-Fi"); same(m([a, b]), nil, "no Wi-Fi"); b.triggers.wifi = ""; b.triggers.power = "battery"; same(m([a, b], plugged: false), b.id, "on battery"); b.triggers.on = false; same(m([a, b], plugged: false), nil, "switched off")
        same(Set(Mode.presets.map(\.id)).count, Mode.presets.count, "mode ids"); same(Look.presets.count, 10, "looks"); for x in Mode.presets { same(Set(x.pages.map(\.page)).count, Page.allCases.count, "\(x.id) knows all pages") }
    }
    static func notices() {
        func claude(_ s: String, _ ago: Double) -> ClaudeSession { ClaudeSession(["sessionId": "a", "pid": 1, "cwd": "/x/y", "status": s, "statusUpdatedAt": (Date.now.timeIntervalSince1970 - ago) * 1000])! }
        same(ClaudeService.notice(from: claude("busy", 1), to: claude("idle", 0))?.event, .claudeDone, "even a one second task is announced"); same(ClaudeService.notice(from: claude("busy", 900), to: claude("idle", 0))?.event, .claudeDone, "long task"); ok(ClaudeService.notice(from: claude("idle", 9), to: claude("busy", 0)) == nil, "starting is quiet"); ok(ClaudeService.notice(from: claude("idle", 9), to: claude("idle", 0)) == nil, "idle is quiet")
        func pw(_ p: Int, _ on: Bool, _ full: Bool = false) -> PowerReading { .init(percent: p, plugged: on, charging: on && !full, full: full, minutes: 40) }
        same(PowerService.notice(from: pw(50, false), to: pw(50, true))?.event, .plugged, "charger in"); same(PowerService.notice(from: pw(50, true), to: pw(50, false))?.event, .unplugged, "charger out"); same(PowerService.notice(from: pw(21, false), to: pw(20, false))?.event, .low, "20 percent"); ok(PowerService.notice(from: pw(20, false), to: pw(19, false)) == nil, "19 is quiet"); same(PowerService.notice(from: pw(99, true), to: pw(100, true, true))?.event, .full, "full"); same(PowerService.notice(from: pw(34, false), to: pw(33, false), marks: [33])?.event, .low, "own mark")
        let n = AppModel.shared.notch; n.holdOpen = false; n.close(); Prefs.shared.changeAll { $0.on = true }; for i in 0..<3 { n.show(.init(event: .claudeDone, icon: "x", tint: .red, title: "\(i)", seconds: 0.3)) }; same(n.waiting.count, 2, "two wait in line"); ok(until(8) { n.waiting.isEmpty && n.mode == .closed }, "all three shown, then closed")
        Prefs.shared.changeAll { $0.on = false }; n.show(.init(event: .claudeDone, icon: "x", tint: .red, title: "off")); same(n.mode, .closed, "switched off stays quiet"); Prefs.shared.changeAll { $0.on = true }
    }
    static func snapping() {
        for l in SnapLayout.all { let a = l.zones.reduce(0) { $0 + $1.width * $1.height }; ok(abs(a - 1) < 0.001, "layout \(l.id) fills the screen: \(a)")
            for (i, z) in l.zones.enumerated() { for y in l.zones[(i + 1)...] { let c = z.intersection(y); ok(c.isNull || c.width * c.height < 1e-6, "layout \(l.id) overlaps") }; ok(CGRect(origin: .zero, size: SnapLayout.size).contains(SnapLayout.rect(l.id, i)), "zone picture inside") } }
        let r = Snapping.rect(.init(x: 0.5, y: 0, width: 0.5, height: 1), in: .init(x: 0, y: 30, width: 1000, height: 700)); same(r, .init(x: 500, y: 30, width: 500, height: 700), "right half")
        let full = CGRect(x: 0, y: 0, width: 1, height: 1), left = CGRect(x: 0, y: 0, width: 0.5, height: 1); same(Snapping.next(full, .left), left, "left"); same(Snapping.next(left, .up), .init(x: 0, y: 0, width: 0.5, height: 0.5), "top left"); same(Snapping.next(left, .down), .init(x: 0, y: 0.5, width: 0.5, height: 0.5), "bottom left"); same(Snapping.next(full, .down), nil, "back")
    }
    static func alerts() {
        let now = Date.now, t = (0..<8).map { now.timeIntervalSince1970 - 100 + Double($0) * 900 }
        same(RainAlert.next(t, [0, 0, 0.4, 0, 0, 0, 0, 0], now: now)?.timeIntervalSince1970, t[2], "rain in half an hour"); ok(RainAlert.next(t, [0.5, 0.5, 0.4, 0, 0, 0, 0, 0], now: now) == nil, "already raining"); ok(RainAlert.next(t, [0, nil, 0, 0, 0, 0, 0, 0.0], now: now) == nil, "dry"); ok(RainAlert.next([], [], now: now) == nil, "no forecast")
        for (s, w) in [("Join: https://meet.google.com/abc-defg-hij.", "https://meet.google.com/abc-defg-hij"), ("https://us02web.zoom.us/j/123?pwd=a1", "https://us02web.zoom.us/j/123?pwd=a1"), ("https://teams.microsoft.com/l/meetup-join/19", "https://teams.microsoft.com/l/meetup-join/19")] { same(MeetingLink.find([nil, s])?.absoluteString, w, "link") }
        for s in ["https://example.com", "http://meet.google.com/abc", "https://zoom.us.evil.com/j/1", ""] { ok(MeetingLink.find([s]) == nil, "not a meeting: \(s)") }
        var p = FocusService.Phase.work, r = 1, seen: [String] = []; for _ in 0..<8 { (p, r) = FocusService.after(p, round: r, rounds: 4); seen.append(p.rawValue) }; same(seen, ["rest", "work", "rest", "work", "rest", "work", "longRest", "work"], "focus rounds"); same(r, 1, "starts over")
    }
    static func lock() {
        for s in [CGSize(width: 1637, height: 1024), .init(width: 1280, height: 720), .init(width: 1470, height: 956), .init(width: 3440, height: 1440), .init(width: 1024, height: 640)] { for m in [LockMode.compact, .big, .lyrics] { for z in [0.6, 1, 1.8] {
            var l = LockStyle(); for k in LockKind.allCases { l.change(k) { $0.on = true; $0.scale = z; $0.x = 1; $0.y = 1 }; let r = l.rect(k, m, s); ok(r.minX >= 0 && r.minY >= 0 && r.maxX <= s.width + 1 && r.maxY <= s.height + 1, "\(k) \(m) \(z) leaves \(s): \(r)") } } } }
    }
    static func sizes() {
        let p = Prefs.shared, m = AppModel.shared, before = p.c, s = m.screen.frame.size
        for z in [0.6, 1, 1.8] { for g in Page.allCases { p.mode.sizes["page.\(g.rawValue)"] = z; p.mode.sizes["tabs"] = z; m.notch.open(g); let l = NotchLayout.current(m), k = Ink.look.scale, w = NotchLayout.largest()
            ok(l.width * k <= s.width && l.height * k <= s.height, "\(g) at \(z) leaves the screen: \(l)"); ok(!Prefs.shared.pages.contains(g) || l.width <= w.width + 1 && l.height <= w.height + 1, "\(g) at \(z) is larger than its window") } }
        same(p.mode.size("nothing"), 1, "usual size"); p.mode.sizes["tabs"] = 99; same(p.mode.size("tabs"), 1.8, "never too big"); p.c = before; m.notch.close()
    }
    static func notes() {
        let f = tmp.appending(path: "notes"); try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true); let a = Notes(folder: f); a.add(); a.notes[0].text = "One"; a.add(); a.notes[0].text = "Two"; a.saveNow(); same(Notes(folder: f).notes.map(\.text), ["Two", "One"], "notes survive")
        a.delete(a.notes[0].id); same(a.notes.count, 1, "deleted"); a.undo(); same(a.notes.map(\.text), ["Two", "One"], "undone")
        let v = tmp.appending(path: "vault"); try? FileManager.default.createDirectory(at: v, withIntermediateDirectories: true); let n = Note(text: "A/B: plan?\nline"); if let u = try? Notes.send(n, to: v), let w = try? Notes.send(n, to: v) { ok(u != w || (try? String(contentsOf: u, encoding: .utf8))?.contains("line") == true, "sent to Obsidian"); ok(u.path.hasPrefix(v.path), "stays inside the vault") } else { ok(false, "send to Obsidian") }
    }
    static func clipboard() {
        let b = NSPasteboard(name: .init("opennotch-check")), f = tmp.appending(path: "clip"); try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true); let c = ClipboardService(board: b, folder: f)
        for i in 0..<60 { c.insert(.init(kind: .text("t\(i)"), app: nil)) }; ok(c.clips.count <= 60 && c.clips.first?.kind == .text("t59"), "newest first"); let most = c.clips.count; c.insert(.init(kind: .text("t59"), app: nil)); same(c.clips.count, most, "no doubles")
        c.pin(c.clips[3]); let k = c.clips[0].kind; ok(c.clips[0].pinned, "pinned on top"); c.clear(); same(c.clips.count, 1, "clear keeps pins"); same(ClipboardService(board: b, folder: f).clips.first?.kind, k, "pins survive")
        b.clearContents(); b.setString("secret", forType: .string); b.setString("", forType: .init("org.nspasteboard.ConcealedType")); ok(ClipboardService.read(b) == nil, "passwords are skipped"); b.clearContents(); b.setString("https://example.com/a", forType: .string); if case .link = ClipboardService.read(b) { good += 1 } else { ok(false, "link") }; b.releaseGlobally()
    }
    static func players() {
        let t = Track(id: "1", title: "a", artist: "b", album: "", duration: 9); func s(_ on: Bool, _ ago: Double) -> PlayerState { .init(track: t, playing: on, running: true, started: .now.addingTimeInterval(-ago)) }
        same(PlayerService.pick([.spotify: s(true, 50), .system: s(true, 5)], now: .spotify, pinned: ""), .system, "last started"); same(PlayerService.pick([.spotify: s(true, 50), .system: s(true, 5)], now: .system, pinned: "spotify"), .spotify, "preferred"); same(PlayerService.pick([.spotify: s(false, 50), .music: s(true, 90)], now: .spotify, pinned: "spotify"), .music, "preferred but paused"); same(PlayerService.pick([:], now: .spotify, pinned: ""), .spotify, "nothing")
        same(Jellyfin.clean("nas:8096/")?.absoluteString, "http://nas:8096", "server address"); ok(Jellyfin.clean("ftp://x") == nil && Jellyfin.clean(" ") == nil, "odd addresses")
        let j = Data(#"[{"Id":"s1","UserId":"u1","NowPlayingItem":{"Name":"Tide","Id":"aa11","RunTimeTicks":600000000},"PlayState":{"PositionTicks":50000000,"IsPaused":false}}]"#.utf8), r = Jellyfin.parse(j, base: URL(string: "http://nas:8096")!); same(r?.0, "s1", "session"); same(r?.1.position, 5, "position"); same(r?.1.track?.duration, 60, "length"); same(Jellyfin.user(j, session: "s1"), "u1", "user"); ok(Jellyfin.parse(Data("{}".utf8), base: URL(string: "http://n")!) == nil, "bad answer")
        ok(SystemPlayer.parse(Data(#"{"title":"x","app":"com.spotify.client"}"#.utf8), keeping: nil) == nil, "Spotify is not shown twice"); same(SystemPlayer.parse(Data(#"{"title":"x","app":"com.apple.Safari","playing":true,"position":3}"#.utf8), keeping: nil)?.position, 3, "browser")
        for k in PlayerKind.allCases { let b = PlayerButton.allCases.filter { $0.works(with: k) }; ok(b.contains(.open) && b.contains(.back), "\(k) has buttons"); same(b.contains(.like), k != .system, "\(k) like"); same(b.contains(.dislike), k == .music, "\(k) dislike"); same(b.contains(.link), k == .spotify, "\(k) link") }
        let m = AppModel.shared.spotify, was = Prefs.shared.c; m.kind = .music; Prefs.shared.c.playerButtonsOff = ["like", "volume"]; ok(!m.buttons.contains(.like) && !m.buttons.contains(.volume) && m.buttons.contains(.dislike), "hidden buttons"); Prefs.shared.c = was; m.kind = .spotify
    }
    static func spotify() {
        let id = "0123456789abcdef0123456789abcdef"; same(SpotifyAccount.clean(" \(id)\n"), id, "client ID"); for x in ["", "abc", id + "0", String(repeating: "z", count: 32)] { ok(SpotifyAccount.clean(x) == nil, "refuses \(x)") }
        same(SpotifyAccount.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"), "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM", "PKCE example of RFC 7636"); let v = SpotifyAccount.random(); ok(v.count == 64 && v != SpotifyAccount.random(), "verifier")
        let u = SpotifyAccount.signIn(client: id, verifier: v, ticket: "tick"), q = URLComponents(url: u, resolvingAgainstBaseURL: false)!.queryItems!; same(u.host(), "accounts.spotify.com", "Spotify's own page"); same(q.first { $0.name == "scope" }?.value, "user-library-read user-library-modify", "only Liked Songs"); ok(!u.absoluteString.contains(v), "verifier stays here")
        func a(_ s: String, _ t: String = "tick") -> String? { SpotifyAccount.code(in: URL(string: s)!, ticket: t) }
        same(a("opennotch://spotify?code=abc&state=tick"), "abc", "answer"); same(a("opennotch://spotify?code=abc&state=other"), nil, "someone else's answer"); same(a("opennotch://spotify?code=abc"), nil, "no state"); same(a("opennotch://spotify?code=abc&state=", ""), nil, "not asked"); same(a("opennotch://other?code=abc&state=tick"), nil, "other address"); same(a("opennotch://spotify?error=access_denied&state=tick"), nil, "declined")
        let r = SpotifyAccount.request("PUT", "", uri: "spotify:track:abc", token: "T"); same(r.httpMethod, "PUT", "method"); same(r.url?.absoluteString.removingPercentEncoding, "https://api.spotify.com/v1/me/library?uris=spotify:track:abc", "address"); same(r.value(forHTTPHeaderField: "Authorization"), "Bearer T", "token")
        for (i, w) in [("spotify:track:abc", true), ("spotify:episode:abc", true), ("spotify:local:a:b:c:12", false), ("spotify:ad:1", false), ("x", false), ("", false)] { same(SpotifyAccount.likeable(i), w, i) }
        same(PlayerService.link("spotify:track:abc"), "https://open.spotify.com/track/abc", "link"); same(PlayerService.link("spotify:local:x:y:z:1"), nil, "no link for own files")
    }
    static func downloads() {
        let f = tmp.appending(path: "dl"); try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true); let d = Downloads(folder: f); d.set(on: true); let part = f.appending(path: "film.zip.crdownload"); try? Data(count: 5000).write(to: part)
        ok(until { d.items.contains { $0.name == "film.zip" } }, "a new download is noticed"); try? FileManager.default.moveItem(at: part, to: f.appending(path: "film.zip")); ok(until { d.recent.contains { $0.name == "film.zip" } }, "and its end: \(d.recent)"); ok(until { d.active.isEmpty }, "nothing left")
        try? Data(count: 10).write(to: f.appending(path: "a.pdf.part")); ok(until { !d.items.isEmpty }, "second"); try? FileManager.default.removeItem(at: f.appending(path: "a.pdf.part")); ok(until { d.active.isEmpty }, "a cancelled download goes away"); ok(!d.recent.contains { $0.name == "a.pdf" }, "and is not called finished"); d.set(on: false)
        let s = tmp.appending(path: "steam"); try? FileManager.default.createDirectory(at: s, withIntermediateDirectories: true); try? "\"AppState\"\n{\n\t\"appid\"\t\t\"10\"\n\t\"name\"\t\t\"Tide\"\n\t\"StateFlags\"\t\t\"1026\"\n\t\"BytesToDownload\"\t\t\"1000\"\n\t\"BytesDownloaded\"\t\t\"250\"\n}".write(to: s.appending(path: "appmanifest_10.acf"), atomically: true, encoding: .utf8)
        let g = Steam.downloading(s); same(g.first?.name, "Tide", "Steam game"); same(g.first?.fraction, 0.25, "Steam progress")
    }
    static func converter() {
        let f = tmp.appending(path: "conv"); try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        func go(_ u: URL, _ t: String) -> URL? { let r: Result<URL, Error>? = wait { do { return .success(try await Converter.convert(u, to: t)) } catch { return .failure(error) } }; switch r { case .success(let u): return u; case .failure(let e): ok(false, "\(u.lastPathComponent) to \(t): \(e.localizedDescription)"); return nil; case nil: ok(false, "\(u.lastPathComponent) to \(t): too slow"); return nil } }
        let i = NSImage(size: .init(width: 300, height: 200), flipped: false) { NSColor.orange.setFill(); $0.fill(); NSColor.blue.setFill(); NSBezierPath(ovalIn: .init(x: 50, y: 50, width: 100, height: 100)).fill(); return true }, png = f.appending(path: "pic.png"); try? NSBitmapImageRep(data: i.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: png)
        for t in Converter.targets(png) { if let o = go(png, t) { if t == "pdf" { ok(PDFDocument(url: o)?.pageCount == 1, "picture in a PDF") } else { ok(CGImageSourceCreateWithURL(o as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) } != nil, "\(t) opens again") } } }
        let md = f.appending(path: "doc.md"); try? "# Title\n\nSome **bold** words and a [link](https://example.com).\n\n- one\n- two\n".write(to: md, atomically: true, encoding: .utf8)
        for t in Converter.targets(md) {
            guard let o = go(md, t) else { continue }
            if t != "pdf" { let a = try? NSAttributedString(url: o, options: [:], documentAttributes: nil); ok(a?.string.contains("bold") == true, "\(t) opens again"); continue }
            ok(PDFDocument(url: o)?.string?.contains("bold") == true, "PDF text")
            if let x = go(o, "txt") { let w = (try? String(contentsOf: x, encoding: .utf8)) ?? ""; ok(w.contains("Title"), "PDF to text") }
            if let x = go(o, "png") { ok(NSImage(contentsOf: x) != nil, "PDF to picture") }
        }
        let csv = f.appending(path: "list.csv"); try? "name,note\nAna,\"a, \"\"b\"\"\"\nBo,2\n".write(to: csv, atomically: true, encoding: .utf8); if let j = go(csv, "json"), let o = (try? JSONSerialization.jsonObject(with: Data(contentsOf: j))) as? [[String: Any]] { same(o.first?["note"] as? String, "a, \"b\"", "CSV quotes"); if let b = go(j, "csv") { ok((try? String(contentsOf: b, encoding: .utf8))?.contains("\"a, \"\"b\"\"\"") == true, "JSON back to CSV") } } else { ok(false, "CSV to JSON") }; _ = go(csv, "plist")
        let srt = f.appending(path: "s.srt"); try? "1\n00:00:01,000 --> 00:00:02,500\nHello\n".write(to: srt, atomically: true, encoding: .utf8); if let v = go(srt, "vtt") { let t = (try? String(contentsOf: v, encoding: .utf8)) ?? ""; ok(t.hasPrefix("WEBVTT") && t.contains("00:00:01.000 --> 00:00:02.500"), "subtitles") }
        let wav = f.appending(path: "tone.wav"), fm = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!; if let b = AVAudioPCMBuffer(pcmFormat: fm, frameCapacity: 44100) { b.frameLength = 44100; let wave = b.floatChannelData![0]; for k in 0..<44100 { let x: Float = Float(k) * 0.06; wave[k] = 0.3 * sinf(x) }; if let a = try? AVAudioFile(forWriting: wav, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16]) { try? a.write(from: b) } }
        for t in ["m4a", "aiff", "flac", "caf"] {
            guard let o = go(wav, t) else { continue }; guard let a = try? AVAudioFile(forReading: o) else { ok(false, "\(t) opens again"); continue }
            let s: Double = Double(a.length) / a.fileFormat.sampleRate; ok(abs(s - 1) < 0.15, "\(t) lasts \(s)")
        }
        if let mov = movie(f.appending(path: "clip.mov")) { for t in ["mp4", "m4v", "gif"] { if let o = go(mov, t) { if t == "gif" { ok((CGImageSourceCreateWithURL(o as CFURL, nil).map(CGImageSourceGetCount) ?? 0) > 3, "moving GIF") } else { let s = wait { (try? await AVURLAsset(url: o).load(.duration).seconds) ?? 0 } ?? 0; ok(abs(s - 1) < 0.2, "\(t) lasts \(s)") } } } } else { ok(false, "sample film") }
        let d = f.appending(path: "folder"); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); try? "hi".write(to: d.appending(path: "a.txt"), atomically: true, encoding: .utf8)
        for t in ["zip", "tar", "tgz"] { if let z = go(d, t), let o = go(z, Converter.unpack) { let e = FileManager.default.enumerator(atPath: o.path)?.compactMap { $0 as? String } ?? []; ok(e.contains { $0.hasSuffix("a.txt") }, "\(t) unpacks: \(e)") } }
        ok(Converter.targets(f.appending(path: "x.exe")).isEmpty, "unknown files"); try? Data("no".utf8).write(to: f.appending(path: "bad.png")); let n = (try? FileManager.default.contentsOfDirectory(atPath: f.path).count) ?? 0, r: Bool? = wait { (try? await Converter.convert(f.appending(path: "bad.png"), to: "jpg")) == nil }; ok(r == true, "a broken picture says no"); same((try? FileManager.default.contentsOfDirectory(atPath: f.path).count) ?? 0, n, "and leaves nothing")
        if let a = go(png, "jpg"), let b = go(png, "jpg") { ok(a != b, "never overwrites") }
    }
    static func movie(_ u: URL) -> URL? {
        guard let w = try? AVAssetWriter(outputURL: u, fileType: .mov) else { return nil }; let i = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 160, AVVideoHeightKey: 120]), a = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: i, sourcePixelBufferAttributes: nil); w.add(i); w.startWriting(); w.startSession(atSourceTime: .zero)
        for n in 0..<20 { var b: CVPixelBuffer?; CVPixelBufferCreate(nil, 160, 120, kCVPixelFormatType_32BGRA, nil, &b); guard let b else { return nil }; CVPixelBufferLockBaseAddress(b, []); memset(CVPixelBufferGetBaseAddress(b), Int32(n * 12), CVPixelBufferGetDataSize(b)); CVPixelBufferUnlockBaseAddress(b, []); _ = until(3) { i.isReadyForMoreMediaData }; a.append(b, withPresentationTime: .init(value: Int64(n), timescale: 20)) }
        i.markAsFinished(); w.endSession(atSourceTime: .init(value: 20, timescale: 20)); let ok: Bool? = wait { await w.finishWriting(); return true }; return ok == true && w.status == .completed ? u : nil
    }
    static func languages() {
        var words = Set<String>(); func add(_ s: [String]) { words.formUnion(s) }
        add(Page.allCases.map(\.label)); add(Event.allCases.map(\.label)); add(Feature.allCases.map(\.label)); add(BlockKind.allCases.map(\.label)); add(Slot.allCases.map(\.label)); add(LockKind.allCases.map(\.label)); add(PlayerKind.allCases.map(\.label)); add(PlayerButton.allCases.map(\.label)); add(MeterStyle.allCases.map(\.label)); add(ScreenChoice.allCases.map(\.label)); add(SettingsTab.allCases.map(\.label)); add(Mode.presets.map(\.name)); add(Look.presets.map(\.preset))
        for c in 0...99 { for d in [true, false] { add([WMO.describe(c, day: d).summary]) } }
        let names: Set = ["Spotify", "Apple Music", "Jellyfin", "Notchi", "Claude", "Steam", "LocalSend", "AirDrop", "Bluetooth", "–", ""]; guard let base = Bundle.main.path(forResource: "ka", ofType: "lproj"), let en = Bundle.main.path(forResource: "en", ofType: "lproj") else { ok(false, "language files"); return }
        let ka = NSDictionary(contentsOfFile: base + "/Localizable.strings") as? [String: String] ?? [:]; for w in words.sorted() where !names.contains(w) { ok(ka[w] != nil, "no translation for “\(w)”") }
        ok((NSDictionary(contentsOfFile: en + "/Localizable.strings")?.count ?? 0) == ka.count && ka.count > 700, "all languages hold the same texts"); same(T("%@ files", 3), T("%@ files", "3"), "numbers in texts")
    }
}

/// Opens, closes and changes everything many times. Memory must settle.
@MainActor enum Stress {
    static func memory() -> Double { var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4); _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }; return Double(i.phys_footprint) / 1e6 }
    static func run() -> Bool {
        let m = AppModel.shared, p = Prefs.shared; Sample.fill(m); let host = NSHostingView(rootView: NotchRoot().inject(m).frame(width: 1300, height: 800)), w = NSWindow(contentRect: .init(x: -20000, y: 0, width: 1300, height: 800), styleMask: .borderless, backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.contentView = host; w.orderFrontRegardless()
        var marks: [Double] = [], rounds = 0; let end = Date.now.addingTimeInterval(Double(CommandLine.arguments.drop { $0 != "stress" }.dropFirst().first ?? "") ?? 45), usual = p.c
        while Date.now < end {
            for g in Page.allCases { m.notch.open(g); Pictures.spin(0.03); m.notch.showAll = true; Pictures.spin(0.02) }; m.notch.close(); Pictures.spin(0.03)
            for e in Event.allCases { p.preview(e); Pictures.spin(0.008) }; p.mode.look = Look.presets[rounds % Look.presets.count]; p.pick(Mode.presets[rounds % Mode.presets.count].id); m.notch.fileDrag(true); Pictures.spin(0.03); m.notch.fileDrag(false)
            for n in NotifyPane.ideas { m.notch.showHUD(.notice(n.notice), preview: true); Pictures.spin(0.008) }; for i in 0..<40 { m.notch.show(.init(event: .claudeDone, icon: "x", tint: .red, title: "\(i)")) }; ok(m.notch.waiting.count <= 12); m.notch.close(); rounds += 1; marks.append(memory())
        }
        p.c = usual; let q = marks.count / 3, mid = marks[q..<(2 * q)].reduce(0, +) / Double(max(1, q)), late = marks[(2 * q)...].reduce(0, +) / Double(max(1, marks.count - 2 * q))
        print("every 10 rounds:", stride(from: 0, to: marks.count, by: 10).map { Int(marks[$0]) })
        print(String(format: "%d rounds, memory %.0f MB at first, %.0f in the middle, %.0f at the end", rounds, marks.first ?? 0, mid, late)); if CommandLine.arguments.contains("--hold") { fflush(stdout); Pictures.spin(25) }; return late < mid * 1.2 + 5
    }
    static func ok(_ c: Bool) { if !c { print("FAILED: queue too long") } }
}
