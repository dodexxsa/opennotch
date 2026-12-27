import SwiftUI

// MARK: Drop panel

/// Left half keeps the file, right half sends it at once.
struct DropView: View {
    @EnvironmentObject var shelf: ShelfService
    var body: some View {
        let n = shelf.items.count
        HStack(spacing: 12) {
            DropHalf(icon: "arrow.down.to.line", title: "Drop to keep it", detail: n == 0 ? T("It stays until you remove it") : T("%@ already here", "\(n)"), tint: Ink.blue) { shelf.receive($0) }
            DropHalf(icon: "dot.radiowaves.up.forward", title: "AirDrop", detail: "Send it right away", tint: Ink.green) { shelf.receive($0, airdrop: true) }
            if LocalSend.app != nil { DropHalf(icon: "paperplane.fill", title: "LocalSend", detail: "To any device nearby", tint: Ink.amber) { pb in
                let u = ShelfIntake.files(pb); AppModel.shared.notch.endDrop(); guard !u.isEmpty else { NSSound.beep(); return false }; LocalSend.send(u); return true } }
        }.padding(.init(top: 14, leading: 14, bottom: 16, trailing: 14))
    }
}
struct DropHalf: View {
    var icon: String, title: String, detail: String, tint: Color, action: (NSPasteboard) -> Bool
    @State private var over = false
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        VStack(spacing: 8) {
            Image(systemName: icon).font(.icon(size: 24, weight: .medium)).foregroundStyle(tint).frame(height: 30).offset(y: over ? 3 : 0)
            Text(T(title)).font(.ui(size: 16, weight: .semibold))
            Text(T(detail)).foregroundStyle(Ink.second)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(shape.fill(tint.opacity(over ? 0.34 : 0.14)))
        .overlay(shape.strokeBorder(over ? Ink.text : tint.opacity(0.8), style: .init(lineWidth: over ? 2.2 : 1.6, dash: [7, 6])))
        .overlay(ShelfDropTarget(hovering: $over, action: action)).animation(.snappy(duration: 0.18), value: over).accessibilityElement(children: .combine)
    }
}

// MARK: Shelf

/// Files on the left, AirDrop on the right, half and half.
struct ShelfPage: View {
    var body: some View { HStack(spacing: 0) { ShelfHalf(); VLine().padding(.vertical, 12).padding(.bottom, 8); AirDropHalf() } }
}
struct AirDropHalf: View {
    @EnvironmentObject var shelf: ShelfService
    var body: some View {
        let ready = shelf.items.filter { !$0.missing }, picked = ready.filter { shelf.selection.contains($0.id) }, send = picked.isEmpty ? ready : picked
        VStack(spacing: 10) {
            DropHalf(icon: "dot.radiowaves.up.forward", title: "AirDrop", detail: "Drop files here to send them", tint: Ink.green) { shelf.receive($0, airdrop: true) }
            Button(send.isEmpty ? T("Choose files to send…") : picked.isEmpty ? T("Send all (%@)", "\(send.count)") : T("Send selected (%@)", "\(send.count)")) {
                if send.isEmpty { shelf.chooseFiles(airdrop: true) } else { shelf.airdrop(send.map(\.url)) }
            }.buttonStyle(PillStyle(height: 28)).overlay(alignment: .trailing) { if LocalSend.app != nil, !send.isEmpty { Button { LocalSend.send(send.map(\.url)) } label: { Image(systemName: "paperplane.fill") }.buttonStyle(PillStyle(height: 28, round: true)).help(T("Send with LocalSend")).accessibilityLabel(T("Send with LocalSend")).offset(x: 36) } }
        }.padding(.init(top: 8, leading: 18, bottom: 18, trailing: 18)).frame(maxWidth: .infinity)
    }
}
struct ShelfHalf: View {
    @EnvironmentObject var shelf: ShelfService
    @State private var over = false
    @State private var confirming = false
    var body: some View {
        VStack(spacing: 0) {
            if shelf.items.isEmpty && shelf.arriving.isEmpty { empty } else {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 10) {
                        if !shelf.arriving.isEmpty {
                            VStack(spacing: 7) { ProgressView().controlSize(.small).frame(width: 72, height: 64); Text("Saving…").font(.ui(size: 12, weight: .medium)).foregroundStyle(Ink.second) }.frame(width: 88)
                        }
                        ForEach(shelf.items) { ShelfTile(item: $0) }
                    }.padding(.horizontal, 22).padding(.top, 8)
                }.scrollIndicators(.never).frame(height: 98)
                footer.padding(.horizontal, 24).frame(height: 30)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background { if over { RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Ink.blue.opacity(0.2)).padding(.init(top: 0, leading: 10, bottom: 10, trailing: 10)) } }
        .background(ShelfDropTarget(hovering: $over) { shelf.receive($0) })
        .animation(.snappy(duration: 0.18), value: over).animation(.snappy(duration: 0.18), value: confirming)
        .onAppear { shelf.refresh() }.onDisappear { shelf.selection = [] }
        .onChange(of: shelf.items.isEmpty) { confirming = false }
    }
    private var empty: some View {
        VStack(spacing: 6) {
            Text("No files yet").font(.ui(size: 15, weight: .semibold))
            Text("Drag one here from anywhere").foregroundStyle(Ink.second)
            Button("Add files…") { shelf.chooseFiles() }.buttonStyle(PillStyle(height: 30)).padding(.top, 7)
        }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.bottom, 16)
    }
    @ViewBuilder private var footer: some View {
        HStack(spacing: 18) {
            if confirming {
                Text(T("Remove %@? Originals stay.", "\(shelf.items.count)")).foregroundStyle(Ink.second)
                Spacer(minLength: 0)
                textButton("Cancel", Ink.text) { confirming = false }
                textButton("Remove", Ink.red) { shelf.clear(); confirming = false }
            } else {
                Text(T("%@ on the shelf", "\(shelf.items.count)")).foregroundStyle(Ink.second)
                Spacer(minLength: 0)
                textButton("Add files…", Ink.text) { shelf.chooseFiles() }
                textButton("Clear all", Ink.text) { confirming = true }
            }
        }.lineLimit(1)
    }
    private func textButton(_ t: String, _ c: Color, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(T(t)).fontWeight(.semibold).foregroundStyle(c).frame(minHeight: 30).contentShape(Rectangle()) }.buttonStyle(IconStyle())
    }
}

struct ShelfTile: View {
    var item: ShelfItem
    @EnvironmentObject var shelf: ShelfService
    @State private var image: NSImage?
    @State private var hovering = false
    var body: some View {
        let chosen = shelf.selection.contains(item.id)
        VStack(spacing: 7) {
            Group {
                if item.missing { Image(systemName: "questionmark.square.dashed").font(.icon(size: 34, weight: .light)).foregroundStyle(Ink.third) }
                else if let image { Image(nsImage: image).resizable().scaledToFit().shadow(color: .black.opacity(0.3), radius: 5, y: 4) }
                else { Color.clear }
            }.frame(width: 72, height: 64)
            Text(item.name).font(.ui(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle).foregroundStyle(item.missing ? Ink.third : Ink.text)
        }
        .padding(.vertical, 4).padding(.horizontal, 4).frame(width: 88)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Ink.text.opacity(chosen ? 0.18 : hovering ? 0.08 : 0)))
        .overlay(ShelfTileMouse(id: item.id).accessibilityHidden(true))
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button { shelf.remove(item.id) } label: {
                    Image(systemName: "xmark").font(.icon(size: 9, weight: .bold)).frame(width: 20, height: 20)
                        .background(Circle().fill(Ink.inverse)).overlay(Circle().strokeBorder(Ink.text.opacity(0.35), lineWidth: 0.5))
                        .frame(width: 26, height: 26).contentShape(Circle())
                }.buttonStyle(.plain).help("Remove from the notch").transition(.opacity)
            }
        }
        .onHover { hovering = $0 }.animation(.easeOut(duration: 0.12), value: hovering)
        .help(item.missing ? "opennotch can't find this file. It may have been deleted, or its disk is not connected." : item.name)
        .task(id: item) { image = item.missing ? nil : await ShelfThumbnails.shared.load(item.url) }
        .accessibilityElement(children: .ignore).accessibilityLabel(item.name + (item.missing ? ", missing" : ""))
        .accessibilityAddTraits(.isButton).accessibilityAction { shelf.open(item.id) }
        .accessibilityAction(named: "Copy") { shelf.copy(item.id) }
        .accessibilityAction(named: "Show in Finder") { shelf.reveal(item.id) }
        .accessibilityAction(named: "Remove") { shelf.remove(item.id) }
    }
}
