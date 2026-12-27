import AppKit

/// Catches the volume and brightness keys before macOS does, on its own thread so typing never waits for opennotch's interface.
/// A key is swallowed only when `can` says opennotch is able to carry it out; everything else passes through untouched.
final class LevelsTap: @unchecked Sendable {
    enum Key: Int { case volumeUp = 0, volumeDown = 1, brightnessUp = 2, brightnessDown = 3, mute = 7 } // NX_KEYTYPE_*
    struct Press { var key: Key, fine: Bool, isRepeat: Bool }
    struct Abilities { var volume = false, mute = false, brightness = false, locked = false }

    private let lock = NSLock()
    private var abilities = Abilities()
    private var port: CFMachPort?, loop: CFRunLoop?
    // Touched on the tap thread only.
    private var held = Set<Int>(), lastBrightness = (code: -1, time: 0.0)
    private let onPress: @Sendable (Press) -> Void, onDisabled: @Sendable () -> Void

    init(onPress: @escaping @Sendable (Press) -> Void, onDisabled: @escaping @Sendable () -> Void) { self.onPress = onPress; self.onDisabled = onDisabled }

    var can: Abilities {
        get { lock.withLock { abilities } }
        set { lock.withLock { abilities = newValue } }
    }
    var isInstalled: Bool { lock.withLock { port != nil } }

    func install() -> Bool {
        if isInstalled { return true }
        let mask = CGEventMask(1 << 14) | CGEventMask(1 << CGEventType.keyDown.rawValue) | CGEventMask(1 << CGEventType.keyUp.rawValue)
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let p = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, info in
            guard let info else { return Unmanaged.passUnretained(event) }
            return Unmanaged<LevelsTap>.fromOpaque(info).takeUnretainedValue().swallows(type, event) ? nil : Unmanaged.passUnretained(event)
        }, userInfo: me) else { return false }
        guard let source = CFMachPortCreateRunLoopSource(nil, p, 0) else { CFMachPortInvalidate(p); return false }
        lock.withLock { port = p }
        let t = Thread { [self] in
            let l = CFRunLoopGetCurrent()
            CFRunLoopAddSource(l, source, .commonModes)
            // Uninstalled before the thread got going.
            guard lock.withLock({ if port === p { loop = l; return true }; return false }) else { return }
            CGEvent.tapEnable(tap: p, enable: true)
            CFRunLoopRun()
        }
        t.name = "opennotch keys"; t.qualityOfService = .userInteractive; t.start()
        return true
    }
    /// Must run when Accessibility is taken away: a dead active tap can hold up the whole keyboard.
    func uninstall() {
        let (p, l) = lock.withLock { () -> (CFMachPort?, CFRunLoop?) in defer { port = nil; loop = nil }; return (port, loop) }
        if let p { CGEvent.tapEnable(tap: p, enable: false); CFMachPortInvalidate(p) }
        if let l { CFRunLoopStop(l) }
    }
    func ensureEnabled() { if let p = lock.withLock({ port }), !CGEvent.tapIsEnabled(tap: p) { CGEvent.tapEnable(tap: p, enable: true) } }

    /// True when the event is a level key that opennotch takes over.
    func swallows(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput: held.removeAll(); onDisabled(); return false
        case .keyDown, .keyUp:
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            guard code == 144 || code == 145 else { return false }
            return take(code == 144 ? .brightnessUp : .brightnessDown, id: Int(code), down: type == .keyDown,
                        isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0, flags: event.flags)
        default:
            // Fields 99 and 149 are the subtype and data1 of a system-defined event.
            guard type.rawValue == 14, let sub = CGEventField(rawValue: 99), event.getIntegerValueField(sub) == 8, let field = CGEventField(rawValue: 149) else { return false }
            let data = Int(event.getIntegerValueField(field)), state = (data >> 8) & 0xFF
            guard let key = Key(rawValue: (data >> 16) & 0xFFFF), state == 0xA || state == 0xB else { return false }
            return take(key, id: key.rawValue, down: state == 0xA, isRepeat: data & 1 != 0, flags: event.flags)
        }
    }
    private func take(_ key: Key, id: Int, down: Bool, isRepeat: Bool, flags: CGEventFlags) -> Bool {
        guard down else { return held.remove(id) != nil }
        // Option alone opens System Settings and Control picks another display: those stay with macOS.
        let shift = flags.contains(.maskShift), option = flags.contains(.maskAlternate), c = can
        let able = switch key { case .volumeUp, .volumeDown: c.volume; case .mute: c.mute; case .brightnessUp, .brightnessDown: c.brightness }
        guard able, !c.locked, !flags.contains(.maskControl), !flags.contains(.maskCommand), !option || shift else { held.remove(id); return false }
        held.insert(id)
        if key == .brightnessUp || key == .brightnessDown {
            // Some keyboards send one press both ways; count it once.
            let now = ProcessInfo.processInfo.systemUptime
            if lastBrightness.code != id, lastBrightness.code != -1, now - lastBrightness.time < 0.05, (id > 100) != (lastBrightness.code > 100) { return true }
            lastBrightness = (id, now)
        }
        onPress(.init(key: key, fine: option && shift, isRepeat: isRepeat)); return true
    }
}
