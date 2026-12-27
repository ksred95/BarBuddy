import Foundation

/// The user's units. Forecasts are always kept in °C, km/h and mm.
public struct WeatherUnits: Equatable, Sendable {
    public enum Wind: String, CaseIterable, Sendable { case mph, kmh, ms }
    public var fahrenheit: Bool, wind: Wind, inches: Bool
    public init(fahrenheit: Bool, wind: Wind, inches: Bool) { self.fahrenheit = fahrenheit; self.wind = wind; self.inches = inches }

    public func degrees(_ c: Double) -> Int { Int((fahrenheit ? c * 9 / 5 + 32 : c).rounded()) }
    public func temperature(_ c: Double) -> String { "\(degrees(c))°" }
    public func speed(_ kmh: Double) -> String {
        switch wind { case .mph: "\(Int((kmh / 1.609344).rounded())) mph"; case .kmh: "\(Int(kmh.rounded())) km/h"; case .ms: "\(Int((kmh / 3.6).rounded())) m/s" }
    }
    public func rain(_ mm: Double) -> String { length(inches ? mm / 25.4 : mm, inches ? "in" : "mm") }
    public func snow(_ cm: Double) -> String { length(inches ? cm / 2.54 : cm, inches ? "in" : "cm") }
    private func length(_ n: Double, _ unit: String) -> String {
        n <= 0 ? "0 \(unit)" : n < 0.05 ? "under 0.1 \(unit)" : n >= 10 ? "\(Int(n.rounded())) \(unit)" : String(format: "%.1f %@", n, unit)
    }
}

/// What the sky is doing, from the world's standard weather numbers.
public struct Sky: Equatable, Sendable {
    public var code: Int, isDay: Bool
    public init(_ code: Int, isDay: Bool = true) { self.code = code; self.isDay = isDay }

    public var name: String {
        switch code {
        case 0: isDay ? "Sunny" : "Clear"
        case 1: isDay ? "Mostly sunny" : "Mostly clear"
        case 2: "Partly cloudy"
        case 3: "Cloudy"
        case 45, 48: "Fog"
        case 51, 53, 55: "Drizzle"
        case 56, 57, 66, 67: "Freezing rain"
        case 61: "Light rain"
        case 63: "Rain"
        case 65: "Heavy rain"
        case 71: "Light snow"
        case 73, 77: "Snow"
        case 75: "Heavy snow"
        case 80, 81: "Showers"
        case 82: "Heavy showers"
        case 85, 86: "Snow showers"
        case 95: "Thunderstorms"
        case 96, 99: "Thunderstorms and hail"
        default: "Unsettled"
        }
    }
    public var symbol: String {
        switch code {
        case 0: isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 45, 48: "cloud.fog.fill"
        case 51, 53, 55: "cloud.drizzle.fill"
        case 56, 57, 66, 67: "cloud.sleet.fill"
        case 61, 63: "cloud.rain.fill"
        case 65, 82: "cloud.heavyrain.fill"
        case 71, 73, 75, 77, 85, 86: "cloud.snow.fill"
        case 80, 81: isDay ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill"
        case 95, 96, 99: "cloud.bolt.rain.fill"
        default: "cloud.fill"
        }
    }
}

public struct Forecast: Sendable {
    public struct Now: Sendable { public var time: Date, temperature: Double, feels: Double, humidity: Double, rain: Double, sky: Sky, pressure: Double?, wind: Double, windFrom: Double, gusts: Double? }
    public struct Hour: Sendable, Identifiable {
        public var time: Date, temperature: Double, chance: Double?, rain: Double, snow: Double, sky: Sky, wind: Double, humidity: Double?, uv: Double?
        public var id: Date { time }
    }
    public struct Day: Sendable, Identifiable {
        public var date: Date, sky: Sky, high: Double, low: Double, sunrise: Date?, sunset: Date?, uv: Double?, rain: Double, snow: Double, chance: Double?, wind: Double, gusts: Double?
        public var id: Date { date }
        /// Near the poles, the sun can stay up or down all day.
        public var daylight: TimeInterval? { sunrise.flatMap { rise in sunset.map { $0.timeIntervalSince(rise) } }.flatMap { $0 > 60 && $0 < 86340 ? $0 : nil } }
    }
    public var zone: TimeZone, now: Now, hours: [Hour], days: [Day]
    public var fetched = Date()

    /// What's asked of Open-Meteo.
    public static func query(_ places: [WeatherPlace]) -> [URLQueryItem] {
        func line(_ n: Double) -> String { String(format: "%.3f", n) }
        return [("latitude", places.map { line($0.latitude) }.joined(separator: ",")), ("longitude", places.map { line($0.longitude) }.joined(separator: ",")),
                ("current", "temperature_2m,apparent_temperature,relative_humidity_2m,is_day,precipitation,weather_code,pressure_msl,wind_speed_10m,wind_direction_10m,wind_gusts_10m"),
                ("hourly", "temperature_2m,precipitation_probability,precipitation,snowfall,weather_code,is_day,wind_speed_10m,relative_humidity_2m,uv_index"),
                ("daily", "weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,uv_index_max,precipitation_sum,snowfall_sum,precipitation_probability_max,wind_speed_10m_max,wind_gusts_10m_max"),
                ("timezone", "auto"), ("forecast_days", "10"), ("timeformat", "unixtime")].map { URLQueryItem(name: $0.0, value: $0.1) }
    }

    /// One place comes back by itself, and several as a list.
    public static func list(_ json: Data) -> [Forecast]? {
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .secondsSince1970
        if let many = try? decoder.decode([Reply].self, from: json) { return many.map(\.forecast) }
        return (try? decoder.decode(Reply.self, from: json)).map { [$0.forecast] }
    }

    private struct Reply: Decodable {
        struct Current: Decodable { var time: Date, temperature_2m: Double, apparent_temperature: Double?, relative_humidity_2m: Double?, is_day: Int?, precipitation: Double?, weather_code: Int?, pressure_msl: Double?, wind_speed_10m: Double?, wind_direction_10m: Double?, wind_gusts_10m: Double? }
        struct Hourly: Decodable { var time: [Date], temperature_2m: [Double?], precipitation_probability: [Double?]?, precipitation: [Double?], snowfall: [Double?]?, weather_code: [Int?], is_day: [Int?], wind_speed_10m: [Double?], relative_humidity_2m: [Double?]?, uv_index: [Double?]? }
        struct Daily: Decodable { var time: [Date], weather_code: [Int?], temperature_2m_max: [Double?], temperature_2m_min: [Double?], sunrise: [Date?], sunset: [Date?], uv_index_max: [Double?]?, precipitation_sum: [Double?], snowfall_sum: [Double?]?, precipitation_probability_max: [Double?]?, wind_speed_10m_max: [Double?], wind_gusts_10m_max: [Double?]? }
        var timezone: String?, utc_offset_seconds: Int?, current: Current, hourly: Hourly, daily: Daily

        var forecast: Forecast {
            func at<T>(_ list: [T?]?, _ i: Int) -> T? { list.flatMap { $0.indices.contains(i) ? $0[i] : nil } }
            let c = current, h = hourly, d = daily
            return Forecast(
                zone: timezone.flatMap(TimeZone.init(identifier:)) ?? TimeZone(secondsFromGMT: utc_offset_seconds ?? 0) ?? .current,
                now: Now(time: c.time, temperature: c.temperature_2m, feels: c.apparent_temperature ?? c.temperature_2m, humidity: c.relative_humidity_2m ?? 0, rain: c.precipitation ?? 0, sky: Sky(c.weather_code ?? 3, isDay: c.is_day != 0),
                         pressure: c.pressure_msl, wind: c.wind_speed_10m ?? 0, windFrom: c.wind_direction_10m ?? 0, gusts: c.wind_gusts_10m),
                hours: h.time.indices.compactMap { i in
                    at(h.temperature_2m, i).map { Hour(time: h.time[i], temperature: $0, chance: at(h.precipitation_probability, i), rain: at(h.precipitation, i) ?? 0, snow: at(h.snowfall, i) ?? 0, sky: Sky(at(h.weather_code, i) ?? 3, isDay: at(h.is_day, i) != 0),
                                                       wind: at(h.wind_speed_10m, i) ?? 0, humidity: at(h.relative_humidity_2m, i), uv: at(h.uv_index, i)) }
                },
                days: d.time.indices.compactMap { i in
                    guard let high = at(d.temperature_2m_max, i), let low = at(d.temperature_2m_min, i) else { return nil }
                    return Day(date: d.time[i], sky: Sky(at(d.weather_code, i) ?? 3), high: high, low: low, sunrise: at(d.sunrise, i), sunset: at(d.sunset, i), uv: at(d.uv_index_max, i), rain: at(d.precipitation_sum, i) ?? 0, snow: at(d.snowfall_sum, i) ?? 0,
                               chance: at(d.precipitation_probability_max, i), wind: at(d.wind_speed_10m_max, i) ?? 0, gusts: at(d.wind_gusts_10m_max, i))
                })
        }
    }

    // MARK: Times there, rather than here

    public func calendar() -> Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = zone; return c }
    public func clock(_ date: Date, _ locale: Locale = .current) -> String { date.formatted(style(locale).hour().minute()) }
    /// Short, as in "3 pm" or "15:00".
    public func hour(_ date: Date, _ locale: Locale = .current) -> String {
        let is12 = (DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale) ?? "").contains("a")
        return is12 ? date.formatted(style(locale).hour()) : clock(date, locale)
    }
    public func dayName(_ date: Date, now: Date = Date(), short: Bool = false, _ locale: Locale = .current) -> String {
        let c = calendar()
        if c.isDate(date, inSameDayAs: now) { return "Today" }
        if !short, let next = c.date(byAdding: .day, value: 1, to: now), c.isDate(date, inSameDayAs: next) { return "Tomorrow" }
        return date.formatted(style(locale).weekday(short ? .abbreviated : .wide))
    }
    private func style(_ locale: Locale) -> Date.FormatStyle { Date.FormatStyle(locale: locale, calendar: calendar(), timeZone: zone) }

    /// The next hours, beginning with this one.
    public func next(_ count: Int, from now: Date = Date()) -> [Hour] { Array(hours.drop { $0.time.addingTimeInterval(3600) <= now }.prefix(count)) }

    /// The days asked for. Empty if they're further ahead than the forecast goes.
    public func days(_ day: WeatherDay, now: Date = Date()) -> [Day] {
        let c = calendar(), left = days.filter { $0.date.addingTimeInterval(26 * 3600) > now && c.compare($0.date, to: now, toGranularity: .day) != .orderedAscending }
        switch day {
        case .now, .today, .tonight: return Array(left.prefix(1))
        case .tomorrow: return Array(left.dropFirst().prefix(1))
        case .week: return Array(left.prefix(7))
        case .weekday(let n): return Array(left.filter { c.component(.weekday, from: $0.date) == n }.prefix(1))
        case .date(let month, let n): return left.filter { c.component(.month, from: $0.date) == month && c.component(.day, from: $0.date) == n }
        case .weekend:
            guard let first = left.firstIndex(where: { [1, 7].contains(c.component(.weekday, from: $0.date)) }) else { return [] }
            return left[first...].prefix(2).filter { [1, 7].contains(c.component(.weekday, from: $0.date)) }
        }
    }
}

/// The answer to a request, ready to show.
public struct WeatherSummary: Equatable, Sendable {
    public struct Cell: Equatable, Sendable { public var label: String, sky: Sky?, value: String, note: String? }
    /// Which day it's about, such as "Tomorrow".
    public var when: String
    public var sky: Sky
    public var big: String, title: String, detail: String
    public var cells: [Cell]
}

public extension Forecast {
    static func from(_ degrees: Double) -> String {
        ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"][(Int((degrees / 45).rounded()) % 8 + 8) % 8]
    }
    static func uvWord(_ n: Double) -> String { switch n.rounded() { case ..<3: "Low"; case ..<6: "Moderate"; case ..<8: "High"; case ..<11: "Very high"; default: "Extreme" } }

    /// When it will next be wet, in the coming day.
    func rainNews(now: Date = Date(), _ locale: Locale = .current) -> String {
        func isWet(_ h: Hour) -> Bool { h.rain >= 0.1 && (h.chance ?? 100) >= 30 }
        let ahead = next(24, from: now)
        guard let start = ahead.firstIndex(where: isWet) else { return "No rain expected in the next 24 hours" }
        if start == 0 { return ahead.first { !isWet($0) }.map { "Rain now, easing around \(hour($0.time, locale))" } ?? "Rain for the next 24 hours" }
        return "Rain expected from \(hour(ahead[start].time, locale))"
    }

    func summary(_ focus: WeatherFocus, _ day: WeatherDay, _ units: WeatherUnits, now: Date = Date(), locale: Locale = .current) -> WeatherSummary? {
        let picked = days(day, now: now)
        guard let first = picked.first else { return nil }
        let isNow = day == .now, isMany = day == .week || picked.count > 1
        var when = isNow ? "Now" : day == .tonight ? "Tonight" : day == .week ? "This week" : day == .weekend ? "This weekend" : dayName(first.date, now: now, locale)
        let c = calendar()

        // The hours shown, and how many each box covers.
        var step = 3, shown: [Hour]
        switch day {
        case .now: shown = next(24, from: now)
        case .tonight:
            step = 2
            let evening = c.date(bySettingHour: 18, minute: 0, second: 0, of: first.date) ?? first.date
            shown = hours.filter { $0.time >= evening && $0.time < evening.addingTimeInterval(14 * 3600) }
        default: shown = hours.filter { c.isDate($0.time, inSameDayAs: first.date) }
        }
        let boxes = stride(from: 0, to: shown.count, by: step).map { Array(shown[$0..<min($0 + step, shown.count)]) }

        let high = picked.map(\.high).max()!, low = picked.map(\.low).min()!
        let coldest = shown.map(\.temperature).min() ?? low
        let rain = isMany ? picked.reduce(0) { $0 + $1.rain } : day == .tonight ? shown.reduce(0) { $0 + $1.rain } : first.rain
        let chance = (isMany || day != .tonight ? picked.compactMap(\.chance) : shown.compactMap(\.chance)).max()
        let chanceText = chance.map { "\(Int($0))% chance of rain" }
        let sky = isNow ? self.now.sky : day == .tonight ? (shown.isEmpty ? first.sky : shown[shown.count / 3].sky) : (isMany ? picked.max { $0.sky.code < $1.sky.code }!.sky : first.sky)
        let range = "High \(units.temperature(high)), low \(units.temperature(low))"
        var big = "", title = "", detail = ""

        switch focus {
        case .overview, .temperature:
            if isNow { big = units.temperature(self.now.temperature); title = focus == .overview ? sky.name : "Feels like \(units.temperature(self.now.feels))"; detail = focus == .overview ? "Feels like \(units.temperature(self.now.feels))  ·  \(range)" : "\(range)  ·  \(sky.name)" }
            else if day == .tonight { big = units.temperature(coldest); title = sky.name; detail = ["Lowest overnight", chanceText].compactMap { $0 }.joined(separator: "  ·  ") }
            else if isMany { big = "\(units.temperature(low)) to \(units.temperature(high))"; title = "Lowest and highest"; detail = "\(units.rain(rain)) of rain in all" }
            else { big = units.temperature(high); title = sky.name; detail = ["Low \(units.temperature(low))", chanceText].compactMap { $0 }.joined(separator: "  ·  ") }
        case .rain:
            big = units.rain(rain); title = chanceText ?? "Rain"
            // The day's total includes any that has already fallen.
            if isNow { when = "Today"; detail = rainNews(now: now, locale) }
            else if isMany { let wet = picked.filter { $0.rain >= 0.1 }; detail = wet.isEmpty ? "No rain expected" : "Wettest on \(dayName(wet.max { $0.rain < $1.rain }!.date, now: now, locale))" }
            else { let wet = shown.max { $0.rain < $1.rain }; detail = (wet?.rain ?? 0) >= 0.1 ? "Heaviest around \(hour(wet!.time, locale))" : "Little or no rain expected" }
        case .snow:
            let snow = isMany ? picked.reduce(0) { $0 + $1.snow } : day == .tonight ? shown.reduce(0) { $0 + $1.snow } : first.snow
            if isNow { when = "Today" }
            big = units.snow(snow); title = snow > 0 ? "Snow expected" : "No snow expected"; detail = range
        case .wind:
            if isNow { big = units.speed(self.now.wind); title = "From the \(Self.from(self.now.windFrom))"; detail = self.now.gusts.map { "Gusts of \(units.speed($0))" } ?? "" }
            else {
                let gusts = picked.compactMap(\.gusts).max()
                big = units.speed(day == .tonight ? shown.map(\.wind).max() ?? 0 : picked.map(\.wind).max()!); title = "Strongest wind"; detail = day == .tonight ? "" : gusts.map { "Gusts of \(units.speed($0))" } ?? ""
            }
        case .sunrise, .sunset:
            if isNow || day == .tonight || day == .week { when = "Today" }
            // Once it's over for today, tomorrow's is the useful one.
            var shownDay = first
            if isNow, let at = focus == .sunrise ? first.sunrise : first.sunset, at < now, let next = days(.tomorrow, now: now).first { shownDay = next; when = "Tomorrow" }
            let rise = shownDay.sunrise, set = shownDay.sunset
            if let light = shownDay.daylight, let rise, let set {
                big = clock(focus == .sunrise ? rise : set, locale); title = focus == .sunrise ? "Sunrise" : "Sunset"
                detail = (focus == .sunrise ? "Sunset \(clock(set, locale))" : "Sunrise \(clock(rise, locale))") + "  ·  \(Int(light) / 3600) hr \(Int(light) % 3600 / 60) min of daylight"
            } else { big = "None"; title = "The sun doesn't rise or set that day" }
        case .uv:
            let n = picked.compactMap(\.uv).max()
            if isNow { when = "Today" }
            big = n.map { "\(Int($0.rounded()))" } ?? "–"; title = n.map { "\(Self.uvWord($0)) UV" } ?? "Not known"; detail = (n ?? 0) >= 3 ? "Sun cream is a good idea" : "The day's highest"
        case .humidity:
            let list = shown.compactMap(\.humidity), average = list.isEmpty ? self.now.humidity : list.reduce(0, +) / Double(list.count)
            big = "\(Int((isNow ? self.now.humidity : average).rounded()))%"; title = isNow ? "Humidity" : "Average humidity"; detail = range
        }

        let cells: [WeatherSummary.Cell]
        if focus == .sunrise || focus == .sunset {
            cells = days(.week, now: now).map { d in
                let at = focus == .sunrise ? d.sunrise : d.sunset
                return .init(label: dayName(d.date, now: now, short: true, locale), sky: nil, value: d.daylight == nil ? "None" : at.map { clock($0, locale) } ?? "None", note: nil)
            }
        } else if isMany {
            cells = picked.map { d in
                let label = dayName(d.date, now: now, short: true, locale)
                switch focus {
                case .rain: return .init(label: label, sky: d.sky, value: units.rain(d.rain), note: d.chance.map { "\(Int($0))%" })
                case .snow: return .init(label: label, sky: d.sky, value: units.snow(d.snow), note: nil)
                case .wind: return .init(label: label, sky: d.sky, value: units.speed(d.wind), note: nil)
                case .uv: return .init(label: label, sky: d.sky, value: d.uv.map { "\(Int($0.rounded()))" } ?? "–", note: nil)
                default: return .init(label: label, sky: d.sky, value: units.temperature(d.high), note: units.temperature(d.low))
                }
            }
        } else {
            cells = boxes.enumerated().map { i, box in
                let h = box[0], label = isNow && i == 0 ? "Now" : hour(h.time, locale), likely = box.compactMap(\.chance).max().map { "\(Int($0))%" }
                // A box stands for a few hours, so it shows the wettest sky in them.
                let sky = focus == .rain ? box.max { $0.rain < $1.rain }!.sky : h.sky
                switch focus {
                case .rain: return .init(label: label, sky: sky, value: units.rain(box.reduce(0) { $0 + $1.rain }), note: likely)
                case .snow: return .init(label: label, sky: sky, value: units.snow(box.reduce(0) { $0 + $1.snow }), note: nil)
                case .wind: return .init(label: label, sky: sky, value: units.speed(h.wind), note: nil)
                case .uv: return .init(label: label, sky: sky, value: h.uv.map { "\(Int($0.rounded()))" } ?? "–", note: nil)
                case .humidity: return .init(label: label, sky: sky, value: h.humidity.map { "\(Int($0))%" } ?? "–", note: nil)
                default: return .init(label: label, sky: sky, value: units.temperature(isNow && i == 0 ? self.now.temperature : h.temperature), note: likely)
                }
            }
        }
        return WeatherSummary(when: when, sky: sky, big: big, title: title, detail: detail, cells: cells)
    }
}
