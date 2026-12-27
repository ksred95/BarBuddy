import Foundation
import Testing
@testable import BarBuddyCore

struct WeatherTests {
    private func short(_ text: String, _ always: Bool = false) -> String? {
        WeatherPhrase.read(text, always: always).map { p in "\(p.place)|\(p.focus.rawValue)" + (p.day == .now ? "" : "|\(p.day)") + (p.isSure ? "" : "|?") }
    }

    @Test(arguments: [
        ("bedford weather", "bedford|overview"), ("bedford heat", "bedford|temperature|?"), ("Bedford sunshine", "Bedford|overview|?"), ("bedford hot", "bedford|temperature|?"), ("bedford cold tomorrow", "bedford|temperature|tomorrow|?"), ("leeds fog", "leeds|overview|?"), ("oslo windy", "oslo|wind|?"), ("bedford feels like", "bedford|temperature|?"), ("bedford degrees", "bedford|temperature|?"),
        ("heat in bedford", "bedford|temperature|?"), ("sun in bedford", "bedford|overview|?"), ("sunshine in Bedford today", "Bedford|overview|today|?"), ("storms in Cardiff", "Cardiff|overview|?"), ("how sunny is bedford", "bedford|overview|?"), ("what's the heat like in bedford", "bedford|temperature|?"), ("what does it feel like in Leeds", "Leeds|temperature"), ("is it foggy", "|overview"), ("is it foggy in Leeds", "Leeds|overview|?"), ("bedford climate", "bedford|overview|?"), ("milton keynes uk weather", "milton keynes uk|overview"), ("New York rain", "New York|rain|?"), ("weather", "|overview"), ("Weather", "|overview"), ("forecast", "|overview"),
        ("weather in Paris, Texas", "Paris, Texas|overview"), ("weather bedford", "bedford|overview"), ("rain in New York", "New York|rain"), ("will it rain in New York tomorrow?", "New York|rain|tomorrow"),
        ("what's the weather like in Leeds", "Leeds|overview"), ("what’s the weather like in Leeds this weekend?", "Leeds|overview|weekend"), ("how hot is it in Dubai", "Dubai|temperature"), ("is it raining in Leeds", "Leeds|rain"),
        ("sunset bedford", "bedford|sunset|?"), ("bedford sunset tomorrow", "bedford|sunset|tomorrow|?"), ("when does the sun set in Oslo", "Oslo|sunset"), ("what time is sunrise in Bath", "Bath|sunrise"), ("what time does it get dark in Oslo", "Oslo|sunset"),
        ("weather for tomorrow in leeds", "leeds|overview|tomorrow"), ("leeds weather at the weekend", "leeds|overview|weekend"), ("leeds 7 day forecast", "leeds|overview|week"), ("london weather friday", "london|overview|weekday(6)"),
        ("rain tomorrow", "|rain|tomorrow"), ("do I need an umbrella?", "|rain"), ("do I need a coat in Leeds tomorrow", "Leeds|temperature|tomorrow"), ("will it snow", "|snow"), ("weather today", "|overview|today"),
        ("hot springs weather", "hot springs|overview"), ("snow hill weather", "snow hill|overview"), ("weather hot springs", "hot springs|overview"), ("isle of wight weather", "isle of wight|overview"), ("weather on the isle of wight", "isle of wight|overview"),
        ("rain forecast london", "london|rain"), ("london wind speed", "london|wind"), ("UV index in Madrid", "Madrid|uv"), ("humidity singapore", "singapore|humidity"), ("is bedford going to be wet tomorrow", "bedford|rain|tomorrow|?"),
        ("how much rain will there be in New York tomorrow", "New York|rain|tomorrow"), ("10001 weather", "10001|overview"), ("MK40 weather", "MK40|overview"), ("temperature in the hague", "hague|temperature"), ("Nice weather", "Nice|overview"), ("Reading weather", "Reading|overview"),
        ("weather Tokyo tonight", "Tokyo|overview|tonight"), ("weather this week london", "london|overview|week"), ("precipitation st ives cornwall", "st ives cornwall|rain"), ("sunrise", "|sunrise"),
        ("Bedford rain tomorrow", "Bedford|rain|tomorrow|?"), ("bedford weather 30 december", "bedford|overview|date(month: 12, day: 30)"), ("rain in Leeds on Jan 2nd", "Leeds|rain|date(month: 1, day: 2)"), ("weather on the 3rd of January in Oslo", "Oslo|overview|date(month: 1, day: 3)"),
    ])
    func reads(_ typed: String, _ expected: String) { #expect(short(typed) == expected, "\(typed)") }

    @Test(arguments: ["", "heat", "cold", "fog", "heat pump", "hot bath", "warm bath", "cold water", "storm damage", "ice cream", "heat tomorrow", "hot dogs friday", "how many degrees in a circle", "how to treat a cold", "turn the heat on", "call Sam about the heat", "buy rain coat", "remind me to check the weather", "weather meeting friday", "sunset drinks with Sam", "lunch sun", "watch the sunset", "how does rain form", "what is humidity", "why is rain wet", "email weather report to Sam",
                      "sunset cruise 7pm", "london weather at 5pm", "call Sam in Leeds", "cold brew tomorrow", "buy umbrella", "dentist tomorrow", "nice dinner friday", "train to Leeds", "write a poem about rain", "collect dry cleaning", "is it a bank holiday tomorrow", "weath"])
    func leavesAlone(_ typed: String) { #expect(short(typed) == nil, "\(typed)") }

    @Test func modeTakesAPlaceAlone() {
        #expect(short("Bedford", true) == "Bedford|overview" && short("New York rain", true) == "New York|rain" && short("Leeds tomorrow", true) == "Leeds|overview|tomorrow" && short("", true) == nil)
    }

    private func place(_ name: String, _ region: String?, _ code: String, _ people: Int?, _ kind: String = "PPL", _ lat: Double = .random(in: -80...80)) -> WeatherPlace {
        WeatherPlace(name: name, region: region, countryCode: code, latitude: lat, longitude: .random(in: -170...170), population: people, kind: kind)
    }

    @Test func worksOutTheCountry() {
        func first(_ typed: String) -> String? { PlaceSearch.ways(typed).first.map { "\($0.name)|\($0.countries.sorted().joined())|\($0.regions.joined())" } }
        for (typed, expected) in [("milton keynes uk", "milton keynes|GB|"), ("Paris, Texas", "paris||texas"), ("paris texas", "paris||texas"), ("paris france", "paris|FR|"), ("vancouver bc", "vancouver||british columbia"), ("London, CA", "london|CA|california"),
                                  ("buffalo new york", "buffalo||new york"), ("New York", "new york||"), ("wellington new zealand", "wellington|NZ|"), ("Japan", "Tokyo|JP|"), ("Scotland", "Edinburgh|GB|"), ("LA", "Los Angeles|US|"), ("newport wales", "newport||wales"), ("bedford", "bedford||")] {
            #expect(first(typed) == expected, "\(typed): \(first(typed) ?? "none")")
        }
        #expect(PlaceSearch.ways("st ives cornwall").contains(PlaceSearch(name: "st ives", regions: ["cornwall"])))
    }

    @Test func leansTowardsHome() {
        func top(_ typed: String, _ home: String, _ found: [WeatherPlace]) -> String? { PlaceSearch.ways(typed)[0].rank(found, home: home).first?.countryCode }
        let bedfords = [place("Bedford", "Indiana", "US", 13347), place("Bedford", "England", "GB", 106940)]
        #expect(top("bedford", "GB", bedfords) == "GB" && top("bedford indiana", "GB", bedfords) == "US")
        let perths = [place("Perth", "Western Australia", "AU", 2384371), place("Perth", "Scotland", "GB", 47350)]
        #expect(top("perth", "GB", perths) == "AU" && top("perth scotland", "GB", perths) == "GB")
        let newcastles = [place("Newcastle", "New South Wales", "AU", 508437), place("Newcastle upon Tyne", "England", "GB", 300125)]
        #expect(top("newcastle", "GB", newcastles) == "GB" && top("newcastle", "AU", newcastles) == "AU")
        #expect(top("bath", "GB", [place("Bathinda", "Punjab", "IN", 285788), place("Bath", "England", "GB", 101557)]) == "GB")
        #expect(top("boston", "GB", [place("Boston", "Massachusetts", "US", 653833), place("Boston", "England", "GB", 45339)]) == "US")
        let coat = PlaceSearch.ways("coat")[0]
        #expect(!coat.isSurely(place("Coat", "England", "GB", nil)) && !coat.isSurely(place("Coatzacoalcos", nil, "MX", 310698)))
    }

    // MARK: Forecasts

    /// Two days in London, beginning at midnight on Sunday 27 December 2026. It rains from 15:00 to 17:00.
    static func sample(hours: Int = 240, zone: String = "Europe/London", start: Int = 1_798_329_600) -> Data {
        let days = hours / 24, h = Array(0..<hours), d = Array(0..<days)
        let json: [String: Any] = ["timezone": zone, "utc_offset_seconds": 0,
            "current": ["time": start + 14 * 3600, "temperature_2m": 8.8, "apparent_temperature": 5.8, "relative_humidity_2m": 85, "is_day": 1, "precipitation": 0, "weather_code": 3, "cloud_cover": 100, "pressure_msl": 1017.9, "wind_speed_10m": 16.1, "wind_direction_10m": 240, "wind_gusts_10m": 32.2],
            "hourly": ["time": h.map { start + $0 * 3600 }, "temperature_2m": h.map { 5 + Double($0 % 24) / 4 }, "precipitation_probability": h.map { (15..<17).contains($0) ? 80 : 5 }, "precipitation": h.map { (15..<17).contains($0) ? 1.2 : 0 }, "snowfall": h.map { _ in 0 },
                       "weather_code": h.map { (15..<17).contains($0) ? 61 : 3 }, "is_day": h.map { (8..<16).contains($0 % 24) ? 1 : 0 }, "wind_speed_10m": h.map { _ in 16.1 }, "relative_humidity_2m": h.map { _ in 80 }, "uv_index": h.map { _ in 0.5 }],
            "daily": ["time": d.map { start + $0 * 86400 }, "weather_code": d.map { $0 == 0 ? 61 : 3 }, "temperature_2m_max": d.map { 11 + Double($0) }, "temperature_2m_min": d.map { 4 + Double($0) }, "sunrise": d.map { start + $0 * 86400 + 29340 }, "sunset": d.map { start + $0 * 86400 + 57420 },
                      "uv_index_max": d.map { _ in 0.6 }, "precipitation_sum": d.map { $0 == 0 ? 2.4 : 0 }, "snowfall_sum": d.map { _ in 0 }, "precipitation_probability_max": d.map { $0 == 0 ? 80 : 5 }, "wind_speed_10m_max": d.map { _ in 20 }, "wind_gusts_10m_max": d.map { _ in 40 }]]
        return try! JSONSerialization.data(withJSONObject: json)
    }

    @Test func readsForecasts() throws {
        let f = try #require(Forecast.list(Self.sample())?.first)
        let british = WeatherUnits(fahrenheit: false, wind: .mph, inches: false), american = WeatherUnits(fahrenheit: true, wind: .mph, inches: true)
        #expect(f.days.count == 10 && f.hours.count == 240 && f.zone.identifier == "Europe/London")
        #expect(british.temperature(8.8) == "9°" && american.temperature(8.8) == "48°" && british.temperature(-0.3) == "0°" && british.speed(16.1) == "10 mph" && british.rain(2.4) == "2.4 mm" && american.rain(25.4) == "1.0 in" && british.rain(0) == "0 mm" && british.rain(0.04) == "under 0.1 mm")
        func sum(_ focus: WeatherFocus, _ day: WeatherDay) -> WeatherSummary? { f.summary(focus, day, british, now: f.now.time, locale: Locale(identifier: "en_GB")) }
        #expect(sum(.overview, .now)?.big == "9°" && sum(.overview, .now)?.title == "Cloudy")
        #expect(sum(.rain, .now)?.big == "2.4 mm" && sum(.rain, .now)?.detail.contains("Rain expected from 15:00") == true, "\(sum(.rain, .now)?.detail ?? "")")
        #expect(sum(.rain, .tomorrow)?.big == "0 mm" && sum(.overview, .tomorrow)?.big == "12°")
        #expect(sum(.sunset, .now)?.big == "15:57" && sum(.sunrise, .tomorrow)?.big == "08:09")
        #expect(sum(.wind, .now)?.big == "10 mph" && sum(.wind, .now)?.title == "From the south-west")
        #expect(sum(.overview, .weekday(4))?.when == "Wednesday" && sum(.overview, .date(month: 12, day: 30))?.when == "Wednesday")
        // Already the weekend, so it's today; and beyond the forecast there's nothing to show.
        #expect(sum(.overview, .weekend)?.cells.count == 8 && sum(.overview, .week)?.cells.count == 7 && sum(.overview, .date(month: 2, day: 20)) == nil)
        for focus in WeatherFocus.allCases { for day in [WeatherDay.now, .today, .tonight, .tomorrow, .weekend, .week, .weekday(1)] { let s = sum(focus, day); #expect(s?.big.isEmpty == false && s?.cells.isEmpty == false, "\(focus) \(day)") } }
    }

    @Test func survivesGaps() {
        #expect(Forecast.list(Data("{}".utf8)) == nil && Forecast.list(Data("[]".utf8))?.isEmpty == true && Forecast.list(Data("no".utf8)) == nil)
        var text = String(data: Self.sample(hours: 48), encoding: .utf8)!
        text = text.replacingOccurrences(of: #""uv_index_max":\[[^\]]*\]"#, with: #""uv_index_max":[null,null]"#, options: .regularExpression)
        #expect(Forecast.list(Data(text.utf8))?.first?.days.first?.uv == nil && Forecast.list(Data("[\(text),\(text)]".utf8))?.count == 2)
    }
}
