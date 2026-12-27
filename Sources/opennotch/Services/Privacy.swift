import SwiftUI
import CoreAudio
import CoreMediaIO

/// Shows when another app uses the camera or the microphone. macOS calls us on every change; opennotch's own use is left out.
@MainActor final class PrivacyWatch: ObservableObject {
    @Published private(set) var camera = false
    @Published private(set) var microphone: [String] = []
    private weak var notch: NotchState?
    private var on = false, cameras: [CMIOObjectID] = [], processes = Set<AudioObjectID>()
    var active: Bool { camera || !microphone.isEmpty }

    func set(on new: Bool, notch n: NotchState) {
        notch = n; guard new != on else { return }; on = new
        if new { listenCamera(CMIOObjectID(kCMIOObjectSystemObject), kCMIOHardwarePropertyDevices, true); listen(SoundDevices.system, kAudioHardwarePropertyProcessObjectList, true); look() }
        else {
            listenCamera(CMIOObjectID(kCMIOObjectSystemObject), kCMIOHardwarePropertyDevices, false); listen(SoundDevices.system, kAudioHardwarePropertyProcessObjectList, false)
            cameras.forEach { listenCamera($0, kCMIODevicePropertyDeviceIsRunningSomewhere, false) }; processes.forEach { listen($0, kAudioProcessPropertyIsRunningInput, false) }
            cameras = []; processes = []; camera = false; microphone = []
        }
    }
    private func listen(_ o: AudioObjectID, _ s: AudioObjectPropertySelector, _ on: Bool) {
        var a = SoundDevices.address(s); let me = Unmanaged.passUnretained(self).toOpaque()
        if on { AudioObjectAddPropertyListener(o, &a, Self.sound, me) } else { AudioObjectRemovePropertyListener(o, &a, Self.sound, me) }
    }
    private static let sound: AudioObjectPropertyListenerProc = { _, _, _, i in guard let i else { return noErr }; let me = Unmanaged<PrivacyWatch>.fromOpaque(i).takeUnretainedValue(); DispatchQueue.main.async { MainActor.assumeIsolated { me.look() } }; return noErr }
    private static let picture: CMIOObjectPropertyListenerProc = { _, _, _, i in guard let i else { return noErr }; let me = Unmanaged<PrivacyWatch>.fromOpaque(i).takeUnretainedValue(); DispatchQueue.main.async { MainActor.assumeIsolated { me.look() } }; return noErr }
    private static func cam(_ s: Int) -> CMIOObjectPropertyAddress { .init(mSelector: CMIOObjectPropertySelector(s), mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal), mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)) }
    private func listenCamera(_ o: CMIOObjectID, _ s: Int, _ on: Bool) {
        var a = Self.cam(s); let me = Unmanaged.passUnretained(self).toOpaque()
        if on { CMIOObjectAddPropertyListener(o, &a, Self.picture, me) } else { CMIOObjectRemovePropertyListener(o, &a, Self.picture, me) }
    }
    private static func devices() -> [CMIOObjectID] {
        var a = cam(kCMIOHardwarePropertyDevices), n: UInt32 = 0, used: UInt32 = 0; guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &a, 0, nil, &n) == noErr, n > 0 else { return [] }
        var r = [CMIOObjectID](repeating: 0, count: Int(n) / 4); return CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &a, 0, nil, n, &used, &r) == noErr ? Array(r.prefix(Int(used) / 4)) : []
    }
    private static func running(_ d: CMIOObjectID) -> Bool { var a = cam(kCMIODevicePropertyDeviceIsRunningSomewhere), used: UInt32 = 0, v: UInt32 = 0; return CMIOObjectGetPropertyData(d, &a, 0, nil, 4, &used, &v) == noErr && v != 0 }

    private func look() {
        guard on else { return }
        let cams = Self.devices(); for c in cams where !cameras.contains(c) { listenCamera(c, kCMIODevicePropertyDeviceIsRunningSomewhere, true) }; cameras = cams
        let list = Set(SoundDevices.ids(SoundDevices.system, kAudioHardwarePropertyProcessObjectList)); for p in list.subtracting(processes) { listen(p, kAudioProcessPropertyIsRunningInput, true) }; processes = list
        let cam = !CameraView.V.inUse && cams.contains(where: Self.running)
        var names: [String] = []
        for p in list where SoundDevices.number(p, kAudioProcessPropertyIsRunningInput) == 1 {
            let pid = pid_t(bitPattern: SoundDevices.number(p, kAudioProcessPropertyPID) ?? 0), id = SoundDevices.string(p, kAudioProcessPropertyBundleID) ?? ""
            guard pid != getpid(), !(id.isEmpty && AppModel.shared.tools.recording != nil), id != "com.apple.screencapture", !id.hasPrefix("com.apple.CoreSpeech"), id != "com.apple.corespeechd" else { continue }
            let app = NSRunningApplication(processIdentifier: pid), n = app?.localizedName ?? id.split(separator: ".").last.map(String.init) ?? T("Another app"); if !names.contains(n) { names.append(n) }
        }
        names.sort()
        if cam != camera { camera = cam; if cam { notch?.show(.init(event: .privacy, icon: "camera.fill", tint: Ink.green, title: T("Camera is on"), seconds: 2.5)) } }
        if names != microphone { let new = names.filter { !microphone.contains($0) }; microphone = names; if let n = new.first { notch?.show(.init(event: .privacy, icon: "mic.fill", tint: Ink.amber, title: T("Microphone is on"), detail: n, seconds: 2.5)) } }
    }
}
/// The small lights beside the closed notch's content.
struct PrivacyLights: View {
    @EnvironmentObject var privacy: PrivacyWatch
    var body: some View {
        if privacy.active { HStack(spacing: 3) {
            if privacy.camera { Circle().fill(Color(red: 0.2, green: 0.84, blue: 0.35)).frame(width: 6, height: 6).help(T("Camera is on")).accessibilityLabel(T("Camera is on")) }
            if !privacy.microphone.isEmpty { Circle().fill(Color(red: 1, green: 0.58, blue: 0)).frame(width: 6, height: 6).help(privacy.microphone.joined(separator: ", ")).accessibilityLabel(T("Microphone is on")) } } }
    }
}
