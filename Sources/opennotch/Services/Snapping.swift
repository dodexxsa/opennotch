import SwiftUI
import ApplicationServices
import Carbon.HIToolbox

struct SnapLayout: Identifiable { var id: Int, zones: [CGRect]
    static let all: [SnapLayout] = {
        let h = 0.5, t = 1.0 / 3; func r(_ x: Double, _ y: Double, _ w: Double, _ k: Double) -> CGRect { .init(x: x, y: y, width: w, height: k) }
        return [[r(0, 0, h, 1), r(h, 0, h, 1)], [r(0, 0, 2 * t, 1), r(2 * t, 0, t, 1)], [r(0, 0, t, 1), r(t, 0, t, 1), r(2 * t, 0, t, 1)], [r(0, 0, h, 1), r(h, 0, h, h), r(h, h, h, h)], [r(0, 0, h, h), r(h, 0, h, h), r(0, h, h, h), r(h, h, h, h)], [r(0, 0, 1, 1)]].enumerated().map { .init(id: $0.offset, zones: $0.element) } }()
    static let size = CGSize(width: 640, height: 104)
    /// Where a zone's little picture sits inside the notch, from its top left. Drawing and pointing both use this.
    static func rect(_ l: Int, _ z: Int, top: CGFloat = 0) -> CGRect { let w: CGFloat = 88, h: CGFloat = 62, x0: CGFloat = 20 + CGFloat(l) * (w + 14.4), r = all[l].zones[z]; return CGRect(x: x0 + r.minX * w, y: top + 18 + r.minY * h, width: r.width * w, height: r.height * h).insetBy(dx: 1.5, dy: 1.5) }
}

/// Windows 11 style snapping: drag a window to the notch, drop it on a zone, then fill the other zones.
@MainActor final class Snapping: ObservableObject {
    @Published private(set) var hover: (layout: Int, zone: Int)?
    private weak var notch: NotchState?
    private var monitor: Any?, on = false, window: AXUIElement?, start: CGRect?, tries = 0, moving = false, looked = 0.0, undo: [CGRect] = [], assist: NSPanel?, clicks: Any?
    func set(on new: Bool, notch n: NotchState) {
        notch = n; guard new != on else { return }; on = new
        if new { monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] e in MainActor.assumeIsolated { e.type == .leftMouseUp ? self?.up() : self?.drag(e.timestamp) } } }
        else { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil; reset(); closeAssist() }
    }
    private func reset() { window = nil; start = nil; tries = 0; moving = false; if hover != nil { hover = nil }; notch?.snapping(false) }

    // MARK: Dragging

    /// Runs only while a mouse button is held and moved, and gives up quickly when no window follows the pointer.
    private func drag(_ t: TimeInterval) {
        guard tries < 8 || moving, t - looked > (moving ? 0.03 : 0.08) else { return }; looked = t
        if !moving {
            guard AXIsProcessTrusted() else { tries = 99; return }; tries += 1
            if window == nil { guard let w = Self.focused(), let f = Self.frame(w) else { return }; window = w; start = f; return }
            guard let w = window, let f = Self.frame(w), let s = start else { return }
            guard f.size == s.size, f.origin != s.origin else { return }; moving = true
        }
        let p = NSEvent.mouseLocation, s = AppModel.shared.screen.frame, near = abs(p.x - s.midX) < SnapLayout.size.width / 2 + 40 && s.maxY - p.y < (notch?.mode == .snap ? 170 : 60) && p.y <= s.maxY
        notch?.snapping(near); let h = near && notch?.mode == .snap ? hit(p, s) : nil
        if h?.layout != hover?.layout || h?.zone != hover?.zone { hover = h }
    }
    private func hit(_ p: NSPoint, _ s: NSRect) -> (layout: Int, zone: Int)? {
        let k = Ink.look.scale * NotchLayout.fit("snap"), top = notch?.hardware.height ?? 0, q = CGPoint(x: (p.x - s.midX) / k + SnapLayout.size.width / 2, y: (s.maxY - p.y - NotchLayout.gap(notch?.hardware ?? .zero)) / k)
        for l in SnapLayout.all { for z in l.zones.indices where SnapLayout.rect(l.id, z, top: top).insetBy(dx: -2, dy: -2).contains(q) { return (l.id, z) } }; return nil }
    private func up() {
        let h = hover, w = window, was = start; reset(); guard let h, let w else { return }
        // The dragged window settles first; then it is put in place.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self, let area = Self.area() else { return }; let zones = SnapLayout.all[h.layout].zones; if let was { self.undo = [was] }
            Self.place(w, zones[h.zone], in: area); if Prefs.shared.c.snapAssist, zones.count > 1 { self.offer(zones.indices.filter { $0 != h.zone }.map { zones[$0] }, used: [w]) }
        }
    }

    // MARK: Windows

    static func get(_ e: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil }
    static func focused() -> AXUIElement? { guard let a = NSWorkspace.shared.frontmostApplication, a.processIdentifier != getpid() else { return nil }; let e = AXUIElementCreateApplication(a.processIdentifier); AXUIElementSetMessagingTimeout(e, 0.25); return get(e, kAXFocusedWindowAttribute).map { $0 as! AXUIElement } }
    /// Accessibility counts from the top left of the first screen.
    static func frame(_ w: AXUIElement) -> CGRect? { var p = CGPoint.zero, s = CGSize.zero; guard let a = get(w, kAXPositionAttribute), let b = get(w, kAXSizeAttribute), AXValueGetValue(a as! AXValue, .cgPoint, &p), AXValueGetValue(b as! AXValue, .cgSize, &s) else { return nil }; return .init(origin: p, size: s) }
    static func set(_ w: AXUIElement, _ r: CGRect) {
        var p = r.origin, s = r.size; let size = AXValueCreate(.cgSize, &s)!, pos = AXValueCreate(.cgPoint, &p)!
        AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, size); AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, pos); AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, size) }
    /// The usable part of the screen the pointer is on, in Accessibility's coordinates.
    static func area() -> CGRect? { guard let s = NSScreen.screens.first(where: { $0.frame.insetBy(dx: -1, dy: -1).contains(NSEvent.mouseLocation) }) ?? .main, let first = NSScreen.screens.first else { return nil }; let v = s.visibleFrame; return .init(x: v.minX, y: first.frame.maxY - v.maxY, width: v.width, height: v.height) }
    static func rect(_ z: CGRect, in a: CGRect) -> CGRect { .init(x: (a.minX + z.minX * a.width).rounded(), y: (a.minY + z.minY * a.height).rounded(), width: (z.width * a.width).rounded(), height: (z.height * a.height).rounded()) }
    static func place(_ w: AXUIElement, _ z: CGRect, in a: CGRect) { set(w, rect(z, in: a)) }

    // MARK: Keys

    enum Side: String, CaseIterable { case left, right, up, down }
    /// Left and right take half; up or down after that takes the quarter, as in Windows.
    nonisolated static func next(_ now: CGRect, _ s: Side) -> CGRect? {
        func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 0.03 }
        let half = near(now.width, 0.5), left = near(now.minX, 0), tall = near(now.height, 1), full = near(now.width, 1) && tall
        switch s {
        case .left: return .init(x: 0, y: 0, width: 0.5, height: 1); case .right: return .init(x: 0.5, y: 0, width: 0.5, height: 1)
        case .up: return half && tall ? .init(x: left ? 0 : 0.5, y: 0, width: 0.5, height: 0.5) : .init(x: 0, y: 0, width: 1, height: 1)
        case .down: return half && tall ? .init(x: left ? 0 : 0.5, y: 0.5, width: 0.5, height: 0.5) : full ? nil : half ? .init(x: left ? 0 : 0.5, y: 0, width: 0.5, height: 1) : nil }
    }
    func key(_ s: Side) {
        guard on, let w = Self.focused(), let f = Self.frame(w), let a = Self.area() else { return }
        let now = CGRect(x: (f.minX - a.minX) / a.width, y: (f.minY - a.minY) / a.height, width: f.width / a.width, height: f.height / a.height)
        if let z = Self.next(now, s) { if s != .down, undo.isEmpty || !(abs(now.width - 0.5) < 0.03) { undo = [f] }; Self.place(w, z, in: a) } else if let u = undo.last { undo = []; Self.set(w, u) }
    }

    // MARK: Filling the rest

    struct Choice: Identifiable { var id = UUID(); var window: AXUIElement; var title: String; var icon: NSImage?; var pid: pid_t }
    private static func choices(except used: [AXUIElement]) -> [Choice] {
        NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isHidden && $0.processIdentifier != getpid() }.flatMap { a -> [Choice] in
            let e = AXUIElementCreateApplication(a.processIdentifier); AXUIElementSetMessagingTimeout(e, 0.2)
            return (get(e, kAXWindowsAttribute) as? [AXUIElement] ?? []).filter { w in get(w, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole && get(w, kAXMinimizedAttribute) as? Bool != true && !used.contains { CFEqual($0, w) } }
                .prefix(4).map { .init(window: $0, title: (get($0, kAXTitleAttribute) as? String).flatMap { $0.isEmpty ? nil : $0 } ?? a.localizedName ?? "", icon: a.icon, pid: a.processIdentifier) } }
    }
    private func offer(_ zones: [CGRect], used: [AXUIElement]) {
        closeAssist(); guard let z = zones.first, let a = Self.area(), let first = NSScreen.screens.first else { return }
        let c = Self.choices(except: used); guard !c.isEmpty else { return }; let r = Self.rect(z, in: a).insetBy(dx: 8, dy: 8)
        let p = NSPanel(contentRect: .init(x: r.minX, y: first.frame.maxY - r.maxY, width: r.width, height: r.height), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.level = .floating; p.isReleasedWhenClosed = false; p.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle]
        p.contentView = NSHostingView(rootView: SnapAssist(choices: c, pick: { [weak self] x in
            Self.place(x.window, z, in: a); AXUIElementPerformAction(x.window, kAXRaiseAction as CFString); NSRunningApplication(processIdentifier: x.pid)?.activate(); self?.offer(Array(zones.dropFirst()), used: used + [x.window]) }, close: { [weak self] in self?.closeAssist() }))
        p.orderFrontRegardless(); assist = p
        clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in MainActor.assumeIsolated { self?.closeAssist() } }
    }
    private func closeAssist() { assist?.orderOut(nil); assist = nil; if let clicks { NSEvent.removeMonitor(clicks) }; clicks = nil }
}
struct SnapPicker: View {
    @EnvironmentObject var snap: Snapping
    var body: some View {
        ZStack(alignment: .topLeading) { Color.clear
            ForEach(SnapLayout.all) { l in ForEach(l.zones.indices, id: \.self) { z in
                let r = SnapLayout.rect(l.id, z), on = snap.hover?.layout == l.id && snap.hover?.zone == z
                RoundedRectangle(cornerRadius: 5, style: .continuous).fill(on ? Ink.accent : Ink.text.opacity(0.24)).frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY)
            } }
        }.animation(.snappy(duration: 0.12), value: (snap.hover?.layout ?? -1) * 10 + (snap.hover?.zone ?? 0)).accessibilityLabel(T("Drop the window on a layout"))
    }
}
private struct SnapAssist: View {
    var choices: [Snapping.Choice], pick: (Snapping.Choice) -> Void, close: () -> Void
    var body: some View {
        VStack(spacing: 14) {
            HStack { Text(T("What goes here?")).font(.ui(size: 17, weight: .semibold)); Spacer(); Button(action: close) { Image(systemName: "xmark").fontWeight(.bold) }.buttonStyle(IconStyle()).accessibilityLabel(T("Close")) }
            ScrollView { LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 12)], spacing: 12) { ForEach(choices) { c in
                Button { pick(c) } label: { VStack(spacing: 7) { if let i = c.icon { Image(nsImage: i).resizable().frame(width: 52, height: 52) }; Text(c.title).font(.ui(size: 12, weight: .medium)).lineLimit(2, reservesSpace: true).multilineTextAlignment(.center) }.frame(maxWidth: .infinity).padding(12).card().contentShape(Rectangle()) }.buttonStyle(.plain) } } }.scrollIndicators(.never)
        }.padding(20).foregroundStyle(Ink.text).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).notchGlass(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

/// Global shortcuts. Carbon's hot keys need no permission and cost nothing while unused.
@MainActor final class HotKeys {
    enum Act: String, CaseIterable, Identifiable { case open, tools, clipboard, notes, left, right, up, down
        var id: String { rawValue }
        var label: String { switch self { case .open: "Open the notch"; case .tools: "Calculator and converter"; case .clipboard: "Clipboard"; case .notes: "Quick note"; case .left: "Window to the left half"; case .right: "Window to the right half"; case .up: "Window full, or top quarter"; case .down: "Window back, or bottom quarter" } }
        /// Key code and Carbon modifiers.
        var usual: [Int] { let m = controlKey | optionKey; return switch self { case .open: [kVK_Space, m]; case .tools: [kVK_ANSI_C, m]; case .clipboard: [kVK_ANSI_V, m]; case .notes: [kVK_ANSI_N, m]; case .left: [kVK_LeftArrow, m]; case .right: [kVK_RightArrow, m]; case .up: [kVK_UpArrow, m]; case .down: [kVK_DownArrow, m] } }
        var snaps: Bool { [.left, .right, .up, .down].contains(self) }
    }
    private var refs: [EventHotKeyRef] = [], handler: EventHandlerRef?
    var run: (Act) -> Void = { _ in }
    static func keys(_ a: Act) -> [Int] { Prefs.shared.c.shortcuts[a.rawValue] ?? a.usual }
    func settle() {
        refs.forEach { UnregisterEventHotKey($0) }; refs = []; guard !Snapshot.asked else { return }
        if handler == nil { var t = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, e, me in var k = EventHotKeyID(); GetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &k)
                if let me { let h = Unmanaged<HotKeys>.fromOpaque(me).takeUnretainedValue(), i = Int(k.id); MainActor.assumeIsolated { if Act.allCases.indices.contains(i) { h.run(Act.allCases[i]) } } }; return noErr }, 1, &t, Unmanaged.passUnretained(self).toOpaque(), &handler) }
        let c = Prefs.shared.c, snap = c.has(.snap) && c.snapKeys && Prefs.shared.mode.snapping
        for (i, a) in Act.allCases.enumerated() where a.snaps ? snap : c.keys {
            let k = Self.keys(a); guard k.count == 2, k[1] != 0 else { continue }; var r: EventHotKeyRef?
            if RegisterEventHotKey(UInt32(k[0]), UInt32(k[1]), .init(signature: 0x6F6E, id: UInt32(i)), GetApplicationEventTarget(), 0, &r) == noErr, let r { refs.append(r) } }
    }
    static func text(_ k: [Int]) -> String {
        guard k.count == 2, k[1] != 0 else { return T("None") }; var s = ""; for (m, c) in [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")] where k[1] & m != 0 { s += c }
        let named = [kVK_Space: T("Space"), kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_Escape: "⎋"]; if let n = named[k[0]] { return s + n }
        guard let src = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(), let p = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return s + "?" }
        let d = Unmanaged<CFData>.fromOpaque(p).takeUnretainedValue() as Data; var dead: UInt32 = 0, n = 0, u = [UniChar](repeating: 0, count: 4)
        d.withUnsafeBytes { _ = UCKeyTranslate($0.bindMemory(to: UCKeyboardLayout.self).baseAddress!, UInt16(k[0]), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &n, &u) }; return s + String(utf16CodeUnits: u, count: n).uppercased()
    }
}
