import SwiftUI
struct ConvertPage: View {
    @EnvironmentObject var q: ConvertQueue
    @EnvironmentObject var prefs: Prefs
    @State private var over = false
    var body: some View {
        let t = Converter.shared(q.files)
        VStack(spacing: 10) {
            if q.files.isEmpty {
                VStack(spacing: 7) { Image(systemName: "arrow.triangle.2.circlepath").font(.icon(size: 26, weight: .medium)).foregroundStyle(Ink.accent); Text(T("Drop files to convert")).font(.ui(size: 16, weight: .semibold)); Text(T("Pictures, documents, sound, video, data and archives")).foregroundStyle(Ink.second); Button(T("Choose files…"), action: choose).buttonStyle(PillStyle(height: 28)).padding(.top, 4) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity).overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(over ? Ink.text : Ink.accent.opacity(0.7), style: .init(lineWidth: 1.6, dash: [7, 6])))
            } else {
                HStack(spacing: 10) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: q.files[0].path)).resizable().frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 1) { Text(q.files.count == 1 ? q.files[0].lastPathComponent : T("%@ files", "\(q.files.count)")).fontWeight(.semibold).lineLimit(1).truncationMode(.middle); Text(T(t.isEmpty ? "There is nothing sensible to turn this into" : "Turn into")).foregroundStyle(Ink.second) }
                    Spacer(); if q.running { ProgressView().controlSize(.small) } else { TextButton("Other files") { q.take([]) } } }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 7), spacing: 7) { ForEach(t, id: \.self) { f in Button { q.convert(to: f) } label: { Text(f == Converter.unpack ? T("Unpack") : f.uppercased()).font(.ui(size: 13, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 34).card().contentShape(Rectangle()) }.buttonStyle(.plain).disabled(q.running) } }
                if !q.problems.isEmpty { Text(q.problems.joined(separator: "\n")).foregroundStyle(Ink.amber).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading) }
                if !q.made.isEmpty { HStack { Image(systemName: "checkmark.circle.fill").foregroundStyle(Ink.green); Text(q.made.count == 1 ? q.made[0].lastPathComponent : T("%@ files", "\(q.made.count)")).lineLimit(1).truncationMode(.middle); Spacer(); TextButton("Open") { NSWorkspace.shared.open(q.made[0]) }; TextButton("Show") { NSWorkspace.shared.activateFileViewerSelecting(q.made) } } }
                Spacer(minLength: 0)
                HStack(spacing: 10) { Text(T("Quality")).foregroundStyle(Ink.second); Slider(value: $prefs.c.convertQuality, in: 0.3...1).frame(width: 120).controlSize(.small); Text("\(Int(prefs.c.convertQuality * 100))%").monospacedDigit().foregroundStyle(Ink.second); Spacer(); Toggle(T("Put on the shelf"), isOn: $prefs.c.convertToShelf).toggleStyle(.checkbox) }
            }
        }.padding(.init(top: 8, leading: 22, bottom: 18, trailing: 22)).background(ShelfDropTarget(hovering: $over) { pb in let u = ShelfIntake.files(pb); if !u.isEmpty { DispatchQueue.main.async { q.take(u) } }; return !u.isEmpty })
    }
    private func choose() { let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.canChooseDirectories = true; AppModel.shared.notch.close(); NSApp.activate(); p.begin { r in if r == .OK { q.take(p.urls); AppModel.shared.notch.open(.convert) } } }
}
