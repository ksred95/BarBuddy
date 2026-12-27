import Foundation

/// Finds dates, times and other details in a piece of text. Each match is
/// blanked out so later rules can't read the same words twice.
final class PhraseScanner {
    enum Tag { case when, duration, repeats, location, container, priority, alert, arrival, notes, link }

    struct ClockTime {
        var hour: Int, minute: Int
        /// True for "6" or "6:30", where am or pm has to be worked out.
        var ambiguous: Bool
    }

    static let blank = "\u{1}"

    let source: NSString
    let masked: NSMutableString
    let settings: ParserSettings
    let isAnswer: Bool
    private(set) var spans: [(range: NSRange, tag: Tag)] = []

    var day: Date?
    var exact: Date?
    var time: ClockTime?
    var endTime: ClockTime?
    var part: DayPart?
    var isTonight = false
    var minutes: Int?
    var allDay = false
    /// The last day of "3-10 August".
    var endDay: Date?
    var repeats: Repeat?
    var location: String?
    var container: (name: String, kind: EntryKind)?
    var priority: Priority?
    var alertMinutes: Int?
    var arrival: Arrival?
    var notes: String?
    var link: String?
    private var defaultTag = Tag.when

    init(_ text: String, settings: ParserSettings, isAnswer: Bool = false) {
        source = text as NSString
        masked = NSMutableString(string: text)
        self.settings = settings
        self.isAnswer = isAnswer
        if !isAnswer { findExtras() }
        findContainer()
        defaultTag = .repeats
        findRepeat()
        findRepeatEnd()
        defaultTag = .when
        findRelative()
        findTimes()
        findDuration()
        findDates()
        findDate()
        findLooseHour()
        findDayPart()
        findArrival()
        findLocation()
    }

    /// The text with the given kinds of match removed.
    func text(removing tags: Set<Tag>) -> String {
        let out = NSMutableString(string: source)
        var unwanted = IndexSet()
        for span in spans where tags.contains(span.tag) { unwanted.formUnion(IndexSet(integersIn: Range(span.range)!)) }
        for range in unwanted.rangeView.reversed() { out.replaceCharacters(in: NSRange(range), with: " ") }
        return out as String
    }

    // MARK: Matching

    private static var cache: [String: NSRegularExpression] = [:]
    private static let lock = NSLock()

    static func regex(_ pattern: String) -> NSRegularExpression {
        lock.lock(); defer { lock.unlock() }
        if let hit = cache[pattern] { return hit }
        // \d also matches digits from other alphabets, which Int can't read.
        let made = try! NSRegularExpression(pattern: pattern.replacingOccurrences(of: #"(?<!\\)\\d"#, with: "[0-9]", options: .regularExpression), options: [.caseInsensitive])
        cache[pattern] = made
        return made
    }

    /// Accepts the first match for which `use` returns true.
    @discardableResult
    private func take(_ pattern: String, _ use: ([String?], NSRange) -> Bool) -> Bool {
        take(pattern, defaultTag, use)
    }

    @discardableResult
    private func take(_ pattern: String, _ tag: Tag, _ use: ([String?], NSRange) -> Bool) -> Bool {
        let all = NSRange(location: 0, length: masked.length)
        for match in Self.regex(pattern).matches(in: masked as String, range: all) {
            let groups: [String?] = (0..<match.numberOfRanges).map {
                let r = match.range(at: $0)
                return r.location == NSNotFound ? nil : masked.substring(with: r)
            }
            if use(groups, match.range) {
                spans.append((match.range, tag))
                masked.replaceCharacters(in: match.range, with: String(repeating: Self.blank, count: match.range.length))
                return true
            }
        }
        return false
    }

    private func following(_ range: NSRange) -> String { masked.substring(from: NSMaxRange(range)) }

    // MARK: Vocabulary

    static let weekday = "monday|mon|tuesday|tues|tue|wednesday|weds|wed|thursday|thurs|thur|thu|friday|fri|saturday|sat|sunday|sun"
        // Slips that are easy to make while typing fast.
        + "|teusday|tuseday|tuesdya|tuesdy|tusday|tueday|wensday|wednsday|wendesday|wedensday|wednesdy|wedneday|thrusday|thursdy|thurday|thusday|thrs|firday|friady|fridya|satuday|saterday|satruday|saturdy|sundya|mondya|monady"
    static let month = "january|jan|february|feb|march|mar|april|apr|may|june|jun|july|jul|august|aug|september|sept|sep|october|oct|november|nov|december|dec"
    static let number = #"\d+(?:\.\d+)?|half an|a couple of|an?|one|two|three|four|five|six|seven|eight|nine|ten|twelve"#
    static let strictTime = #"(?:\d{1,2}(?:[:.]\d{2})?\s*(?:am|pm|a\.m\.?|p\.m\.?)|\d{1,2}:\d{2}|noon|midday|midnight|(?:half|quarter)\s+(?:past|to)\s+\d{1,2}(?:\s*(?:am|pm))?|half\s+\d{1,2}(?:\s*(?:am|pm))?)(?!\w)"#
    static let looseTime = #"\d{1,2}(?:[:.]\d{2})?(?!\w)"#

    static func weekdayNumber(_ s: String) -> Int {
        // By first letters, so that misspellings work too.
        let s = s.lowercased()
        return [("su", 1), ("m", 2), ("tu", 3), ("te", 3), ("w", 4), ("th", 5), ("f", 6)].first { s.hasPrefix($0.0) }?.1 ?? 7
    }
    static func monthNumber(_ s: String) -> Int {
        ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
            .firstIndex(of: String(s.lowercased().prefix(3))).map { $0 + 1 } ?? 1
    }
    static func amount(_ s: String) -> Double {
        let words: [String: Double] = ["half an": 0.5, "a couple of": 2, "a": 1, "an": 1, "one": 1, "two": 2, "three": 3,
            "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "twelve": 12]
        // Kept to a size that dates can cope with.
        return words[s.lowercased()] ?? min(Double(s) ?? 1, 100_000)
    }

    static func clock(_ raw: String) -> ClockTime? {
        let s = raw.lowercased().replacingOccurrences(of: ".m.", with: "m").replacingOccurrences(of: ".m", with: "m")
            .trimmingCharacters(in: .whitespaces)
        if s == "noon" || s == "midday" { return .init(hour: 12, minute: 0, ambiguous: false) }
        if s == "midnight" { return .init(hour: 0, minute: 0, ambiguous: false) }
        let digits = s.split(whereSeparator: { !$0.isNumber }).map(String.init)
        guard let first = digits.first, var hour = Int(first) else { return nil }
        var minute = digits.count > 1 ? Int(digits[1])! : 0
        let am = s.hasSuffix("am"), pm = s.hasSuffix("pm")
        guard hour < 24, minute < 60, !(am || pm) || (1...12).contains(hour) else { return nil }
        if s.hasPrefix("half") { minute = 30; if s.contains(" to ") { return nil } }
        if s.hasPrefix("quarter") {
            if s.contains(" to ") { minute = 45; hour = hour == 1 ? 12 : (hour + 23) % 24 } else { minute = 15 }
            // "quarter to 12pm" is 11:45am.
            if hour == 11, minute == 45, am || pm { return .init(hour: pm ? 11 : 23, minute: 45, ambiguous: false) }
        }
        if am { return .init(hour: hour % 12, minute: minute, ambiguous: false) }
        if pm { return .init(hour: hour % 12 + 12, minute: minute, ambiguous: false) }
        return .init(hour: hour, minute: minute, ambiguous: (1...12).contains(hour) && !first.hasPrefix("0"))
    }

    // MARK: Rules

    private func findExtras() {
        take(#"(?:^|\s)[,;]?\s*notes?:\s*(.+)$"#, .notes) { g, _ in notes = g[1]; return true }
        take(#"\bhttps?://[^\s\x01]+"#, .link) { g, _ in link = g[0]; return true }

        let unit = #"[\s-]*(minutes?|mins?|hours?|hrs?|days?|weeks?)"#
        let use: ([String?], NSRange) -> Bool = { [self] g, _ in
            let u = g[2]!.lowercased()
            let scale: Double = u.hasPrefix("m") ? 1 : u.hasPrefix("h") ? 60 : u.hasPrefix("d") ? 1440 : 10080
            alertMinutes = Int(Self.amount(g[1]!) * scale); return true
        }
        if !take(#"[,;]?\s*\b(?:and\s+)?(?:remind|alert|notify|warn)\s+me\s+("# + Self.number + ")" + unit + #"\s+(?:before(?:hand)?|earlier|early|prior)\b"#, .alert, use),
           !take(#"[,;]?\s*\b(?:with\s+(?:an?\s+)?)?(?:alert|reminder)\s+("# + Self.number + ")" + unit + #"\s+(?:before(?:hand)?|earlier|early|prior)\b"#, .alert, use) {
            take(#"[,;]?\s*\bwith\s+(?:an?\s+)?("# + Self.number + ")" + unit + #"\s+(?:alert|warning|reminder|notice)\b"#, .alert, use)
        }

        if take(#"[,;]?\s*\b(?:with\s+)?(high|medium|low)[\s-]+priority\b"#, .priority, { g, _ in priority = Self.priority(g[1]!); return true }) { return }
        if take(#"[,;]?\s*\bpriority:?\s+(high|medium|low)\b"#, .priority, { g, _ in priority = Self.priority(g[1]!); return true }) { return }
        // Apple's own shorthand: ! is low, !!! is high.
        if take(#"(?<!\S)(!{1,3})(?!\S)"#, .priority, { g, _ in priority = [.low, .medium, .high][g[1]!.count - 1]; return true }) { return }
        take(#"[,;]?\s*\b(?:urgent|urgently|asap)\b(?!\s+care):?"#, .priority) { _, _ in priority = .high; return true }
    }

    private static func priority(_ s: String) -> Priority {
        switch s.lowercased() { case "high": .high; case "medium": .medium; default: .low }
    }

    /// "every Monday until 5 March"
    private func findRepeatEnd() {
        guard repeats != nil, !isAnswer else { return }
        take(#"\b(?:until|till|til|ending)\s+([^\x01]+)"#) { g, _ in
            let end = PhraseScanner(g[1]!, settings: settings, isAnswer: true)
            guard let day = end.day, end.text(removing: [.when]).trimmingCharacters(in: .whitespaces).isEmpty else { return false }
            repeats?.until = day; return true
        }
    }

    private func findArrival() {
        guard !isAnswer else { return }
        let place = #"((?:(?!\s+(?:with|for|about)\s)[^\x01])+)"#
        if take(#"\bwhen(?:ever)?\s+i(?:\s+(?:get|arrive)|['’]m|\s+am)\s+(?:(?:to|at|in)\s+)?"# + place, .arrival, { g, _ in
            arrival = Arrival(place: g[1]!.trimmingCharacters(in: .whitespaces.union(.punctuationCharacters)), leaving: false); return !arrival!.place.isEmpty
        }) { return }
        take(#"\bwhen(?:ever)?\s+i\s+leave\s+"# + place, .arrival) { g, _ in
            arrival = Arrival(place: g[1]!.trimmingCharacters(in: .whitespaces.union(.punctuationCharacters)), leaving: true); return !arrival!.place.isEmpty
        }
    }

    private func findContainer() {
        let names = settings.calendarNames.map { ($0, EntryKind.event) } + settings.listNames.map { ($0, EntryKind.reminder) }
        for (name, kind) in names.sorted(by: { $0.0.count > $1.0.count }) where !name.isEmpty {
            let word = kind == .event ? "calendar" : "list"
            let ends = name.lowercased().hasSuffix(word)
            let pattern = #"(?<!\w)(?:in|on|to|under)\s+(?:(?:my|the)\s+)?"# + NSRegularExpression.escapedPattern(for: name)
                + (ends ? "" : #"\s+"# + word) + #"(?!\w)"#
            if take(pattern, .container, { _, _ in true }) { container = (name, kind); return }
        }
    }

    private func findRepeat() {
        let wd = Self.weekday
        if take(#"\b(?:on\s+)?(?:every|each)\s+(other\s+)?((?:"# + wd + #")s?(?:\s*(?:,|and|&|,\s*and)\s*(?:"# + wd + #")s?)*)\b"#, { g, _ in
            let found = Self.regex(#"\b(?:"# + wd + ")").matches(in: g[2]!, range: NSRange(location: 0, length: (g[2]! as NSString).length))
            let days = Set(found.map { Self.weekdayNumber((g[2]! as NSString).substring(with: $0.range)) })
            repeats = Repeat(.week, interval: g[1] == nil ? 1 : 2, weekdays: days.sorted())
            return true
        }) { return }
        if take(#"\b(?:every|each)\s+(morning|afternoon|evening|night)\b"#, { g, _ in
            repeats = Repeat(.day); part = DayPart(rawValue: g[1]!.lowercased()); return true
        }) { return }
        if take(#"\b(?:every|each)\s+weekday\b|\b(?:on\s+)?weekdays\b"#, { _, _ in
            repeats = Repeat(.week, weekdays: Array(2...6)); return true
        }) { return }
        if take(#"\b(?:every|each)\s+weekend\b|\b(?:on|at)\s+weekends\b"#, { _, _ in
            repeats = Repeat(.week, weekdays: [1, 7]); return true
        }) { return }
        if take(#"\bevery\s+(?:(other|second|\d+|two|three|four|five|six)\s+)?(day|week|month|year)s?\b"#, { g, _ in
            let n = g[1].map { ["other", "second"].contains($0.lowercased()) ? 2 : Int(Self.amount($0)) } ?? 1
            guard n > 0 else { return false }
            let unit: Repeat.Unit = switch g[2]!.lowercased() { case "day": .day; case "week": .week; case "month": .month; default: .year }
            repeats = Repeat(unit, interval: n); return true
        }) { return }
        if take(#"\b(daily|everyday|each day|weekly|fortnightly|monthly|yearly|annually)\b"#, { g, _ in
            repeats = switch g[1]!.lowercased() {
            case "weekly": Repeat(.week)
            case "fortnightly": Repeat(.week, interval: 2)
            case "monthly": Repeat(.month)
            case "yearly", "annually": Repeat(.year)
            default: Repeat(.day)
            }
            return true
        }) { return }
        take(#"\b(?:on\s+)?(monday|tuesday|wednesday|thursday|friday|saturday|sunday)s\b"#) { g, _ in
            repeats = Repeat(.week, weekdays: [Self.weekdayNumber(g[1]!)]); return true
        }
    }

    private func findRelative() {
        let unit = #"(minutes?|mins?|hours?|hrs?|days?|weeks?|months?|years?)"#
        let use: ([String?], NSRange) -> Bool = { [self] g, _ in
            let n = Self.amount(g[1]!) + (g[3] == nil ? 0 : 0.5), u = g[2]!.lowercased()
            let c = settings.calendar, now = settings.now
            let today = c.startOfDay(for: now)
            if u.hasPrefix("min") || u.hasPrefix("h") {
                let seconds = n * (u.hasPrefix("h") ? 3600 : 60)
                let raw = now.addingTimeInterval(seconds)
                exact = c.date(from: c.dateComponents([.year, .month, .day, .hour, .minute], from: raw))
            } else if u.hasPrefix("d") { day = c.date(byAdding: .day, value: Int(n), to: today) }
            else if u.hasPrefix("w") { day = c.date(byAdding: .day, value: Int(n * 7), to: today) }
            else if u.hasPrefix("mo") { day = c.date(byAdding: .month, value: Int(n), to: today) }
            else { day = c.date(byAdding: .year, value: Int(n), to: today) }
            return true
        }
        if take(#"\bin\s+("# + Self.number + #")\s*"# + unit + #"(\s+and\s+a\s+half)?(?:['’]?\s+time)?\b"#, use) { return }
        take(#"\b("# + Self.number + #")\s*"# + unit + #"(\s+and\s+a\s+half)?\s+from\s+now\b"#, use)
    }

    private func findTimes() {
        let any = "(" + Self.strictTime + "|" + Self.looseTime + ")"
        let strict = Self.regex("^" + Self.strictTime + "$")
        func isStrict(_ s: String) -> Bool { strict.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil }

        let ranged = take(#"(?<![\w:./])(?:(from|at|between)\s+)?"# + any + #"\s*(-|–|—|to|until|till|til|and)\s*"# + any) { g, range in
            let joiner = g[3]!.lowercased(), lead = g[1]?.lowercased()
            if joiner == "and", lead != "between" { return false }
            guard lead != nil || isStrict(g[2]!) || isStrict(g[4]!) else { return false }
            let next = following(range).trimmingCharacters(in: .whitespaces).lowercased()
            if !isStrict(g[4]!), Self.regex("^(?:" + Self.month + #")\b"#).firstMatch(in: next, range: NSRange(location: 0, length: (next as NSString).length)) != nil { return false }
            guard let a = Self.clock(g[2]!), let b = Self.clock(g[4]!) else { return false }
            time = a; endTime = b; return true
        }
        if ranged { return }

        take(#"\b(?:until|till|til)\s+"# + any) { g, _ in
            endTime = Self.clock(g[1]!); return endTime != nil
        }
        if take(#"(?<![\w:./])(?:(?:at|by|from|around|about)\s+|@\s*)?"# + "(" + Self.strictTime + ")", { g, _ in
            time = Self.clock(g[1]!); return time != nil
        }) { return }
        if take(#"\b(?:(?:by|at|before)\s+)?(?:the\s+)?(?:eod|cob|end of (?:the\s+)?(?:working\s+)?day|close of business)\b"#, { _, _ in
            time = .init(hour: 17, minute: 0, ambiguous: false); return true
        }) { return }
        if take(#"(?:\bat\s+|@\s*)(\d{1,2})(?:\s*o['’]?clock)?(?![\w:/%]|\.\d)"#, { g, range in
            // "at 10 Downing Street" is an address, not ten o'clock.
            let next = following(range).trimmingCharacters(in: .whitespaces)
            if let c = next.first, c.isUppercase {
                let ok = Self.regex(#"^(?:"# + Self.weekday + #"|tomorrow|tmrw|today|tonight|at|on|in|for|with|until|next|this|every)\b"#)
                if ok.firstMatch(in: next, range: NSRange(location: 0, length: (next as NSString).length)) == nil { return false }
            }
            time = Self.clock(g[1]!); return time != nil
        }) { return }
        if isAnswer {
            take(#"^\s*("# + Self.looseTime + #")(?:\s*o['’]?clock)?\s*$"#) { g, _ in
                time = Self.clock(g[1]!); return time != nil
            }
        }
    }

    private func findDuration() {
        take(#"\bfor\s+("# + Self.number + #")\s*(minutes?|mins?|m|hours?|hrs?|h)(?:(\s+and\s+a\s+half)|\s*(?:and\s+)?(\d{1,2})\s*(?:minutes?|mins?|m))?\b"#, .duration) { g, _ in
            let scale: Double = g[2]!.lowercased().hasPrefix("h") ? 60 : 1
            let total = (Self.amount(g[1]!) + (g[3] == nil ? 0 : 0.5)) * scale + (g[4].flatMap(Double.init) ?? 0)
            guard total >= 1 else { return false }
            minutes = Int(total); return true
        }
        take(#"\ball[- ]day\b"#) { _, _ in allDay = true; return true }
    }

    private func makeDate(_ d: Int, _ m: Int, _ y: Int?) -> Date? {
        let c = settings.calendar, today = c.startOfDay(for: settings.now)
        var year = y ?? c.component(.year, from: today)
        if year < 100 { year += 2000 }
        func build(_ year: Int) -> Date? {
            let parts = DateComponents(year: year, month: m, day: d)
            guard let date = c.date(from: parts), c.component(.day, from: date) == d, c.component(.month, from: date) == m else { return nil }
            return date
        }
        guard let date = build(year) else { return nil }
        return y == nil && date < today ? build(year + 1) : date
    }

    /// "3-10 August" and "August 3 to 10": whole days, from one to the other.
    private func findDates() {
        guard !isAnswer, time == nil, exact == nil else { return }
        let n = #"(\d{1,2})(?:st|nd|rd|th)?"#, to = #"\s*(?:-|–|—|to|until|till|til)\s*"#, pre = #"\b(?:from\s+)?(?:the\s+)?"#
        func use(_ first: String, _ last: String, _ month: String, _ lastMonth: String? = nil) -> Bool {
            let m = Self.monthNumber(month)
            guard let a = makeDate(Int(first)!, m, nil), var b = makeDate(Int(last)!, lastMonth.map(Self.monthNumber) ?? m, nil) else { return false }
            // Already under way, so the first day was read as next year's.
            if b < a, let next = settings.calendar.date(byAdding: .year, value: 1, to: b) { b = next }
            guard b > a, b.timeIntervalSince(a) < 200 * 86400 else { return false }
            day = a; endDay = b; allDay = true; return true
        }
        if take(pre + n + #"\s+("# + Self.month + ")" + to + n + #"\s+("# + Self.month + #")\b"#, { g, _ in use(g[1]!, g[3]!, g[2]!, g[4]!) }) { return }
        if take(pre + n + to + #"(?:the\s+)?"# + n + #"\s+(?:of\s+)?("# + Self.month + #")\b"#, { g, _ in use(g[1]!, g[2]!, g[3]!) }) { return }
        take(pre + "(" + Self.month + #")\s+"# + n + to + n + #"\b(?!\s*(?:am|pm|:))"#) { g, _ in use(g[2]!, g[3]!, g[1]!) }
    }

    /// The hour in "coffee thurs 11" or "movie tonight 8", which follows a day.
    private func findLooseHour() {
        guard time == nil, exact == nil, !allDay, day != nil else { return }
        take(#"(?<=\x01)\s+(\d{1,2})(?=\s*(?:$|,|\x01|(?:with|w/?|for|at|in)\s))"#) { g, _ in
            guard let hour = Int(g[1]!), (1...12).contains(hour) else { return false }
            time = Self.clock(g[1]!); return time != nil
        }
    }

    private func findDate() {
        guard day == nil, exact == nil else { return }
        let c = settings.calendar, today = c.startOfDay(for: settings.now)
        func plus(_ n: Int) -> Date { c.date(byAdding: .day, value: n, to: today)! }
        let pre = #"\b(?:(?:on|by|from|starting|due)\s+)?"#

        // Nobody says "on tomorrow", so that "on" belongs to the title.
        let near = #"\b(?:(?:by|from|starting|due)\s+)?"#
        if take(near + #"(?:the\s+)?day after tomorrow\b"#, { _, _ in day = plus(2); return true }) { return }
        if take(near + #"(?:tomorrow|tmrw|tmr|tmrow|tomorow|tommorow|tommorrow|tomorrrow|tomoz|2moro)\b"#, { _, _ in day = plus(1); return true }) { return }
        if take(near + #"today\b"#, { _, _ in day = today; return true }) { return }
        if take(#"\b(?:tonight|tonite)\b"#, { _, _ in day = today; part = .night; isTonight = true; return true }) { return }

        let year = #"(?:,?\s+(\d{4}))?\b"#
        if take(pre + #"(?:the\s+)?(\d{1,2})(?:st|nd|rd|th)?\s+(?:of\s+)?("# + Self.month + ")" + year, { g, _ in
            day = makeDate(Int(g[1]!)!, Self.monthNumber(g[2]!), g[3].flatMap { Int($0) }); return day != nil
        }) { return }
        if take(pre + "(" + Self.month + #")\s+(?:the\s+)?(\d{1,2})(?:st|nd|rd|th)?"# + year, { g, _ in
            day = makeDate(Int(g[2]!)!, Self.monthNumber(g[1]!), g[3].flatMap { Int($0) }); return day != nil
        }) { return }
        if take(pre + #"(\d{4})-(\d{2})-(\d{2})\b"#, { g, _ in
            day = makeDate(Int(g[3]!)!, Int(g[2]!)!, Int(g[1]!)!); return day != nil
        }) { return }
        if take(pre + #"(\d{1,2})/(\d{1,2})(?:/(\d{4}|\d{2}))?(?![\w/])"#, { g, _ in
            let a = Int(g[1]!)!, b = Int(g[2]!)!, y = g[3].flatMap { Int($0) }
            day = settings.dayFirst ? makeDate(a, b, y) : makeDate(b, a, y); return day != nil
        }) { return }
        if take(#"\b(?:on|by)\s+the\s+(\d{1,2})(?:st|nd|rd|th)\b"#, { g, _ in
            let wanted = Int(g[1]!)!
            guard (1...31).contains(wanted) else { return false }
            day = (0..<62).map(plus).first { c.component(.day, from: $0) == wanted }; return day != nil
        }) { return }

        if take(#"\b(?:(?:on|by|from|starting|due)\s+)?(?:(this|next|nxt)\s+)?("# + Self.weekday + #")\b(\s+week(?=\s*(?:$|[a-z@,\x01]))(?!\s+of\b))?"#, { g, range in
            let name = g[2]!.lowercased(), whole = g[0]!.lowercased()
            // "sun cream" and "sat nav" aren't days.
            if ["sun", "sat", "wed", "mon"].contains(name), whole == name, !isAnswer {
                let next = following(range).trimmingCharacters(in: .whitespaces)
                let ok = next.isEmpty || next.hasPrefix(Self.blank) || DayPart.allCases.contains { next.lowercased().hasPrefix($0.rawValue) }
                if !ok { return false }
            }
            let target = Self.weekdayNumber(name), current = c.component(.weekday, from: today)
            let ahead = (target - current + 7) % 7
            if g[1]?.lowercased().hasPrefix("n") == true {
                // The named day in the next Monday-to-Sunday week.
                let untilMonday = (2 - current + 7) % 7
                day = plus((untilMonday == 0 ? 7 : untilMonday) + (target + 5) % 7)
            } else if g[1] != nil { day = plus(ahead) }
            else { day = plus((ahead == 0 ? 7 : ahead) + (g[3] == nil ? 0 : 7)) }
            return true
        }) { return }
        if take(#"\b(?:next|nxt)\s+(week|month|year)\b"#, { g, _ in
            let unit: Calendar.Component = g[1]!.lowercased() == "month" ? .month : .year
            day = g[1]!.lowercased() == "week" ? plus(7) : c.date(byAdding: unit, value: 1, to: today); return true
        }) { return }
        take(#"\b(?:at\s+|on\s+)?(?:the|this)\s+weekend\b"#) { _, _ in
            day = plus((7 - c.component(.weekday, from: today) + 7) % 7); return true
        }
    }

    private func findDayPart() {
        guard part == nil else { return }
        let names = "(morning|afternoon|evening|night)"
        let use: ([String?], NSRange) -> Bool = { [self] g, _ in part = DayPart(rawValue: g[1]!.lowercased()); return true }
        if take(#"(?<=\x01)\s+(?:in the\s+|at\s+)?"# + names + #"\b"#, use) { return }
        if take(#"\bthis\s+"# + names + #"\b"#, { g, _ in
            part = DayPart(rawValue: g[1]!.lowercased())
            if day == nil { day = settings.calendar.startOfDay(for: settings.now) }
            return true
        }) { return }
        if take(#"\b(?:in the|at)\s+"# + names + #"\b"#, use) { return }
        if isAnswer { take(#"\b"# + names + #"\b"#, use) }
    }

    private func findLocation() {
        guard !isAnswer else { return }
        let all = NSRange(location: 0, length: masked.length)
        let pattern = #"(?<!\blook\s)(?<!\blooking\s)(?<!\blaugh\s)(?:\bat\s+|(?<!\w)@\s*)((?:(?!\s+(?:with|w/?|for|about|at)\s)[^\x01])+)"#
        guard let m = Self.regex(pattern).matches(in: masked as String, range: all).last else { return }
        let name = masked.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces.union(.init(charactersIn: ",.;-")))
        guard !name.isEmpty else { return }
        location = name
        spans.append((m.range, .location))
    }
}
