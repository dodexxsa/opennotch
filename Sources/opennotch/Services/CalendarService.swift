import SwiftUI
import Combine
@preconcurrency import EventKit

struct CalEvent: Identifiable, Equatable { var id: String, title: String, start: Date, end: Date, allDay: Bool, color: Color, editable: Bool, recurring = false, link: URL? = nil }

/// What the quick add field understood.
struct QuickAdd: Equatable {
    var title: String, start: Date, end: Date, allDay: Bool

    private static let time = try! NSRegularExpression(pattern: #"\b\d{1,2}[:.]\d{2}(\s*[ap]\.?m\b\.?)?|\b\d{1,2}\s*[ap]\.?m\b\.?|\b(noon|midday|midnight|morning|afternoon|evening|tonight|night)\b|\b\d{1,2}\s*o.?clock\b|(?<=\bat )\d{1,2}\b(?![:./\d])|\b\d{1,2}(?=\s*[-–]\s*\d{1,2}([:.]\d{2})?\s*[ap]\.?m)"#, options: .caseInsensitive)
    /// The detector counts these as part of a date ("tomorrow lunch"); here they belong to the title.
    private static let meals = ["breakfast", "brunch", "lunch", "dinner", "supper"]
    /// "6:45" means the morning on a 24 hour clock, and so does "06:45" anywhere. The detector would guess.
    private static func literal(_ part: String, _ cal: Calendar) -> DateComponents? {
        guard let r = part.range(of: #"\b\d{1,2}[:.]\d{2}\b(?!\s*[apAP]\.?[mM])"#, options: .regularExpression) else { return nil }
        let n = part[r].split(whereSeparator: { ":.".contains($0) }).compactMap { Int($0) }
        guard n.count == 2, n[0] < 24, n[1] < 60, part[r].hasPrefix("0") || !PlannerFormat.twelveHour, part.range(of: #"\d\s*[ap]\.?m"#, options: [.regularExpression, .caseInsensitive]) == nil else { return nil }
        return .init(hour: n[0], minute: n[1])
    }
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)

    /// "Lunch with Ana tomorrow 13:00" becomes a one hour event. Without a day it lands on `day`; without a time it is all-day.
    static func parse(_ raw: String, day: Date, calendar cal: Calendar = .current) -> QuickAdd? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines), ns = text as NSString
        guard !text.isEmpty else { return nil }
        var onDay = cal.startOfDay(for: day), clock: DateComponents?, length = 3600.0, title = text
        var haveDay = false, cuts: [NSRange] = []
        for m in detector?.matches(in: text, range: NSRange(location: 0, length: ns.length)) ?? [] {
            guard let d = m.date else { continue }
            let part = ns.substring(with: m.range), full = NSRange(location: 0, length: m.range.length)
            // The detector may leave "at" outside its match, so look at the text in front as well.
            let before = ns.substring(to: m.range.location).lowercased()
            let bareHour = before.hasSuffix("at ") && Int(part) != nil
            let hasTime = bareHour || time.firstMatch(in: part, range: full) != nil
            var rest = time.stringByReplacingMatches(in: part, range: full, withTemplate: " ").lowercased()
            if part.lowercased().contains("tonight") { rest += " today" }
            let words = rest.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty && !["at", "from", "to", "until", "till", "in", "the", "on", "am", "pm"].contains($0) && !meals.contains($0) }
            let hasDay = !bareHour && !words.isEmpty
            var used = false
            if hasDay, !haveDay { onDay = cal.startOfDay(for: d); haveDay = true; used = true }
            if hasTime, clock == nil { clock = literal(part, cal) ?? cal.dateComponents([.hour, .minute], from: d); if m.duration > 0 { length = m.duration }; used = true }
            if used { cuts.append(m.range) }
        }
        for r in cuts.reversed() {
            var head = (title as NSString).substring(to: r.location), tail = (title as NSString).substring(from: r.location + r.length)
            head = head.replacingOccurrences(of: #"(^|\s)(at|on|from|by|@|-|–|,)\s*$"#, with: "", options: [.regularExpression, .caseInsensitive])
            tail = tail.trimmingCharacters(in: .whitespaces)
            let meal = ns.substring(with: r).components(separatedBy: " ").filter { meals.contains($0.lowercased()) }
            title = ([head.trimmingCharacters(in: .whitespaces)] + meal + [tail]).filter { !$0.isEmpty }.joined(separator: " ")
        }
        // "Dentist at 3" is too short for the detector. Small hours mean the afternoon.
        if clock == nil, let r = title.range(of: #"(^|\s)at \d{1,2}$"#, options: [.regularExpression, .caseInsensitive]), let h = Int(title[r].filter(\.isNumber)), h < 24 {
            clock = .init(hour: (1...7).contains(h) ? h + 12 : h, minute: 0); title.removeSubrange(r)
        }
        title = title.trimmingCharacters(in: CharacterSet(charactersIn: " ,-–"))
        if title.isEmpty { title = T("New event") }
        if let c = clock, let s = cal.date(bySettingHour: c.hour ?? 0, minute: c.minute ?? 0, second: 0, of: onDay) {
            return .init(title: title, start: s, end: s.addingTimeInterval(length), allDay: false)
        }
        return .init(title: title, start: onDay, end: onDay, allDay: true)
    }
}

@MainActor final class CalendarService: ObservableObject {
    enum Access { case unknown, granted, denied }
    @Published var access: Access = .unknown
    @Published var selectedDay = Date.now
    @Published var soon: CalEvent?   // starts within 10 minutes
    @Published var today: [CalEvent] = []
    /// First day of the month on show, events of the selected day, and the days in the grid that have events.
    @Published private(set) var month = Calendar.current.dateInterval(of: .month, for: .now)?.start ?? .now
    @Published var dayEvents: [CalEvent] = []
    @Published var busyDays: Set<Date> = []

    private let store = EKEventStore()
    private var bag = Set<AnyCancellable>(), soonTimer: Timer?, generation = 0, lastToday = Calendar.current.startOfDay(for: .now)
    private var cal: Calendar { .current }

    // MARK: Access

    private var on = false
    func set(on new: Bool) { guard new != on else { return }; on = new; if new { start() } else { bag = []; soonTimer?.invalidate(); soon = nil; today = []; dayEvents = []; busyDays = [] } }
    func start() {
        guard bag.isEmpty else { return }
        NotificationCenter.default.publisher(for: .EKEventStoreChanged).debounce(for: .seconds(0.3), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.checkAccess() } }.store(in: &bag)
        NotificationCenter.default.publisher(for: .NSCalendarDayChanged).merge(with: NotificationCenter.default.publisher(for: .NSSystemClockDidChange),
            NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)).receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.dayMayHaveChanged() } }.store(in: &bag)
        checkAccess()
    }
    /// macOS ends a process that asks without a usage text, as the bare debug binary would.
    private var canAsk: Bool { Bundle.main.object(forInfoDictionaryKey: "NSCalendarsFullAccessUsageDescription") != nil }
    func requestAccess() {
        guard canAsk, access == .unknown else { return }
        store.requestFullAccessToEvents { [weak self] _, _ in Task { @MainActor in self?.checkAccess() } }
    }
    func checkAccess() {
        guard !Snapshot.asked else { return }
        let new: Access = switch EKEventStore.authorizationStatus(for: .event) { case .fullAccess: .granted; case .notDetermined: .unknown; default: .denied }
        if new != access { access = new }
        if new == .granted { refresh() } else { soonTimer?.invalidate(); soon = nil; today = []; dayEvents = []; busyDays = [] }
    }
    static func openSettings() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!) }

    // MARK: Moving around

    func select(_ day: Date) {
        selectedDay = day; dayEvents = []
        if !cal.isDate(day, equalTo: month, toGranularity: .month) { month = cal.dateInterval(of: .month, for: day)?.start ?? day }
        refresh()
    }
    func shiftMonth(_ by: Int) { if let m = cal.date(byAdding: .month, value: by, to: month) { month = m; refresh() } }
    /// Whole weeks covering the month, starting on the locale's first weekday.
    static func grid(for month: Date, calendar c: Calendar = .current) -> [Date] {
        guard let m = c.dateInterval(of: .month, for: month), let count = c.range(of: .day, in: .month, for: month)?.count else { return [] }
        let lead = (c.component(.weekday, from: m.start) - c.firstWeekday + 7) % 7, cells = (lead + count + 6) / 7 * 7
        return (0..<cells).compactMap { c.date(byAdding: .day, value: $0 - lead, to: m.start) }
    }
    private func dayMayHaveChanged() {
        let t = cal.startOfDay(for: .now)
        if t != lastToday { let follow = cal.isDate(selectedDay, inSameDayAs: lastToday); lastToday = t; if follow { select(.now); return } }
        refresh()
    }

    // MARK: Reading

    func refresh() {
        guard on, access == .granted else { return }
        generation += 1
        let g = generation, store = store, c = cal, now = Date.now, t0 = c.startOfDay(for: now), d0 = c.startOfDay(for: selectedDay), grid = Self.grid(for: month)
        Task.detached(priority: .userInitiated) {
            @Sendable func day(_ d: Date) -> Date { c.date(byAdding: .day, value: 1, to: d) ?? d.addingTimeInterval(86400) }
            let near = Self.fetch(store, t0, day(t0).addingTimeInterval(660)), sel = Self.fetch(store, d0, day(d0))
            var busy = Set<Date>()
            if let a = grid.first, let z = grid.last {
                for e in Self.fetch(store, a, day(z)) {
                    var d = c.startOfDay(for: max(e.start, a)); let stop = min(e.end, day(z))
                    repeat { busy.insert(d); d = day(d) } while d < stop
                }
            }
            await MainActor.run { [busy] in
                guard g == self.generation, self.access == .granted else { return }
                let today = near.filter { $0.start < day(t0) }
                if today != self.today { self.today = today }
                if sel != self.dayEvents { self.dayEvents = sel }
                if busy != self.busyDays { self.busyDays = busy }
                self.updateSoon(near)
            }
        }
    }
    nonisolated private static func fetch(_ store: EKEventStore, _ a: Date, _ b: Date) -> [CalEvent] {
        store.events(matching: store.predicateForEvents(withStart: a, end: b, calendars: nil)).compactMap { e in
            guard e.status != .canceled, e.attendees?.first(where: \.isCurrentUser)?.participantStatus != .declined, let s = e.startDate, let f = e.endDate, f > a || s >= a else { return nil }
            let mine = e.organizer?.isCurrentUser ?? true
            return CalEvent(id: key(e), title: e.title?.isEmpty == false ? e.title : "Untitled", start: s, end: f, allDay: e.isAllDay,
                             color: e.calendar.map { Color(nsColor: $0.color) } ?? Ink.blue, editable: mine && e.calendar?.allowsContentModifications == true, recurring: e.hasRecurrenceRules || e.isDetached, link: MeetingLink.find([e.url?.absoluteString, e.location, e.notes]))
        }.sorted { ($0.allDay ? 0 : 1, $0.start, $0.title) < ($1.allDay ? 0 : 1, $1.start, $1.title) }
    }
    /// Occurrences of a repeating event share an identifier, so the start is part of the key.
    nonisolated private static func key(_ e: EKEvent) -> String { "\(e.eventIdentifier ?? e.calendarItemIdentifier)@\(Int(e.startDate?.timeIntervalSince1970 ?? 0))" }

    /// Picks the next event and sleeps until something about it changes: no polling.
    private func updateSoon(_ events: [CalEvent]) {
        soonTimer?.invalidate()
        guard let next = events.filter({ !$0.allDay && $0.start > .now }).min(by: { $0.start < $1.start }) else { if soon != nil { soon = nil }; return }
        let left = next.start.timeIntervalSinceNow, wait: Double
        if left <= 600 {
            if soon == next { objectWillChange.send() } else { soon = next } // the closed notch redraws its minutes
            wait = left.truncatingRemainder(dividingBy: 60) + 0.05
        } else { if soon != nil { soon = nil }; wait = left - 600 + 0.05 }
        let t = Timer(timeInterval: wait, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.updateSoon(events) } }
        t.tolerance = 0.5; RunLoop.main.add(t, forMode: .common); soonTimer = t
    }

    // MARK: Changing. Each returns a message when it could not be done.

    func add(_ q: QuickAdd) -> String? {
        guard access == .granted else { return "opennotch has no calendar access" }
        guard let c = store.defaultCalendarForNewEvents else { return "There is no calendar to add to" }
        let e = EKEvent(eventStore: store)
        e.calendar = c; e.title = q.title; e.startDate = q.start; e.endDate = q.end; e.isAllDay = q.allDay
        return save(e)
    }
    func update(_ event: CalEvent, title: String, start: Date, end: Date) -> String? {
        change(event) { e in
            e.title = title
            if !event.allDay { e.startDate = start; e.endDate = end }
        }
    }
    /// Keeps the event's length. All-day events only move by whole days.
    func move(_ event: CalEvent, to start: Date) -> String? {
        change(event) { e in
            if event.allDay {
                let c = self.cal, days = c.dateComponents([.day], from: c.startOfDay(for: event.start), to: c.startOfDay(for: start)).day ?? 0
                e.startDate = c.date(byAdding: .day, value: days, to: event.start); e.endDate = c.date(byAdding: .day, value: days, to: event.end)
            } else { e.startDate = start; e.endDate = start.addingTimeInterval(event.end.timeIntervalSince(event.start)) }
        }
    }
    func delete(_ event: CalEvent) -> String? {
        guard event.editable, let e = find(event) else { return "That event is no longer there" }
        do { try store.remove(e, span: .thisEvent, commit: true); refresh(); return nil } catch { store.reset(); return error.localizedDescription }
    }
    private func change(_ event: CalEvent, _ edit: (EKEvent) -> Void) -> String? {
        guard event.editable, let e = find(event) else { return "That event is no longer there" }
        edit(e); return save(e)
    }
    private func save(_ e: EKEvent) -> String? {
        do { try store.save(e, span: .thisEvent, commit: true); refresh(); return nil } catch { store.reset(); return error.localizedDescription }
    }
    private func find(_ event: CalEvent) -> EKEvent? {
        guard access == .granted else { return nil }
        let p = store.predicateForEvents(withStart: event.start.addingTimeInterval(-1), end: max(event.end, event.start).addingTimeInterval(1), calendars: nil)
        return store.events(matching: p).first { Self.key($0) == event.id }
    }
}
