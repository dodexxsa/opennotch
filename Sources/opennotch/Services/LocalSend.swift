import AppKit
/// Hands files to LocalSend, which then asks for the device to send them to.
@MainActor enum LocalSend {
    static let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "org.localsend.localsendApp")
    static func send(_ u: [URL]) { guard let app, !u.isEmpty else { NSSound.beep(); return }; NSWorkspace.shared.open(u, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) }
}
