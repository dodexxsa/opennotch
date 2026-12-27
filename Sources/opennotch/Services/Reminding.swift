import SwiftUI
import Combine

/// Finds the link to join a call in an event.
enum MeetingLink {
    private static let known = try! NSRegularExpression(pattern: #"https://(?:[\w.-]+\.)?(?:zoom\.us/(?:j|my|w|s)/|zoomgov\.com/j/|meet\.google\.com/[a-z]|teams\.microsoft\.com/(?:l/meetup-join|meet)/|teams\.live\.com/meet/|webex\.com/|facetime\.apple\.com/join|whereby\.com/|meet\.jit\.si/|gotomeet(?:ing)?\.(?:com|me)/|chime\.aws/)[^\s<>"'\])]*"#, options: .caseInsensitive)
    static func find(_ parts: [String?]) -> URL? {
        for s in parts.compactMap({ $0 }) { let ns = s as NSString
            if let m = known.firstMatch(in: s, range: .init(location: 0, length: ns.length)) { return URL(string: ns.substring(with: m.range).trimmingCharacters(in: CharacterSet(charactersIn: ".,;"))) } }
        return nil
    }
}
/// Announces each event once, some minutes before it starts. One timer, set for the next one.
@MainActor final class Meetings {
    private weak var notch: NotchState?
    private var timer: Timer?, said = Set<String>(), bag: AnyCancellable?, events: [CalEvent] = []
    func start(_ c: CalendarService, notch n: NotchState) { notch = n; bag = c.$today.removeDuplicates().sink { [weak self] e in self?.events = e; self?.plan() } }
    func plan() {
        timer?.invalidate(); let lead = Double(Prefs.shared.c.meetingMinutes) * 60
        guard let e = events.filter({ !$0.allDay && $0.start > .now && !said.contains($0.id) }).min(by: { $0.start < $1.start }) else { return }
        let wait = e.start.timeIntervalSinceNow - lead
        if wait > 0 { let t = Timer(timeInterval: wait, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.plan() } }; t.tolerance = 2; RunLoop.main.add(t, forMode: .common); timer = t; return }
        said.insert(e.id); notch?.show(Self.notice(e)); plan()
    }
    static func notice(_ e: CalEvent, now: Date = .now) -> Notice {
        let m = max(0, Int(ceil(e.start.timeIntervalSince(now) / 60))), hide = Prefs.shared.mode.hideNames
        return .init(event: .meeting, icon: e.link == nil ? "calendar" : "video.fill", tint: Ink.blue, title: hide ? T("Next event") : e.title, detail: m == 0 ? T("Starts now") : T("Starts in %@ min", "\(m)"), page: .calendar, action: e.link.map { .open($0, "Join") }, seconds: e.link == nil ? 6 : 12)
    }
}
/// Says so before rain begins, from the 15 minute forecast that comes with the weather.
@MainActor final class RainAlert {
    private weak var notch: NotchState?
    private var timer: Timer?, said = Date.distantPast, bag: AnyCancellable?, rain: Date?
    func start(_ w: WeatherService, notch n: NotchState) { notch = n; bag = w.$now.map { $0?.rain }.removeDuplicates().sink { [weak self] r in self?.rain = r; self?.plan() } }
    func plan() {
        timer?.invalidate(); guard let rain, rain > .now, said.timeIntervalSinceNow < -7200 else { return }
        let wait = rain.timeIntervalSinceNow - Double(Prefs.shared.c.rainMinutes) * 60
        if wait > 0 { let t = Timer(timeInterval: wait, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.plan() } }; t.tolerance = 20; RunLoop.main.add(t, forMode: .common); timer = t; return }
        said = .now; notch?.show(.init(event: .rain, icon: "cloud.rain.fill", tint: Ink.blue, title: T("Rain in %@ min", "\(max(1, Int((rain.timeIntervalSinceNow / 60).rounded())))"), detail: T("Take an umbrella"), seconds: 6))
    }
    /// The first quarter hour with rain, unless it already rains.
    nonisolated static func next(_ times: [Double], _ amounts: [Double?], now: Date = .now) -> Date? {
        let n = now.timeIntervalSince1970, all = zip(times, amounts).map { ($0, $1 ?? 0) }
        if let c = all.last(where: { $0.0 <= n }), c.1 >= 0.1 { return nil }
        return all.first { $0.0 > n && $0.0 < n + 3 * 3600 && $0.1 >= 0.1 }.map { Date(timeIntervalSince1970: $0.0) }
    }
}

/// Work, break and long break in rounds. It drives the ordinary timer, so the ring in the closed notch and restarts work the same.
@MainActor final class FocusService: ObservableObject {
    enum Phase: String { case off, work, rest, longRest
        var label: String { switch self { case .off: "Focus"; case .work: "Focus"; case .rest: "Break"; case .longRest: "Long break" } } }
    @Published private(set) var phase = Phase.off { didSet { store.set(phase.rawValue, forKey: "focus.phase") } }
    @Published private(set) var round = 1 { didSet { store.set(round, forKey: "focus.round") } }
    @Published private(set) var today = 0
    private weak var timer: TimerService?, notch: NotchState?
    private let store: UserDefaults
    init(store: UserDefaults = .standard) { self.store = store }
    func start(_ t: TimerService, notch n: NotchState) {
        timer = t; notch = n; count(0)
        t.ended = { [weak self] in self?.next() ?? false }; t.cancelled = { [weak self] in self?.phase = .off }
        if t.state == .running || t.state == .paused { round = max(1, store.integer(forKey: "focus.round")); phase = Phase(rawValue: store.string(forKey: "focus.phase") ?? "") ?? .off } else { phase = .off }
    }
    func begin() { round = 1; go(.work) }
    func stop() { timer?.cancel(); phase = .off }
    func skip() { _ = next(skipped: true) }
    private func go(_ p: Phase) { let c = Prefs.shared.c; phase = p; timer?.run(minutes: Double(max(1, p == .work ? c.work : p == .rest ? c.rest : c.longRest))) }
    private func count(_ n: Int) { let day = Calendar.current.startOfDay(for: .now); if store.object(forKey: "focus.day") as? Date != day { store.set(day, forKey: "focus.day"); store.set(0, forKey: "focus.count") }; let v = store.integer(forKey: "focus.count") + n; store.set(v, forKey: "focus.count"); if today != v { today = v } }
    nonisolated static func after(_ p: Phase, round: Int, rounds: Int) -> (Phase, Int) { switch p { case .off: (.off, 1); case .work: round >= rounds ? (.longRest, round) : (.rest, round); case .rest: (.work, round + 1); case .longRest: (.work, 1) } }
    /// True when a focus session was running and the next part has begun.
    @discardableResult private func next(skipped: Bool = false) -> Bool {
        guard phase != .off else { return false }
        if phase == .work, !skipped { count(1); AppModel.shared.pet.cheer() }
        let (p, r) = Self.after(phase, round: round, rounds: max(1, Prefs.shared.c.rounds)); round = r; go(p); let c = Prefs.shared.c
        if !skipped { notch?.show(.init(event: .focus, icon: p == .work ? "target" : "cup.and.saucer.fill", tint: Ink.accent, title: T(p == .work ? "Back to focus" : p == .rest ? "Time for a break" : "Time for a long break"), detail: T("%@ min", "\(p == .work ? c.work : p == .rest ? c.rest : c.longRest)"), page: .timer, seconds: 6)) }
        return true
    }
}
