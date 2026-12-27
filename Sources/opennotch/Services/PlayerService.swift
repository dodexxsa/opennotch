import SwiftUI
import AppKit
import CoreAudio

struct Track: Equatable { var id: String, title: String, artist: String, album: String, duration: Double, artworkURL: URL? = nil, art: Data? = nil }
enum PlayerKind: String, CaseIterable, Identifiable { case spotify, music, system, jellyfin
    var id: String { rawValue }
    var label: String { switch self { case .spotify: "Spotify"; case .music: "Apple Music"; case .system: "Browsers and every other player"; case .jellyfin: "Jellyfin" } }
    var bundle: String? { switch self { case .spotify: "com.spotify.client"; case .music: "com.apple.Music"; default: nil } }
}
/// What one player reports.
struct PlayerState { var track: Track? = nil, playing = false, position = 0.0, date = Date.now, shuffle = false, repeating = false, denied = false, running = false, started = Date.distantPast, app: String? = nil }

/// Follows and controls whatever is playing: Spotify and Apple Music directly, everything else through macOS, and a Jellyfin server.
@MainActor final class PlayerService: ObservableObject {
    @Published var track: Track?
    @Published var isPlaying = false
    @Published var artwork: NSImage?
    @Published var accent: Color = Ink.coral
    @Published var shuffle = false
    @Published var repeating = false
    @Published var needsPermission = false
    @Published private(set) var isRunning = false
    /// The player on show, and the app behind it.
    @Published private(set) var kind = PlayerKind.spotify
    @Published private(set) var appName = "Spotify"
    /// Changes when the position jumps (seek, new track, drift), so views can restart their own clocks.
    @Published private(set) var syncToken = 0
    var canShuffle: Bool { kind == .spotify || kind == .music }

    private var states: [PlayerKind: PlayerState] = [:]
    private let bridges: [PlayerKind: ScriptBridge] = [.spotify: .init(.spotify), .music: .init(.music)]
    private let relay = PlayerRelay(), system = SystemPlayer()
    let jellyfin = Jellyfin()
    @Published var extras = PlayerExtras()
    var wantedVolume: Int?, settingVolume = false
    private var anchor = (position: 0.0, date: Date.now)
    /// Raised by every command and notification. A read that started under an older epoch is out of date.
    private var epoch: [PlayerKind: Int] = [:], reading = Set<PlayerKind>(), started = false, songShown = ""
    private var resync: Timer?
    private var covers: [(url: URL, image: NSImage, accent: Color)] = []
    private var wantedCover: URL?, coverTask: Task<Void, Never>?, coverFailed: Date?, shownArt: Data?

    /// Interpolated playback position in seconds.
    func position(at d: Date = .now) -> Double {
        let p = anchor.position + (isPlaying ? d.timeIntervalSince(anchor.date) : 0)
        guard let n = track?.duration, n > 0 else { return max(0, p) }
        return min(max(0, p), n)
    }
    /// A moment when the position was a whole second; clocks that tick from here change exactly on time.
    var secondBoundary: Date { anchor.date.addingTimeInterval(-anchor.position.truncatingRemainder(dividingBy: 1)) }

    func start() {
        guard !started else { return }; started = true
        relay.onPlayback = { [weak self] k, info in self?.received(k, info) }
        relay.onLaunch = { [weak self] k in self?.refresh(k, after: 2) } // its scripting interface needs a moment after launch
        relay.onQuit = { [weak self] k in self?.update(k, nil) }
        relay.listen()
        system.onState = { [weak self] s in self?.update(.system, s) }
        jellyfin.onState = { [weak self] s in self?.update(.jellyfin, s) }
        Prefs.shared.onChange.append { [weak self] o in let c = Prefs.shared.c; if o.off != c.off || o.players != c.players || o.jellyfin != c.jellyfin || o.pinnedPlayer != c.pinnedPlayer { self?.settle() } }
        settle()
    }
    func restartJellyfin() { jellyfin.set(server: ""); settle() }
    func allowed(_ k: PlayerKind) -> Bool { Prefs.shared.c.has(.music) && !Prefs.shared.c.players.contains(k.rawValue) }
    /// Starts and stops each source to match the settings.
    func settle() {
        for k in [PlayerKind.spotify, .music] { if allowed(k) { refresh(k) } else { states[k] = nil } }
        system.set(on: allowed(.system) && !Snapshot.asked); if !allowed(.system) { states[.system] = nil }
        jellyfin.set(server: allowed(.jellyfin) && !Snapshot.asked ? Prefs.shared.c.jellyfin : ""); if !allowed(.jellyfin) { states[.jellyfin] = nil }
        choose()
    }

    // MARK: Controls (the UI changes first, then the real state is read back)

    func playPause() {
        let play = !isPlaying
        setAnchor(position(), force: true); isPlaying = play; states[kind]?.playing = play; updateTimer()
        send(play ? .play : .pause)
    }
    func next() { setAnchor(0, force: true); send(.next) }
    func previous() { setAnchor(0, force: true); send(.previous) }
    func seek(to s: Double) {
        guard s.isFinite else { return }
        let end = track.map { $0.duration > 0 ? max(0, $0.duration - 0.5) : .infinity } ?? .infinity
        let t = min(max(0, s), end); setAnchor(t, force: true); send(.seek(t))
    }
    func toggleShuffle() { shuffle.toggle(); send(.shuffle(shuffle)) }
    func toggleRepeat() { repeating.toggle(); send(.repeating(repeating)) }
    func openPlayer() {
        let id = [kind.bundle, states[kind]?.app, "com.spotify.client", "com.apple.Music"].compactMap { $0 }.first { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
        if let id, let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { NSWorkspace.shared.openApplication(at: u, configuration: .init()) }
    }
    func openPermissionSettings() { Permission.automation.openSettings() }

    enum Command { case play, pause, next, previous, seek(Double), shuffle(Bool), repeating(Bool) }
    private func send(_ c: Command) {
        let k = kind; epoch[k, default: 0] += 1
        switch k {
        case .system: system.send(c)
        case .jellyfin: jellyfin.send(c)
        default: bridges[k]?.command(c) { [weak self] outcome in
            switch outcome { case .denied: self?.states[k]?.denied = true; self?.choose(); case .notRunning: self?.update(k, nil); default: self?.refresh(k, after: 0.35) } }
        }
    }

    /// Runs a few words in the current player and hands back the answer, nil when it failed.
    func ask(_ words: String) async -> NSAppleEventDescriptor? { guard let b = bridges[kind] else { return nil }; return await withCheckedContinuation { c in b.ask(words) { c.resume(returning: $0) } } }

    // MARK: Reading

    func refresh(_ k: PlayerKind, after delay: Double) { Task { [weak self] in try? await Task.sleep(for: .seconds(delay)); self?.refresh(k) } }
    func refresh() { refresh(kind) }
    /// Reads a player's state in the background. Never launches it.
    func refresh(_ k: PlayerKind) {
        // Before setup is done macOS should not suddenly ask about Spotify; setup has a button for it.
        guard let b = bridges[k], allowed(k), Prefs.shared.c.setupDone || Permission.automation(b.bundleID) == 0, reading.insert(k).inserted else { return }
        let asked = epoch[k, default: 0]
        b.read { [weak self] outcome in
            guard let self else { return }
            self.reading.remove(k)
            guard asked == self.epoch[k, default: 0] else { self.refresh(k, after: 0.2); return }
            switch outcome {
            case .notRunning: self.update(k, nil)
            case .denied: self.update(k, .init(denied: true, running: true))
            case .state(let s): self.update(k, s)
            case .done, .failed: break // keep what we have, the next read may work
            }
        }
    }
    private func update(_ k: PlayerKind, _ s: PlayerState?) {
        guard allowed(k) else { return }
        if var s { s.running = true; let old = states[k]; s.started = s.playing ? (old?.playing == true ? old!.started : .now) : old?.started ?? .distantPast; states[k] = s } else { states[k] = nil }
        choose()
    }
    /// The pinned player while it plays, else whatever started last, else what was on show.
    nonisolated static func pick(_ s: [PlayerKind: PlayerState], now: PlayerKind, pinned: String) -> PlayerKind {
        if let p = PlayerKind(rawValue: pinned), s[p]?.track != nil, s[p]?.playing == true || !s.values.contains(where: \.playing) { return p }
        if let p = s.filter({ $0.value.playing && $0.value.track != nil }).max(by: { $0.value.started < $1.value.started }) { return p.key }
        if s[now]?.track != nil { return now }
        return s.filter { $0.value.track != nil }.max { $0.value.started < $1.value.started }?.key ?? (s[now] != nil ? now : s.keys.first ?? now)
    }
    private func choose() {
        let k = Self.pick(states, now: kind, pinned: Prefs.shared.c.pinnedPlayer), s = states[k] ?? .init(), switched = k != kind
        set(\.kind, k); set(\.appName, s.app.flatMap { id in NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.localizedName } ?? (k == .system ? "" : k.label))
        set(\.isRunning, s.running); set(\.needsPermission, s.denied && s.track == nil); set(\.shuffle, s.shuffle); set(\.repeating, s.repeating)
        let changed = switched || track?.id != s.track?.id
        set(\.track, s.track); setAnchor(s.position, at: s.date, playing: s.playing && s.track != nil, force: changed); loadCover(s.track); updateTimer()
        if changed, let t = s.track, s.playing, songShown != t.id, !Prefs.shared.mode.hideNames {
            let first = songShown.isEmpty; songShown = t.id
            if !first { AppModel.shared.notch.show(.init(event: .song, icon: "music.note", tint: Ink.accent, title: t.title, detail: t.artist, page: .music)) } }
    }
    /// The notification carries most of the state, so the notch changes at once; the read that follows adds the artwork.
    private func received(_ k: PlayerKind, _ info: [String: Any]) {
        guard allowed(k) else { return }
        epoch[k, default: 0] += 1
        let state = info["Player State"] as? String; var s = states[k] ?? .init(running: true)
        if state != "Stopped", let title = info["Name"] as? String {
            let artist = info["Artist"] as? String ?? "", album = info["Album"] as? String ?? ""
            let id = info["Track ID"] as? String ?? (info["PersistentID"] as? NSNumber).map { String(format: "%016llX", $0.uint64Value) } ?? "\(title)|\(artist)|\(album)"
            let ms = ((info["Duration"] ?? info["Total Time"]) as? NSNumber)?.doubleValue ?? 0, same = id == s.track?.id
            let here = same ? s.position + (s.playing ? Date.now.timeIntervalSince(s.date) : 0) : 0
            s.track = Track(id: id, title: title, artist: artist, album: album, duration: ms / 1000, artworkURL: same ? s.track?.artworkURL : nil, art: same ? s.track?.art : nil)
            s.position = (info["Playback Position"] as? NSNumber)?.doubleValue ?? here; s.playing = state == "Playing"
        } else { s.playing = false; if k == .music { s.track = nil } }
        s.date = .now; update(k, s); refresh(k)
    }

    /// `@Published` announces every assignment, even an equal one. This one only announces real changes.
    private func set<T: Equatable>(_ k: ReferenceWritableKeyPath<PlayerService, T>, _ v: T) { if self[keyPath: k] != v { self[keyPath: k] = v } }
    private func setAnchor(_ p: Double, at d: Date = .now, playing: Bool? = nil, force: Bool = false) {
        let jump = abs(position(at: d) - p) > 0.6
        anchor = (max(0, p), d)
        if let playing { set(\.isPlaying, playing) }
        if force || jump { syncToken &+= 1 }
    }
    /// Spotify and Apple Music announce every change themselves; this only catches drift.
    private func updateTimer() {
        guard isPlaying, bridges[kind] != nil else { resync?.invalidate(); resync = nil; return }
        guard resync == nil else { return }
        let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        t.tolerance = 10; RunLoop.main.add(t, forMode: .common); resync = t
    }

    // MARK: Artwork

    private func loadCover(_ t: Track?) {
        if let d = t?.art {
            guard d != shownArt else { return }; shownArt = d; wantedCover = nil; coverTask?.cancel()
            guard let i = NSImage(data: d), let cg = i.cgImage(forProposedRect: nil, context: nil, hints: nil) else { show(nil, Ink.coral); return }
            let c = Self.accentRGB(cg); show(i, Color(red: c.x, green: c.y, blue: c.z)); return
        }
        let url = t?.artworkURL; if shownArt != nil { shownArt = nil; wantedCover = nil; show(nil, Ink.coral) }
        if url == wantedCover {
            // Same cover: only go on if an earlier download failed a while ago.
            guard url != nil, artwork == nil, let f = coverFailed, Date.now.timeIntervalSince(f) > 15 else { return }
        }
        wantedCover = url; coverFailed = nil; coverTask?.cancel(); coverTask = nil
        guard let url else { show(nil, Ink.coral); return }
        if let c = covers.first(where: { $0.url == url }) { show(c.image, c.accent); return }
        coverTask = Task { [weak self] in
            let loaded = await Self.download(url)
            guard let self, !Task.isCancelled, self.wantedCover == url else { return }
            guard let loaded else { self.coverFailed = .now; self.show(nil, Ink.coral); return }
            let accent = Color(red: loaded.rgb.x, green: loaded.rgb.y, blue: loaded.rgb.z)
            self.covers.append((url, loaded.image, accent)); if self.covers.count > 6 { self.covers.removeFirst() }
            self.show(loaded.image, accent)
        }
    }
    private func show(_ i: NSImage?, _ c: Color) {
        guard artwork !== i || accent != c else { return }
        withAnimation(.easeInOut(duration: 0.3)) { artwork = i; accent = c }
    }
    private nonisolated static func download(_ url: URL) async -> (image: NSImage, rgb: SIMD3<Double>)? {
        guard let (data, r) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 15)),
              (r as? HTTPURLResponse)?.statusCode == 200, let image = NSImage(data: data),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return (image, accentRGB(cg))
    }
    /// The strongest hue in the cover, lifted until it reads well on dark glass.
    nonisolated static func accentRGB(_ cg: CGImage) -> SIMD3<Double> {
        let n = 32; var px = [UInt8](repeating: 0, count: n * n * 4)
        let drawn = px.withUnsafeMutableBytes { b -> Bool in
            guard let c = CGContext(data: b.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            c.interpolationQuality = .medium; c.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n)); return true }
        guard drawn else { return .init(1, 0.615, 0.48) }
        var weight = [Double](repeating: 0, count: 18), sum = [SIMD3<Double>](repeating: .zero, count: 18)
        for i in 0..<(n * n) {
            let c = SIMD3(Double(px[i * 4]), Double(px[i * 4 + 1]), Double(px[i * 4 + 2])) / 255, hi = c.max(), d = hi - c.min()
            guard d > 0.12, hi > 0.2 else { continue }
            var h = hi == c.x ? (c.y - c.z) / d : hi == c.y ? 2 + (c.z - c.x) / d : 4 + (c.x - c.y) / d
            if h < 0 { h += 6 }
            let b = Int(h * 3) % 18, w = d * d // vivid pixels count most
            weight[b] += w; sum[b] += c * w
        }
        guard let b = weight.indices.max(by: { weight[$0] < weight[$1] }), weight[b] > 1 else { return .init(0.92, 0.93, 0.96) } // grey cover
        var c = sum[b] / weight[b]; c /= c.max()
        let white = SIMD3<Double>(repeating: 1), luma = SIMD3(0.2126, 0.7152, 0.0722)
        while (c * luma).sum() < 0.55 { c += (white - c) * 0.08 }
        return c
    }
}

/// Every Apple event goes through here, one at a time and off the main thread.
final class ScriptBridge: @unchecked Sendable {
    let kind: PlayerKind, bundleID: String
    init(_ k: PlayerKind) { kind = k; bundleID = k.bundle! }
    enum Outcome { case notRunning, denied, failed(Int), done, state(PlayerState) }

    private let queue = DispatchQueue(label: "app.opennotch.player", qos: .userInitiated)
    private var allowed = false      // queue only
    private var reader: NSAppleScript? // queue only

    func read(_ done: @escaping @MainActor (Outcome) -> Void) {
        queue.async { let o = self.readNow(); DispatchQueue.main.async { MainActor.assumeIsolated { done(o) } } }
    }
    func command(_ c: PlayerService.Command, _ done: @escaping @MainActor (Outcome) -> Void) {
        queue.async {
            var o = Outcome.done
            if let stop = self.blocked() { o = stop }
            else if let s = NSAppleScript(source: self.wrap(self.words(c))) { if case .failure(let e) = self.run(s) { o = e } }
            DispatchQueue.main.async { MainActor.assumeIsolated { done(o) } }
        }
    }

    func ask(_ body: String, _ done: @escaping @MainActor (NSAppleEventDescriptor?) -> Void) {
        queue.async {
            var d: NSAppleEventDescriptor?
            if self.blocked() == nil, let s = NSAppleScript(source: self.wrap(body)), case .success(let r) = self.run(s) { d = r }
            DispatchQueue.main.async { MainActor.assumeIsolated { done(d) } }
        }
    }
    private func words(_ c: PlayerService.Command) -> String {
        let m = kind == .music
        switch c { case .play: return "play"; case .pause: return "pause"; case .next: return "next track"; case .previous: return "previous track"
        case .seek(let t): return "set player position to \(String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), t))"
        case .shuffle(let on): return m ? "set shuffle enabled to \(on)" : "set shuffling to \(on)"
        case .repeating(let on): return m ? "set song repeat to \(on ? "all" : "off")" : "set repeating to \(on)" }
    }
    /// Checked before every event: an event sent to an app that is not running would launch it.
    private var running: Bool { NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).contains { !$0.isTerminated } }
    private func blocked() -> Outcome? {
        guard running else { return .notRunning }
        guard !allowed else { return nil }
        // Asks the user the first time, and waits for the answer on this queue.
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let desc = target.aeDesc else { return .failed(0) }
        let r = AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, true)
        switch Int(r) {
        case 0: allowed = true; return nil
        case -1743: return .denied
        case -600: return .notRunning
        default: return .failed(Int(r))
        }
    }
    private enum Ran { case success(NSAppleEventDescriptor), failure(Outcome) }
    private func run(_ s: NSAppleScript) -> Ran {
        var err: NSDictionary?
        let d = s.executeAndReturnError(&err)
        guard let err else { return .success(d) }
        let code = (err[NSAppleScript.errorNumber] as? NSNumber)?.intValue ?? 0
        if code == -1743 { allowed = false; return .failure(.denied) }
        if code == -600 { return .failure(.notRunning) }
        NSLog("opennotch: player event failed (\(code))"); return .failure(.failed(code))
    }
    private func wrap(_ body: String) -> String {
        """
        if application id "\(bundleID)" is running then
        with timeout of 4 seconds
        tell application id "\(bundleID)"
        \(body)
        end tell
        end timeout
        end if
        """
    }
    private func readNow() -> Outcome {
        if let stop = blocked() { return stop }
        if reader == nil {
            reader = NSAppleScript(source: wrap("""
            set vState to "stopped"
            if player state is playing then set vState to "playing"
            if player state is paused then set vState to "paused"
            set {vID, vName, vArtist, vAlbum, vLength, vCover, vShuffle, vRepeat, vPos} to {"", "", "", "", 0, "", false, false, 0}
            try
            \(kind == .music ? "set vShuffle to shuffle enabled\nset vRepeat to (song repeat is not off)" : "set vShuffle to shuffling\nset vRepeat to repeating")
            end try
            try
            set vTrack to current track
            set vName to name of vTrack
            set vID to \(kind == .music ? "persistent ID" : "id") of vTrack
            set vLength to duration of vTrack
            end try
            try
            set vArtist to artist of current track
            set vAlbum to album of current track
            end try
            try
            set vCover to \(kind == .music ? "raw data of artwork 1" : "artwork url") of current track
            end try
            try
            set vPos to player position
            end try
            return {vState, vID, vName, vArtist, vAlbum, vLength, vCover, vShuffle, vRepeat, vPos}
            """))
        }
        guard let reader else { return .failed(0) }
        switch run(reader) {
        case .failure(let o): return o
        case .success(let d):
            guard d.numberOfItems == 10 else { return running ? .failed(0) : .notRunning }
            func s(_ i: Int) -> String { let v = d.atIndex(i)?.stringValue ?? ""; return v == "missing value" ? "" : v }
            let title = s(3), artist = s(4), album = s(5)
            var track: Track?
            if !title.isEmpty, s(1) != "stopped" || !s(2).isEmpty {
                // Spotify's dictionary says seconds, but the value is in milliseconds.
                let id = s(2).isEmpty ? "\(title)|\(artist)|\(album)" : s(2)
                let link = s(7).replacingOccurrences(of: "http://", with: "https://", options: .anchored)
                track = Track(id: id, title: title, artist: artist, album: album, duration: (d.atIndex(6)?.doubleValue ?? 0) / (kind == .music ? 1 : 1000),
                              artworkURL: link.hasPrefix("https://") ? URL(string: link) : nil, art: kind == .music ? d.atIndex(7).map(\.data).flatMap { $0.count > 100 ? $0 : nil } : nil)
            }
            return .state(.init(track: track, playing: s(1) == "playing", position: d.atIndex(10)?.doubleValue ?? 0, date: .now,
                                shuffle: d.atIndex(8)?.booleanValue ?? false, repeating: d.atIndex(9)?.booleanValue ?? false))
        }
    }
}

/// Selector-based because only that API can ask for immediate delivery; opennotch is never the active app.
@MainActor private final class PlayerRelay: NSObject {
    var onPlayback: (PlayerKind, [String: Any]) -> Void = { _, _ in }, onLaunch: (PlayerKind) -> Void = { _ in }, onQuit: (PlayerKind) -> Void = { _ in }
    func listen() {
        for n in ["com.spotify.client.PlaybackStateChanged", "com.apple.Music.playerInfo"] { DistributedNotificationCenter.default().addObserver(self, selector: #selector(playback), name: .init(n), object: nil, suspensionBehavior: .deliverImmediately) }
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(launched), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        ws.addObserver(self, selector: #selector(quit), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
    }
    @objc private func playback(_ n: Notification) {
        var info: [String: Any] = [:]
        n.userInfo?.forEach { if let k = $0.key as? String { info[k] = $0.value } }
        onPlayback(n.name.rawValue.contains("spotify") ? .spotify : .music, info)
    }
    private func which(_ n: Notification) -> PlayerKind? { let b = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier; return b == nil ? nil : PlayerKind.allCases.first { $0.bundle == b } }
    @objc private func launched(_ n: Notification) { if let k = which(n) { onLaunch(k) } }
    @objc private func quit(_ n: Notification) { if let k = which(n) { onQuit(k) } }
}
