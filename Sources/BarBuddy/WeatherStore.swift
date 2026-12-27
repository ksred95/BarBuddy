import BarBuddyCore
import Foundation
import MapKit
import Observation

/// Forecasts from Open-Meteo, which is free and needs no account. Only the place typed is sent to find it,
/// then its rough position to get the forecast. Forecasts aren't saved, only the favourites.
@MainActor @Observable
final class WeatherStore {
    static let shared = WeatherStore()
    static let credit = (name: "Weather data by Open-Meteo.com", url: URL(string: "https://open-meteo.com/")!)
    /// How many favourites fit in the bar.
    static let most = 8

    private(set) var forecasts: [String: Forecast] = [:]
    private(set) var hasFailed = false
    var favourites: [WeatherPlace] = [] { didSet { if saves { UserDefaults.standard.set(try? JSONEncoder().encode(favourites), forKey: "weatherFavourites") } } }
    /// The place last opened in the window.
    var last: WeatherPlace? { didSet { if saves { UserDefaults.standard.set(try? JSONEncoder().encode(last), forKey: "weatherLast") } } }

    @ObservationIgnored private var fetching: Set<String> = []
    @ObservationIgnored private var lastTry: [String: Date] = [:]
    @ObservationIgnored private var found: [String: [WeatherPlace]] = [:]
    // The checks swap these, so they never touch the internet or the real favourites.
    @ObservationIgnored var saves = true
    @ObservationIgnored var fetch: (URL) async throws -> Data = { url in
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }
    @ObservationIgnored var askMaps: (String) async -> WeatherPlace? = WeatherStore.onMaps

    private init() {
        func read<T: Decodable>(_ key: String) -> T? { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
        favourites = read("weatherFavourites") ?? []; last = read("weatherLast")
    }

    // MARK: Favourites

    func isFavourite(_ place: WeatherPlace) -> Bool { favourites.contains { $0.id == place.id } }
    var isFull: Bool { favourites.count >= Self.most }
    func toggle(_ place: WeatherPlace) {
        if isFavourite(place) { favourites.removeAll { $0.id == place.id } } else if !isFull { favourites.append(place) }
    }
    func move(_ place: WeatherPlace, by step: Int) {
        guard let i = favourites.firstIndex(where: { $0.id == place.id }), favourites.indices.contains(i + step) else { return }
        favourites.swapAt(i, i + step)
    }

    // MARK: Finding places

    /// The likeliest places first. `isSure` is false when the words may not be a place at all, so only a proper match counts.
    func find(_ typed: String, isSure: Bool = true) async throws -> [WeatherPlace] {
        let key = "\(isSure)" + WeatherPlace.fold(typed) + (typed.contains(",") ? "," : "")
        if let known = found[key] { return known }
        let home = Locale.current.region?.identifier, wanted = WeatherPlace.fold(typed)
        let own = favourites.filter { WeatherPlace.fold($0.name) == wanted }
        var result: [WeatherPlace] = [], spare: [WeatherPlace] = []
        for way in PlaceSearch.ways(typed) {
            // Asking about the user's own country as well brings up counties and small towns there.
            async let everywhere = look(way.name, way.country)
            async let nearby = way.isNarrowed || home == nil ? [] : look(way.name, home)
            let ranked = way.rank(try await everywhere + nearby, home: home)
            guard let first = ranked.first else { continue }
            if isSure ? way.fits(first) : way.isSurely(first) { result = ranked; break }
            if spare.isEmpty { spare = ranked }
        }
        if isSure, result.isEmpty {
            // Apple Maps knows British postcodes, and can see past a misspelling.
            if Preferences.shared.searchesMaps, let place = await askMaps(typed) { result = [place] }
            result += spare
        } else if isSure, let first = result.first, let home, first.countryCode != home, !result.contains(where: { $0.countryCode == home && WeatherPlace.fold($0.name) == wanted }), (first.population ?? 0) < 1_000_000, !PlaceSearch.ways(typed)[0].isNarrowed,
                  Preferences.shared.searchesMaps, let place = await askMaps(typed), place.countryCode == home, WeatherPlace.fold(place.name) == wanted {
            // The service doesn't list counties, so "Cornwall" would otherwise be the one in Canada.
            result.insert(place, at: 0)
        }
        result = Array((own + result.filter { p in !own.contains { $0.id == p.id } }).prefix(6))
        if found.count > 200 { found = [:] }
        found[key] = result
        return result
    }

    private func look(_ name: String, _ country: String?) async throws -> [WeatherPlace] {
        guard name.count > 1 else { return [] }
        var url = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        url.queryItems = [("name", name), ("count", "40"), ("language", "en"), ("format", "json")].map { URLQueryItem(name: $0.0, value: $0.1) } + (country.map { [URLQueryItem(name: "countryCode", value: $0)] } ?? [])
        guard let list = WeatherPlace.list(try await fetch(url.url!)) else { throw URLError(.cannotParseResponse) }
        return list
    }

    private static func onMaps(_ typed: String) async -> WeatherPlace? {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = typed; request.resultTypes = .address
        guard let item = try? await MKLocalSearch(request: request).start().mapItems.first else { return nil }
        let spot = item.location.coordinate, about = item.addressRepresentations
        return WeatherPlace(name: item.name.map { !$0.contains(where: \.isNumber) && WeatherPlace.fold($0) == WeatherPlace.fold(typed) } == true ? item.name! : about?.cityName ?? item.name ?? typed, countryCode: about?.region?.identifier, latitude: spot.latitude, longitude: spot.longitude, timeZone: item.timeZone?.identifier)
    }

    // MARK: Forecasts

    func forecast(_ place: WeatherPlace) -> Forecast? { forecasts[place.id] }

    /// Gets the forecasts that are missing or over ten minutes old, all at once.
    func refresh(_ places: [WeatherPlace], force: Bool = false) async {
        guard Preferences.shared.weatherEnabled else { return }
        let now = Date()
        let old = places.filter { p in
            guard !fetching.contains(p.id) else { return false }
            if force { return true }
            let age = forecasts[p.id].map { now.timeIntervalSince($0.fetched) } ?? .infinity
            return age > 600 && now.timeIntervalSince(lastTry[p.id] ?? .distantPast) > 15
        }
        guard !old.isEmpty else { return }
        for p in old { fetching.insert(p.id); lastTry[p.id] = now }
        defer { for p in old { fetching.remove(p.id) } }
        var url = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        url.queryItems = Forecast.query(old)
        guard let data = try? await fetch(url.url!), let list = Forecast.list(data), list.count == old.count else { hasFailed = true; return }
        hasFailed = false
        // Only what's been looked at lately is worth keeping.
        if forecasts.count > 40 { forecasts = forecasts.filter { id, _ in favourites.contains { $0.id == id } } }
        for (p, forecast) in zip(old, list) { forecasts[p.id] = forecast }
    }

    #if DEBUG
    func forget() { forecasts = [:]; found = [:]; lastTry = [:]; hasFailed = false }
    #endif
}

extension BarModel {
    enum WeatherSearch: Equatable { case looking, found, nothing, offline }
}
