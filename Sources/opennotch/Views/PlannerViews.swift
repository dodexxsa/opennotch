import SwiftUI

enum PlannerFormat {
    static let twelveHour = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current)?.contains("a") ?? false
    static func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }
    static func range(_ e: CalEvent) -> String { e.allDay ? "All day" : "\(time(e.start)) – \(time(e.end))" }
    /// "15", or "3 PM" where that is the custom.
    static func hour(_ d: Date) -> String { let f = DateFormatter(); f.dateFormat = twelveHour ? "h a" : "HH"; return f.string(from: d) }
    static func day(_ d: Date) -> String {
        let c = Calendar.current
        if c.isDateInToday(d) { return "Today" }; if c.isDateInTomorrow(d) { return "Tomorrow" }; if c.isDateInYesterday(d) { return "Yesterday" }
        return d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }
    static func length(_ e: CalEvent) -> String {
        if e.allDay { return "All day" }
        let m = Int(e.end.timeIntervalSince(e.start) / 60), h = m / 60
        return h == 0 ? "\(m) min" : m % 60 == 0 ? "\(h) h" : "\(h) h \(m % 60) min"
    }
}
struct VLine: View { var body: some View { Rectangle().fill(Ink.line).frame(width: 1) } }

/// Right side of the closed notch while a timer is on: a ring that empties, and the time left.
struct ClosedTimer: View {
    @EnvironmentObject var timer: TimerService
    var body: some View {
        let long = timer.remaining > 3599
        HStack(spacing: long ? 5 : 7) {
            ZStack {
                Circle().stroke(Ink.amber.opacity(0.28), lineWidth: 2.6)
                Circle().trim(from: 0, to: timer.fraction).stroke(Ink.amber, style: .init(lineWidth: 2.6, lineCap: .round)).rotationEffect(.degrees(-90))
                if timer.state == .paused { Image(systemName: "pause.fill").font(.icon(size: 6)) }
                if timer.state == .finished { Image(systemName: "bell.fill").font(.icon(size: 7)) }
            }.frame(width: 13.4, height: 13.4).padding(1.3)
            Text(timer.text).font(.ui(size: long ? 12 : 14, weight: .semibold, design: .rounded)).monospacedDigit().fixedSize()
        }.foregroundStyle(Ink.amber).accessibilityElement(children: .ignore).accessibilityLabel(T("Timer, %@ left", timer.text))
    }
}
