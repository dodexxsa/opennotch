import SwiftUI

/// Shown once after installing, and again from Settings. Every step can be skipped.
@MainActor enum SetupWindow {
    static let window = AppWindow()
    static func show() { window.closed = { finish() }; window.show("opennotch", .init(width: 720, height: 600), resizable: false, SetupView(step: .init(rawValue: Prefs.shared.c.setupStep) ?? .welcome).inject(.shared)) }
    /// Closing the window counts as skipping the rest. Quitting does not: setup then continues at the same step.
    static func finish() { guard !Relaunch.quitting else { return }; Prefs.shared.c.setupStep = 0; if !Prefs.shared.c.setupDone { Prefs.shared.c.setupDone = true; Prefs.shared.saveNow(); AppModel.shared.settle() } }
}
struct SetupView: View {
    enum Step: Int, CaseIterable { case welcome, look, pages, popups, permissions, music, claude, modes, done
        var title: String { switch self { case .welcome: "Welcome to opennotch"; case .look: "Pick a look"; case .pages: "Pick your pages"; case .popups: "Pick a pop-up style"; case .permissions: "What it may use"; case .music: "Where do you listen?"; case .claude: "Claude Code"; case .modes: "Modes and Notchi"; case .done: "All set" } }
        var text: String { switch self { case .welcome: "The top of your screen, made useful. This takes about two minutes and you can skip any step."; case .look: "The real notch changes while you choose. Every detail can be changed later."; case .pages: "Switch off what you don't need, star your favourites and drag to change the order."; case .popups: "For volume, brightness, battery and everything else. Click one to see it at the top of the screen."
            case .permissions: "macOS asks for each of these. Nothing here is required, and what you skip simply stays off."; case .music: "Switch off the ones you don't use."; case .claude: "See what Claude is doing, get told when it finishes, and see how much of your plan is used."; case .modes: "Start with one mode. It can switch by itself later, for example to Gaming when a game starts."; case .done: "Move the pointer to the top centre of the screen to open the notch." } } }
    @State private var step: Step
    init(step: Step = .welcome) { _step = State(initialValue: step) }
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 7) { Text(T(step.title)).font(.system(size: 26, weight: .bold)); Text(T(step.text)).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 520).fixedSize(horizontal: false, vertical: true) }.padding(.top, 44).padding(.bottom, 14)
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack {
                Button(T("Back")) { go(-1) }.disabled(step == .welcome)
                Spacer(); HStack(spacing: 6) { ForEach(Step.allCases, id: \.self) { s in Circle().fill(s == step ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary)).frame(width: 7, height: 7) } }.accessibilityElement(children: .ignore).accessibilityLabel(T("Step %@ of %@", "\(step.rawValue + 1)", "\(Step.allCases.count)")); Spacer()
                if step != .welcome, step != .done { Button(T("Skip")) { go(1) } }
                Button(T(step == .done ? "Start using it" : step == .welcome ? "Set it up" : "Continue")) { step == .done ? SetupWindow.window.close() : go(1) }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }.padding(18)
        }.frame(width: 720, height: 600)
    }
    private func go(_ d: Int) { if let s = Step(rawValue: step.rawValue + d) { withAnimation(.snappy) { step = s }; prefs.c.setupStep = s.rawValue; prefs.saveNow() } }
    @ViewBuilder private var content: some View {
        switch step {
        case .welcome: VStack(spacing: 10) { Notchi(size: 120, live: true); Form { LanguagePicker(); LabeledContent(T("Have a settings file?")) { Button(T("Import settings…")) { SettingsFile.choose() } } }.formStyle(.grouped).scrollDisabled(true).frame(maxWidth: 480) }
        case .look: ScrollView { LookGrid().padding(.horizontal, 36).padding(.vertical, 8) }
        case .pages: PagesPicker().listStyle(.inset).frame(maxWidth: 440)
        case .popups: VStack(spacing: 14) { StyleRow(chosen: prefs.mode.style(.volume).style) { s in prefs.changeAll { $0.style = s }; prefs.preview(.volume) }.padding(.horizontal, 48); HStack { Text(T("See another one:")).foregroundStyle(.secondary); ForEach([Event.plugged, .deviceOn, .claudeDone], id: \.self) { e in Button(T(e.label)) { prefs.preview(e) } } } }
        case .permissions: Form { PermissionList(shown: Permission.allCases.filter { $0 != .microphone }) }.formStyle(.grouped)
        case .music: Form { PlayerChoices() }.formStyle(.grouped)
        case .claude: ClaudeSetup()
        case .modes: VStack(spacing: 18) { ModeGrid().padding(.horizontal, 60); HStack(spacing: 20) { Notchi(size: 90, live: true); Form { TextField(T("Its name"), text: $prefs.c.petName); Shade(T("Colour"), selection: $prefs.c.petColor.color, supportsOpacity: false); Picker(T("Wears"), selection: $prefs.c.petHat) { ForEach(PetFace.hats, id: \.self) { Text(T($0)).tag($0) } } }.formStyle(.grouped).scrollDisabled(true).frame(width: 380, height: 170) } }
        case .done: DoneStep()
        }
    }
}
private struct ClaudeSetup: View {
    @EnvironmentObject var claude: ClaudeService
    var body: some View {
        VStack(spacing: 14) {
            ClaudeMark().fill(Color(red: 0.85, green: 0.47, blue: 0.34)).frame(width: 54, height: 54).padding(.top, 18)
            if ClaudeService.program() == nil { Text(T("Claude Code is not installed on this Mac. You can skip this.")) } else {
                switch claude.limitState {
                case .ready: Label(T("Signed in. Your limits show on the Claude page."), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                case .loading, .unknown: ProgressView().controlSize(.small); Text(T("Checking…")).foregroundStyle(.secondary)
                case .signedOut, .unavailable: Text(T("Following sessions works already. To see your limits, sign in once. This opens Claude's own sign-in in Terminal; opennotch never sees it.")).multilineTextAlignment(.center).frame(maxWidth: 420)
                    HStack { Button(T("Sign in…")) { claude.signIn() }.buttonStyle(.borderedProminent); Button(T("Check again")) { claude.checkLimits(olderThan: 0) } } }
            }
            Form { FeatureToggle(.claude) }.formStyle(.grouped).frame(maxWidth: 420, maxHeight: 90)
        }.task { // each look starts Claude's own program, so stop as soon as it is signed in
            claude.checkLimits(olderThan: 8); while !Task.isCancelled, claude.limitState != .ready { try? await Task.sleep(for: .seconds(15)); if !Task.isCancelled, claude.limitState != .ready { claude.checkLimits(olderThan: 8) } } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in if claude.limitState != .ready { claude.checkLimits(olderThan: 4) } }
    }
}
private struct DoneStep: View {
    @ObservedObject private var watch = PermissionWatch.shared
    var body: some View {
        let all = Permission.allCases.filter { $0 != .microphone }, on = all.filter { watch.states[$0] == .allowed }, off = all.filter { watch.states[$0] != nil && watch.states[$0] != .allowed }
        VStack(spacing: 16) {
            Notchi(size: 110, live: true).onAppear { AppModel.shared.pet.cheer() }
            VStack(alignment: .leading, spacing: 8) {
                if !on.isEmpty { Label(T("On: %@", on.map { T($0.label) }.joined(separator: ", ")), systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                if !off.isEmpty { Label(T("Skipped: %@", off.map { T($0.label) }.joined(separator: ", ")), systemImage: "circle.dashed").foregroundStyle(.secondary) }
                Label(T("Settings: open the notch and click the gear"), systemImage: "gearshape")
            }.frame(maxWidth: 520, alignment: .leading)
            Form { LoginToggle() }.formStyle(.grouped).scrollDisabled(true).frame(maxWidth: 420, maxHeight: 80)
        }.task { await watch.look() }
    }
}
