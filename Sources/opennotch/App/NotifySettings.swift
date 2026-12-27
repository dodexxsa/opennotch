import SwiftUI

/// One of the person's notifications as it will look, on a stand-in for the desktop.
struct CustomSample: View {
    var n: Custom
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        let x = n.notice, look = prefs.mode.look, size = PopupSize.of(.notice(x), playing: false), flare: CGFloat = size.height < 50 ? 9 : 12, k = min(1.25, NotchLayout.popup(.notice(x)))
        let shape = NotchShape(form: look.form, flare: flare, radius: min(look.radius, 26))
        PopupView(kind: .notice(x)).padding(.horizontal, flare).frame(width: size.width, height: size.height).clipShape(shape).notchGlass(shape, look: look, live: false)
            .foregroundStyle(Ink.text).font(.ui(size: 13)).fontDesign(look.font.design).tint(Ink.accent).environment(\.colorScheme, look.isLight ? .light : .dark)
            .scaleEffect(k, anchor: .top).frame(maxWidth: .infinity).frame(height: 124, alignment: .top)
            .background(LinearGradient(colors: [Color(hex: "#3A4E8C"), Color(hex: "#8A5A98"), Color(hex: "#DE8A6E")], startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)).allowsHitTesting(false).accessibilityHidden(true)
    }
}
struct NotifyPane: View {
    @EnvironmentObject var prefs: Prefs
    @State var chosen: String?
    /// Starting points, so nobody begins with an empty form.
    static var ideas: [Custom] {
        func make(_ t: String, _ d: String, _ i: String, _ c: String, _ f: (inout Custom) -> Void) -> Custom { var n = Custom(); n.title = T(t); n.detail = T(d); n.icon = i; n.color = c; f(&n); return n }
        return [
            make("Drink some water", "A glass now keeps the headache away", "drop.fill", "#5AB8FF") { $0.when = .every; $0.every = 60 },
            make("Look away for a moment", "Rest your eyes on something far away", "eye.fill", "#7CE0A3") { $0.when = .every; $0.every = 20; $0.pill = true },
            make("Stand up and stretch", "Two minutes are enough", "figure.walk", "#FFB457") { $0.when = .every; $0.every = 90 },
            make("Time for bed", "Tomorrow is another day", "bed.double.fill", "#A79BFF") { $0.time = 23 * 60; $0.stay = true },
            make("Charged enough", "You can unplug the charger", "bolt.fill", "#6EDC7A") { $0.when = .above; $0.percent = 80; $0.sound = "Glass" },
        ]
    }
    static func when(_ n: Custom) -> String {
        func clock(_ m: Int) -> String { (Calendar.current.date(bySettingHour: m / 60 % 24, minute: m % 60, second: 0, of: .now) ?? .now).formatted(date: .omitted, time: .shortened) }
        switch n.when {
        case .once: return n.date.formatted(date: .abbreviated, time: .shortened)
        case .daily: return clock(n.time)
        case .every: return T("Every %@ min", "\(n.every)") + ", " + clock(n.time) + " – " + clock(n.to)
        case .app: return T(n.when.label) + (n.apps.isEmpty ? "" : ": " + n.apps.map(Pick.name).joined(separator: ", "))
        case .below, .above: return T(n.when.label) + " \(n.percent)%"
        case .link: return T(n.when.label)
        }
    }
    var body: some View {
        Form {
            Section {
                if prefs.c.custom.isEmpty { Text(T("Make your own notifications. They appear in the notch when you say so.")).foregroundStyle(.secondary) }
                ForEach($prefs.c.custom) { $n in row($n) }
                HStack {
                    Menu(T("Add")) { Button(T("Empty one")) { add(.init()) }; Divider(); ForEach(Self.ideas) { i in Button { add(i) } label: { Label(i.title, systemImage: i.icon) } } }.fixedSize()
                    Spacer()
                }
            } footer: { Text(T("They stay on this Mac and are not part of exported settings. macOS does not let an app read the notifications of other apps, so those cannot appear here.")) }
            if let i = prefs.c.custom.firstIndex(where: { $0.id == chosen }) { CustomEditor(n: binding(prefs.c.custom[i]), copy: { copy(prefs.c.custom[i]) }, delete: { let id = chosen; chosen = nil; prefs.c.custom.removeAll { $0.id == id } }).id(chosen) }
        }
    }
    /// Found by its id each time, so an editor never writes to another one after a deletion.
    private func binding(_ n: Custom) -> Binding<Custom> { .init(get: { prefs.c.custom.first { $0.id == n.id } ?? n }, set: { v in if let i = prefs.c.custom.firstIndex(where: { $0.id == n.id }), prefs.c.custom[i] != v { prefs.c.custom[i] = v } }) }
    private func add(_ n: Custom) { var n = n; n.id = UUID().uuidString; let soon = Date(timeIntervalSince1970: ((Date.now.timeIntervalSince1970 + 3600) / 300).rounded() * 300); if n.when != .once || n.date < .now { n.date = soon; n.set = .now }; prefs.c.custom.append(n); chosen = n.id }
    private func copy(_ n: Custom) { add(n) }
    private func row(_ n: Binding<Custom>) -> some View {
        let x = n.wrappedValue, on = chosen == x.id
        return HStack(spacing: 10) {
            Button { withAnimation { chosen = on ? nil : x.id } } label: { HStack(spacing: 10) {
                CustomIcon(icon: x.icon, size: 15).foregroundStyle(x.color.isEmpty ? Color.accentColor : Color(hex: x.color)).frame(width: 24)
                VStack(alignment: .leading, spacing: 1) { Text(x.title.isEmpty ? T("Notification") : x.title).lineLimit(1); Text(Self.when(x)).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
                Spacer(minLength: 0); Image(systemName: on ? "chevron.down" : "chevron.right").foregroundStyle(.tertiary) }.contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            Toggle(x.title.isEmpty ? T("Notification") : x.title, isOn: .init(get: { x.on }, set: { v in n.wrappedValue.on = v
                if v, x.when == .once, x.date <= .now { let c = Calendar.current.dateComponents([.hour, .minute], from: x.date); n.wrappedValue.date = Calendar.current.nextDate(after: .now, matching: c, matchingPolicy: .nextTime) ?? .now.addingTimeInterval(3600); n.wrappedValue.set = .now } })).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }
}
/// One of the Mac's symbols, or an emoji.
struct CustomIcon: View {
    var icon: String, size: CGFloat
    var body: some View { if Custom.isEmoji(icon) { Text(icon).font(.system(size: size * 1.1)) } else { Image(systemName: icon).font(.system(size: size, weight: .medium)) } }
}
private struct CustomEditor: View {
    @Binding var n: Custom
    var copy: () -> Void, delete: () -> Void
    @EnvironmentObject var prefs: Prefs
    @State private var copied = false
    var body: some View {
        Section {
            CustomSample(n: n)
            TextField(T("Title"), text: $n.title, prompt: Text(T("Notification"))); TextField(T("Text"), text: $n.detail)
            HStack {
                Button(T("Preview")) { let s = AppModel.shared.notch; s.close(); s.showHUD(.notice(n.notice), preview: true) }.buttonStyle(.borderedProminent)
                Button(T("Duplicate"), action: copy); Spacer(); Button(T("Delete"), role: .destructive, action: delete)
            }
        }
        Section(T("When it appears")) {
            Choose("When", $n.when) { $0.label }
            switch n.when {
            case .once:
                DatePicker(T("Date"), selection: .init(get: { n.date }, set: { n.date = Date(timeIntervalSince1970: ($0.timeIntervalSince1970 / 60).rounded(.down) * 60); n.set = .now }))
                if n.on, n.date <= n.set { Text(T("This time has already passed.")).foregroundStyle(.orange) }
            case .daily: DatePicker(T("Time"), selection: clock($n.time), displayedComponents: .hourAndMinute); days
            case .every:
                Stepper(T("Every %@ min", "\(n.every)"), value: $n.every, in: 5...720, step: 5)
                DatePicker(T("From"), selection: clock($n.time), displayedComponents: .hourAndMinute); DatePicker(T("To"), selection: clock($n.to), displayedComponents: .hourAndMinute); days
            case .app: AppList(title: "Apps", ids: $n.apps)
            case .below, .above:
                Slide("Battery", .init(get: { Double(n.percent) }, set: { n.percent = Int($0) }), 5...100, step: 1) { "\(Int($0))%" }
                if !prefs.c.has(.power) { Text(T("Battery is switched off under Alerts.")).foregroundStyle(.orange) }
            case .link: EmptyView()
            }
            LabeledContent(T("Shortcuts app")) { Button(T(copied ? "Copied" : "Copy the link")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(n.link, forType: .string); copied = true; DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false } } }
                .help(T("Open this link in the Shortcuts app to show the notification at any moment."))
            LabeledContent(T("Modes")) { Menu(n.modes.isEmpty ? T("Every mode") : prefs.c.modes.filter { n.modes.contains($0.id) }.map { T($0.name) }.joined(separator: ", ")) {
                Button(T("Every mode")) { n.modes = [] }; Divider()
                ForEach(prefs.c.modes) { m in Toggle(T(m.name), isOn: .init(get: { n.modes.contains(m.id) }, set: { on in n.modes.removeAll { $0 == m.id }; if on { n.modes.append(m.id) } })) } }.fixedSize() }
            if n.modes.isEmpty { Text(T("Modes that hide names, such as Presenting, skip it unless you pick them here.")).font(.callout).foregroundStyle(.secondary) }
        }
        Section(T("How it looks")) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 34), spacing: 6)], spacing: 6) { ForEach(Custom.icons, id: \.self) { i in
                Button { n.icon = i } label: { Image(systemName: i).font(.system(size: 15)).frame(width: 34, height: 30).background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(n.icon == i ? AnyShapeStyle(Color.accentColor.opacity(0.3)) : AnyShapeStyle(.quaternary.opacity(0.5)))).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel(i.replacingOccurrences(of: ".", with: " ")).accessibilityAddTraits(n.icon == i ? .isSelected : []) } }
            TextField(T("Or an emoji"), text: .init(get: { Custom.isEmoji(n.icon) ? n.icon : "" }, set: { s in if let e = s.last.map(String.init), Custom.isEmoji(e) { n.icon = e } else if s.isEmpty, Custom.isEmoji(n.icon) { n.icon = "bell.fill" } }), prompt: Text(verbatim: "🎉"))
            Picker(T("Shape"), selection: $n.pill) { Text(T("Banner")).tag(false); Text(T("Pill")).tag(true) }.pickerStyle(.segmented)
            Toggle(T("Own colour"), isOn: .init(get: { !n.color.isEmpty }, set: { n.color = $0 ? prefs.mode.look.accent : "" }))
            if !n.color.isEmpty { Shade(T("Colour"), selection: $n.color.color) }
            Slide("Size", $n.size, 0.6...1.8, step: 0.05)
            Toggle(T("Stays until you click it, for up to 10 minutes"), isOn: $n.stay)
            if !n.stay { Slide("Stays for", $n.seconds, 1...30, step: 1) { "\(Int($0)) s" } }
            Picker(T("Sound"), selection: .init(get: { n.sound }, set: { n.sound = $0; if !$0.isEmpty { Chime.play($0) } })) { Text(T("No sound")).tag(""); ForEach(Custom.sounds, id: \.self) { Text(verbatim: $0).tag($0) } }
        }
        Section(T("What it opens")) {
            Picker(T("Opens"), selection: .init(get: { n.go }, set: { n.go = $0; n.target = $0 == .page ? Page.home.rawValue : "" })) { ForEach(Custom.Go.allCases, id: \.self) { Text(T($0.label)).tag($0) } }
            switch n.go {
            case .nothing: EmptyView()
            case .link: TextField(T("Address"), text: $n.target, prompt: Text(verbatim: "example.com")); if !n.target.isEmpty, Custom.web(n.target) == nil { Text(T("This is not a web address.")).foregroundStyle(.orange) }
            case .app: LabeledContent(T("App")) { Button(n.target.isEmpty ? T("Choose an app…") : Pick.name(n.target)) { Pick.app { b, _ in if let i = b.bundleIdentifier { n.target = i } } } }
            case .page: Picker(T("Page")  , selection: $n.target) { ForEach(Page.allCases) { Text(T($0.label)).tag($0.rawValue) } }
            }
            if n.go == .link || n.go == .app { TextField(T("Words on the button"), text: $n.button, prompt: Text(T("Open"))) }
        }
    }
    private var days: some View { LabeledContent(T("Days")) { HStack(spacing: 4) { ForEach(1...7, id: \.self) { d in let on = n.days.contains(d)
        Button(Calendar.current.veryShortWeekdaySymbols[d - 1]) { if on { n.days.removeAll { $0 == d } } else { n.days.append(d) } }.buttonStyle(.bordered).tint(on ? .accentColor : .secondary).accessibilityLabel(Calendar.current.weekdaySymbols[d - 1]).accessibilityAddTraits(on ? .isSelected : []) } } } }
    private func clock(_ m: Binding<Int>) -> Binding<Date> { .init(get: { Calendar.current.date(bySettingHour: m.wrappedValue / 60 % 24, minute: m.wrappedValue % 60, second: 0, of: .now) ?? .now }, set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); m.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0) }) }
}
