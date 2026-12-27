import SwiftUI
@preconcurrency import EventKit

struct Todo: Identifiable, Equatable { var id: String, title: String, due: Date?, timed: Bool, color: Color, late: Bool, done = false }

/// Apple Reminders: what is due today, overdue, or has no date.
@MainActor final class Todos: ObservableObject {
    @Published private(set) var items: [Todo] = []
    @Published private(set) var access = EKEventStore.authorizationStatus(for: .reminder)
    var allowed: Bool { access == .fullAccess }
    private let store = EKEventStore()
    private var watching: NSObjectProtocol?, asked = 0
    func start() {
        access = EKEventStore.authorizationStatus(for: .reminder); guard allowed, Prefs.shared.c.has(.todos) else { items = []; return }
        if watching == nil { watching = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.load() } } }
        load()
    }
    func request() async { _ = try? await store.requestFullAccessToReminders(); start() }
    var lists: [EKCalendar] { allowed ? store.calendars(for: .reminder) : [] }
    func load() {
        guard allowed else { return }
        asked += 1; let n = asked, end = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: .now))!
        store.fetchReminders(matching: store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)) { r in
            let all = (r ?? []).compactMap { x -> Todo? in
                let due = x.dueDateComponents.flatMap { Calendar.current.date(from: $0) }; if let due, due >= end { return nil }
                let timed = x.dueDateComponents?.hour != nil
                return .init(id: x.calendarItemIdentifier, title: x.title ?? "", due: due, timed: timed, color: Color(cgColor: x.calendar?.cgColor ?? CGColor(gray: 0.6, alpha: 1)), late: due.map { timed ? $0 < .now : $0 < Calendar.current.startOfDay(for: .now) } ?? false)
            }.sorted { ($0.due ?? .distantFuture, $0.title) < ($1.due ?? .distantFuture, $1.title) }
            DispatchQueue.main.async { MainActor.assumeIsolated { [weak self] in guard let self, n == self.asked else { return }; if self.items != all { withAnimation(.snappy) { self.items = all } } } }
        }
    }
    func toggle(_ t: Todo) {
        guard let r = store.calendarItem(withIdentifier: t.id) as? EKReminder else { load(); return }
        r.isCompleted.toggle()
        do { try store.save(r, commit: true) } catch { NSSound.beep(); return }
        // Stays a moment, ticked, so a wrong click can be taken back.
        if let i = items.firstIndex(where: { $0.id == t.id }) { items[i].done = r.isCompleted }
        asked += 1; let n = asked; DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in if self?.asked == n { self?.load() } }
    }
    @discardableResult func add(_ raw: String) -> Bool {
        guard allowed, let list = lists.first(where: { $0.calendarIdentifier == Prefs.shared.c.reminders }) ?? store.defaultCalendarForNewReminders() ?? lists.first(where: \.allowsContentModifications) else { return false }
        let r = EKReminder(eventStore: store); r.calendar = list; let (title, due) = Self.parse(raw); guard !title.isEmpty else { return false }
        r.title = title; r.dueDateComponents = due; if due?.hour != nil, let d = due.flatMap({ Calendar.current.date(from: $0) }) { r.addAlarm(EKAlarm(absoluteDate: d)) }
        do { try store.save(r, commit: true); load(); return true } catch { NSSound.beep(); return false }
    }
    /// "Buy milk tomorrow 5pm" gets a date; "Buy milk" stays without one.
    nonisolated static func parse(_ raw: String, now: Date = .now) -> (String, DateComponents?) {
        let plain = raw.trimmingCharacters(in: .whitespacesAndNewlines); guard let q = QuickAdd.parse(raw, day: now) else { return (plain, nil) }
        if q.title == plain { return (plain, nil) }
        return (q.title, Calendar.current.dateComponents(q.allDay ? [.year, .month, .day] : [.year, .month, .day, .hour, .minute], from: q.start))
    }
}
