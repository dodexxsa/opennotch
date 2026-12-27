import CoreAudio
import SwiftUI

struct SoundDevice: Identifiable, Equatable { var id: AudioObjectID, name: String, icon: String, volume: Double?, current: Bool }

enum SoundDevices {
    static func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress { .init(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain) }
    static func ids(_ obj: AudioObjectID, _ s: AudioObjectPropertySelector) -> [AudioObjectID] {
        var a = address(s), n: UInt32 = 0; guard AudioObjectGetPropertyDataSize(obj, &a, 0, nil, &n) == noErr, n > 0 else { return [] }
        var r = [AudioObjectID](repeating: 0, count: Int(n) / 4); return AudioObjectGetPropertyData(obj, &a, 0, nil, &n, &r) == noErr ? Array(r.prefix(Int(n) / 4)) : []
    }
    static func string(_ d: AudioObjectID, _ s: AudioObjectPropertySelector) -> String? {
        var a = address(s), n = UInt32(MemoryLayout<CFString?>.size), v: Unmanaged<CFString>?; return AudioObjectGetPropertyData(d, &a, 0, nil, &n, &v) == noErr ? v?.takeRetainedValue() as String? : nil }
    static func number(_ d: AudioObjectID, _ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var a = address(s, scope), n = UInt32(4), v: UInt32 = 0; return AudioObjectGetPropertyData(d, &a, 0, nil, &n, &v) == noErr ? v : nil }
    static func has(_ d: AudioObjectID, _ scope: AudioObjectPropertyScope) -> Bool { var a = address(kAudioDevicePropertyStreams, scope), n: UInt32 = 0; return AudioObjectGetPropertyDataSize(d, &a, 0, nil, &n) == noErr && n > 0 }
    static let system = AudioObjectID(kAudioObjectSystemObject)
    static func outputs() -> [SoundDevice] {
        let now = LevelsAudio.defaultDevice()
        return ids(system, kAudioHardwarePropertyDevices).filter { has($0, kAudioObjectPropertyScopeOutput) && number($0, kAudioDevicePropertyIsHidden) != 1 }.map { d in
            let kind = number(d, kAudioDevicePropertyTransportType) ?? 0, name = string(d, kAudioObjectPropertyName) ?? "?", l = name.lowercased()
            let icon = l.contains("airpods") ? "airpods" : l.contains("buds") ? "earbuds" : kind == kAudioDeviceTransportTypeBuiltIn ? "laptopcomputer" : kind == kAudioDeviceTransportTypeBluetooth || kind == kAudioDeviceTransportTypeBluetoothLE ? "headphones"
                : kind == kAudioDeviceTransportTypeHDMI || kind == kAudioDeviceTransportTypeDisplayPort ? "display" : kind == kAudioDeviceTransportTypeAirPlay ? "airplay.audio" : "hifispeaker"
            return .init(id: d, name: name, icon: icon, volume: LevelsAudio.settable(d, LevelsAudio.volume) ? LevelsAudio.get(d, LevelsAudio.volume, Float32(0)).map(Double.init) : nil, current: d == now)
        }
    }
    static func use(_ d: AudioObjectID) { for s in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultSystemOutputDevice] { var a = address(s), v = d; AudioObjectSetPropertyData(system, &a, 0, nil, 4, &v) } }
    static var input: AudioObjectID { number(system, kAudioHardwarePropertyDefaultInputDevice) ?? 0 }
}
