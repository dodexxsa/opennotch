import SwiftUI

struct ShelfItem: Identifiable, Equatable { var id: UUID, url: URL, name: String
    /// The original is gone, in the Trash, or on a disk that is not connected.
    var missing = false
}

@MainActor final class ShelfService: ObservableObject {
    @Published var items: [ShelfItem] = []
    @Published var selection = Set<UUID>()
    /// Files another app promised and is still writing.
    @Published private(set) var arriving = Set<UUID>()
    private(set) var isDraggingOut = false
    private var sendNext = false

    private let store: ShelfStore
    private var entries: [ShelfStore.Entry] = []
    private weak var notch: NotchState?
    private let promiseQueue: OperationQueue = { let q = OperationQueue(); q.qualityOfService = .userInitiated; return q }()

    init(store: ShelfStore = .standard) { self.store = store }

    func start(notch: NotchState) {
        self.notch = notch
        entries = store.load(); publish(); refresh()
    }

    // MARK: Contents

    /// Keeps files. Nothing is moved: normal files are remembered where they are, vanishing ones are copied.
    func add(_ urls: [URL]) {
        var new: [ShelfStore.Entry] = []
        for u in urls where u.isFileURL {
            let u = u.standardizedFileURL
            guard !(entries + new).contains(where: { $0.path == u.path }) else { continue }
            do { new.append(store.isTemporary(u) && !u.path.hasPrefix(store.copies.path) ? try store.adopt(u) : store.entry(u)) }
            catch { NSLog("opennotch: could not keep \(u.lastPathComponent): \(error)"); NSSound.beep() }
        }
        insert(new)
    }
    func remove(_ id: UUID) { remove([id]) }
    func remove(_ ids: Set<UUID>) {
        let gone = entries.filter { ids.contains($0.id) }
        entries.removeAll { ids.contains($0.id) }; selection.subtract(ids)
        store.save(entries); publish(); gone.forEach(store.discard)
    }
    func clear() { remove(Set(entries.map(\.id))) }

    private func insert(_ new: [ShelfStore.Entry]) {
        guard !new.isEmpty else { return }
        entries.insert(contentsOf: new, at: 0); store.save(entries); publish()
        if sendNext { sendNext = false; let u = new.map { URL(fileURLWithPath: $0.path) }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.airdrop(u) } }
    }
    private func publish(missing: Set<UUID>? = nil) {
        let lost = missing ?? Set(items.filter(\.missing).map(\.id))
        let next = entries.map { ShelfItem(id: $0.id, url: URL(fileURLWithPath: $0.path), name: $0.name, missing: lost.contains($0.id)) }
        if next != items { withAnimation(.snappy(duration: 0.25)) { items = next } }
    }
    /// Looks for every file again (they may have been renamed, moved or deleted) without blocking the interface.
    func refresh() {
        let now = entries, store = store
        guard !now.isEmpty else { return }
        Task.detached(priority: .utility) {
            let found = now.map { ($0.id, store.resolve($0)) }
            await MainActor.run { [weak self] in self?.apply(found) }
        }
    }
    private func apply(_ found: [(UUID, ShelfStore.Entry?)]) {
        var changed = false, missing = Set<UUID>()
        for (id, e) in found {
            guard let i = entries.firstIndex(where: { $0.id == id }) else { continue }
            guard let e else { missing.insert(id); continue }
            if e.path != entries[i].path || e.bookmark != entries[i].bookmark { entries[i] = e; changed = true }
        }
        if changed { store.save(entries) }
        publish(missing: missing)
    }
    /// The files to act on for one tile: the whole selection if the tile is part of it.
    func targets(_ id: UUID) -> [ShelfItem] {
        let ids = selection.contains(id) ? selection : [id]
        // A file renamed a moment ago may not have been noticed yet.
let lost = Set(items.filter(\.missing).map(\.id))
        apply(entries.map { e in
            if ids.contains(e.id), lost.contains(e.id) || !FileManager.default.fileExists(atPath: e.path) { return (e.id, store.resolve(e)) }
            return (e.id, lost.contains(e.id) ? nil : e)
        })
        return items.filter { ids.contains($0.id) && !$0.missing }
    }

    // MARK: Actions

    func open(_ id: UUID) { let t = targets(id); if t.isEmpty { NSSound.beep() } else { t.forEach { NSWorkspace.shared.open($0.url) } } }
    func reveal(_ id: UUID) { let t = targets(id); if !t.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(t.map(\.url)) } }
    func copy(_ id: UUID) {
        let t = targets(id); guard !t.isEmpty else { return }
        NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects(t.map { $0.url as NSURL })
    }
    /// Choosing files without dragging.
    func chooseFiles(airdrop send: Bool = false) {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.allowsMultipleSelection = true; p.prompt = send ? "AirDrop" : T("Add"); p.message = T(send ? "Choose files to send with AirDrop" : "Choose files to keep in the notch")
        notch?.close(); NSApp.activate()
        p.begin { [weak self] r in
            guard r == .OK else { return }
            if send { self?.airdrop(p.urls); return }
            self?.sendNext = false; self?.add(p.urls); self?.notch?.open(.shelf)
        }
    }
    func draggingOut(_ on: Bool) { isDraggingOut = on; seen = NSPasteboard(name: .drag).changeCount }

    /// Hands files to the Mac's own AirDrop window, where the person picks who gets them.
    func airdrop(_ urls: [URL]) {
        let files = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !files.isEmpty, let s = NSSharingService(named: .sendViaAirDrop), s.canPerform(withItems: files) else { NSSound.beep(); return }
        notch?.close(); NSApp.activate(); s.perform(withItems: files)
    }

    // MARK: Drops

    /// Called by the drop views. Returns false when the drag held nothing opennotch can keep.
    func receive(_ pb: NSPasteboard, airdrop send: Bool = false) -> Bool {
        guard ShelfIntake.canRead(pb) else { return false }
        let files = ShelfIntake.files(pb), promised = files.isEmpty ? ShelfIntake.promised(pb) : [], loose = files.isEmpty ? ShelfIntake.loose(pb) : nil
        if send, !files.isEmpty {
            dragging = false
            // Let AppKit finish the drop before the notch closes and AirDrop opens.
            DispatchQueue.main.async { [weak self] in self?.notch?.endDrop(); self?.airdrop(files) }
            return true
        }
        sendNext = send // a picture or promised file is kept first, then sent
        if !files.isEmpty { add(files) }
        else if !promised.isEmpty { promised.forEach { fetch($0, fallback: promised.count == 1 ? loose : nil) } }
        else if let loose { keep(loose) }
        else { return false }
        dragging = false
        // The drop view disappears when the page changes, so let AppKit finish with it first.
        DispatchQueue.main.async { [weak self] in self?.notch?.open(.shelf) }
        return true
    }
    private func keep(_ l: (name: String, data: Data)) {
        do { insert([try store.write(l.data, name: l.name)]) } catch { NSLog("opennotch: could not keep \(l.name): \(error)"); NSSound.beep() }
    }
    private func fetch(_ r: NSFilePromiseReceiver, fallback: (name: String, data: Data)?) {
        let ticket = UUID(), store = store
        guard let folder = try? store.newFolder(ticket) else { if let fallback { keep(fallback) }; return }
        arriving.insert(ticket)
        var left = max(1, r.fileNames.count)
        r.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: promiseQueue) { url, error in
            // Each file gets a folder of its own, like every other copy.
            let kept = error == nil ? try? store.adopt(url, move: true) : nil
            if let error { NSLog("opennotch: promised file failed: \(error)") }
            DispatchQueue.main.async { MainActor.assumeIsolated { [weak self] in
                guard let self else { return }
                if let kept { self.insert([kept]) } else if let fallback { self.keep(fallback) } else { NSSound.beep() }
                left -= 1
                if left <= 0 { self.arriving.remove(ticket); try? FileManager.default.removeItem(at: folder) }
            } }
        }
        // Stop showing progress if the other app never delivers.
        DispatchQueue.main.asyncAfter(deadline: .now() + 120) { [weak self] in self?.arriving.remove(ticket) }
    }

    // MARK: Noticing drags anywhere on screen

    private var monitors: [Any] = [], seen = 0, lastLook = 0.0, dragging = false, ticker: Timer?
    func set(drops on: Bool) { if on, monitors.isEmpty { watchDrags() } else if !on, !monitors.isEmpty { monitors.forEach(NSEvent.removeMonitor); monitors = [] } }
    private func watchDrags() {
        seen = NSPasteboard(name: .drag).changeCount
        let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] e in
            MainActor.assumeIsolated {
                switch e.type {
                case .leftMouseDown: self?.seen = NSPasteboard(name: .drag).changeCount
                case .leftMouseDragged: self?.look(e.timestamp)
                default: self?.dragEnded()
                }
            }
        }
        if let m { monitors.append(m) }
    }
    /// A real drag puts something new on the drag pasteboard; moving a window or selecting text does not.
    private func look(_ time: TimeInterval) {
        guard !dragging, !isDraggingOut, time - lastLook > 0.08 else { return }
        lastLook = time
        let pb = NSPasteboard(name: .drag), count = pb.changeCount
        guard count != seen, let types = pb.types, !types.isEmpty else { return }
        seen = count
        guard ShelfIntake.isWorthCatching(types, from: NSWorkspace.shared.frontmostApplication?.bundleIdentifier) else { return }
        dragging = true; notch?.fileDrag(true)
        // Also covers a missed mouse-up, and a notch that was still closing when the drag began.
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self, self.dragging else { t.invalidate(); return }
                if NSEvent.pressedMouseButtons & 1 == 0 { self.dragEnded() } else if self.notch?.mode == .closed { self.notch?.fileDrag(true) }
            }
        }
    }
    private func dragEnded() {
        guard dragging else { return }
        ticker?.invalidate(); ticker = nil
        // The mouse-up arrives just before the drop itself; give the drop time to land.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, self.dragging else { return }
            self.dragging = false; self.notch?.fileDrag(false)
        }
    }
}
