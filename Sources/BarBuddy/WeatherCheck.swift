#if DEBUG
import AppKit
import BarBuddyCore
import SwiftUI

/// Developer check: `BarBuddy --self-check-weather <folder>` types weather requests into the real bar and opens the
/// window, with made-up places and forecasts. At the end it asks the real service about a few well-known cities.
extension SelfCheck {
    static func runWeather(_ bar: BarPanel, into folder: String) async {
        setvbuf(stdout, nil, _IOLBF, 0)
        var failures = 0
        func check(_ name: String, _ ok: Bool) { print(ok ? "ok   " : "FAIL ", name); if !ok { failures += 1 } }
        func settle(_ ms: Int = 450) async { try? await Task.sleep(for: .milliseconds(ms)) }
        func until(_ seconds: Double = 8, _ done: () -> Bool) async { let end = Date().addingTimeInterval(seconds); while !done(), Date() < end { await settle(40) } }
        func snap(_ window: NSWindow?, _ name: String) {
            guard let window, let image = capture(window) else { print("no picture:", name); return }
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
        }
        func press(_ code: UInt16, _ text: String) {
            bar.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: bar.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!)
        }
        func type(_ text: String) { for c in text { press(0, String(c)) } }
        let esc = { press(53, "\u{1b}") }, enter = { press(36, "\r") }, down = { press(125, "\u{F701}") }

        let model = bar.model, prefs = Preferences.shared, store = WeatherStore.shared
        let kept = (prefs.weatherEnabled, prefs.weatherDegrees, prefs.weatherWind, prefs.weatherRain, prefs.appsEnabled, prefs.eventsEnabled, prefs.askEnabled, prefs.moneyEnabled), keptList = (store.favourites, store.last)
        store.saves = false; store.favourites = []; store.last = nil
        (prefs.weatherEnabled, prefs.weatherDegrees, prefs.weatherWind, prefs.weatherRain, prefs.appsEnabled, prefs.eventsEnabled) = (true, "c", "mph", "mm", true, true)
        RateStore.shared.fetch = { throw URLError(.notConnectedToInternet) }; RateStore.more.fetch = { throw URLError(.notConnectedToInternet) }

        // Pretend places and forecasts
        let places: [(String, String, String, Int?, Double, Double)] = [("Bedford", "England", "GB", 106940, 52.13, -0.47), ("Bedford", "Indiana", "US", 13347, 38.86, -86.49), ("Bedford", "Virginia", "US", 6561, 37.33, -79.52), ("Milton Keynes", "England", "GB", 256385, 52.04, -0.76),
            ("New York", "New York", "US", 8804190, 40.71, -74.01), ("Coat", "England", "GB", nil, 50.98, -2.77), ("Tokyo", "Tokyo", "JP", 9733276, 35.69, 139.69), ("Leeds", "England", "GB", 455123, 53.8, -1.55)]
        let realFetch = store.fetch, realMaps = store.askMaps
        var asked: [URL] = [], isOffline = false
        store.askMaps = { _ in nil }
        store.fetch = { url in
            asked.append(url)
            if isOffline { throw URLError(.notConnectedToInternet) }
            try? await Task.sleep(for: .milliseconds(120))
            let items = Dictionary(uniqueKeysWithValues: URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!.map { ($0.name, $0.value ?? "") })
            if let name = items["name"] {
                let hits = places.filter { WeatherPlace.fold($0.0).hasPrefix(WeatherPlace.fold(name)) && (items["countryCode"] == nil || items["countryCode"] == $0.2) }
                return try! JSONSerialization.data(withJSONObject: ["results": hits.map { p in ["name": p.0, "admin1": p.1, "country_code": p.2, "latitude": p.4, "longitude": p.5, "feature_code": "PPL"].merging(p.3.map { ["population": $0] } ?? [:]) { a, _ in a } as [String: Any] }])
            }
            let lats = items["latitude"]!.split(separator: ",").compactMap { Double($0) }
            let all = lats.enumerated().map { pretend($0.element, zone: $0.element == 40.71 ? "America/New_York" : $0.element == 35.69 ? "Asia/Tokyo" : "Europe/London") }
            return try! JSONSerialization.data(withJSONObject: all.count == 1 ? all[0] : all)
        }

        bar.present(); await settle(700)
        type("bedford weather"); await settle(80)
        check("a weather request is understood", model.weather?.place == "bedford" && model.modeName == "Auto (Weather)" && model.entry == nil && !model.isAsking); snap(bar, "w01-looking")
        await until { model.weatherPlace.flatMap(store.forecast) != nil }; await settle()
        check("it's the one in the user's own country", model.weatherPlace?.region == "England" && model.weatherMatches.count == 3); snap(bar, "w02-overview")
        check("half-typed names aren't sent", !asked.contains { $0.absoluteString.contains("name=bedfor&") || $0.absoluteString.contains("name=bed&") })
        down(); await until { model.weatherPlace.flatMap(store.forecast) != nil }; await settle(300); check("the arrows try another Bedford", model.weatherPlace?.region == "Indiana"); snap(bar, "w03-another"); esc()
        type("milton keynes uk weather"); await until { model.weatherPlace.flatMap(store.forecast) != nil }; check("a country in the words is used", model.weatherPlace?.name == "Milton Keynes" && asked.contains { $0.absoluteString.contains("countryCode=GB") }); esc()
        type("bedford indiana weather"); await until { model.weatherPlace.flatMap(store.forecast) != nil }; check("so is a state", model.weatherPlace?.region == "Indiana"); esc()
        type("New York rain"); await until { model.weatherPlace.flatMap(store.forecast) != nil }; await settle(); check("rain by itself is about rain", model.weatherPlace?.name == "New York" && model.weather?.focus == .rain); snap(bar, "w04-rain"); esc()
        type("Bedford rain tomorrow"); await until { model.weatherPlace.flatMap(store.forecast) != nil }; await settle(); check("and about the day asked for", model.weather?.day == .tomorrow && model.entry == nil); snap(bar, "w05-tomorrow"); esc()
        for (typed, name) in [("bedford sunset", "w06-sunset"), ("temperature in bedford", "w07-temperature"), ("bedford wind", "w08-wind"), ("bedford weather this weekend", "w09-weekend"), ("bedford 7 day forecast", "w10-week"), ("bedford weather tonight", "w11-tonight"), ("bedford uv", "w12-uv")] {
            type(typed); await until { model.weatherPlace.flatMap(store.forecast) != nil }; await settle(); check("“\(typed)” has an answer", model.weather != nil && model.weatherPlace != nil); snap(bar, name); esc()
        }
        type("rain coat"); await until { model.weather == nil }; check("“rain coat” isn't weather", model.weather == nil && model.entry?.title.lowercased() == "rain coat"); esc()
        type("Zzyzzx weather"); await until { model.weatherSearch == .nothing }; await settle(300); check("says if there's no such place", model.weatherSearch == .nothing); snap(bar, "w13-nothing"); enter(); check("and Return stays put", bar.isVisible); esc()
        type("dentist tomorrow at 3pm"); check("events are left alone", model.weather == nil && model.entry != nil); esc()

        // Favourites
        type("weather"); await settle(); check("no favourites yet", model.weather?.place == "" && model.weatherPlaces.isEmpty); snap(bar, "w14-no-favourites"); esc()
        for name in ["Bedford", "New York", "Tokyo"] { let p = places.first { $0.0 == name }!; store.toggle(WeatherPlace(name: p.0, region: p.1, countryCode: p.2, latitude: p.4, longitude: p.5, population: p.3)) }
        store.forget(); let before = asked.count
        type("weather"); await until { store.favourites.allSatisfy { store.forecast($0) != nil } }; await settle()
        check("“weather” shows the favourites, fetched together", model.weatherPlaces.count == 3 && asked.count == before + 1 && model.apps.isEmpty); snap(bar, "w15-favourites"); esc()
        type("rain tomorrow"); await settle(); check("so does “rain tomorrow”", model.weather?.focus == .rain && model.weatherPlaces.count == 3); snap(bar, "w16-favourites-rain"); esc()
        bar.appearance = NSAppearance(named: .aqua); type("weather"); await settle(700); snap(bar, "w17-light"); esc(); type("bedford weather"); await until { model.weatherPlace != nil }; await settle(700); snap(bar, "w18-light-one"); esc(); bar.appearance = nil
        for i in 0..<9 { store.toggle(WeatherPlace(name: "Extra \(i)", latitude: Double(i), longitude: 3)) }
        check("no more favourites than fit", store.favourites.count == WeatherStore.most && store.isFull); type("weather"); await settle(700); snap(bar, "w19-full"); esc()
        store.favourites = Array(store.favourites.prefix(3))

        // The window
        let window = WeatherWindow(); var opened: WeatherPlace?
        model.openWeather = { place, phrase in opened = place; window.show(place, phrase) }
        type("bedford rain tomorrow"); enter(); await until { opened != nil }
        check("Return waits for the place, then opens the window", opened?.region == "England" && !bar.isVisible && window.window?.isVisible == true && window.window?.isKeyWindow == false)
        let page = window.page
        check("at what was asked about", page.chart == .rain && (page.day != nil || store.forecast(opened!) == nil)); await until { store.forecast(opened!) != nil }; await settle(700); snap(window.window, "x1-rain-tomorrow")
        page.day = nil; page.chart = .temperature; await settle(600); snap(window.window, "x2-overview")
        page.hovered = Date().addingTimeInterval(7 * 3600); await settle(300); snap(window.window, "x3-hover"); page.hovered = nil
        page.chart = .wind; await settle(400); snap(window.window, "x4-wind"); page.chart = .rain; await settle(400); snap(window.window, "x5-rain")
        page.search = "bedf"; await until { !page.suggestions.isEmpty }; await settle(300); check("suggests places as you type", page.suggestions.first?.region == "England" && page.suggestions.count == 3); snap(window.window, "x6-suggestions")
        page.move(1); page.submit(); check("Return opens the picked one", page.place?.region == "Indiana" && page.search.isEmpty)
        page.search = "leeds"; page.submit(); await until { page.place?.name == "Leeds" }; check("even before the suggestions arrive", page.place?.name == "Leeds"); await until { store.forecast(page.place!) != nil }
        page.search = "zzyzzx"; await until { page.problem != nil }; check("says when there's nothing", page.problem == "No places found"); page.search = ""
        page.open(store.favourites[2]); window.window?.setContentSize(NSSize(width: 800, height: 1240)); await until { store.forecast(page.place!) != nil }; await settle(700); snap(window.window, "x7-tall")
        window.window?.appearance = NSAppearance(named: .aqua); window.window?.setContentSize(NSSize(width: 940, height: 1240)); await settle(600); snap(window.window, "x8-light")
        (prefs.weatherDegrees, prefs.weatherWind, prefs.weatherRain) = ("f", "kmh", "in"); await settle(400); snap(window.window, "x9-other-units"); (prefs.weatherDegrees, prefs.weatherWind, prefs.weatherRain) = ("c", "mph", "mm")

        // Without the internet
        isOffline = true; store.forget()
        bar.present(); await settle(300); type("leeds weather"); await until { model.weatherSearch == .offline }; await settle(300); check("says when it's offline", model.weatherSearch == .offline); snap(bar, "w20-offline"); esc()
        isOffline = false; type("leeds weather"); await until { model.weatherPlace != nil }; check("and works once it's back", model.weatherPlace?.name == "Leeds"); esc()

        // The mode and the switch
        model.choose(.weather); type("Tokyo"); await until { model.weatherPlace != nil }; check("in Weather mode a place is enough", model.weatherPlace?.name == "Tokyo" && model.modeName == "Weather"); esc()
        model.choose(.auto)
        let settingsModel = SettingsModel(hotKeys: [:], openNotes: {}); settingsModel.page = .weather
        let settings = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: settingsModel))); settings.title = "BarBuddy Settings"; settings.orderFrontRegardless(); await settle(700); snap(settings, "y1-settings")
        prefs.weatherEnabled = false; await settle(500); check("turning it off closes its window", window.window == nil)
        let count = asked.count; type("bedford weather"); await settle(600); check("and nothing is looked up", model.weather == nil && asked.count == count && !prefs.modes.contains(.weather)); esc(); prefs.weatherEnabled = true
        settings.orderOut(nil)

        // The real service
        store.fetch = realFetch; store.askMaps = realMaps; store.forget(); store.favourites = []
        for (typed, name, code) in [("bedford", "Bedford", "GB"), ("milton keynes uk", "Milton Keynes", "GB"), ("New York", "New York", "US"), ("Paris, Texas", "Paris", "US"), ("paris", "Paris", "FR"), ("perth", "Perth", "AU"), ("perth scotland", "Perth", "GB"), ("newcastle", "Newcastle upon Tyne", "GB"), ("LA", "Los Angeles", "US"),
                                    ("Japan", "Tokyo", "JP"), ("st ives cornwall", "St Ives", "GB"), ("the hague", "The Hague", "NL"), ("London Ontario", "London", "CA"), ("Edinbrugh", "Edinburgh", "GB"), ("MK40", "Bedford", "GB"), ("bath", "Bath", "GB"), ("cornwall", "Cornwall", "GB"), ("surrey", "Surrey", "GB"), ("nice", "Nice", "FR"), ("boston", "Boston", "US"), ("münchen", "Munich", "DE"), ("washington dc", "Washington", "US")] {
            let found = (try? await store.find(typed)) ?? []
            check("really finds “\(typed)”: \(found.first.map { "\($0.name), \($0.detail)" } ?? "nothing")", found.first.map { $0.name.hasPrefix(name) && $0.countryCode == code } ?? false)
        }
        if let first = try? await store.find("bedford").first {
            await store.refresh([first]); let f = store.forecast(first)
            check("and its real forecast", f?.days.count == 10 && f?.zone.identifier == "Europe/London" && WeatherFocus.allCases.allSatisfy { f?.summary($0, .now, prefs.weatherUnits) != nil })
            for coat in ["coat", "meeting", "jacket"] { check("“\(coat)” isn't taken for a place", (try? await store.find(coat, isSure: false))?.isEmpty == true) }
        }
        (prefs.weatherEnabled, prefs.weatherDegrees, prefs.weatherWind, prefs.weatherRain, prefs.appsEnabled, prefs.eventsEnabled, prefs.askEnabled, prefs.moneyEnabled) = kept; (store.favourites, store.last) = keptList
        print(failures == 0 ? "All weather checks passed" : "\(failures) checks failed")
        exit(failures == 0 ? 0 : 1)
    }

    /// Ten made-up days from midnight there, with a wet afternoon each day.
    private static func pretend(_ latitude: Double, zone: String) -> [String: Any] {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: zone)!
        let start = Int(c.startOfDay(for: Date()).timeIntervalSince1970), h = Array(0..<240), d = Array(0..<10), base = (60 - latitude) / 2
        func warmth(_ i: Int) -> Double { base + 4 * sin(Double(i % 24 - 9) / 24 * 2 * .pi) + Double(i / 24 % 4) }
        func wet(_ i: Int) -> Double { [0, 0.3, 1.1, 2.4, 1.6, 0.4][max(0, min(5, i % 24 - 13))] * (i / 24 % 3 == 2 ? 0 : 1) }
        return ["timezone": zone, "utc_offset_seconds": 0,
            "current": ["time": Int(Date().timeIntervalSince1970), "temperature_2m": base + 1, "apparent_temperature": base - 2, "relative_humidity_2m": 85, "is_day": 1, "precipitation": 0, "weather_code": 2, "pressure_msl": 1017.9, "wind_speed_10m": 16, "wind_direction_10m": 240, "wind_gusts_10m": 34] as [String: Any],
            "hourly": ["time": h.map { start + $0 * 3600 }, "temperature_2m": h.map(warmth), "precipitation_probability": h.map { wet($0) > 0 ? 75 : 5 }, "precipitation": h.map(wet), "snowfall": h.map { _ in 0 }, "weather_code": h.map { wet($0) > 1 ? 63 : wet($0) > 0 ? 80 : $0 % 24 < 10 ? 1 : 3 },
                       "is_day": h.map { (8..<17).contains($0 % 24) ? 1 : 0 }, "wind_speed_10m": h.map { 14 + 8 * sin(Double($0) / 5) }, "relative_humidity_2m": h.map { 70 + $0 % 20 }, "uv_index": h.map { max(0, 3 - abs(Double($0 % 24) - 13)) }] as [String: Any],
            "daily": ["time": d.map { start + $0 * 86400 }, "weather_code": d.map { [63, 80, 2, 0, 95, 71, 45, 3, 65, 1][$0] }, "temperature_2m_max": d.map { base + 4 + Double($0 % 4) }, "temperature_2m_min": d.map { base - 4 + Double($0 % 4) }, "sunrise": d.map { start + $0 * 86400 + 29340 }, "sunset": d.map { start + $0 * 86400 + 57420 + $0 * 60 },
                      "uv_index_max": d.map { _ in 3 }, "precipitation_sum": d.map { $0 % 3 == 2 ? 0 : 5.8 }, "snowfall_sum": d.map { _ in 0 }, "precipitation_probability_max": d.map { $0 % 3 == 2 ? 5 : 75 }, "wind_speed_10m_max": d.map { 20 + $0 }, "wind_gusts_10m_max": d.map { 38 + $0 }] as [String: Any]]
    }
}
#endif
