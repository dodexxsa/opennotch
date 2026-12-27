import SwiftUI

enum TimerState: String { case idle, running, paused, finished }

/// The ruler's non-linear scale: 27 ticks, all on whole minutes. One per minute to 15, then every 3 to 30, then every 5 to 60.
/// Any whole minute can be chosen, also between two ticks.
enum TimerScale {
    static let last = 26
    static let labels: [(tick: Int, text: String)] = [(0, "0"), (5, "5"), (10, "10"), (15, "15"), (20, "30"), (23, "45"), (26, "60")]
    /// Ruler position (0...26, fractional allowed) to minutes.
    static func minutes(at p: Double) -> Double {
        let p = min(max(p, 0), Double(last))
        return p <= 15 ? p : p <= 20 ? 15 + (p - 15) * 3 : 30 + (p - 20) * 5
    }
    /// Minutes to ruler position (0...26).
    static func position(of m: Double) -> Double {
        let m = min(max(m, 0), 60)
        return m <= 15 ? m : m <= 30 ? 15 + (m - 15) / 3 : 20 + (m - 30) / 5
    }
    /// The nearest whole minute the timer can be set to.
    static func whole(_ m: Double) -> Double { min(60, max(1, m.rounded())) }
}

/// Counts down to an end date, so sleep and relaunches do not disturb it.
@MainActor final class TimerService: ObservableObject {
    @Published var state: TimerState = .idle
    /// The length chosen on the ruler, in seconds.
    @Published var duration: Double = 15 * 60 { didSet { if state == .idle { remaining = duration } } }
    @Published var remaining: Double = 15 * 60
    /// Length of the current run. Differs from `duration` after "+5 min".
    @Published private(set) var total: Double = 15 * 60
    /// 1 at the start, 0 at the end.
    var fraction: Double { total > 0 ? min(1, max(0, remaining / total)) : 0 }
    /// Time left as m:ss, or h:mm:ss from one hour.
    var text: String { Self.format(remaining) }

    private let defaults: UserDefaults
    private var end = Date.distantPast, ticker: Timer?, dismiss: Timer?, chime: Timer?, wake: NSObjectProtocol?
    private let sound = Chime.silent ? nil : NSSound(named: "Glass")
    /// Focus sessions take over at the end by returning true.
    var ended: () -> Bool = { false }, cancelled: () -> Void = {}
    func run(minutes: Double) { run(minutes * 60, total: minutes * 60) }
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    nonisolated static func format(_ s: Double) -> String {
        let n = max(0, Int(s.rounded(.up)))
        return n >= 3600 ? String(format: "%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60) : String(format: "%d:%02d", n / 60, n % 60)
    }

    func start() {          // app launch: restore a timer that was running
        if wake == nil {
            wake = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() } }
        }
        if let d = defaults.object(forKey: "timer.duration") as? Double, d >= 60, d <= 3600 { duration = TimerScale.whole(d / 60) * 60 }
        guard let s = defaults.string(forKey: "timer.state").flatMap(TimerState.init), let t = defaults.object(forKey: "timer.total") as? Double, t > 0 else { return }
        switch s {
        case .running:
            guard let e = defaults.object(forKey: "timer.end") as? Date else { return }
            // One that ended long ago, while opennotch was not running, is old news.
            if e.timeIntervalSinceNow < -300 { cancel() } else { total = t; end = e; state = .running; tick() }
        case .paused:
            guard let r = defaults.object(forKey: "timer.remaining") as? Double, r > 0 else { return }
            total = t; state = .paused; remaining = r
        case .idle, .finished: break
        }
    }
    func begin() { guard duration > 0 else { return }; run(duration, total: duration) }
    func pause() {
        guard state == .running else { return }
        ticker?.invalidate(); remaining = max(0.01, end.timeIntervalSinceNow); state = .paused; save()
    }
    func resume() { guard state == .paused else { return }; run(remaining, total: total) }
    /// Stops the timer, or dismisses a finished one.
    func cancel() {
        [ticker, dismiss, chime].forEach { $0?.invalidate() }; sound?.stop()
        state = .idle; remaining = duration; total = duration; save(); cancelled()
    }
    /// Snooze: another few minutes after the timer has finished.
    func extend(minutes: Double = 5) { run(minutes * 60, total: minutes * 60) }

    private func run(_ seconds: Double, total t: Double) {
        [dismiss, chime].forEach { $0?.invalidate() }; sound?.stop()
        total = t; end = Date.now.addingTimeInterval(seconds); state = .running; save(); tick()
    }
    /// One-shot timers that land on whole seconds of the time left.
    private func tick() {
        guard state == .running else { return }
        ticker?.invalidate()
        let r = end.timeIntervalSinceNow
        guard r > 0.005 else { finish(); return }
        remaining = r
        var wait = r - r.rounded(.down); if wait < 0.01 { wait += 1 }
        let t = Timer(timeInterval: wait, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        t.tolerance = 0.02; RunLoop.main.add(t, forMode: .common); ticker = t
    }
    private func finish() {
        if ended() { sound?.play(); return }
        remaining = 0; state = .finished; save(); let length = Self.format(total)
        AppModel.shared.notch.show(.init(event: .timer, icon: "timer", tint: Ink.amber, title: T("Time is up"), detail: length, page: .timer, seconds: 6))
        sound?.play(); var left = 4
        chime = Timer.scheduledTimer(withTimeInterval: 1.6, repeats: true) { [weak self] t in
            MainActor.assumeIsolated { left -= 1; if left <= 0 { t.invalidate() } else { self?.sound?.stop(); self?.sound?.play() } } }
        dismiss = Timer.scheduledTimer(withTimeInterval: 60, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { if self?.state == .finished { self?.cancel() } } }
    }
    private func save() {
        defaults.set(state.rawValue, forKey: "timer.state"); defaults.set(duration, forKey: "timer.duration")
        defaults.set(total, forKey: "timer.total"); defaults.set(end, forKey: "timer.end"); defaults.set(remaining, forKey: "timer.remaining")
    }
}
