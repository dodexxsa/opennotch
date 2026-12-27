import SwiftUI

@MainActor final class LockUI: ObservableObject {
    @Published var mode: LockMode = .compact
    /// Where the lyrics button returns to.
    var beforeLyrics: LockMode = .big
    var change: (LockMode) -> Void = { _ in }
    func tapArtwork() { change(mode == .big ? .compact : .big) }
    func tapLyrics() {
        if mode == .lyrics { change(beforeLyrics) } else { beforeLyrics = mode; change(.lyrics) }
    }
}

private extension View {
    /// Places a view at a rectangle measured from the top left.
    func at(_ r: CGRect, _ a: Alignment = .topLeading) -> some View { frame(width: r.width, height: r.height, alignment: a).offset(x: r.minX, y: r.minY) }
}

/// One set of elements whose frames change with the mode, so a single spring carries everything.
struct LockPlayer: View {
    let layout: LockLayout, corners: Double, lyricSize: Double
    @EnvironmentObject var ui: LockUI
    @EnvironmentObject var spotify: PlayerService
    @EnvironmentObject var service: LyricsService
    var body: some View {
        let l = layout, mode = l.mode
        ZStack(alignment: .topLeading) {
            Color.clear
            Button(action: ui.tapArtwork) { ArtworkView(size: l.art.width, radius: l.artRadius * corners) }
                .buttonStyle(.plain).at(l.art).shadow(color: .black.opacity(0.3), radius: mode == .compact ? 4 : 12, y: 4)
                .accessibilityLabel(T(mode == .big ? "Make player smaller" : "Make artwork bigger"))
            VStack(alignment: .leading, spacing: 2) {
                Text(spotify.track?.title ?? T("Nothing playing")).font(.system(size: l.titleSize, weight: .semibold))
                Text(spotify.track?.artist ?? "").font(.system(size: l.artistSize)).opacity(0.76)
            }.lineLimit(1).at(l.title, .leading)
            if mode != .compact { ScrubBar().at(l.scrub, .center).transition(.opacity) }
            TransportControls(size: l.controlSize, gap: l.controlGap).at(l.controls, mode == .big ? .center : .leading)
            if mode == .big {
                HStack {
                    toggle("shuffle", "Shuffle", spotify.shuffle, spotify.toggleShuffle)
                    Spacer()
                    toggle("repeat", "Repeat", spotify.repeating, spotify.toggleRepeat)
                }.opacity(spotify.canShuffle ? 1 : 0).disabled(!spotify.canShuffle).at(l.controls, .center).transition(.opacity)
            }
            if service.enabled { lyricsButton(on: mode == .lyrics).position(l.lyricsButton) }
            if mode == .lyrics {
                LyricsColumn(size: 29 * lyricSize, activeSize: 38 * lyricSize, spacing: 21 * lyricSize)
                    .frame(width: l.lyrics.width, height: l.lyrics.height, alignment: .leading).clipped().at(l.lyrics)
                    .transition(.opacity.combined(with: .offset(x: 40)))
            }
        }
    }
    private func lyricsButton(on: Bool) -> some View {
        Button(action: ui.tapLyrics) {
            Image(systemName: "text.bubble").font(.system(size: ui.mode == .big ? 20 : 17, weight: .medium))
                .frame(width: 36, height: 36).background(Circle().fill(.primary.opacity(on ? 0.28 : 0))).contentShape(Circle())
        }.buttonStyle(IconStyle()).accessibilityLabel(T(on ? "Hide lyrics" : "Show lyrics"))
    }
    private func toggle(_ icon: String, _ label: String, _ on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: icon).font(.system(size: 18, weight: .medium)).foregroundStyle(on ? AnyShapeStyle(spotify.accent) : AnyShapeStyle(.primary.opacity(0.76))) }
            .buttonStyle(IconStyle()).accessibilityLabel(T(label)).accessibilityAddTraits(on ? .isSelected : [])
    }
}
