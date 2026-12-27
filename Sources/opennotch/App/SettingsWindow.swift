import SwiftUI
import UniformTypeIdentifiers
import ServiceManagement
import Carbon.HIToolbox

enum SettingsTab: String, CaseIterable, Identifiable { case modes, look, sizes, closed, lock, layout, popups, notify, music, alerts, tools, downloads, snapping, pet, permissions, general
    var id: String { rawValue }
    var label: String { switch self { case .modes: "Modes"; case .look: "Look"; case .sizes: "Sizes"; case .lock: "Lock screen"; case .closed: "Closed notch"; case .layout: "Pages and home"; case .popups: "Pop-ups"; case .notify: "Custom notifications"; case .music: "Music"; case .alerts: "Alerts"; case .tools: "Tools"; case .downloads: "Downloads"; case .snapping: "Window snapping"; case .pet: "Notchi"; case .permissions: "Permissions"; case .general: "General" } }
    var icon: String { switch self { case .modes: "square.stack.3d.up.fill"; case .look: "paintbrush.fill"; case .sizes: "arrow.up.left.and.arrow.down.right"; case .lock: "lock.fill"; case .closed: "rectangle.topthird.inset.filled"; case .layout: "rectangle.3.group.fill"; case .popups: "bubble.middle.top.fill"; case .notify: "bell.badge.fill"; case .music: "music.note"; case .alerts: "bell.fill"; case .tools: "wrench.and.screwdriver.fill"; case .downloads: "arrow.down.circle.fill"; case .snapping: "rectangle.split.2x1.fill"; case .pet: "face.smiling.inverse"; case .permissions: "hand.raised.fill"; case .general: "gearshape.fill" } } }

/// Ordinary windows of an app that has no Dock icon.
@MainActor final class AppWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    var closed: () -> Void = {}
    var visible: Bool { window?.isVisible ?? false }
    func show<V: View>(_ title: String, _ size: CGSize, resizable: Bool = true, _ v: V) {
        if window == nil {
            let w = NSWindow(contentRect: .init(origin: .zero, size: size), styleMask: resizable ? [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView] : [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false; w.delegate = self; w.title = title; w.contentView = NSHostingView(rootView: v); w.center(); w.titlebarAppearsTransparent = !resizable; window = w
        }
        AppModel.shared.notch.holdOpen = false; AppModel.shared.notch.close(); NSApp.activate(); window?.makeKeyAndOrderFront(nil); SamplerGuard.shared.watch()
    }
    func close() { window?.close() }
    func windowWillClose(_ n: Notification) { window?.contentView = nil; window = nil; Prefs.shared.saveNow(); closed() }
}
@MainActor enum SettingsWindow {
    final class Choice: ObservableObject { @Published var tab: SettingsTab? = .modes }
    static let choice = Choice(), window = AppWindow()
    static func show(_ t: SettingsTab? = nil) { if let t { choice.tab = t }; window.show("opennotch", .init(width: 860, height: 620), SettingsView(choice: choice).inject(.shared)) }
}
struct SettingsView: View {
    @ObservedObject var choice: SettingsWindow.Choice
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        NavigationSplitView {
            List(SettingsTab.allCases, selection: $choice.tab) { t in Label(T(t.label), systemImage: t.icon).tag(t) }.navigationSplitViewColumnWidth(200)
        } detail: {
            SettingsPane(tab: choice.tab ?? .modes).navigationTitle(T((choice.tab ?? .modes).label))
                .navigationSubtitle([.look, .sizes, .closed, .layout, .popups].contains(choice.tab) ? T("For the mode %@", T(prefs.mode.name)) : "")
        }.frame(minWidth: 760, minHeight: 480)
    }
}
struct SettingsPane: View {
    var tab: SettingsTab
    var body: some View {
        Group { switch tab { case .modes: ModesPane(); case .look: LookPane(); case .sizes: SizesPane(); case .lock: LockPane(); case .closed: ClosedPane(); case .layout: LayoutPane(); case .popups: PopupsPane(); case .notify: NotifyPane(); case .music: MusicPane(); case .alerts: AlertsPane(); case .tools: ToolsPane(); case .downloads: DownloadsPane(); case .snapping: SnapPane(); case .pet: PetPane(); case .permissions: Form { PermissionList() }; case .general: GeneralPane() } }
            .formStyle(.grouped)
    }
}

// MARK: Small pieces

extension Binding where Value == String {
    /// A colour stored as "#RRGGBB".
    var color: Binding<Color> { Binding<Color>(get: { Color(hex: wrappedValue) }, set: { wrappedValue = NSColor($0).hex }) }
}
struct FeatureToggle: View {
    var f: Feature
    @EnvironmentObject var prefs: Prefs
    init(_ f: Feature) { self.f = f }
    var body: some View { Toggle(T(f.label), isOn: Binding(get: { prefs.c.has(f) }, set: { on in prefs.c.off.removeAll { $0 == f }; if !on { prefs.c.off.append(f) } })) }
}
struct Choose<V: Hashable & CaseIterable & RawRepresentable>: View where V.AllCases: RandomAccessCollection, V.RawValue == String {
    var title: String, value: Binding<V>, name: (V) -> String
    init(_ t: String, _ v: Binding<V>, _ n: @escaping (V) -> String) { title = t; value = v; name = n }
    var body: some View { Picker(T(title), selection: value) { ForEach(Array(V.allCases), id: \.self) { Text(T(name($0))).tag($0) } } }
}
/// Shows every step at once but passes on at most ten a second, because each one redraws the whole notch.
struct Shade: View {
    var title: String, selection: Binding<Color>
    @State private var live: Color?
    @State private var pace = Throttle(0.1)
    init(_ t: String, selection: Binding<Color>, supportsOpacity: Bool = false) { title = t; self.selection = selection }
    var body: some View {
        ColorPicker(title, selection: Binding(get: { live ?? selection.wrappedValue }, set: { v in
            live = v; pace.run { if NSColor(v).hex != NSColor(selection.wrappedValue).hex { selection.wrappedValue = v }; if live == v { live = nil } }
        }), supportsOpacity: false)
    }
}
struct Slide: View {
    var title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, show: (Double) -> String
    @State private var live: Double?
    @State private var pace = Throttle(0.1)
    init(_ t: String, _ v: Binding<Double>, _ r: ClosedRange<Double>, step: Double = 0.01, _ s: @escaping (Double) -> String = { "\(Int(($0 * 100).rounded()))%" }) { title = t; value = v; range = r; self.step = step; show = s }
    var body: some View { LabeledContent(T(title)) { HStack { Slider(value: Binding(get: { live ?? value.wrappedValue }, set: { let v = ($0 / step).rounded() * step; guard abs(v - (live ?? value.wrappedValue)) > 1e-9 else { return }
        live = v; pace.run { if abs(v - value.wrappedValue) > 1e-9 { value.wrappedValue = v }; if live == v { live = nil } } }), in: range).frame(width: 200); Text(show(live ?? value.wrappedValue)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.6).frame(width: 68, alignment: .trailing) } } }
}
@MainActor enum Pick {
    static func app(_ done: @escaping (Bundle, URL) -> Void) { let p = NSOpenPanel(); p.directoryURL = URL(fileURLWithPath: "/Applications"); p.allowedContentTypes = [.application]; p.allowsMultipleSelection = true; p.prompt = T("Add"); p.begin { if $0 == .OK { for u in p.urls { if let b = Bundle(url: u) { done(b, u) } } } } }
    static func name(_ id: String) -> String { id == "com.valvesoftware.steam.game" ? T("Any Steam game") : NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? id.split(separator: ".").last.map(String.init) ?? id }
}
struct AppList: View {
    var title: String, ids: Binding<[String]>, steam = false
    var body: some View {
        LabeledContent(T(title)) { VStack(alignment: .trailing, spacing: 6) {
            ForEach(ids.wrappedValue, id: \.self) { id in HStack { Text(Pick.name(id)); Button { ids.wrappedValue.removeAll { $0 == id } } label: { Image(systemName: "minus.circle.fill") }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(T("Remove")) } }
            HStack { if steam, !ids.wrappedValue.contains("com.valvesoftware.steam.game") { Button(T("Any Steam game")) { ids.wrappedValue.append("com.valvesoftware.steam.game") } }
                Button(T("Add app…")) { Pick.app { b, _ in if let i = b.bundleIdentifier, !ids.wrappedValue.contains(i) { ids.wrappedValue.append(i) } } } } } }
    }
}

// MARK: Modes

private let modeIcons = ["sun.max.fill", "house.fill", "gamecontroller.fill", "graduationcap.fill", "briefcase.fill", "popcorn.fill", "moon.fill", "play.rectangle.fill", "star.fill", "heart.fill", "book.fill", "dumbbell.fill", "airplane", "music.note", "paintpalette.fill", "cup.and.saucer.fill", "laptopcomputer"]
struct ModeGrid: View {
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 10)], spacing: 10) { ForEach(prefs.c.modes) { m in
            let on = prefs.mode.id == m.id
            Button { prefs.pick(m.id) } label: { VStack(spacing: 7) { Image(systemName: m.icon).font(.system(size: 20)).frame(height: 24); Text(T(m.name)).fontWeight(.medium).lineLimit(1) }.frame(maxWidth: .infinity).padding(.vertical, 12).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(on ? AnyShapeStyle(Color.accentColor.opacity(0.22)) : AnyShapeStyle(.quaternary.opacity(0.5)))).overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.accentColor, lineWidth: on ? 2 : 0)).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
        } }
    }
}
private struct ModesPane: View {
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        Form {
            Section { ModeGrid() } footer: { Text(T("A mode holds its own look, pages, home, closed notch and pop-ups. Everything under Look, Closed notch, Pages and home, and Pop-ups changes the mode in use.")) }
            Section(T("This mode")) {
                TextField(T("Name"), text: $prefs.mode.name)
                Picker(T("Icon"), selection: $prefs.mode.icon) { ForEach(Array(Set(modeIcons + [prefs.mode.icon])).sorted(), id: \.self) { Image(systemName: $0).tag($0) } }
                Toggle(T("Hide song titles, event names, clipboard and notes"), isOn: $prefs.mode.hideNames); Toggle(T("Keep the Mac awake"), isOn: $prefs.mode.awake); Toggle(T("Window snapping"), isOn: $prefs.mode.snapping)
                HStack {
                    Button(T("Copy this mode")) { var m = prefs.mode; m.id = UUID().uuidString; m.name = T("%@ copy", T(m.name)); m.triggers = .init(); prefs.c.modes.append(m); prefs.pick(m.id) }
                    if let p = Mode.presets.first(where: { $0.preset == prefs.mode.preset }) { Button(T("Reset this mode")) { var n = p; n.id = prefs.mode.id; n.name = prefs.mode.name; prefs.mode = n } }
                    Spacer(); Button(T("Delete"), role: .destructive) { let id = prefs.mode.id; prefs.automatic = nil; prefs.c.modes.removeAll { $0.id == id }; prefs.pick(prefs.c.modes[0].id) }.disabled(prefs.c.modes.count < 2)
                }
            }
            Section(T("Switch to it by itself")) {
                Toggle(T("On"), isOn: $prefs.mode.triggers.on)
                if prefs.mode.triggers.on {
                    AppList(title: "While one of these is in front", ids: $prefs.mode.triggers.apps, steam: true)
                    Toggle(T("At certain times"), isOn: $prefs.mode.triggers.timed)
                    if prefs.mode.triggers.timed { DatePicker(T("From"), selection: clock($prefs.mode.triggers.from), displayedComponents: .hourAndMinute); DatePicker(T("To"), selection: clock($prefs.mode.triggers.to), displayedComponents: .hourAndMinute)
                        LabeledContent(T("Days")) { HStack(spacing: 4) { ForEach(1...7, id: \.self) { d in let on = prefs.mode.triggers.days.contains(d); Button(Calendar.current.veryShortWeekdaySymbols[d - 1]) { if on { prefs.mode.triggers.days.removeAll { $0 == d } } else { prefs.mode.triggers.days.append(d) } }.buttonStyle(.bordered).tint(on ? .accentColor : .secondary).accessibilityLabel(Calendar.current.weekdaySymbols[d - 1]) } } } }
                    TextField(T("On this Wi-Fi network"), text: $prefs.mode.triggers.wifi, prompt: Text(T("Network name")))
                    Picker(T("Power"), selection: $prefs.mode.triggers.power) { Text(T("Does not matter")).tag(""); Text(T("Plugged in")).tag("plugged"); Text(T("On battery")).tag("battery") }
                }
            }
        }
    }
    private func clock(_ m: Binding<Int>) -> Binding<Date> { .init(get: { Calendar.current.startOfDay(for: .now).addingTimeInterval(Double(m.wrappedValue) * 60) }, set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); m.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0) }) }
}

// MARK: Look

/// A small drawing of a look, independent of the one in use.
struct LookSample: View {
    var look: Look
    var body: some View {
        let t = Color(hex: look.text), s = NotchShape(form: look.form, flare: 7, radius: look.radius * 0.55)
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.36, green: 0.5, blue: 0.78), Color(red: 0.75, green: 0.52, blue: 0.62)], startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) { RoundedRectangle(cornerRadius: 5).fill(Color(hex: look.accent)).frame(width: 24, height: 24); VStack(alignment: .leading, spacing: 1) { Text("12:45").font(.system(size: 11, weight: .semibold, design: look.font.design)); Text("Aa").font(.system(size: 9, design: look.font.design)).opacity(0.7) } }
                Capsule().fill(t.opacity(0.22)).frame(height: 4).overlay(alignment: .leading) { Capsule().fill(Color(hex: look.accent)).frame(width: 46) }
            }.foregroundStyle(t).padding(.horizontal, 17).padding(.vertical, 9).frame(width: 116, height: 58).background { SampleGlass(look: look, shape: s) }.padding(.top, look.form == .island ? 6 : 0)
        }.frame(height: 82).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
private struct SampleGlass: View { var look: Look, shape: NotchShape
    var body: some View {
        let one = Color(hex: look.one)
        Group { switch look.fill { case .glass, .clear: shape.fill(.ultraThinMaterial).overlay(shape.fill(one.opacity(look.fill == .clear ? 0.2 : 0.62))); case .solid: shape.fill(one.opacity(look.opacity)); case .gradient: shape.fill(LinearGradient(colors: [one, Color(hex: look.two)], startPoint: .topLeading, endPoint: .bottomTrailing)) } }
            .overlay { if look.border > 0 { shape.strokeBorder(Color(hex: look.borderColor), lineWidth: look.border) } }.shadow(color: look.glow > 0 ? Color(hex: look.accent).opacity(look.glow) : .clear, radius: 6).environment(\.colorScheme, look.isLight ? .light : .dark) } }
struct LookGrid: View {
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 12)], spacing: 12) { ForEach(Look.presets, id: \.preset) { l in
            let on = prefs.mode.look.preset == l.preset
            Button { prefs.mode.look = l } label: { VStack(spacing: 6) { LookSample(look: l).overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.accentColor, lineWidth: on ? 3 : 0)); Text(T(l.preset)).fontWeight(on ? .semibold : .regular) }.contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
        } }
    }
}
private struct LookPane: View {
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        Form {
            Section { LookGrid() } footer: { Text(T("Pick one to start from, then change any detail below. The notch changes while you do it.")) }
            Section(T("Background")) {
                Choose("Type", $prefs.mode.look.fill) { $0.label }
                Shade(T(prefs.mode.look.fill == .gradient ? "First colour" : "Colour"), selection: $prefs.mode.look.one.color, supportsOpacity: false)
                if prefs.mode.look.fill == .gradient { Shade(T("Second colour"), selection: $prefs.mode.look.two.color, supportsOpacity: false) }
                Slide("Strength", $prefs.mode.look.opacity, 0.1...1)
            }
            Section(T("Text and colours")) {
                Shade(T("Text"), selection: $prefs.mode.look.text.color, supportsOpacity: false); Shade(T("Accent"), selection: $prefs.mode.look.accent.color, supportsOpacity: false)
                Choose("Letters", $prefs.mode.look.font) { $0.label }
            }
            Section(T("Shape")) {
                Choose("Form", $prefs.mode.look.form) { $0.label }; Slide("Corners", $prefs.mode.look.radius, 2...44, step: 1) { "\(Int($0)) pt" }
                Slide("Border", $prefs.mode.look.border, 0...4, step: 0.2) { String(format: "%.1f pt", $0) }
                if prefs.mode.look.border > 0 { Shade(T("Border colour"), selection: $prefs.mode.look.borderColor.color, supportsOpacity: false) }
                Slide("Glow", $prefs.mode.look.glow, 0...1); Slide("Shadow", $prefs.mode.look.shadow, 0...1)
            }
            Section(T("Movement")) {
                Choose("Animation", $prefs.mode.look.motion) { $0.label }
                Picker(T("Opens"), selection: $prefs.mode.look.click) { Text(T("When the pointer touches it")).tag(false); Text(T("When clicked")).tag(true) }
                if !prefs.mode.look.click { Slide("Wait before opening", $prefs.mode.look.openDelay, 0...1, step: 0.05) { String(format: "%.2f s", $0) } }
                Slide("Wait before closing", $prefs.mode.look.closeDelay, 0.1...2, step: 0.05) { String(format: "%.2f s", $0) }
            }
            Section { Button(T("Back to the original “%@”", T(prefs.mode.look.preset))) { prefs.mode.look = Look.named(prefs.mode.look.preset) } }
        }
    }
}

// MARK: Closed notch

/// The real closed notch, live, on a stand-in for the desktop.
struct ClosedSample: View {
    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.2, green: 0.32, blue: 0.6), Color(red: 0.55, green: 0.4, blue: 0.62)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Rectangle().fill(.black.opacity(0.18)).frame(height: 26)
            NotchRoot(only: AppModel.shared.notch.hardware).scaleEffect(1.25, anchor: .top)
        }.frame(height: 96).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)).allowsHitTesting(false)
    }
}
private struct ClosedPane: View {
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        Form {
            Section { ClosedSample() } footer: { Text(T("This is what you see before you open the notch.")) }
            side("Left side", $prefs.mode.slots.left, $prefs.mode.slots.leftOrder, Slot.leftOrder)
            side("Right side", $prefs.mode.slots.right, $prefs.mode.slots.rightOrder, Slot.rightOrder)
            Section(T("Size")) {
                Toggle(T("Width fits the content"), isOn: Binding(get: { prefs.mode.look.closedWidth == 0 }, set: { prefs.mode.look.closedWidth = $0 ? 0 : 260 }))
                if prefs.mode.look.closedWidth > 0 { Slide("Width", $prefs.mode.look.closedWidth, 140...520, step: 2) { "\(Int($0)) pt" } }
                Slide("Height", $prefs.mode.look.closedHeight, 20...46, step: 1) { "\(Int($0)) pt" }
            }
            Section { Button(T("Back to the original")) { prefs.mode.slots = Mode.presets.first { $0.preset == prefs.mode.preset }?.slots ?? .init(); prefs.mode.look.closedWidth = 0; prefs.mode.look.closedHeight = Look.named(prefs.mode.look.preset).closedHeight } }
        }
    }
    @ViewBuilder private func side(_ title: String, _ s: Binding<Slot>, _ order: Binding<[Slot]>, _ usual: [Slot]) -> some View {
        Section {
            Choose("Shows", s) { $0.label }
            if s.wrappedValue == .auto {
                List { ForEach(Array(order.wrappedValue.enumerated()), id: \.element) { i, x in
                    HStack { Text("\(i + 1).").foregroundStyle(.secondary).monospacedDigit(); Text(T(x.label)); Spacer(); Button { order.wrappedValue.removeAll { $0 == x } } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain).foregroundStyle(.secondary).disabled(order.wrappedValue.count < 2).accessibilityLabel(T("Remove")); Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary) }
                }.onMove { order.wrappedValue.move(fromOffsets: $0, toOffset: $1) } }.frame(height: CGFloat(order.wrappedValue.count) * 28 + 16)
                Menu(T("Add")) { ForEach(Slot.allCases.filter { $0 != .auto && !order.wrappedValue.contains($0) }, id: \.self) { x in Button(T(x.label)) { order.wrappedValue.insert(x, at: 0) } } }
            }
        } header: { Text(T(title)) } footer: { Text(T(s.wrappedValue == .auto ? "The first one in the list that has something to show wins. Drag to change the order." : "While it has nothing to show, the automatic order fills in, so the notch is never blank.")) }
    }
}

// MARK: Pages and home

struct PagesPicker: View {
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        List { ForEach($prefs.mode.pages) { $p in HStack { Toggle(isOn: $p.on) { HStack { PageIcon(page: p.page, size: 14).frame(width: 24); Text(T(p.page.label)) } }; Spacer(); if let f = p.page.feature, !prefs.c.has(f) { Text(T("Switched off")).foregroundStyle(.secondary) } else if p.on, prefs.pages.count > Mode.few, !prefs.mode.allTabs { star(p.page) }; Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary) } }.onMove { prefs.mode.pages.move(fromOffsets: $0, toOffset: $1) } }
    }
    private func star(_ p: Page) -> some View {
        let on = prefs.tabs.contains(p)
        return Button { let now = prefs.tabs; prefs.mode.favorites = on ? now.filter { $0 != p } : now + [p] } label: { Image(systemName: on ? "star.fill" : "star").foregroundStyle(on ? AnyShapeStyle(.yellow) : AnyShapeStyle(.secondary)).frame(width: 24, height: 20).contentShape(Rectangle()) }
            .buttonStyle(.plain).disabled(on && prefs.tabs.count == 1).help(T("Keep in the bar at the top")).accessibilityLabel(T("Keep in the bar at the top")).accessibilityAddTraits(on ? .isSelected : [])
    }
}
private struct LayoutPane: View {
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        Form {
            Section(T("Home page")) {
                HomeEditor()
                HStack { if prefs.mode.home.count < 2 { Button(T("Add a second row")) { prefs.mode.home.append([.init(kind: .clock, size: .medium)]) } }; Spacer(); Button(T("Show it")) { AppModel.shared.notch.open(.home) } }
            }
            Section { Toggle(T("Show every page in the bar"), isOn: $prefs.mode.allTabs); PagesPicker().frame(height: CGFloat(prefs.mode.pages.count) * 28 + 16) } header: { Text(T("Pages")) } footer: { Text(T("Pages with a star stay in the bar at the top and the rest are behind All. With six pages or fewer, all of them stay in the bar. Drag to change the order.")) }
            Section { Button(T("Back to the original")) { let p = Mode.presets.first { $0.preset == prefs.mode.preset } ?? Mode(); prefs.mode.pages = p.pages; prefs.mode.home = p.home; prefs.mode.favorites = p.favorites; prefs.mode.allTabs = p.allTabs } }
        }
    }
}
struct HomeEditor: View {
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        VStack(spacing: 10) {
            ForEach(Array(prefs.mode.home.enumerated()), id: \.offset) { r, row in
                HStack(spacing: 8) {
                    ForEach(row) { b in chip(b, r) }
                    if HomePage.fits(row + [.init(kind: .battery, size: .small)]) {
                        Menu { ForEach(BlockKind.allCases, id: \.self) { k in Button(T(k.label)) { prefs.mode.home[r].append(.init(kind: k, size: HomePage.fits(row + [.init(kind: k, size: .medium)]) ? .medium : .small)) } } } label: { Image(systemName: "plus") }.menuIndicator(.hidden).frame(width: 40).accessibilityLabel(T("Add a block"))
                    }
                    Spacer(minLength: 0)
                }.frame(height: 62).dropDestination(for: String.self) { ids, _ in drop(ids.first, r, nil) }
            }
        }
    }
    private func chip(_ b: HomeBlock, _ r: Int) -> some View {
        Menu {
            ForEach(BlockSize.allCases, id: \.self) { s in Button { change(b, r) { $0.size = s } } label: { if s == b.size { Label(T(s.label), systemImage: "checkmark") } else { Text(T(s.label)) } }.disabled(!HomePage.fits((prefs.mode.home[safe: r] ?? []).map { $0.id == b.id ? HomeBlock(kind: b.kind, size: s, zoom: b.zoom) : $0 })) }
            Menu(T("Zoom")) { ForEach([0.8, 0.9, 1, 1.1, 1.25, 1.4, 1.6], id: \.self) { z in Button { change(b, r) { $0.zoom = z } } label: { if z == b.zoom { Label("\(Int(z * 100))%", systemImage: "checkmark") } else { Text("\(Int(z * 100))%") } } } }
            Divider(); Button(T("Move left")) { move(b, r, -1) }; Button(T("Move right")) { move(b, r, 1) }; Divider(); Button(T("Remove"), role: .destructive) { remove(b.id) }
        } label: { VStack(spacing: 2) { Text(T(b.kind.label)).fontWeight(.medium).lineLimit(1); Text(T(b.size.label)).font(.caption).foregroundStyle(.secondary) }.frame(width: b.size.width * 0.42, height: 54).background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary)).contentShape(Rectangle()) }
            .buttonStyle(.plain).menuIndicator(.hidden).draggable(b.id).dropDestination(for: String.self) { ids, _ in drop(ids.first, r, b.id) }
    }
    private func change(_ b: HomeBlock, _ r: Int, _ f: (inout HomeBlock) -> Void) { if let i = prefs.mode.home[safe: r]?.firstIndex(where: { $0.id == b.id }) { f(&prefs.mode.home[r][i]) } }
    private func remove(_ id: String) { var h = prefs.mode.home; for r in h.indices { h[r].removeAll { $0.id == id } }; h.removeAll(where: \.isEmpty); prefs.mode.home = h }
    private func move(_ b: HomeBlock, _ r: Int, _ d: Int) { guard let i = prefs.mode.home[safe: r]?.firstIndex(where: { $0.id == b.id }), prefs.mode.home[r].indices.contains(i + d) else { return }; withAnimation { prefs.mode.home[r].swapAt(i, i + d) } }
    private func drop(_ id: String?, _ r: Int, _ before: String?) -> Bool {
        guard let id, id != before, let b = prefs.mode.home.joined().first(where: { $0.id == id }) else { return false }
        var h = prefs.mode.home; for x in h.indices { h[x].removeAll { $0.id == id } }
        let at = before.flatMap { t in h[r].firstIndex { $0.id == t } } ?? h[r].count; h[r].insert(b, at: at); guard HomePage.fits(h[r]) else { return false }; h.removeAll(where: \.isEmpty); withAnimation { prefs.mode.home = h }; return true
    }
}
extension Array { subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil } }

// MARK: Pop-ups

struct StyleRow: View {
    var event = Event.volume, chosen: MeterStyle?; var pick: (MeterStyle) -> Void
    @EnvironmentObject var prefs: Prefs // redraws the samples when the look changes
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) { ForEach(MeterStyle.allCases, id: \.self) { s in
            Button { pick(s) } label: { VStack(spacing: 6) {
                PopupSample(event: event, style: s, width: 178)
                Text(T(s.label)).font(.callout) }.frame(maxWidth: .infinity).padding(.vertical, 8).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.quaternary.opacity(0.5))).overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.accentColor, lineWidth: chosen == s ? 2 : 0)).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel(T(s.label)).accessibilityAddTraits(chosen == s ? .isSelected : [])
        } }
    }
}
extension Prefs {
    func change(_ e: Event, _ f: (inout EventStyle) -> Void) { var s = mode.style(e); f(&s); mode.popups[e.rawValue] = s }
    func changeAll(_ f: (inout EventStyle) -> Void) { var m = mode; for e in Event.styled { var s = m.style(e); f(&s); m.popups[e.rawValue] = s }; mode = m }
    func preview(_ e: Event) { let n = AppModel.shared.notch; n.close(); n.showHUD(e == .volume ? .volume : e == .brightness ? .brightness : .notice(e.sample), preview: true) }
}
private struct PopupsPane: View {
    @EnvironmentObject var prefs: Prefs
    @State private var event = Event.volume
    var body: some View {
        let s = prefs.mode.style(event)
        Form {
            Section(T("One style for all of them")) { StyleRow(chosen: nil) { st in prefs.changeAll { $0.style = st }; prefs.preview(.volume) }
                HStack { Button(T("All on")) { prefs.changeAll { $0.on = true } }; Button(T("All off")) { prefs.changeAll { $0.on = false } } } }
            Section(T("Or one by one")) {
                Picker(T("Pop-up"), selection: $event) { ForEach(Event.styled) { e in Label(T(e.label), systemImage: e.icon).tag(e) } }
                Toggle(T("Show it"), isOn: .init(get: { s.on }, set: { v in prefs.change(event) { $0.on = v } }))
                StyleRow(event: event, chosen: s.style) { st in prefs.change(event) { $0.style = st }; prefs.preview(event) }
                Toggle(T("Own colour"), isOn: .init(get: { !s.color.isEmpty }, set: { v in prefs.change(event) { $0.color = v ? prefs.mode.look.accent : "" } }))
                if !s.color.isEmpty { Shade(T("Colour"), selection: .init(get: { Color(hex: s.color) }, set: { v in prefs.change(event) { $0.color = NSColor(v).hex } }), supportsOpacity: false) }
                Slide("Size", .init(get: { s.size }, set: { v in prefs.change(event) { $0.size = v } }), 0.6...1.8, step: 0.05)
                Slide("Stays for", .init(get: { s.seconds }, set: { v in prefs.change(event) { $0.seconds = v } }), 0...15, step: 0.5) { $0 == 0 ? T("Usual") : String(format: "%.1f s", $0) }
                if event != .volume, event != .brightness { Toggle(T("Sound"), isOn: .init(get: { s.sound }, set: { v in prefs.change(event) { $0.sound = v } })) }
                Button(T("Preview")) { prefs.preview(event) }.buttonStyle(.borderedProminent)
            }
        }
    }
}

// MARK: Features

struct PlayerChoices: View {
    @EnvironmentObject var prefs: Prefs
    @State private var key = ""
    @State private var result = ""
    var body: some View {
        ForEach(PlayerKind.allCases) { k in Toggle(T(k.label), isOn: .init(get: { !prefs.c.players.contains(k.rawValue) }, set: { on in prefs.c.players.removeAll { $0 == k.rawValue }; if !on { prefs.c.players.append(k.rawValue) } })) }
        Picker(T("Prefer"), selection: $prefs.c.pinnedPlayer) { Text(T("Whatever started last")).tag(""); ForEach(PlayerKind.allCases) { Text(T($0.label)).tag($0.rawValue) } }
        if !prefs.c.players.contains(PlayerKind.jellyfin.rawValue) {
            TextField(T("Jellyfin address"), text: $prefs.c.jellyfin, prompt: Text(verbatim: "http://localhost:8096"))
            SecureField(T("Jellyfin API key"), text: $key, prompt: Text(T(Jellyfin.key == nil ? "From Dashboard, API keys" : "Saved in the Keychain")))
            HStack { Button(T("Save and test")) { if !key.isEmpty { Jellyfin.key = key; key = "" }; result = T("Checking…"); Task { let j = Jellyfin(); j.set(server: prefs.c.jellyfin); let e = await j.test(); j.set(server: ""); result = e ?? T("It works"); AppModel.shared.spotify.restartJellyfin() } }; if Jellyfin.key != nil { Button(T("Forget the key")) { Jellyfin.key = nil; result = "" } }; Text(result).foregroundStyle(.secondary) }
        }
    }
}
private struct MusicPane: View { var body: some View { Form { Section { FeatureToggle(.music); FeatureToggle(.lyrics); FeatureToggle(.lock) }; Section(T("Players")) { PlayerChoices() }
    Section(T("Spotify Liked Songs")) { SpotifyConnect() }; Section(T("Buttons under the player")) { PlayerButtonChoices() } } } }
private struct PlayerButtonChoices: View {
    @EnvironmentObject var prefs: Prefs
    var body: some View { ForEach(PlayerButton.allCases) { b in Toggle(T(b.label), isOn: .init(get: { !prefs.c.playerButtonsOff.contains(b.rawValue) }, set: { on in prefs.c.playerButtonsOff.removeAll { $0 == b.rawValue }; if !on { prefs.c.playerButtonsOff.append(b.rawValue) } })) } }
}
private struct AlertsPane: View {
    @EnvironmentObject var prefs: Prefs
    @State private var marks = ""
    var body: some View {
        Form {
            Section { FeatureToggle(.levels); FeatureToggle(.power); FeatureToggle(.devices); FeatureToggle(.claude); FeatureToggle(.calendar); FeatureToggle(.weather); FeatureToggle(.todos); FeatureToggle(.clipboard); FeatureToggle(.drops); FeatureToggle(.privacy) } header: { Text(T("What runs")) } footer: { Text(T("Off means off: nothing of it runs in the background. How each pop-up looks is set under Pop-ups. The Mac keeps its own green and orange dots, and it does not tell apps when another app uses your location.")) }
            Section(T("Battery")) { TextField(T("Warn at these percentages"), text: $marks).onSubmit(save).onAppear { marks = prefs.c.lowMarks.map(String.init).joined(separator: ", ") }.onDisappear(perform: save) }
            Section(T("Meetings and rain")) { Stepper(T("%@ minutes before a meeting", "\(prefs.c.meetingMinutes)"), value: $prefs.c.meetingMinutes, in: 0...60); Stepper(T("%@ minutes before rain", "\(prefs.c.rainMinutes)"), value: $prefs.c.rainMinutes, in: 15...120, step: 15) }
            Section(T("Focus sessions")) { Stepper(T("Work: %@ min", "\(prefs.c.work)"), value: $prefs.c.work, in: 1...180); Stepper(T("Break: %@ min", "\(prefs.c.rest)"), value: $prefs.c.rest, in: 1...60); Stepper(T("Long break: %@ min", "\(prefs.c.longRest)"), value: $prefs.c.longRest, in: 1...90); Stepper(T("Rounds: %@", "\(prefs.c.rounds)"), value: $prefs.c.rounds, in: 1...12) }
        }
    }
    private func save() { let n = marks.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }.filter { (1...99).contains($0) }; prefs.c.lowMarks = Array(Set(n)).sorted(by: >); marks = prefs.c.lowMarks.map(String.init).joined(separator: ", ") }
}
private struct ToolsPane: View {
    @EnvironmentObject var prefs: Prefs
    @EnvironmentObject var todos: Todos
    var body: some View {
        Form {
            Section(T("Notes")) { let v = Notes.vaults(); Picker(T("Obsidian vault"), selection: $prefs.c.vault) { Text(T(v.isEmpty ? "None found" : "The last one used")).tag(""); ForEach(v, id: \.path) { Text($0.lastPathComponent).tag($0.path) } } }
            Section(T("To-dos")) { Picker(T("New ones go to"), selection: $prefs.c.reminders) { Text(T("The usual list")).tag(""); ForEach(todos.lists, id: \.calendarIdentifier) { Text($0.title).tag($0.calendarIdentifier) } } }
            Section(T("Clipboard")) { Stepper(T("Keeps %@ things", "\(prefs.c.clipMax)"), value: $prefs.c.clipMax, in: 5...200, step: 5); AppList(title: "Never copies from", ids: $prefs.c.clipIgnore) }
            Section(T("Keep awake")) { Toggle(T("Keep the screen on too"), isOn: $prefs.c.awakeDisplay) }
            Section(T("Recording and mirror")) { Toggle(T("Record the microphone"), isOn: $prefs.c.recordMic); Toggle(T("Mirror the picture"), isOn: $prefs.c.mirrorFlip) }
            Section { Slide("Quality", $prefs.c.convertQuality, 0.3...1); Toggle(T("Put on the shelf"), isOn: $prefs.c.convertToShelf) } header: { Text(T("File converter")) } footer: { if Converter.ffmpeg == nil { Text(T("With the free tool ffmpeg installed, it can also make MP3, OGG, WEBM, MKV and AVI.")) } }
        }
    }
}
private struct DownloadsPane: View {
    @EnvironmentObject var prefs: Prefs
    var body: some View { Form { Section { FeatureToggle(.downloads); FeatureToggle(.steam) }; Section { AppList(title: "Apps", ids: $prefs.c.progressApps) } header: { Text(T("Read the progress bar of")) } footer: { Text(T("Works for apps that show an ordinary progress bar in their window. Some draw their own, and those cannot be read. Needs Accessibility.")) } } }
}
private struct SnapPane: View {
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        Form {
            Section { FeatureToggle(.snap); Toggle(T("Offer other windows for the free places"), isOn: $prefs.c.snapAssist); Toggle(T("Use the keyboard"), isOn: $prefs.c.snapKeys) } footer: { Text(T("Drag a window to the notch and drop it on a layout. Needs Accessibility.")) }
            Section(T("Keys")) { ForEach(HotKeys.Act.allCases.filter(\.snaps)) { ShortcutRow(act: $0) } }.disabled(!prefs.c.snapKeys)
        }
    }
}
struct ShortcutRow: View {
    var act: HotKeys.Act
    @EnvironmentObject var prefs: Prefs
    @State private var monitor: Any?
    var body: some View {
        LabeledContent(T(act.label)) { HStack {
            Button(monitor != nil ? T("Press the keys…") : HotKeys.text(HotKeys.keys(act))) { monitor == nil ? listen() : stop() }.frame(minWidth: 110)
            Button { prefs.c.shortcuts[act.rawValue] = [0, 0] } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(T("Remove"))
            if prefs.c.shortcuts[act.rawValue] != nil { Button { prefs.c.shortcuts[act.rawValue] = nil } label: { Image(systemName: "arrow.uturn.backward") }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(T("Back to the original")) } } }.onDisappear(perform: stop)
    }
    private func listen() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == 53 { stop(); return nil }
            var m = 0; for (f, c) in [(NSEvent.ModifierFlags.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey)] where e.modifierFlags.contains(f) { m |= c }
            guard m & (controlKey | optionKey | cmdKey) != 0 else { Chime.beep(); return nil }; prefs.c.shortcuts[act.rawValue] = [Int(e.keyCode), m]; stop(); return nil }
    }
    private func stop() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }
}
private struct PetPane: View {
    @EnvironmentObject var prefs: Prefs
    var body: some View { Form { Section { HStack { Spacer(); Notchi(size: 110, live: true); Spacer() }.padding(.vertical, 8); TextField(T("Name"), text: $prefs.c.petName); Shade(T("Colour"), selection: $prefs.c.petColor.color, supportsOpacity: false); Picker(T("Wears"), selection: $prefs.c.petHat) { ForEach(PetFace.hats, id: \.self) { Text(T($0)).tag($0) } }; Toggle(T("Moves"), isOn: $prefs.c.petMoves) } footer: { Text(T("Put it on the home page under Pages and home, or in the closed notch.")) } } }
}

// MARK: Permissions

struct PermissionList: View {
    var shown = Permission.allCases
    @ObservedObject private var watch = PermissionWatch.shared
    var body: some View {
        Section { ForEach(shown) { p in
            let s = watch.states[p]
            HStack(spacing: 12) {
                Image(systemName: p.icon).font(.system(size: 15)).frame(width: 24).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) { Text(T(p.label)).fontWeight(.medium); Text(T(p.reason)).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                Spacer()
                if s == nil { ProgressView().controlSize(.small) }
                else if s == .allowed { if watch.stale.contains(p) { Button(T("Restart now")) { Relaunch.now() }.help(T("macOS turns this on after a restart of opennotch")) }; Label(T("Allowed"), systemImage: "checkmark.circle.fill").foregroundStyle(.green).fixedSize() }
                else {
                    if watch.waiting(p) { ProgressView().controlSize(.small); Text(T("Waiting for you")).foregroundStyle(.secondary).fixedSize() } else if s == .denied { Text(T("Not allowed")).foregroundStyle(.orange).fixedSize() }
                    Button(T(s == .denied ? "Open Settings" : "Allow…")) { p.request() }.fixedSize()
                }
            }.padding(.vertical, 2)
        } } footer: { Text(T(watch.stale.isEmpty ? "Each one is optional. This list follows System Settings while it is open." : "Some of these start working after a restart. Setup continues where you left it.")) }
        .task { await watch.follow() }
    }
}

// MARK: General

@MainActor enum SettingsFile {
    static let type = UTType("app.opennotch.settings") ?? .json
    static func export() { let p = NSSavePanel(); p.nameFieldStringValue = "My notch.opennotch"; p.canCreateDirectories = true; p.begin { guard $0 == .OK, let u = p.url else { return }; do { try Prefs.shared.exported().write(to: u, options: .atomic) } catch { NSAlert(error: error).runModal() } } }
    static func choose() { let p = NSOpenPanel(); p.allowedContentTypes = [UTType(filenameExtension: "opennotch") ?? .data, .json]; p.begin { if $0 == .OK, let u = p.url { open(u) } } }
    static func open(_ u: URL) {
        let a = NSAlert(); NSApp.activate()
        guard let d = try? Data(contentsOf: u), let c = Prefs.readExport(d) else { a.messageText = T("This is not an opennotch settings file"); a.informativeText = T("Nothing was changed."); a.runModal(); return }
        a.messageText = T("Use these settings?"); a.informativeText = T("Modes: %@. Your looks, layout, pop-ups and tool settings are replaced. Notes, clipboard, sign-ins and files stay as they are. You can undo this in Settings, General.", c.modes.map { T($0.name) }.joined(separator: ", "))
        a.addButton(withTitle: T("Use them")); a.addButton(withTitle: T("Cancel")); if a.runModal() == .alertFirstButtonReturn { Prefs.shared.apply(imported: c) }
    }
}
struct LanguagePicker: View {
    @EnvironmentObject var prefs: Prefs
    static let all = [("en", "English"), ("ka", "ქართული"), ("es", "Español"), ("de", "Deutsch"), ("fr", "Français")]
    @State private var began = Prefs.shared.c.language
    var body: some View {
        Picker(T("Language"), selection: $prefs.c.language) { Text(T("Same as the Mac")).tag(""); ForEach(Self.all, id: \.0) { Text(verbatim: $0.1).tag($0.0) } }
            .onChange(of: prefs.c.language) { _, l in if l.isEmpty { UserDefaults.standard.removeObject(forKey: "AppleLanguages") } else { UserDefaults.standard.set([l], forKey: "AppleLanguages") } }
        if prefs.c.language != began { HStack { Text(T("opennotch starts again to change the language")).foregroundStyle(.secondary); Spacer(); Button(T("Restart now")) { Self.restart() } } }
    }
    static func restart() { Relaunch.now() }
}
struct LoginToggle: View {
    @State private var on = SMAppService.mainApp.status == .enabled
    var body: some View { Toggle(T("Open at login"), isOn: .init(get: { on }, set: { v in do { if v { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { NSLog("opennotch: \(error)") }; on = SMAppService.mainApp.status == .enabled })) }
}
private struct GeneralPane: View {
    @EnvironmentObject var prefs: Prefs
    @State private var sure = false
    var body: some View {
        Form {
            Section { LanguagePicker(); LoginToggle() }
            Section(T("Screens")) { Choose("Show the notch on", $prefs.c.screens) { $0.label }; Toggle(T("Also over full screen apps"), isOn: $prefs.c.fullScreen) }
            Section(T("Shortcuts")) { Toggle(T("Use shortcuts"), isOn: $prefs.c.keys); if prefs.c.keys { ForEach(HotKeys.Act.allCases.filter { !$0.snaps }) { ShortcutRow(act: $0) } } }
            Section { HStack { Button(T("Export settings…")) { SettingsFile.export() }; Button(T("Import settings…")) { SettingsFile.choose() }; if prefs.beforeImport != nil { Button(T("Undo the import")) { prefs.undoImport() } } } } header: { Text(T("Share your settings")) } footer: { Text(T("The file holds looks, layout, pop-ups, modes and tools. It never holds notes, clipboard, sign-ins, keys or folders.")) }
            Section { HStack { Button(T("Run setup again")) { SetupWindow.show() }; Spacer()
                if sure { Text(T("Reset everything?")); Button(T("Reset"), role: .destructive) { var n = Config(); n.setupDone = true; prefs.automatic = nil; prefs.c = n; sure = false }; Button(T("Cancel")) { sure = false } } else { Button(T("Reset all settings…")) { sure = true } } } }
            Section { LabeledContent("opennotch", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") ; Button(T("Quit opennotch")) { NSApp.terminate(nil) } } footer: { Text(T("Free and open source. Weather from Open-Meteo, lyrics from LRCLIB, rates from Coinbase and ExchangeRate-API.")) }
        }
    }
}
