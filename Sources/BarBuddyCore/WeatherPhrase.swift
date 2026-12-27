import Foundation

/// What about the weather is being asked for.
public enum WeatherFocus: String, Codable, Sendable, CaseIterable { case overview, temperature, rain, snow, wind, sunrise, sunset, uv, humidity }

public enum WeatherDay: Equatable, Sendable {
    case now, today, tonight, tomorrow, weekend, week
    /// 1 = Sunday ... 7 = Saturday.
    case weekday(Int)
    case date(month: Int, day: Int)
}

/// A request such as "milton keynes uk weather" or "will it rain in New York tomorrow?".
public struct WeatherPhrase: Equatable, Sendable {
    /// The place as typed, or blank for the favourites.
    public var place: String
    public var focus: WeatherFocus
    public var day: WeatherDay
    /// False when it's only about the weather if the other words turn out to be a place, as in "New York rain" and "rain coat".
    public var isSure: Bool

    public init(place: String = "", focus: WeatherFocus = .overview, day: WeatherDay = .now, isSure: Bool = true) {
        self.place = place; self.focus = focus; self.day = day; self.isSure = isSure
    }

    // How plainly each word is about the weather.
    private static let strong: [String: WeatherFocus] = [
        "weather": .overview, "forecast": .overview, "forecasts": .overview, "temperature": .temperature, "temperatures": .temperature,
        "rainfall": .rain, "precipitation": .rain, "humidity": .humidity, "snowfall": .snow, "windspeed": .wind]
    private static let weak: [String: WeatherFocus] = [
        "rain": .rain, "raining": .rain, "showers": .rain, "snow": .snow, "snowing": .snow, "wind": .wind, "winds": .wind, "temp": .temperature, "temps": .temperature,
        "sunrise": .sunrise, "sunset": .sunset, "uv": .uv]
    private static let inQuestions: [String: WeatherFocus] = [
        "hot": .temperature, "cold": .temperature, "warm": .temperature, "chilly": .temperature, "freezing": .temperature, "coat": .temperature, "jacket": .temperature,
        "wet": .rain, "dry": .rain, "rainy": .rain, "umbrella": .rain, "windy": .wind, "snowy": .snow, "humid": .humidity, "sunny": .overview, "cloudy": .overview, "stormy": .overview, "nice": .overview]
    /// These say weather only after a place, as in "bedford heat", or before "in". "Heat pump" and "hot bath" aren't about it.
    private static let loose: [String: WeatherFocus] = [
        "heat": .temperature, "heatwave": .temperature, "warmth": .temperature, "hot": .temperature, "cold": .temperature, "warm": .temperature, "chilly": .temperature, "freezing": .temperature, "cool": .temperature, "mild": .temperature,
        "frost": .temperature, "frosty": .temperature, "icy": .temperature, "degrees": .temperature,
        "sunshine": .overview, "sunny": .overview, "sunlight": .overview, "cloud": .overview, "clouds": .overview, "cloudy": .overview, "overcast": .overview, "fog": .overview, "foggy": .overview, "mist": .overview, "misty": .overview, "haze": .overview,
        "storm": .overview, "storms": .overview, "stormy": .overview, "thunder": .overview, "lightning": .overview, "thunderstorm": .overview, "thunderstorms": .overview, "climate": .overview,
        "drizzle": .rain, "rainy": .rain, "wet": .rain, "dry": .rain, "downpour": .rain, "hail": .rain, "snowy": .snow, "sleet": .snow, "blizzard": .snow, "windy": .wind, "breeze": .wind, "breezy": .wind, "gale": .wind, "gales": .wind, "humid": .humidity, "muggy": .humidity]
    private static let questions: Set<String> = ["what", "whats", "how", "hows", "will", "is", "do", "does", "should", "when", "whens", "show", "tell"]
    private static let fillers: Set<String> = questions.union(["the", "it", "its", "going", "gonna", "to", "be", "like", "there", "me", "my", "please", "current", "currently", "right", "i", "need", "bring", "take", "wear", "a", "an", "any",
        "much", "many", "chance", "time", "report", "update", "details", "overview", "hourly", "daily", "here", "outside", "level", "levels", "speed", "index", "numbers", "amount", "degrees", "get", "expected", "check", "are", "at", "on", "of", "and", "this", "next", "check"])
    private static let joins: Set<String> = ["in", "for", "at", "near", "around", "of"]
    /// These mean it's something to do, whatever else it says.
    private static let errands: Set<String> = ["remind", "reminder", "due", "every", "meeting", "call", "email", "buy", "book", "with", "text", "message", "pay", "finish", "cancel", "watch", "pack", "order", "send", "collect", "write", "fix", "clean", "why", "explain", "translate", "poem", "story", "turn", "switch", "put", "catch", "cure"]
    private static let weekdays = ["sunday": 1, "sun": 1, "monday": 2, "mon": 2, "tuesday": 3, "tue": 3, "tues": 3, "wednesday": 4, "wed": 4, "thursday": 5, "thu": 5, "thurs": 5, "friday": 6, "fri": 6, "saturday": 7, "sat": 7]
    private static let days: [String: WeatherDay] = ["now": .now, "today": .today, "todays": .today, "morning": .today, "afternoon": .today, "tonight": .tonight, "tonights": .tonight, "evening": .tonight, "night": .tonight,
        "tomorrow": .tomorrow, "tomorrows": .tomorrow, "tmrw": .tomorrow, "weekend": .weekend, "week": .week, "weekly": .week, "days": .week, "day": .week]

    /// `always` is for the Weather mode, where a place by itself is enough.
    public static func read(_ text: String, always: Bool = false) -> WeatherPhrase? {
        guard text.count < 120 else { return nil }
        var t = text.replacingOccurrences(of: "’", with: "'")
        for (pattern, word) in [(#"\bsun\s*(?:set|goes? down|go down)s?\b|\b(?:get|gets|getting) dark\b"#, "sunset"), (#"\bsun\s*(?:rise|comes? up)s?\b|\b(?:get|gets|getting) light\b"#, "sunrise"),
                                (#"\bu\.v\.?(?=\s|$)"#, "uv"), (#"\bwind speeds?\b"#, "windspeed"), (#"\bfeels? like\b|\bheat index\b"#, "temp"), (#"^(?:the )?sun(?= in\b)"#, "sunshine"), (#"\b(?:next )?(?:[3-9]|10|14|three|five|seven|ten)[ -]days?\b"#, "week")] {
            t = t.replacingOccurrences(of: pattern, with: word, options: [.regularExpression, .caseInsensitive])
        }
        t = markDate(t).replacingOccurrences(of: ",", with: " , ")
        let shown = t.split { $0.isWhitespace || "?!;:".contains($0) }.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".\"“”()")) }.filter { !$0.isEmpty }
        let words = shown.map { $0.lowercased().replacingOccurrences(of: "'", with: "") }
        guard let first = words.first else { return nil }

        let isQuestion = questions.contains(first)
        if !always {
            guard errands.isDisjoint(with: words) else { return nil }
            // General questions, such as "how does rain form" and "what is humidity", are for the AI.
            if words.count > 1, first == "how", ["do", "does", "did", "to"].contains(words[1]) { return nil }
            if ["what is", "whats", "what does", "what causes"].contains(words.dropLast().joined(separator: " ")), let last = words.last, last != "weather" { return nil }
        }
        func meaning(_ w: String) -> WeatherFocus? { strong[w] ?? weak[w] ?? (isQuestion ? inQuestions[w] : nil) }
        func when(_ w: String) -> WeatherDay? {
            if w.hasPrefix("date_") { let n = w.split(separator: "_").compactMap { Int($0) }; return n.count == 2 ? .date(month: n[0], day: n[1]) : nil }
            return days[w] ?? weekdays[w].map(WeatherDay.weekday)
        }

        var found: [String] = [], day: WeatherDay?, i = 0, j = words.count, isJoined = false
        while i < j {
            let w = words[i]
            if let d = when(w) { day = day ?? d; i += 1; continue }
            if meaning(w) != nil { found.append(w); i += 1; continue }
            if loose[w] != nil, w != "degrees", isQuestion || always || i + 1 < j && ["in", "near", "around"].contains(words[i + 1]) { found.append(w); i += 1; continue }
            if joins.contains(w), !found.isEmpty || isQuestion || always {
                i += 1
                // "in Leeds" starts the place, but "for tomorrow in Leeds" and "at the weekend" don't yet.
                if i < j, when(words[i]) == nil, !(joins.contains(words[i]) || ["the", "this", "next", "my"].contains(words[i])) { isJoined = true; break }
                if i < j, words[i] == "the", i + 1 < j, when(words[i + 1]) == nil { isJoined = true; i += 1; break }
                continue
            }
            guard fillers.contains(w) || w == "," else { break }
            i += 1
        }
        let front = i, frontFound = found, frontDay = day
        while j > i {
            let w = words[j - 1]
            if let d = when(w) { day = day ?? d } else if meaning(w) != nil || loose[w] != nil && (!isQuestion || w != "degrees") { found.append(w) } else if !fillers.contains(w), !joins.contains(w), w != "," { break }
            j -= 1
        }
        // "Snow Hill weather" is about a place called Snow Hill.
        if front > 0, front < j, !isJoined, !isQuestion, found.count > frontFound.count, !frontFound.isEmpty || frontDay != nil, frontFound.allSatisfy({ strong[$0] == nil }), found.contains(where: { strong[$0] != nil }) {
            i = 0; found.removeFirst(frontFound.count); if day == frontDay { day = nil }
        }
        guard always || !found.isEmpty else { return nil }
        // "Cold" and "heat tomorrow" could be about anything.
        let isLoose = !found.contains { strong[$0] != nil || weak[$0] != nil || (isQuestion && inQuestions[$0] != nil) }
        if !always, isLoose, i >= j, !isQuestion { return nil }

        let place = i < j ? shown[i..<j].joined(separator: " ").replacingOccurrences(of: " ,", with: ",") : "", inside = Array(words[i..<max(i, j)])
        if !always {
            guard inside.count <= 7, !inside.contains(where: { strong[$0] != nil }) else { return nil }
            // A time or a number makes it a plan, apart from an American postcode.
            guard !words.contains(where: { w in w.contains(where: \.isNumber) && when(w) == nil && !(w.count == 5 && w.allSatisfy(\.isNumber)) && !isPostcode(inside) }) else { return nil }
        }
        // The most particular word wins: "rain forecast" is about rain.
        let focus = found.compactMap { meaning($0) ?? loose[$0] }.first { $0 != .overview } ?? .overview
        return WeatherPhrase(place: place, focus: focus, day: day ?? .now, isSure: always || place.isEmpty || (isJoined && !isLoose) || found.contains { strong[$0] != nil })
    }

    /// Turns "30 December" or "Jan 2nd" into one word, so it's read like "tomorrow".
    private static func markDate(_ t: String) -> String {
        let month = "(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)(?:uary|ruary|ch|il|e|y|ust|t|tember|ober|ember)?", day = #"(\d{1,2})(?:st|nd|rd|th)?"#
        for (pattern, dayFirst) in [(#"\b(?:the )?"# + day + " (?:of )?" + month + #"\b"#, true), (#"\b"# + month + " (?:the )?" + day + #"\b"#, false)] {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive), let m = regex.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) else { continue }
            let ns = t as NSString, a = ns.substring(with: m.range(at: 1)), b = ns.substring(with: m.range(at: 2))
            let names = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
            guard let d = Int(dayFirst ? a : b), (1...31).contains(d), let i = names.firstIndex(of: (dayFirst ? b : a).lowercased()) else { continue }
            return ns.replacingCharacters(in: m.range, with: "date_\(i + 1)_\(d)")
        }
        return t
    }

    private static func isPostcode(_ words: [String]) -> Bool {
        words.joined(separator: " ").range(of: #"^[a-z]{1,2}\d[a-z\d]?(?: ?\d[a-z]{2})?$"#, options: .regularExpression) != nil
    }
}
