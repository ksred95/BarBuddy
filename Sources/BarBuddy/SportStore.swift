import BarBuddyCore
import Foundation
import Observation

/// Football from OpenLigaDB, which is free, open and needs no account. Only which competition is asked for, never
/// what was typed. They ask that apps keep what they fetch, and ask at most every 30 to 60 seconds during a match.
@MainActor @Observable
final class SportStore {
    static let shared = SportStore()
    static let credit = (name: "Football data by OpenLigaDB, ODbL 1.0", url: URL(string: "https://www.openligadb.de/lizenz")!)

    struct Season: Codable { var year: Int, matches: [Match], fetched: Date }
    private(set) var seasons: [League: Season] = [:]
    private(set) var hasFailed = false
    /// Competitions being fetched now.
    private(set) var fetching: Set<League> = []
    @ObservationIgnored private var lastTry: [League: Date] = [:]
    @ObservationIgnored private var hasRead = false
    // The checks swap these, so they never touch the internet or the disk.
    @ObservationIgnored var saves = true
    @ObservationIgnored var now: () -> Date = { Date() }
    @ObservationIgnored var fetch: (URL) async throws -> Data = { url in
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("BarBuddy/1.1 (https://github.com/ksred95/BarBuddy)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    var matches: [Match] { League.allCases.flatMap { seasons[$0]?.matches ?? [] } }
    var teams: [String] { Array(Set(matches.flatMap { [$0.home.name, $0.away.name] })) }
    func team(_ name: String) -> Team? { for m in matches { if m.home.name == name { return m.home }; if m.away.name == name { return m.away } }; return nil }
    /// The league a team plays in at home, if it's been fetched.
    func home(_ name: String) -> League? {
        [.premier, .bundesliga, .bundesliga2, .liga3, .eredivisie].first { l in seasons[l]?.matches.contains { $0.home.name == name } == true }
    }

    // MARK: Fetching

    /// How long what's here is good for: less while there's a match on, or one that should have finished.
    private func life(_ season: Season) -> TimeInterval {
        let now = now(), states = season.matches.map { $0.state(now) }
        if states.contains(.live) { return 45 }
        if season.matches.contains(where: { !$0.isFinished && $0.kickoff < now && now.timeIntervalSince($0.kickoff) < 86400 }) { return 600 }
        // A match that has kicked off since the last fetch needs a new one.
        return season.matches.contains { $0.kickoff > season.fetched && $0.kickoff <= now } ? 0 : 3 * 3600
    }

    func refresh(_ leagues: [League]) async {
        guard Preferences.shared.sportEnabled else { return }
        read()
        let year = League.season(now())
        let old = leagues.filter { l in
            guard !fetching.contains(l), now().timeIntervalSince(lastTry[l] ?? .distantPast) > 20 else { return false }
            guard let s = seasons[l], s.year == year else { return true }
            return now().timeIntervalSince(s.fetched) > life(s)
        }
        guard !old.isEmpty else { return }
        for l in old { fetching.insert(l); lastTry[l] = now() }
        var failures = 0
        // Two at a time, to go easy on a small service.
        for pair in stride(from: 0, to: old.count, by: 2).map({ Array(old[$0..<min($0 + 2, old.count)]) }) {
            await withTaskGroup(of: (League, [Match]?).self) { group in
                for l in pair {
                    let url = URL(string: "https://api.openligadb.de/getmatchdata/\(l.code(year))/\(year)")!, fetch = fetch
                    group.addTask { (l, (try? await fetch(url)).flatMap { Match.list($0, league: l) }) }
                }
                for await (l, found) in group {
                    fetching.remove(l)
                    if let found, !found.isEmpty || seasons[l]?.year != year { seasons[l] = Season(year: year, matches: found, fetched: now()) } else if found == nil { failures += 1 }
                }
            }
        }
        hasFailed = failures > 0
        write()
    }

    // MARK: Keeping it

    private static var file: URL { URL.cachesDirectory.appending(path: Bundle.main.bundleIdentifier ?? "local.barbuddy.BarBuddy").appending(path: "Football.json") }
    /// Once, the first time it's needed.
    func read() {
        guard !hasRead else { return }
        hasRead = true
        guard saves, let data = try? Data(contentsOf: Self.file), let kept = try? JSONDecoder().decode([League: Season].self, from: data) else { return }
        seasons = kept.filter { $0.value.year == League.season(now()) }
    }
    private func write() {
        guard saves, let data = try? JSONEncoder().encode(seasons) else { return }
        try? FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: Self.file, options: .atomic)
    }

    #if DEBUG
    func forget() { seasons = [:]; lastTry = [:]; hasFailed = false; hasRead = true }
    func age() { lastTry = [:]; for l in seasons.keys { seasons[l]!.fetched = .distantPast } }
    #endif
}
