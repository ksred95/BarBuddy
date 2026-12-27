import AppKit
import BarBuddyCore
import EventKit
import Observation

/// Creates and removes items in Apple Calendar and Reminders.
@MainActor @Observable
final class ItemStore {
    static let shared = ItemStore()

    enum Problem: LocalizedError {
        case noAccess(EntryKind), noCalendar(EntryKind)
        var errorDescription: String? {
            switch self {
            case .noAccess(.event): "BarBuddy needs access to your calendars."
            case .noAccess(.reminder): "BarBuddy needs access to your reminders."
            case .noCalendar(.event): "There's no calendar to add this to."
            case .noCalendar(.reminder): "There's no reminder list to add this to."
            }
        }
    }

    struct Created {
        var item: EKCalendarItem
        var draft: Draft
        var containerName: String
    }

    @ObservationIgnored private let store = EKEventStore()
    private(set) var calendars: [EKCalendar] = []
    private(set) var lists: [EKCalendar] = []
    private(set) var calendarStatus = EKEventStore.authorizationStatus(for: .event)
    private(set) var reminderStatus = EKEventStore.authorizationStatus(for: .reminder)

    private init() {
        refresh()
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { _ in
            MainActor.assumeIsolated { ItemStore.shared.refresh() }
        }
    }

    func refresh() {
        calendarStatus = EKEventStore.authorizationStatus(for: .event)
        reminderStatus = EKEventStore.authorizationStatus(for: .reminder)
        let byName: (EKCalendar, EKCalendar) -> Bool = { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        calendars = calendarStatus == .fullAccess ? store.calendars(for: .event).filter(\.allowsContentModifications).sorted(by: byName) : []
        lists = reminderStatus == .fullAccess ? store.calendars(for: .reminder).filter(\.allowsContentModifications).sorted(by: byName) : []
    }

    func requestAccess(_ kind: EntryKind) async -> Bool {
        let granted = switch kind {
        case .event: try? await store.requestFullAccessToEvents()
        case .reminder: try? await store.requestFullAccessToReminders()
        }
        if granted == true { store.reset() }
        refresh()
        return granted ?? false
    }

    /// The one picked with a button, then the one named in the text, then the default.
    func container(_ kind: EntryKind, id: String?, name: String?) -> EKCalendar? {
        let isEvent = kind == .event
        let all = isEvent ? calendars : lists
        let preferred = isEvent ? Preferences.shared.calendarID : Preferences.shared.listID
        if let id, let match = all.first(where: { $0.calendarIdentifier == id }) { return match }
        if let name, let match = all.first(where: { $0.title.caseInsensitiveCompare(name) == .orderedSame }) { return match }
        guard !all.isEmpty else { return nil }
        return all.first { $0.calendarIdentifier == preferred }
            ?? (isEvent ? store.defaultCalendarForNewEvents : store.defaultCalendarForNewReminders())
            ?? all.first
    }

    func create(_ draft: Draft, leaving: Bool) throws -> Created {
        guard let container = draft.container else { throw Problem.noCalendar(draft.entry.kind) }
        let item = makeItem(draft, leaving: leaving)
        if let event = item as? EKEvent { try store.save(event, span: .futureEvents, commit: true) }
        if let reminder = item as? EKReminder { try store.save(reminder, commit: true) }
        return Created(item: item, draft: draft, containerName: container.title)
    }

    /// Fills in an item without saving it.
    func makeItem(_ draft: Draft, leaving: Bool) -> EKCalendarItem {
        let entry = draft.entry, start = entry.start ?? Date()
        let item: EKCalendarItem
        switch entry.kind {
        case .event:
            let event = EKEvent(eventStore: store)
            event.startDate = start
            event.endDate = entry.end ?? start
            event.isAllDay = entry.isAllDay
            if let place = draft.place { event.structuredLocation = structured(place) } else { event.location = entry.location }
            if draft.isFree, draft.container?.supportedEventAvailabilities.contains(.free) == true { event.availability = .free }
            if let minutes = entry.alertMinutes { event.addAlarm(EKAlarm(relativeOffset: Double(-minutes) * 60)) }
            item = event
        case .reminder:
            let reminder = EKReminder(eventStore: store)
            var fields: Set<Calendar.Component> = [.calendar, .year, .month, .day]
            if entry.hasTime { fields.formUnion([.hour, .minute, .timeZone]) }
            reminder.dueDateComponents = Calendar.current.dateComponents(fields, from: start)
            if entry.hasTime {
                reminder.addAlarm(EKAlarm(absoluteDate: start))
                if let minutes = entry.alertMinutes, minutes > 0 { reminder.addAlarm(EKAlarm(absoluteDate: start.addingTimeInterval(Double(-minutes) * 60))) }
            }
            if let place = draft.place, place.location != nil {
                let alarm = EKAlarm()
                alarm.structuredLocation = structured(place)
                alarm.proximity = leaving ? .leave : .enter
                reminder.addAlarm(alarm)
            }
            reminder.priority = entry.priority?.rawValue ?? 0
            item = reminder
        }
        item.title = entry.title
        if let container = draft.container { item.calendar = container }
        item.notes = entry.notes
        if let link = entry.link { item.url = URL(string: link.contains("://") ? link : "https://" + link) }
        if let r = entry.repeats { item.addRecurrenceRule(rule(r)) }
        return item
    }

    private func structured(_ place: Place) -> EKStructuredLocation {
        let spot = EKStructuredLocation(title: place.calendarText)
        spot.geoLocation = place.location
        return spot
    }

    private func rule(_ r: Repeat) -> EKRecurrenceRule {
        let frequency: EKRecurrenceFrequency = switch r.unit { case .day: .daily; case .week: .weekly; case .month: .monthly; case .year: .yearly }
        let days = r.weekdays.compactMap { EKWeekday(rawValue: $0).map { EKRecurrenceDayOfWeek($0) } }
        // The last day counts, so end at its final second.
        let end = r.until.flatMap { Calendar.current.date(bySettingHour: 23, minute: 59, second: 59, of: $0) }.map { EKRecurrenceEnd(end: $0) }
        return EKRecurrenceRule(recurrenceWith: frequency, interval: r.interval, daysOfTheWeek: days.isEmpty ? nil : days, daysOfTheMonth: nil,
                                monthsOfTheYear: nil, weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil, end: end)
    }

    func undo(_ created: Created) throws {
        if let event = created.item as? EKEvent { try store.remove(event, span: .futureEvents, commit: true) }
        if let reminder = created.item as? EKReminder { try store.remove(reminder, commit: true) }
    }

    /// Apple has no official way to open one item, so these links could stop
    /// working in a future macOS. If one fails, the app itself is opened.
    func openInApple(_ created: Created) {
        let id = created.item.calendarItemIdentifier
        let link: String, app: String
        if let event = created.item as? EKEvent {
            var path = id
            if event.hasRecurrenceRules, let start = event.startDate {
                let f = DateFormatter()
                f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC")
                f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
                path = f.string(from: start) + "/" + id
            }
            link = "ical://ekevent/\(path)?method=show&options=more"; app = "com.apple.iCal"
        } else {
            link = "x-apple-reminderkit://REMCDReminder/\(id)"; app = "com.apple.reminders"
        }
        if let url = URL(string: link), NSWorkspace.shared.open(url) { return }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }
}
