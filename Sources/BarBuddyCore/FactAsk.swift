import Foundation

/// A question about the world that's better looked up than remembered, and what to look for.
public struct FactAsk: Equatable, Sendable {
    /// Figures Wikidata holds exactly, so the AI never has to do the sums.
    public enum Want: String, Sendable, CaseIterable {
        case age, born, died, capital, population, currency, headOfGovernment, headOfState, height, author, spouse, founder, chief, start, end, inventor, artist

        /// Wikidata's own names for these, likeliest first.
        public var codes: [String] {
            switch self {
            case .age: ["P569", "P570", "P571"]
            case .born: ["P569"]
            case .died: ["P570", "P569"]
            case .capital: ["P36"]
            case .population: ["P1082"]
            case .currency: ["P38"]
            case .headOfGovernment: ["P6"]
            case .headOfState: ["P35"]
            case .height: ["P2044", "P2048"]
            case .author: ["P50"]
            case .spouse: ["P26"]
            case .founder: ["P112"]
            case .chief: ["P169"]
            case .start, .end: ["P580", "P582", "P585"]
            case .inventor: ["P61"]
            case .artist: ["P170"]
            }
        }
    }
    /// The words sent to Wikipedia.
    public var search: String
    public var want: Want?
    public init(search: String, want: Want? = nil) { self.search = search; self.want = want }

    /// `about` is the subject of the last answer, for "how tall is he?".
    public static func read(_ question: String, about: String? = nil) -> FactAsk? {
        var t = question.replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: CharacterSet(charactersIn: " \t\n?!."))
        guard t.count < 120, !t.contains("\n"), t.contains(" "), !Ask.namesWindow(t) else { return nil }
        if let about {
            let they = #"\b(?:he|she|him|they|them|it)\b"#, their = #"\b(?:his|her|their|its)\b"#
            if QuickPhrase.groups(their, t) != nil { t = swap(their, about + "'s", t) } else if QuickPhrase.groups(they, t) != nil { t = swap(they, about, t) }
        }
        // Anything personal stays on the Mac.
        guard QuickPhrase.groups(#"\b(?:i|i'?m|me|my|mine|we|us|our|you|your|this|these|he|she|him|his|her|they|their|it)\b"#, t.replacingOccurrences(of: #"\bUS\b"#, with: "USA", options: .regularExpression)) == nil else { return nil }

        let of = #"^(?:who|what)?(?:'?s|\s*(?:is|are|was))?\s*(?:the\s+)?(?:current\s+)?"#
        let patterns: [(String, Want)] = [
            (#"^how old (?:is|was|are)\s+(.+)$"#, .age), (#"^(?:what(?:'?s| is) )?(?:the )?age of\s+(.+)$"#, .age), (#"^(?:what(?:'?s| is) )?(.+?)(?:'s)?\s+age$"#, .age),
            (#"^when (?:was|is)\s+(.+?)(?:\s+born|'s birthday)$"#, .born), (#"^(?:what(?:'?s| is) )?(.+?)(?:'s)?\s+(?:birthday|date of birth|birth date)$"#, .born),
            (#"^when did\s+(.+?)\s+(?:die|pass away)$"#, .died), (#"^(?:is|did)\s+(.+?)\s+(?:dead|still alive|alive|die)$"#, .age),
            (of + #"capital(?: city)? of\s+(.+)$"#, .capital), (of + #"population (?:of|in)\s+(.+)$"#, .population), (#"^how many people (?:live|are)(?: there)? in\s+(.+)$"#, .population), (#"^(?:what(?:'?s| is) )?(.+?)(?:'s)?\s+population$"#, .population),
            (of + #"currency (?:of|in|for)\s+(.+)$"#, .currency), (#"^what currency (?:do they use |does |is used )?(?:in )?(.+?)(?: use)?$"#, .currency),
            (of + #"(?:prime minister|pm|chancellor) of\s+(.+)$"#, .headOfGovernment), (of + #"(?:president|king|queen|monarch|head of state) of\s+(.+)$"#, .headOfState),
            (#"^how (?:tall|high) (?:is|was)\s+(.+)$"#, .height), (of + #"height of\s+(.+)$"#, .height), (#"^(?:what(?:'?s| is) )?(.+?)(?:'s)?\s+height$"#, .height),
            (#"^who (?:wrote|is the author of|was the author of)\s+(.+)$"#, .author), (#"^(?:the )?author of\s+(.+)$"#, .author),
            (#"^who(?:'?s| is) (.+?)(?:'s (?:wife|husband|partner|spouse)| married to)$"#, .spouse), (#"^who is married to\s+(.+)$"#, .spouse),
            (#"^(?:when|what year|what date) (?:did|was)\s+(.+?)\s+(?:start|begin|break out|started|begun)$"#, .start), (#"^(?:when|what year|what date) (?:did|was)\s+(.+?)\s+(?:end|finish|stop|over|ended)$"#, .end),
            (#"^when (?:was|were|is)\s+(?:the\s+)?((?:battle|siege|treaty|great fire) of\s+.+|.+\bwar(?:\s+(?:\d|one|two|i|ii))?)$"#, .start),
            (#"^who (?:invented|discovered)\s+(.+)$"#, .inventor), (#"^(?:the )?inventor of\s+(.+)$"#, .inventor), (#"^who (?:painted|sculpted|drew)\s+(.+)$"#, .artist),
            (#"^who (?:founded|started)\s+(.+)$"#, .founder), (of + #"(?:ceo|chief executive|boss) of\s+(.+)$"#, .chief)]
        for (pattern, want) in patterns {
            guard let subject = QuickPhrase.groups(pattern, t)?.first.map({ swap(#"^the\s+"#, "", $0) }), !subject.isEmpty else { continue }
            // "UK" alone would find other things.
            return FactAsk(search: Countries.code(WeatherPlace.fold(subject)).flatMap(Countries.name) ?? subject, want: want)
        }

        // How-to, reasons, meanings and opinions are what the AI is good at.
        guard QuickPhrase.groups(#"\b(?:should|best|worst|better|mean|means|meaning|synonyms?|opposite|recipes?|ideas?|tips|jokes?|difference between|in (?:french|spanish|german|italian|welsh|latin)|safe|weather|news)\b"#, t) == nil else { return nil }
        guard QuickPhrase.groups(#"^how many \w+ (?:are )?(?:there )?in an?\b"#, t) == nil else { return nil }
        let isFact = #"^(?:who|when|where|which)(?:'?s)?\s|^how (?:tall|high|big|large|long|deep|far|heavy|fast|wide|many|much|hot|cold)\s|^what(?:'?s|\s+(?:is|are|was|were|year|country|city|language|team|type|kind|nationality|colour|happened))\s|^(?:is|was|are|were|did|does|has)\s+\w+\s+\w|^(?:the\s+)?(?:tallest|biggest|largest|smallest|longest|shortest|oldest|fastest|highest|deepest|richest|hottest|coldest|heaviest|distance|length|area|size|depth|speed|weight|director|inventor|cast|history|leader|owner|winner|location|official language|net worth)\b|\snet worth$"#
        guard QuickPhrase.groups(isFact, t) != nil else { return nil }
        let bare = swap(#"^(?:who|when|where|what|which|how)(?:'?s)?\s+(?:(?:is|are|was|were|did|does|do|has|have)\s+)?(?:the\s+)?|^(?:is|was|are|were|did|does|has)\s+"#, "", t)
        return bare.count > 1 ? FactAsk(search: bare) : nil
    }

    private static func swap(_ pattern: String, _ with: String, _ t: String) -> String {
        PhraseScanner.regex(pattern).stringByReplacingMatches(in: t, range: NSRange(location: 0, length: (t as NSString).length), withTemplate: NSRegularExpression.escapedTemplate(for: with)).trimmingCharacters(in: .whitespaces)
    }
}

/// One of Wikidata's answers.
public enum FactValue: Equatable, Sendable {
    /// `precision` is 11 for a day, 10 for a month and 9 for a year.
    case date(year: Int, month: Int, day: Int, precision: Int)
    case item(String)
    case amount(Double, unit: String?, year: Int?)

    /// Reads the current values of the properties wanted.
    public static func list(_ json: Data, _ codes: [String]) -> [String: [FactValue]] {
        let all = ((try? JSONSerialization.jsonObject(with: json)) as? [String: Any])?["claims"] as? [String: Any]
        return Dictionary(uniqueKeysWithValues: codes.map { ($0, list(all?[$0] as? [[String: Any]] ?? [])) })
    }
    private static func list(_ claims: [[String: Any]]) -> [FactValue] {
        func qualifier(_ c: [String: Any], _ code: String) -> [String: Any]? { ((c["qualifiers"] as? [String: Any])?[code] as? [[String: Any]])?.first }
        let good = claims.filter { $0["rank"] as? String != "deprecated" }, best = good.filter { $0["rank"] as? String == "preferred" }
        // Past prime ministers and marriages have an end date.
        let chosen = (best.isEmpty ? good : best).filter { qualifier($0, "P582") == nil }
        let read: [FactValue] = chosen.compactMap { c in
            guard let value = ((c["mainsnak"] as? [String: Any])?["datavalue"] as? [String: Any])?["value"] as? [String: Any] else { return nil }
            if let id = value["id"] as? String { return .item(id) }
            if let time = value["time"] as? String, let d = date(time, value["precision"] as? Int ?? 9) { return d }
            if let text = value["amount"] as? String, let n = Double(text) {
                let when = ((qualifier(c, "P585")?["datavalue"] as? [String: Any])?["value"] as? [String: Any])?["time"] as? String
                let year: Int? = when.flatMap { if case .date(let y, _, _, _)? = date($0, 9) { y } else { nil } }
                return .amount(n, unit: (value["unit"] as? String)?.split(separator: "/").last.map(String.init), year: year)
            }
            return nil
        }
        func year(_ v: FactValue) -> Int { if case .amount(_, _, let y) = v { y ?? 0 } else { 0 } }
        return read.enumerated().sorted { (year($0.element), -$0.offset) > (year($1.element), -$1.offset) }.map(\.element)
    }
    private static func date(_ t: String, _ precision: Int) -> FactValue? {
        guard t.hasPrefix("+") else { return nil }
        let bits = t.dropFirst().prefix { $0 != "T" }.split(separator: "-").compactMap { Int($0) }
        return bits.count == 3 && precision >= 9 ? .date(year: bits[0], month: bits[1], day: bits[2], precision: precision) : nil
    }

    var shown: String? {
        guard case .date(let y, let m, let d, let p) = self else { return nil }
        let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
        guard p >= 10, (1...12).contains(m) else { return "\(y)" }
        return p >= 11 ? "\(d) \(months[m - 1]) \(y)" : "\(months[m - 1]) \(y)"
    }
    /// Whole years from one date to another, and whether that's exact.
    static func years(_ a: FactValue, to b: FactValue) -> (Int, Bool)? {
        guard case .date(let y, let m, let d, let p) = a, case .date(let y2, let m2, let d2, let p2) = b else { return nil }
        let exact = p >= 11 && p2 >= 11
        return (y2 - y - (exact && (m2, d2) < (m, d) ? 1 : 0), exact)
    }
}

/// The answer itself, shown large, and a line of context for underneath.
public struct FactAnswer: Equatable, Sendable {
    public var short: String, context: String
    public init(_ short: String, _ context: String) {
        self.short = short.trimmingCharacters(in: CharacterSet(charactersIn: " \n."))
        // Saying the same thing twice helps nobody.
        self.context = WeatherPlace.fold(context) == WeatherPlace.fold(short) ? "" : context.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public extension FactAsk.Want {
    /// The answer, or nil if there's too little to go on. `names` are the labels of any items.
    func answer(_ title: String, _ found: [String: [FactValue]], names: [String: String], today: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> FactAnswer? {
        let c = calendar.dateComponents([.year, .month, .day], from: today), now = FactValue.date(year: c.year!, month: c.month!, day: c.day!, precision: 11), gb = Locale(identifier: "en_GB")
        func first(_ code: String) -> FactValue? { found[code]?.first }
        func items(_ code: String) -> String? {
            let all = (found[code] ?? []).compactMap { v -> String? in if case .item(let id) = v { names[id] } else { nil } }
            return all.isEmpty ? nil : all.prefix(4).formatted(.list(type: .and).locale(gb))
        }
        func on(_ v: FactValue) -> String { if case .date(_, _, _, 11) = v { "on \(v.shown!)" } else { "in \(v.shown ?? "")" } }
        func number(_ n: Double, _ digits: Int) -> String { n.formatted(.number.precision(.fractionLength(0...digits)).locale(gb)) }
        let isThe = QuickPhrase.groups(#"^(?:United|Netherlands|Philippines|Czech Republic|Bahamas|Maldives|.*\b(?:Tower|Bridge|Shard|Islands|Emirates)$)"#, title) != nil
        let the = isThe ? "the " + title : title, The = isThe ? "The " + title : title
        switch self {
        case .age, .died, .born:
            if let born = first("P569") {
                if let died = first("P570"), let (n, exact) = FactValue.years(born, to: died) {
                    if self == .died { return FactAnswer(died.shown ?? "", "\(title) died aged \(exact ? "" : "about ")\(n), and was born \(on(born)).") }
                    return FactAnswer("Died aged \(exact ? "" : "about ")\(n)", "\(title) was born \(on(born)) and died \(on(died)).")
                }
                if self == .born { return FactAnswer(born.shown ?? "", "The day \(title) was born.") }
                guard self == .age, let (n, exact) = FactValue.years(born, to: now), (0...120).contains(n) else { return nil }
                return FactAnswer("\(exact ? "" : "About ")\(n) years old", "\(title) was born \(on(born)).")
            }
            guard self == .age, let made = first("P571"), let (n, exact) = FactValue.years(made, to: now), n >= 0 else { return nil }
            return FactAnswer("\(exact ? "" : "About ")\(n) years old", "\(The) dates from \(made.shown ?? "").")
        case .capital: return items("P36").map { FactAnswer($0, "The capital of \(the).") }
        case .currency: return items("P38").map { FactAnswer($0.prefix(1).uppercased() + $0.dropFirst(), "The currency of \(the).") }
        case .headOfGovernment: return items("P6").map { FactAnswer($0, "The current head of government of \(the).") }
        case .headOfState: return items("P35").map { FactAnswer($0, "The current head of state of \(the).") }
        case .author: return items("P50").map { FactAnswer($0, "The author of \(title).") }
        case .spouse: return items("P26").map { FactAnswer($0, "Married to \(title).") }
        case .founder: return items("P112").map { FactAnswer($0, "Founded \(the).") }
        case .chief: return items("P169").map { FactAnswer($0, "The chief executive of \(the).") }
        // With several rival claims, the page explains it better.
        case .inventor: return (found["P61"]?.count ?? 0) > 2 ? nil : items("P61").map { FactAnswer($0, "Credited with the invention or discovery.") }
        case .artist: return items("P170").map { FactAnswer($0, "The artist behind \(title).") }
        case .start, .end:
            guard let began = first("P580")?.shown, let ended = first("P582")?.shown else { return first("P585").flatMap { v in v.shown.map { FactAnswer($0, "The date of \(title).") } } }
            return self == .start ? FactAnswer(began, "\(title) ended \(on(first("P582")!)).") : FactAnswer(ended, "\(title) started \(on(first("P580")!)).")
        case .population:
            guard case .amount(let n, _, let year)? = first("P1082") else { return nil }
            return FactAnswer("\(number(n, 0)) people", "The population of \(the)" + (year.map { " in \($0)." } ?? "."))
        case .height:
            guard case .amount(let n, let unit?, _)? = first("P2044") ?? first("P2048"), let scale = ["Q11573": 1, "Q174728": 0.01, "Q3710": 0.3048, "Q218593": 0.0254, "Q828224": 1000][unit] else { return nil }
            let m = n * scale, inches = Int((m / 0.0254).rounded())
            if m < 3 { return FactAnswer("\(number(m, 2)) metres", "\(title) is \(inches / 12) feet \(inches % 12) inches tall.") }
            return FactAnswer("\(number(m, 2)) metres", "\(The) is \(number(m / 0.3048, 0)) feet high.")
        }
    }
}
