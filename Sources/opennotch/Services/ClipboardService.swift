import SwiftUI

struct Clip: Identifiable, Equatable {
    enum Kind: Equatable { case text(String), link(URL), image(Data), files([URL]) }
    var id = UUID()
    var kind: Kind
    var date = Date.now
    var app: String?, bundle: String?, pinned = false
    var words: String? { switch kind { case .text(let s): s; case .link(let u): u.absoluteString; case .files(let u): u.map(\.path).joined(separator: "\n"); case .image: nil } }
    var bytes: Int { switch kind { case .text(let s): s.utf8.count; case .image(let d): d.count; default: 200 } }
}

/// The last things copied. Kept in memory only, so nothing you copy is ever written to disk by opennotch.
@MainActor final class ClipboardService: ObservableObject {
    @Published private(set) var clips: [Clip] = []
    @Published var paused = false { didSet { UserDefaults.standard.set(paused, forKey: "clipboardPaused"); schedule() } }
    /// macOS asks before an app may read what others copied. Until that is allowed opennotch does not look.
    @Published private(set) var blocked = false
    static let mostBytes = 40_000_000
    static var most: Int { min(200, max(5, Prefs.shared.c.clipMax)) }
    private let board: NSPasteboard, own = NSPasteboard.PasteboardType("app.opennotch.clip")
    private var seen = 0, timer: Timer?, asleep = false

    private let pins: URL
    /// Only pinned text and links are written to disk, so they are still there after a restart.
    init(board: NSPasteboard = .general, folder: URL = Prefs.folder) {
        self.board = board; pins = folder.appending(path: "Pinned.json")
        clips = ((try? Data(contentsOf: pins)).flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? []).map { t in Clip(kind: Self.kind(t), pinned: true) }
    }
    private func savePins() {
        let t = clips.filter(\.pinned).compactMap { c -> String? in switch c.kind { case .text(let s): s; case .link(let u): u.absoluteString; default: nil } }
        if t.isEmpty { try? FileManager.default.removeItem(at: pins) } else { try? FileManager.default.createDirectory(at: pins.deletingLastPathComponent(), withIntermediateDirectories: true); try? JSONEncoder().encode(t).write(to: pins, options: .atomic) }
    }
    func pin(_ c: Clip) { guard let i = clips.firstIndex(where: { $0.id == c.id }) else { return }; clips[i].pinned.toggle(); sort(); savePins() }
    private func sort() { clips = clips.filter(\.pinned) + clips.filter { !$0.pinned } }
    private var on = false
    func set(on new: Bool) { guard new != on else { return }; on = new; if new { seen = board.changeCount } else { clips = clips.filter(\.pinned) }; schedule() }

    func start() {
        paused = UserDefaults.standard.bool(forKey: "clipboardPaused")
        seen = board.changeCount
        let w = NSWorkspace.shared.notificationCenter, d = DistributedNotificationCenter.default()
        for (c, n, off) in [(w, NSWorkspace.screensDidSleepNotification, true), (w, NSWorkspace.screensDidWakeNotification, false),
                            (d as NotificationCenter, Notification.Name("com.apple.screenIsLocked"), true), (d as NotificationCenter, Notification.Name("com.apple.screenIsUnlocked"), false)] {
            c.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.asleep = off; self?.schedule() } }
        }
        schedule()
    }
    /// macOS has no "something was copied" event, so compare one number: often while the Mac is in use, rarely when it is not.
    private func schedule() {
        timer?.invalidate(); timer = nil
        guard on, !paused, !asleep else { return }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        let every = idle > 60 ? 5.0 : 1.0
        let t = Timer(timeInterval: every, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.look(); self?.schedule() } }
        t.tolerance = every * 0.4; RunLoop.main.add(t, forMode: .common); timer = t
    }
    func look() {
        guard !Snapshot.asked else { return }
        let n = board.changeCount; guard n != seen else { return }
        refreshAccess(); seen = n
        guard !blocked, let k = Self.read(board, own: own) else { return }
        let a = NSWorkspace.shared.frontmostApplication; guard !Prefs.shared.c.clipIgnore.contains(a?.bundleIdentifier ?? "-") else { return }
        insert(.init(kind: k, app: a?.localizedName, bundle: a?.bundleIdentifier))
    }
    func refreshAccess() {
        guard !Snapshot.asked else { return }
        let a = board === NSPasteboard.general ? board.accessBehavior : .alwaysAllow
        let b = a == .ask || a == .alwaysDeny || (a == .default && !UserDefaults.standard.bool(forKey: "clipboardAsked"))
        if b != blocked { blocked = b }
    }
    /// One read makes macOS ask, and puts opennotch in System Settings where it can be set to Allow.
    func requestAccess() {
        UserDefaults.standard.set(true, forKey: "clipboardAsked")
        _ = board.string(forType: .string); refreshAccess()
        if blocked, let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard") { NSWorkspace.shared.open(u) }
    }
    func insert(_ c: Clip) {
        var c = c; if clips.contains(where: { $0.kind == c.kind && $0.pinned }) { c.pinned = true }
        clips.removeAll { $0.kind == c.kind }; clips.insert(c, at: 0); sort()
        var sum = 0, n = 0; clips = clips.filter { if $0.pinned { return true }; n += 1; sum += $0.bytes; return n <= Self.most && sum <= Self.mostBytes }
    }
    func copy(_ c: Clip, plain: Bool = false) {
        board.clearContents()
        if plain, let t = c.words { board.setString(t, forType: .string); seen = board.changeCount; return }
        switch c.kind {
        case .text(let s): board.setString(s, forType: .string)
        case .link(let u): board.writeObjects([u as NSURL]); board.setString(u.absoluteString, forType: .string)
        case .image(let d): board.setData(d, forType: NSBitmapImageRep(data: d) != nil && d.starts(with: [0x89, 0x50]) ? .png : .tiff)
        case .files(let u): board.writeObjects(u.map { $0 as NSURL })
        }
        seen = board.changeCount
        var c = c; c.date = .now; insert(c)
    }
    func remove(_ c: Clip) { clips.removeAll { $0.id == c.id }; if c.pinned { savePins() } }
    func clear() { clips = clips.filter(\.pinned) }

    /// Marks used by password managers and by apps that put something there for a moment.
    nonisolated static let secret: Set<String> = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType",
        "com.agilebits.onepassword", "com.typeit4me.clipping", "de.petermaurer.TransientPasteboardType", "Pasteboard generator type", "com.apple.is-sensitive"]
    nonisolated static func kind(_ s: String) -> Clip.Kind {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.contains(where: \.isWhitespace), let u = URL(string: t), let h = u.host(), h.contains("."), ["http", "https"].contains(u.scheme?.lowercased()) { return .link(u) }; return .text(s)
    }
    static func read(_ pb: NSPasteboard, own: NSPasteboard.PasteboardType? = nil) -> Clip.Kind? {
        let types = pb.types ?? []
        guard !types.isEmpty, !types.contains(where: { secret.contains($0.rawValue) || $0 == own }) else { return nil }
        if types.contains(.fileURL), let u = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !u.isEmpty { return .files(u) }
        if let s = pb.string(forType: .string), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard s.utf8.count <= 2_000_000 else { return nil }
            return kind(s)
        }
        for t in [NSPasteboard.PasteboardType.png, .tiff] { if types.contains(t), let d = pb.data(forType: t), d.count <= 15_000_000 { return .image(d) } }
        return nil
    }
}
