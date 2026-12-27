import SwiftUI

/// Looks up a translation; `%@` places are filled in order.
func T(_ key: String, _ args: CVarArg...) -> String {
    let s = Bundle.main.localizedString(forKey: key, value: key, table: nil)
    // Whole numbers go in as text: "%@" with an Int would crash.
    return args.isEmpty ? s : String(format: s, arguments: args.map { ($0 as? any BinaryInteger).map { "\($0)" } ?? $0 })
}

/// Every choice a person can make. Views change `c`; it is saved a moment later.
@MainActor final class Prefs: ObservableObject {
    static let shared = Prefs()
    @Published var c: Config { didSet { guard c != oldValue else { return }; Ink.look = look; save(); changed(oldValue) } }
    /// Set by a trigger; the hand-picked mode in `c.active` returns when it ends.
    @Published var automatic: String? { didSet { if automatic != oldValue { let old = c; Ink.look = look; changed(old) } } }
    /// While the Mac is locked, the lock screen may have a look of its own.
    @Published var locked = false { didSet { if locked != oldValue { let old = c; Ink.look = look; changed(old) } } }
    var look: Look { locked && c.lock.ownLook ? c.lock.look : mode.look }
    var onChange: [(Config) -> Void] = []
    private func changed(_ old: Config) { onChange.forEach { $0(old) } }
    let file: URL
    private var pending: DispatchWorkItem?
    /// OPENNOTCH_DATA points tests at a folder of their own.
    nonisolated static let ownFolder = ProcessInfo.processInfo.environment["OPENNOTCH_DATA"]
    nonisolated static let folder = ownFolder.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? URL.applicationSupportDirectory.appending(path: "opennotch", directoryHint: .isDirectory)

    init(folder: URL = Prefs.folder) {
        file = folder.appending(path: "Settings.json")
        if let d = try? Data(contentsOf: file) {
            if let r = Self.decode(d) { c = r } else {
                c = Config(); let aside = folder.appending(path: "Settings damaged.json")
                try? FileManager.default.removeItem(at: aside); try? FileManager.default.moveItem(at: file, to: aside)
            }
        } else { c = Config() }
        Ink.look = look
    }
    /// The mode in use. Setting it edits that mode.
    var mode: Mode {
        get { c.modes.first { $0.id == automatic ?? c.active } ?? c.modes.first { $0.id == c.active } ?? c.modes.first ?? Mode() }
        set { if let i = c.modes.firstIndex(where: { $0.id == mode.id }), c.modes[i] != newValue { c.modes[i] = newValue } }
    }
    func pick(_ id: String) { automatic = nil; if c.active != id { c.active = id }; Automation.handPicked() }
    func style(_ e: Event) -> EventStyle { mode.style(e) }
    /// A notification can bring its own style.
    func style(_ n: Notice) -> EventStyle { n.own ?? mode.style(n.event) }
    func style(of k: HUDKind) -> EventStyle { if case .notice(let n) = k { style(n) } else { mode.style(k.event) } }
    /// The pages on show: chosen in this mode, and belonging to a feature that is on.
    var pages: [Page] { let p = mode.shown.filter { $0.feature.map(c.has) ?? true }; return p.isEmpty ? [.home] : p }
    /// The pages with a button in the bar, in the person's order.
    var tabs: [Page] {
        let all = pages; if mode.allTabs || all.count <= Mode.few { return all }
        let f = all.filter(mode.favorites.contains); return f.isEmpty ? Array(all.prefix(4)) : f
    }
    /// The pages behind "All".
    var more: [Page] { let t = tabs; return pages.filter { !t.contains($0) } }

    private func save() {
        pending?.cancel(); let w = DispatchWorkItem { [weak self] in self?.saveNow() }
        pending = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: w)
    }
    func saveNow() {
        pending?.cancel(); pending = nil
        do { try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true); try Self.encode(c).write(to: file, options: .atomic) }
        catch { NSLog("opennotch: settings not saved: \(error)") }
    }

    // MARK: Files

    static func encode(_ c: Config) throws -> Data { let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]; return try e.encode(c) }
    private static func dict<V: Encodable>(_ v: V) -> [String: Any] { (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(v)) as? [String: Any]) ?? [:] }
    private static func merge(_ base: [String: Any], _ new: [String: Any]) -> [String: Any] {
        base.merging(new) { a, b in if let a = a as? [String: Any], let b = b as? [String: Any], !a.isEmpty { return merge(a, b) }; return b }
    }
    /// Reads files from any version: missing values come from the defaults, and one bad value does not spoil the rest.
    static func decode(_ d: Data) -> Config? {
        guard var o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], o["modes"] is [Any] || o["version"] != nil else { return nil }
        let base = dict(Config()), mode = dict(Mode())
        func read<V: Decodable>(_ v: [String: Any]) -> V? { (try? JSONSerialization.data(withJSONObject: v)).flatMap { try? JSONDecoder().decode(V.self, from: $0) } }
        func careful<V: Decodable>(_ base: [String: Any], _ new: [String: Any]) -> V? {
            if let v: V = read(merge(base, new)) { return v }
            var good = base; for (k, v) in new { var t = good; t[k] = merge(base, [k: v])[k]; if let _: V = read(t) { good = t } }
            return read(good)
        }
        if let m = o["modes"] as? [[String: Any]] {
            let fixed = m.compactMap { x -> Mode? in guard var r: Mode = careful(mode, x) else { return nil }
                let known = Set(r.pages.map(\.page)); r.pages += Page.allCases.filter { !known.contains($0) }.map { .init(page: $0, on: false) } // pages newer than the file
                if x["favorites"] == nil, let p = Mode.presets.first(where: { $0.preset == r.preset }) { r.favorites = p.favorites } // files from before there were favourites
                return r }
            o["modes"] = fixed.isEmpty ? nil : fixed.map(dict)
        }
        guard var c: Config = careful(base, o) else { return nil }
        if !c.modes.contains(where: { $0.id == c.active }) { c.active = c.modes.first?.id ?? "" }
        return c.modes.isEmpty ? nil : c
    }
    /// Without anything private or tied to this Mac.
    func exported() -> Data {
        var o = Self.dict(c); Config.local.forEach { o[$0] = nil }; o["app"] = "opennotch"
        if let l = o["launcher"] as? [String] { o["launcher"] = l.filter { $0.hasSuffix(".app") && !$0.hasPrefix(NSHomeDirectory()) } }
        return (try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys])) ?? Data()
    }
    static func readExport(_ d: Data) -> Config? {
        guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], o["app"] as? String == "opennotch" else { return nil }
        return decode(d)
    }
    private(set) var beforeImport: Config?
    func apply(imported n: Config) {
        beforeImport = c; var n = n
        n.custom = c.custom; n.vault = c.vault; n.jellyfin = c.jellyfin; n.spotifyClient = c.spotifyClient; n.reminders = c.reminders; n.setupDone = c.setupDone; n.setupStep = c.setupStep; automatic = nil; c = n
    }
    func undoImport() { if let b = beforeImport { beforeImport = nil; c = b } }
}
