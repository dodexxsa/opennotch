import SwiftUI
import CoreWLAN

/// Switches modes by app, time, Wi-Fi or power. Driven by system events and one timer set for the next time change.
@MainActor final class Automation {
    private static weak var live: Automation?
    private weak var model: AppModel?
    private var clock: Timer?, front = "", override: String?? = nil
    static func handPicked() { live?.held() }
    /// A mode picked by hand stays until the trigger that would have changed it ends.
    private func held() { override = .some(match()) }

    func start(_ m: AppModel) {
        model = m; Self.live = self; front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        let w = NSWorkspace.shared.notificationCenter
        w.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let id = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier ?? ""
            MainActor.assumeIsolated { guard let self, id != Bundle.main.bundleIdentifier else { return }; self.front = id; self.check() }
        }
        w.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
        Prefs.shared.onChange.append { [weak self] old in if old.modes.map(\.triggers) != Prefs.shared.c.modes.map(\.triggers) { self?.check() } }
        check()
    }
    func check() {
        let hit = match()
        if let o = override { if o == hit { schedule(); return }; override = nil }
        if Prefs.shared.automatic != hit { Prefs.shared.automatic = hit }
        schedule()
    }
    private func match() -> String? {
        let ssid = Prefs.shared.c.modes.contains { $0.triggers.on && !$0.triggers.wifi.isEmpty } ? CWWiFiClient.shared().interface()?.ssid() ?? "" : ""
        return Self.match(Prefs.shared.c.modes, front: front, game: model?.steam.playing != nil, now: .now, wifi: ssid, plugged: model?.power.now?.plugged ?? true)
    }
    nonisolated static func match(_ modes: [Mode], front: String, game: Bool, now: Date, wifi: String, plugged: Bool, cal: Calendar = .current) -> String? {
        let p = cal.dateComponents([.hour, .minute, .weekday], from: now), m = (p.hour ?? 0) * 60 + (p.minute ?? 0), day = p.weekday ?? 1
        return modes.first { x in
            let t = x.triggers; guard t.on else { return false }
            if t.apps.contains(front) || (game && t.apps.contains("com.valvesoftware.steam.game")) { return true }
            if t.timed, t.from != t.to {
                if t.from < t.to { if t.days.contains(day), m >= t.from, m < t.to { return true } }
                else if (m >= t.from && t.days.contains(day)) || (m < t.to && t.days.contains(day == 1 ? 7 : day - 1)) { return true } // over midnight, counted by the evening
            }
            return (!t.wifi.isEmpty && t.wifi == wifi) || (t.power == "plugged" && plugged) || (t.power == "battery" && !plugged)
        }?.id
    }
    private func schedule() {
        clock?.invalidate(); clock = nil
        let marks = Prefs.shared.c.modes.filter { $0.triggers.on && $0.triggers.timed }.flatMap { [$0.triggers.from, $0.triggers.to] }
        let next = marks.compactMap { Calendar.current.nextDate(after: .now, matching: DateComponents(hour: $0 / 60, minute: $0 % 60), matchingPolicy: .nextTime) }.min()
        guard let next else { return }
        let t = Timer(fire: next.addingTimeInterval(1), interval: 0, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
        t.tolerance = 5; RunLoop.main.add(t, forMode: .common); clock = t
    }
}
