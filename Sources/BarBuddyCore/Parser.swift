import Foundation

public enum Parser {
    /// Reads `text`. `answer` is the reply to a prompt for a missing detail,
    /// and anything it contains takes priority. `placePicked` means a real place
    /// was chosen, so "when I get to Tesco" can leave a reminder's title.
    public static func parse(_ text: String, answer: String? = nil, mode: EntryMode = .auto, placePicked: Bool = false,
                             settings s: ParserSettings) -> Entry {
        let scan = PhraseScanner(text, settings: s)
        if let answer, !answer.isEmpty { overlay(PhraseScanner(answer, settings: s, isAnswer: true), on: scan) }
        let isTimed = scan.time != nil || scan.part != nil || scan.exact != nil

        let kind: EntryKind = switch mode {
        case .calendar: .event
        case .reminder: .reminder
        case .auto, .stopwatch, .timer, .pomodoro, .calculator, .currency, .weather, .sport, .news, .apps, .ask: guessKind(text, scan)
        }

        // A reminder has no place or length, so those words stay in its title.
        // An event has no priority, so "urgent" stays in its title.
        var tags: Set<PhraseScanner.Tag> = [.when, .repeats, .notes, .link]
        if kind == .event { tags.formUnion([.duration, .location]) } else { tags.insert(.priority) }
        if kind == .reminder, placePicked { tags.insert(.arrival) }
        if kind == .event || isTimed { tags.insert(.alert) }
        let useContainer = scan.container?.kind == kind
        if useContainer { tags.insert(.container) }
        var title = tidy(scan.text(removing: tags))
        let source = scan.source
        var location = kind == .event ? scan.location : nil
        if title.isEmpty, location != nil {
            title = tidy(scan.text(removing: tags.subtracting([.location])))
            location = nil
        }

        var entry = Entry(kind: kind, title: title, start: nil, end: nil, hasTime: false, isAllDay: false,
                          location: location, container: useContainer ? scan.container?.name : nil,
                          repeats: scan.repeats, priority: kind == .reminder ? scan.priority : nil,
                          alertMinutes: tags.contains(.alert) ? scan.alertMinutes : nil,
                          arrival: kind == .reminder ? scan.arrival : nil, notes: scan.notes, link: scan.link,
                          missing: [], hint: nil)
        schedule(&entry, scan, text, s)

        var used = tags
        if entry.location == nil { used.remove(.location) }
        if kind == .reminder, scan.arrival != nil { used.insert(.arrival) }
        for span in scan.spans.sorted(by: { $0.range.location < $1.range.location }) where used.contains(span.tag) {
            let meaning: Meaning = switch span.tag {
            case .when, .duration: .when
            case .repeats: .repeats
            case .location, .arrival: .place
            case .container: .container
            case .priority: .priority
            case .alert: .alert
            case .notes: .notes
            case .link: .link
            }
            entry.highlights.append(.init(range: span.range, meaning: meaning))
            entry.typed[meaning, default: ""] += source.substring(with: span.range) + "|"
        }
        if let answer { entry.typed[.when, default: ""] += answer }
        entry.review(s)
        return entry
    }

    private static func overlay(_ a: PhraseScanner, on b: PhraseScanner) {
        if a.day != nil || a.exact != nil { b.day = a.day; b.exact = a.exact; b.isTonight = a.isTonight }
        if a.time != nil || a.part != nil { b.time = a.time; b.part = a.part ?? (a.time == nil ? nil : b.part); b.endTime = a.endTime }
        if let m = a.minutes { b.minutes = m }
        if let r = a.repeats { b.repeats = r }
        if a.allDay { b.allDay = true }
    }

    // MARK: Event or reminder?

    static let eventWords = "meeting|meet|meetup|lunch|dinner|breakfast|brunch|drinks|coffee|appointment|appt|party|birthday|wedding|interview|conference|concert|gig|flight|holiday|class|lesson|session|match|game|dentist|doctor|gp|haircut|standup|catch[- ]?up|call with|date night|cinema|movie|theatre|exam"
    static let taskVerbs = "buy|book|call|ring|phone|email|text|message|send|pay|take|pick|collect|clean|wash|brush|order|cancel|check|finish|submit|renew|reply|return|water|feed|put|bring|get|make|write|read|do|fix|post|print|prepare|pack|charge|tidy|hoover|empty|ask|tell|cook|plan|organise|organize|update|review|sort|turn|drop"
    static let reminderCue = #"^\s*(?:please\s+)?(?:remind me(?:\s+(?:to|that|about))?|(?:set|add|create)\s+a\s+reminder(?:\s+(?:to|for))?|reminder(?:\s+to|:)?|remember\s+to|don['’]?t\s+forget(?:\s+to)?)(?=\s|$)"#

    private static func has(_ pattern: String, _ text: String) -> Bool {
        PhraseScanner.regex(pattern).firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }

    private static func guessKind(_ text: String, _ scan: PhraseScanner) -> EntryKind {
        if has(reminderCue, text) { return .reminder }
        if let kind = scan.container?.kind { return kind }
        if scan.arrival != nil { return .reminder }
        if scan.allDay || scan.endTime != nil { return .event }
        let hasTime = scan.time != nil || scan.part != nil || scan.exact != nil
        let person = has(#"\b(?:with|w/?)\s+(?!food|water|milk|breakfast|lunch|dinner)\w"#, text)
        if hasTime, person || scan.location != nil { return .event }
        let isTask = has(#"^\s*(?:"# + taskVerbs + #")\b(?!\s+with\b)"#, withoutLeadIn(text))
        if isTask { return .reminder }
        if scan.minutes != nil || has(#"\b(?:"# + eventWords + #")\b"#, text) { return .event }
        return .reminder
    }

    // MARK: Title

    /// Drops openings such as "I need to" and the "go" in "go buy milk".
    private static func withoutLeadIn(_ raw: String) -> String {
        var t = raw
        for pattern in [#"^\s*(?:(?:i\s+)?(?:need|have|want)\s+to|i(?:['’]ve)?\s+got\s+to|(?:i(?:['’]ve)?\s+)?gotta|i\s+(?:must|should))\s+"#,
                        #"^\s*go\s+(?:and\s+)?(?=(?:"# + taskVerbs + #")\b)"#] {
            t = PhraseScanner.regex(pattern).stringByReplacingMatches(in: t, range: NSRange(location: 0, length: (t as NSString).length), withTemplate: "")
        }
        return t
    }

    private static let smallWords: Set<String> = ["a", "an", "the", "and", "or", "but", "nor", "of", "for", "to", "in", "on", "at",
                                                  "by", "with", "from", "as", "via", "vs", "per", "into", "than"]

    static func titleCase(_ text: String) -> String {
        let words = text.split(separator: " ").map(String.init)
        return words.enumerated().map { i, word in
            // Leave names like "iPhone" and "GP" as they were typed.
            if word.dropFirst().contains(where: \.isUppercase) { return word }
            if i > 0, i < words.count - 1, !words[i - 1].hasSuffix(":"), smallWords.contains(word.lowercased()) { return word.lowercased() }
            return word.split(separator: "-", omittingEmptySubsequences: false).map { part in
                guard let at = part.firstIndex(where: { $0.isLetter || $0.isNumber }) else { return String(part) }
                return part[..<at] + part[at].uppercased() + part[part.index(after: at)...]
            }.joined(separator: "-")
        }.joined(separator: " ")
    }

    private static func tidy(_ raw: String) -> String {
        var t = PhraseScanner.regex(reminderCue).stringByReplacingMatches(in: raw, range: NSRange(location: 0, length: (raw as NSString).length), withTemplate: "")
        t = withoutLeadIn(t)
        t = PhraseScanner.regex(#"(?<=\S\s)(?-i:w)(?:/\s*|\s+)(?=\w)"#).stringByReplacingMatches(in: t, range: NSRange(location: 0, length: (t as NSString).length), withTemplate: "with ")
        t = t.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        t = t.trimmingCharacters(in: .whitespaces.union(.init(charactersIn: ",;:-–—")))
        t = t.replacingOccurrences(of: " ,", with: ",")
        return titleCase(t)
    }

    // MARK: Dates

    private static func resolve(_ t: PhraseScanner.ClockTime, part: DayPart?, text: String) -> TimeOfDay {
        guard t.ambiguous else { return .init(t.hour, t.minute) }
        let twelve = t.hour % 12
        let pm: Bool
        if let part { pm = part == .morning ? false : !(part == .night && twelve < 5) }
        else if has(#"\b(?:breakfast|sunrise)\b"#, text) { pm = false }
        else if has(#"\b(?:dinner|drinks|party|pub|cinema|film|movie|gig|concert|theatre|takeaway)\b"#, text) { pm = true }
        else { pm = twelve < 8 }
        return .init(pm ? twelve + 12 : twelve, t.minute)
    }

    private static func schedule(_ e: inout Entry, _ scan: PhraseScanner, _ text: String, _ s: ParserSettings) {
        let c = s.calendar, today = c.startOfDay(for: s.now)
        func at(_ day: Date, _ t: TimeOfDay) -> Date { c.date(bySettingHour: t.hour, minute: t.minute, second: 0, of: day) ?? day }

        if let exact = scan.exact {
            e.start = exact; e.hasTime = true
        } else {
            var time: TimeOfDay?
            if let t = scan.time {
                if t.ambiguous, let end = scan.endTime, !end.ambiguous {
                    // "11-1pm" starts at 11am, "3-4pm" at 3pm.
                    let endMinutes = end.hour == 0 && end.minute == 0 ? 24 * 60 : end.hour * 60 + end.minute
                    let late = TimeOfDay(t.hour % 12 + 12, t.minute)
                    time = late.minutes < endMinutes ? late : .init(t.hour % 12, t.minute)
                } else { time = resolve(t, part: scan.part, text: text) }
            } else if let part = scan.part { time = s.dayParts[part] }
            if scan.allDay { time = nil }

            var day = scan.day
            if day == nil, let rule = scan.repeats {
                let passed = time.map { at(today, $0) <= s.now } ?? false
                day = ((passed ? 1 : 0)..<9).compactMap { c.date(byAdding: .day, value: $0, to: today) }
                    .first { rule.weekdays.isEmpty || rule.weekdays.contains(c.component(.weekday, from: $0)) }
            } else if day == nil, let time {
                day = at(today, time) <= s.now ? c.date(byAdding: .day, value: 1, to: today) : today
            } else if let d = day, let rule = scan.repeats, !rule.weekdays.isEmpty {
                day = (0..<7).compactMap { c.date(byAdding: .day, value: $0, to: d) }
                    .first { rule.weekdays.contains(c.component(.weekday, from: $0)) }
            }
            if scan.isTonight, let t = time, t.hour < 5, let d = day { day = c.date(byAdding: .day, value: 1, to: d) }

            if let day {
                e.start = time.map { at(day, $0) } ?? day
                e.hasTime = time != nil
            }
            e.isAllDay = scan.allDay && e.kind == .event && day != nil
        }

        guard e.kind == .event, let start = e.start else { return }
        if e.isAllDay { e.end = scan.endDay ?? start }
        else if e.hasTime {
            if let t = scan.endTime {
                let day = c.startOfDay(for: start)
                var choices = [at(day, .init(t.hour, t.minute))]
                if t.ambiguous { choices = [at(day, .init(t.hour % 12, t.minute)), at(day, .init(t.hour % 12 + 12, t.minute))] }
                e.end = choices.first { $0 > start } ?? c.date(byAdding: .day, value: 1, to: choices[0])
            } else { e.end = start.addingTimeInterval(Double(scan.minutes ?? s.defaultMinutes) * 60) }
        }
    }

    // MARK: Hints

    static func hint(_ e: Entry, _ s: ParserSettings) -> String? {
        if e.missing.contains(.title) { return "Add a name for it" }
        if e.missing.contains(.date) {
            return e.kind == .event ? "Add a day and time, like tomorrow at 5pm" : "Add a day, like tomorrow or Friday evening"
        }
        if let start = e.start, e.hasTime, start < s.now { return "That time has already passed" }
        if !e.hasTime, !e.isAllDay {
            return e.kind == .event ? "Add a time, like 5pm, evening or all day" : "Add a time, like 5pm or evening"
        }
        if e.kind == .event, e.location == nil { return "Add a place, like at Costa" }
        return nil
    }
}

// MARK: - Changes made with buttons

extension Entry {
    /// Works out again what is missing and which hint to show.
    mutating func review(_ s: ParserSettings) {
        missing = []
        if title.isEmpty { missing.append(.title) }
        if start == nil { missing.append(.date) }
        if kind == .event, !hasTime, !isAllDay { missing.append(.time) }
        hint = Parser.hint(self, s)
    }

    public mutating func setTimes(start: Date, end: Date, hasTime: Bool, isAllDay: Bool, _ s: ParserSettings) {
        let c = s.calendar
        self.isAllDay = isAllDay && kind == .event
        self.hasTime = hasTime && !self.isAllDay
        self.start = self.hasTime ? start : c.startOfDay(for: start)
        self.end = kind == .reminder ? nil : self.isAllDay ? max(c.startOfDay(for: end), self.start!)
            : end > start ? end : start.addingTimeInterval(Double(s.defaultMinutes) * 60)
        review(s)
    }

    public mutating func setRepeat(_ rule: Repeat?, _ s: ParserSettings) {
        repeats = rule
        if let rule, !rule.weekdays.isEmpty, let first = start,
           let gap = (0..<7).first(where: { rule.weekdays.contains(s.calendar.component(.weekday, from: s.calendar.date(byAdding: .day, value: $0, to: first)!)) }) {
            start = s.calendar.date(byAdding: .day, value: gap, to: first)
            end = end.flatMap { s.calendar.date(byAdding: .day, value: gap, to: $0) }
        }
        review(s)
    }

    public mutating func setLocation(_ name: String?, _ s: ParserSettings) { location = name; review(s) }
}
