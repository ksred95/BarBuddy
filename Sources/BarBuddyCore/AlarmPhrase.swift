import Foundation

/// Alarms are timers that count down to a time of day: "set an alarm for 15:30", "timer until 3pm".
/// "Alarm for 10 mins" works like any other timer.
extension TimerPhrase {
    /// `isChosen` is for the Timer mode, where nothing has to say "timer".
    static func alarm(_ text: String, now: Date, calendar: Calendar, isChosen: Bool = false) -> TimerPhrase? {
        func find(_ pattern: String, _ t: String? = nil) -> NSTextCheckingResult? { let t = t ?? text; return PhraseScanner.regex(pattern).firstMatch(in: t, range: NSRange(location: 0, length: (t as NSString).length)) }
        let ns = text as NSString
        func part(_ m: NSTextCheckingResult, _ i: Int) -> String? { m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i)).lowercased() }

        // Another day is a reminder, and "alarm 10 minutes before" belongs to an event.
        guard find(#"\b(?:before|early|every|daily|weekly|weekdays?|weekends?|next|remind|(?:mon|tues?|wed(?:nes)?|thu(?:rs)?|fri|sat(?:ur)?|sun)(?:day)?s?)\b"#) == nil,
              find(#"^\s*(?:(?:i\s+)?(?:need|want|have)\s+to\s+|go\s+)?(?:buy|get|order|fix|return|find|borrow|charge|replace|clean|sell|email|call|ring|text|ask|read|watch|post|pay|book|test|check|turn|stop|cancel)\b"#) == nil else { return nil }
        let alarmWord = find(#"\balarms?\b(?!\s+(?:clock|system|company|code))|\bwake me(?:\s+up)?\b"#)?.range
        let word = alarmWord ?? find(#"\b(?:timers?|count\s?down)\b"#)?.range
        guard word != nil || isChosen else { return nil }

        // MARK: The time of day
        var used: [NSRange] = [], options: [Int] = [], minute = 0, isExact = false
        let isMorning = find(#"\b(?:in the |this )?morning\b"#), isLater = find(#"\b(?:in the |this )?(?:afternoon|evening)\b|\b(?:tonight|at night)\b"#), tomorrow = find(#"\b(?:tomorrow|tmrw|tmw)\b"#)
        func set(_ hour: Int, _ m: Int, half: String?) {
            minute = m
            if let half { options = [hour % 12 + (half == "p" ? 12 : 0)]; isExact = true }
            else if hour == 0 || hour > 12 { options = [hour % 24]; isExact = true }
            else if isMorning != nil { options = [hour % 12] }
            else if isLater != nil { options = [hour % 12 + 12] }
            else { options = [hour % 12, hour % 12 + 12] }
        }
        // A plain "timer 2:30" is still two and a half minutes, so it needs "until" or "at" to be a time.
        let lead = alarmWord != nil ? #"(?:(?:for|at|until|till|to)\s+)?"# : #"(?:at|until|till)\s+"#
        if let m = find(#"(?<![\w:.])(?:(?:for|at|until|till|to)\s+)?(1[0-2]|0?[1-9])(?:[:.]([0-5]\d))?\s*([ap])\.?m\b\.?"#) { set(Int(part(m, 1)!)!, part(m, 2).flatMap(Int.init) ?? 0, half: part(m, 3)); used.append(m.range) }
        else if let m = find(#"\b(?:(?:for|at|until|till)\s+)?(noon|midday|midnight)\b"#) { options = [part(m, 1) == "midnight" ? 0 : 12]; isExact = true; used.append(m.range) }
        else if let m = find(#"\b(?:(?:for|at|until|till)\s+)?(half past|quarter past|quarter to)\s+(1[0-2]|[1-9])\b"#) {
            let hour = Int(part(m, 2)!)!, kind = part(m, 1)!
            set(kind == "quarter to" ? (hour + 10) % 12 + 1 : hour, kind == "half past" ? 30 : kind == "quarter past" ? 15 : 45, half: nil); used.append(m.range)
        } else if let m = find(#"(?<![\w:.])"# + lead + #"([01]?\d|2[0-3])[:.]([0-5]\d)(?![\w:.])"#) {
            let hour = part(m, 1)!
            // "07:30" is written on a 24-hour clock, but "7:30" could be either.
            if hour.hasPrefix("0") { options = [Int(hour)!]; minute = Int(part(m, 2)!)!; isExact = true } else { set(Int(hour)!, Int(part(m, 2)!)!, half: nil) }
            used.append(m.range)
        } else if let m = find(#"(?<![\w:.])"# + lead + #"(2[0-3]|1\d|[1-9])(?:\s*o['’]?\s?clock\b)?(?=\s*[.!?]?\s*$|\s+(?:tomorrow|tmrw|tonight|in the|this|at night|called)\b)"#),
                  find(#"\bin\s+$"#, ns.substring(to: m.range.location)) == nil { set(Int(part(m, 1)!)!, 0, half: nil); used.append(m.range) }

        var seconds: Int?, target: Date?
        if options.isEmpty {
            guard let alarmWord else { return nil }
            // "Alarm for 10 mins", or "alarm in 10".
            if let length = durations(in: text, looseSeconds: true).first { seconds = length.seconds; used.append(length.range) }
            else if let m = find(#"\bin\s+(\d{1,3})\s*$"#) { seconds = Int(part(m, 1)!)! * 60; used.append(m.range) }
            guard seconds ?? 1 > 0, seconds != nil || find(#"^\s*(?:set|start|new|add|create)?\s*(?:an?\s+|the\s+|my\s+)?alarm\s*$"#) != nil else { return nil }
            _ = alarmWord
        } else {
            let today = calendar.startOfDay(for: now)
            let times = (tomorrow == nil ? [0, 1] : [1]).flatMap { day in options.compactMap { hour in calendar.date(byAdding: .day, value: day, to: today).flatMap { calendar.date(bySettingHour: hour, minute: minute, second: 0, of: $0) } } }.filter { $0 > now }.sorted()
            // "Tomorrow at 7" is the morning, and "tomorrow at 3" isn't the middle of the night.
            guard let first = tomorrow != nil && !isExact && times.count == 2 && (options.min()! < 5) ? times.last : times.first else { return nil }
            target = first; seconds = Int(first.timeIntervalSince(now).rounded(.up))
            used += [tomorrow, isMorning, isLater].compactMap { $0?.range }
            if let r = find(#"\btoday\b"#)?.range { used.append(r) }
        }

        let ranges = ([word].compactMap { $0 } + used), left = tidy(cut(ranges, from: text)).replacingOccurrences(of: #"^(?:at|until|till)\s+|\s+(?:at|until|till)$"#, with: "", options: .regularExpression)
        if !isChosen, !left.isEmpty, let word {
            // "Alarm engineer 3pm" is a visit. A name needs "set an alarm" before it, or "for" or "called" between.
            let before = tidy(ns.substring(to: word.location)), after = ns.substring(from: NSMaxRange(word))
            let isAsked = find(#"^\s*(?:(?:please|can you|could you)\s+)?(?:set|start|create|add|make|put|wake)\b"#) != nil
            guard isAsked || (alarmWord == nil ? true : before.isEmpty && find(#"^\s*(?:for|to|at|in|called|named|until|\d)"#, after) != nil), left.split(separator: " ").count <= 5 else { return nil }
        }
        var found = TimerPhrase(kind: .timer, seconds: seconds.map { min($0, TimeText.longest) }, name: left.isEmpty ? nil : Parser.titleCase(left), isCertain: true, ranges: ranges.sorted { $0.location < $1.location })
        found.target = target; found.isAlarm = alarmWord != nil || target != nil
        return found
    }
}
