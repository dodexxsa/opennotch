import SwiftUI

/// Notchi's feelings follow what the Mac is doing.
@MainActor final class PetService: ObservableObject {
    enum Mood: String, CaseIterable { case awake, sleeping, dancing, sweating, panic, charging, cheering, petted
        var words: String { switch self { case .awake: "is looking around"; case .sleeping: "is asleep"; case .dancing: "is dancing"; case .sweating: "is sweating. The Mac is busy"; case .panic: "is worried. The battery is nearly empty"; case .charging: "enjoys the charge"; case .cheering: "is proud of you"; case .petted: "likes that" } } }
    @Published private(set) var burst: Mood?
    private var end: DispatchWorkItem?
    func cheer() { feel(.cheering, 8) }
    func pet() { feel(.petted, 4) }
    private func feel(_ m: Mood, _ s: Double) { burst = m; end?.cancel(); let w = DispatchWorkItem { [weak self] in self?.burst = nil }; end = w; DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: w) }
    nonisolated static func mood(burst: Mood?, battery: PowerReading?, cpu: Double, playing: Bool, hour: Int, busy: Bool) -> Mood {
        if let burst { return burst }
        if let b = battery, !b.plugged, b.percent <= 10 { return .panic }
        if playing { return .dancing }
        if cpu > 0.8 { return .sweating }
        if let b = battery, b.charging { return .charging }
        return !busy && (hour >= 23 || hour < 7) ? .sleeping : .awake
    }
}
private struct PetBody: Shape { func path(in r: CGRect) -> Path { UnevenRoundedRectangle(topLeadingRadius: r.width * 0.09, bottomLeadingRadius: r.width * 0.42, bottomTrailingRadius: r.width * 0.42, topTrailingRadius: r.width * 0.09, style: .continuous).path(in: r) } }

struct PetFace: View {
    var mood: PetService.Mood, size: CGFloat, color: Color, hat = "none", look = CGSize.zero, moves = false
    @State private var swing = false
    @State private var blink = false
    @Environment(\.accessibilityReduceMotion) private var still
    static let hats = ["none", "cap", "crown", "beanie", "bow", "glasses", "headphones"]
    var body: some View {
        let w = size, h = size * 0.82, dark = Color(red: 0.07, green: 0.08, blue: 0.16), go = moves && !still && [.dancing, .cheering, .panic, .petted].contains(mood)
        ZStack {
            PetBody().fill(LinearGradient(colors: [color, color.mix(with: .black, by: 0.22)], startPoint: .top, endPoint: .bottom)).frame(width: w, height: h)
            Ellipse().fill(.white.opacity(0.2)).frame(width: w * 0.55, height: h * 0.14).offset(y: -h * 0.36)
            HStack(spacing: w * 0.2) { eye(w, dark); eye(w, dark) }.offset(x: look.width * w * 0.05, y: -h * 0.04 + look.height * h * 0.05)
            HStack(spacing: w * 0.5) { Circle(); Circle() }.foregroundStyle(Color(red: 1, green: 0.45, blue: 0.55).opacity(mood == .petted || mood == .cheering ? 0.75 : 0.35)).frame(height: w * 0.09).offset(y: h * 0.13)
            mouth(w, h, dark)
            extras(w, h)
            if hat != "none" { hatView(w, h) }
        }
        .frame(width: w * 1.3, height: h * 1.45)
        .rotationEffect(.degrees(go ? (swing ? 7 : -7) : 0), anchor: .bottom).offset(y: go && swing ? -h * 0.05 : 0)
        .animation(go ? .easeInOut(duration: mood == .panic ? 0.12 : 0.42).repeatForever(autoreverses: true) : .default, value: swing)
        .onChange(of: go, initial: true) { swing = go }
        .task(id: moves) { while moves, !Task.isCancelled { try? await Task.sleep(for: .seconds(Double.random(in: 2.5...5))); guard !Task.isCancelled else { break }; blink = true; try? await Task.sleep(for: .seconds(0.13)); blink = false } }
        .accessibilityHidden(true)
    }
    @ViewBuilder private func eye(_ w: CGFloat, _ c: Color) -> some View {
        let e = w * 0.15
        Group {
            switch mood {
            case .sleeping: Arc(up: false).stroke(c, style: .init(lineWidth: w * 0.032, lineCap: .round)).frame(width: e, height: e * 0.45)
            case .petted, .cheering: Arc(up: true).stroke(c, style: .init(lineWidth: w * 0.036, lineCap: .round)).frame(width: e, height: e * 0.55)
            default: ZStack { Circle().fill(mood == .panic ? .white : c); if mood == .panic { Circle().fill(c).frame(width: e * 0.4) } else { Circle().fill(.white).frame(width: e * 0.32).offset(x: -e * 0.16, y: -e * 0.18) } }.frame(width: e, height: e).scaleEffect(y: blink ? 0.1 : 1) }
        }.frame(width: e, height: e)
    }
    @ViewBuilder private func mouth(_ w: CGFloat, _ h: CGFloat, _ c: Color) -> some View {
        Group {
            switch mood {
            case .panic, .dancing: Ellipse().fill(c).frame(width: w * 0.11, height: w * (mood == .panic ? 0.13 : 0.09))
            case .sleeping: Circle().fill(c.opacity(0.8)).frame(width: w * 0.055)
            case .sweating: Capsule().fill(c).frame(width: w * 0.14, height: w * 0.03)
            default: Arc(up: false).stroke(c, style: .init(lineWidth: w * 0.034, lineCap: .round)).frame(width: w * (mood == .awake ? 0.14 : 0.2), height: w * 0.07) }
        }.offset(y: h * 0.19)
    }
    @ViewBuilder private func extras(_ w: CGFloat, _ h: CGFloat) -> some View {
        switch mood {
        case .sleeping: Text("z").font(.ui(size: w * 0.2, weight: .bold, design: .rounded)).foregroundStyle(color).offset(x: w * 0.54, y: -h * 0.46)
        case .dancing: Image(systemName: "music.note").font(.icon(size: w * 0.16, weight: .bold)).foregroundStyle(color).offset(x: w * 0.57, y: -h * 0.36)
        case .sweating: Image(systemName: "drop.fill").font(.icon(size: w * 0.13)).foregroundStyle(Color(red: 0.7, green: 0.9, blue: 1)).offset(x: w * 0.36, y: -h * 0.24)
        case .charging: Image(systemName: "bolt.fill").font(.icon(size: w * 0.18)).foregroundStyle(Ink.sun).offset(x: w * 0.57, y: -h * 0.3)
        case .cheering: Image(systemName: "star.fill").font(.icon(size: w * 0.15)).foregroundStyle(Ink.sun).offset(x: w * 0.55, y: -h * 0.42); Image(systemName: "star.fill").font(.icon(size: w * 0.1)).foregroundStyle(Ink.sun).offset(x: -w * 0.56, y: -h * 0.3)
        case .petted: Image(systemName: "heart.fill").font(.icon(size: w * 0.16)).foregroundStyle(Color(red: 1, green: 0.42, blue: 0.52)).offset(x: w * 0.55, y: -h * 0.42)
        default: EmptyView() }
    }
    @ViewBuilder private func hatView(_ w: CGFloat, _ h: CGFloat) -> some View {
        let red = Color(red: 0.88, green: 0.25, blue: 0.27), top = -h * 0.5
        switch hat {
        case "cap": ZStack { UnevenRoundedRectangle(topLeadingRadius: w * 0.2, topTrailingRadius: w * 0.2).fill(red).frame(width: w * 0.56, height: h * 0.2).offset(y: top - h * 0.08); Capsule().fill(red.mix(with: .black, by: 0.25)).frame(width: w * 0.5, height: h * 0.07).offset(x: w * 0.24, y: top) }
        case "crown": Crown().fill(Ink.sun).frame(width: w * 0.46, height: h * 0.24).offset(y: top - h * 0.1)
        case "beanie": ZStack { UnevenRoundedRectangle(topLeadingRadius: w * 0.3, topTrailingRadius: w * 0.3).fill(Color(red: 0.25, green: 0.55, blue: 0.5)).frame(width: w * 0.74, height: h * 0.25).offset(y: top - h * 0.07); Capsule().fill(Color(red: 0.93, green: 0.9, blue: 0.82)).frame(width: w * 0.82, height: h * 0.1).offset(y: top + h * 0.06); Circle().fill(Color(red: 0.93, green: 0.9, blue: 0.82)).frame(width: w * 0.14).offset(y: top - h * 0.22) }
        case "bow": HStack(spacing: -w * 0.03) { Triangle().fill(red).rotationEffect(.degrees(90)); Circle().fill(red.mix(with: .black, by: 0.2)).frame(width: w * 0.08); Triangle().fill(red).rotationEffect(.degrees(-90)) }.frame(width: w * 0.4, height: h * 0.17).offset(x: w * 0.24, y: top)
        case "glasses": HStack(spacing: w * 0.05) { Circle().stroke(.black, lineWidth: w * 0.028); Circle().stroke(.black, lineWidth: w * 0.028) }.frame(width: w * 0.57, height: w * 0.25).overlay(Rectangle().fill(.black).frame(width: w * 0.06, height: w * 0.026)).offset(y: -h * 0.04)
        case "headphones": ZStack { Arc(up: true).stroke(Color(white: 0.16), style: .init(lineWidth: w * 0.06, lineCap: .round)).frame(width: w * 1.04, height: h * 0.34).offset(y: top); HStack(spacing: w * 0.92) { Capsule(); Capsule() }.foregroundStyle(red).frame(width: w * 1.16, height: h * 0.34).offset(y: -h * 0.1) }
        default: EmptyView() }
    }
    private struct Arc: Shape { var up: Bool; func path(in r: CGRect) -> Path { var p = Path(); let a = up ? r.maxY : r.minY, b = up ? r.minY - r.height : r.maxY + r.height; p.move(to: .init(x: r.minX, y: a)); p.addQuadCurve(to: .init(x: r.maxX, y: a), control: .init(x: r.midX, y: b)); return p } }
    private struct Triangle: Shape { func path(in r: CGRect) -> Path { var p = Path(); p.move(to: .init(x: r.midX, y: r.minY)); p.addLine(to: .init(x: r.maxX, y: r.maxY)); p.addLine(to: .init(x: r.minX, y: r.maxY)); p.closeSubpath(); return p } }
    private struct Crown: Shape { func path(in r: CGRect) -> Path { var p = Path(); p.move(to: .init(x: r.minX, y: r.maxY)); for (x, y) in [(0.0, 0.15), (0.25, 0.6), (0.5, 0.0), (0.75, 0.6), (1.0, 0.15), (1.0, 1.0)] { p.addLine(to: .init(x: r.minX + r.width * x, y: r.minY + r.height * y)) }; p.closeSubpath(); return p } }
}
/// Notchi with the current mood.
struct Notchi: View {
    var size: CGFloat, live = false
    @EnvironmentObject var pet: PetService
    @EnvironmentObject var prefs: Prefs
    @EnvironmentObject var power: PowerService
    @EnvironmentObject var spotify: PlayerService
    @EnvironmentObject var stats: Stats
    @EnvironmentObject var claude: ClaudeService
    @State private var look = CGSize.zero
    static func mood(_ m: AppModel) -> PetService.Mood { PetService.mood(burst: m.pet.burst, battery: m.power.now, cpu: m.stats.now.cpu, playing: m.spotify.isPlaying, hour: Calendar.current.component(.hour, from: .now), busy: m.claude.active != nil) }
    var body: some View {
        PetFace(mood: Self.mood(.shared), size: size, color: Color(hex: prefs.c.petColor), hat: prefs.c.petHat, look: look, moves: live && prefs.c.petMoves)
            .contentShape(Rectangle())
            .onContinuousHover { p in if case .active(let q) = p { look = .init(width: max(-1, min(1, (q.x / (size * 1.3) - 0.5) * 2)), height: max(-1, min(1, (q.y / (size * 1.19) - 0.5) * 2))) } else { look = .zero } }
            .onTapGesture { pet.pet() }.animation(.snappy, value: look)
            .accessibilityElement().accessibilityLabel(prefs.c.petName + " " + T(Self.mood(.shared).words)).accessibilityAddTraits(.isButton)
    }
}
struct PetPage: View {
    @EnvironmentObject var prefs: Prefs
    @EnvironmentObject var pet: PetService
    @EnvironmentObject var stats: Stats
    @EnvironmentObject var spotify: PlayerService
    private let colors = ["#74B8FF", "#7CF5C9", "#FFB52E", "#FF8FA3", "#B79CFF", "#F2EDE4"]
    var body: some View {
        HStack(spacing: 24) {
            Notchi(size: 124, live: true).frame(width: 190)
            VStack(alignment: .leading, spacing: 12) {
                TextField("", text: $prefs.c.petName).font(.ui(size: 18, weight: .semibold)).field(34).accessibilityLabel(T("Name"))
                Text(T(Notchi.mood(.shared).words)).foregroundStyle(Ink.second)
                HStack(spacing: 8) { ForEach(colors, id: \.self) { c in Button { prefs.c.petColor = c } label: { Circle().fill(Color(hex: c)).frame(width: 22, height: 22).overlay(Circle().strokeBorder(Ink.text, lineWidth: prefs.c.petColor == c ? 2 : 0).padding(-3)).padding(3) }.buttonStyle(.plain).accessibilityLabel(c) } }
                HStack(spacing: 4) { ForEach(PetFace.hats, id: \.self) { h in Button { prefs.c.petHat = h } label: { PetFace(mood: .awake, size: 24, color: Color(hex: prefs.c.petColor), hat: h).frame(width: 34, height: 36).card(prefs.c.petHat == h) }.buttonStyle(.plain).accessibilityLabel(T(h)) } }
            }
        }.padding(.init(top: 6, leading: 22, bottom: 18, trailing: 22)).frame(maxHeight: .infinity).onAppear { stats.watch(true) }.onDisappear { stats.watch(false) }
    }
}
