import AppKit

/// The window server space above the lock screen. Private API, looked up at run time; without it opennotch simply shows nothing there.
@MainActor enum LockSpace {
    private typealias ConnFn = @convention(c) () -> Int32
    private typealias CreateFn = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias LevelFn = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias ShowFn = @convention(c) (Int32, CFArray) -> Int32
    private typealias AddFn = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32
    private typealias RemoveFn = @convention(c) (Int32, CFArray, CFArray) -> Int32

    private static let lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight", RTLD_NOW)
    private static func sym<T>(_ name: String, _ type: T.Type) -> T? {
        guard let lib, let p = dlsym(lib, name) else { return nil }
        return unsafeBitCast(p, to: type)
    }
    /// Created on first use, then kept for the life of the app.
    private static let space: (cid: Int32, id: Int32, add: AddFn)? = {
        guard let conn = sym("SLSMainConnectionID", ConnFn.self), let create = sym("SLSSpaceCreate", CreateFn.self),
              let level = sym("SLSSpaceSetAbsoluteLevel", LevelFn.self), let show = sym("SLSShowSpaces", ShowFn.self),
              let add = sym("SLSSpaceAddWindowsAndRemoveFromSpaces", AddFn.self) else { return nil }
        let cid = conn(), id = create(cid, 1, 0)
        guard cid != 0, id != 0 else { return nil }
        _ = level(cid, id, 400); _ = show(cid, [NSNumber(value: id)] as CFArray)
        return (cid, id, add)
    }()

    /// False only if the private API is missing. The window must have been ordered in once, otherwise it has no window number yet.
    @discardableResult static func attach(_ w: NSWindow) -> Bool {
        guard w.windowNumber > 0, let s = space else { return false }
        _ = s.add(s.cid, s.id, [NSNumber(value: w.windowNumber)] as CFArray, 7) // its return value means nothing
        return true
    }
    /// Takes a window out again; ordering it out and in puts it back on the normal desktop spaces.
    @discardableResult static func detach(_ w: NSWindow) -> Bool {
        guard w.windowNumber > 0, let s = space, let remove = sym("SLSRemoveWindowsFromSpaces", RemoveFn.self) else { return false }
        _ = remove(s.cid, [NSNumber(value: w.windowNumber)] as CFArray, [NSNumber(value: s.id)] as CFArray)
        return true
    }
}
