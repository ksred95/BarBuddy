import Foundation

public enum TimerKind: String, CaseIterable, Sendable { case stopwatch, timer, pomodoro }

/// A typed request for a timer, such as "pasta timer 8 minutes".
public struct TimerPhrase: Equatable, Sendable {
    public var kind: TimerKind
    /// A timer's length, or a Pomodoro's work time.
    public var seconds: Int?
    public var rest: Int?
    public var name: String?
    /// True when it can only sensibly be a timer, so Auto should choose one.
    public var isCertain: Bool
    public var ranges: [NSRange] = []
    /// The time of day it counts down to, for an alarm set for one.
    public var target: Date?
    public var isAlarm = false

    /// Reads text when the kind of timer has already been chosen, so nothing has to say "timer".
    public static func read(_ text: String, as kind: TimerKind, now: Date = Date(), calendar: Calendar = .current) -> TimerPhrase {
        if kind == .timer, let found = alarm(text, now: now, calendar: calendar, isChosen: true) { return found }
        let said = keyword(kind, text)
        switch kind {
        case .stopwatch: return .init(kind: .stopwatch, isCertain: true, ranges: said.map { [$0] } ?? [])
        case .pomodoro:
            var found = pomodoro(text, said ?? NSRange(location: 0, length: 0))
            found.isCertain = true; found.ranges.removeAll { $0.length == 0 }
            return found
        case .timer:
            var length = durations(in: text, looseSeconds: true).first
            // "8", "pasta 8" and "8 pasta" mean minutes.
            if length == nil, let said { length = bareMinutes(after: said, in: text) }
            if length == nil, let r = first(#"(?<=^|\s)\d{1,3}(?=\s*$)"#, text) ?? first(#"(?<=^|^\s)\d{1,3}(?=\s)"#, text) {
                length = (r, Int((text as NSString).substring(with: r))! * 60)
            }
            let ranges = [said, length?.range].compactMap { $0 }, name = tidy(cut(ranges, from: text))
            return .init(kind: .timer, seconds: length.flatMap { $0.seconds > 0 ? min($0.seconds, TimeText.longest) : nil },
                         name: name.isEmpty ? nil : Parser.titleCase(name), isCertain: true, ranges: ranges)
        }
    }

    /// Works out whether text means a timer, and which kind.
    public static func read(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> TimerPhrase? {
        if let found = alarm(text, now: now, calendar: calendar) { return found }
        // A day, a time of day or an errand means an event or a reminder.
        guard !has(#"\b(?:tomorrow|tmrw|tmw|tonight|today|yesterday|every|daily|weekly|monthly|next|remind|(?:mon|tues?|wed(?:nes)?|thu(?:rs)?|fri|sat(?:ur)?|sun)(?:day)?|at \d+|\d+\s*(?:am|pm)|noon|midnight)\b"#, text),
              !has(#"^\s*(?:(?:i\s+)?(?:need|want|have)\s+to\s+|go\s+)?(?:buy|get|order|fix|return|find|borrow|charge|replace|clean|sell|email|call|ring|text|ask|read|watch|post|pay|book)\b"#, text)
        else { return nil }

        if let r = keyword(.stopwatch, text) {
            let left = tidy(cut([r], from: text))
            return .init(kind: .stopwatch, isCertain: left.isEmpty, ranges: [r])
        }
        if let r = keyword(.pomodoro, text) { return pomodoro(text, r) }
        // "focus 25 break 5" is one too, without saying so.
        if has(#"\b(?:focus|work|study)\b"#, text), has(#"\b(?:rest|break)\b"#, text) {
            let found = pomodoro(text, NSRange(location: 0, length: 0))
            if found.isCertain, found.seconds != nil, found.rest != nil { return found }
        }

        let command = keyword(.timer, text)
        var length = durations(in: text, looseSeconds: true).first
        if length == nil, let command { length = bareMinutes(after: command, in: text) }
        let ranges = [command, length?.range].compactMap { $0 }
        if let l = length, l.seconds < 1 { length = nil }
        guard !ranges.isEmpty else { return nil }
        let name = tidy(cut(ranges, from: text))
        var found = TimerPhrase(kind: .timer, seconds: length.map { min($0.seconds, TimeText.longest) },
                                name: name.isEmpty ? nil : Parser.titleCase(name), isCertain: true, ranges: ranges)
        if command == nil {
            // "14:30" by itself is far more likely to be a time of day, and
            // "in 10 minutes" and "10 minutes before" are about when, not how long.
            guard let length, !(text as NSString).substring(with: length.range).contains(":"), !has(#"\b(?:in|after|within)\s*$"#, (text as NSString).substring(to: length.range.location)),
                  !has(#"^\s*(?:before|after|early|late|ago|earlier|later)\b"#, (text as NSString).substring(from: NSMaxRange(length.range))) else { return nil }
            found.isCertain = name.isEmpty || isShortTask(name, length, in: text)
        } else if length == nil { found.isCertain = name.isEmpty }
        return found
    }

    /// "tea 5m" or "10 minute nap": a few words with a length at one end, which is far more
    /// likely to be a timer than a reminder with no day. Meetings and jobs to do are left alone.
    private static func isShortTask(_ name: String, _ length: (range: NSRange, seconds: Int), in text: String) -> Bool {
        let ns = text as NSString
        let atEnd = ns.substring(from: NSMaxRange(length.range)).trimmingCharacters(in: .whitespaces.union(.punctuationCharacters)).isEmpty
        let atStart = tidy(ns.substring(to: length.range.location)).isEmpty
        return (atEnd || atStart) && length.seconds <= 4 * 3600 && name.split(separator: " ").count <= 3
            && !has(#"\b(?:"# + Parser.eventWords + #"|with|at|alert|alarm|reminder|notice|before|after|early)\b"#, text) && !has(#"^\s*(?:"# + Parser.taskVerbs + #")\b"#, name)
            && !has(#"(?:^|\s)\d"#, name)
    }

    /// The word that asks for a kind of timer, allowing for short forms and slips.
    private static func keyword(_ kind: TimerKind, _ text: String) -> NSRange? {
        switch kind {
        case .stopwatch: first(#"\bstop[- ]?watch\b|\bstart timing\b"#, text) ?? near("stopwatch", in: text)
        case .timer: first(#"\b(?:timers?|tiemr|timmer|tmier|timre|count\s?down|time me)(?=\d|\b)"#, text)
        case .pomodoro: first(#"\bpom(?:o|os|odoros?)(?=\d|\b)|\bpoms?(?=\s*\d)|(?<=\d\s|\d[hms]\s|min\s|mins\s)pom\b"#, text) ?? near("pomodoro", in: text)
        }
    }

    /// A word within two slips of the right one, such as "pomadoro" or "stopwach".
    private static func near(_ wanted: String, in text: String) -> NSRange? {
        regex(#"[a-z]{6,}"#).matches(in: text, range: all(text)).map(\.range).first {
            let word = (text as NSString).substring(with: $0).lowercased()
            return word.hasPrefix(wanted.prefix(2)) && slips(word, wanted) <= 2
        }
    }

    /// How many letters have to be added, dropped, changed or swapped with the next one.
    private static func slips(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        guard abs(a.count - b.count) <= 2 else { return 9 }
        var d = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { d[i][0] = i }
        for j in 0...b.count { d[0][j] = j }
        for i in 1...a.count {
            for j in 1...b.count {
                d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1) }
            }
        }
        return d[a.count][b.count]
    }

    /// The 5 in "timer 5", "timer5" or "timer 45 laundry", which means minutes.
    private static func bareMinutes(after word: NSRange, in text: String) -> (range: NSRange, seconds: Int)? {
        let start = NSMaxRange(word), rest = (text as NSString).substring(from: start)
        guard let m = regex(#"^(?:\s+(?:for|of))?\s*(\d{1,3})(?![\w:./])"#).firstMatch(in: rest, range: all(rest)) else { return nil }
        let r = NSRange(location: m.range(at: 1).location + start, length: m.range(at: 1).length)
        return (r, Int((text as NSString).substring(with: r))! * 60)
    }

    private static func pomodoro(_ text: String, _ word: NSRange) -> TimerPhrase {
        var found = TimerPhrase(kind: .pomodoro, isCertain: true, ranges: word.length > 0 ? [word] : [])
        var times = durations(in: text, looseSeconds: false)
        // "pomo 1h 10m" is work and rest, though "1h10m" is one length.
        if times.count == 1, !has(#"\b(?:work|focus|study|rest|breaks?|and|hours?|minutes?)\b"#, text) {
            let apart = durations(in: text, looseSeconds: false, joinsAcrossSpaces: false)
            if apart.count == 2 || apart.first.map({ $0.range.length < times[0].range.length }) == true { times = apart }
        }
        // "50/10", or "50 10", means minutes.
        if times.isEmpty, let m = regex(#"\b(\d{1,3})(?:\s*(?:/|-|–|and|by|,)\s*|\s+)(\d{1,3})\b"#).firstMatch(in: text, range: all(text)) {
            times = [1, 2].map { (m.range(at: $0), Int((text as NSString).substring(with: m.range(at: $0)))! * 60) }
        } else if times.count < 2 {
            // Bare numbers, alone or beside a full one: "pomodoro 50", "50/10 minutes".
            while times.count < 2, let r = first(#"(?<![\d:.])\d{1,3}(?![\d:.])"#, blank(times.map(\.range) + [word], in: text)) {
                times.append((r, Int((text as NSString).substring(with: r))! * 60))
                times.sort { $0.range.location < $1.range.location }
            }
        }
        times = times.filter { $0.seconds > 0 }
        // "rest 10 work 40" names each time before it; "40 work 10 rest" after it.
        let namedFirst = times.first.map { has(#"\b(?:work|focus|study|rest|break)\s*(?:of|for|is|:)?\s*$"#, (text as NSString).substring(to: $0.range.location)) } ?? false
        for (i, time) in times.prefix(2).enumerated() {
            let end = NSMaxRange(time.range), next = i + 1 < times.count ? times[i + 1].range.location : (text as NSString).length
            let after = (text as NSString).substring(with: NSRange(location: end, length: max(0, next - end)))
            let before = (text as NSString).substring(to: time.range.location)
            let workAfter = !namedFirst && has(#"^\s*(?:of\s+)?(?:work|focus|study)"#, after)
            let isRest = (!namedFirst && has(#"^\s*(?:of\s+)?(?:rest|break)"#, after)) || (!workAfter && has(#"(?:rest|break)\s*(?:of|for|is|:)?\s*$"#, before))
            let isWork = workAfter || has(#"(?:work|focus|study)\s*(?:of|for|is|:)?\s*$"#, before)
            let seconds = min(time.seconds, 10 * 3600)
            if isRest || (!isWork && found.seconds != nil) { found.rest = seconds } else { found.seconds = seconds }
            found.ranges.append(time.range)
        }
        let left = tidy(regex(#"\b(?:work|focus|study|rest|breaks?|sessions?|cycles?|timer|minutes?|mins?)\b|[/–-]"#)
            .stringByReplacingMatches(in: cut(found.ranges, from: text), range: all(cut(found.ranges, from: text)), withTemplate: " "))
        found.isCertain = left.isEmpty || (word.length > 0 && found.seconds != nil)
        return found
    }

    // MARK: Lengths of time

    private static let numbers: [String: Double] = [
        "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
        "eleven": 11, "twelve": 12, "fifteen": 15, "twenty": 20, "twenty five": 25, "thirty": 30, "forty": 40, "forty five": 45, "fifty": 50, "sixty": 60, "ninety": 90,
        "half a": 0.5, "half an": 0.5, "half": 0.5, "quarter": 0.25, "quarter of an": 0.25, "a quarter of an": 0.25, "three quarters of an": 0.75,
    ]

    private static let numberWords = numbers.keys.sorted { $0.count > $1.count }.map { $0.replacingOccurrences(of: " ", with: "[\\s-]+") }.joined(separator: "|")

    /// Every length in the text. Parts are joined when they get smaller, as in
    /// "1 hour 30 minutes", but not in "25 minutes and 5 minutes".
    static func durations(in text: String, looseSeconds: Bool, joinsAcrossSpaces: Bool = true) -> [(range: NSRange, seconds: Int)] {
        let ns = text as NSString
        var found: [(range: NSRange, seconds: Int)] = []
        for m in regex(#"(?<![\w:./])(?:(\d{1,2}):)?(\d{1,3}):([0-5]\d)(?![\w:])"#).matches(in: text, range: all(text)) {
            func n(_ i: Int) -> Int { m.range(at: i).location == NSNotFound ? 0 : Int(ns.substring(with: m.range(at: i))) ?? 0 }
            found.append((m.range, n(1) * 3600 + n(2) * 60 + n(3)))
        }
        let long = "hours?|hrs?|minutes?|mins?|seconds?|secs?"
        let piece = regex(#"(?:(?<![\w.:/])|(?<=\d[hms])|(?<=[a-z]/)|(?<=timer|tiemr|pomo|pom))(?:(\d+(?:\.\d+)?)\s*-?\s*("# + long + #"|h|m|s)|("# + numberWords + #")[\s-]+("# + long + #"))(?![a-z])(\s+and\s+a\s+(?:half|quarter)\b)?"#)
        var last: (end: Int, unit: Double)?
        for m in piece.matches(in: blank(found.map(\.range), in: text), range: all(text)) {
            func s(_ i: Int) -> String? { m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i)).lowercased() }
            let unitName = s(2) ?? s(4) ?? "m"
            let unit: Double = unitName.hasPrefix("h") ? 3600 : unitName.hasPrefix("m") ? 60 : 1
            let word = s(3)?.split { $0.isWhitespace || $0 == "-" }.joined(separator: " ")
            var amount = s(1).flatMap(Double.init) ?? word.flatMap { numbers[$0] } ?? 0
            if let extra = s(5) { amount += extra.hasSuffix("half") ? 0.5 : 0.25 }
            let seconds = Int(min(amount * unit, 1_000_000).rounded())
            if let l = last, unit < l.unit, let f = found.last,
               has(joinsAcrossSpaces ? #"^[\s,]*(?:and|&)?\s*$"# : "^$", ns.substring(with: NSRange(location: l.end, length: m.range.location - l.end))) {
                found[found.count - 1] = (NSUnionRange(f.range, m.range), f.seconds + seconds)
            } else { found.append((m.range, seconds)) }
            last = (NSMaxRange(m.range), unit)
            // The end of "1h30" or "2 minutes 30".
            if unit == 3600 || (unit == 60 && looseSeconds),
               let t = regex((joinsAcrossSpaces ? #"^\s*"# : "^") + #"([0-5]?\d)(?![\w:./]|\s*-?\s*(?:"# + long + #"|h|m|s)(?![a-z]))"#).firstMatch(in: ns.substring(from: last!.end), range: NSRange(location: 0, length: ns.length - last!.end)) {
                let digits = NSRange(location: last!.end + t.range(at: 1).location, length: t.range(at: 1).length), f = found[found.count - 1]
                found[found.count - 1] = (NSUnionRange(f.range, digits), f.seconds + Int(ns.substring(with: digits))! * Int(unit) / 60)
                last = nil
            }
        }
        return found.sorted { $0.range.location < $1.range.location }
    }

    // MARK: Words

    private static func regex(_ pattern: String) -> NSRegularExpression { PhraseScanner.regex(pattern) }
    private static func all(_ text: String) -> NSRange { NSRange(location: 0, length: (text as NSString).length) }
    private static func has(_ pattern: String, _ text: String) -> Bool { first(pattern, text) != nil }
    private static func first(_ pattern: String, _ text: String) -> NSRange? { regex(pattern).firstMatch(in: text, range: all(text))?.range }

    /// The text with some parts turned to spaces, so positions don't move.
    private static func blank(_ ranges: [NSRange], in text: String) -> String {
        let t = NSMutableString(string: text)
        for r in ranges { t.replaceCharacters(in: r, with: String(repeating: " ", count: r.length)) }
        return t as String
    }
    static func cut(_ ranges: [NSRange], from text: String) -> String { blank(ranges, in: text) }

    /// What's left once words such as "set a" and "for" are taken off both ends.
    static func tidy(_ text: String) -> String {
        let filler: Set<String> = ["set", "start", "begin", "run", "open", "create", "make", "add", "new", "a", "an", "the", "me", "my", "please", "for", "of", "to", "up",
                                   "called", "named", "with", "and", "in", "on", "now", "lasting", "long", "give", "can", "you", "from", "&", "-", "–", "—", ",", ":"]
        let ending: Set<String> = ["a", "an", "the", "my", "please", "for", "of", "to", "with", "and", "in", "on", "now", "lasting", "long", "&", "-", "–", "—", ",", ":"]
        let quotes = CharacterSet(charactersIn: "\"'“”‘’,.:;!? ")
        var words = text.split(whereSeparator: \.isWhitespace).map { String($0).trimmingCharacters(in: quotes) }.filter { !$0.isEmpty }
        if let i = words.firstIndex(where: { ["called", "named"].contains($0.lowercased()) }), i + 1 < words.count { return words[(i + 1)...].joined(separator: " ") }
        while let w = words.first, filler.contains(w.lowercased()) { words.removeFirst() }
        while let w = words.last, ending.contains(w.lowercased()) { words.removeLast() }
        return words.joined(separator: " ")
    }
}
