import Foundation

public enum EntryKind: Sendable { case event, reminder }

public enum EntryMode: String, CaseIterable, Sendable {
    case auto, calendar, reminder, stopwatch, timer, pomodoro, calculator, currency, weather, sport, news, apps, ask

    /// Whether this mode makes an event or a reminder.
    public var makesEntry: Bool { self == .auto || self == .calendar || self == .reminder }

    /// The kind of timer this mode makes, if it makes one.
    public var timer: TimerKind? { TimerKind(rawValue: rawValue) }

    /// Puts a saved order right: Auto first, everything once, and anything new at the end.
    public static func order(_ saved: [String]) -> [EntryMode] {
        var order: [EntryMode] = [.auto]
        for mode in saved.compactMap(EntryMode.init) + allCases where !order.contains(mode) { order.append(mode) }
        return order
    }
}

public enum DayPart: String, CaseIterable, Sendable { case morning, afternoon, evening, night }

public struct TimeOfDay: Equatable, Sendable {
    public var hour: Int
    public var minute: Int
    public init(_ hour: Int, _ minute: Int = 0) { self.hour = hour; self.minute = minute }
    var minutes: Int { hour * 60 + minute }
}

public struct Repeat: Equatable, Sendable {
    public enum Unit: Sendable { case day, week, month, year }
    public var unit: Unit
    public var interval: Int
    /// 1 = Sunday ... 7 = Saturday, matching Calendar.
    public var weekdays: [Int]
    /// The last day it can happen, if there is one.
    public var until: Date?
    public init(_ unit: Unit, interval: Int = 1, weekdays: [Int] = [], until: Date? = nil) {
        self.unit = unit; self.interval = interval; self.weekdays = weekdays; self.until = until
    }
}

public enum Priority: Int, CaseIterable, Sendable {
    /// The numbers Apple Reminders uses.
    case high = 1, medium = 5, low = 9
    public var name: String { switch self { case .high: "High"; case .medium: "Medium"; case .low: "Low" } }
}

/// A place that triggers a reminder, as in "when I get to Tesco".
public struct Arrival: Equatable, Sendable {
    public var place: String
    public var leaving: Bool
}

/// What a piece of typed text was understood to mean.
public enum Meaning: Sendable { case when, repeats, place, container, priority, alert, notes, link }

public struct Highlight: Equatable, Sendable {
    public var range: NSRange
    public var meaning: Meaning
    public init(range: NSRange, meaning: Meaning) { self.range = range; self.meaning = meaning }
}

public struct Segment: Equatable, Sendable {
    public var meaning: Meaning
    public var text: String
}

/// A detail that must be supplied before anything can be created.
public enum Detail: Sendable { case title, date, time }

public struct ParserSettings: Sendable {
    public var now: Date
    public var calendar: Calendar
    public var dayFirst: Bool
    public var uses24Hour: Bool
    public var dayParts: [DayPart: TimeOfDay]
    public var defaultMinutes: Int
    public var calendarNames: [String]
    public var listNames: [String]

    public static let standardDayParts: [DayPart: TimeOfDay] = [
        .morning: .init(9), .afternoon: .init(12), .evening: .init(17), .night: .init(20),
    ]

    public init(now: Date = Date(), calendar: Calendar = .current, dayFirst: Bool = true,
                uses24Hour: Bool = false,
                dayParts: [DayPart: TimeOfDay] = ParserSettings.standardDayParts,
                defaultMinutes: Int = 60, calendarNames: [String] = [], listNames: [String] = []) {
        self.now = now; self.calendar = calendar; self.dayFirst = dayFirst
        self.uses24Hour = uses24Hour; self.dayParts = dayParts
        self.defaultMinutes = defaultMinutes
        self.calendarNames = calendarNames; self.listNames = listNames
    }
}

public struct Entry: Equatable, Sendable {
    public var kind: EntryKind
    public var title: String
    public var start: Date?
    public var end: Date?
    public var hasTime: Bool
    public var isAllDay: Bool
    public var location: String?
    /// Name of the calendar or reminder list the user asked for.
    public var container: String?
    public var repeats: Repeat?
    public var priority: Priority?
    public var alertMinutes: Int?
    public var arrival: Arrival?
    public var notes: String?
    public var link: String?
    /// The typed words behind each detail, and where they are.
    public var highlights: [Highlight] = []
    public var typed: [Meaning: String] = [:]
    public var missing: [Detail]
    /// A gentle suggestion to show while typing.
    public var hint: String?
}

// MARK: - Describing an entry

extension Entry {
    /// For example "Tomorrow, 6–7pm · McDonalds".
    public func details(_ s: ParserSettings) -> String { segments(s).map(\.text).joined(separator: " · ") }

    public func segments(_ s: ParserSettings) -> [Segment] {
        var parts: [Segment] = []
        if let when = whenText(s) { parts.append(.init(meaning: .when, text: when)) }
        if let repeats { parts.append(.init(meaning: .repeats, text: repeats.text(s))) }
        if let location { parts.append(.init(meaning: .place, text: location)) }
        if let container { parts.append(.init(meaning: .container, text: container)) }
        if let priority { parts.append(.init(meaning: .priority, text: priority.name + " priority")) }
        if let alertMinutes { parts.append(.init(meaning: .alert, text: Self.alertText(alertMinutes))) }
        return parts
    }

    public static func alertText(_ minutes: Int) -> String {
        if minutes == 0 { return "At the time" }
        let (n, unit) = minutes % 10080 == 0 ? (minutes / 10080, "week") : minutes % 1440 == 0 ? (minutes / 1440, "day")
            : minutes % 60 == 0 ? (minutes / 60, "hour") : (minutes, "min")
        return "\(n) \(unit)\(n == 1 || unit == "min" ? "" : "s") before"
    }

    public func whenText(_ s: ParserSettings) -> String? {
        guard let start else { return nil }
        var when = Self.dayText(start, s)
        if isAllDay {
            when += ", all day"
            if let end, !s.calendar.isDate(start, inSameDayAs: end) { when = Self.dayText(start, s) + "–" + Self.dayText(end, s) }
        } else if hasTime { when += ", " + timeText(s) }
        return when
    }

    private func timeText(_ s: ParserSettings) -> String {
        guard let start else { return "" }
        let from = Self.clock(start, s)
        guard kind == .event, let end else { return from }
        let to = Self.clock(end, s)
        if !s.uses24Hour, from.suffix(2) == to.suffix(2), s.calendar.isDate(start, inSameDayAs: end) {
            return from.dropLast(2) + "–" + to
        }
        return from + "–" + to
    }

    static func clock(_ date: Date, _ s: ParserSettings) -> String {
        let h = s.calendar.component(.hour, from: date), m = s.calendar.component(.minute, from: date)
        if s.uses24Hour { return String(format: "%02d:%02d", h, m) }
        let hour = h % 12 == 0 ? 12 : h % 12
        return "\(hour)" + (m == 0 ? "" : String(format: ":%02d", m)) + (h < 12 ? "am" : "pm")
    }

    static func dayText(_ date: Date, _ s: ParserSettings) -> String {
        let c = s.calendar
        let gap = c.dateComponents([.day], from: c.startOfDay(for: s.now), to: c.startOfDay(for: date)).day ?? 0
        if gap == 0 { return "Today" }
        if gap == 1 { return "Tomorrow" }
        let d = c.dateComponents([.year, .month, .day, .weekday], from: date)
        let sameYear = d.year == c.component(.year, from: s.now)
        let names = c.shortWeekdaySymbols, months = c.shortMonthSymbols
        let dm = s.dayFirst ? "\(d.day!) \(months[d.month! - 1])" : "\(months[d.month! - 1]) \(d.day!)"
        return "\(names[d.weekday! - 1]) \(dm)" + (sameYear ? "" : " \(d.year!)")
    }
}

extension Repeat {
    public func text(_ s: ParserSettings) -> String {
        base(s.calendar) + (until.map { " until " + Entry.dayText($0, s) } ?? "")
    }

    private func base(_ calendar: Calendar) -> String {
        if Set(weekdays) == Set(2...6) { return "Every weekday" }
        if !weekdays.isEmpty {
            let days = weekdays.map { calendar.shortWeekdaySymbols[$0 - 1] }.joined(separator: ", ")
            return interval == 1 ? "Every \(days)" : "Every \(interval) weeks on \(days)"
        }
        let name = switch unit { case .day: "day"; case .week: "week"; case .month: "month"; case .year: "year" }
        return interval == 1 ? "Every \(name)" : "Every \(interval) \(name)s"
    }
}
