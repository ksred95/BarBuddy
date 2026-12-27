import BarBuddyCore
import Foundation
import Observation

/// Headlines from the Guardian's and NPR's public feeds. The feeds are fetched whole and searched here, so what's
/// asked about is never sent. Nothing is saved.
@MainActor @Observable
final class NewsStore {
    static let shared = NewsStore()

    private(set) var feeds: [String: (stories: [Story], fetched: Date)] = [:]
    private(set) var hasFailed = false
    private(set) var isFetching = false
    @ObservationIgnored private var lastTry: [String: Date] = [:]
    @ObservationIgnored private var task: Task<Void, Never>?
    // The checks swap this, so they never touch the internet.
    @ObservationIgnored var fetch: (URL) async throws -> Data = { url in
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("news-reader/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    private static func paper(_ path: String) -> String { "https://www.theguardian.com/\(path)/rss" }
    private static func feeds(_ phrase: NewsPhrase) -> [String] {
        let isUK = Locale.current.region?.identifier == "GB", front = paper(isUK ? "uk" : "international"), npr = "https://feeds.npr.org/1001/rss.xml"
        guard phrase.topic.isEmpty else { return [front, npr, "https://feeds.npr.org/1004/rss.xml"] + ["world", "politics", "uk/business", "uk/technology", "science", "uk/environment", "uk/sport", "football", "uk/culture", "us-news", "music", "society"].map(paper) }
        return switch phrase.section {
        case .top: [front, paper("world")]
        case .world: [paper("world")]
        case .politics: [paper("politics")]
        case .business: [paper("uk/business")]
        case .technology: [paper("uk/technology")]
        case .science: [paper("science")]
        case .environment: [paper("uk/environment")]
        case .sport: [paper("uk/sport")]
        case .football: [paper("football")]
        case .culture: [paper("uk/culture")]
        case .us: [paper("us-news"), npr]
        case .money: [paper("uk/money")]
        case .film: [paper("uk/film")]
        case .music: [paper("music")]
        }
    }

    func stories(_ phrase: NewsPhrase, now: Date = Date()) -> [Story] {
        let all = Self.feeds(phrase).map { feeds[$0]?.stories ?? [] }
        if !phrase.topic.isEmpty { return Story.find(phrase.topic, in: all.flatMap { $0 }, now: now) }
        // The order is the paper's own, leaving out old features that stay in the feed.
        let fresh = all.flatMap { $0 }.filter { now.timeIntervalSince($0.date) < 3 * 86400 }
        // The front page mixes in features, so top stories are only the news in it, topped up from the world pages.
        let real = phrase.section == .top ? fresh.filter { $0.isNews && !["sport", "football"].contains($0.link.pathComponents.dropFirst().first ?? "") } : fresh.filter(\.isNews)
        let picked = real.count > 2 ? real : fresh.isEmpty ? all.flatMap { $0 } : fresh
        return Array(Story.unique(picked).prefix(6))
    }
    /// Whether everything it needs has been fetched, or at least tried.
    func isReady(_ phrase: NewsPhrase) -> Bool {
        let wanted = Self.feeds(phrase)
        return !isFetching && wanted.contains { feeds[$0] != nil } && wanted.allSatisfy { feeds[$0] != nil || lastTry[$0] != nil }
    }

    func refresh(_ phrase: NewsPhrase) async {
        guard Preferences.shared.newsEnabled else { return }
        await task?.value
        let now = Date()
        let old = Self.feeds(phrase).filter { now.timeIntervalSince(feeds[$0]?.fetched ?? .distantPast) > 600 && now.timeIntervalSince(lastTry[$0] ?? .distantPast) > 15 }
        guard !old.isEmpty, !Task.isCancelled else { return }
        isFetching = true
        let work = Task {
            var failures = 0
            for f in old { lastTry[f] = now }
            for some in stride(from: 0, to: old.count, by: 4).map({ Array(old[$0..<min($0 + 4, old.count)]) }) {
                await withTaskGroup(of: (String, [Story]?).self) { group in
                    for f in some { let fetch = fetch; group.addTask { (f, (try? await fetch(URL(string: f)!)).flatMap { Story.list($0, source: f.contains("npr") ? "NPR" : "The Guardian") }) } }
                    for await (f, found) in group { if let found { feeds[f] = (found, now) } else { failures += 1 } }
                }
            }
            hasFailed = failures == old.count; isFetching = false
        }
        task = work
        await work.value
    }

    /// Let go of when the bar closes and they're no longer new.
    func tidy() {
        feeds = feeds.filter { Date().timeIntervalSince($0.value.fetched) < 600 }
        lastTry = lastTry.filter { feeds[$0.key] != nil }
    }
    #if DEBUG
    func forget() { feeds = [:]; lastTry = [:]; hasFailed = false }
    #endif
}
