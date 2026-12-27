import SwiftUI
import IOKit.ps

struct PowerReading: Equatable {
    var percent: Int, plugged: Bool, charging: Bool, full: Bool, minutes: Int?   // minutes to full or to empty
    var level: Double { Double(percent) / 100 }
}

/// Battery and charger. macOS calls us when something changes; nothing is polled.
@MainActor final class PowerService: ObservableObject {
    @Published private(set) var now: PowerReading?
    /// Low Power Mode or a nearly empty battery: opennotch then stops decorative motion.
    @Published private(set) var saving = false
    /// Worth a permanent place in the closed notch.
    var critical: Bool { now.map { !$0.plugged && $0.percent <= 10 } ?? false }
    private weak var notch: NotchState?
    private var source: CFRunLoopSource?, observer: NSObjectProtocol?

    func start(notch: NotchState) { self.notch = notch }
    func set(on: Bool) {
        guard on != (source != nil) else { return }
        guard on else { if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }; source = nil; if let observer { NotificationCenter.default.removeObserver(observer) }; observer = nil; now = nil; saving = false; return }
        read()
        let me = Unmanaged.passUnretained(self).toOpaque()
        source = IOPSNotificationCreateRunLoopSource({ c in
            guard let c else { return }
            let me = Unmanaged<PowerService>.fromOpaque(c).takeUnretainedValue()
            MainActor.assumeIsolated { me.read() }
        }, me)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
        observer = NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.updateSaving() } }
    }
    private func read() {
        guard let new = Self.current(), new != now else { return }
        let old = now; now = new; updateSaving()
        if let old, let n = Self.notice(from: old, to: new, marks: Prefs.shared.c.lowMarks) { notch?.show(n) }
    }
    private func updateSaving() {
        let s = ProcessInfo.processInfo.isLowPowerModeEnabled || (now.map { !$0.plugged && $0.percent <= 20 } ?? false)
        if s != saving { saving = s }
    }
    private static func current() -> PowerReading? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for p in list {
            guard let d = IOPSGetPowerSourceDescription(blob, p)?.takeUnretainedValue() as? [String: Any], d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let c = d[kIOPSCurrentCapacityKey] as? Int, let m = d[kIOPSMaxCapacityKey] as? Int, m > 0 else { continue }
            let plugged = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue, charging = d[kIOPSIsChargingKey] as? Bool ?? false
            let t = d[plugged ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int ?? -1
            let percent = min(100, Int((Double(c) / Double(m) * 100).rounded()))
            return .init(percent: percent, plugged: plugged, charging: charging, full: plugged && (d[kIOPSIsChargedKey] as? Bool ?? false || percent == 100), minutes: t > 0 ? t : nil)
        }
        return nil
    }
    /// What to say about a change, if anything.
    nonisolated static func notice(from o: PowerReading, to n: PowerReading, marks: [Int] = [20, 10, 5]) -> Notice? {
        func left(_ s: String) -> String { n.minutes.map { T("%@ " + s, length($0)) } ?? "" }
        if n.plugged != o.plugged {
            return n.plugged ? .init(event: n.full ? .full : .plugged, icon: "bolt.fill", tint: Ink.green, title: T(n.full ? "Fully charged" : "Charging"), detail: n.full ? "" : left("to full"), level: n.level)
                : .init(event: .unplugged, icon: symbol(n.percent), tint: tint(n.percent), title: T("On battery"), detail: left("left"), level: n.level)
        }
        if n.full && !o.full { return .init(event: .full, icon: "bolt.fill", tint: Ink.green, title: T("Fully charged"), level: 1) }
        guard !n.plugged, let mark = marks.sorted().first(where: { n.percent <= $0 }), o.percent > mark else { return nil }
        return .init(event: .low, icon: symbol(n.percent), tint: tint(n.percent), title: T(mark >= 40 ? "Battery at %@" : mark <= 5 ? "Plug in now" : "Battery low", "\(n.percent)%"), detail: left("left"), level: n.level, seconds: mark <= 10 ? 7 : 4)
    }
    nonisolated static func tint(_ p: Int) -> Color { p <= 10 ? Ink.red : p <= 20 ? Ink.amber : Ink.text }
    nonisolated static func symbol(_ p: Int) -> String { p <= 12 ? "battery.0percent" : p <= 37 ? "battery.25percent" : p <= 62 ? "battery.50percent" : p <= 87 ? "battery.75percent" : "battery.100percent" }
    nonisolated static func length(_ m: Int) -> String { m < 60 ? "\(m) min" : m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min" }
}
