import SwiftUI
import AVFoundation
import CoreBluetooth
import CoreLocation
@preconcurrency import EventKit

/// Everything macOS asks the person about, in one place for setup, settings and the pages that need it.
enum Permission: String, CaseIterable, Identifiable {
    case accessibility, automation, calendar, reminders, location, bluetooth, downloads, screen, camera, microphone, clipboard
    enum State { case allowed, denied, unasked }
    var id: String { rawValue }
    var label: String { switch self { case .accessibility: "Accessibility"; case .automation: "Control of Spotify and Music"; case .calendar: "Calendar"; case .reminders: "Reminders"; case .location: "Location"; case .bluetooth: "Bluetooth"; case .downloads: "Downloads folder"; case .screen: "Screen recording"; case .camera: "Camera"; case .microphone: "Microphone"; case .clipboard: "Clipboard" } }
    var icon: String { switch self { case .accessibility: "accessibility"; case .automation: "music.note"; case .calendar: "calendar"; case .reminders: "checklist"; case .location: "location.fill"; case .bluetooth: "wave.3.right"; case .downloads: "arrow.down.circle"; case .screen: "record.circle"; case .camera: "camera.fill"; case .microphone: "mic.fill"; case .clipboard: "doc.on.clipboard" } }
    var reason: String { switch self {
        case .accessibility: "Shows volume and brightness in the notch instead of the Mac's own pop-up, snaps windows, and reads progress bars of apps"
        case .automation: "Shows and controls what plays in Spotify and Apple Music"; case .calendar: "Shows your events, adds and moves them, and reminds you of meetings"
        case .reminders: "Shows and ticks off your to-dos"; case .location: "Weather and rain alerts for where you are, to about one kilometre"
        case .bluetooth: "Tells you when headphones or other devices connect"; case .downloads: "Follows downloads from any browser"
        case .screen: "Records the screen and copies text from it"; case .camera: "The mirror, only while its page is open"; case .microphone: "Your voice in screen recordings, only if you turn that on"
        case .clipboard: "Remembers what you copy, in memory only" } }
    private var pane: String { switch self { case .accessibility: "Privacy_Accessibility"; case .automation: "Privacy_Automation"; case .calendar: "Privacy_Calendars"; case .reminders: "Privacy_Reminders"; case .location: "Privacy_LocationServices"; case .bluetooth: "Privacy_Bluetooth"; case .downloads: "Privacy_FilesAndFolders"; case .screen: "Privacy_ScreenCapture"; case .camera: "Privacy_Camera"; case .microphone: "Privacy_Microphone"; case .clipboard: "Privacy_Pasteboard" } }
    @MainActor func openSettings() { Self.asked[self] = .now; if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") { NSWorkspace.shared.open(u) } }

    private static let players = ["com.spotify.client", "com.apple.Music"]
    /// 0 allowed, -1743 refused, -1744 not asked yet, -600 not running.
    nonisolated static func automation(_ bundle: String, ask: Bool = false) -> OSStatus {
        let t = NSAppleEventDescriptor(bundleIdentifier: bundle); guard let d = t.aeDesc else { return -1 }
        return AEDeterminePermissionToAutomateTarget(d, typeWildCard, typeWildCard, ask)
    }
    /// When the person was last sent to System Settings for it.
    @MainActor static var asked: [Permission: Date] = [:]
    @MainActor private static let place = CLLocationManager()
    @MainActor private static var folder: State?, reading = false
    /// Reading the folder waits for as long as macOS shows its question, so never on the main thread.
    @MainActor private static func readFolder() {
        guard !reading else { return }; reading = true
        Task.detached { let ok = (try? FileManager.default.contentsOfDirectory(atPath: URL.downloadsDirectory.path)) != nil; await MainActor.run { reading = false; if folder != (ok ? .allowed : .denied) { folder = ok ? .allowed : .denied; AppModel.shared.settle() } } }
    }
    /// macOS only answers for a player that is open, so the last answer is kept for when it is closed.
    nonisolated static func automationState() -> State {
        let d = UserDefaults.standard
        let all = players.map { b -> State in switch automation(b) { case 0: d.set("yes", forKey: "auto." + b); return .allowed; case -1743: d.set("no", forKey: "auto." + b); return .denied; case -1744: d.removeObject(forKey: "auto." + b); return .unasked
            default: return d.string(forKey: "auto." + b) == "yes" ? .allowed : d.string(forKey: "auto." + b) == "no" ? .denied : .unasked } }
        return all.contains(.allowed) ? .allowed : all.contains(.denied) ? .denied : .unasked
    }
    /// macOS gives a running app old answers for some of these. A new process gets the present ones.
    static let checkedAfresh: [Permission] = [.accessibility, .screen, .calendar, .reminders, .bluetooth, .camera, .microphone]
    @MainActor static func printStates() { print(checkedAfresh.filter { $0.state == .allowed }.map(\.rawValue).joined(separator: " ")) }
    nonisolated static func fresh() async -> Set<Permission> {
        await withCheckedContinuation { c in DispatchQueue.global(qos: .userInitiated).async {
            let p = Process(), out = Pipe(); p.executableURL = Bundle.main.executableURL; p.arguments = ["--permissions"]; p.standardOutput = out; p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { c.resume(returning: []); return }
            let stop = DispatchWorkItem { if p.isRunning { p.terminate() } }; DispatchQueue.global().asyncAfter(deadline: .now() + 5, execute: stop)
            let d = (try? out.fileHandleForReading.readToEnd()) ?? Data(); p.waitUntilExit(); stop.cancel()
            c.resume(returning: Set(String(decoding: d, as: UTF8.self).split(whereSeparator: \.isWhitespace).compactMap { Permission(rawValue: String($0)) }))
        } }
    }
    @MainActor var state: State {
        switch self {
        case .accessibility: return AXIsProcessTrusted() ? .allowed : UserDefaults.standard.bool(forKey: "askedAX") ? .denied : .unasked
        case .automation: return Self.automationState()
        case .calendar: return Self.of(EKEventStore.authorizationStatus(for: .event)); case .reminders: return Self.of(EKEventStore.authorizationStatus(for: .reminder))
        case .location: switch Self.place.authorizationStatus { case .notDetermined: return .unasked; case .denied, .restricted: return .denied; default: return .allowed }
        case .bluetooth: switch CBManager.authorization { case .allowedAlways: return .allowed; case .notDetermined: return .unasked; default: return .denied }
        case .downloads: guard UserDefaults.standard.bool(forKey: "askedDownloads") else { return .unasked }; Self.readFolder(); return Self.folder ?? .unasked
        case .screen: return CGPreflightScreenCaptureAccess() ? .allowed : UserDefaults.standard.bool(forKey: "askedScreen") ? .denied : .unasked
        case .camera: return Self.of(AVCaptureDevice.authorizationStatus(for: .video)); case .microphone: return Self.of(AVCaptureDevice.authorizationStatus(for: .audio))
        case .clipboard: AppModel.shared.clipboard.refreshAccess(); return !AppModel.shared.clipboard.blocked ? .allowed : UserDefaults.standard.bool(forKey: "clipboardAsked") ? .denied : .unasked
        }
    }
    private static func of(_ s: EKAuthorizationStatus) -> State { s == .fullAccess ? .allowed : s == .notDetermined ? .unasked : .denied }
    private static func of(_ s: AVAuthorizationStatus) -> State { s == .authorized ? .allowed : s == .notDetermined ? .unasked : .denied }
    @MainActor private static var radio: CBCentralManager?
    /// Lets macOS ask. Once refused, only System Settings can change it, so that opens instead.
    @MainActor func request() {
        if state == .denied { openSettings(); return }
        let d = UserDefaults.standard, m = AppModel.shared
        switch self {
        case .accessibility: Self.asked[self] = .now; d.set(true, forKey: "askedAX"); _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        case .automation:
            let on = Self.players.filter { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
            if on.isEmpty { m.spotify.openPlayer() } // macOS can only ask about an app that is open
            DispatchQueue.main.asyncAfter(deadline: .now() + (on.isEmpty ? 3 : 0)) { Task.detached { for p in Self.players { _ = Self.automation(p, ask: true) }; await MainActor.run { m.settle() } } }
        case .calendar: m.calendar.requestAccess()
        case .reminders: Task { await m.todos.request() }
        case .location: m.weather.requestAccess()
        case .bluetooth: Self.radio = CBCentralManager(delegate: nil, queue: nil, options: [CBCentralManagerOptionShowPowerAlertKey: false])
        case .downloads: d.set(true, forKey: "askedDownloads"); Self.readFolder()
        case .screen: Self.asked[self] = .now; d.set(true, forKey: "askedScreen"); CGRequestScreenCaptureAccess()
        case .camera: AVCaptureDevice.requestAccess(for: .video) { _ in }; case .microphone: AVCaptureDevice.requestAccess(for: .audio) { _ in }
        case .clipboard: m.clipboard.requestAccess()
        }
    }
}

/// Follows every permission while a list of them is on screen.
@MainActor final class PermissionWatch: ObservableObject {
    static let shared = PermissionWatch()
    @Published private(set) var states: [Permission: Permission.State] = [:]
    /// Allowed in System Settings, but this running copy of the app cannot use it yet.
    @Published private(set) var stale: Set<Permission> = []
    @Published private var pending: Set<Permission> = []
    private var watchers = 0
    func waiting(_ p: Permission) -> Bool { pending.contains(p) }
    func follow() async {
        watchers += 1; defer { watchers -= 1 }; guard watchers == 1 else { return }
        var n = 0
        while !Task.isCancelled {
            // A new process costs something: ask it often only while the person is in System Settings for this.
            await look(afresh: n % 8 == 0 || Permission.asked.values.contains { $0.timeIntervalSinceNow > -120 })
            n += 1; try? await Task.sleep(for: .seconds(0.8))
        }
    }
    func look(afresh: Bool = true) async {
        let players = await Task.detached { Permission.automationState() }.value
        var s: [Permission: Permission.State] = [:]; for p in Permission.allCases { s[p] = p == .automation ? players : p.state }
        let missing = Permission.checkedAfresh.filter { s[$0] != .allowed }, late = missing.isEmpty ? [] : (afresh ? await Permission.fresh() : stale).intersection(missing)
        for p in late { s[p] = .allowed }
        let open = Set(Permission.asked.filter { $0.value.timeIntervalSinceNow > -300 && s[$0.key] != .allowed }.keys)
        if open != pending { pending = open }; if late != stale { stale = late }
        if s != states { states = s; AppModel.shared.settle() }
    }
}
/// Starts the app again. macOS's own "Quit & Reopen" does not always bring back an app without a Dock icon.
@MainActor enum Relaunch {
    private(set) static var quitting = false, planned = false
    static func now() { Prefs.shared.saveNow(); plan(); NSApp.terminate(nil) }
    /// A small helper waits for this copy to end, then opens the app unless something else already has.
    private static func plan() {
        guard !planned else { return }; planned = true
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
        p.arguments = ["-c", #"n=0; while kill -0 "$1" 2>/dev/null; do n=$((n+1)); [ $n -gt 100 ] && exit; sleep 0.2; done; sleep 1; for i in 1 2 3; do /usr/bin/pgrep -x opennotch >/dev/null && exit; /usr/bin/open "$2"; sleep 3; done"#, "sh", "\(getpid())", Bundle.main.bundlePath]
        try? p.run()
    }
    /// Called whenever the app is about to quit. Comes back when System Settings asked for it because of a permission.
    static func leaving() {
        quitting = true
        guard let pid = NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr))?.int32Value, pid != getpid() else { return }
        var b = [CChar](repeating: 0, count: 4096); let n = proc_pidpath(pid, &b, UInt32(b.count)), path = n > 0 ? String(cString: b) : ""
        NSLog("opennotch: asked to quit by \(path)")
        if comesBack(path, asked: Permission.asked.values.contains { $0.timeIntervalSinceNow > -600 }) { plan() }
    }
    nonisolated static func comesBack(_ path: String, asked: Bool) -> Bool {
        if ["System Settings", "PrivacySecurity", "SecurityPrivacy", "UserNotificationCenter", "universalAccessAuthWarn", "tccd"].contains(where: path.contains) { return true }
        return asked && path.hasPrefix("/System/") && !["loginwindow", "Dock.app", "Activity Monitor", "Finder.app"].contains(where: path.contains)
    }
}
