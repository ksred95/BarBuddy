import Foundation

/// Somewhere with a clock.
public struct ClockSpot: Equatable, Sendable {
    public var name: String, zone: TimeZone
    public init(name: String, zone: TimeZone) { self.name = name; self.zone = zone }
}

/// Something the Mac can work out exactly by itself, so it's never left to the AI.
public enum QuickAnswer: Equatable, Sendable {
    /// Several when a country has several times.
    case times([ClockSpot])
    case difference(ClockSpot, ClockSpot)
    case countdown(String, Date)
    case today
    /// "5 miles" and "8.05 km".
    case units(String, String)

    public struct Line: Equatable, Sendable { public var value: String, title: String, detail: String }

    public func lines(now: Date = Date(), home: TimeZone = .current, locale: Locale = .current) -> [Line] {
        func clock(_ zone: TimeZone) -> String { var f = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale); f.timeZone = zone; return now.formatted(f) }
        func day(_ zone: TimeZone, _ date: Date) -> String { var f = Date.FormatStyle(locale: locale).weekday(.wide).day().month(.wide); f.timeZone = zone; return date.formatted(f) }
        switch self {
        case .times(let spots):
            return spots.map { spot in
                let gap = Self.gap(spot.zone, home, now)
                return Line(value: clock(spot.zone), title: spot.name, detail: day(spot.zone, now) + " · " + (gap == 0 ? "The same time as you" : Self.length(gap) + (gap > 0 ? " ahead of you" : " behind you")))
            }
        case .difference(let a, let b):
            let gap = Self.gap(a.zone, b.zone, now)
            return [Line(value: gap == 0 ? "No difference" : Self.length(gap), title: gap == 0 ? "\(a.name) and \(b.name)" : "\(a.name) is \(gap > 0 ? "ahead of" : "behind") \(b.name)",
                         detail: "\(clock(a.zone)) in \(a.name) · \(clock(b.zone)) in \(b.name)")]
        case .countdown(let name, let date):
            var calendar = Calendar(identifier: .gregorian); calendar.timeZone = home
            let n = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
            var f = Date.FormatStyle(locale: locale).weekday(.wide).day().month(.wide).year(); f.timeZone = home
            return [Line(value: n == 0 ? "Today" : n == 1 ? "1 day" : "\(n) days", title: "Until \(name)", detail: date.formatted(f))]
        case .today:
            var f = Date.FormatStyle(locale: locale).day().month(.wide).year(); f.timeZone = home
            var w = Date.FormatStyle(locale: locale).weekday(.wide); w.timeZone = home
            return [Line(value: now.formatted(w), title: now.formatted(f), detail: "Today")]
        case .units(let from, let to): return [Line(value: to, title: from, detail: "")]
        }
    }

    /// What Return copies.
    public func copy(now: Date = Date(), home: TimeZone = .current, locale: Locale = .current) -> String {
        let all = lines(now: now, home: home, locale: locale)
        if case .today = self { return all.map { "\($0.value) \($0.title)" }.joined() }
        return all.count == 1 ? all[0].value : all.map { "\($0.title): \($0.value)" }.joined(separator: "\n")
    }

    /// In minutes.
    static func gap(_ a: TimeZone, _ b: TimeZone, _ now: Date) -> Int { (a.secondsFromGMT(for: now) - b.secondsFromGMT(for: now)) / 60 }
    static func length(_ minutes: Int) -> String {
        let h = abs(minutes) / 60, m = abs(minutes) % 60
        return [h > 0 ? "\(h) hour\(h == 1 ? "" : "s")" : nil, m > 0 ? "\(m) minutes" : nil].compactMap { $0 }.joined(separator: " ")
    }
}

/// A request for something the Mac can work out, before any place in it has been found.
public enum QuickPhrase: Equatable, Sendable {
    case answer(QuickAnswer)
    /// The time somewhere. `isSure` is false when the words may not be a place, as in "time in lieu".
    case time(String, isSure: Bool)
    case difference(String, String?)

    /// The places to find.
    public var places: [String] {
        switch self {
        case .answer: []
        case .time(let place, _): [place]
        case .difference(let a, let b): [a] + (b.map { [$0] } ?? [])
        }
    }
    public var isSure: Bool { if case .time(_, let sure) = self { sure } else { true } }

    /// The answer, once each place is found.
    public func answer(_ found: [[ClockSpot]], home: TimeZone = .current) -> QuickAnswer? {
        switch self {
        case .answer(let answer): return answer
        case .time: return found.first.flatMap { $0.isEmpty ? nil : .times($0) }
        case .difference:
            guard let a = found.first?.first else { return nil }
            if found.count > 1 { return found[1].first.map { .difference(a, $0) } }
            return .difference(a, ClockSpot(name: "you", zone: home))
        }
    }

    public static func read(_ text: String, now: Date = Date(), calendar: Calendar = .current, locale: Locale = .current) -> QuickPhrase? {
        guard text.count < 100 else { return nil }
        let t = text.replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: CharacterSet(charactersIn: " \t\n?!."))
        let what = #"(?:(?:so\s+)?(?:what(?:'?s|\s+is)|tell me|show me|do you know)\s+)"#, end = #"(?:\s+(?:right now|now|currently|at the moment|today|please))*$"#
        if groups("^" + what + #"?(?:the\s+)?(?:(?:current|local|exact|right)\s+)?time"# + end, t) != nil, t.contains(" ") || t.lowercased() != "time" { return .answer(.times([here])) }
        if groups(#"^what time is it"# + end, t) != nil { return .answer(.times([here])) }
        if groups("^(?:" + what + #"(?:the\s+)?(?:date|day)(?:\s+(?:is it|today))?|what (?:day|date) is it|today'?s date)"# + end, t) != nil { return .answer(.today) }

        let place = #"\s+(?:over\s+)?(?:in|at)\s+(?:the\s+)?([^\d?]+?)"#
        if let g = groups(#"^what (?:time|day|date) is it"# + place + end, t) ?? groups("^" + what + #"(?:the\s+)?(?:(?:current|local|exact|right)\s+)?(?:time|date|day)"# + place + end, t) { return .time(g[0], isSure: true) }
        if let g = groups(#"^(?:the\s+)?(?:(?:current|local)\s+)?time(?:\s+(?:is it|now))?"# + place + end, t) { return .time(g[0], isSure: false) }
        // "Thailand time", but not "lunch time", so only places the Mac knows.
        if let g = groups("^" + what + #"?(?:the\s+)?([^\d?]+?)(?:'s)?\s+time(?:\s*zone)?"# + end, t), WorldClock.spots(g[0]) != nil { return .time(g[0], isSure: true) }
        if let g = groups(#"^(?:what(?:'?s|\s+is)\s+)?(?:the\s+)?(?:time|hours?)\s+(?:zone\s+)?difference\s+(?:between\s+)?(.+?)\s+(?:and|to|vs\.?|versus)\s+(.+)$"#, t) { return .difference(g[0], g[1]) }
        if let g = groups(#"^(?:what(?:'?s|\s+is)\s+)?(?:the\s+)?time\s+difference\s+(?:in|with|to|from|for)\s+(?:the\s+)?(.+)$"#, t) ?? groups(#"^how (?:many hours|far) (?:ahead|behind) (?:is|are)\s+(?:the\s+)?(.+)$"#, t) { return .difference(g[0], nil) }

        if let g = groups(#"^(?:how (?:many (?:days|sleeps)|long)(?:\s+(?:is it|are there|left))?|days|sleeps|countdown)\s+(?:un)?(?:till?|to)\s+(.+)$"#, t), let (name, date) = day(g[0], now, calendar, locale) { return .answer(.countdown(name, date)) }
        return units(t, locale).map { .answer($0) }
    }

    private static var here: ClockSpot { ClockSpot(name: "Your time", zone: .current) }

    // MARK: Days

    private static func day(_ typed: String, _ now: Date, _ calendar: Calendar, _ locale: Locale) -> (String, Date)? {
        let today = calendar.startOfDay(for: now), year = calendar.component(.year, from: now), key = WeatherPlace.fold(typed.replacingOccurrences(of: "'", with: ""))
        let known: [String: (String, Int, Int)] = ["christmas": ("Christmas Day", 12, 25), "christmas day": ("Christmas Day", 12, 25), "xmas": ("Christmas Day", 12, 25), "christmas eve": ("Christmas Eve", 12, 24), "boxing day": ("Boxing Day", 12, 26),
            "new year": ("New Year's Day", 1, 1), "the new year": ("New Year's Day", 1, 1), "new years": ("New Year's Day", 1, 1), "new years day": ("New Year's Day", 1, 1), "new years eve": ("New Year's Eve", 12, 31), "halloween": ("Halloween", 10, 31),
            "valentines": ("Valentine's Day", 2, 14), "valentines day": ("Valentine's Day", 2, 14), "bonfire night": ("Bonfire Night", 11, 5), "st patricks day": ("St Patrick's Day", 3, 17), "burns night": ("Burns Night", 1, 25)]
        func next(_ make: (Int) -> Date?) -> Date? { [year, year + 1].compactMap(make).first { $0 >= today } }
        if let (name, month, day) = known[key], let date = next({ calendar.date(from: DateComponents(year: $0, month: month, day: day)) }) { return (name, date) }
        if ["easter", "easter sunday"].contains(key), let date = next({ easter($0, calendar) }) { return ("Easter Sunday", date) }
        // Any other date. A time of day is a timer's job.
        guard typed.contains(where: \.isNumber) else { return nil }
        let entry = Parser.parse(typed, settings: ParserSettings(now: now, calendar: calendar))
        guard let start = entry.start, !entry.hasTime, entry.title.isEmpty, start >= today else { return nil }
        return (start.formatted(Date.FormatStyle(locale: locale).day().month(.wide)), start)
    }

    static func easter(_ y: Int, _ calendar: Calendar) -> Date? {
        let a = y % 19, b = y / 100, c = y % 100, d = b / 4, e = b % 4, f = (b + 8) / 25, g = (b - f + 1) / 3, h = (19 * a + b - d - g + 15) % 30
        let i = c / 4, k = c % 4, l = (32 + 2 * e + 2 * i - h - k) % 7, m = (a + 11 * h + 22 * l) / 451, n = h + l - 7 * m + 114
        return calendar.date(from: DateComponents(year: y, month: n / 31, day: n % 31 + 1))
    }

    // MARK: Units

    private static let units: [String: (Dimension, String)] = {
        var all: [String: (Dimension, String)] = [:]
        func add(_ names: String, _ unit: Dimension, _ shown: String) { for n in names.split(separator: ",") { all[String(n)] = (unit, shown) } }
        add("mm,millimetre,millimetres,millimeter,millimeters", UnitLength.millimeters, "mm"); add("cm,cms,centimetre,centimetres,centimeter,centimeters", UnitLength.centimeters, "cm")
        add("m,metre,metres,meter,meters", UnitLength.meters, "m"); add("km,kms,kilometre,kilometres,kilometer,kilometers", UnitLength.kilometers, "km")
        add("inch,inches", UnitLength.inches, "inches"); add("ft,foot,feet", UnitLength.feet, "feet"); add("yard,yards,yd,yds", UnitLength.yards, "yards"); add("mile,miles", UnitLength.miles, "miles")
        add("g,gram,grams", UnitMass.grams, "g"); add("kg,kgs,kilo,kilos,kilogram,kilograms", UnitMass.kilograms, "kg"); add("oz,ounce,ounces", UnitMass.ounces, "oz"); add("lb,lbs,pound,pounds", UnitMass.pounds, "lb"); add("st,stone,stones", UnitMass.stones, "stone")
        add("ml,millilitre,millilitres,milliliter,milliliters", UnitVolume.milliliters, "ml"); add("l,litre,litres,liter,liters", UnitVolume.liters, "litres"); add("pint,pints", UnitVolume.imperialPints, "pints"); add("gallon,gallons", UnitVolume.imperialGallons, "gallons")
        add("cup,cups", UnitVolume.cups, "US cups"); add("tbsp,tablespoon,tablespoons", UnitVolume(symbol: "tbsp", converter: UnitConverterLinear(coefficient: 0.015)), "tbsp"); add("tsp,teaspoon,teaspoons", UnitVolume(symbol: "tsp", converter: UnitConverterLinear(coefficient: 0.005)), "tsp")
        add("c,celsius,centigrade", UnitTemperature.celsius, "°C"); add("f,fahrenheit", UnitTemperature.fahrenheit, "°F")
        add("mph", UnitSpeed.milesPerHour, "mph"); add("kph,kmh,km/h", UnitSpeed.kilometersPerHour, "km/h")
        add("acre,acres", UnitArea.acres, "acres"); add("hectare,hectares", UnitArea.hectares, "hectares")
        return all
    }()

    private static func units(_ t: String, _ locale: Locale) -> QuickAnswer? {
        let unit = #"(?:°\s*|degrees?\s+)?([a-z/]+)"#
        guard let g = groups(#"^(?:convert\s+|what(?:'?s|\s+is)\s+)?(-?\d[\d,]*(?:\.\d+)?)\s*"# + unit + #"\s+(?:in|to|into|as)\s+"# + unit + "$", t),
              let amount = Double(g[0].replacingOccurrences(of: ",", with: "")), abs(amount) < 1e12, let (from, shown) = units[g[1].lowercased()], let (to, wanted) = units[g[2].lowercased()], type(of: from) == type(of: to), from != to else { return nil }
        let result = to.converter.value(fromBaseUnitValue: from.converter.baseUnitValue(fromValue: amount))
        func write(_ n: Double, _ unit: String) -> String {
            let digits = abs(n) >= 100 || unit.hasPrefix("°") ? 0...1 : abs(n) >= 0.1 ? 0...2 : 0...4
            return n.formatted(.number.precision(.fractionLength(digits)).locale(locale)) + (unit.hasPrefix("°") ? "" : " ") + unit
        }
        return .units(write(amount, shown), write(result, wanted))
    }

    static func groups(_ pattern: String, _ text: String) -> [String]? {
        guard let m = PhraseScanner.regex(pattern).firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) else { return nil }
        return (1..<max(1, m.numberOfRanges)).compactMap { m.range(at: $0).location == NSNotFound ? nil : (text as NSString).substring(with: m.range(at: $0)).trimmingCharacters(in: .whitespaces) }
    }
}

/// Finds the time in countries and big cities from the Mac's own lists, without the internet.
public enum WorldClock {
    /// Nil if the Mac doesn't know the place.
    public static func spots(_ typed: String) -> [ClockSpot]? {
        let key = WeatherPlace.fold(typed)
        guard !key.isEmpty else { return nil }
        if let id = short[key], let zone = TimeZone(identifier: id) { return [ClockSpot(name: key.count < 5 ? key.uppercased() : key.capitalized, zone: zone)] }
        if ["england", "scotland", "wales", "northern ireland"].contains(key) { return [ClockSpot(name: key.capitalized, zone: TimeZone(identifier: "Europe/London")!)] }
        if let id = cities[key], let zone = TimeZone(identifier: id) { return [ClockSpot(name: name(id), zone: zone)] }
        guard let code = Countries.code(key) else { return nil }
        if let several = wide[code] { return several.compactMap { id in TimeZone(identifier: id).map { ClockSpot(name: name(id), zone: $0) } } }
        return countries[code].flatMap(TimeZone.init(identifier:)).map { [ClockSpot(name: Countries.name(code) ?? typed, zone: $0)] }
    }

    private static func name(_ id: String) -> String { id.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? id }

    private static let short = ["gmt": "GMT", "utc": "GMT", "est": "America/New_York", "edt": "America/New_York", "eastern": "America/New_York", "pst": "America/Los_Angeles", "pdt": "America/Los_Angeles", "pacific": "America/Los_Angeles", "cst": "America/Chicago", "mst": "America/Denver", "cet": "Europe/Paris",
                                "nyc": "America/New_York", "new york city": "America/New_York", "la": "America/Los_Angeles", "bali": "Asia/Makassar", "hawaii": "Pacific/Honolulu"]
    /// Countries where one time won't do.
    private static let wide = ["US": ["America/New_York", "America/Chicago", "America/Denver", "America/Los_Angeles"], "CA": ["America/Toronto", "America/Winnipeg", "America/Edmonton", "America/Vancouver"], "AU": ["Australia/Sydney", "Australia/Adelaide", "Australia/Perth"],
                               "RU": ["Europe/Moscow", "Asia/Yekaterinburg", "Asia/Novosibirsk", "Asia/Vladivostok"], "BR": ["America/Sao_Paulo", "America/Manaus"], "MX": ["America/Mexico_City", "America/Cancun", "America/Tijuana"], "ID": ["Asia/Jakarta", "Asia/Makassar", "Asia/Jayapura"]]
    private static let cities: [String: String] = {
        var all: [String: String] = [:]
        for id in TimeZone.knownTimeZoneIdentifiers where id.contains("/") { all[WeatherPlace.fold(name(id))] = id }
        // Several countries share a time zone named after one city.
        return all.merging(["mumbai": "Asia/Kolkata", "delhi": "Asia/Kolkata", "new delhi": "Asia/Kolkata", "beijing": "Asia/Shanghai", "san francisco": "America/Los_Angeles", "washington dc": "America/New_York"]) { a, _ in a }
    }()
    /// The first zone listed for each country is its main one.
    private static let countries: [String: String] = {
        var all: [String: String] = [:]
        for line in ((try? String(contentsOfFile: "/usr/share/zoneinfo/zone.tab", encoding: .utf8)) ?? "").split(separator: "\n") where !line.hasPrefix("#") {
            let bits = line.split(separator: "\t").map(String.init)
            if bits.count > 2, all[bits[0]] == nil { all[bits[0]] = bits[2] }
        }
        return all.merging(["UA": "Europe/Kyiv", "ES": "Europe/Madrid", "PT": "Europe/Lisbon", "CN": "Asia/Shanghai", "NZ": "Pacific/Auckland", "CL": "America/Santiago", "AR": "America/Argentina/Buenos_Aires", "DE": "Europe/Berlin"]) { $1 }
    }()
}
