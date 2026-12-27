import SwiftUI
import IOBluetooth
import CoreBluetooth

/// Announces Bluetooth devices and external drives as they come and go. Driven by system events only.
@MainActor final class DevicesService: NSObject, ObservableObject {
    private weak var notch: NotchState?
    private var token: IOBluetoothUserNotification?, gone: [String: IOBluetoothUserNotification] = [:], ready = false, last: (text: String, at: Date)?

    func start(notch: NotchState) { self.notch = notch }
    private var on = false
    func set(on new: Bool) {
        if new, on, token == nil { listen() } // Bluetooth was allowed in the meantime
        guard new != on else { return }; on = new
        guard new else { NSWorkspace.shared.notificationCenter.removeObserver(self); token?.unregister(); token = nil; gone.values.forEach { $0.unregister() }; gone = [:]; ready = false; return }
        let c = NSWorkspace.shared.notificationCenter
        c.addObserver(self, selector: #selector(mounted), name: NSWorkspace.didMountNotification, object: nil)
        c.addObserver(self, selector: #selector(unmounted), name: NSWorkspace.didUnmountNotification, object: nil)
        listen()
    }
    /// Only once Bluetooth is allowed: asking belongs to setup.
    private func listen() {
        guard CBManager.authorization == .allowedAlways else { return }
        // Devices that are already connected report in at once; stay quiet about those.
        token = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(connected(_:device:)))
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.ready = true }
    }
    @objc private func connected(_ n: IOBluetoothUserNotification, device d: IOBluetoothDevice) {
        let key = d.addressString ?? d.name ?? ""
        gone[key]?.unregister(); gone[key] = d.register(forDisconnectNotification: self, selector: #selector(disconnected(_:device:)))
        guard ready else { return }
        // Headphones report their battery a moment after connecting.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard d.isConnected() else { return }
            let b = Self.battery(d)
            self?.say(.init(event: .deviceOn, icon: Self.symbol(d), tint: b.map { PowerService.tint($0) } ?? Ink.blue, title: d.name ?? T("Bluetooth device"), detail: T("Connected"), level: b.map { Double($0) / 100 }))
        }
    }
    @objc private func disconnected(_ n: IOBluetoothUserNotification, device d: IOBluetoothDevice) {
        n.unregister(); gone[d.addressString ?? d.name ?? ""] = nil
        say(.init(event: .deviceOff, icon: Self.symbol(d), tint: Ink.second, title: d.name ?? T("Bluetooth device"), detail: T("Disconnected"), seconds: 2.5))
    }
    @objc private func mounted(_ n: Notification) { drive(n, "Connected") }
    @objc private func unmounted(_ n: Notification) { drive(n, "Ejected") }
    private func drive(_ n: Notification, _ what: String) {
        guard let u = n.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL, u.path.hasPrefix("/Volumes/") else { return }
        say(.init(event: .drive, icon: "externaldrive.fill", tint: Ink.blue, title: n.userInfo?[NSWorkspace.localizedVolumeNameUserInfoKey] as? String ?? u.lastPathComponent, detail: T(what), seconds: 2.5))
    }
    /// The same news twice within a few seconds is said once.
    private func say(_ n: Notice) {
        let text = n.title + n.detail
        if let last, last.text == text, last.at.timeIntervalSinceNow > -5 { return }
        last = (text, .now); notch?.show(n)
    }
    /// Lowest charge a device reports, for earbuds the emptier one. Not public API, so each getter is looked up first.
    private static func battery(_ d: IOBluetoothDevice) -> Int? {
        func get(_ name: String) -> Int? {
            let s = NSSelectorFromString(name)
            guard d.responds(to: s), let m = class_getInstanceMethod(type(of: d), s) else { return nil }
            typealias F = @convention(c) (AnyObject, Selector) -> UInt8
            let v = Int(unsafeBitCast(method_getImplementation(m), to: F.self)(d, s)); return (1...100).contains(v) ? v : nil
        }
        return [get("batteryPercentLeft"), get("batteryPercentRight")].compactMap { $0 }.min() ?? get("batteryPercentSingle") ?? get("batteryPercentCombined")
    }
    private static func symbol(_ d: IOBluetoothDevice) -> String { symbol(major: Int(d.deviceClassMajor), minor: Int(d.deviceClassMinor), name: d.name ?? "") }
    nonisolated static func symbol(major: Int, minor: Int, name: String) -> String {
        let n = name.lowercased()
        if n.contains("airpods pro") { return "airpods.pro" }; if n.contains("airpods max") { return "airpods.max" }; if n.contains("airpods") { return "airpods" }
        if n.contains("buds") { return "earbuds" }; if n.contains("dualsense") || n.contains("controller") { return "gamecontroller.fill" }
        if n.contains("keyboard") { return "keyboard.fill" }; if n.contains("trackpad") { return "rectangle.and.hand.point.up.left.fill" }; if n.contains("mouse") { return "computermouse.fill" }
        switch major {
        case 1: return "laptopcomputer"; case 2: return "iphone"
        case 4: return [5, 7, 8].contains(minor) ? "hifispeaker.fill" : "headphones"
        case 5: return minor & 0x10 != 0 ? "keyboard.fill" : minor & 0x20 != 0 ? "computermouse.fill" : "gamecontroller.fill"
        default: return "wave.3.right"
        }
    }
}
