import AppKit
import ServiceManagement

/// Never visible, but it makes Cmd+C, V, X, A and Z work in opennotch's text fields.
@MainActor func editMenu() -> NSMenu {
    let edit = NSMenu(title: "Edit")
    for (t, a, k) in [("Undo", "undo:", "z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a"), ("Close", "performClose:", "w")] {
        edit.addItem(withTitle: t, action: Selector(a), keyEquivalent: k) }
    let main = NSMenu(), item = NSMenuItem(); item.submenu = edit; main.addItem(item); return main
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    var notchWindow: NotchWindowController?
    func applicationDidFinishLaunching(_ n: Notification) {
        notchWindow = NotchWindowController(model: .shared)
        AppModel.shared.start()
        // Testing: `opennotch --page calendar [--lyrics]` opens a page and keeps it open.
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--page"), i + 1 < a.count, let p = Page(rawValue: a[i + 1]) {
            AppModel.shared.notch.showLyrics = a.contains("--lyrics"); AppModel.shared.notch.holdOpen = true; AppModel.shared.notch.open(p) }
        Snapshot.runIfAsked { [weak self] in self?.notchWindow?.panel.contentView }
        if !Snapshot.asked, !Prefs.shared.c.setupDone { SetupWindow.show() }
        if a.contains("--restart") { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { Relaunch.now() } } // testing
        // Opens at login by default; the switch in Settings is remembered.
        if Bundle.main.bundlePath.hasPrefix("/Applications/"), !UserDefaults.standard.bool(forKey: "loginItemSet") {
            do { try SMAppService.mainApp.register(); UserDefaults.standard.set(true, forKey: "loginItemSet") }
            catch { NSLog("opennotch: login item failed: \(error)") }
        }
    }
    /// Opening the app again shows Settings; opening an .opennotch file offers to import it.
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows v: Bool) -> Bool { Prefs.shared.c.setupDone ? SettingsWindow.show() : SetupWindow.show(); return false }
    func application(_ a: NSApplication, open urls: [URL]) { urls.filter { $0.scheme == "opennotch" }.prefix(1).forEach { if !AppModel.shared.customs.open($0) { SpotifyAccount.shared.answer($0) } }; urls.filter { $0.isFileURL }.prefix(1).forEach(SettingsFile.open) }
    func applicationShouldTerminate(_ a: NSApplication) -> NSApplication.TerminateReply { Relaunch.leaving(); return .terminateNow }
    func applicationWillTerminate(_ n: Notification) { LockShow.close(); Prefs.shared.saveNow(); AppModel.shared.notes.saveNow(); AppModel.shared.tools.leave(); AppModel.shared.awake.stop() }
}
@main @MainActor enum OpenNotchApp {
    static let delegate = AppDelegate()
    static func main() {
        if CommandLine.arguments.contains("--permissions") { Permission.printStates(); return }
        let app = NSApplication.shared
        app.delegate = delegate
        app.mainMenu = editMenu()
        app.setActivationPolicy(.accessory) // never in the Dock
        app.run()
    }
}
