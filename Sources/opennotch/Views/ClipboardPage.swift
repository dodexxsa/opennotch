import SwiftUI

struct ClipboardPage: View {
    @EnvironmentObject var clipboard: ClipboardService
    @State private var copied: UUID?
    @State private var find = ""
    @State private var only = "All"
    private static let kinds = ["All", "Text", "Links", "Images", "Files"]
    private var shown: [Clip] { clipboard.clips.filter { c in
        let k = switch c.kind { case .text: "Text"; case .link: "Links"; case .image: "Images"; case .files: "Files" }
        return (only == "All" || k == only) && (find.isEmpty || (c.words ?? "").localizedCaseInsensitiveContains(find) || (c.app ?? "").localizedCaseInsensitiveContains(find)) } }
    var body: some View {
        VStack(spacing: 0) {
            if clipboard.blocked {
                message("Let opennotch see what you copy", "macOS asks first. In the list that opens, set opennotch to Allow. Copies stay in memory and are never saved.") {
                    Button("Allow…") { clipboard.requestAccess() }.buttonStyle(PillStyle(height: 30)) }
            } else if clipboard.clips.isEmpty {
                message(clipboard.paused ? "Clipboard history is paused" : "Nothing copied yet", clipboard.paused ? "Turn it on to keep what you copy" : "Text, links, images and files you copy show up here") {
                    if clipboard.paused { Button("Turn on") { clipboard.paused = false }.buttonStyle(PillStyle(height: 30)) } }
            } else {
                HStack(spacing: 8) { TextField("", text: $find, prompt: Text(T("Search")).foregroundStyle(Ink.third)).field(30)
                    Picker("", selection: $only) { ForEach(Self.kinds, id: \.self) { Text(T($0)).tag($0) } }.labelsHidden().fixedSize() }.padding(.init(top: 6, leading: 22, bottom: 6, trailing: 22))
                ScrollView { LazyVStack(spacing: 2) { ForEach(shown) { row($0) } }.padding(.horizontal, 14); if shown.isEmpty { Text(T("Nothing found")).foregroundStyle(Ink.second).padding(.top, 30) } }.scrollIndicators(.never)
                HStack(spacing: 18) {
                    Text(T(clipboard.paused ? "Paused" : "Click to copy again")).foregroundStyle(Ink.second)
                    Spacer()
                    textButton(clipboard.paused ? "Resume" : "Pause") { clipboard.paused.toggle() }
                    textButton("Clear") { withAnimation(.snappy) { clipboard.clear() } }
                }.padding(.horizontal, 26).frame(height: 36).padding(.bottom, 6)
            }
        }.onAppear { clipboard.refreshAccess(); clipboard.look() }
    }
    private func message<B: View>(_ t: String, _ d: String, @ViewBuilder _ b: () -> B) -> some View {
        VStack(spacing: 6) { Text(T(t)).font(.ui(size: 15, weight: .semibold)); Text(T(d)).foregroundStyle(Ink.second).multilineTextAlignment(.center).frame(maxWidth: 380); b().padding(.top, 7) }
            .frame(maxWidth: .infinity, maxHeight: .infinity).padding(.bottom, 20)
    }
    private func textButton(_ t: String, _ a: @escaping () -> Void) -> some View { Button(action: a) { Text(T(t)).fontWeight(.semibold).frame(minHeight: 30).contentShape(Rectangle()) }.buttonStyle(IconStyle()) }
    private func row(_ c: Clip) -> some View {
        ClipRow(clip: c, copied: copied == c.id, copy: {
            clipboard.copy(c); withAnimation(.snappy) { copied = c.id }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { if copied == c.id { withAnimation { copied = nil } } }
        }, remove: { withAnimation(.snappy) { clipboard.remove(c) } }, pin: { withAnimation(.snappy) { clipboard.pin(c) } }, plain: { clipboard.copy(c, plain: true) },
                ignore: c.bundle.map { b in { Prefs.shared.c.clipIgnore.append(b); withAnimation(.snappy) { clipboard.remove(c) } } })
    }
}
private struct ClipRow: View {
    var clip: Clip, copied: Bool, copy: () -> Void, remove: () -> Void, pin: () -> Void, plain: () -> Void, ignore: (() -> Void)?
    @State private var over = false
    var body: some View {
        Button(action: copy) {
            HStack(spacing: 12) {
                icon.frame(width: 34, height: 28)
                Text(title).lineLimit(1).truncationMode(link ? .middle : .tail)
                Spacer(minLength: 8)
                if copied { Label(T("Copied"), systemImage: "checkmark").foregroundStyle(Ink.green).fontWeight(.semibold) }
                else if let a = clip.app, !over { Text(a).foregroundStyle(Ink.third).font(.ui(size: 12)).lineLimit(1) }
            }.padding(.horizontal, 10).padding(.trailing, over && !copied ? 58 : clip.pinned ? 24 : 0).frame(height: 38).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Ink.text.opacity(over ? 0.1 : 0))).contentShape(Rectangle())
        }.buttonStyle(.plain)
        .overlay(alignment: .trailing) { if clip.pinned, !over { Image(systemName: "pin.fill").font(.icon(size: 11)).foregroundStyle(Ink.accent).padding(.trailing, 14) }; if over && !copied { HStack(spacing: 0) { Button(action: pin) { Image(systemName: clip.pinned ? "pin.slash.fill" : "pin.fill").font(.icon(size: 11)).foregroundStyle(Ink.second) }.buttonStyle(IconStyle()).accessibilityLabel(T(clip.pinned ? "Unpin" : "Pin")); Button(action: remove) { Image(systemName: "xmark").font(.icon(size: 10, weight: .bold)).foregroundStyle(Ink.second) }.buttonStyle(IconStyle()).accessibilityLabel(T("Remove")) }.padding(.trailing, 6) } }
        .contextMenu { if clip.words != nil { Button(T("Copy as plain text"), action: plain) }; Button(T(clip.pinned ? "Unpin" : "Pin"), action: pin); if let ignore { Button(T("Ignore %@ from now on", clip.app ?? ""), action: ignore) }; Button(T("Remove"), action: remove) }
        .onHover { over = $0 }
    }
    private var link: Bool { if case .link = clip.kind { true } else { false } }
    private var title: String {
        switch clip.kind {
        case .text(let s): String(s.prefix(300)).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        case .link(let u): u.absoluteString
        case .image(let d): NSBitmapImageRep(data: d).map { "Image, \($0.pixelsWide) × \($0.pixelsHigh)" } ?? "Image"
        case .files(let u): u.count == 1 ? u[0].lastPathComponent : "\(u.count) files: " + u.map(\.lastPathComponent).joined(separator: ", ")
        }
    }
    @ViewBuilder private var icon: some View {
        switch clip.kind {
        case .image(let d): if let i = NSImage(data: d) { Image(nsImage: i).resizable().scaledToFill().frame(width: 34, height: 28).clipShape(RoundedRectangle(cornerRadius: 6)) }
        case .text: Image(systemName: "text.alignleft").foregroundStyle(Ink.second)
        case .link: Image(systemName: "link").foregroundStyle(Ink.blue)
        case .files(let u): Image(nsImage: NSWorkspace.shared.icon(forFile: u[0].path)).resizable().scaledToFit()
        }
    }
}
