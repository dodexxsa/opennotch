import SwiftUI
import Vision
import ScreenCaptureKit

/// macOS's colour picker covers the whole screen with an invisible layer. If it gets stuck, nothing on the Mac can be clicked.
/// While opennotch may be using it, this ends any that stays longer than a few seconds.
@MainActor final class SamplerGuard {
    static let shared = SamplerGuard()
    static var limit = 12.0
    private var timer: Timer?, first: [pid_t: Date] = [:], since = Date()
    var needed: () -> Bool = { AppModel.shared.tools.sampler != nil || SettingsWindow.window.visible || SetupWindow.window.visible }
    func watch() {
        since = .now; guard timer == nil else { return }
        let t = Timer(timeInterval: 1.5, repeats: true) { _ in MainActor.assumeIsolated { SamplerGuard.shared.check() } }
        t.tolerance = 0.5; RunLoop.main.add(t, forMode: .common); timer = t
    }
    nonisolated static func open(_ owner: String = "ColorSampler") -> Set<pid_t> {
        let l = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return Set(l.filter { $0[kCGWindowOwnerName as String] as? String == owner }.compactMap { $0[kCGWindowOwnerPID as String] as? pid_t })
    }
    private func check() {
        let up = Self.open(); first = first.filter { up.contains($0.key) }
        for p in up { if let f = first[p] { if -f.timeIntervalSinceNow > Self.limit { end(p) } } else { first[p] = .now } }
        if up.isEmpty, -since.timeIntervalSinceNow > Self.limit { AppModel.shared.tools.sampler = nil }
        if up.isEmpty, !needed() { timer?.invalidate(); timer = nil }
    }
    /// It ignores a polite request, so it is ended outright. macOS starts a new one next time.
    private func end(_ p: pid_t) { NSLog("opennotch: ended a stuck colour picker"); kill(p, SIGKILL); first[p] = nil; AppModel.shared.tools.sampler = nil }
    /// Never leaves one behind when opennotch quits.
    func leave() { if timer != nil { Self.open().forEach(end) } }
}

/// Colour picker, text from the screen or a picture, and screen recording.
@MainActor final class ScreenTools: ObservableObject {
    @Published var text = ""
    @Published private(set) var reading = false
    @Published private(set) var recording: Date?
    @Published var problem = ""
    private var recorder: Process?, movie: URL?
    var sampler: NSColorSampler?
    private var selecting: Process?

    // MARK: Colour
    func pickColor() {
        guard sampler == nil else { return }
        AppModel.shared.notch.close(); NSApp.activate() // without this the picker may never hear a click or Escape
        let s = NSColorSampler(); sampler = s; SamplerGuard.shared.watch()
        s.show { [weak self] c in MainActor.assumeIsolated {
            self?.sampler = nil; guard let c else { return }; let h = c.hex
            Prefs.shared.c.colors.removeAll { $0 == h }; Prefs.shared.c.colors.insert(h, at: 0); if Prefs.shared.c.colors.count > 16 { Prefs.shared.c.colors.removeLast() }
            Self.copy(Self.write(h, Prefs.shared.c.colorFormat)); AppModel.shared.notch.open(.tools)
        } }
    }
    nonisolated static func write(_ hex: String, _ f: String) -> String {
        guard let c = NSColor(hex: hex) else { return hex }
        let r = c.redComponent, g = c.greenComponent, b = c.blueComponent
        switch f {
        case "RGB": return "rgb(\(Int((r * 255).rounded())), \(Int((g * 255).rounded())), \(Int((b * 255).rounded())))"
        case "HSL":
            let hi = max(r, g, b), lo = min(r, g, b), l = (hi + lo) / 2, d = hi - lo, s = d == 0 ? 0 : d / (1 - abs(2 * l - 1))
            var h = d == 0 ? 0 : hi == r ? ((g - b) / d).truncatingRemainder(dividingBy: 6) : hi == g ? (b - r) / d + 2 : (r - g) / d + 4; if h < 0 { h += 6 }
            return "hsl(\(Int((h * 60).rounded())), \(Int((s * 100).rounded()))%, \(Int((l * 100).rounded()))%)"
        case "Swift": return String(format: "Color(red: %.3f, green: %.3f, blue: %.3f)", r, g, b)
        default: return hex }
    }
    static func copy(_ s: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s, forType: .string) }

    // MARK: Text
    /// The Mac's own area selection takes the picture; the words are read on this Mac and the picture is deleted.
    func textFromScreen() {
        guard screenAllowed() else { return }
        let f = FileManager.default.temporaryDirectory.appending(path: "opennotch-\(UUID().uuidString).png")
        AppModel.shared.notch.close()
        guard selecting == nil else { return }
        // macOS's selection takes over the pointer, so it never stays longer than a minute, nor after opennotch quits.
        selecting = run(["-i", "-x", f.path]) { [weak self] _ in
            self?.selecting = nil
            guard FileManager.default.fileExists(atPath: f.path) else { return } // Escape was pressed
            self?.read(NSImage(contentsOf: f)); try? FileManager.default.removeItem(at: f); AppModel.shared.notch.open(.tools)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self, weak p = selecting] in if let p, p === self?.selecting { p.terminate() } }
    }
    func read(_ i: NSImage?) {
        guard let cg = i?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { problem = T("That is not a picture"); return }
        reading = true; problem = ""
        Task { let t = await Self.words(cg); reading = false; text = t; if t.isEmpty { problem = T("No text found") } else { Self.copy(t) } }
    }
    nonisolated static func words(_ i: CGImage) async -> String {
        await Task.detached(priority: .userInitiated) {
            let r = VNRecognizeTextRequest(); r.recognitionLevel = .accurate; r.usesLanguageCorrection = true; r.automaticallyDetectsLanguage = true
            try? VNImageRequestHandler(cgImage: i).perform([r]); return (r.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        }.value
    }

    // MARK: Recording
    func record(area: Bool) {
        guard recorder == nil, screenAllowed() else { return }
        AppModel.shared.notch.close()
        if area { ScreenArea.choose { [weak self] r in if let r { self?.begin(["-R", "\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))"]) } } } else { begin([]) }
    }
    private func begin(_ extra: [String]) {
        let f = DateFormatter(); f.locale = .init(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let u = URL.moviesDirectory.appending(path: "Recording \(f.string(from: .now)).mov"); movie = u
        recorder = run(["-v", "-x"] + (Prefs.shared.c.recordMic ? ["-g"] : []) + extra + [u.path]) { [weak self] _ in
            guard let self else { return }; self.recorder = nil; self.recording = nil
            if FileManager.default.fileExists(atPath: u.path) { AppModel.shared.shelf.add([u]); AppModel.shared.notch.show(.init(event: .recording, icon: "record.circle", tint: Ink.red, title: T("Recording saved"), detail: T("It is on the shelf"), page: .shelf, action: .open(u, "Open"))) }
            else { self.problem = T("The recording could not be saved") }
        }
        if recorder != nil { recording = .now }
    }
    func stopRecording() { recorder?.interrupt() }
    /// Nothing that holds the screen may outlive opennotch.
    func leave() { stopRecording(); selecting?.terminate(); ScreenArea.cancel(); SamplerGuard.shared.leave() }
    @discardableResult private func run(_ a: [String], _ done: @escaping @MainActor (Int32) -> Void) -> Process? {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture"); p.arguments = a
        p.terminationHandler = { p in let s = p.terminationStatus; DispatchQueue.main.async { MainActor.assumeIsolated { done(s) } } }
        do { try p.run(); return p } catch { problem = error.localizedDescription; return nil }
    }
    private func screenAllowed() -> Bool { if CGPreflightScreenCaptureAccess() { return true }; problem = T("Allow screen recording for opennotch first"); CGRequestScreenCaptureAccess(); return false }
}
/// Dims the screen and lets a rectangle be drawn.
@MainActor final class ScreenArea: NSView {
    private var from: NSPoint?, to: NSPoint?, done: (CGRect?) -> Void = { _ in }
    private static var window: NSWindow?, limit: DispatchWorkItem?
    static func cancel() { (window?.contentView as? ScreenArea)?.done(nil) }
    /// The dimmed layer goes away by itself when nothing is drawn for a while.
    private static func wait() { limit?.cancel(); let w = DispatchWorkItem { cancel() }; limit = w; DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: w) }
    static func choose(_ done: @escaping (CGRect?) -> Void) {
        guard window == nil, let s = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? .main else { return }
        final class W: NSPanel { override var canBecomeKey: Bool { true } }
        let w = W(contentRect: s.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false), v = ScreenArea(frame: .init(origin: .zero, size: s.frame.size))
        w.isOpaque = false; w.backgroundColor = .clear; w.level = .screenSaver; w.isReleasedWhenClosed = false; w.contentView = v; window = w
        v.done = { r in guard window != nil else { return }; limit?.cancel(); window?.orderOut(nil); window = nil; NSCursor.arrow.set(); done(r.map { .init(x: s.frame.minX + $0.minX, y: (NSScreen.screens[0].frame.maxY - s.frame.minY) - $0.maxY, width: $0.width, height: $0.height) }) }
        w.makeKeyAndOrderFront(nil); w.makeFirstResponder(v); NSCursor.crosshair.set(); wait()
    }
    override var acceptsFirstResponder: Bool { true }
    private var box: NSRect? { guard let a = from, let b = to else { return nil }; return .init(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)) }
    override func draw(_ r: NSRect) { NSColor.black.withAlphaComponent(0.35).setFill(); bounds.fill(); if let b = box { b.fill(using: .clear); NSColor.white.setStroke(); NSBezierPath(rect: b).stroke() } }
    override func mouseDown(with e: NSEvent) { from = e.locationInWindow; to = from }
    override func mouseDragged(with e: NSEvent) { to = e.locationInWindow; needsDisplay = true; Self.wait() }
    override func rightMouseDown(with e: NSEvent) { done(nil) }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func mouseUp(with e: NSEvent) { let b = box; done(b.map { $0.width > 20 && $0.height > 20 } == true ? b : nil) }
    override func keyDown(with e: NSEvent) { done(nil) }
}
