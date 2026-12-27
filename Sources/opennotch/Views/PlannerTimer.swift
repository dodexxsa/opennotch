import SwiftUI

struct TimerPage: View {
    @EnvironmentObject var timer: TimerService
    @EnvironmentObject var focus: FocusService
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        VStack(spacing: 12) {
            TimerRuler()
            HStack(spacing: 8) {
                switch timer.state {
                case .idle: Button { timer.begin() } label: { Text(T("Start Timer")).font(.ui(size: 15, weight: .semibold)).padding(.horizontal, 3) }.buttonStyle(PillStyle(height: 42, fill: amberFill, ink: amberInk))
                case .running: Button(T("Pause")) { timer.pause() }.buttonStyle(PillStyle(fill: amberFill, ink: amberInk)); cancel
                case .paused: Button(T("Resume")) { timer.resume() }.buttonStyle(PillStyle(fill: amberFill, ink: amberInk)); cancel
                case .finished:
                    Button(T("Done")) { timer.cancel() }.buttonStyle(PillStyle(fill: amberFill, ink: amberInk))
                    Button(T("+5 min")) { timer.extend() }.buttonStyle(PillStyle())
                }
                Spacer(minLength: 0)
                Text(timer.text).font(.ui(size: 46, weight: .light)).monospacedDigit().foregroundStyle(Ink.amber)
                    .opacity(timer.state == .paused ? 0.6 : 1).fixedSize().accessibilityLabel(T("Timer, %@ left", timer.text))
            }.frame(height: 46)
            HStack(spacing: 12) {
                Image(systemName: "target").foregroundStyle(Ink.accent)
                if focus.phase == .off {
                    Text(T("Focus")).fontWeight(.semibold); Text("\(prefs.c.work) / \(prefs.c.rest) \(T("min")) × \(prefs.c.rounds)").foregroundStyle(Ink.second).monospacedDigit(); Spacer()
                    if focus.today > 0 { Text(T("%@ today", "\(focus.today)")).foregroundStyle(Ink.second) }
                    TextButton("Start focus") { focus.begin() }
                } else {
                    Text(T(focus.phase.label)).fontWeight(.semibold)
                    HStack(spacing: 5) { ForEach(1...max(1, prefs.c.rounds), id: \.self) { i in Circle().fill(Ink.accent.opacity(i < focus.round || (i == focus.round && focus.phase != .work) ? 1 : 0.28)).overlay { if i == focus.round, focus.phase == .work { Circle().strokeBorder(Ink.accent, lineWidth: 1.5) } }.frame(width: 9, height: 9) } }.accessibilityLabel(T("Round %@", "\(focus.round)"))
                    Spacer(); TextButton("Skip") { focus.skip() }; TextButton("Stop") { focus.stop() }
                }
            }.frame(height: 28)
        }.padding(.horizontal, 26).padding(.top, 12)
    }
    private var cancel: some View { Button(T("Cancel")) { timer.cancel() }.buttonStyle(PillStyle()) }
    private var amberFill: Color { Color(red: 1, green: 0.6, blue: 0.08).opacity(0.28) }
    private var amberInk: Color { Ink.light ? Ink.amber : Color(red: 1, green: 0.776, blue: 0.36) }
}

/// The amber ruler. Click, drag, scroll or use the arrow keys to choose; it counts down while the timer runs.
struct TimerRuler: View {
    @EnvironmentObject var timer: TimerService
    var body: some View {
        let idle = timer.state == .idle, pos = TimerScale.position(of: timer.remaining / 60)
        GeometryReader { g in
            let step = (g.size.width - 4) / CGFloat(TimerScale.last)
            ZStack(alignment: .topLeading) {
                Canvas { c, size in
                    for i in 0...TimerScale.last {
                        let on = Double(i) <= pos + 0.5
                        c.fill(Path(roundedRect: .init(x: 2 + CGFloat(i) * step - 1.6, y: 20, width: 3.2, height: 36), cornerRadius: 1.6), with: .color(Ink.amber.opacity(on ? 1 : 0.3)))
                    }
                    for (i, t) in TimerScale.labels {
                        let on = Double(i) <= pos + 0.5, x = 2 + CGFloat(i) * step
                        c.draw(Text(t).font(.ui(size: 12.5, weight: .semibold, design: .rounded)).foregroundStyle(on ? Ink.amber : Ink.amber.opacity(0.72)),
                               at: .init(x: x, y: 14), anchor: i == 0 ? .bottomLeading : i == TimerScale.last ? .bottomTrailing : .bottom)
                    }
                }
                Pointer().fill(Ink.amber).frame(width: 15, height: 12).offset(x: 2 + pos * step - 7.5, y: 61).animation(.snappy(duration: 0.16), value: pos)
                if idle { RulerInput(step: step, value: timer.duration / 60) { m in timer.duration = m * 60 } }
            }
        }
        .frame(height: 75)
        .accessibilityElement(children: .ignore).accessibilityLabel("Timer length").accessibilityValue("\(timer.text)")
        .accessibilityAdjustableAction { d in
            guard idle else { return }
            timer.duration = RulerInput.stepped(timer.duration / 60, by: d == .increment ? 1 : -1) * 60 }
    }
}
private struct Pointer: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path(); let q: CGFloat = 1.5
        p.move(to: .init(x: r.midX - 0.5, y: r.minY)); p.addLine(to: .init(x: r.midX + 0.5, y: r.minY))
        p.addLine(to: .init(x: r.maxX - 0.4, y: r.maxY - q)); p.addQuadCurve(to: .init(x: r.maxX - q, y: r.maxY), control: .init(x: r.maxX, y: r.maxY))
        p.addLine(to: .init(x: r.minX + q, y: r.maxY)); p.addQuadCurve(to: .init(x: r.minX + 0.4, y: r.maxY - q), control: .init(x: r.minX, y: r.maxY))
        p.closeSubpath(); return p
    }
}
/// Mouse, scroll and arrow keys for the ruler. AppKit, because SwiftUI has no scroll events for plain views.
struct RulerInput: NSViewRepresentable {
    var step: CGFloat, value: Double, set: (Double) -> Void
    /// Always one minute at a time.
    static func stepped(_ m: Double, by n: Int) -> Double { TimerScale.whole(m.rounded() + Double(n)) }
    static func snapped(x: CGFloat, step: CGFloat) -> Double { TimerScale.whole(TimerScale.minutes(at: (x - 2) / step)) }
    func makeNSView(context: Context) -> Catcher { Catcher() }
    func updateNSView(_ v: Catcher, context: Context) { v.input = self }

    final class Catcher: NSView {
        var input: RulerInput?, scrolled: CGFloat = 0
        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { true }
        override var needsPanelToBecomeKey: Bool { true }
        override var focusRingType: NSFocusRingType { get { .none } set {} }
        override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
        private func apply(_ m: Double) {
            guard let i = input, m != i.value else { return }
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now); i.set(m)
        }
        private func point(_ e: NSEvent) { if let i = input { apply(RulerInput.snapped(x: convert(e.locationInWindow, from: nil).x, step: i.step)) } }
        override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(self); point(e) }
        override func mouseDragged(with e: NSEvent) { point(e) }
        override func scrollWheel(with e: NSEvent) {
            guard let i = input else { return }
            if e.phase == .began { scrolled = 0 }
            let d = abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) ? -e.scrollingDeltaX : e.scrollingDeltaY
            scrolled += e.hasPreciseScrollingDeltas ? d / 14 : d
            let n = Int(scrolled); if n != 0 { scrolled -= CGFloat(n); apply(RulerInput.stepped(i.value, by: n)) }
        }
        override func keyDown(with e: NSEvent) {
            guard let i = input else { return }
            switch e.specialKey {
            case .rightArrow?, .upArrow?: apply(RulerInput.stepped(i.value, by: 1))
            case .leftArrow?, .downArrow?: apply(RulerInput.stepped(i.value, by: -1))
            default: super.keyDown(with: e)
            }
        }
        override func viewWillMove(toWindow w: NSWindow?) { if w == nil, window?.firstResponder === self { NotchKeyboard.release() } }
    }
}

/// The notch borrows the keyboard only while something in it is being typed into.
@MainActor enum NotchKeyboard {
    static var panel: NotchPanel? { NSApp.windows.lazy.compactMap { $0 as? NotchPanel }.first }
    static func take() { panel?.makeKey() }
    /// Gives typing back to the app in front. A nonactivating panel only lets go when it is ordered out, so do that and return at once.
    static func release() {
        guard let p = panel, p.isKeyWindow else { return }
        DispatchQueue.main.async { guard p.isKeyWindow else { return }; p.makeFirstResponder(nil); p.orderOut(nil); p.orderFrontRegardless() }
    }
}
