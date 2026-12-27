import SwiftUI

private enum RowMode { case actions, edit, move, delete }

struct CalendarPage: View {
    @EnvironmentObject var calendar: CalendarService
    @EnvironmentObject var notch: NotchState
    @State private var chosen: String?
    @State private var mode = RowMode.actions
    @State private var title = ""   // these three hold the edit in progress
    @State private var start = Date.now
    @State private var end = Date.now
    @State private var draft = ""
    @State private var problem: String?
    @State private var clicks: Any?
    @FocusState private var focus: Field?
    private enum Field { case quick, title }

    /// Something half done must not vanish because the pointer slipped off the notch.
    private var holding: Bool { focus != nil || (chosen != nil && mode != .actions) }

    var body: some View {
        Group {
            if calendar.access == .granted {
                HStack(alignment: .top, spacing: 26) {
                    MonthGrid(target: chosen != nil && mode == .move ? start : nil) { pick($0) }.frame(width: 252)
                    VLine().padding(.bottom, 20)
                    agenda.frame(maxWidth: .infinity)
                }
            } else { noAccess }
        }
        .padding(.horizontal, 26).padding(.top, 12)
        .onExitCommand { reset() }
        .onChange(of: holding) { _, on in hold(on) }
        .onChange(of: focus) { _, f in if f != nil { NotchKeyboard.take() } }
        .onChange(of: calendar.selectedDay) { chosen = nil; mode = .actions }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { n in if n.object is NotchPanel, focus != nil { focus = nil } }
        .onAppear { calendar.checkAccess() }
        .onDisappear { hold(false) }
    }

    private var noAccess: some View {
        VStack(spacing: 12) {
            Image(systemName: "calendar").font(.icon(size: 30, weight: .light)).foregroundStyle(Ink.second)
            Text(calendar.access == .denied ? "Calendar access is off" : "See your calendar here").font(.ui(size: 16, weight: .semibold))
            Text(calendar.access == .denied ? "Turn on full access for opennotch, then reopen it." : "opennotch reads your events and lets you add, move and delete them.").foregroundStyle(Ink.second)
            if calendar.access == .denied { Button("Open System Settings") { CalendarService.openSettings() }.buttonStyle(PillStyle()) }
            else { Button("Connect Calendar") { calendar.requestAccess() }.buttonStyle(PillStyle()) }
        }.frame(maxWidth: .infinity).frame(height: 280)
    }

    // MARK: Day

    private var agenda: some View {
        let events = calendar.dayEvents
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(PlannerFormat.day(calendar.selectedDay)).font(.ui(size: 16, weight: .semibold)); Spacer()
                if !events.isEmpty { Text(events.count == 1 ? "1 event" : "\(events.count) events").foregroundStyle(Ink.second) }
            }.frame(height: 20)
            if events.isEmpty { Text("No events").foregroundStyle(Ink.second).padding(.top, 7).frame(maxHeight: .infinity, alignment: .top) }
            else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 6) { ForEach(events) { row($0).id($0.id) } }
                    }.scrollIndicators(.never).scrollBounceBehavior(.basedOnSize).padding(.horizontal, -14)
                        .onAppear { if events.count > 5, let e = events.first(where: { !$0.allDay && $0.end > .now }) { proxy.scrollTo(e.id, anchor: .top) } }
                        .onChange(of: chosen) { _, id in if let id { withAnimation { proxy.scrollTo(id) } } }
                        .onChange(of: mode) { if let chosen { withAnimation { proxy.scrollTo(chosen) } } }
                }.frame(maxHeight: .infinity)
            }
            if let line = problem ?? preview {
                Text(line).font(.ui(size: 12)).foregroundStyle(problem == nil ? Ink.blue : Ink.red).lineLimit(1).padding(.leading, 16).transition(.opacity)
            }
            quickAdd.padding(.bottom, 22)
        }
    }

    private func row(_ e: CalEvent) -> some View {
        let on = e.id == chosen, past = !e.allDay && e.end < .now, inset: CGFloat = PlannerFormat.twelveHour ? 64 : 42
        return VStack(alignment: .leading, spacing: 11) {
            Button { withAnimation(.snappy(duration: 0.22)) { problem = nil; mode = .actions; focus = nil; chosen = on ? nil : e.id } } label: {
                HStack(spacing: 11) {
                    Text(e.allDay ? "All day" : PlannerFormat.time(e.start)).font(.ui(size: e.allDay ? 12 : 13, design: .rounded)).monospacedDigit()
                        .foregroundStyle(on ? Ink.text : Ink.second).fixedSize().frame(width: inset, alignment: .leading)
                    Circle().fill(e.color).frame(width: 8, height: 8)
                    Text(e.title).fontWeight(past && !on ? .regular : .semibold).foregroundStyle(past && !on ? Ink.second : Ink.text).lineLimit(1)
                    Spacer(minLength: 0)
                    if on { Text(PlannerFormat.length(e)).fontDesign(.rounded).foregroundStyle(Ink.second) }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            if on { controls(e).padding(.leading, mode == .actions || mode == .delete ? inset + 30 : 0) }
        }
        .padding(.horizontal, 14).padding(.vertical, on ? 12 : 7)
        .background { if on { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Ink.blue.opacity(0.2)) } }
    }

    @ViewBuilder private func controls(_ e: CalEvent) -> some View {
        if let l = e.link { Button { NSWorkspace.shared.open(l) } label: { Label(T("Join"), systemImage: "video.fill") }.buttonStyle(PillStyle(height: 28, fill: Ink.accent.opacity(0.32))) }
        if !e.editable { Text("This event can only be changed by its owner").font(.ui(size: 12)).foregroundStyle(Ink.second) } else {
            switch mode {
            case .actions:
                HStack(spacing: 7) {
                    Button { begin(.edit, e) } label: { Label("Edit", systemImage: "pencil").labelStyle(TightLabel()).font(.ui(size: 12, weight: .semibold)) }.buttonStyle(PillStyle(height: 28))
                    small("Move") { begin(.move, e) }
                    Button { begin(.delete, e) } label: { Image(systemName: "trash").font(.icon(size: 12, weight: .medium)) }.buttonStyle(PillStyle(height: 28, round: true)).accessibilityLabel("Delete")
                }
            case .delete:
                HStack(spacing: 7) {
                    Text(e.recurring ? "Delete only this one?" : "Delete this event?").font(.ui(size: 12)); Spacer(minLength: 0)
                    small("Delete", fill: Ink.red, ink: Color(red: 0.16, green: 0.02, blue: 0.02)) { done(calendar.delete(e)) }
                    small("Keep") { reset() }
                }
            case .edit:
                VStack(spacing: 9) {
                    TextField("Title", text: $title).textFieldStyle(.plain).focused($focus, equals: .title).onSubmit { save(e) }
                        .padding(.horizontal, 12).frame(height: 30).background(Capsule().fill(Ink.fill))
                    HStack(spacing: 7) {
                        if !e.allDay { clock($start, "Starts"); Text("–").foregroundStyle(Ink.second); clock($end, "Ends") }
                        Spacer(minLength: 0); confirm("Save") { save(e) }; small("Cancel") { reset() }
                    }
                }.onChange(of: start) { old, new in end = end.addingTimeInterval(new.timeIntervalSince(old)) }
            case .move:
                VStack(alignment: .leading, spacing: 9) {
                    Text(e.recurring ? "Pick a day on the left. Only this one moves." : "Pick a day on the left").font(.ui(size: 12)).foregroundStyle(Ink.second)
                    HStack(spacing: 7) {
                        Text(PlannerFormat.day(start)).fontWeight(.semibold)
                        if !e.allDay { clock($start, "New time") }
                        Spacer(minLength: 0); confirm("Move here") { finishMove(e) }.disabled(start == e.start).opacity(start == e.start ? 0.45 : 1); small("Cancel") { reset() }
                    }
                }
            }
        }
    }
    private func small(_ t: String, fill: Color = Ink.fill, ink: Color = Ink.text, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(t).font(.ui(size: 12, weight: .semibold)) }.buttonStyle(PillStyle(height: 28, fill: fill, ink: ink))
    }
    private func confirm(_ t: String, _ act: @escaping () -> Void) -> some View { small(t, fill: Ink.text, ink: Ink.inverse, act) }
    private func clock(_ d: Binding<Date>, _ label: String) -> some View {
        DatePicker(label, selection: d, displayedComponents: .hourAndMinute).labelsHidden().datePickerStyle(.field).fixedSize()
    }

    // MARK: Quick add

    private var parsed: QuickAdd? { QuickAdd.parse(draft, day: calendar.selectedDay) }
    private var preview: String? {
        guard let q = parsed else { return nil }
        let when = q.allDay ? "all day" : "\(PlannerFormat.time(q.start)) – \(PlannerFormat.time(q.end))"
        return "\(q.title) · \(PlannerFormat.day(q.start)), \(when)"
    }
    private var quickAdd: some View {
        HStack(spacing: 10) {
            TextField("", text: $draft, prompt: Text(verbatim: "Lunch with Ana tomorrow \(PlannerFormat.twelveHour ? "1 PM" : "13:00")").foregroundStyle(Ink.third))
                .textFieldStyle(.plain).focused($focus, equals: .quick).onSubmit(submit).onChange(of: draft) { problem = nil }.accessibilityLabel("Add an event")
            Button { if parsed == nil { focus = .quick } else { submit() } } label: { Image(systemName: "plus").font(.icon(size: 13, weight: .semibold)) }
                .buttonStyle(PillStyle(height: 28, round: true, fill: Ink.text, ink: Ink.inverse)).accessibilityLabel("Add event")
        }.padding(.leading, 16).padding(.trailing, 6).frame(height: 40).background(Capsule().fill(Ink.fill)).contentShape(Capsule()).onTapGesture { focus = .quick }
    }
    private func submit() {
        guard let q = parsed else { return }
        problem = calendar.add(q)
        guard problem == nil else { return }
        draft = ""; reset()
        if !Calendar.current.isDate(q.start, inSameDayAs: calendar.selectedDay) { calendar.select(q.start) }
    }

    // MARK: Changing an event

    private func begin(_ m: RowMode, _ e: CalEvent) {
        problem = nil; title = e.title; start = e.start; end = e.end
        withAnimation(.snappy(duration: 0.22)) { mode = m }
        if m == .edit { DispatchQueue.main.async { focus = .title } }
    }
    private func pick(_ day: Date) {
        guard chosen != nil, mode == .move else { reset(); calendar.select(day); return }
        let c = Calendar.current, t = c.dateComponents([.hour, .minute], from: start)
        start = c.date(bySettingHour: t.hour ?? 0, minute: t.minute ?? 0, second: 0, of: day) ?? day
    }
    private func save(_ e: CalEvent) {
        let t = title.trimmingCharacters(in: .whitespaces); guard !t.isEmpty else { problem = "Give it a title"; return }
        var f = end; while f < start { f = f.addingTimeInterval(86400) } // past midnight
        done(calendar.update(e, title: t, start: start, end: e.allDay ? e.end : f))
    }
    private func finishMove(_ e: CalEvent) {
        let to = start, error = calendar.move(e, to: to)
        done(error); if error == nil, !Calendar.current.isDate(to, inSameDayAs: calendar.selectedDay) { calendar.select(to) }
    }
    private func done(_ error: String?) { if let error { problem = error } else { reset() } }
    private func reset() { withAnimation(.snappy(duration: 0.22)) { focus = nil; mode = .actions; problem = nil; chosen = nil } }

    private func hold(_ on: Bool) {
        if on || clicks != nil { notch.holdOpen = on }
        if on, clicks == nil {
            // A click in another app means the person has moved on.
            clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in MainActor.assumeIsolated { reset() } }
        } else if !on {
            if let c = clicks { NSEvent.removeMonitor(c); clicks = nil }
            NotchKeyboard.release()
        }
    }
}

private struct MonthGrid: View {
    @EnvironmentObject var calendar: CalendarService
    var target: Date?, pick: (Date) -> Void
    var body: some View {
        let c = Calendar.current, days = CalendarService.grid(for: calendar.month), tall = days.count > 35
        let names = (0..<7).map { c.veryShortStandaloneWeekdaySymbols[($0 + c.firstWeekday - 1) % 7] }
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 0) {
                Button { pick(.now) } label: { Text(calendar.month.formatted(.dateTime.month(.wide).year())).font(.ui(size: 16, weight: .semibold)) }.buttonStyle(.plain).help("Go to today")
                Spacer()
                Button { calendar.shiftMonth(-1) } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Previous month")
                Button { calendar.shiftMonth(1) } label: { Image(systemName: "chevron.right") }.accessibilityLabel("Next month")
            }.buttonStyle(IconStyle()).font(.ui(size: 13, weight: .semibold)).frame(height: 20)
            LazyVGrid(columns: Array(repeating: .init(.fixed(36), spacing: 0), count: 7), spacing: tall ? 0 : 3) {
                ForEach(0..<7, id: \.self) { Text(names[$0]).font(.ui(size: 11.5, weight: .semibold, design: .rounded)).foregroundStyle(Ink.second).frame(height: 22, alignment: .top) }
                ForEach(days, id: \.self) { d in cell(d, c, tall ? 34 : 36) }
            }
        }
    }
    private func cell(_ d: Date, _ c: Calendar, _ h: CGFloat) -> some View {
        let today = c.isDateInToday(d), out = !c.isDate(d, equalTo: calendar.month, toGranularity: .month)
        let on = target.map { c.isDate(d, inSameDayAs: $0) } ?? c.isDate(d, inSameDayAs: calendar.selectedDay), busy = calendar.busyDays.contains(c.startOfDay(for: d))
        return Button { pick(d) } label: {
            VStack(spacing: 1) {
                Text("\(c.component(.day, from: d))").font(.ui(size: 13, weight: today ? .bold : .medium, design: .rounded))
                Circle().fill(busy && !out ? (today ? Color(red: 0.16, green: 0.02, blue: 0.02) : Ink.blue) : .clear).frame(width: 4, height: 4)
            }
            .foregroundStyle(today ? Color(red: 0.16, green: 0.02, blue: 0.02) : Ink.text).opacity(out ? 0.42 : 1).frame(width: 36, height: h)
            .background { Circle().fill(today ? Ink.red : on ? (target == nil ? Ink.text.opacity(0.2) : Ink.blue.opacity(0.45)) : .clear) }
            .overlay { if today, on, target != nil { Circle().strokeBorder(Ink.text, lineWidth: 1.5) } }
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(d.formatted(date: .complete, time: .omitted) + (busy ? ", has events" : "")).accessibilityAddTraits(on ? .isSelected : [])
    }
}
