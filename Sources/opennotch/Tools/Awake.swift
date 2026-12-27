import SwiftUI
import IOKit.pwr_mgt

/// Keeps the Mac from sleeping: for exact minutes, until a time, or until switched off.
@MainActor final class Awake: ObservableObject {
    @Published private(set) var on = false
    /// Nil while on means "always".
    @Published private(set) var until: Date?
    private var id = IOPMAssertionID(0), timer: Timer?, byMode = false
    func start(minutes: Int? = nil) { begin(minutes.map { Date.now.addingTimeInterval(Double($0) * 60) }) }
    func start(until d: Date) { begin(d <= .now ? Calendar.current.date(byAdding: .day, value: 1, to: d) : d) }
    private func begin(_ end: Date?) {
        stop()
        let kind = Prefs.shared.c.awakeDisplay ? kIOPMAssertionTypePreventUserIdleDisplaySleep : kIOPMAssertionTypePreventUserIdleSystemSleep
        guard IOPMAssertionCreateWithName(kind as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "opennotch keep awake" as CFString, &id) == kIOReturnSuccess else { NSSound.beep(); return }
        on = true; until = end
        if let end { let t = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.stop() } }; RunLoop.main.add(t, forMode: .common); timer = t }
    }
    func stop() { timer?.invalidate(); timer = nil; if on { IOPMAssertionRelease(id) }; on = false; until = nil; byMode = false }
    /// Modes such as Presenting keep the Mac awake while they last, without touching a choice made by hand.
    func follow(_ m: Mode) { if m.awake, !on { begin(nil); byMode = true } else if !m.awake, byMode { stop() } }
}
