import SwiftUI
import Combine

final class NotchPanel: NSPanel {
    var locked = false
    override var canBecomeKey: Bool { !locked }
    override func constrainFrameRect(_ r: NSRect, to s: NSScreen?) -> NSRect { r }
    convenience init(frame: NSRect) {
        self.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = false; isMovable = false; hidesOnDeactivate = false; becomesKeyOnlyIfNeeded = true; isReleasedWhenClosed = false
        level = .init(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3); ignoresMouseEvents = true
    }
}

/// A fixed transparent panel at the top centre. Only the notch's own rectangle takes the mouse.
@MainActor final class NotchWindowController {
    let panel: NotchPanel, model: AppModel
    private var monitors: [Any] = [], bag = Set<AnyCancellable>(), closeWork: DispatchWorkItem?, openWork: DispatchWorkItem?
    private let hover = HoverPanel()
    private var lookTimer: Timer?, follower: Timer?, extras: [Int: (panel: NotchPanel, hover: HoverPanel)] = [:], shown = ""

    init(model: AppModel) {
        self.model = model; panel = NotchPanel(frame: .init(x: 0, y: 0, width: 960, height: 480))
        panel.contentView = NSHostingView(rootView: NotchRoot().inject(model).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top))
        place(); panel.orderFrontRegardless()
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification).sink { [weak self] _ in Task { @MainActor in self?.shown = ""; self?.place() } }.store(in: &bag)
        model.lock.$isLocked.removeDuplicates().dropFirst().receive(on: RunLoop.main).sink { [weak self] on in
            guard let self else { return }
            self.panel.locked = on; self.model.notch.setLocked(on)
            if on { self.panel.resignKey(); self.panel.ignoresMouseEvents = true; if Prefs.shared.c.has(.lock) { _ = self.model.lock.attachToLockSpace(self.panel) } }
            else { self.model.lock.detachFromLockSpace(self.panel); self.panel.orderFrontRegardless() }
            self.settle()
        }.store(in: &bag)
        hover.entered = { [weak self] in if !Ink.look.click { self?.wantOpen() } }
        hover.clicked = { [weak self] in self?.openNow() }
        hover.left = { [weak self] in self?.openWork?.cancel(); self?.openWork = nil }
        model.layoutChanged = { [weak self] in DispatchQueue.main.async { self?.settle() } }
        model.settingsChanged = { [weak self] in DispatchQueue.main.async { self?.place() } }
        model.notch.$mode.sink { [weak self] _ in DispatchQueue.main.async { self?.settle() } }.store(in: &bag)
    }

    // MARK: Screens

    /// The Mac's own camera notch on a screen. `--fake-notch` stands in for one in tests.
    static func hardware(_ s: NSScreen) -> CGSize {
        if CommandLine.arguments.contains("--fake-notch") { return .init(width: 190, height: 33) }
        guard s.safeAreaInsets.top > 0, let a = s.auxiliaryTopLeftArea, let b = s.auxiliaryTopRightArea else { return .zero }
        return .init(width: b.minX - a.maxX, height: s.safeAreaInsets.top)
    }
    private static func builtIn(_ s: NSScreen) -> Bool { (s.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID).map { CGDisplayIsBuiltin($0) != 0 } ?? false }
    private func choose() -> Int {
        let all = NSScreen.screens, pointer = all.firstIndex { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? 0
        switch Prefs.shared.c.screens { case .main: return 0; case .builtIn: return all.firstIndex(where: Self.builtIn) ?? 0; case .pointer: return pointer; case .all: return all.indices.contains(model.screenIndex) ? model.screenIndex : 0 }
    }
    /// Puts the notch on the chosen screen, and a closed copy on the others where that is wanted.
    func place(on wanted: Int? = nil) {
        let all = NSScreen.screens; guard !all.isEmpty else { return }
        let i = wanted ?? choose(), s = all[min(i, all.count - 1)], c = Prefs.shared.c, k = Ink.look.scale, hw = Self.hardware(s); model.screenIndex = i
        let big = NotchLayout.largest(), key = "\(big) \(Prefs.shared.locked && !c.lock.notch) \(i) \(all.map(\.frame)) \(c.screens) \(c.fullScreen) \(k) \(Ink.look.isLight) \(Ink.look.form) \(hw)"; guard key != shown else { return }; shown = key
        model.screenIndex = i; if model.notch.hardware != hw { model.notch.hardware = hw }
        let w = min(s.frame.width, big.width * k + 80), h = min(s.frame.height, (big.height + hw.height) * k + 50)
        panel.setFrame(.init(x: s.frame.midX - w / 2, y: s.frame.maxY - h, width: w, height: h), display: true); dress(panel); dress(hover)
        extras.values.forEach { $0.panel.close(); $0.hover.close() }; extras = [:]
        if c.screens == .all { for (j, o) in all.enumerated() where j != i {
            let hw = Self.hardware(o), p = NotchPanel(frame: .init(x: o.frame.midX - w / 2, y: o.frame.maxY - 90, width: w, height: 90)), pad = HoverPanel()
            p.contentView = NSHostingView(rootView: NotchRoot(only: hw).inject(model).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)); dress(p); dress(pad); p.orderFrontRegardless()
            pad.entered = { [weak self] in if !Ink.look.click { self?.move(to: j) } }; pad.clicked = { [weak self] in self?.move(to: j); self?.openNow() }
            pad.setFrame(rect(on: o, mode: .closed, hardware: hw), display: false); pad.orderFrontRegardless(); extras[j] = (p, pad)
        } }
        follower?.invalidate(); follower = nil
        if c.screens == .pointer, all.count > 1 { let t = Timer(timeInterval: 0.8, repeats: true) { [weak self] _ in MainActor.assumeIsolated { guard let self, self.model.notch.mode == .closed else { return }; let n = self.choose(); if n != self.model.screenIndex { self.place(on: n) } } }; t.tolerance = 0.4; RunLoop.main.add(t, forMode: .common); follower = t }
        panel.alphaValue = Prefs.shared.locked && !c.lock.notch ? 0 : 1
        settle()
    }
    private func move(to i: Int) { guard model.notch.mode == .closed else { return }; place(on: i); if !Ink.look.click { wantOpen() } }
    private func dress(_ p: NSPanel) {
        p.collectionBehavior = Prefs.shared.c.fullScreen ? [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle] : [.canJoinAllSpaces, .stationary, .fullScreenNone, .ignoresCycle]
        p.appearance = NSAppearance(named: Ink.look.isLight ? .aqua : .darkAqua) }

    // MARK: Opening and closing

    /// Closed, opennotch only waits for the pointer to enter a notch-sized window. The mouse is followed only while something is open,
    /// so moving it around the rest of the screen never wakes opennotch.
    private func settle() {
        let mode = model.notch.mode, locked = model.notch.locked, busy = mode != .closed && !locked
        if busy, monitors.isEmpty {
            let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseUp, .leftMouseDown]
            if let g = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] e in self?.mouse(e) }) { monitors.append(g) }
            if let l = NSEvent.addLocalMonitorForEvents(matching: mask.union(.keyDown), handler: { [weak self] e in
                guard e.type == .keyDown else { if e.window === self?.panel || e.window === self?.hover { self?.mouse(e) }; return e }
                if e.keyCode == 53, e.window === self?.panel, self?.model.notch.mode == .open { self?.model.notch.holdOpen = false; self?.model.notch.close(); return nil } // Escape
                return e }) { monitors.append(l) }
        } else if !busy, !monitors.isEmpty { monitors.forEach(NSEvent.removeMonitor); monitors = [] }
        // Mouse events can get lost, for example when another app swallows a drag. So look by itself too, but only while something is open.
        let every = mode == .drop ? 0.05 : 0.4
        if !busy || lookTimer?.timeInterval != every { lookTimer?.invalidate(); lookTimer = nil }
        if busy, lookTimer == nil {
            let t = Timer(timeInterval: every, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.track(dragging: NSEvent.pressedMouseButtons != 0) } }
            t.tolerance = every / 4; RunLoop.main.add(t, forMode: .common); lookTimer = t
        }
        if mode == .open, model.notch.pinned, !panel.isKeyWindow { panel.makeKey() } // so Escape and typing work at once
        if mode == .closed, panel.isKeyWindow { NotchKeyboard.release() }
        if mode == .closed, !locked {
            closeWork?.cancel(); closeWork = nil; panel.ignoresMouseEvents = true
            let r = rect(); if hover.frame != r { hover.setFrame(r, display: false) }
            if !hover.isVisible { hover.orderFrontRegardless(); if r.contains(NSEvent.mouseLocation), !Ink.look.click { wantOpen() } }
            for (j, e) in extras where NSScreen.screens.indices.contains(j) { let s = NSScreen.screens[j]; e.hover.setFrame(rect(on: s, mode: .closed, hardware: Self.hardware(s)), display: false) }
        } else {
            if hover.isVisible { hover.orderOut(nil) }
            track()
        }
    }
    private func rect() -> NSRect { rect(on: model.screen, mode: model.notch.mode, hardware: model.notch.hardware) }
    private func rect(on s: NSScreen, mode: NotchMode, hardware hw: CGSize) -> NSRect {
        let l = NotchLayout.current(model, mode: mode, hardware: hw), k = Ink.look.scale, g = NotchLayout.gap(hw)
        return .init(x: s.frame.midX - l.width * k / 2, y: s.frame.maxY - l.height * k - g, width: l.width * k, height: l.height * k + g + 2)
    }
    /// Opens after a short dwell, so crossing the menu bar does not trigger it.
    private func wantOpen() {
        guard openWork == nil, model.notch.mode == .closed, !model.notch.locked, NSEvent.pressedMouseButtons == 0 else { return }
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.openWork = nil
            if self.model.notch.mode == .closed, self.rect().contains(NSEvent.mouseLocation) { self.model.notch.open(hover: true) }
        }
        openWork = w; DispatchQueue.main.asyncAfter(deadline: .now() + Ink.look.openDelay, execute: w)
    }
    private func openNow() { openWork?.cancel(); openWork = nil; if model.notch.mode == .closed { model.notch.open(hover: true) } }
    private func mouse(_ e: NSEvent) {
        if e.type == .leftMouseDown, model.notch.pinned, !rect().insetBy(dx: -8, dy: -8).contains(NSEvent.mouseLocation) { model.notch.pinned = false }
        track(dragging: e.type == .leftMouseDragged) }
    private func track(dragging: Bool = false) {
        guard !model.notch.locked, model.notch.mode != .closed, model.notch.mode != .snap else { panel.ignoresMouseEvents = true; return }
        let r = rect(), p = NSEvent.mouseLocation, inside = r.insetBy(dx: -8, dy: -8).contains(p)
        // While a file is dragged, take the mouse only near the notch so drops on windows below still work.
        let pass = !(inside || (model.notch.mode == .drop && r.insetBy(dx: -40, dy: -40).contains(p)))
        if panel.ignoresMouseEvents != pass { panel.ignoresMouseEvents = pass }
        if inside { closeWork?.cancel(); closeWork = nil; model.notch.pinned = false; return }
        guard model.notch.mode == .open, !model.notch.pinned, closeWork == nil, !dragging else { return }
        let w = DispatchWorkItem { [weak self] in self?.closeWork = nil; self?.model.notch.close() }
        closeWork = w; DispatchQueue.main.asyncAfter(deadline: .now() + Ink.look.closeDelay, execute: w)
    }
}

/// An invisible window over the closed notch that reports the pointer entering and leaving.
final class HoverPanel: NSPanel {
    var entered: () -> Void = {}, left: () -> Void = {}, clicked: () -> Void = {}
    override var canBecomeKey: Bool { false }
    override func constrainFrameRect(_ r: NSRect, to s: NSScreen?) -> NSRect { r }
    init() {
        super.init(contentRect: .init(x: 0, y: 0, width: 250, height: 34), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = false; isMovable = false; hidesOnDeactivate = false; isReleasedWhenClosed = false; animationBehavior = .none
        level = .init(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 4); collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        ignoresMouseEvents = false; contentView = Pad()
    }
    private final class Pad: NSView {
        override func updateTrackingAreas() {
            super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(.init(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        }
        override func mouseEntered(with e: NSEvent) { (window as? HoverPanel)?.entered() }
        override func mouseExited(with e: NSEvent) { (window as? HoverPanel)?.left() }
        override func mouseDown(with e: NSEvent) { (window as? HoverPanel)?.clicked() }
    }
}
