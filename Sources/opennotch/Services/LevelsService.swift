import SwiftUI
import Combine
import CoreAudio

@MainActor final class LevelsService: ObservableObject {
    @Published var volume: Double = 0   // 0...1
    @Published var muted = false
    @Published var brightness: Double = 0
    /// True while the keys still belong to macOS because Accessibility has not been allowed.
    @Published var needsAccessibility = false
    /// False when the output (HDMI, some interfaces) has no software volume, or no built-in display is on.
    @Published private(set) var canSetVolume = false
    @Published private(set) var canSetBrightness = false

    private weak var notch: NotchState?
    private var device = AudioObjectID(kAudioObjectUnknown), display: CGDirectDisplayID?, canMute = false, locked = false
    private var ownVolumeChange = Date.distantPast, access: Timer?, bag = Set<AnyCancellable>()
    private lazy var tap = LevelsTap(onPress: { [weak self] p in DispatchQueue.main.async { self?.press(p) } },
                                     onDisabled: { [weak self] in DispatchQueue.main.async { self?.checkAccess() } })

    func start(notch: NotchState) {
        self.notch = notch
        listen(AudioObjectID(kAudioObjectSystemObject), LevelsAudio.defaultOutput, true)
        followDevice(); findDisplay()
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .merge(with: NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidWakeNotification))
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.findDisplay(); self?.readVolume() }.store(in: &bag)
        // Brightness also moves by itself (ambient light), so read it again whenever it may be on show.
        notch.$mode.filter { $0 == .open }.sink { [weak self] _ in self?.readBrightness() }.store(in: &bag)
        let d = DistributedNotificationCenter.default()
        d.publisher(for: .init("com.apple.screenIsLocked")).receive(on: DispatchQueue.main).sink { [weak self] _ in self?.locked = true; self?.publishAbilities() }.store(in: &bag)
        d.publisher(for: .init("com.apple.screenIsUnlocked")).receive(on: DispatchQueue.main).sink { [weak self] _ in self?.locked = false; self?.publishAbilities() }.store(in: &bag)
        // Keys must go back to macOS at once when Accessibility is taken away: a tap that may no longer work can hold up all typing.
        d.publisher(for: .init("com.apple.accessibility.api")).delay(for: .seconds(0.3), scheduler: DispatchQueue.main).sink { [weak self] _ in self?.checkAccess() }.store(in: &bag)
    }
    private var on = false
    /// Off, or both pop-ups switched off: the keys go to macOS as usual.
    func set(on new: Bool) { publishAbilities(); guard new != on else { return }; on = new; if new { checkAccess() } else { access?.invalidate(); access = nil; tap.uninstall(); needsAccessibility = false } }

    // MARK: Changing levels

    func setVolume(_ v: Double) {
        let v = min(1, max(0, v))
        ownVolumeChange = Date()
        guard LevelsAudio.set(device, LevelsAudio.volume, Float32(v)) else { return followDevice() }
        if muted, LevelsAudio.set(device, LevelsAudio.mute, UInt32(0)) { muted = false }
        volume = v
    }
    func toggleMute() {
        guard LevelsAudio.set(device, LevelsAudio.mute, UInt32(muted ? 0 : 1)) else { return followDevice() }
        muted.toggle()
    }
    func setBrightness(_ v: Double) {
        let v = min(1, max(0, v))
        guard let display, LevelsDisplay.write(display, v) else { return findDisplay() }
        brightness = v
    }
    /// The next of 16 (or 64) even steps, also when the level sits between two.
    nonisolated static func step(_ v: Double, up: Bool, fine: Bool) -> Double {
        let n = fine ? 64.0 : 16.0, s = v * n
        return min(1, max(0, (up ? floor(s + 0.2) + 1 : ceil(s - 0.2) - 1) / n))
    }
    private func press(_ p: LevelsTap.Press) {
        switch p.key {
        case .volumeUp, .volumeDown:
            readVolume(tolerance: 0.012); setVolume(Self.step(volume, up: p.key == .volumeUp, fine: p.fine)); feedback(); notch?.showHUD(.volume)
        case .mute:
            if !p.isRepeat { toggleMute() }; notch?.showHUD(.volume)
        case .brightnessUp, .brightnessDown:
            readBrightness(); setBrightness(Self.step(brightness, up: p.key == .brightnessUp, fine: p.fine)); notch?.showHUD(.brightness)
        }
    }
    /// The soft tick macOS plays, for people who turned on "Play feedback when volume is changed".
    private lazy var tick = Chime.silent ? nil : NSSound(contentsOfFile: "/System/Library/LoginPlugins/BezelServices.loginPlugin/Contents/Resources/volume.aiff", byReference: true)
    private func feedback() { if UserDefaults.standard.integer(forKey: "com.apple.sound.beep.feedback") == 1 { tick?.stop(); tick?.play() } }

    // MARK: Following the Mac

    private func listen(_ d: AudioObjectID, _ address: AudioObjectPropertyAddress, _ on: Bool) {
        var a = address; let me = Unmanaged.passUnretained(self).toOpaque()
        if on { AudioObjectAddPropertyListener(d, &a, Self.changed, me) } else { AudioObjectRemovePropertyListener(d, &a, Self.changed, me) }
    }
    private static let changed: AudioObjectPropertyListenerProc = { object, _, _, info in
        guard let info else { return noErr }
        let me = Unmanaged<LevelsService>.fromOpaque(info).takeUnretainedValue()
        DispatchQueue.main.async { if object == AudioObjectID(kAudioObjectSystemObject) { me.followDevice() } else { me.readVolume() } }
        return noErr
    }
    private func followDevice() {
        let new = LevelsAudio.defaultDevice()
        if new != device {
            if device != kAudioObjectUnknown { listen(device, LevelsAudio.volume, false); listen(device, LevelsAudio.mute, false) }
            device = new; ownVolumeChange = .distantPast
            if new != kAudioObjectUnknown { listen(new, LevelsAudio.volume, true); listen(new, LevelsAudio.mute, true) }
        }
        canSetVolume = LevelsAudio.settable(device, LevelsAudio.volume); canMute = LevelsAudio.settable(device, LevelsAudio.mute)
        readVolume(); publishAbilities()
    }
    private func readVolume(tolerance: Double = 0.004) {
        if let v = LevelsAudio.get(device, LevelsAudio.volume, Float32(0)).map(Double.init) {
            // Devices round what they are given; right after our own change keep the exact step so the ticks stay even.
            let echo = Date().timeIntervalSince(ownVolumeChange) < 1.5 && abs(v - volume) < 0.04
            if !echo, abs(v - volume) > tolerance { volume = v }
        }
        let m = LevelsAudio.get(device, LevelsAudio.mute, UInt32(0)) == 1
        if m != muted { muted = m }
    }
    private func findDisplay() { display = LevelsDisplay.usable(); canSetBrightness = display != nil; readBrightness(); publishAbilities() }
    private func readBrightness() { if let display, let b = LevelsDisplay.read(display), abs(b - brightness) > 0.004 { brightness = b } }
    private func publishAbilities() { let v = Prefs.shared.style(.volume).on, b = Prefs.shared.style(.brightness).on; tap.can = .init(volume: canSetVolume && v, mute: canMute && v, brightness: canSetBrightness && b, locked: locked) }

    // MARK: Accessibility

    /// Opens the Accessibility list in System Settings.
    func openAccessibilitySettings() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(u) }
    }
    /// Installs the key tap as soon as it is allowed, removes it if permission is withdrawn, and keeps checking gently.
    private func checkAccess() {
        guard on else { return }; let ok = AXIsProcessTrusted()
        if ok { if tap.install() { tap.ensureEnabled() } } else { tap.uninstall() }
        let missing = !tap.isInstalled
        if missing != needsAccessibility { needsAccessibility = missing; if !missing { AppModel.shared.settle() } } // snapping waits for the same permission
        let every = missing ? 3.0 : 20.0 // the tap itself reports when it is switched off
        guard access?.timeInterval != every else { return }
        access?.invalidate()
        access = Timer.scheduledTimer(withTimeInterval: every, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.checkAccess() } }
        access?.tolerance = every / 2
    }
}
