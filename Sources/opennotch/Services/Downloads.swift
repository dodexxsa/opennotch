import SwiftUI
import ApplicationServices

struct ProgressItem: Identifiable, Equatable {
    enum Kind { case browser, steam, app }
    var id: String, kind: Kind, name: String, detail = "", fraction: Double? = nil, bytes = 0.0, total = 0.0, speed = 0.0, left: Double? = nil, url: URL? = nil, app: URL? = nil, finished = false, began = Date.now
}

/// Downloads from any browser, Steam games, and progress bars of chosen apps, in one list.
@MainActor final class Downloads: ObservableObject {
    @Published private(set) var items: [ProgressItem] = []
    @Published private(set) var recent: [ProgressItem] = []
    var active: [ProgressItem] { items.filter { !$0.finished } }
    /// The one the closed notch shows: the furthest along that reports a percentage.
    var top: ProgressItem? { active.max { ($0.fraction ?? -1) < ($1.fraction ?? -1) } }
    nonisolated static let partial = ["crdownload", "download", "part", "opdownload", "partial"]

    private let folder: URL, queue = DispatchQueue(label: "app.opennotch.downloads", qos: .utility)
    private var stream: FSEventStreamRef?, subscriber: Any?, live: [URL: Progress] = [:], timer: Timer?, seen: [String: (bytes: Double, at: Date)] = [:], on = false
    init(folder: URL = .downloadsDirectory) { self.folder = folder }

    func set(on new: Bool) {
        guard new != on else { return }; on = new
        if new {
            // Browsers share their progress with the Finder this way; it brings the total size.
            subscriber = Progress.addSubscriber(forFileURL: folder) { [weak self] p in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.joined(p) } }
                return { DispatchQueue.main.async { MainActor.assumeIsolated { self?.leave(p) } } }
            }
            var c = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
            stream = FSEventStreamCreate(nil, { _, info, _, _, _, _ in guard let info else { return }; let me = Unmanaged<Downloads>.fromOpaque(info).takeUnretainedValue(); DispatchQueue.main.async { MainActor.assumeIsolated { me.scan() } } },
                                         &c, [folder.path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1, FSEventStreamCreateFlags(kFSEventStreamCreateFlagNone))
            if let stream { FSEventStreamSetDispatchQueue(stream, queue); FSEventStreamStart(stream) }
            scan()
        } else {
            if let subscriber { Progress.removeSubscriber(subscriber) }; subscriber = nil
            if let stream { FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream) }; stream = nil
            timer?.invalidate(); timer = nil; live = [:]; seen = [:]; items.removeAll { $0.kind == .browser }
        }
    }
    private func joined(_ p: Progress) { guard on, let u = p.fileURL else { return }; live[u.standardizedFileURL] = p; scan() }
    private func leave(_ p: Progress) { live = live.filter { $0.value !== p }; scan() }

    /// The unfinished file and the name it will get.
    nonisolated static func files(in folder: URL) -> [(file: URL, name: String, bytes: Double, total: Double)] {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        return ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []).compactMap { u in
            guard partial.contains(u.pathExtension.lowercased()) else { return nil }
            var name = u.deletingPathExtension().lastPathComponent, bytes = 0.0, total = 0.0, date = Date.distantPast
            if u.pathExtension.lowercased() == "download", let i = NSDictionary(contentsOf: u.appending(path: "Info.plist")) { // Safari
                bytes = (i["DownloadEntryProgressBytesSoFar"] as? NSNumber)?.doubleValue ?? 0; total = (i["DownloadEntryProgressTotalToLoad"] as? NSNumber)?.doubleValue ?? 0
                if let p = i["DownloadEntryPath"] as? String { name = (p as NSString).lastPathComponent.replacingOccurrences(of: ".download", with: "") }
                date = (try? u.appending(path: name).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .now
            } else { let v = try? u.resourceValues(forKeys: Set(keys)); bytes = Double(v?.fileSize ?? 0); date = v?.contentModificationDate ?? .now
                if u.pathExtension == "part" { // Firefox: "name.x7Gh2.zip.part" beside an empty "name.zip"
                    let bits = name.split(separator: "."); if bits.count >= 3, bits[bits.count - 2].count >= 6 { name = (bits.dropLast(2) + bits.suffix(1)).joined(separator: ".") } } }
            guard date.timeIntervalSinceNow > -900 else { return nil } // left behind by an old, broken download
            if name.hasPrefix("Unconfirmed ") { name = "" }
            return (u, name, bytes, total)
        }
    }
    func scan() {
        guard on else { return }
        let folder = folder
        queue.async { let f = Self.files(in: folder); DispatchQueue.main.async { MainActor.assumeIsolated { [weak self] in self?.apply(f) } } }
    }
    private func apply(_ files: [(file: URL, name: String, bytes: Double, total: Double)]) {
        guard on else { return }
        var next: [ProgressItem] = [], used = Set<URL>()
        for f in files {
            let id = f.file.path, p = live.first { u, _ in u == f.file.standardizedFileURL || (!f.name.isEmpty && u.lastPathComponent == f.name) }; if let p { used.insert(p.key) }
            var i = items.first { $0.id == id } ?? ProgressItem(id: id, kind: .browser, name: "")
            i.name = !f.name.isEmpty ? f.name : p.map { $0.key.pathExtension == "crdownload" ? T("Download") : $0.key.lastPathComponent } ?? T("Download"); fill(&i, bytes: f.bytes, total: f.total, p?.value); i.url = f.file; next.append(i)
        }
        for (u, p) in live where !used.contains(u) { let id = u.path; var i = items.first { $0.id == id } ?? ProgressItem(id: id, kind: .browser, name: u.lastPathComponent); fill(&i, bytes: 0, total: 0, p); i.url = u; next.append(i) }
        for old in items where old.kind == .browser && !next.contains(where: { $0.id == old.id }) { ended(old) }
        replace(.browser, next)
        let busy = !next.isEmpty
        if busy, timer == nil { let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.scan() } }; t.tolerance = 0.3; RunLoop.main.add(t, forMode: .common); timer = t } else if !busy { timer?.invalidate(); timer = nil; seen = [:] }
    }
    private func fill(_ i: inout ProgressItem, bytes: Double, total: Double, _ p: Progress?) {
        var b = bytes, t = total; if let p, p.totalUnitCount > 0 { t = max(t, Double(p.totalUnitCount)); b = max(b, Double(p.completedUnitCount)) }
        if let o = seen[i.id] { let s = Date.now.timeIntervalSince(o.at); if s >= 0.8 { let now = max(0, b - o.bytes) / s; i.speed = i.speed == 0 ? now : i.speed * 0.6 + now * 0.4; seen[i.id] = (b, .now) } } else { seen[i.id] = (b, .now) }
        i.bytes = b; i.total = t; i.fraction = t > 0 ? min(1, b / t) : nil; i.left = t > b && i.speed > 1000 ? (t - b) / i.speed : nil
    }
    /// A download that is gone from the folder either became its final file or was cancelled.
    private func ended(_ old: ProgressItem) {
        guard let u = old.url else { return }; seen[old.id] = nil
        let f = FileManager.default, named = folder.appending(path: old.name); var final: URL?
        if f.fileExists(atPath: named.path), Self.fresh(named) { final = named } else {
            final = ((try? f.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.addedToDirectoryDateKey, .fileSizeKey], options: .skipsHiddenFiles)) ?? []).filter { !Self.partial.contains($0.pathExtension.lowercased()) && $0 != u && Self.fresh($0) }.max { Self.added($0) < Self.added($1) } }
        guard let final else { return }
        var d = old; d.finished = true; d.fraction = 1; d.url = final; d.name = final.lastPathComponent; done(d, .download, T("Downloaded"))
    }
    nonisolated private static func added(_ u: URL) -> Date { let v = try? u.resourceValues(forKeys: [.addedToDirectoryDateKey, .contentModificationDateKey]); return max(v?.addedToDirectoryDate ?? .distantPast, v?.contentModificationDate ?? .distantPast) }
    nonisolated private static func fresh(_ u: URL) -> Bool { ((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 1) > 0 && added(u).timeIntervalSinceNow > -12 }
    private func done(_ d: ProgressItem, _ e: Event, _ text: String) {
        recent.removeAll { $0.id == d.id || ($0.url != nil && $0.url == d.url) }; recent.insert(d, at: 0); if recent.count > 12 { recent.removeLast() }
        AppModel.shared.notch.show(.init(event: e, icon: e.icon, tint: Ink.green, title: d.name, detail: text, page: .downloads, action: d.url.map { .open($0, "Open") }, seconds: 5))
    }
    func clearRecent() { recent = [] }
    private func replace(_ k: ProgressItem.Kind, _ n: [ProgressItem]) { let all = items.filter { $0.kind != k } + n; if all != items { items = all } }

    /// Steam and other apps report here.
    func report(_ k: ProgressItem.Kind, _ n: [ProgressItem]) {
        for old in items where old.kind == k && !n.contains(where: { $0.id == old.id }) && (old.fraction ?? 0) > 0.97 { var d = old; d.finished = true; d.fraction = 1; d.url = nil; done(d, .progress, T(k == .steam ? "Installed" : "Finished")) }
        replace(k, n)
    }
}

/// Steam's own files say which games are downloading; a running game is seen by where its app lives.
@MainActor final class Steam: ObservableObject {
    struct Game: Equatable { var name: String, since: Date, pid: Int32 }
    @Published private(set) var playing: Game?
    private weak var downloads: Downloads?
    private let root: URL, queue = DispatchQueue(label: "app.opennotch.steam", qos: .utility)
    private var stream: FSEventStreamRef?, timer: Timer?, on = false, tokens: [NSObjectProtocol] = []
    init(root: URL = URL.applicationSupportDirectory.appending(path: "Steam/steamapps")) { self.root = root }
    var installed: Bool { FileManager.default.fileExists(atPath: root.path) }
    func set(on new: Bool, downloads d: Downloads) {
        downloads = d; guard new != on, !new || installed else { return }; on = new
        let w = NSWorkspace.shared.notificationCenter
        if new {
            tokens = [w.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] n in let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication; MainActor.assumeIsolated { a.map { self?.launched($0) } } },
                      w.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] n in let p = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier; MainActor.assumeIsolated { if let self, self.playing?.pid == p { self.playing = nil; AppModel.shared.automation.check() } } }]
            NSWorkspace.shared.runningApplications.forEach(launched)
            var c = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
            stream = FSEventStreamCreate(nil, { _, info, _, _, _, _ in guard let info else { return }; let me = Unmanaged<Steam>.fromOpaque(info).takeUnretainedValue(); DispatchQueue.main.async { MainActor.assumeIsolated { me.read() } } }, &c, [root.path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 3, 0)
            if let stream { FSEventStreamSetDispatchQueue(stream, queue); FSEventStreamStart(stream) }; read()
        } else { tokens.forEach(w.removeObserver); tokens = []; if let stream { FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream) }; stream = nil; playing = nil; d.report(.steam, []) }
    }
    private func launched(_ a: NSRunningApplication) {
        guard let p = a.bundleURL?.path, let r = p.range(of: "/steamapps/common/") else { return }
        playing = .init(name: a.localizedName ?? p[r.upperBound...].split(separator: "/").first.map(String.init) ?? "Game", since: a.launchDate ?? .now, pid: a.processIdentifier); AppModel.shared.automation.check()
    }
    private func read() { let r = root; queue.async { let n = Self.downloading(r); DispatchQueue.main.async { MainActor.assumeIsolated { [weak self] in guard let self, self.on else { return }; self.downloads?.report(.steam, n) } } } }
    nonisolated static func values(_ s: String) -> [String: String] { var d: [String: String] = [:]; for l in s.split(separator: "\n") { let p = l.split(separator: "\"", omittingEmptySubsequences: false); if p.count >= 5, d[String(p[1])] == nil { d[String(p[1])] = String(p[3]) } }; return d }
    nonisolated static func downloading(_ root: URL) -> [ProgressItem] {
        ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "acf" }.compactMap { (u: URL) -> ProgressItem? in
            guard let v = (try? String(contentsOf: u, encoding: .utf8)).map(values), let id = v["appid"], let all = v["BytesToDownload"].flatMap(Double.init), all > 0, let got = v["BytesDownloaded"].flatMap(Double.init), let flags = v["StateFlags"].flatMap(Int.init), flags != 4 else { return nil }
            let staged = v["BytesStaged"].flatMap(Double.init) ?? 0, toStage = v["BytesToStage"].flatMap(Double.init) ?? 0
            return .init(id: "steam\(id)", kind: .steam, name: v["name"] ?? "Steam", detail: T(got < all ? "Downloading" : "Installing"), fraction: got < all ? got / all : toStage > 0 ? staged / toStage : 1, bytes: got, total: all, app: URL(fileURLWithPath: "/Applications/Steam.app")) }
    }
}

/// Reads the progress bar an app shows in its own window, through Accessibility. Looks only while a chosen app is running.
@MainActor final class AppProgress {
    private weak var downloads: Downloads?
    private var on = false, timer: Timer?, tokens: [NSObjectProtocol] = [], busy = false
    private let queue = DispatchQueue(label: "app.opennotch.progress", qos: .utility)
    func set(on new: Bool, downloads d: Downloads) {
        downloads = d; guard new != on else { return }; on = new; let w = NSWorkspace.shared.notificationCenter
        if new { for n in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] { tokens.append(w.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }) }; look() }
        else { tokens.forEach(w.removeObserver); tokens = []; timer?.invalidate(); timer = nil; d.report(.app, []) }
    }
    func look() {
        timer?.invalidate(); timer = nil; guard on, !busy, AXIsProcessTrusted() else { return }
        let want = Set(Prefs.shared.c.progressApps), apps = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier.map(want.contains) ?? false }.map { ($0.processIdentifier, $0.bundleIdentifier!, $0.localizedName ?? "", $0.bundleURL) }
        guard !apps.isEmpty else { downloads?.report(.app, []); return }
        busy = true
        queue.async {
            let found = apps.compactMap { a -> ProgressItem? in Self.bar(a.0).map { .init(id: a.1, kind: .app, name: a.2, detail: $0.1, fraction: $0.0, app: a.3) } }
            DispatchQueue.main.async { MainActor.assumeIsolated { [weak self] in
                guard let self else { return }; self.busy = false; guard self.on else { return }; self.downloads?.report(.app, found)
                let t = Timer(timeInterval: found.isEmpty ? 12 : 3, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }; t.tolerance = found.isEmpty ? 4 : 1; RunLoop.main.add(t, forMode: .common); self.timer = t } }
        }
    }
    nonisolated static func bar(_ pid: pid_t) -> (Double, String)? {
        let app = AXUIElementCreateApplication(pid); AXUIElementSetMessagingTimeout(app, 0.4)
        func get(_ e: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil }
        var line = (get(app, kAXWindowsAttribute) as? [AXUIElement] ?? []), n = 0; let end = Date.now + 1.2
        while !line.isEmpty, n < 700, .now < end {
            let e = line.removeFirst(); n += 1
            if get(e, kAXRoleAttribute) as? String == kAXProgressIndicatorRole, let v = (get(e, kAXValueAttribute) as? NSNumber)?.doubleValue {
                let hi = (get(e, kAXMaxValueAttribute) as? NSNumber)?.doubleValue ?? 1, lo = (get(e, kAXMinValueAttribute) as? NSNumber)?.doubleValue ?? 0
                if hi > lo, v > lo { return (min(1, (v - lo) / (hi - lo)), (get(e, kAXDescriptionAttribute) as? String) ?? "") } }
            line += get(e, kAXChildrenAttribute) as? [AXUIElement] ?? []
        }
        return nil
    }
}

struct ProgressRow: View {
    var i: ProgressItem, compact = false
    var body: some View {
        HStack(spacing: 11) {
            Image(nsImage: i.finished && i.url != nil ? NSWorkspace.shared.icon(forFile: i.url!.path) : i.app.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSWorkspace.shared.icon(for: .init(filenameExtension: (i.name as NSString).pathExtension) ?? .data)).resizable().frame(width: compact ? 22 : 30, height: compact ? 22 : 30)
            VStack(alignment: .leading, spacing: 4) {
                HStack { Text(i.name).fontWeight(.semibold).lineLimit(1).truncationMode(.middle); Spacer(minLength: 6); if !i.finished, let f = i.fraction { Text("\(Int(f * 100))%").fontWeight(.semibold).monospacedDigit() } }
                if !i.finished { Meter(style: .slim, level: i.fraction ?? 0, ink: Ink.accent).frame(height: 5) }
                if !compact { Text(words).font(.ui(size: 12)).foregroundStyle(Ink.second).monospacedDigit().lineLimit(1) }
            }
        }
    }
    private var words: String {
        if i.finished { return T(i.kind == .browser ? "Downloaded" : i.kind == .steam ? "Installed" : "Finished") }
        func b(_ v: Double) -> String { ByteCountFormatter.string(fromByteCount: Int64(v), countStyle: .file) }
        return [i.detail, i.total > 0 ? "\(b(i.bytes)) / \(b(i.total))" : i.bytes > 0 ? b(i.bytes) : "", i.speed > 1000 ? b(i.speed) + "/s" : "", i.left.map { T("%@ left", ClaudeService.time($0)) } ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
struct DownloadsPage: View {
    @EnvironmentObject var downloads: Downloads
    @EnvironmentObject var steam: Steam
    @EnvironmentObject var shelf: ShelfService
    var body: some View {
        VStack(spacing: 8) {
            if let g = steam.playing { HStack(spacing: 10) { Image(systemName: "gamecontroller.fill").foregroundStyle(Ink.accent); Text(g.name).fontWeight(.semibold).lineLimit(1); Spacer(); Text(g.since, style: .timer).monospacedDigit().foregroundStyle(Ink.second) }.padding(12).card() }
            if downloads.items.isEmpty && downloads.recent.isEmpty { EmptyNote(title: "Nothing is downloading", detail: "Downloads from any browser, Steam games and app progress show up here.", button: nil) } else {
                ScrollView { VStack(spacing: 12) {
                    ForEach(downloads.active) { ProgressRow(i: $0) }
                    ForEach(downloads.recent) { r in HStack { ProgressRow(i: r); if let u = r.url { TextButton("Open") { NSWorkspace.shared.open(u) }; TextButton("Show") { NSWorkspace.shared.activateFileViewerSelecting([u]) }; TextButton("Keep on shelf") { shelf.add([u]) } } } }
                }.padding(.horizontal, 4) }.scrollIndicators(.never)
                if !downloads.recent.isEmpty { HStack { Spacer(); TextButton("Clear") { downloads.clearRecent() } }.frame(height: 24) }
            }
        }.padding(.init(top: 8, leading: 22, bottom: 14, trailing: 22))
    }
}
