import SwiftUI

struct ClaudeSession: Identifiable, Equatable {
    var id: String, name: String, folder: String, status: String, since: Date, asked: Date?, pid: Int32, desktop: Bool
    var busy: Bool { status == "busy" }
    var waiting: Bool { status == "waiting" }
    init?(_ d: [String: Any]) {
        guard let id = d["sessionId"] as? String, let pid = d["pid"] as? Int else { return nil }
        func date(_ k: String) -> Date? { (d[k] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) } }
        self.id = id; self.pid = Int32(pid); folder = d["cwd"] as? String ?? ""; status = d["status"] as? String ?? "idle"
        name = (d["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (folder as NSString).lastPathComponent
        since = date("statusUpdatedAt") ?? date("updatedAt") ?? .now; asked = date("promptedAt"); desktop = d["entrypoint"] as? String == "claude-desktop"
    }
}
struct ClaudeLimit: Equatable, Identifiable { var id: String, name: String, percent: Double, resets: Date? }

/// Shows what Claude Code is doing, from the status files it keeps in ~/.claude, and the plan limits its own `/usage` command reports.
/// opennotch never reads Claude's sign-in and sends nothing anywhere.
@MainActor final class ClaudeService: ObservableObject {
    enum LimitState: Equatable { case unknown, loading, ready, signedOut, unavailable }
    @Published private(set) var sessions: [ClaudeSession] = []
    @Published private(set) var work: [String: ClaudeTranscript] = [:]
    @Published private(set) var limits: [ClaudeLimit] = []
    @Published private(set) var limitState = LimitState.unknown
    @Published var chosen: String?
    var active: ClaudeSession? { sessions.first(where: \.busy) }
    /// Finished steps of the busy session, if it keeps a list.
    var progress: (done: Int, of: Int)? { active.flatMap { work[$0.id] }.flatMap { $0.steps.isEmpty ? nil : ($0.done, $0.steps.count) } }

    private weak var notch: NotchState?
    private let root: URL, queue = DispatchQueue(label: "app.opennotch.claude", qos: .utility)
    private var stream: FSEventStreamRef?, files: [String: URL] = [:], reading = Set<String>(), checked = Date.distantPast, warned = Set<String>()
    init(root: URL = URL.homeDirectory.appending(path: ".claude")) { self.root = root }
    nonisolated private static let own = URL.applicationSupportDirectory.appending(path: "opennotch/Claude", directoryHint: .isDirectory)

    func start(notch: NotchState) { self.notch = notch }
    private var on = false
    func set(on new: Bool) {
        guard new != on else { return }; on = new
        if new { loadSessions(); watch() } else { if let stream { FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream) }; stream = nil; sessions = []; work = [:]; files = [:] }
    }
    /// One system file watcher; opennotch sleeps until Claude writes something.
    private func watch() {
        guard FileManager.default.fileExists(atPath: root.path) else { return }
        var c = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let paths = [root.appending(path: "sessions").path, root.appending(path: "projects").path] as CFArray
        stream = FSEventStreamCreate(nil, { _, info, _, paths, _, _ in
            guard let info, let p = unsafeBitCast(paths, to: NSArray.self) as? [String] else { return }
            let me = Unmanaged<ClaudeService>.fromOpaque(info).takeUnretainedValue()
            DispatchQueue.main.async { MainActor.assumeIsolated { me.changed(p) } }
        }, &c, paths, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 2, FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes))
        if let stream { FSEventStreamSetDispatchQueue(stream, queue); FSEventStreamStart(stream) }
    }
    private func changed(_ paths: [String]) {
        if paths.contains(where: { $0.contains("/.claude/sessions/") || $0.hasPrefix(root.path + "/sessions") }) { loadSessions() }
        for s in sessions where paths.contains(where: { $0.hasSuffix("/\(s.id).jsonl") }) { read(s.id) }
    }
    func loadSessions() {
        let dir = root.appending(path: "sessions"), own = Self.own.path
        let all = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }
            .compactMap { (try? Data(contentsOf: $0)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }.flatMap(ClaudeSession.init) }
            .filter { $0.folder != own && (kill($0.pid, 0) == 0 || errno == EPERM) } // a crashed session leaves its file behind
            .sorted { ($0.busy ? 1 : 0, $0.since) > ($1.busy ? 1 : 0, $1.since) }
        guard all != sessions else { return }
        let old = sessions; sessions = all
        work = work.filter { k, _ in all.contains { $0.id == k } }; files = files.filter { k, _ in all.contains { $0.id == k } }
        if chosen == nil || !all.contains(where: { $0.id == chosen }) { chosen = all.first?.id }
        for n in all {
            guard let o = old.first(where: { $0.id == n.id }) else { if n.busy { read(n.id) }; continue }
            if o.status == n.status, o.asked == n.asked { continue }
            read(n.id)
            if let x = Self.notice(from: o, to: n) { say(x); if !n.busy { chosen = n.id; checkLimits(olderThan: 900) } }
        }
        // A one-off run ends together with its session.
        for o in old where o.busy && !all.contains(where: { $0.id == o.id }) { say(.init(event: .claudeDone, icon: "checkmark.circle.fill", tint: Ink.green, title: T("Claude finished"), detail: "\(o.name) · \(T("session closed"))", page: .claude, seconds: 6)) }
    }
    private func say(_ n: Notice) { notch?.show(n); if n.event == .claudeDone { AppModel.shared.pet.cheer() } }
    /// Every finished task is announced, also one so short that only its question was seen.
    nonisolated static func notice(from o: ClaudeSession, to n: ClaudeSession) -> Notice? {
        guard !n.busy else { return nil }
        let missed = !o.busy && n.asked != nil && n.asked != o.asked && n.since >= n.asked!
        guard o.busy || missed || (o.waiting && !n.waiting) else { return nil }
        let took = n.asked.map { n.since.timeIntervalSince($0) } ?? 0
        if n.waiting { return .init(event: .claudeWaiting, icon: "hand.raised.fill", tint: Ink.amber, title: T("Claude needs you"), detail: n.name, page: .claude, seconds: 7) }
        return .init(event: .claudeDone, icon: "checkmark.circle.fill", tint: Ink.green, title: T("Claude finished"), detail: "\(n.name) · \(time(took))", page: .claude, seconds: 6)
    }
    nonisolated static func time(_ s: Double) -> String { let n = max(0, Int(s)); return n < 60 ? "\(n) s" : PowerService.length(n / 60) }

    private func read(_ id: String) {
        guard reading.insert(id).inserted, let s = sessions.first(where: { $0.id == id }) else { return }
        var t = work[id] ?? .init(); let known = files[id], root = root, idle = !s.busy && !s.waiting
        queue.async {
            let u = known ?? Self.find(id, in: root, folder: s.folder)
            let new = u.map { t.update(from: $0) } ?? false
            if idle { t.finish() }
            DispatchQueue.main.async { MainActor.assumeIsolated { [weak self] in
                guard let self else { return }
                self.reading.remove(id); if let u { self.files[id] = u }
                if new || idle, self.sessions.contains(where: { $0.id == id }) { self.work[id] = t }
            } }
        }
    }
    nonisolated private static func find(_ id: String, in root: URL, folder: String) -> URL? {
        let base = root.appending(path: "projects"), guess = base.appending(path: folder.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? String($0) : "-" }.joined()).appending(path: "\(id).jsonl")
        if FileManager.default.fileExists(atPath: guess.path) { return guess }
        return ((try? FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)) ?? []).lazy.map { $0.appending(path: "\(id).jsonl") }.first { FileManager.default.fileExists(atPath: $0.path) }
    }
    /// The page is on screen.
    func appeared() {
        guard !Snapshot.asked else { return }
        loadSessions(); sessions.forEach { read($0.id) }; checkLimits(olderThan: limitState == .signedOut ? 5 : 300) }
    func openClaude() {
        if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop") { NSWorkspace.shared.openApplication(at: u, configuration: .init()) }
    }

    // MARK: Limits

    nonisolated static func program() -> URL? {
        let f = FileManager.default, base = URL.applicationSupportDirectory.appending(path: "Claude/claude-code")
        let versions = ((try? f.contentsOfDirectory(atPath: base.path)) ?? []).sorted { $0.compare($1, options: .numeric) == .orderedDescending }
        for v in versions { let d = base.appending(path: v)
            for x in (try? f.contentsOfDirectory(atPath: d.path)) ?? [] { let u = d.appending(path: x).appending(path: "claude.app/Contents/MacOS/claude"); if f.isExecutableFile(atPath: u.path) { return u } } }
        return [URL.homeDirectory.path + "/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"].first { f.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }
    func checkLimits(olderThan age: Double) {
        guard !Snapshot.asked else { return }
        guard limitState != .loading, checked.timeIntervalSinceNow < -age else { return }
        checked = .now; if limits.isEmpty { limitState = .loading }
        queue.async {
            let r = Self.askLimits()
            DispatchQueue.main.async { MainActor.assumeIsolated { [weak self] in
                guard let self else { return }
                if let l = r.limits { self.limits = l; self.limitState = .ready; self.warn() } else if self.limits.isEmpty || r.signedOut { self.limits = []; self.limitState = r.signedOut ? .signedOut : .unavailable }
            } }
        }
    }
    private func warn() {
        for l in limits {
            let key = "\(l.id)-\(l.resets?.timeIntervalSince1970 ?? 0)"
            if l.percent >= 90, warned.insert(key).inserted {
                notch?.show(.init(event: .claudeLimit, icon: "gauge.with.dots.needle.100percent", tint: Ink.amber, title: T("Claude limit: %@", l.name), detail: l.resets.map { T("Resets %@", Self.when($0)) } ?? "", level: l.percent / 100, page: .claude, seconds: 5)) }
        }
    }
    nonisolated static func when(_ d: Date) -> String {
        let s = d.timeIntervalSinceNow
        return s <= 0 ? T("now") : s < 86400 ? T("in %@", PowerService.length(max(1, Int(s / 60)))) : d.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }
    /// Runs Claude's own command. `/usage` is answered without using any of the plan.
    nonisolated private static func askLimits() -> (limits: [ClaudeLimit]?, signedOut: Bool) {
        guard let exe = program() else { return (nil, false) }
        try? FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
        if let d = run(exe, ["auth", "status"]), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], o["loggedIn"] as? Bool == false { return (nil, true) }
        guard let d = run(exe, ["-p", "/usage", "--output-format", "stream-json", "--verbose", "--no-session-persistence", "--strict-mcp-config"]) else { return (nil, false) }
        return (parse(d), false)
    }
    nonisolated private static func run(_ exe: URL, _ a: [String]) -> Data? {
        let p = Process(), out = Pipe(); p.executableURL = exe; p.arguments = a; p.currentDirectoryURL = own
        p.environment = ["HOME": NSHomeDirectory(), "USER": NSUserName(), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        p.standardOutput = out; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice; p.qualityOfService = .utility
        guard (try? p.run()) != nil else { return nil }
        let stop = DispatchWorkItem { if p.isRunning { p.terminate() } }; DispatchQueue.global().asyncAfter(deadline: .now() + 40, execute: stop)
        let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); stop.cancel(); return d
    }
    nonisolated static func parse(_ d: Data) -> [ClaudeLimit]? {
        for l in d.split(separator: 10) {
            guard let o = try? JSONSerialization.jsonObject(with: l) as? [String: Any], let r = (o["usage_report"] as? [String: Any] ?? (o["message"] as? [String: Any])?["usage_report"] as? [String: Any])?["rate_limits"] as? [String: Any],
                  let rows = r["limits"] as? [[String: Any]] else { continue }
            let iso = ISO8601DateFormatter(), fine = ISO8601DateFormatter(); fine.formatOptions.insert(.withFractionalSeconds)
            let list = rows.compactMap { r -> ClaudeLimit? in
                guard let p = (r["percent"] as? NSNumber)?.doubleValue else { return nil }
                let kind = r["kind"] as? String ?? "", scope = (r["scope"] as? String) ?? ((r["scope"] as? [String: Any])?["model"] as? [String: Any])?["display_name"] as? String
                let date = (r["resets_at"] as? String).flatMap { iso.date(from: $0) ?? fine.date(from: $0) } ?? (r["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
                return .init(id: kind + (scope ?? ""), name: title(kind, scope), percent: min(100, max(0, p)), resets: date)
            }
            return list.isEmpty ? nil : list
        }
        return nil
    }
    nonisolated static func title(_ kind: String, _ scope: String?) -> String {
        let k = kind.lowercased(), base = k.contains("session") || k.contains("five") || k.contains("5h") ? "5-hour" : k.contains("week") || k.contains("seven") || k.contains("7d") ? "weekly" : k.replacingOccurrences(of: "_", with: " ")
        return scope.map { "\(base) \($0)" } ?? base
    }
    /// Signing in happens in Claude's own window in Terminal; opennotch only opens it.
    func signIn() {
        guard let exe = Self.program() else { return }
        let f = Self.own.appending(path: "Sign in to Claude.command")
        do {
            try FileManager.default.createDirectory(at: Self.own, withIntermediateDirectories: true)
            try "#!/bin/zsh\nclear\nexec '\(exe.path.replacingOccurrences(of: "'", with: "'\\''"))' auth login\n".write(to: f, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: f.path)
            checked = .distantPast; NSWorkspace.shared.open(f)
        } catch { NSLog("opennotch: \(error)") }
    }
}
