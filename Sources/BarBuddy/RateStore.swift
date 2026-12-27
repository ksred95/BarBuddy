import BarBuddyCore
import Foundation
import Observation

/// Exchange rates, saved on this Mac so conversions still work offline. The whole table is
/// fetched at once, so nothing that's typed is ever sent.
@MainActor @Observable
final class RateStore {
    /// The European Central Bank, for the main currencies.
    static let shared = RateStore("rates.json", "https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml", daily: false) { Rates(xml: $0, fetched: $1) }
    /// ExchangeRate-API, for the ones the central bank leaves out. Its terms ask for the credit.
    static let more = RateStore("more-rates.json", "https://open.er-api.com/v6/latest/EUR", daily: true) { Rates(json: $0, fetched: $1) }
    static let credit = (name: "Rates By Exchange Rate API", url: URL(string: "https://www.exchangerate-api.com")!)

    /// Everything there is a rate for, from both.
    static var all: Rates? { shared.rates?.adding(more.rates) ?? more.rates }
    static func refreshAll(force: Bool = false) async {
        async let a: Void = shared.refresh(force: force)
        async let b: Void = more.refresh(force: force)
        _ = await (a, b)
    }

    /// Whether new rates come out every day, so today's needn't be fetched twice.
    private let isDaily: Bool
    private let read: (Data, Date) -> Rates?

    init(_ name: String, _ source: String, daily: Bool, read: @escaping (Data, Date) -> Rates?) {
        isDaily = daily; self.read = read
        file = URL.applicationSupportDirectory.appending(path: "BarBuddy/" + name)
        let url = URL(string: source)!
        fetch = {
            let session = URLSession(configuration: .ephemeral)
            defer { session.finishTasksAndInvalidate() }
            let (data, response) = try await session.data(for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12))
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            return data
        }
    }

    private(set) var rates: Rates?
    private(set) var isFetching = false
    /// Whether the latest try didn't work, usually because there's no internet.
    private(set) var hasFailed = false
    @ObservationIgnored private var lastTry = Date.distantPast
    // The checks swap these, so they never touch the internet or the saved rates.
    @ObservationIgnored var file: URL
    @ObservationIgnored var fetch: () async throws -> Data

    func load() { rates = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Rates.self, from: $0) } }

    /// Fetches new rates if the saved ones are more than a few hours old.
    func refresh(force: Bool = false) async {
        guard Preferences.shared.moneyEnabled, !isFetching else { return }
        if rates == nil { load() }
        let isOld = rates.map { Date().timeIntervalSince($0.fetched) > 4 * 3600 && !(isDaily && $0.day == Rates.day(Date())) } ?? true
        guard force || isOld && Date().timeIntervalSince(lastTry) > 30 else { return }
        lastTry = Date(); isFetching = true
        defer { isFetching = false }
        guard let data = try? await fetch(), let new = read(data, Date()) else { hasFailed = true; return }
        hasFailed = false; rates = new
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(new).write(to: file, options: .atomic)
    }

    var day: String? { rates?.date?.formatted(.dateTime.day().month(.wide)) }
    private var age: String? {
        rates.map { Date().timeIntervalSince($0.fetched) < 60 ? "just now" : $0.fetched.formatted(.relative(presentation: .named)) }
    }

    /// When the rates are from, for the bottom of the box.
    var note: String {
        guard let day, let age else { return "" }
        return hasFailed ? "Couldn't update. Rates from \(day), last updated \(age)" : "Rates from \(day)  ·  Updated \(age)"
    }
}
