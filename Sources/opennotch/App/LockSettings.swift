import SwiftUI

struct SizesPane: View {
    @EnvironmentObject var prefs: Prefs
    private func size(_ k: String) -> Binding<Double> { .init(get: { prefs.mode.sizes[k] ?? 1 }, set: { prefs.mode.sizes[k] = $0 == 1 ? nil : $0 }) }
    private func popup(_ e: Event) -> Binding<Double> { .init(get: { prefs.mode.style(e).size }, set: { v in prefs.change(e) { $0.size = v } }) }
    var body: some View {
        Form {
            Section { Slide("The whole notch", $prefs.mode.look.scale, 0.7...1.6, step: 0.05); Slide("Text", $prefs.mode.look.textSize, 0.85...1.25, step: 0.01); Slide("Icons", $prefs.mode.look.iconSize, 0.8...1.3, step: 0.01) } footer: { Text(T("Parts stop growing where they would no longer fit on your screen.")) }
            Section(T("Closed notch")) {
                Slide("What is inside", size("closed"), 0.6...1.8, step: 0.05); Slide("Height", $prefs.mode.look.closedHeight, 20...60, step: 1) { "\(Int($0)) pt" }
                Slide("Width", $prefs.mode.look.closedWidth, 0...600, step: 2) { $0 < 100 ? T("Automatic") : "\(Int($0)) pt" }
            }
            Section(T("Open notch")) { Slide("Tabs at the top", size("tabs"), 0.6...1.8, step: 0.05); ForEach(Page.allCases) { p in Slide(p.label, size("page.\(p.rawValue)"), 0.6...1.8, step: 0.05) } }
            Section(T("Home blocks")) { ForEach(Array(prefs.mode.home.enumerated()), id: \.offset) { r, row in ForEach(row) { b in
                Slide(b.kind.label, .init(get: { b.zoom }, set: { v in if let i = prefs.mode.home[safe: r]?.firstIndex(where: { $0.id == b.id }) { prefs.mode.home[r][i].zoom = v } }), 0.7...1.6, step: 0.05) } } }
            Section(T("Pop-ups")) { Slide("All of them", .init(get: { prefs.mode.style(.volume).size }, set: { v in prefs.changeAll { $0.size = v } }), 0.6...1.8, step: 0.05); ForEach(Event.allCases) { e in Slide(e.label, popup(e), 0.6...1.8, step: 0.05) } }
            Section(T("While dragging")) { Slide("Places to drop files", size("drop"), 0.6...1.8, step: 0.05); Slide("Window layouts", size("snap"), 0.6...1.8, step: 0.05) }
            Section(T("Lock screen")) { Slide("Lyrics", $prefs.c.lock.lyrics, 0.6...1.6, step: 0.05); ForEach(LockKind.allCases) { k in Slide(k.label, .init(get: { prefs.c.lock.piece(k).scale }, set: { v in prefs.c.lock.change(k) { $0.scale = v } }), 0.6...2, step: 0.05) } }
            Section { Button(T("Everything back to 100%")) {
                var m = prefs.mode; m.sizes = [:]; m.look.scale = 1; m.look.textSize = 1; m.look.iconSize = 1; m.look.closedWidth = 0; m.look.closedHeight = Look.named(m.look.preset).closedHeight
                for r in m.home.indices { for i in m.home[r].indices { m.home[r][i].zoom = 1 } }; for k in m.popups.keys { m.popups[k]?.size = 1 }
                prefs.mode = m; var l = prefs.c.lock; l.lyrics = 1; for k in LockKind.allCases { l.change(k) { $0.scale = 1 } }; prefs.c.lock = l } }
        }
    }
}

struct LockPane: View {
    @EnvironmentObject var prefs: Prefs
    @StateObject private var ui = LockUI()
    @State private var chosen = LockKind.player
    @State private var from: CGPoint?
    var body: some View {
        let p = prefs.c.lock.piece(chosen)
        Form {
            Section { FeatureToggle(.lock); editor; HStack { Picker(T("Player shown"), selection: $ui.mode) { Text(T("Small")).tag(LockMode.compact); Text(T("Big")).tag(LockMode.big); Text(T("Lyrics")).tag(LockMode.lyrics) }.pickerStyle(.segmented).frame(maxWidth: 320); Spacer(); Button(T("Try it full screen")) { LockShow.show() } } }
                footer: { Text(T("Drag a piece to move it. The pale clock, picture and password field belong to macOS and cannot be changed; the lowest part stays free for them.")) }
            Section(T("Pieces")) { LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 8)], spacing: 8) { ForEach(LockKind.allCases) { k in
                HStack(spacing: 8) { Toggle("", isOn: .init(get: { prefs.c.lock.piece(k).on }, set: { v in prefs.c.lock.change(k) { $0.on = v }; chosen = k })).labelsHidden().accessibilityLabel(T(k.label)); Button { chosen = k } label: { Label(T(k.label), systemImage: k.icon).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain) }
                    .padding(8).background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(k == chosen ? AnyShapeStyle(Color.accentColor.opacity(0.2)) : AnyShapeStyle(.quaternary.opacity(0.5)))) } } }
            Section(T(chosen.label)) {
                Slide("Size", change(\.scale), 0.6...2, step: 0.05); Slide("Across", change(\.x), 0...1); Slide("Down", change(\.y), 0...1)
                Toggle(T("Panel behind it"), isOn: .init(get: { !p.plain }, set: { v in prefs.c.lock.change(chosen) { $0.plain = !v } }))
                own("Own text colour", \.text, prefs.c.lock.ownLook ? prefs.c.lock.look.text : prefs.mode.look.text); if !p.plain { own("Own panel colour", \.back, prefs.c.lock.ownLook ? prefs.c.lock.look.one : prefs.mode.look.one) }
                if chosen == .note { TextField(T("Text"), text: $prefs.c.lock.note, prompt: Text(T("If found, please call…"))) }
                if chosen == .weather { Toggle(T("Short version"), isOn: $prefs.c.lock.pill) }
                if chosen == .player { Picker(T("Starts as"), selection: $prefs.c.lock.start) { Text(T("Small")).tag("compact"); Text(T("Big")).tag("big"); Text(T("Lyrics")).tag("lyrics") }; Slide("Lyrics size", $prefs.c.lock.lyrics, 0.6...1.6, step: 0.05) }
                Button(T("Back to the original")) { if let u = LockStyle.usual.first(where: { $0.kind == chosen }) { prefs.c.lock.change(chosen) { $0 = u; $0.on = p.on } } }
            }
            Section { Toggle(T("Show names of events, to-dos and files"), isOn: $prefs.c.lock.names); Toggle(T("Show the notch too"), isOn: $prefs.c.lock.notch); Slide("Corners", $prefs.c.lock.corners, 0...1.6, step: 0.05) } header: { Text(T("All pieces")) } footer: { Text(T("Anyone near your Mac can read the lock screen, so names are hidden until you switch them on.")) }
            Section(T("Look")) {
                Toggle(T("A look of its own"), isOn: $prefs.c.lock.ownLook)
                if prefs.c.lock.ownLook {
                    Picker(T("Start from"), selection: .init(get: { prefs.c.lock.look.preset }, set: { prefs.c.lock.look = Look.named($0) })) { ForEach(Look.presets, id: \.preset) { Text(T($0.preset)).tag($0.preset) } }
                    Choose("Type", $prefs.c.lock.look.fill) { $0.label }; Shade(T("Colour"), selection: $prefs.c.lock.look.one.color, supportsOpacity: false)
                    if prefs.c.lock.look.fill == .gradient { Shade(T("Second colour"), selection: $prefs.c.lock.look.two.color, supportsOpacity: false) }
                    Slide("Strength", $prefs.c.lock.look.opacity, 0.1...1); Shade(T("Text"), selection: $prefs.c.lock.look.text.color, supportsOpacity: false); Shade(T("Accent"), selection: $prefs.c.lock.look.accent.color, supportsOpacity: false)
                    Choose("Letters", $prefs.c.lock.look.font) { $0.label }; Slide("Border", $prefs.c.lock.look.border, 0...4, step: 0.2) { String(format: "%.1f pt", $0) }
                    if prefs.c.lock.look.border > 0 { Shade(T("Border colour"), selection: $prefs.c.lock.look.borderColor.color, supportsOpacity: false) }; Slide("Glow", $prefs.c.lock.look.glow, 0...1); Slide("Shadow", $prefs.c.lock.look.shadow, 0...1)
                }
            }
            Section { Button(T("Reset the lock screen")) { prefs.c.lock = LockStyle(); ui.mode = .compact } }
        }.onAppear { ui.mode = prefs.c.lock.startMode }.onChange(of: prefs.c.lock.start) { ui.mode = prefs.c.lock.startMode }
    }
    private func change(_ k: WritableKeyPath<LockPiece, Double>) -> Binding<Double> { .init(get: { prefs.c.lock.piece(chosen)[keyPath: k] }, set: { v in prefs.c.lock.change(chosen) { $0[keyPath: k] = v } }) }
    @ViewBuilder private func own(_ t: String, _ k: WritableKeyPath<LockPiece, String>, _ usual: String) -> some View {
        let v = prefs.c.lock.piece(chosen)[keyPath: k]
        HStack { Toggle(T(t), isOn: .init(get: { !v.isEmpty }, set: { on in prefs.c.lock.change(chosen) { $0[keyPath: k] = on ? usual : "" } })); if !v.isEmpty { Shade("", selection: .init(get: { Color(hex: v) }, set: { n in prefs.c.lock.change(chosen) { $0[keyPath: k] = NSColor(n).hex } }), supportsOpacity: false).labelsHidden().accessibilityLabel(T(t)) } }
    }
    private var editor: some View {
        let screen = AppModel.shared.screen.frame.size
        return GeometryReader { g in
            let k = g.size.width / screen.width
            ZStack(alignment: .topLeading) {
                LockStage(screen: screen).environmentObject(ui).allowsHitTesting(false).scaleEffect(k, anchor: .topLeading).frame(width: g.size.width, height: screen.height * k, alignment: .topLeading)
                ForEach(LockKind.allCases.filter { prefs.c.lock.piece($0).on && !prefs.c.lock.hidden($0, ui.mode, screen) }) { kind in
                    let r = prefs.c.lock.rect(kind, ui.mode, screen)
                    RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.white, lineWidth: kind == chosen ? 2 : 0).background(Color.white.opacity(0.001)).frame(width: r.width * k, height: r.height * k).offset(x: r.minX * k, y: r.minY * k)
                        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("lock")).onChanged { v in
                            chosen = kind; let p = prefs.c.lock.piece(kind); if from == nil { from = .init(x: p.x, y: p.y) }
                            guard let f = from, abs(v.translation.width) + abs(v.translation.height) > 2 else { return }
                            var x = f.x + v.translation.width / g.size.width; if abs(x - 0.5) < 0.012 { x = 0.5 } // holds on to the middle
                            prefs.c.lock.change(kind) { $0.x = min(1, max(0, x)); $0.y = min(1, max(0, f.y + v.translation.height / (screen.height * k))) }
                        }.onEnded { _ in from = nil }).accessibilityLabel(T(kind.label))
                }
            }.coordinateSpace(.named("lock"))
        }.aspectRatio(screen.width / screen.height, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
