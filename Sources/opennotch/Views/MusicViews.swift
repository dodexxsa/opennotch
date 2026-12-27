import SwiftUI

// MARK: Artwork and bars

struct ArtworkView: View {
    var size: CGFloat, radius: CGFloat
    @EnvironmentObject var spotify: PlayerService
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            LinearGradient(colors: [Color(white: 0.36), Ink.inverse], startPoint: .top, endPoint: .bottom)
            Image(systemName: "music.note").font(.icon(size: size * 0.38, weight: .medium)).foregroundStyle(Ink.text.opacity(0.7))
            if let art = spotify.artwork {
                Image(nsImage: art).resizable().interpolation(.high).scaledToFill().frame(width: size, height: size).transition(.opacity).id(ObjectIdentifier(art))
            }
        }
        .frame(width: size, height: size).clipShape(shape)
        .overlay(shape.strokeBorder(Ink.text.opacity(0.1), lineWidth: 0.5))
        .shadow(color: .black.opacity(size > 40 ? 0.35 : 0), radius: size > 40 ? 10 : 0, y: size > 40 ? 6 : 0)
        .accessibilityHidden(true)
    }
}

/// Five bars that move only while music plays. Core Animation runs them, so opennotch itself does no work per frame.
struct MusicBars: View {
    @EnvironmentObject var power: PowerService
    @EnvironmentObject var spotify: PlayerService
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        BarsLayer(color: Ink.light ? spotify.accent.mix(with: .black, by: 0.42) : spotify.accent, moving: spotify.isPlaying && !still && !power.saving, low: !spotify.isPlaying)
            .frame(width: 18, height: 14).accessibilityHidden(true)
    }
}
private struct BarsLayer: NSViewRepresentable {
    var color: Color, moving: Bool, low: Bool
    func makeNSView(context: Context) -> BarsView { BarsView(frame: .init(x: 0, y: 0, width: 18, height: 14)) }
    func updateNSView(_ v: BarsView, context: Context) { v.update(NSColor(color).cgColor, moving: moving, low: low) }
}
private final class BarsView: NSView {
    private let bars = (0..<5).map { _ in CALayer() }, heights: [CGFloat] = [6, 12, 8, 13, 5]
    private var moving = false, low = false
    override init(frame: NSRect) {
        super.init(frame: frame); wantsLayer = true
        for (i, b) in bars.enumerated() { b.cornerRadius = 1.15; b.position = .init(x: CGFloat(i) * 3.8 + 1.15, y: 7); layer?.addSublayer(b) }
    }
    required init?(coder: NSCoder) { nil }
    override var intrinsicContentSize: NSSize { .init(width: 18, height: 14) }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    func update(_ c: CGColor, moving: Bool, low: Bool) {
        CATransaction.begin(); CATransaction.setAnimationDuration(0.25)
        for (i, b) in bars.enumerated() { b.backgroundColor = c; b.bounds = .init(x: 0, y: 0, width: 2.3, height: low ? 3.5 : heights[i]) }
        CATransaction.commit()
        guard moving != self.moving || low != self.low else { return }
        self.moving = moving; self.low = low; animate()
    }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); animate() } // leaving a window drops the animations
    private func animate() {
        for (i, b) in bars.enumerated() {
            b.removeAnimation(forKey: "beat")
            guard moving, window != nil else { continue }
            let a = CAKeyframeAnimation(keyPath: "bounds.size.height"), h = heights[i]
            a.values = [h, max(3, h * 0.4), min(14, h * 1.5), max(3.5, h * 0.65), h]
            a.calculationMode = .cubic; a.duration = [1.1, 0.9, 1.3, 1.0, 1.2][i]; a.repeatCount = .infinity
            a.preferredFrameRateRange = .init(minimum: 8, maximum: 15, preferred: 12)
            b.add(a, forKey: "beat")
        }
    }
}

// MARK: Controls

/// One playback button. The glyph is centred in a box as wide as the design's icon, with a hit area of at least 30 pt.
struct TransportButton: View {
    enum Kind { case previous, playPause, next }
    var kind: Kind, size: CGFloat
    @EnvironmentObject var spotify: PlayerService
    var body: some View {
        Button { switch kind { case .previous: spotify.previous(); case .playPause: spotify.playPause(); case .next: spotify.next() } } label: {
            Image(systemName: icon).font(.icon(size: size * (kind == .playPause ? 0.78 : 0.58), weight: .semibold))
                .contentTransition(.symbolEffect(.replace.downUp, options: .speed(1.8))).frame(width: size, height: size)
        }.buttonStyle(IconStyle()).accessibilityLabel(label).help(label)
    }
    private var icon: String { switch kind { case .previous: "backward.fill"; case .next: "forward.fill"; case .playPause: spotify.isPlaying ? "pause.fill" : "play.fill" } }
    private var label: String { switch kind { case .previous: "Previous song"; case .next: "Next song"; case .playPause: spotify.isPlaying ? "Pause" : "Play" } }
}
struct TransportControls: View {
    var size: CGFloat = 20, gap: CGFloat = 22
    var body: some View {
        let play = size * 1.4, side = max(0, 30 - size) / 2, mid = max(0, 30 - play) / 2 // hit areas reach into the gaps
        HStack(spacing: max(0, gap - side - mid)) {
            TransportButton(kind: .previous, size: size); TransportButton(kind: .playPause, size: play); TransportButton(kind: .next, size: size)
        }.padding(.horizontal, -side)
    }
}
struct ShuffleButton: View {
    var size: CGFloat = 18
    @EnvironmentObject var spotify: PlayerService
    var body: some View { ModeButton(icon: "shuffle", label: "Shuffle", on: spotify.shuffle, size: size) { spotify.toggleShuffle() }.opacity(spotify.canShuffle ? 1 : 0).disabled(!spotify.canShuffle) }
}
struct RepeatButton: View {
    var size: CGFloat = 18
    @EnvironmentObject var spotify: PlayerService
    var body: some View { ModeButton(icon: "repeat", label: "Repeat", on: spotify.repeating, size: size) { spotify.toggleRepeat() }.opacity(spotify.canShuffle ? 1 : 0).disabled(!spotify.canShuffle) }
}
private struct ModeButton: View {
    var icon: String, label: String, on: Bool, size: CGFloat, action: () -> Void
    @EnvironmentObject var spotify: PlayerService
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.icon(size: size * 0.78, weight: .semibold)).foregroundStyle(on ? spotify.accent : Ink.text).opacity(on ? 1 : 0.74)
                .overlay(alignment: .bottom) { Circle().fill(spotify.accent).frame(width: 3.5, height: 3.5).offset(y: 6.5).opacity(on ? 1 : 0) }
        }.buttonStyle(IconStyle()).accessibilityLabel(label).accessibilityValue(on ? "On" : "Off").help(label)
    }
}
/// Shows or hides lyrics in the notch.
struct LyricsToggle: View {
    @EnvironmentObject var lyrics: LyricsService
    @EnvironmentObject var notch: NotchState
    var body: some View {
        let on = notch.showLyrics, label = on ? "Hide lyrics" : "Show lyrics"
        Button { withAnimation(NotchState.spring) { notch.showLyrics.toggle() } } label: {
            Image(systemName: "text.bubble").font(.icon(size: on ? 13 : 15, weight: .semibold))
                .foregroundStyle(on ? Ink.inverse : Ink.text).opacity(on ? 1 : 0.74)
                .frame(width: 30, height: 30).background { if on { Circle().fill(Ink.text) } }
        }.buttonStyle(IconStyle()).accessibilityLabel(T(label)).help(T(label)).opacity(lyrics.enabled ? 1 : 0).disabled(!lyrics.enabled)
    }
}

/// Progress that can be dragged. It redraws once a second while playing and not at all while paused.
struct ScrubBar: View {
    var showTimes = true
    @EnvironmentObject var spotify: PlayerService
    @EnvironmentObject var notch: NotchState
    @State private var drag: Double?
    @State private var hover = false
    @State private var holding = false
    var body: some View {
        Group {
            if spotify.isPlaying && drag == nil {
                TimelineView(.periodic(from: spotify.secondBoundary, by: 1)) { bar(spotify.position(at: max($0.date, .now))) }
            } else { bar(drag ?? spotify.position()) }
        }
        .onDisappear { release() }
    }
    private func bar(_ pos: Double) -> some View {
        let total = spotify.track?.duration ?? 0, lit = hover || drag != nil
        return HStack(spacing: 9) {
            if showTimes { Text(clock(pos + 0.05, like: total)).opacity(0.76) }
            GeometryReader { g in
                let w = g.size.width, x = total > 0 ? w * min(1, pos / total) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(.primary.opacity(0.22)).frame(height: lit ? 7 : 5)
                    Capsule().fill(.primary).frame(width: total > 0 ? max(5, x) : 0, height: lit ? 7 : 5)
                }
                .frame(width: w, height: g.size.height).contentShape(Rectangle().inset(by: -7))
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local).onChanged { v in
                    guard total > 0, w > 0 else { return }
                    if !notch.holdOpen { notch.holdOpen = true; holding = true } // the pointer may leave the notch while dragging
                    drag = total * min(1, max(0, v.location.x / w))
                }.onEnded { _ in if let d = drag { spotify.seek(to: d) }; drag = nil; release() })
            }.frame(height: 7).onHover { hover = $0 }.animation(.spring(response: 0.25), value: lit)
            if showTimes { Text(total > 0 ? clock(total, like: total) : "–:––").opacity(0.76) }
        }
        .font(.ui(size: 11.5)).monospacedDigit()
        .accessibilityElement(children: .ignore).accessibilityLabel("Position").accessibilityValue("\(clock(pos, like: total)) of \(clock(total, like: total))")
        .accessibilityAdjustableAction { spotify.seek(to: spotify.position() + ($0 == .increment ? 10 : -10)) }
    }
    private func release() { if holding { holding = false; notch.holdOpen = false } }
    private func clock(_ s: Double, like total: Double) -> String {
        let n = Int(max(0, s)), m = n / 60 % 60, sec = n % 60
        return total >= 3600 ? String(format: "%d:%02d:%02d", n / 3600, m, sec) : String(format: "%d:%02d", n / 60, sec)
    }
}
private struct SongText: View {
    var title: CGFloat = 16, artist: CGFloat = 13
    @EnvironmentObject var spotify: PlayerService
    var body: some View {
        let t = spotify.track, by = [t?.artist, t?.album].compactMap { $0 }.first { !$0.isEmpty } // podcasts have a show, not an artist
        VStack(alignment: .leading, spacing: 2) {
            Text(t?.title ?? "").font(.ui(size: title, weight: .semibold)).kerning(-0.01 * title)
            if let by { Text(by).font(.ui(size: artist)).foregroundStyle(Ink.second) }
        }.lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine).help(t?.title ?? "")
    }
}

// MARK: Lyrics

/// Lyric column that follows playback. Shared by the notch and the lock screen.
struct LyricsColumn: View {
    var size: CGFloat = 20, activeSize: CGFloat = 25, spacing: CGFloat = 12
    @EnvironmentObject var spotify: PlayerService
    @EnvironmentObject var lyrics: LyricsService
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var current: Int?
    @State private var scroll = ScrollPosition(idType: Int.self)
    @State private var browsingUntil = Date.distantPast
    @State private var viewer = UUID().uuidString
    private struct Clock: Equatable { var token: Int, playing: Bool, state: LyricsState, track: String? }

    var body: some View {
        Group {
            switch lyrics.state {
            case .synced, .plain: column
            case .loading: note("Finding lyrics", nil, busy: true)
            case .notFound: note("No lyrics for this song", "text.bubble")
            case .instrumental: note("Instrumental", "pianokeys")
            case .offline: note("Couldn’t load lyrics", "wifi.slash", retry: true)
            case .none: Color.clear
            }
        }
        .onAppear { lyrics.setVisible(true, by: viewer) }.onDisappear { lyrics.setVisible(false, by: viewer) }
    }
    private var column: some View {
        let synced = lyrics.state == .synced
        return ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: synced ? spacing : spacing * 0.5) {
                ForEach(lyrics.lines) { l in
                    LyricRow(line: l, size: size, activeSize: activeSize, distance: synced ? current.map { abs($0 - l.id) } ?? 2 : nil) {
                        browsingUntil = .distantPast; spotify.seek(to: l.time) }
                }
            }.scrollTargetLayout().padding(.vertical, 7).frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.never).scrollPosition($scroll, anchor: .init(x: 0, y: 0.38))
        .onScrollPhaseChange { _, p in if p == .interacting || p == .decelerating { browsingUntil = .now + 4 } }
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.03), .init(color: .black, location: 0.88), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
        .task(id: Clock(token: spotify.syncToken, playing: spotify.isPlaying, state: lyrics.state, track: spotify.track?.id)) { await follow() }
    }
    /// Sleeps until the next line is due instead of polling.
    private func follow() async {
        guard lyrics.state == .synced else { current = nil; scroll.scrollTo(edge: .top); return }
        var first = true
        while !Task.isCancelled {
            let pos = spotify.position() + 0.2 // a touch early, so the line is settled when it is sung
            let i = lyrics.currentIndex(at: pos)
            if i != current || first {
                withAnimation(still || first ? nil : .spring(response: 0.5, dampingFraction: 0.86)) {
                    current = i
                    if Date.now > browsingUntil { if let i { scroll.scrollTo(id: i, anchor: .init(x: 0, y: 0.38)) } else { scroll.scrollTo(edge: .top) } }
                }
                first = false
            }
            guard spotify.isPlaying else { return }
            let next = (i ?? -1) + 1
            guard next < lyrics.lines.count else { return }
            try? await Task.sleep(for: .seconds(min(20, max(0.05, lyrics.lines[next].time - pos))))
        }
    }
    private func note(_ text: String, _ icon: String?, busy: Bool = false, retry: Bool = false) -> some View {
        VStack(spacing: 10) {
            if busy { ProgressView().controlSize(.small) }
            if let icon { Image(systemName: icon).font(.icon(size: size * 1.2, weight: .medium)).foregroundStyle(Ink.text).opacity(0.6) }
            Text(text).font(.ui(size: max(13, size * 0.7), weight: .semibold)).foregroundStyle(Ink.second)
            if retry { Button("Try again") { lyrics.retry() }.buttonStyle(PillStyle(height: 30)) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
private struct LyricRow: View {
    var line: LyricLine, size: CGFloat, activeSize: CGFloat, distance: Int?, seek: () -> Void
    @State private var hover = false
    var body: some View {
        if let distance {
            let scale = distance == 0 ? 1 : size / activeSize
            Button(action: seek) {
                ScaledLine(scale: scale) { words(activeSize).scaleEffect(scale, anchor: .topLeading) }.contentShape(Rectangle())
            }.buttonStyle(.plain).opacity(distance == 0 ? 1 : hover ? 0.85 : distance == 1 ? 0.64 : 0.5).onHover { hover = $0 }
                .accessibilityLabel(line.text.isEmpty ? "Instrumental break" : line.text).accessibilityHint("Plays from this line")
                .accessibilityAddTraits(distance == 0 ? .isSelected : [])
        } else { words(size * 0.85).opacity(0.88) }
    }
    private func words(_ s: CGFloat) -> some View {
        Text(line.text.isEmpty ? (distance == nil ? " " : "♪") : line.text).font(.ui(size: s, weight: .semibold)).kerning(-0.015 * s)
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
    }
}
/// Lays a line out at its large size and reports the scaled height, so growing never changes where the words wrap.
private struct ScaledLine: Layout {
    var scale: CGFloat
    var animatableData: CGFloat { get { scale } set { scale = newValue } }
    func sizeThatFits(proposal p: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let s = subviews[0].sizeThatFits(.init(width: p.width, height: nil)); return .init(width: p.width ?? s.width, height: s.height * scale)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: b.origin, anchor: .topLeading, proposal: .init(width: b.width, height: nil))
    }
}

// MARK: Empty states

private struct MusicGate {
    var title: String, detail: String, button: String, action: @MainActor () -> Void
    @MainActor static func current(_ s: PlayerService) -> MusicGate? {
        if s.needsPermission { return .init(title: T("%@ access is off", s.appName), detail: T("Turn it on for opennotch in Automation settings."), button: T("Open Settings")) { s.openPermissionSettings() } }
        if s.track == nil { return .init(title: T("Nothing playing"), detail: T("Play something in any app or browser and it shows up here."), button: T("Open player")) { s.openPlayer() } }
        return nil
    }
}
private struct GateText: View {
    var gate: MusicGate, title: CGFloat, compact = false
    @EnvironmentObject var spotify: PlayerService
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(gate.title).font(.ui(size: title, weight: .semibold)).lineLimit(compact ? 2 : 1)
            if !compact { Text(gate.detail).font(.ui(size: 13)).foregroundStyle(Ink.second).fixedSize(horizontal: false, vertical: true).padding(.top, 3) }
            Button(gate.button, action: gate.action).buttonStyle(PillStyle(height: compact ? 30 : 34)).padding(.top, compact ? 10 : 14)
        }.frame(maxWidth: .infinity, alignment: .leading)
            .task(id: spotify.needsPermission) { // notices when access is turned on
                while spotify.needsPermission, !Task.isCancelled { try? await Task.sleep(for: .seconds(3)); if !Task.isCancelled { spotify.refresh() } }
            }
    }
}

// MARK: Pages

struct HomeMusicTile: View {
    @EnvironmentObject var spotify: PlayerService
    @EnvironmentObject var notch: NotchState
    var body: some View {
        HStack(spacing: 15) {
            Button { withAnimation(NotchState.spring) { notch.page = .music } } label: { ArtworkView(size: 112, radius: 18) }
                .buttonStyle(.plain).accessibilityLabel("Open music")
            if let gate = MusicGate.current(spotify) { GateText(gate: gate, title: 15, compact: true) } else {
                VStack(alignment: .leading, spacing: 9) {
                    SongText(); ScrubBar(showTimes: false); TransportControls(size: 19, gap: 20)
                }
            }
        }.frame(maxWidth: 296, alignment: .leading)
    }
}
struct MusicPage: View {
    @EnvironmentObject var spotify: PlayerService
    var body: some View {
        HStack(spacing: 22) {
            ArtworkView(size: 150, radius: 22)
            if let gate = MusicGate.current(spotify) { GateText(gate: gate, title: 20) } else {
                VStack(spacing: 13) {
                    HStack(spacing: 10) { SongText(title: 20, artist: 14); RepeatButton(size: 19).padding(.trailing, -6) }
                    ScrubBar()
                    HStack(spacing: 0) {
                        ShuffleButton().padding(.leading, -6); Spacer()
                        TransportButton(kind: .previous, size: 23); Spacer()
                        TransportButton(kind: .playPause, size: 33); Spacer()
                        TransportButton(kind: .next, size: 23); Spacer()
                        LyricsToggle().padding(.trailing, -6)
                    }
                    if !spotify.buttons.isEmpty { PlayerExtrasRow() }
                }
            }
        }.padding(.init(top: 10, leading: 24, bottom: 0, trailing: 24))
    }
}
struct LyricsPage: View {
    @EnvironmentObject var spotify: PlayerService
    var body: some View {
        if let gate = MusicGate.current(spotify) {
            HStack(spacing: 22) { ArtworkView(size: 150, radius: 22); GateText(gate: gate, title: 20); LyricsToggle() }
                .padding(.horizontal, 26).frame(maxHeight: .infinity).padding(.bottom, 24)
        } else {
            HStack(alignment: .top, spacing: 30) {
                VStack(alignment: .leading, spacing: 12) {
                    ArtworkView(size: 120, radius: 18); HStack(spacing: 2) { SongText(); if spotify.buttons.contains(.like) { LikeButton(size: 17).padding(.trailing, -6) } }; ScrubBar(showTimes: false)
                    HStack(spacing: 0) {
                        TransportButton(kind: .previous, size: 20).padding(.leading, -5); Spacer()
                        TransportButton(kind: .playPause, size: 28); Spacer()
                        TransportButton(kind: .next, size: 20); Spacer()
                        LyricsToggle()
                    }
                }.frame(width: 176)
                LyricsColumn().padding(.bottom, 14)
            }.padding(.init(top: 10, leading: 26, bottom: 0, trailing: 26))
        }
    }
}
