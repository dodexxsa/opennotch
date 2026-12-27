import SwiftUI

/// Every pop-up is described the same way, then drawn in the style chosen for that kind of event.
struct PopupContent { var event: Event, icon: String, tint: Color, title: String, detail = "", level: Double? = nil, value = "", set: ((Double) -> Void)? = nil, song = false, page: Page? = nil, action: NoticeAction? = nil }

extension Notice {
    /// Needs a second line for its text.
    var long: Bool { event == .custom && detail.count > (action == nil ? 38 : 30) }
}
enum PopupSize {
    @MainActor static func of(_ k: HUDKind, playing: Bool, style: MeterStyle? = nil) -> CGSize {
        let s = style ?? Prefs.shared.style(of: k).style
        var level = true, action = false, title = false, long = false
        if case .notice(let n) = k { level = n.level != nil; action = n.action != nil; title = true; long = n.long }
        if s == .pill { return .init(width: action ? 420 : title ? 340 : 270, height: 36) }
        guard level else { return .init(width: action || long ? 400 : 330, height: long ? 84 : 66) }
        var h: CGFloat = switch s { case .ticks, .blocks, .bar, .wave: title ? 98 : 64; case .ring: title ? 78 : 84; case .number: 92; case .slim: title ? 74 : 42; case .pill: 36 }
        if !title, playing, s != .slim, s != .ring, s != .number { h += 40 }
        return .init(width: action ? 400 : s == .ring && !title ? 230 : 330, height: h)
    }
}

struct PopupView: View {
    var kind: HUDKind
    @EnvironmentObject var levels: LevelsService
    @EnvironmentObject var spotify: PlayerService
    private var content: PopupContent {
        if case .notice(let n) = kind { return .init(event: n.event, icon: n.icon, tint: n.tint, title: n.title, detail: n.detail, level: n.level, value: n.level.map { "\(Int(($0 * 100).rounded()))%" } ?? "", page: n.page, action: n.action) }
        let bright = kind == .brightness, off = !bright && levels.muted, v = bright ? levels.brightness : off ? 0 : levels.volume
        let icon = bright ? "sun.max.fill" : off ? "speaker.slash.fill" : v <= 0.001 ? "speaker.fill" : v < 0.34 ? "speaker.wave.1.fill" : v < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        // 62.5 reads 62, 37.5 reads 38.
        return .init(event: kind.event, icon: icon, tint: bright ? Ink.sun : Ink.text, title: T(bright ? "Brightness" : "Volume"), level: v, value: off ? T("Off") : "\(Int((v * 100).rounded(.toNearestOrEven)))",
                     set: { if bright { levels.setBrightness($0) } else { levels.setVolume($0) }; AppModel.shared.notch.showHUD(kind) }, song: spotify.isPlaying && !Prefs.shared.mode.hideNames)
    }
    var body: some View {
        let s = Prefs.shared.style(of: kind); var c = content
        let _ = { if !s.color.isEmpty { c.tint = Color(hex: s.color) } }()
        PopupBody(c: c, style: s.style).animation(.snappy(duration: 0.18), value: c.level)
            .accessibilityElement(children: c.action == nil ? .ignore : .contain).accessibilityLabel(c.title + (c.detail.isEmpty ? "" : ", " + c.detail)).accessibilityValue(c.value)
            .accessibilityAdjustableAction { d in if let set = c.set, let l = c.level { set(LevelsService.step(l, up: d == .increment, fine: false)) } }
    }
}
/// The real pop-up, with sample content, drawn smaller. Setup and Settings use it to show each style.
struct PopupSample: View {
    var event: Event, style: MeterStyle, width: CGFloat
    static let tallest: CGFloat = 98
    var body: some View {
        let kind: HUDKind = event == .volume ? .volume : event == .brightness ? .brightness : .notice(event.sample), look = Prefs.shared.mode.look
        let size = PopupSize.of(kind, playing: false, style: style), flare: CGFloat = size.height < 50 ? 9 : 12, k = width / 348
        let shape = NotchShape(form: look.form, flare: flare, radius: min(look.radius, 26))
        PopupBody(c: content(kind), style: style).padding(.horizontal, flare).frame(width: size.width, height: size.height).clipShape(shape).notchGlass(shape, look: look, live: false)
            .foregroundStyle(Ink.text).font(.ui(size: 13)).fontDesign(look.font.design).tint(Ink.accent).environment(\.colorScheme, look.isLight ? .light : .dark)
            .scaleEffect(k, anchor: .top).frame(width: width, height: (Self.tallest + 6) * k, alignment: .top)
            .background(LinearGradient(colors: [Color(hex: "#3A4E8C"), Color(hex: "#8A5A98"), Color(hex: "#DE8A6E")], startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous)).allowsHitTesting(false).accessibilityHidden(true)
    }
    private func content(_ k: HUDKind) -> PopupContent {
        let own = Prefs.shared.style(event).color; var c: PopupContent
        if case .notice(let n) = k { c = .init(event: event, icon: n.icon, tint: n.tint, title: n.title, detail: n.detail, level: n.level, value: n.level.map { "\(Int(($0 * 100).rounded()))%" } ?? "", action: n.action) }
        else { let sun = k == .brightness; c = .init(event: event, icon: sun ? "sun.max.fill" : "speaker.wave.2.fill", tint: sun ? Ink.sun : Ink.text, title: T(sun ? "Brightness" : "Volume"), level: 0.62, value: "62", set: { _ in }) }
        if !own.isEmpty { c.tint = Color(hex: own) }; return c
    }
}
/// Every pop-up in its style.
struct PopupBody: View {
    var c: PopupContent, style: MeterStyle
    var body: some View {
        Group {
            if style == .pill { pill } else if c.level == nil { text.frame(maxHeight: .infinity) } else if c.set == nil { notice } else { level }
        }
        .contentShape(Rectangle()).onTapGesture { if let p = c.page { AppModel.shared.notch.open(p) } else if c.event == .custom { AppModel.shared.notch.close() } }
    }
    private func icon(_ s: CGFloat) -> some View {
        Group { if [.claudeDone, .claudeLimit].contains(c.event) { ClaudeMark().fill(Ink.coral).frame(width: s * 1.25, height: s * 1.25) } else { if c.event == .custom, Custom.isEmoji(c.icon) { Text(c.icon).font(.system(size: s * 1.15)) } else { Image(systemName: c.icon).font(.icon(size: s, weight: .medium)).foregroundStyle(c.tint).contentTransition(.symbolEffect(.replace.offUp)) } } }
    }
    private var titles: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(c.title).font(.ui(size: 14, weight: .semibold)).lineLimit(1).truncationMode(.middle)
            if !c.detail.isEmpty { Text(c.detail).font(.ui(size: 12)).foregroundStyle(Ink.second).lineLimit(c.event == .custom && style != .pill ? 2 : 1) }
        }
    }
    @ViewBuilder private var button: some View {
        if let a = c.action {
            Button { AppModel.shared.notch.close(); switch a { case .open(let u, _): NSWorkspace.shared.open(u); case .reveal(let u, _): NSWorkspace.shared.activateFileViewerSelecting([u]) } } label: { switch a { case .open(_, let t), .reveal(_, let t): Text(T(t)) } }
                .buttonStyle(PillStyle(height: style == .pill ? 24 : 30, fill: Ink.accent.opacity(0.32)))
        }
    }
    private var value: some View { Text(c.value).font(.ui(size: 16, weight: .semibold)).monospacedDigit().lineLimit(1).fixedSize().contentTransition(.numericText(value: c.level ?? 0)) }
    private var text: some View { HStack(spacing: 12) { icon(19).frame(width: 27); titles.frame(maxWidth: .infinity, alignment: .leading); button }.padding(.horizontal, 20) }

    private var pill: some View {
        HStack(spacing: 9) {
            icon(14)
            if c.set == nil { Text(c.title).fontWeight(.semibold).lineLimit(1); if !c.detail.isEmpty, c.level == nil { Text(c.detail).foregroundStyle(Ink.second).lineLimit(1).layoutPriority(-1) } }
            Spacer(minLength: 4)
            if let l = c.level { Meter(style: .bar, level: l, ink: c.tint, set: c.set).frame(width: c.set == nil ? 60 : 120, height: 20); Text(c.value).fontWeight(.semibold).monospacedDigit().frame(minWidth: 26, alignment: .trailing) }
            button
        }.padding(.horizontal, 16).frame(maxHeight: .infinity)
    }
    @ViewBuilder private var notice: some View {
        let l = c.level ?? 0
        switch style {
        case .ring: HStack(spacing: 14) { ZStack { ProgressRing(value: l, tint: c.tint, size: 50, line: 5); icon(17) }; titles; Spacer(minLength: 0); value; button }.padding(.horizontal, 20).frame(maxHeight: .infinity)
        case .number: HStack(spacing: 14) { Text(c.value).font(.ui(size: 40, weight: .semibold)).monospacedDigit().foregroundStyle(c.tint).fixedSize(); titles; Spacer(minLength: 0); button }.padding(.horizontal, 22).frame(maxHeight: .infinity)
        case .slim: VStack(spacing: 6) { HStack(spacing: 12) { icon(17); titles; Spacer(minLength: 0); value; button }.frame(maxHeight: .infinity); Meter(style: .slim, level: l, ink: c.tint).frame(height: 4) }.padding(.horizontal, 20).padding(.top, 6).padding(.bottom, 12)
        default: VStack(spacing: 4) { HStack(spacing: 12) { icon(19).frame(width: 27); titles; Spacer(minLength: 0); value; button }.frame(height: 50); Meter(style: style, level: l, ink: c.tint).frame(height: 26) }.padding(.horizontal, 20).padding(.top, 5)
        }
    }
    @ViewBuilder private var level: some View {
        let l = c.level ?? 0
        switch style {
        case .ring: HStack(spacing: 18) { ZStack { ProgressRing(value: l, tint: c.tint, size: 60, line: 6); icon(20) }; Text(c.value).font(.ui(size: 30, weight: .semibold)).monospacedDigit().contentTransition(.numericText(value: l)) }.frame(maxWidth: .infinity, maxHeight: .infinity)
        case .number: HStack(spacing: 16) { icon(26); Text(c.value).font(.ui(size: 52, weight: .bold)).monospacedDigit().foregroundStyle(c.tint).contentTransition(.numericText(value: l)); Spacer(); Text(c.title).foregroundStyle(Ink.second) }.padding(.horizontal, 26).frame(maxHeight: .infinity)
        case .slim: HStack(spacing: 14) { icon(14); Meter(style: .slim, level: l, ink: c.tint, set: c.set).frame(height: 20); value }.padding(.horizontal, 20).frame(maxHeight: .infinity)
        default:
            VStack(spacing: 0) {
                HStack(spacing: 13) { icon(18).frame(width: 27, alignment: .leading); Meter(style: style, level: l, ink: c.tint, set: c.set).frame(height: 44); value.frame(width: 38, alignment: .trailing) }.frame(height: 62)
                if c.song { SongLine().transition(.opacity) }
            }.padding(.horizontal, 18).frame(maxHeight: .infinity, alignment: .top)
        }
    }
}
private struct SongLine: View {
    @EnvironmentObject var spotify: PlayerService
    var body: some View { HStack(spacing: 10) { ArtworkView(size: 28, radius: 8); Text(spotify.track?.title ?? "").fontWeight(.semibold).lineLimit(1); Spacer(minLength: 8); MusicBars() } }
}

/// The level itself. Click or drag across to change it, where `set` is given.
struct Meter: View {
    var style: MeterStyle, level: Double, ink: Color, set: ((Double) -> Void)? = nil
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height, v = min(1, max(0, level))
            ZStack(alignment: .leading) {
                switch style {
                case .bar, .pill: Capsule().fill(ink.opacity(0.22)).frame(height: min(h, 12)); Capsule().fill(ink).frame(width: v > 0 ? max(min(h, 12), w * v) : 0, height: min(h, 12))
                case .slim, .number, .ring: Capsule().fill(ink.opacity(0.22)).frame(height: 4); Capsule().fill(ink).frame(width: v > 0 ? max(4, w * v) : 0, height: 4)
                case .blocks: HStack(spacing: 3) { ForEach(0..<10, id: \.self) { i in RoundedRectangle(cornerRadius: 3, style: .continuous).fill(ink.opacity(0.2 + 0.8 * min(1, max(0, v * 10 - Double(i))))) } }.frame(height: min(h, 18))
                case .wave: ForEach(0..<30, id: \.self) { i in
                    let t = Double(i) / 29, tall = 6 + (min(h, 26) - 6) * (0.35 + 0.65 * abs(sin(t * 9.4 + 0.6)))
                    Capsule().fill(ink.opacity(v > 0 && t <= v + 0.001 ? 1 : 0.22)).frame(width: 3.5, height: tall).offset(x: t * (w - 3.5)) }
                case .ticks: ForEach(0..<16, id: \.self) { i in
                    let part = min(1, max(0, v * 16 - Double(i)))
                    Capsule().fill(ink).opacity(0.22 + 0.78 * (part < 0.04 ? 0 : part)).frame(width: 5, height: min(h, 22)).offset(x: CGFloat(i) * (w - 5) / 15) }
                }
            }
            .frame(width: w, height: h, alignment: .leading).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { d in set?(min(1, max(0, (Double(d.location.x / w) * 64).rounded() / 64))) }, including: set == nil ? .none : .all)
        }
    }
}
/// A ring that fills.
struct ProgressRing: View {
    var value: Double, tint: Color, size: CGFloat = 16, line: CGFloat = 2.6
    var body: some View {
        ZStack { Circle().stroke(tint.opacity(0.28), lineWidth: line); Circle().trim(from: 0, to: min(1, max(0, value))).stroke(tint, style: .init(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(-90)) }
            .frame(width: size - line, height: size - line).padding(line / 2)
    }
}
