import SwiftUI
import Translation
import UniformTypeIdentifiers

// MARK: Shared pieces

struct FieldStyle: ViewModifier { var height: CGFloat = 36; func body(content: Content) -> some View { content.textFieldStyle(.plain).padding(.horizontal, 14).frame(height: height).background(RoundedRectangle(cornerRadius: min(12, height / 2), style: .continuous).fill(Ink.fill)) } }
extension View { func field(_ h: CGFloat = 36) -> some View { modifier(FieldStyle(height: h)) }
    func card(_ on: Bool = false) -> some View { background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.text.opacity(on ? 0.18 : 0.08))) } }
/// Centred title, explanation and one button, for empty pages and missing permissions.
struct EmptyNote: View {
    var title: String, detail: String, button: String?, action: () -> Void = {}
    var body: some View {
        VStack(spacing: 6) {
            Text(T(title)).font(.ui(size: 15, weight: .semibold)); Text(T(detail)).foregroundStyle(Ink.second).multilineTextAlignment(.center).frame(maxWidth: 380).fixedSize(horizontal: false, vertical: true)
            if let button { Button(T(button), action: action).buttonStyle(PillStyle(height: 30)).padding(.top, 7) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.bottom, 14)
    }
}
struct TextButton: View { var title: String, tint = Ink.text, action: () -> Void
    init(_ t: String, _ tint: Color = Ink.text, _ a: @escaping () -> Void) { title = t; self.tint = tint; action = a }
    var body: some View { Button(action: action) { Text(T(title)).fontWeight(.semibold).foregroundStyle(tint).lineLimit(1).frame(minHeight: 28).contentShape(Rectangle()) }.buttonStyle(IconStyle()) } }

// MARK: Tools

enum Tool: String, CaseIterable, Identifiable { case calculator, currency, translate, color, text, record
    var id: String { rawValue }
    var label: String { switch self { case .calculator: "Calculator"; case .currency: "Currency"; case .translate: "Translate"; case .color: "Colours"; case .text: "Text from image"; case .record: "Record screen" } }
    var icon: String { switch self { case .calculator: "plus.forwardslash.minus"; case .currency: "dollarsign.arrow.circlepath"; case .translate: "character.bubble"; case .color: "eyedropper"; case .text: "text.viewfinder"; case .record: "record.circle" } } }
struct ToolsPage: View {
    @AppStorage("tool") private var tool = Tool.calculator
    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Tool.allCases) { t in
                    Button { tool = t } label: { HStack(spacing: 9) { Image(systemName: t.icon).frame(width: 20); Text(T(t.label)).lineLimit(1).minimumScaleFactor(0.75); Spacer(minLength: 0) }.fontWeight(tool == t ? .semibold : .regular).padding(.horizontal, 10).frame(height: 34).card(tool == t).opacity(tool == t ? 1 : 0.85).contentShape(Rectangle()) }.buttonStyle(.plain)
                }
            }.frame(width: 160)
            Group { switch tool { case .calculator: CalculatorTool(); case .currency: CurrencyTool(); case .translate: TranslateTool(); case .color: ColorTool(); case .text: TextTool(); case .record: RecordTool() } }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }.padding(.init(top: 8, leading: 20, bottom: 18, trailing: 22))
    }
}
struct CalculatorTool: View {
    @EnvironmentObject var rates: Rates
    @AppStorage("calc") private var line = ""
    @State private var copied = false
    @FocusState private var focus: Bool
    private let keys = [["7", "8", "9", "÷", "("], ["4", "5", "6", "×", ")"], ["1", "2", "3", "−", "%"], ["0", ".", "⌫", "+", "="]]
    var body: some View {
        let a = Calculator.answer(line, rates: rates.table, home: Prefs.shared.c.to)
        VStack(spacing: 8) {
            TextField("", text: $line, prompt: Text(T("12*(3+4)  or  20 usd in eur")).foregroundStyle(Ink.third)).font(.ui(size: 17)).focused($focus).onSubmit(copy).field(42).accessibilityLabel(T("Calculation"))
            Button(action: copy) {
                HStack { Text(copied ? T("Copied") : a?.text ?? " ").font(.ui(size: 26, weight: .semibold)).monospacedDigit().foregroundStyle(copied ? Ink.green : Ink.accent).lineLimit(1).minimumScaleFactor(0.4); Spacer(); if a != nil, !copied { Image(systemName: "doc.on.doc").foregroundStyle(Ink.third) } }.padding(.horizontal, 6).frame(height: 36).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(a == nil).help(T("Return copies the answer"))
            Grid(horizontalSpacing: 6, verticalSpacing: 6) { ForEach(keys, id: \.self) { r in GridRow { ForEach(r, id: \.self) { k in
                Button { press(k) } label: { Text(k).font(.ui(size: 15, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 34).card(k == "=").contentShape(Rectangle()) }.buttonStyle(.plain) } } } }
        }.onAppear { rates.refresh(); NotchKeyboard.take(); focus = true }
    }
    private func press(_ k: String) {
        switch k { case "⌫": if !line.isEmpty { line.removeLast() }; case "=": if let a = Calculator.answer(line, rates: rates.table) { line = a.unit.isEmpty ? "\(a.value == a.value.rounded() && abs(a.value) < 1e15 ? String(Int(a.value)) : String(a.value))" : line; copy() }; default: line += k }
    }
    private func copy() {
        guard let a = Calculator.answer(line, rates: rates.table, home: Prefs.shared.c.to) else { return }
        ScreenTools.copy(a.text); copied = true; DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { copied = false }
    }
}
struct CurrencyTool: View {
    @EnvironmentObject var rates: Rates
    @EnvironmentObject var prefs: Prefs
    @FocusState private var focus: Bool
    var body: some View {
        let v = Calculator.evaluate(prefs.c.amount), r = v.flatMap { Calculator.convert($0, prefs.c.from, prefs.c.to, rates.table) }
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) { TextField("", text: $prefs.c.amount).font(.ui(size: 20, weight: .semibold)).focused($focus).field(44); menu($prefs.c.from) }
            HStack(spacing: 10) {
                Text(r.map { Calculator.format($0, digits: abs($0) >= 1 ? 2 : 6) } ?? "–").font(.ui(size: 28, weight: .semibold)).foregroundStyle(Ink.accent).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 14)
                Button { (prefs.c.from, prefs.c.to) = (prefs.c.to, prefs.c.from) } label: { Image(systemName: "arrow.up.arrow.down").fontWeight(.semibold) }.buttonStyle(PillStyle(height: 34, round: true)).help(T("Swap")).accessibilityLabel(T("Swap"))
                menu($prefs.c.to)
            }
            if let one = Calculator.convert(1, prefs.c.from, prefs.c.to, rates.table) { Text("1 \(prefs.c.from) = \(Calculator.money(one, prefs.c.to))").foregroundStyle(Ink.second) }
            Spacer(minLength: 0)
            HStack(spacing: 7) {
                if rates.loading { ProgressView().controlSize(.mini) } else { Circle().fill(rates.offline ? Ink.amber : rates.saved == nil ? Ink.red : Ink.green).frame(width: 7, height: 7) }
                if let d = rates.saved?.date { Text(rates.offline ? T("Offline. Rates from %@", d.formatted(date: .abbreviated, time: .shortened)) : T("Rates from %@", d.formatted(date: .omitted, time: .shortened))) } else { Text(T(rates.loading ? "Getting rates…" : "No rates yet. Connect to the internet once.")) }
            }.font(.ui(size: 12)).foregroundStyle(Ink.second)
        }.onAppear { rates.refresh(olderThan: 60); NotchKeyboard.take(); focus = true }
    }
    private func menu(_ c: Binding<String>) -> some View {
        Picker("", selection: c) {
            let top = ["USD", "EUR", "GBP", "GEL", "BTC"]
            ForEach(top, id: \.self) { Text($0).tag($0) }; Divider()
            ForEach(Array(Set(rates.codes + [c.wrappedValue])).filter { !top.contains($0) }.sorted(), id: \.self) { Text("\($0)  \(Locale.current.localizedString(forCurrencyCode: $0) ?? "")").tag($0) }
        }.labelsHidden().frame(width: 104)
    }
}
struct TranslateTool: View {
    @EnvironmentObject var prefs: Prefs
    @State private var text = ""
    @State private var result = ""
    @State private var busy = false
    @State private var problem = ""
    @State private var config: TranslationSession.Configuration?
    @State private var languages: [String] = []
    @FocusState private var focus: Bool
    var body: some View {
        VStack(spacing: 8) {
            HStack { pick($prefs.c.translateFrom); Button { (prefs.c.translateFrom, prefs.c.translateTo) = (prefs.c.translateTo, prefs.c.translateFrom); if !result.isEmpty { text = result }; go() } label: { Image(systemName: "arrow.left.arrow.right") }.buttonStyle(IconStyle()).accessibilityLabel(T("Swap")); pick($prefs.c.translateTo); Spacer()
                if busy { ProgressView().controlSize(.small) }; Button(T("Translate"), action: go).buttonStyle(PillStyle(height: 28, fill: Ink.accent.opacity(0.32))).disabled(text.isEmpty) }
            TextEditor(text: $text).font(.ui(size: 14)).scrollContentBackground(.hidden).focused($focus).padding(8).card().frame(height: 88)
                .onKeyPress(.return, phases: .down) { k in if k.modifiers.contains(.command) { go(); return .handled }; return .ignored }
            ScrollView { Text(problem.isEmpty ? result.isEmpty ? T("Translated on this Mac. Nothing is sent anywhere.") : result : problem).font(.ui(size: 14)).foregroundStyle(problem.isEmpty ? result.isEmpty ? Ink.third : Ink.text : Ink.amber).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.padding(10).card()
            if !result.isEmpty { HStack { Spacer(); TextButton("Copy") { ScreenTools.copy(result) } }.frame(height: 22) }
        }
        .translationTask(config) { s in
            busy = true; defer { busy = false }
            do { result = try await s.translate(text).targetText; problem = "" } catch { if !Task.isCancelled { problem = T("These languages could not be translated: %@", error.localizedDescription) } }
        }
        .task { languages = Array(Set(await LanguageAvailability().supportedLanguages.compactMap { $0.languageCode?.identifier })).sorted { name($0) < name($1) }; focus = true }
    }
    private func name(_ c: String) -> String { Locale.current.localizedString(forLanguageCode: c)?.capitalized ?? c }
    private func pick(_ b: Binding<String>) -> some View { Picker("", selection: b) { ForEach(languages.isEmpty ? [b.wrappedValue] : languages, id: \.self) { Text(name($0)).tag($0) } }.labelsHidden().fixedSize() }
    private func go() {
        guard !text.isEmpty else { return }; result = ""; problem = ""
        let s = Locale.Language(identifier: prefs.c.translateFrom), t = Locale.Language(identifier: prefs.c.translateTo)
        if config?.source == s, config?.target == t { config?.invalidate() } else { config = .init(source: s, target: t) }
    }
}
struct ColorTool: View {
    @EnvironmentObject var tools: ScreenTools
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack { Button { tools.pickColor() } label: { Label(T("Pick a colour"), systemImage: "eyedropper") }.buttonStyle(PillStyle(fill: Ink.accent.opacity(0.32))); Spacer()
                Picker("", selection: $prefs.c.colorFormat) { ForEach(["HEX", "RGB", "HSL", "Swift"], id: \.self) { Text($0) } }.labelsHidden().fixedSize() }
            if prefs.c.colors.isEmpty { Text(T("Colours you pick are copied and kept here")).foregroundStyle(Ink.second) }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 8), spacing: 10) {
                ForEach(prefs.c.colors, id: \.self) { h in Button { ScreenTools.copy(ScreenTools.write(h, prefs.c.colorFormat)) } label: { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(hex: h)).frame(height: 38).overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Ink.text.opacity(0.2))) }.buttonStyle(.plain).help(ScreenTools.write(h, prefs.c.colorFormat)).accessibilityLabel(h) }
            }
            if let h = prefs.c.colors.first { Text(ScreenTools.write(h, prefs.c.colorFormat)).font(.ui(size: 13, design: .monospaced)).textSelection(.enabled) }
        }
    }
}
struct TextTool: View {
    @EnvironmentObject var tools: ScreenTools
    @State private var over = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack { Button { tools.textFromScreen() } label: { Label(T("Select on screen"), systemImage: "text.viewfinder") }.buttonStyle(PillStyle(fill: Ink.accent.opacity(0.32)))
                Button(T("Paste image")) { tools.read(NSImage(pasteboard: .general)) }.buttonStyle(PillStyle()); Spacer(); if tools.reading { ProgressView().controlSize(.small) } }
            if !tools.problem.isEmpty { Text(tools.problem).foregroundStyle(Ink.amber) }
            ScrollView { Text(tools.text.isEmpty ? T("Drop a picture here. Its words are read on this Mac and copied.") : tools.text).foregroundStyle(tools.text.isEmpty ? Ink.second : Ink.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.padding(12).card(over)
                .background(ShelfDropTarget(hovering: $over) { pb in tools.read(ShelfIntake.files(pb).first.flatMap { NSImage(contentsOf: $0) } ?? NSImage(pasteboard: pb)); return true })
            if !tools.text.isEmpty { HStack { Text(T("Copied")).foregroundStyle(Ink.green); Spacer(); TextButton("Copy") { ScreenTools.copy(tools.text) }; TextButton("Clear") { tools.text = "" } }.frame(height: 22) }
        }
    }
}
struct RecordTool: View {
    @EnvironmentObject var tools: ScreenTools
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let s = tools.recording {
                HStack(spacing: 10) { Circle().fill(Ink.red).frame(width: 12, height: 12); Text(s, style: .timer).font(.ui(size: 30, weight: .medium)).monospacedDigit() }
                Button { tools.stopRecording() } label: { Label(T("Stop"), systemImage: "stop.fill") }.buttonStyle(PillStyle(fill: Ink.red.opacity(0.4)))
            } else {
                HStack { Button { tools.record(area: false) } label: { Label(T("Whole screen"), systemImage: "display") }.buttonStyle(PillStyle()); Button { tools.record(area: true) } label: { Label(T("Choose an area"), systemImage: "rectangle.dashed") }.buttonStyle(PillStyle()) }
                Toggle(T("Record the microphone"), isOn: $prefs.c.recordMic).toggleStyle(.switch).controlSize(.small)
                Text(T("Videos are saved in Movies and put on the shelf.")).foregroundStyle(Ink.second)
            }
            if !tools.problem.isEmpty { Text(tools.problem).foregroundStyle(Ink.amber) }
        }
    }
}

// MARK: Notes and to-dos

struct NotesPage: View {
    @EnvironmentObject var notes: Notes
    @EnvironmentObject var prefs: Prefs
    @State private var find = ""
    @State private var sent = ""
    @FocusState private var focus: Bool
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 8) {
                HStack(spacing: 6) { TextField("", text: $find, prompt: Text(T("Search")).foregroundStyle(Ink.third)).field(30); Button { notes.add(); find = ""; focus = true } label: { Image(systemName: "square.and.pencil") }.buttonStyle(IconStyle()).accessibilityLabel(T("New note")) }
                ScrollView { LazyVStack(spacing: 2) { ForEach(notes.notes.filter { find.isEmpty || $0.text.localizedCaseInsensitiveContains(find) }) { n in
                    Button { notes.chosen = n.id } label: { VStack(alignment: .leading, spacing: 1) { Text(n.title).fontWeight(.semibold).lineLimit(1); Text(n.date.formatted(.relative(presentation: .named))).font(.ui(size: 11.5)).foregroundStyle(Ink.second) }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.vertical, 6).card(notes.chosen == n.id).contentShape(Rectangle()) }.buttonStyle(.plain) } } }.scrollIndicators(.never)
            }.frame(width: 180)
            VStack(spacing: 6) {
                TextEditor(text: Binding(get: { notes.text }, set: { notes.text = $0 })).font(.ui(size: 14)).lineSpacing(3).scrollContentBackground(.hidden).focused($focus).padding(8).card()
                    .overlay(alignment: .topLeading) { if notes.text.isEmpty { Text(T("Write something…")).font(.ui(size: 14)).foregroundStyle(Ink.third).padding(.init(top: 8, leading: 13, bottom: 0, trailing: 0)).allowsHitTesting(false) } }
                HStack(spacing: 14) {
                    if notes.deleted != nil { TextButton("Undo delete", Ink.accent) { notes.undo() } } else if !sent.isEmpty { Text(sent).foregroundStyle(Ink.green).lineLimit(1) }
                    Spacer()
                    if let v = vault, let n = notes.notes.first(where: { $0.id == notes.chosen }), !n.text.isEmpty { TextButton("Send to Obsidian") { do { try Notes.send(n, to: v); sent = T("Saved in %@", v.lastPathComponent) } catch { sent = ""; NSSound.beep() } } }
                    if let id = notes.chosen { TextButton("Delete") { notes.delete(id) } }
                }.frame(height: 26)
            }
        }.padding(.init(top: 8, leading: 20, bottom: 14, trailing: 20)).onAppear { NotchKeyboard.take(); focus = true }.onDisappear { notes.saveNow() }
    }
    private var vault: URL? { let v = Notes.vaults(); return v.first { $0.path == prefs.c.vault } ?? v.first }
}
struct TodosPage: View {
    @EnvironmentObject var todos: Todos
    @State private var draft = ""
    var body: some View {
        if !todos.allowed { EmptyNote(title: "To-dos use Apple Reminders", detail: "Allow access and today's reminders show up here.", button: todos.access == .notDetermined ? "Allow…" : "Open Settings") { if todos.access == .notDetermined { Task { await todos.request() } } else { Permission.reminders.openSettings() } } } else {
            VStack(spacing: 8) {
                HStack { TextField("", text: $draft, prompt: Text(T("Buy milk tomorrow 5pm")).foregroundStyle(Ink.third)).onSubmit { if todos.add(draft) { draft = "" } }.field(36); Button { if todos.add(draft) { draft = "" } } label: { Image(systemName: "plus").fontWeight(.semibold) }.buttonStyle(PillStyle(height: 34, round: true)).accessibilityLabel(T("Add")) }
                if todos.items.isEmpty { EmptyNote(title: "All done", detail: "Nothing is due today.", button: nil) } else { ScrollView { VStack(spacing: 0) { ForEach(todos.items) { TodoRow(t: $0) } } }.scrollIndicators(.never) }
            }.padding(.init(top: 8, leading: 20, bottom: 16, trailing: 20))
        }
    }
}
struct TodoRow: View {
    var t: Todo; var compact = false
    @EnvironmentObject var todos: Todos
    var body: some View {
        Button { todos.toggle(t) } label: { HStack(spacing: 10) {
            Image(systemName: t.done ? "checkmark.circle.fill" : "circle").font(.icon(size: compact ? 14 : 17)).foregroundStyle(t.color)
            Text(t.title).strikethrough(t.done).foregroundStyle(t.done ? Ink.third : Ink.text).lineLimit(1); Spacer(minLength: 4)
            if !compact, let d = t.due { Text(t.timed ? (Calendar.current.isDateInToday(d) ? PlannerFormat.time(d) : PlannerFormat.day(d)) : PlannerFormat.day(d)).font(.ui(size: 12)).foregroundStyle(t.late ? Ink.red : Ink.second) }
        }.frame(height: compact ? 24 : 34).contentShape(Rectangle()) }.buttonStyle(.plain)
    }
}

// MARK: Apps and switches

struct LauncherGrid: View {
    var columns: Int, limit = 99, editing = false
    @EnvironmentObject var prefs: Prefs
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns), spacing: 8) {
            ForEach(prefs.c.launcher.prefix(limit), id: \.self) { p in
                let name = FileManager.default.displayName(atPath: p).replacingOccurrences(of: ".app", with: "")
                Button { if !editing { AppModel.shared.notch.close(); if !NSWorkspace.shared.open(URL(fileURLWithPath: p)) { NSSound.beep() } } } label: {
                    VStack(spacing: 4) { Image(nsImage: NSWorkspace.shared.icon(forFile: p)).resizable().frame(width: 44, height: 44); Text(name).font(.ui(size: 11.5)).lineLimit(1) }.frame(maxWidth: .infinity).contentShape(Rectangle())
                }.buttonStyle(IconStyle()).help(name)
                    .overlay(alignment: .topTrailing) { if editing { Button { withAnimation(.snappy) { prefs.c.launcher.removeAll { $0 == p } } } label: { Image(systemName: "minus.circle.fill").font(.icon(size: 17)).symbolRenderingMode(.palette).foregroundStyle(Ink.inverse, Ink.red) }.buttonStyle(.plain).accessibilityLabel(T("Remove %@", name)) } }
                    .draggable(p).dropDestination(for: String.self) { d, _ in move(d.first, before: p) }
                    .contextMenu { Button(T("Remove")) { prefs.c.launcher.removeAll { $0 == p } }; Button(T("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p)]) } }
            }
        }
    }
    private func move(_ a: String?, before b: String) -> Bool {
        guard let a, a != b, prefs.c.launcher.contains(a) else { return false }
        withAnimation(.snappy) { var l = prefs.c.launcher; let forward = l.firstIndex(of: a)! < l.firstIndex(of: b)!; l.removeAll { $0 == a }; l.insert(a, at: l.firstIndex(of: b)! + (forward ? 1 : 0)); prefs.c.launcher = l }; return true
    }
}
struct LauncherPage: View {
    @EnvironmentObject var prefs: Prefs
    @State private var editing = false
    @State private var over = false
    var body: some View {
        VStack(spacing: 6) {
            if prefs.c.launcher.isEmpty { EmptyNote(title: "No apps yet", detail: "Add your favourite apps, files and folders, or drop them here.", button: nil) } else { ScrollView { LauncherGrid(columns: 7, editing: editing).padding(.top, 6) }.scrollIndicators(.never) }
            HStack(spacing: 18) { Text(T("Drag to reorder")).foregroundStyle(Ink.second); Spacer(); TextButton("Add…") { Self.add() }; if !prefs.c.launcher.isEmpty { TextButton(editing ? "Done" : "Edit") { editing.toggle() } } }.frame(height: 28)
        }.padding(.init(top: 4, leading: 22, bottom: 12, trailing: 22)).background { if over { RoundedRectangle(cornerRadius: 18).fill(Ink.accent.opacity(0.18)).padding(8) } }
            .background(ShelfDropTarget(hovering: $over) { pb in let u = ShelfIntake.files(pb); Self.keep(u); return !u.isEmpty })
    }
    static func keep(_ u: [URL]) { for p in u.map(\.path) where !Prefs.shared.c.launcher.contains(p) { Prefs.shared.c.launcher.append(p) } }
    static func add() {
        let p = NSOpenPanel(); p.directoryURL = URL(fileURLWithPath: "/Applications"); p.canChooseDirectories = true; p.allowsMultipleSelection = true; p.treatsFilePackagesAsDirectories = false; p.prompt = T("Add")
        AppModel.shared.notch.close(); NSApp.activate(); p.begin { r in if r == .OK { keep(p.urls) } }
    }
}
struct SwitchesPage: View {
    @EnvironmentObject var awake: Awake
    @EnvironmentObject var prefs: Prefs
    @State private var states: [QuickSwitch: Bool] = [:]
    @State private var outputs: [SoundDevice] = []
    @State private var minutes = 45
    @State private var until = Date.now.addingTimeInterval(3600)
    private let usable = QuickSwitch.allCases.filter(SwitchBoard.works)
    var body: some View {
        HStack(alignment: .top, spacing: 22) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(usable) { q in
                    let on = states[q] ?? false
                    Button { SwitchBoard.flip(q); DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: read) } label: {
                        VStack(spacing: 6) { Image(systemName: q.icon).font(.icon(size: 18)).frame(height: 22); Text(T(q.label)).font(.ui(size: 11.5, weight: .medium)).multilineTextAlignment(.center).lineLimit(2, reservesSpace: true) }
                            .foregroundStyle(on ? Ink.inverse : Ink.text).frame(maxWidth: .infinity).padding(.vertical, 9).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(on ? Ink.accent : Ink.fill)).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityValue(states[q] == nil ? "" : on ? T("On") : T("Off"))
                }
            }.frame(maxWidth: .infinity)
            VLine()
            VStack(alignment: .leading, spacing: 8) {
                HStack { Label(T("Keep awake"), systemImage: "cup.and.saucer.fill").font(.ui(size: 14, weight: .semibold)); Spacer()
                    if awake.on { if let u = awake.until { Text(u, style: .timer).monospacedDigit().foregroundStyle(Ink.accent) } else { Text(T("Always")).foregroundStyle(Ink.accent) } } }
                if awake.on { Button(T("Let it sleep again")) { awake.stop() }.buttonStyle(PillStyle(height: 28, fill: Ink.accent.opacity(0.32))) } else {
                    HStack(spacing: 6) { Stepper(value: $minutes, in: 1...1440) { TextField("", value: $minutes, format: .number).multilineTextAlignment(.trailing).frame(width: 34).field(28) }; Text(T("min")).foregroundStyle(Ink.second); Button(T("Start")) { awake.start(minutes: min(1440, max(1, minutes))) }.buttonStyle(PillStyle(height: 28)); Spacer(); Button(T("Always")) { awake.start() }.buttonStyle(PillStyle(height: 28)) }
                    HStack(spacing: 6) { DatePicker(T("Until"), selection: $until, displayedComponents: .hourAndMinute).fixedSize(); Button(T("Start")) { awake.start(until: until) }.buttonStyle(PillStyle(height: 28)) }
                }
                Divider().padding(.vertical, 2)
                Label(T("Sound output"), systemImage: "speaker.wave.2.fill").font(.ui(size: 14, weight: .semibold))
                ScrollView { VStack(spacing: 2) { ForEach(outputs) { d in
                    Button { SoundDevices.use(d.id); DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: read) } label: { HStack(spacing: 9) { Image(systemName: d.icon).frame(width: 20); Text(d.name).lineLimit(1); Spacer(); if let v = d.volume { Text("\(Int((v * 100).rounded()))").foregroundStyle(Ink.second).monospacedDigit() }; Image(systemName: "checkmark").fontWeight(.bold).opacity(d.current ? 1 : 0) }.padding(.horizontal, 10).frame(height: 30).card(d.current).contentShape(Rectangle()) }.buttonStyle(.plain) } } }.scrollIndicators(.never)
            }.frame(width: 290)
        }.padding(.init(top: 8, leading: 22, bottom: 16, trailing: 22)).onAppear(perform: read)
    }
    private func read() { for q in usable { states[q] = SwitchBoard.state(q) }; outputs = SoundDevices.outputs() }
}

// MARK: Stats

struct StatsPage: View {
    @EnvironmentObject var stats: Stats
    var body: some View {
        let s = stats.now
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                gauge("Processor", s.cpu, "\(Int(s.cpu * 100))%"); gauge("Memory", s.memory, "\(gb(s.memoryUsed)) / \(gb(s.memoryTotal))"); gauge("Storage", s.disk, T("%@ free", gb(s.diskFree)))
            }
            HStack(spacing: 14) {
                fact("arrow.down", "Download", Stats.speed(s.down)); fact("arrow.up", "Upload", Stats.speed(s.up))
                if let h = s.health { fact("battery.100percent", "Battery health", "\(h)%" + (s.cycles.map { " · " + T("%@ cycles", "\($0)") } ?? "")) }
                fact("clock.arrow.circlepath", "Running for", PowerService.length(max(1, Int(s.uptime / 60))))
            }
        }.padding(.init(top: 8, leading: 22, bottom: 16, trailing: 22)).onAppear { stats.watch(true) }.onDisappear { stats.watch(false) }
    }
    private func gb(_ b: Double) -> String { ByteCountFormatter.string(fromByteCount: Int64(b), countStyle: b > 0 && b.truncatingRemainder(dividingBy: 1024) == 0 && b < 2e11 ? .memory : .file) }
    private func gauge(_ n: String, _ v: Double, _ t: String) -> some View {
        HStack(spacing: 12) { ZStack { ProgressRing(value: v, tint: v > 0.9 ? Ink.red : v > 0.75 ? Ink.amber : Ink.accent, size: 54, line: 6); Text("\(Int((v * 100).rounded()))").fontWeight(.semibold).monospacedDigit() }
            VStack(alignment: .leading, spacing: 2) { Text(T(n)).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.7); Text(t).font(.ui(size: 12)).foregroundStyle(Ink.second).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8) }; Spacer(minLength: 0) }.padding(12).card().accessibilityElement(children: .combine)
    }
    private func fact(_ i: String, _ n: String, _ v: String) -> some View { VStack(alignment: .leading, spacing: 3) { Label(T(n), systemImage: i).font(.ui(size: 12)).foregroundStyle(Ink.second).lineLimit(1); Text(v).fontWeight(.semibold).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8) }.frame(maxWidth: .infinity, alignment: .leading).padding(12).card() }
}
