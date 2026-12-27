import SwiftUI
import Combine

/// Never key, never main: the keyboard always belongs to the password field.
final class LockPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ r: NSRect, to s: NSScreen?) -> NSRect { r }
    /// Dropping the content stops all SwiftUI work at once.
    override func close() { contentView = nil; super.close() }
}
private final class LockHost: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
}

/// The chosen pieces above the lock screen, one small window each. Windows and views exist only while the Mac is locked and its display is on.
@MainActor final class LockScreenController: ObservableObject {
    let model: AppModel
    @Published private(set) var isLocked = false
    let ui = LockUI()
    /// The display with the lock screen. Tests replace it with a place outside every display.
    var screenFrame: () -> NSRect? = { NSScreen.screens.first?.frame }
    private(set) var panels: [LockKind: LockPanel] = [:]
    private var displayAsleep = false, bag = Set<AnyCancellable>(), live = Set<AnyCancellable>(), change = 0

    init(model: AppModel) {
        self.model = model
        ui.change = { [weak self] in self?.setMode($0) }
    }

    func start() {
        if LockPreview.runIfAsked() { return }
        let d = DistributedNotificationCenter.default(), w = NSWorkspace.shared.notificationCenter
        d.publisher(for: .init("com.apple.screenIsLocked")).sink { [weak self] _ in self?.set(locked: true) }.store(in: &bag)
        d.publisher(for: .init("com.apple.screenIsUnlocked")).sink { [weak self] _ in self?.set(locked: false) }.store(in: &bag)
        w.publisher(for: NSWorkspace.screensDidSleepNotification).sink { [weak self] _ in self?.displayAsleep = true; self?.refresh() }.store(in: &bag)
        w.publisher(for: NSWorkspace.screensDidWakeNotification).sink { [weak self] _ in
            self?.displayAsleep = false; self?.set(locked: Self.sessionIsLocked) }.store(in: &bag)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification).sink { [weak self] _ in
            guard let self, !self.panels.isEmpty else { return }
            self.tearDown(); self.refresh() }.store(in: &bag)
        set(locked: Self.sessionIsLocked)
    }

    /// Puts any window that is already on screen above the lock screen too. False if this Mac does not allow it.
    @discardableResult func attachToLockSpace(_ window: NSWindow) -> Bool { LockSpace.attach(window) }
    /// Undoes `attachToLockSpace` and returns the window to the desktop.
    func detachFromLockSpace(_ window: NSWindow) {
        guard LockSpace.detach(window) else { return }
        window.orderOut(nil); window.orderFrontRegardless()
    }

    static var sessionIsLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    func set(locked: Bool) {
        if locked != isLocked { isLocked = locked; Prefs.shared.locked = locked; if locked { ui.mode = Prefs.shared.c.lock.startMode } }
        refresh()
    }

    func featureChanged() { guard isLocked else { return }; if Prefs.shared.c.has(.lock) { tearDown(); refresh() } else { tearDown() } }
    private func refresh() {
        guard isLocked, !displayAsleep, Prefs.shared.c.has(.lock) else { return isLocked ? tearDown() : fadeOut() }
        guard live.isEmpty else { return }
        let m = model, all: [ObservableObjectPublisher] = [m.weather.objectWillChange, m.spotify.objectWillChange, m.calendar.objectWillChange, m.timer.objectWillChange, m.power.objectWillChange, m.todos.objectWillChange, m.claude.objectWillChange, m.downloads.objectWillChange]
        // These fire just before a value changes, so look a moment later.
        Publishers.MergeMany(all).receive(on: DispatchQueue.main).sink { [weak self] _ in self?.sync() }.store(in: &live)
        sync()
    }
    /// Opens a window for every piece that is switched on and has something to show, and closes the others.
    private func sync() { guard !live.isEmpty else { return }; for k in LockKind.allCases { show(Prefs.shared.c.lock.piece(k).on && k.ready(model), k) } }

    private func show(_ on: Bool, _ kind: LockKind) {
        guard on else { panels.removeValue(forKey: kind)?.close(); return }
        guard panels[kind] == nil, let screen = screenFrame() else { return }
        let p = LockPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.isMovable = false
        p.hidesOnDeactivate = false; p.isReleasedWhenClosed = false; p.animationBehavior = .none; p.ignoresMouseEvents = kind != .player
        p.level = .screenSaver; p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        p.appearance = NSAppearance(named: Prefs.shared.look.isLight ? .aqua : .darkAqua)
        let host = LockHost(rootView: AnyView(LockPieceView(kind: kind, screen: screen.size).environmentObject(ui).inject(model)))
        host.sizingOptions = []; host.autoresizingMask = []
        host.frame = .init(origin: .zero, size: screen.size)
        let box = NSView(); box.autoresizesSubviews = false; box.addSubview(host); p.contentView = box
        panels[kind] = p
        fit(p, rect(kind, ui.mode))
        p.alphaValue = 0; p.orderFrontRegardless()
        guard LockSpace.attach(p) else { p.close(); panels[kind] = nil; return }
        NSAnimationContext.runAnimationGroup { $0.duration = 0.3; p.animator().alphaValue = 1 }
    }
    private func rect(_ k: LockKind, _ m: LockMode) -> CGRect { Prefs.shared.c.lock.rect(k, m, screenFrame()?.size ?? .zero) }
    /// Moves the window over `r` (top-left screen points) and slides its content the other way, so nothing appears to move.
    private func fit(_ p: LockPanel, _ r: CGRect, margin: CGFloat = LockLayout.margin) {
        guard let s = screenFrame(), let host = p.contentView?.subviews.first else { return }
        var f = r.insetBy(dx: -margin, dy: -margin)
        f.size.height = min(f.height, s.height - LockLayout.bottomFree - f.minY) // never over the password field
        let y = s.height - f.maxY
        p.setFrame(.init(x: s.minX + f.minX, y: s.minY + y, width: f.width, height: f.height), display: false)
        host.setFrameOrigin(.init(x: -f.minX, y: -y))
        p.displayIfNeeded()
    }

    private func setMode(_ m: LockMode) {
        let old = ui.mode
        guard m != old else { return }
        change += 1; let id = change
        // Cover start and end while the spring runs, then shrink back so the rest of the screen stays clickable.
        if let w = panels[.weather] { fit(w, rect(.weather, old).union(rect(.weather, m)), margin: 24) }
        if let p = panels[.player] { fit(p, rect(.player, .compact).union(rect(.player, .big)).union(rect(.player, .lyrics)), margin: 24) }
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(calm ? .easeOut(duration: 0.2) : .spring(response: 0.46, dampingFraction: 0.82), completionCriteria: .removed) { ui.mode = m } completion: { [weak self] in
            guard let self, self.change == id else { return }
            for k in [LockKind.weather, .player] { if let p = self.panels[k] { self.fit(p, self.rect(k, m)) } }
        }
    }

    private func tearDown() {
        live.removeAll(); change += 1
        panels.values.forEach { $0.close() }; panels = [:]
    }
    private func fadeOut() {
        let old = Array(panels.values)
        live.removeAll(); change += 1; panels = [:]
        guard !old.isEmpty else { return }
        old.forEach { $0.ignoresMouseEvents = true }
        NSAnimationContext.runAnimationGroup { $0.duration = 0.12; old.forEach { $0.animator().alphaValue = 0 } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { old.forEach { $0.close() } }
    }
}
