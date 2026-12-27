import AppKit
import CoreAudio
import Security

/// Reads "Now Playing" for every app that takes part in it: browsers, VLC, IINA, podcasts and so on.
/// macOS answers this question only to its own programs, so a small script inside the Mac's `osascript` does the asking.
/// It runs only while something makes sound, and says something only when it changes.
@MainActor final class SystemPlayer {
    var onState: (PlayerState?) -> Void = { _ in }
    private var on = false, device = AudioObjectID(0), process: Process?, rest = Data(), stopping: DispatchWorkItem?, last: PlayerState?, failures = 0

    func set(on new: Bool) {
        guard new != on else { return }; on = new
        listen(SoundDevices.system, kAudioHardwarePropertyDefaultOutputDevice, new)
        if new { follow() } else { if device != 0 { listen(device, kAudioDevicePropertyDeviceIsRunningSomewhere, false); device = 0 }; stop() }
    }
    private func listen(_ d: AudioObjectID, _ s: AudioObjectPropertySelector, _ on: Bool) {
        var a = SoundDevices.address(s); let me = Unmanaged.passUnretained(self).toOpaque()
        if on { AudioObjectAddPropertyListener(d, &a, Self.changed, me) } else { AudioObjectRemovePropertyListener(d, &a, Self.changed, me) }
    }
    private static let changed: AudioObjectPropertyListenerProc = { _, _, _, info in
        guard let info else { return noErr }; let me = Unmanaged<SystemPlayer>.fromOpaque(info).takeUnretainedValue()
        DispatchQueue.main.async { MainActor.assumeIsolated { me.follow() } }; return noErr }
    private func follow() {
        guard on else { return }; let d = LevelsAudio.defaultDevice()
        if d != device { if device != 0 { listen(device, kAudioDevicePropertyDeviceIsRunningSomewhere, false) }; device = d; if d != 0 { listen(d, kAudioDevicePropertyDeviceIsRunningSomewhere, true) } }
        if SoundDevices.number(d, kAudioDevicePropertyDeviceIsRunningSomewhere) == 1 { stopping?.cancel(); stopping = nil; run() }
        else if process != nil, stopping == nil { let w = DispatchWorkItem { [weak self] in self?.stopping = nil; self?.stop() }; stopping = w; DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: w) }
    }
    private func run() {
        guard process == nil, failures < 3 else { return }
        let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript"); p.arguments = ["-l", "JavaScript", "-e", Self.script]; p.standardOutput = out; p.standardError = FileHandle.nullDevice; p.qualityOfService = .utility
        out.fileHandleForReading.readabilityHandler = { h in let d = h.availableData; if d.isEmpty { h.readabilityHandler = nil; return }; DispatchQueue.main.async { MainActor.assumeIsolated { [weak self] in self?.feed(d) } } }
        let begun = Date.now
        p.terminationHandler = { q in DispatchQueue.main.async { MainActor.assumeIsolated { [weak self] in guard let self, self.process === q else { return }; self.process = nil; if begun.timeIntervalSinceNow > -5 { self.failures += 1 } } } }
        do { try p.run(); process = p; rest = Data() } catch { failures += 1 }
    }
    private func stop() { let p = process; process = nil; p?.terminate(); if var l = last { if on { l.playing = false; l.date = .now; onState(l) } else { last = nil; onState(nil) } } }
    private func feed(_ d: Data) {
        rest.append(d)
        while let i = rest.firstIndex(of: 10) { let line = rest[rest.startIndex..<i]; rest = Data(rest[rest.index(after: i)...]); last = Self.parse(Data(line), keeping: last); onState(last) }
        if rest.count > 20_000_000 { rest = Data() }
    }
    nonisolated static func parse(_ d: Data, keeping old: PlayerState?) -> PlayerState? {
        guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let title = o["title"] as? String, !title.isEmpty, let app = o["app"] as? String, !["com.spotify.client", "com.apple.Music"].contains(app) else { return nil }
        let artist = o["artist"] as? String ?? "", id = "\(app)|\(title)|\(artist)", art = (o["art"] as? String).flatMap { Data(base64Encoded: $0) } ?? (old?.track?.id == id ? old?.track?.art : nil)
        return .init(track: .init(id: id, title: title, artist: artist, album: o["album"] as? String ?? "", duration: o["duration"] as? Double ?? 0, artworkURL: nil, art: art), playing: o["playing"] as? Bool ?? false, position: o["position"] as? Double ?? 0, date: .now, running: true, app: app)
    }
    private static let lib = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY)
    func send(_ c: PlayerService.Command) {
        typealias F = @convention(c) (Int, NSDictionary?) -> Bool; typealias S = @convention(c) (Double) -> Void
        guard let lib = Self.lib else { return }
        if case .seek(let t) = c { if let f = dlsym(lib, "MRMediaRemoteSetElapsedTime") { unsafeBitCast(f, to: S.self)(t) }; return }
        let n: Int? = switch c { case .play: 0; case .pause: 1; case .next: 4; case .previous: 5; default: nil }
        if let n, let f = dlsym(lib, "MRMediaRemoteSendCommand") { _ = unsafeBitCast(f, to: F.self)(n, nil) }
    }
    static let script = """
    ObjC.import('Foundation');ObjC.bindFunction('getppid',['int',[]]);
    $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
    const R=$.NSClassFromString('MRNowPlayingRequest'),P='kMRMediaRemoteNowPlayingInfo',out=$.NSFileHandle.fileHandleWithStandardOutput;
    const parent=$.getppid();let last='',song='',tries=0;
    function say(o){out.writeData($(JSON.stringify(o)+'\\n').dataUsingEncoding(4))}
    while($.getppid()==parent){
      let o={},at=0,rate=0;
      try{const d=R.localNowPlayingItem.nowPlayingInfo,g=k=>{const v=d.objectForKey(P+k);return v.isNil()?null:ObjC.unwrap(v)};
        o.title=g('Title')||'';o.artist=g('Artist')||'';o.album=g('Album')||'';o.duration=Number(g('Duration')||0);
        rate=Number(g('PlaybackRate')||0);at=Number(g('ElapsedTime')||0);
        const t=d.objectForKey(P+'Timestamp');o.playing=!!R.localIsPlaying;
        o.position=at+(o.playing&&!t.isNil()?Math.max(0,-t.timeIntervalSinceNow)*(rate||1):0);
        const c=R.localNowPlayingPlayerPath.client;let a=c.parentApplicationBundleIdentifier;o.app=ObjC.unwrap(a)||ObjC.unwrap(c.bundleIdentifier)||'?';
        const s=o.title+o.artist+o.app;if(s!=song){song=s;tries=0}
        if(tries<4){const w=d.objectForKey(P+'ArtworkData');if(!w.isNil()&&w.length>100&&w.length<4000000){o.art=ObjC.unwrap(w.base64EncodedStringWithOptions(0));tries=9}else tries++}
      }catch(e){o={}}
      const key=[o.title,o.artist,o.app,o.playing,Math.round(at),o.art?1:0,Math.round(o.duration||0)].join('|');
      if(key!=last){last=key;say(o)}
      delay(1.5)}
    """
}

/// What plays on the person's own Jellyfin server. The key stays in the Keychain and goes only to that server.
@MainActor final class Jellyfin {
    var onState: (PlayerState?) -> Void = { _ in }
    private var base: URL?, timer: Timer?, session = "", user = "", busy = false, had = false
    func set(server: String) {
        let u = Self.clean(server); guard u != base else { return }
        base = u; timer?.invalidate(); timer = nil; if had { had = false; onState(nil) }; if u != nil, Self.key != nil { look() }
    }
    nonisolated static func clean(_ s: String) -> URL? {
        var t = s.trimmingCharacters(in: .whitespaces); guard !t.isEmpty else { return nil }; if !t.contains("://") { t = "http://" + t }; while t.hasSuffix("/") { t.removeLast() }
        guard let u = URL(string: t), ["http", "https"].contains(u.scheme), u.host() != nil else { return nil }; return u }
    private static let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "opennotch Jellyfin", kSecAttrAccount: "key"]
    static var key: String? {
        get { var r: CFTypeRef?; guard SecItemCopyMatching(item.merging([kSecReturnData: true]) { $1 } as CFDictionary, &r) == errSecSuccess, let d = r as? Data else { return nil }; return String(data: d, encoding: .utf8) }
        set { SecItemDelete(item as CFDictionary); if let v = newValue?.trimmingCharacters(in: .whitespaces), !v.isEmpty { SecItemAdd(item.merging([kSecValueData: Data(v.utf8)]) { $1 } as CFDictionary, nil) } }
    }
    private func ask(_ path: String, post: Bool = false) -> URLRequest? {
        guard let base, let key = Self.key, let u = URL(string: base.absoluteString + path) else { return nil }
        var r = URLRequest(url: u, timeoutInterval: 6); r.httpMethod = post ? "POST" : "GET"; r.setValue("MediaBrowser Client=\"opennotch\", Device=\"Mac\", DeviceId=\"opennotch\", Version=\"1\", Token=\"\(key)\"", forHTTPHeaderField: "Authorization"); return r
    }
    /// Nil means it worked.
    func test() async -> String? {
        guard let r = ask("/Sessions") else { return T("Enter the address and the key first") }
        do { let (_, a) = try await URLSession.shared.data(for: r); let c = (a as? HTTPURLResponse)?.statusCode ?? 0; return c == 200 ? nil : c == 401 ? T("The key was not accepted") : T("The server answered with %@", "\(c)") } catch { return error.localizedDescription }
    }
    func look() {
        guard !busy, let r = ask("/Sessions?activeWithinSeconds=90") else { return }; busy = true
        Task {
            let d = try? await URLSession.shared.data(for: r).0; busy = false; guard let b = base else { return }
            let s = d.flatMap { Self.parse($0, base: b) }; session = s?.0 ?? ""; user = d.flatMap { Self.user($0, session: session) } ?? ""; if s != nil || had { onState(s?.1) }; had = s != nil
            timer?.invalidate(); let t = Timer(timeInterval: s?.1.playing == true ? 5 : 30, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }; t.tolerance = 2; RunLoop.main.add(t, forMode: .common); timer = t
        }
    }
    nonisolated static func parse(_ d: Data, base: URL) -> (String, PlayerState)? {
        guard let l = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] else { return nil }
        let on = l.compactMap { s -> (String, PlayerState)? in
            guard let id = s["Id"] as? String, let n = s["NowPlayingItem"] as? [String: Any], let title = n["Name"] as? String else { return nil }
            let p = s["PlayState"] as? [String: Any] ?? [:], item = n["Id"] as? String ?? title
            let by = (n["AlbumArtist"] as? String) ?? (n["SeriesName"] as? String) ?? (s["DeviceName"] as? String) ?? ""
            func ticks(_ v: Any?) -> Double { ((v as? NSNumber)?.doubleValue ?? 0) / 1e7 }
            let cover = URL(string: "\(base.absoluteString)/Items/\(item)/Images/Primary?maxWidth=400")
            let t = Track(id: "jellyfin|\(item)", title: title, artist: by, album: n["Album"] as? String ?? "", duration: ticks(n["RunTimeTicks"]), artworkURL: cover)
            return (id, PlayerState(track: t, playing: p["IsPaused"] as? Bool != true, position: ticks(p["PositionTicks"]), date: .now, running: true)) }
        return on.first { $0.1.playing } ?? on.first
    }
    nonisolated static func user(_ d: Data, session: String) -> String? { (try? JSONSerialization.jsonObject(with: d) as? [[String: Any]])?.first { $0["Id"] as? String == session }?["UserId"] as? String }
    private static func item(_ track: String) -> String? { let p = track.split(separator: "|"); guard p.count == 2, p[0] == "jellyfin", p[1].allSatisfy({ $0.isHexDigit || $0 == "-" }) else { return nil }; return String(p[1]) }
    func page(_ track: String) -> URL? { guard let base, let i = Self.item(track) else { return base }; return URL(string: "\(base.absoluteString)/web/#/details?id=\(i)") }
    /// The first address that works: servers before 10.9 know only the second one.
    private func first(_ paths: [String], _ method: String) async -> Data? {
        for p in paths { guard var r = ask(p) else { return nil }; r.httpMethod = method; if let (d, a) = try? await URLSession.shared.data(for: r), (a as? HTTPURLResponse)?.statusCode == 200 { return d } }; return nil }
    func isFavourite(_ track: String) async -> Bool? {
        guard let i = Self.item(track), !user.isEmpty, let d = await first(["/Items/\(i)?userId=\(user)", "/Users/\(user)/Items/\(i)"], "GET") else { return nil }
        return ((try? JSONSerialization.jsonObject(with: d) as? [String: Any])?["UserData"] as? [String: Any])?["IsFavorite"] as? Bool }
    func favourite(_ track: String, _ on: Bool) async -> Bool {
        guard let i = Self.item(track), !user.isEmpty else { return false }
        return await first(["/UserFavoriteItems/\(i)?userId=\(user)", "/Users/\(user)/FavoriteItems/\(i)"], on ? "POST" : "DELETE") != nil }
    func send(_ c: PlayerService.Command) {
        let p: String? = switch c { case .play: "Unpause"; case .pause: "Pause"; case .next: "NextTrack"; case .previous: "PreviousTrack"; case .seek(let t): "Seek?seekPositionTicks=\(Int(t * 1e7))"; default: nil }
        guard let p, !session.isEmpty, let r = ask("/Sessions/\(session)/Playing/\(p)", post: true) else { return }
        Task { _ = try? await URLSession.shared.data(for: r); try? await Task.sleep(for: .seconds(0.6)); look() }
    }
}
