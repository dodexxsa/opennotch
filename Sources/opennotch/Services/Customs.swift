import SwiftUI
import Combine

/// A notification the person made: what it says, how it looks and when it appears.
struct Custom: Codable, Equatable, Identifiable {
    enum When: String, Codable, CaseIterable { case once, daily, every, app, below, above, link
        var label: String { switch self { case .once: "Once"; case .daily: "At a time of day"; case .every: "Again and again"; case .app: "When an app opens"; case .below: "When the battery falls to"; case .above: "When the battery is charged to"; case .link: "Only from Shortcuts" } } }
    enum Go: String, Codable, CaseIterable { case nothing, link, app, page
        var label: String { switch self { case .nothing: "Nothing"; case .link: "A website"; case .app: "An app"; case .page: "A page of the notch" } } }
    var id = UUID().uuidString, on = true, title = "", detail = "", icon = "bell.fill", color = "", pill = false, size = 1.0, seconds = 6.0, stay = false, sound = ""
    /// `set` is when `date` was last chosen: a time that had already passed then is not a missed one.
    var when = When.daily, date = Date.distantPast, set = Date.distantPast, time = 9 * 60, to = 18 * 60, every = 60, days = [1, 2, 3, 4, 5, 6, 7], apps: [String] = [], percent = 80
    /// Empty means every mode, except those that hide names.
    var modes: [String] = []
    var go = Go.nothing, target = "", button = ""

    init() {}
    /// Missing or broken values fall back to the usual ones, so one of them never costs the whole list.
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        func get<V: Decodable>(_ k: CodingKeys, _ v: inout V) { if let x = try? c.decode(V.self, forKey: k) { v = x } }
        get(.id, &id); get(.on, &on); get(.title, &title); get(.detail, &detail); get(.icon, &icon); get(.color, &color); get(.pill, &pill); get(.size, &size); get(.seconds, &seconds); get(.stay, &stay); get(.sound, &sound)
        get(.when, &when); get(.date, &date); get(.set, &set); get(.time, &time); get(.to, &to); get(.every, &every); get(.days, &days); get(.apps, &apps); get(.percent, &percent); get(.modes, &modes); get(.go, &go); get(.target, &target); get(.button, &button)
    }

    static let icons = ["bell.fill", "drop.fill", "figure.walk", "eye.fill", "moon.fill", "sun.max.fill", "cup.and.saucer.fill", "fork.knife", "pills.fill", "heart.fill", "dumbbell.fill", "bed.double.fill", "alarm.fill", "calendar", "checkmark.circle.fill", "star.fill", "flag.fill", "bolt.fill", "battery.75percent", "gamecontroller.fill", "book.fill", "graduationcap.fill", "briefcase.fill", "phone.fill", "envelope.fill", "message.fill", "person.2.fill", "house.fill", "car.fill", "airplane", "cart.fill", "gift.fill", "pawprint.fill", "leaf.fill", "flame.fill", "music.note", "lightbulb.fill", "exclamationmark.triangle.fill"]
    static let sounds = ["Basso", "Blow", "Bottle", "Frog", "Funk", "Glass", "Hero", "Morse", "Ping", "Pop", "Purr", "Sosumi", "Submarine", "Tink"]
    /// An emoji or a letter instead of one of the Mac's symbols.
    static func isEmoji(_ icon: String) -> Bool { icon.unicodeScalars.first.map { !$0.isASCII } ?? false }
    /// Only web addresses. "example.com" is enough.
    static func web(_ s: String) -> URL? {
        let t = s.trimmingCharacters(in: .whitespaces); guard !t.isEmpty, let u = URL(string: t.contains("://") ? t : "https://" + t), ["http", "https"].contains(u.scheme?.lowercased()), u.host?.isEmpty == false else { return nil }
        return u
    }
    var link: String { "opennotch://notify/" + id }

    /// The next time a timed one is due after `t`.
    func next(after t: Date, cal: Calendar = .current) -> Date? {
        if when == .once { return date > set && date > t ? date : nil }
        guard when == .daily || when == .every else { return nil }
        let today = cal.startOfDay(for: t), gap = max(1, every), span = (to - time + 1440) % 1440
        for o in -1...8 { // from yesterday, because a repeat can run past midnight
            guard let day = cal.date(byAdding: .day, value: o, to: today), days.contains(cal.component(.weekday, from: day)), let start = cal.date(bySettingHour: time / 60 % 24, minute: time % 60, second: 0, of: day) else { continue }
            if start > t { return start }
            guard when == .every else { continue }
            let k = Int(t.timeIntervalSince(start) / Double(gap * 60)) + 1
            if k * gap <= (span == 0 ? 1439 : span) { return start.addingTimeInterval(Double(k * gap * 60)) }
        }
        return nil
    }
    /// Whether it is due now, having last looked at `seen`. A one-time one that was missed still counts; others are forgotten after 15 minutes.
    func due(seen: Date, now: Date, cal: Calendar = .current) -> Bool {
        if when == .once { return date > set && date <= now }
        return next(after: max(seen, now.addingTimeInterval(-900)), cal: cal).map { $0 <= now } ?? false
    }
    func crossed(from o: PowerReading, to n: PowerReading) -> Bool {
        when == .below ? !n.plugged && o.percent > percent && n.percent <= percent : when == .above && n.plugged && o.percent < percent && n.percent >= percent
    }
    func wanted(in m: Mode) -> Bool { modes.isEmpty ? !m.hideNames : modes.contains(m.id) }
    @MainActor var notice: Notice {
        let words = button.trimmingCharacters(in: .whitespaces)
        let act: NoticeAction? = switch go {
            case .link: Self.web(target).map { .open($0, words.isEmpty ? "Open" : words) }
            case .app: NSWorkspace.shared.urlForApplication(withBundleIdentifier: target).map { .open($0, words.isEmpty ? "Open" : words) }
            default: nil }
        return .init(event: .custom, icon: icon.isEmpty ? "bell.fill" : icon, tint: color.isEmpty ? Ink.accent : Color(hex: color), title: title.isEmpty ? T("Notification") : title, detail: detail, page: go == .page ? Page(rawValue: target) : nil, action: act,
                     seconds: stay ? 600 : max(1, seconds), own: .init(on: true, style: pill ? .pill : .ticks, sound: !sound.isEmpty, size: size), chime: sound)
    }
}

/// Shows the person's own notifications when they are due. One timer, set for the next one; everything else comes from the system.
@MainActor final class Customs {
    weak var notch: NotchState?
    var seen = Date.now
    private var timer: Timer?, bag = Set<AnyCancellable>(), battery: PowerReading?

    func start(_ power: PowerService, notch n: NotchState) {
        notch = n
        Prefs.shared.onChange.append { [weak self] old in
            guard let self, !(old.custom.isEmpty && Prefs.shared.c.custom.isEmpty) else { return }
            if old.custom != Prefs.shared.c.custom { self.seen = .now } // a changed time counts from now on
            self.check()
        }
        let w = NSWorkspace.shared.notificationCenter
        w.publisher(for: NSWorkspace.didWakeNotification).merge(with: NotificationCenter.default.publisher(for: .NSSystemClockDidChange), NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange))
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.check() }.store(in: &bag)
        w.publisher(for: NSWorkspace.didLaunchApplicationNotification).receive(on: RunLoop.main).sink { [weak self] n in
            if let id = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier { self?.opened(id) } }.store(in: &bag)
        power.$now.sink { [weak self] r in self?.charge(r) }.store(in: &bag)
        check()
    }
    private var ready: [Custom] { let m = Prefs.shared.mode; return Prefs.shared.c.custom.filter { $0.on && $0.wanted(in: m) } }
    func check(now: Date = .now) {
        let hits = ready.filter { $0.due(seen: seen, now: now) }; seen = now
        hits.forEach { notch?.show($0.notice) }
        let once = Set(hits.filter { $0.when == .once }.map(\.id))
        if !once.isEmpty { for i in Prefs.shared.c.custom.indices where once.contains(Prefs.shared.c.custom[i].id) { Prefs.shared.c.custom[i].on = false } }
        plan()
    }
    private func plan() {
        timer?.invalidate(); timer = nil
        guard let next = ready.compactMap({ $0.next(after: seen) }).min() else { return }
        let t = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
        t.tolerance = 1; RunLoop.main.add(t, forMode: .common); timer = t
    }
    func opened(_ app: String) { for n in ready where n.when == .app && n.apps.contains(app) { notch?.show(n.notice) } }
    func charge(_ r: PowerReading?) { defer { battery = r }; guard let o = battery, let r else { return }; for n in ready where n.crossed(from: o, to: r) { notch?.show(n.notice) } }
    /// `opennotch://notify/<id>`, for the Shortcuts app. A link can only show what the person made, never text of its own.
    @discardableResult func open(_ u: URL) -> Bool {
        guard u.host == "notify" else { return false }
        if let n = ready.first(where: { $0.id == u.lastPathComponent }) { notch?.show(n.notice) }
        return true
    }
}
