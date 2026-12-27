import SwiftUI

struct ClaudePage: View {
    @EnvironmentObject var claude: ClaudeService
    var body: some View {
        HStack(alignment: .top, spacing: 22) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 9) { ClaudeMark().fill(Ink.coral).frame(width: 18, height: 18); Text(T("Sessions")).font(.ui(size: 16, weight: .semibold)) }
                if claude.sessions.isEmpty { Text("No Claude Code session is open").foregroundStyle(Ink.second) }
                ScrollView { VStack(spacing: 2) { ForEach(claude.sessions) { row($0) } } }.scrollIndicators(.never)
                limits
            }.frame(width: 236)
            VLine()
            if let s = claude.sessions.first(where: { $0.id == claude.chosen }) { ClaudeDetail(session: s, work: claude.work[s.id] ?? .init()) }
            else {
                VStack(spacing: 10) { Text("Start a session and follow it here").foregroundStyle(Ink.second); Button("Open Claude") { claude.openClaude() }.buttonStyle(PillStyle(height: 30)) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }.padding(.init(top: 12, leading: 24, bottom: 20, trailing: 24)).onAppear { claude.appeared() }
    }
    private func row(_ s: ClaudeSession) -> some View {
        Button { claude.chosen = s.id } label: {
            HStack(spacing: 9) {
                Circle().fill(s.busy ? Ink.coral : s.waiting ? Ink.amber : Ink.green).frame(width: 8, height: 8)
                Text(s.name).lineLimit(1); Spacer(minLength: 4)
                if let w = claude.work[s.id], s.busy, !w.steps.isEmpty { Text("\(w.done)/\(w.steps.count)").monospacedDigit().foregroundStyle(Ink.second) }
            }.padding(.horizontal, 10).frame(height: 32).background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Ink.text.opacity(s.id == claude.chosen ? 0.14 : 0))).contentShape(Rectangle())
        }.buttonStyle(.plain).padding(.horizontal, -10).padding(.leading, 10).padding(.trailing, 10)
    }
    @ViewBuilder private var limits: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Usage limits").font(.ui(size: 13, weight: .semibold))
            switch claude.limitState {
            case .ready:
                ForEach(claude.limits.prefix(4)) { l in
                    let tint = l.percent >= 90 ? Ink.red : l.percent >= 70 ? Ink.amber : Ink.text
                    VStack(spacing: 4) {
                        HStack { Text(l.name.prefix(1).uppercased() + l.name.dropFirst()); Spacer(); Text("\(Int(l.percent.rounded()))%").fontWeight(.semibold).monospacedDigit() }
                        Capsule().fill(Ink.text.opacity(0.2)).frame(height: 5).overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(tint).frame(width: g.size.width * l.percent / 100) } }
                        if let r = l.resets { Text(T("Resets %@", ClaudeService.when(r))).font(.ui(size: 11.5)).foregroundStyle(Ink.second).frame(maxWidth: .infinity, alignment: .leading) }
                    }
                }
            case .signedOut:
                Text("Sign in to Claude Code once to see how much of your plan is used.").foregroundStyle(Ink.second).fixedSize(horizontal: false, vertical: true)
                Button("Sign in…") { claude.signIn() }.buttonStyle(PillStyle(height: 28))
            case .loading, .unknown: Text("Checking…").foregroundStyle(Ink.second)
            case .unavailable: Text("Claude did not report limits. opennotch tries again later.").foregroundStyle(Ink.second).fixedSize(horizontal: false, vertical: true)
            }
        }.font(.ui(size: 12.5))
    }
}
private struct ClaudeDetail: View {
    var session: ClaudeSession, work: ClaudeTranscript
    @EnvironmentObject var claude: ClaudeService
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(session.busy ? "Working" : session.waiting ? "Needs you" : "Finished").font(.ui(size: 16, weight: .semibold)).foregroundStyle(session.busy ? Ink.coral : session.waiting ? Ink.amber : Ink.green)
                if let a = session.asked { TimelineView(.periodic(from: a, by: session.busy ? 1 : 3600)) { t in
                    Text(ClaudeService.time((session.busy ? t.date : session.since).timeIntervalSince(a))).monospacedDigit().foregroundStyle(Ink.second) } }
                Spacer()
                Button("Open Claude") { claude.openClaude() }.buttonStyle(PillStyle(height: 26))
            }
            if !work.steps.isEmpty {
                HStack(spacing: 10) {
                    Capsule().fill(Ink.text.opacity(0.2)).frame(height: 5).overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(Ink.coral).frame(width: g.size.width * Double(work.done) / Double(work.steps.count)) } }
                    Text(T("%@ of %@", work.done, work.steps.count)).monospacedDigit().foregroundStyle(Ink.second)
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 7) {
                    if !work.request.isEmpty { Text(work.request).foregroundStyle(Ink.second).lineLimit(2).padding(.bottom, 3) }
                    ForEach(Array(work.steps.enumerated()), id: \.offset) { _, s in
                        line(s.state == .completed ? "checkmark.circle.fill" : s.state == .in_progress ? "circle.dotted.circle" : "circle",
                             s.state == .completed ? Ink.green : s.state == .in_progress ? Ink.coral : Ink.third, s.text, bold: s.state == .in_progress, dim: s.state == .pending)
                    }
                    if !work.actions.isEmpty {
                        Text("Activity").fontWeight(.semibold).padding(.top, 8)
                        ForEach(work.actions.reversed()) { line($0.icon, Ink.second, $0.text) }
                    }
                    if !session.busy, !work.reply.isEmpty { Text("Last reply").fontWeight(.semibold).padding(.top, 8); Text(work.reply).foregroundStyle(Ink.second).textSelection(.enabled) }
                    if work.context > 0 { Text(T("%@ tokens in context", work.context.formatted(.number.notation(.compactName))) + (work.model.isEmpty ? "" : " · \(work.model)")).font(.ui(size: 11.5)).foregroundStyle(Ink.third).padding(.top, 8) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.scrollIndicators(.never)
        }
    }
    private func line(_ icon: String, _ c: Color, _ t: String, bold: Bool = false, dim: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) { Image(systemName: icon).font(.icon(size: 11)).foregroundStyle(c).frame(width: 16); Text(t).fontWeight(bold ? .semibold : .regular).foregroundStyle(dim ? Ink.second : Ink.text).lineLimit(2) }
    }
}
