import SwiftUI

/// The buttons under the player. Each player gets the ones it really supports.
enum PlayerButton: String, CaseIterable, Identifiable { case like, dislike, back, forward, volume, link, open
    var id: String { rawValue }
    var label: String { switch self { case .like: "Like"; case .dislike: "Suggest less"; case .back: "Back 15 seconds"; case .forward: "Forward 15 seconds"; case .volume: "Volume of the player"; case .link: "Copy link to the song"; case .open: "Show in the player" } }
    func works(with k: PlayerKind) -> Bool {
        switch self { case .like: k != .system; case .dislike: k == .music; case .volume: k == .spotify || k == .music; case .link: k == .spotify; case .back, .forward, .open: true } }
}
extension PlayerService {
    var buttons: [PlayerButton] { PlayerButton.allCases.filter { b in b.works(with: kind) && !Prefs.shared.c.playerButtonsOff.contains(b.rawValue) } }
    /// Changes whenever the heart and the volume have to be read again.
    var extrasKey: String { "\(kind.rawValue)|\(track?.id ?? "")|\(SpotifyAccount.shared.connected)" }

    func loadExtras() async {
        let key = extrasKey; if extras.key != key { extras = .init(key: key, volume: extras.key.hasPrefix(kind.rawValue) ? extras.volume : nil) }
        guard let t = track, !Snapshot.asked else { return }
        var e = PlayerExtras(key: key)
        switch kind {
        case .spotify, .music:
            let music = kind == .music
            let d = await ask("set {a, b} to {false, false}\n" + (music ? "try\nset a to favorited of current track\nset b to disliked of current track\nend try\n" : "") + "return {a, b, sound volume}")
            e.volume = d?.atIndex(3).map { Double($0.int32Value) / 100 }
            if music { e.liked = d?.atIndex(1)?.booleanValue; e.disliked = d?.atIndex(2)?.booleanValue ?? false }
            else if SpotifyAccount.shared.connected, SpotifyAccount.likeable(t.id) { do { e.liked = try await SpotifyAccount.shared.isLiked(t.id) } catch { e.note = Self.words(error) } }
        case .jellyfin: e.liked = await jellyfin.isFavourite(t.id)
        case .system: break
        }
        if extrasKey == key, extras.pending == 0 { extras = e }
    }
    func toggleLike() {
        guard let t = track else { return }
        if kind == .spotify {
            guard SpotifyAccount.shared.connected else { SettingsWindow.show(.music); return }
            guard SpotifyAccount.likeable(t.id) else { extras.note = T("This song is not from Spotify's catalogue"); return }
        }
        guard extras.pending == 0 else { return }
        let old = extras, on = !(old.liked ?? false), k = kind; extras.liked = on; extras.note = nil; if on { extras.disliked = false }; extras.pending += 1
        Task {
            var problem: String?
            switch k {
            case .spotify: do { try await SpotifyAccount.shared.like(t.id, on) } catch { problem = Self.words(error) }
            case .music: if await change("favorited", on, t) == false { problem = T("Apple Music did not accept that") }
            case .jellyfin: if await jellyfin.favourite(t.id, on) == false { problem = T("Jellyfin did not accept that") }
            case .system: break
            }
            settleExtras(old, problem)
        }
    }
    func toggleDislike() {
        guard let t = track, kind == .music, extras.pending == 0 else { return }
        let old = extras, on = !old.disliked; extras.disliked = on; if on { extras.liked = false }; extras.pending += 1
        Task { settleExtras(old, await change("disliked", on, t) ? nil : T("Apple Music did not accept that")) }
    }
    /// Shows the truth again when the player said no. A song that changed meanwhile is read afresh.
    private func settleExtras(_ old: PlayerExtras, _ problem: String?) {
        extras.pending = max(0, extras.pending - 1)
        if extras.key != old.key { Task { await loadExtras() }; return }
        if let problem { extras.liked = old.liked; extras.disliked = old.disliked; extras.note = problem }
    }
    private func change(_ what: String, _ on: Bool, _ t: Track) async -> Bool {
        // Checked again inside Music, so a song that just ended never passes its heart to the next one.
        guard t.id.allSatisfy({ $0.isHexDigit }) else { return false }
        return await ask("if persistent ID of current track is \"\(t.id)\" then\nset \(what) of current track to \(on)\nreturn {true}\nend if\nreturn {false}")?.atIndex(1)?.booleanValue == true
    }
    func setPlayerVolume(_ v: Double) {
        let n = min(1, max(0, v)); extras.volume = n; wantedVolume = Int((n * 100).rounded()); guard !settingVolume else { return }; settingVolume = true
        Task { while let w = wantedVolume { wantedVolume = nil; _ = await ask("set sound volume to \(w)\nreturn {true}") }; settingVolume = false }
    }
    func skip(_ s: Double) { seek(to: position() + s) }
    /// "spotify:track:abc" as a link anyone can open.
    nonisolated static func link(_ id: String) -> String? { SpotifyAccount.likeable(id) ? "https://open.spotify.com/" + id.split(separator: ":").dropFirst().joined(separator: "/") : nil }
    func copyLink() { guard let l = track.flatMap({ Self.link($0.id) }) else { return }; NSPasteboard.general.clearContents(); NSPasteboard.general.setString(l, forType: .string) }
    func showInPlayer() {
        switch kind {
        case .spotify: if let id = track?.id, SpotifyAccount.likeable(id), let u = URL(string: id) { NSWorkspace.shared.open(u) } else { openPlayer() }
        case .music: Task { _ = await ask("reveal current track\nactivate\nreturn {true}") }
        case .jellyfin: if let u = jellyfin.page(track?.id ?? "") { NSWorkspace.shared.open(u) }
        case .system: openPlayer() }
    }
    private static func words(_ e: Error) -> String { if case SpotifyAccount.Problem.text(let t) = e { return t }; return T("Spotify could not be reached") }
}
struct PlayerExtras: Equatable { var key = "", liked: Bool? = nil, disliked = false, volume: Double? = nil, note: String? = nil, pending = 0 }

// MARK: Views

struct LikeButton: View {
    var size: CGFloat = 19
    @EnvironmentObject var spotify: PlayerService
    @ObservedObject private var account = SpotifyAccount.shared
    var body: some View {
        let on = spotify.extras.liked == true, off = spotify.kind == .spotify && !account.connected
        let label = off ? T("Connect Spotify to like songs") : spotify.kind == .spotify ? T(on ? "Remove from Liked Songs" : "Add to Liked Songs") : T(on ? "Remove from favourites" : "Add to favourites")
        Button { spotify.toggleLike() } label: {
            Image(systemName: on ? "heart.fill" : "heart").font(.icon(size: size * 0.86, weight: .semibold)).foregroundStyle(on ? spotify.accent : Ink.text).opacity(on ? 1 : 0.74)
                .contentTransition(.symbolEffect(.replace)).symbolEffect(.bounce, value: on)
        }.buttonStyle(IconStyle()).accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : []).help(label)
            .task(id: spotify.extrasKey) { await spotify.loadExtras() }
    }
}
struct PlayerExtrasRow: View {
    @EnvironmentObject var spotify: PlayerService
    @State private var copied = false
    var body: some View {
        let all = spotify.buttons
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                ForEach(all.filter { $0 != .volume }) { b in
                    switch b {
                    case .like: LikeButton()
                    case .dislike: icon(spotify.extras.disliked ? "hand.thumbsdown.fill" : "hand.thumbsdown", b, on: spotify.extras.disliked) { spotify.toggleDislike() }
                    case .back: icon("gobackward.15", b) { spotify.skip(-15) }
                    case .forward: icon("goforward.15", b) { spotify.skip(15) }
                    case .link: icon(copied ? "checkmark" : "link", b) { spotify.copyLink(); copied = true; Task { try? await Task.sleep(for: .seconds(1.4)); copied = false } }
                    case .open: icon("arrow.up.forward.app", b) { spotify.showInPlayer() }
                    case .volume: EmptyView() }
                }
                Spacer(minLength: 0)
                if all.contains(.volume), let v = spotify.extras.volume { PlayerVolume(value: v) }
            }.padding(.horizontal, -6)
            if let n = spotify.extras.note { Text(n).font(.ui(size: 11.5)).foregroundStyle(Ink.second).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity, alignment: .leading) }
        }.task(id: spotify.extrasKey) { if !all.contains(.like) { await spotify.loadExtras() } }
    }
    private func icon(_ name: String, _ b: PlayerButton, on: Bool = false, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: name).font(.icon(size: 15, weight: .semibold)).foregroundStyle(on ? spotify.accent : Ink.text).opacity(on ? 1 : 0.74).contentTransition(.symbolEffect(.replace)) }
            .buttonStyle(IconStyle()).accessibilityLabel(T(b.label)).help(T(b.label))
    }
}
private struct PlayerVolume: View {
    var value: Double
    @EnvironmentObject var spotify: PlayerService
    @EnvironmentObject var notch: NotchState
    @State private var holding = false
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: value == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", variableValue: value).font(.icon(size: 12, weight: .semibold)).opacity(0.74)
            GeometryReader { g in
                ZStack(alignment: .leading) { Capsule().fill(.primary.opacity(0.22)); Capsule().fill(.primary).frame(width: max(5, g.size.width * value)) }.frame(height: 5).frame(maxHeight: .infinity).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { if !notch.holdOpen { notch.holdOpen = true; holding = true }; spotify.setPlayerVolume($0.location.x / max(1, g.size.width)) }.onEnded { _ in release() })
            }.frame(width: 84, height: 30)
        }.onDisappear(perform: release).padding(.trailing, 6)
            .accessibilityElement(children: .ignore).accessibilityLabel(T("Volume of the player")).accessibilityValue("\(Int(value * 100))%")
            .accessibilityAdjustableAction { spotify.setPlayerVolume(value + ($0 == .increment ? 0.1 : -0.1)) }.help(T("Volume of the player"))
    }
    private func release() { if holding { holding = false; notch.holdOpen = false } }
}
struct SpotifyConnect: View {
    @EnvironmentObject var prefs: Prefs
    @ObservedObject private var account = SpotifyAccount.shared
    var body: some View {
        if account.connected {
            HStack { Label(T("Connected. The heart adds songs to Liked Songs."), systemImage: "heart.fill"); Spacer(); Button(T("Disconnect")) { account.disconnect() } }
        } else {
            Text(T("Spotify lets other apps like songs only through your account, and it needs Premium. Do this once:")).foregroundStyle(.secondary)
            HStack { Text(T("1. Create an app on Spotify's developer page and choose Web API.")); Spacer(); Button(T("Open page")) { NSWorkspace.shared.open(URL(string: "https://developer.spotify.com/dashboard")!) } }
            HStack { Text(T("2. Enter this as its Redirect URI:")); Text(verbatim: SpotifyAccount.redirect).monospaced().textSelection(.enabled); Spacer(); Button(T("Copy")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(SpotifyAccount.redirect, forType: .string) } }
            TextField(T("3. Paste its Client ID"), text: $prefs.c.spotifyClient)
            HStack {
                Button(T("Connect Spotify")) { account.connect() }.disabled(prefs.c.spotifyClient.isEmpty)
                switch account.state { case .waiting: Text(T("Waiting for your answer in the browser…")).foregroundStyle(.secondary); case .failed(let e): Text(e).foregroundStyle(.secondary); default: EmptyView() }
            }
        }
    }
}
