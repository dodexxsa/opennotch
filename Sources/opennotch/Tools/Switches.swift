import SwiftUI
import CoreWLAN
import CoreAudio
import CoreBluetooth

enum QuickSwitch: String, CaseIterable, Identifiable { case dark, wifi, bluetooth, mic, night, desktop, saver, displayOff, lock
    var id: String { rawValue }
    var label: String { switch self { case .dark: "Dark mode"; case .wifi: "Wi-Fi"; case .bluetooth: "Bluetooth"; case .mic: "Mute microphone"; case .night: "Night Shift"; case .desktop: "Hide desktop icons"; case .saver: "Screen saver"; case .displayOff: "Screen off"; case .lock: "Lock" } }
    var icon: String { switch self { case .dark: "circle.lefthalf.filled"; case .wifi: "wifi"; case .bluetooth: "wave.3.right"; case .mic: "mic.slash.fill"; case .night: "moon.haze.fill"; case .desktop: "eye.slash"; case .saver: "play.tv"; case .displayOff: "display"; case .lock: "lock.fill" } }
}
/// Several of these have no public API, so each function is looked up first and the switch is left out where it is missing.
@MainActor enum SwitchBoard {
    private static func sym<F>(_ lib: String, _ n: String, _ t: F.Type) -> F? { dlopen(lib, RTLD_LAZY).flatMap { dlsym($0, n) }.map { unsafeBitCast($0, to: t) } }
    private static let sky = "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", bt = "/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth"
    private static let getDark = sym(sky, "SLSGetAppearanceThemeLegacy", (@convention(c) () -> Bool).self), setDark = sym(sky, "SLSSetAppearanceThemeLegacy", (@convention(c) (Bool) -> Void).self)
    private static let getBT = sym(bt, "IOBluetoothPreferenceGetControllerPowerState", (@convention(c) () -> Int32).self), setBT = sym(bt, "IOBluetoothPreferenceSetControllerPowerState", (@convention(c) (Int32) -> Void).self)
    private static let lockNow = sym("/System/Library/PrivateFrameworks/login.framework/login", "SACLockScreenImmediate", (@convention(c) () -> Int32).self)
    private static let night: NSObject? = { dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY); return (NSClassFromString("CBBlueLightClient") as? NSObject.Type)?.init() }()
    private static var nightOn: Bool? {
        guard let n = night else { return nil }; let s = NSSelectorFromString("getBlueLightStatus:"); guard n.responds(to: s), let m = class_getInstanceMethod(type(of: n), s) else { return nil }
        var b = [UInt8](repeating: 0, count: 64); typealias F = @convention(c) (AnyObject, Selector, UnsafeMutableRawPointer) -> Bool
        return b.withUnsafeMutableBytes { unsafeBitCast(method_getImplementation(m), to: F.self)(n, s, $0.baseAddress!) } ? b[1] != 0 : nil
    }
    /// Even reading the state counts as using Bluetooth, so it waits until that is allowed.
    private static var btAllowed: Bool { CBManager.authorization == .allowedAlways }
    private static let manager = "com.apple.WindowManager" as CFString, hide = "StandardHideDesktopIcons" as CFString

    static func works(_ q: QuickSwitch) -> Bool { switch q { case .dark: getDark != nil && setDark != nil; case .wifi: CWWiFiClient.shared().interface() != nil; case .bluetooth: getBT != nil && setBT != nil; case .mic: LevelsAudio.settable(SoundDevices.input, micMute) || LevelsAudio.settable(SoundDevices.input, micLevel); case .night: nightOn != nil; case .lock: lockNow != nil; default: true } }
    /// Nil for buttons that only do something once.
    static func state(_ q: QuickSwitch) -> Bool? { switch q { case .dark: getDark?(); case .wifi: CWWiFiClient.shared().interface()?.powerOn(); case .bluetooth: btAllowed ? getBT.map { $0() == 1 } : false; case .mic: micMuted; case .night: nightOn; case .desktop: CFPreferencesCopyAppValue(hide, manager) as? Bool ?? false; default: nil } }
    static func flip(_ q: QuickSwitch) {
        switch q {
        case .dark: setDark?(!(getDark?() ?? false))
        case .wifi: if let i = CWWiFiClient.shared().interface() { do { try i.setPower(!i.powerOn()) } catch { NSSound.beep() } }
        case .bluetooth: if btAllowed { setBT?(getBT?() == 1 ? 0 : 1) } else { Permission.bluetooth.request() }
        case .mic: muteMic(!micMuted)
        case .night: if let n = night, let on = nightOn, let m = class_getInstanceMethod(type(of: n), NSSelectorFromString("setEnabled:")) { typealias F = @convention(c) (AnyObject, Selector, Bool) -> Bool; _ = unsafeBitCast(method_getImplementation(m), to: F.self)(n, NSSelectorFromString("setEnabled:"), !on) }
        case .desktop: CFPreferencesSetAppValue(hide, !(state(.desktop) ?? false) as CFBoolean, manager); CFPreferencesAppSynchronize(manager)
        case .saver: NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Library/CoreServices/ScreenSaverEngine.app"))
        case .displayOff: let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset"); p.arguments = ["displaysleepnow"]; try? p.run()
        case .lock: _ = lockNow?() }
    }
    private static let micMute = SoundDevices.address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput), micLevel = SoundDevices.address(kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyScopeInput)
    private static var micMuted: Bool { let d = SoundDevices.input; if LevelsAudio.settable(d, micMute) { return LevelsAudio.get(d, micMute, UInt32(0)) == 1 }; return LevelsAudio.get(d, micLevel, Float32(1)) == 0 }
    private static func muteMic(_ on: Bool) {
        let d = SoundDevices.input; if LevelsAudio.settable(d, micMute) { _ = LevelsAudio.set(d, micMute, UInt32(on ? 1 : 0)); return }
        let k = "micLevel"; if on { UserDefaults.standard.set(LevelsAudio.get(d, micLevel, Float32(0.7)) ?? 0.7, forKey: k) }
        _ = LevelsAudio.set(d, micLevel, on ? Float32(0) : max(0.1, UserDefaults.standard.object(forKey: k) as? Float ?? 0.7))
    }
}
