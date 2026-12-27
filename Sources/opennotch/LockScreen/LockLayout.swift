import SwiftUI

enum LockMode: String { case compact, big, lyrics }

/// Where everything goes, in points from the screen's top left. macOS keeps the top (clock) and the bottom 150 pt (avatar, password).
struct LockLayout {
    static let bottomFree: CGFloat = 150, margin: CGFloat = 16
    let screen: CGSize, mode: LockMode
    /// Room kept free at the bottom, in this layout's own points.
    var free = LockLayout.bottomFree
    private var top: CGFloat { screen.height * 0.245 }
    private var bottom: CGFloat { screen.height - free - Self.margin }
    private func centred(_ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { .init(x: ((screen.width - w) / 2).rounded(), y: y.rounded(), width: w, height: h) }

    /// Height left between the weather pill and the avatar.
    private var room: CGFloat { bottom - (top + 48 + 12) }
    var player: CGRect {
        switch mode {
        case .compact: centred(min(screen.height * 0.709, bottom - 116), 440, 116)
        case .big: centred(top + 60, art.width + 64, art.width + 220)
        case .lyrics: centred(top + 60, min(960, screen.width - 80), min(560, room).rounded())
        }
    }
    var radius: CGFloat { mode == .compact ? 32 : 46 }

    // Inside the player panel.
    var art: CGRect {
        switch mode {
        case .compact: return .init(x: 16, y: 16, width: 84, height: 84)
        case .big: let a = max(120, min(356, room - 220)).rounded(); return .init(x: 32, y: 30, width: a, height: a)
        case .lyrics:
            let h = min(560, room), a = max(100, min(240, h - 60 - 147)).rounded()
            return .init(x: 48, y: ((h - a - 147) / 2).rounded(), width: a, height: a)
        }
    }
    var artRadius: CGFloat { switch mode { case .compact: 18; case .big: 28; case .lyrics: 24 } }
    /// Width of the text and controls column.
    private var column: CGFloat { switch mode { case .compact: 440 - 118 - 26; case .big: art.width; case .lyrics: 240 } }
    var title: CGRect {
        switch mode {
        case .compact: .init(x: 118, y: 16, width: column - 44, height: 42)
        case .big: .init(x: 32, y: art.maxY + 20, width: column - 44, height: 46)
        case .lyrics: .init(x: 48, y: art.maxY + 18, width: column, height: 44)
        }
    }
    var titleSize: CGFloat { switch mode { case .compact: 17; case .big: 23; case .lyrics: 20 } }
    var artistSize: CGFloat { switch mode { case .compact: 13.5; case .big: 16; case .lyrics: 15 } }
    var scrub: CGRect { .init(x: title.minX, y: title.maxY + (mode == .compact ? 0 : 17), width: column, height: 16) }
    var controls: CGRect {
        switch mode {
        case .compact: .init(x: 118, y: 62, width: column, height: 38)
        case .big: .init(x: 32, y: scrub.maxY + 16, width: column, height: 44)
        case .lyrics: .init(x: 48, y: scrub.maxY + 14, width: column, height: 38)
        }
    }
    var controlSize: CGFloat { switch mode { case .compact: 21; case .big: min(31, max(17, column / 11)); case .lyrics: 26 } }
    var controlGap: CGFloat { switch mode { case .compact: 30; case .big: max(4, min(44, (column - 76 - controlSize * 3.4) / 4)); case .lyrics: 30 } }
    /// Centre of the lyrics button.
    var lyricsButton: CGPoint {
        switch mode {
        case .compact: .init(x: 404, y: title.midY)
        case .big: .init(x: art.maxX - 12, y: title.midY)
        case .lyrics: .init(x: 48 + column - 18, y: controls.midY)
        }
    }
    var lyrics: CGRect { .init(x: 346, y: 24, width: max(200, min(960, screen.width - 80) - 346 - 48), height: max(100, min(560, room) - 48)) }
}
