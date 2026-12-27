import AppKit
import AudioToolbox
import CoreAudio

/// The current default output device.
enum LevelsAudio {
    static let volume = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    static let mute = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    static let defaultOutput = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)

    static func defaultDevice() -> AudioObjectID {
        let id: AudioObjectID? = get(AudioObjectID(kAudioObjectSystemObject), defaultOutput, AudioObjectID(kAudioObjectUnknown))
        return id ?? AudioObjectID(kAudioObjectUnknown)
    }
    static func get<T: BitwiseCopyable>(_ d: AudioObjectID, _ address: AudioObjectPropertyAddress, _ initial: T) -> T? {
        var a = address, value = initial, size = UInt32(MemoryLayout<T>.size)
        guard d != kAudioObjectUnknown, AudioObjectHasProperty(d, &a) else { return nil }
        return withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(d, &a, 0, nil, &size, $0) } == noErr ? value : nil
    }
    static func set<T: BitwiseCopyable>(_ d: AudioObjectID, _ address: AudioObjectPropertyAddress, _ new: T) -> Bool {
        var a = address, value = new
        return withUnsafePointer(to: &value) { AudioObjectSetPropertyData(d, &a, 0, nil, UInt32(MemoryLayout<T>.size), $0) } == noErr
    }
    static func settable(_ d: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Bool {
        var a = address, yes = DarwinBoolean(false)
        return d != kAudioObjectUnknown && AudioObjectHasProperty(d, &a) && AudioObjectIsPropertySettable(d, &a, &yes) == noErr && yes.boolValue
    }
}

/// Brightness of the built-in display. Apple has no public call for this, so every function is looked up and may be missing.
enum LevelsDisplay {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias Can = @convention(c) (CGDirectDisplayID) -> Bool
    private static let lib = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static func symbol<T>(_ name: String, _ type: T.Type) -> T? { lib.flatMap { dlsym($0, name) }.map { unsafeBitCast($0, to: type) } }
    private static let get = symbol("DisplayServicesGetBrightness", Get.self), put = symbol("DisplayServicesSetBrightness", Set.self)
    private static let can = symbol("DisplayServicesCanChangeBrightness", Can.self)

    /// The built-in display if it is on and its brightness can really be read and changed.
    static func usable() -> CGDirectDisplayID? {
        guard get != nil, put != nil, let can else { return nil }
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &n) == .success else { return nil }
        return ids.prefix(Int(n)).first { CGDisplayIsBuiltin($0) != 0 && can($0) && read($0) != nil }
    }
    static func read(_ d: CGDirectDisplayID) -> Double? {
        var v: Float = -1
        guard let get, get(d, &v) == 0, v.isFinite, v >= 0 else { return nil }
        return min(1, Double(v))
    }
    static func write(_ d: CGDirectDisplayID, _ v: Double) -> Bool { put.map { $0(d, Float(v)) == 0 } ?? false }
}
