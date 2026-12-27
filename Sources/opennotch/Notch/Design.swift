import SwiftUI

extension NSColor {
    convenience init?(hex: String) {
        let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# ")); guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat(v >> 16) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
    var hex: String { let c = usingColorSpace(.sRGB) ?? .white; func b(_ v: CGFloat) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }; return String(format: "#%02X%02X%02X", b(c.redComponent), b(c.greenComponent), b(c.blueComponent)) }
}
extension Font {
    /// opennotch's own text and symbols, which follow the sizes chosen in Settings.
    static func ui(size: CGFloat, weight: Font.Weight? = nil, design: Font.Design? = nil) -> Font { .system(size: size * Ink.look.textSize, weight: weight, design: design) }
    static func icon(size: CGFloat, weight: Font.Weight? = nil, design: Font.Design? = nil) -> Font { .system(size: size * Ink.look.iconSize, weight: weight, design: design) }
}
extension Color { init(hex: String) { self.init(nsColor: NSColor(hex: hex) ?? .white) } }

/// The colours of the look in use. Status colours turn darker on a light look so they stay readable.
enum Ink {
    nonisolated(unsafe) static var look = Look() { didSet { guard look != oldValue else { return }; light = look.isLight; text = Color(hex: look.text); accent = Color(hex: look.accent); inverse = light ? Color(hex: look.one) : Color(red: 0.09, green: 0.07, blue: 0.12) } }
    nonisolated(unsafe) static private(set) var light = false
    nonisolated(unsafe) static private(set) var text = Color.white
    nonisolated(unsafe) static private(set) var accent = Color(hex: "#74B8FF")
    nonisolated(unsafe) static private(set) var inverse = Color(red: 0.09, green: 0.07, blue: 0.12)
    private static func pick(_ dark: (Double, Double, Double), _ onLight: (Double, Double, Double)) -> Color { let c = light ? onLight : dark; return Color(red: c.0, green: c.1, blue: c.2) }
    static var amber: Color { pick((1, 0.71, 0.18), (0.68, 0.40, 0)) }
    static var blue: Color { pick((0.455, 0.72, 1), (0.05, 0.38, 0.78)) }
    static var red: Color { pick((1, 0.41, 0.38), (0.78, 0.13, 0.11)) }
    static var green: Color { pick((0.435, 0.878, 0.56), (0.07, 0.47, 0.22)) }
    static var sun: Color { pick((1, 0.84, 0.42), (0.66, 0.43, 0)) }
    static var coral: Color { pick((1, 0.615, 0.48), (0.76, 0.30, 0.16)) }
    static var second: Color { text.opacity(0.74) }
    static var third: Color { text.opacity(0.6) }
    static var fill: Color { text.opacity(light ? 0.09 : 0.13) }
    static var line: Color { text.opacity(0.14) }
}

/// Flares out of the screen's top edge, stands straight, or floats as an island.
struct NotchShape: InsettableShape {
    var form = NotchForm.flared, flare: CGFloat = 14, radius: CGFloat = 30, inset: CGFloat = 0
    func inset(by a: CGFloat) -> NotchShape { var s = self; s.inset += a; return s }
    var animatableData: AnimatablePair<CGFloat, CGFloat> { get { .init(flare, radius) } set { flare = newValue.first; radius = newValue.second } }
    func path(in full: CGRect) -> Path {
        if form == .island { return RoundedRectangle(cornerRadius: min(radius, full.height / 2), style: .continuous).inset(by: inset).path(in: full) }
        let r = CGRect(x: full.minX + inset, y: full.minY, width: full.width - inset * 2, height: full.height - inset)
        if form == .plain { return UnevenRoundedRectangle(bottomLeadingRadius: min(radius, r.height / 2), bottomTrailingRadius: min(radius, r.height / 2), style: .continuous).path(in: r.insetBy(dx: flare, dy: 0)) }
        let f = flare, q = max(0, min(radius, r.height - f)), k = q * 0.36, w = r.width, h = r.height
        var p = Path(); p.move(to: .zero)
        p.addCurve(to: .init(x: f, y: f), control1: .init(x: f * 0.7, y: 0), control2: .init(x: f, y: f * 0.3))
        p.addLine(to: .init(x: f, y: h - q))
        p.addCurve(to: .init(x: f + q, y: h), control1: .init(x: f, y: h - k), control2: .init(x: f + k, y: h))
        p.addLine(to: .init(x: w - f - q, y: h))
        p.addCurve(to: .init(x: w - f, y: h - q), control1: .init(x: w - f - k, y: h), control2: .init(x: w - f, y: h - k))
        p.addLine(to: .init(x: w - f, y: f))
        p.addCurve(to: .init(x: w, y: 0), control1: .init(x: w - f, y: f * 0.3), control2: .init(x: w - f * 0.7, y: 0))
        p.closeSubpath(); return p.offsetBy(dx: r.minX, dy: r.minY)
    }
}

extension View {
    /// The look's own material. Use for the notch and the lock screen panels only, never inside another glass panel.
    @ViewBuilder func notchGlass<S: InsettableShape>(_ s: S, tint: Double? = nil, look l: Look = Ink.look, live: Bool = true) -> some View {
        let one = Color(hex: l.one), two = Color(hex: l.two)
        Group {
            switch l.fill {
            case .solid: background(s.fill(one.opacity(max(0.3, l.opacity))))
            case .gradient: background(s.fill(LinearGradient(colors: [one, two], startPoint: .topLeading, endPoint: .bottomTrailing).opacity(max(0.3, l.opacity))))
            case .glass, .clear:
                if Snapshot.asked || !live { background(s.fill(Color(red: 0.05, green: 0.06, blue: 0.13).opacity(l.fill == .clear ? 0.55 : 1))) } // glass cannot be drawn offscreen
                else { glassEffect((l.fill == .clear ? Glass.clear : .regular).tint(one.opacity(tint ?? l.opacity)), in: s) }
            }
        }
        .overlay { if l.border > 0 { s.strokeBorder(Color(hex: l.borderColor).opacity(0.85), lineWidth: l.border).allowsHitTesting(false) } }
        .shadow(color: l.glow > 0 ? Color(hex: l.accent).opacity(l.glow) : .black.opacity(l.shadow), radius: l.glow > 0 ? 12 : l.shadow > 0 ? 14 : 0, y: l.glow > 0 ? 0 : l.shadow > 0 ? 5 : 0)
    }
}

/// Claude's burst: rays of uneven length around a centre.
struct ClaudeMark: Shape {
    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY), R = min(r.width, r.height) / 2, n = 12
        let long: [CGFloat] = [1, 0.86, 0.97, 0.9, 1, 0.84, 0.98, 0.9, 0.95, 0.87, 1, 0.88], bend: [CGFloat] = [0.03, -0.05, 0.02, 0.06, -0.03, 0.04, -0.02, 0.05, -0.05, 0.02, 0.04, -0.03]
        var p = Path()
        for i in 0..<n {
            let a = CGFloat(i) / CGFloat(n) * 2 * .pi - .pi / 2 + bend[i], u = CGPoint(x: cos(a), y: sin(a)), v = CGPoint(x: -u.y, y: u.x), w = R * 0.085, e = R * 0.115, l = R * long[i]
            p.move(to: .init(x: c.x + v.x * w, y: c.y + v.y * w))
            p.addLine(to: .init(x: c.x + u.x * (l - e) + v.x * e, y: c.y + u.y * (l - e) + v.y * e))
            p.addQuadCurve(to: .init(x: c.x + u.x * (l - e) - v.x * e, y: c.y + u.y * (l - e) - v.y * e), control: .init(x: c.x + u.x * (l + e), y: c.y + u.y * (l + e)))
            p.addLine(to: .init(x: c.x - v.x * w, y: c.y - v.y * w)); p.closeSubpath()
        }
        p.addEllipse(in: .init(x: c.x - R * 0.2, y: c.y - R * 0.2, width: R * 0.4, height: R * 0.4))
        return p
    }
}
/// A page's icon at a given size; Claude and Notchi have drawings of their own.
struct PageIcon: View {
    var page: Page, size: CGFloat = 13
    var body: some View {
        switch page {
        case .claude: ClaudeMark().fill().frame(width: size * 1.15, height: size * 1.15)
        case .pet: PetMark().frame(width: size * 1.25, height: size)
        default: Image(systemName: page.icon).font(.icon(size: size, weight: .medium))
        }
    }
}
/// Notchi's outline, small enough for a tab.
struct PetMark: View {
    var body: some View { GeometryReader { g in ZStack {
        UnevenRoundedRectangle(topLeadingRadius: g.size.height * 0.12, bottomLeadingRadius: g.size.height * 0.5, bottomTrailingRadius: g.size.height * 0.5, topTrailingRadius: g.size.height * 0.12).fill()
        HStack(spacing: g.size.width * 0.2) { Circle(); Circle() }.foregroundStyle(Ink.inverse).frame(width: g.size.width * 0.56, height: g.size.height * 0.22)
    } } }
}

/// Pill or round button used across opennotch.
struct PillStyle: ButtonStyle {
    var height: CGFloat = 34, round = false, fill = Ink.fill, ink = Ink.text
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.ui(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.65).foregroundStyle(ink)
            .padding(.horizontal, round ? 0 : height * 0.46).frame(width: round ? height : nil, height: height)
            .background(Capsule().fill(fill)).overlay(Capsule().strokeBorder(Ink.text.opacity(0.16), lineWidth: 0.5))
            .contentShape(Capsule()).scaleEffect(c.isPressed ? 0.95 : 1).animation(.spring(response: 0.2), value: c.isPressed)
    }
}
/// Bare icon button with a comfortable hit area.
struct IconStyle: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.frame(minWidth: 30, minHeight: 30).contentShape(Rectangle())
            .scaleEffect(c.isPressed ? 0.88 : 1).animation(.spring(response: 0.2), value: c.isPressed)
    }
}
