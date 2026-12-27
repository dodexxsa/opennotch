import SwiftUI

/// Takes drops for the shelf. AppKit's own destination, because SwiftUI's drops lose promised files.
struct ShelfDropTarget: NSViewRepresentable {
    @Binding var hovering: Bool
    var action: (NSPasteboard) -> Bool
    func makeNSView(context: Context) -> Target { Target() }
    func updateNSView(_ v: Target, context: Context) { v.action = action; v.hover = { on in if hovering != on { hovering = on } } }

    final class Target: NSView {
        var hover: (Bool) -> Void = { _ in }, action: (NSPasteboard) -> Bool = { _ in false }
        override init(frame: NSRect) { super.init(frame: frame); registerForDraggedTypes(ShelfIntake.accepted) }
        required init?(coder: NSCoder) { nil }
        /// Clicks go to the views around it; drags still find it because it is registered.
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        private func answer(_ s: NSDraggingInfo) -> NSDragOperation {
            guard ShelfIntake.canRead(s.draggingPasteboard) else { return [] }
            // Never .move: the source app would delete the original.
            return [NSDragOperation.copy, .generic, .link].first { s.draggingSourceOperationMask.contains($0) } ?? []
        }
        override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { let a = answer(s); hover(!a.isEmpty); return a }
        override func draggingUpdated(_ s: NSDraggingInfo) -> NSDragOperation { answer(s) }
        override func draggingExited(_ s: NSDraggingInfo?) { hover(false) }
        override func draggingEnded(_ s: NSDraggingInfo) { hover(false) }
        override func prepareForDragOperation(_ s: NSDraggingInfo) -> Bool { true }
        override func performDragOperation(_ s: NSDraggingInfo) -> Bool { action(s.draggingPasteboard) }
    }
}

/// The mouse side of one shelf tile: click to select, double click to open, right click for the menu, drag to take the file out.
struct ShelfTileMouse: NSViewRepresentable {
    var id: UUID
    func makeNSView(context: Context) -> Tile { Tile() }
    func updateNSView(_ v: Tile, context: Context) { v.id = id }

    final class Tile: NSView, NSDraggingSource, NSMenuDelegate {
        var id = UUID()
        private var down: NSPoint?, wasHeld = false
        private var shelf: ShelfService { AppModel.shared.shelf }
        private var notch: NotchState { AppModel.shared.notch }
        override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }

        override func mouseDown(with e: NSEvent) {
            down = e.locationInWindow
            if e.modifierFlags.contains(.command) || e.modifierFlags.contains(.shift) { shelf.selection.formSymmetricDifference([id]) }
            else if !shelf.selection.contains(id) { shelf.selection = [id] }
        }
        override func mouseUp(with e: NSEvent) {
            defer { down = nil }
            guard down != nil else { return }
            if e.clickCount == 2 { shelf.open(id) }
            else if !e.modifierFlags.contains(.command), !e.modifierFlags.contains(.shift) { shelf.selection = [id] }
        }
        override func mouseDragged(with e: NSEvent) {
            guard let d = down, hypot(e.locationInWindow.x - d.x, e.locationInWindow.y - d.y) > 4 else { return }
            down = nil
            let files = shelf.targets(id); guard !files.isEmpty else { return }
            let at = convert(d, from: nil)
            let items = files.enumerated().map { i, f in
                let item = NSDraggingItem(pasteboardWriter: ShelfWriter(f.url)), o = CGFloat(min(i, 5)) * 5
                item.setDraggingFrame(.init(x: at.x - 28 + o, y: at.y - 28 - o, width: 56, height: 56), contents: ShelfThumbnails.shared.ready(f.url) ?? NSWorkspace.shared.icon(forFile: f.url.path))
                return item
            }
            let s = beginDraggingSession(with: items, event: e, source: self)
            s.animatesToStartingPositionsOnCancelOrFail = true
        }

        // Copy only, so no app can move the original away.
        func draggingSession(_ s: NSDraggingSession, sourceOperationMaskFor c: NSDraggingContext) -> NSDragOperation { c == .outsideApplication ? .copy : [] }
        func ignoreModifierKeys(for s: NSDraggingSession) -> Bool { true }
        func draggingSession(_ s: NSDraggingSession, willBeginAt p: NSPoint) { wasHeld = notch.holdOpen; notch.holdOpen = true; shelf.draggingOut(true) }
        func draggingSession(_ s: NSDraggingSession, movedTo p: NSPoint) {
            // The notch's window is much larger than the notch; keep it out of the way of whatever lies beneath.
            guard let w = window else { return }
            let l = NotchLayout.current(.shared), f = w.frame
            let k = Ink.look.scale, r = NSRect(x: f.midX - l.width * k / 2, y: f.maxY - l.height * k - 7, width: l.width * k, height: l.height * k + 9)
            if w.ignoresMouseEvents == r.contains(p) { w.ignoresMouseEvents = !r.contains(p) }
        }
        func draggingSession(_ s: NSDraggingSession, endedAt p: NSPoint, operation: NSDragOperation) { notch.holdOpen = wasHeld; shelf.draggingOut(false) }

        override func menu(for e: NSEvent) -> NSMenu? {
            if !shelf.selection.contains(id) { shelf.selection = [id] }
            let files = shelf.targets(id), m = NSMenu(); m.delegate = self; m.autoenablesItems = false
            func add(_ title: String, _ symbol: String, _ action: Selector, enabled: Bool = true) {
                let i = NSMenuItem(title: T(title), action: action, keyEquivalent: ""); i.target = self; i.isEnabled = enabled
                i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil); m.addItem(i)
            }
            add("Open", "arrow.up.forward.app", #selector(openFile), enabled: !files.isEmpty)
            add("Show in Finder", "folder", #selector(reveal), enabled: !files.isEmpty)
            add("Copy", "doc.on.doc", #selector(copyFile), enabled: !files.isEmpty)
            if !files.isEmpty { m.addItem(NSSharingServicePicker(items: files.map(\.url)).standardShareMenuItem) }
            m.addItem(.separator())
            let n = shelf.selection.count
            add(n > 1 ? T("Remove %@ files from the notch", n) : T("Remove from the notch"), "xmark", #selector(removeFile))
            return m
        }
        func menuWillOpen(_ m: NSMenu) { wasHeld = notch.holdOpen; notch.holdOpen = true }
        func menuDidClose(_ m: NSMenu) { notch.holdOpen = wasHeld }
        @objc private func openFile() { shelf.open(id) }
        @objc private func reveal() { shelf.reveal(id) }
        @objc private func copyFile() { shelf.copy(id) }
        @objc private func removeFile() { shelf.remove(shelf.selection.contains(id) ? shelf.selection : [id]) }
    }
}
