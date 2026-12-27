import BarBuddyCore
import Foundation

/// Looks facts up on Wikipedia and Wikidata, which are free and need no account. Only the words of the question
/// that name its subject are sent, one request at a time, and nothing is saved.
@MainActor
final class FactFinder {
    static let shared = FactFinder()

    struct Page: Equatable { var title: String, item: String?, text: String
        var link: URL? { var c = URLComponents(string: "https://en.wikipedia.org")!; c.path = "/wiki/" + title.replacingOccurrences(of: " ", with: "_"); return c.url }
    }
    struct Found { var page: Page, answer: FactAnswer?, facts: String }

    // The checks swap this, so they never touch the internet.
    var isPretend = false
    var fetch: (URL) async throws -> Data = { url in
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("BarBuddy/1.1 (https://github.com/ksred95/BarBuddy)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        let reply = response as? HTTPURLResponse
        if reply?.statusCode == 429 { throw Busy(wait: reply?.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 3) }
        guard reply?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    /// Nil if there's no such page.
    func look(_ ask: FactAsk, today: Date = Date()) async throws -> Found? {
        let pages = try await search(ask.search)
        guard let page = pages.first else { return nil }
        var answer: FactAnswer?
        if let want = ask.want, let item = page.item { answer = try? await exact(want, page.title, item, today) }
        let facts = pages.enumerated().map { "\($1.title): " + $1.text.prefix($0 == 0 ? 3000 : 900) }.joined(separator: "\n\n")
        return Found(page: page, answer: answer, facts: facts)
    }

    /// The parts of the whole article that share the most words with the question, for when the opening doesn't say.
    func more(_ page: Page, for question: String) async throws -> String {
        let data = try await ask("en.wikipedia.org", ["action": "query", "titles": page.title, "prop": "extracts", "explaintext": "1", "redirects": "1"])
        let text = Self.pages(data).first?.text ?? ""
        let skipped: Set<String> = ["the", "and", "was", "were", "did", "does", "what", "when", "where", "which", "who", "how", "for", "are", "has", "have", "with"]
        let subject = Set(WeatherPlace.fold(page.title).split(separator: " ").map(String.init))
        let words = Set(WeatherPlace.fold(question).split(separator: " ").map(String.init)).filter { $0.count > 2 && !skipped.contains($0) && !subject.contains($0) }
        let parts = text.split(separator: "\n").map(String.init).filter { $0.count > 60 }
        func score(_ p: String) -> Int { let f = " " + WeatherPlace.fold(p); return words.reduce(0) { $0 + (f.contains(" " + $1.prefix(6)) ? 1 : 0) } }
        let best = parts.enumerated().map { ($0.offset, score($0.element)) }.filter { $0.1 > 0 }.sorted { ($0.1, -$0.0) > ($1.1, -$1.0) }.prefix(6).map(\.0).sorted()
        return best.map { String(parts[$0].prefix(1200)) }.joined(separator: "\n\n")
    }

    private func search(_ words: String) async throws -> [Page] {
        Self.pages(try await ask("en.wikipedia.org", ["action": "query", "generator": "search", "gsrsearch": words, "gsrlimit": "3", "prop": "extracts|pageprops", "exintro": "1", "explaintext": "1", "exlimit": "3", "ppprop": "wikibase_item"]))
    }

    private func exact(_ want: FactAsk.Want, _ title: String, _ item: String, _ today: Date) async throws -> FactAnswer? {
        var found: [String: [FactValue]] = [:], names: [String: String] = [:]
        // Everything known about it at once, because Wikidata turns away lots of small requests.
        found = FactValue.list(try await ask("www.wikidata.org", ["action": "wbgetclaims", "entity": item]), want.codes)
        let ids = found.values.joined().compactMap { v -> String? in if case .item(let id) = v { id } else { nil } }
        if !ids.isEmpty {
            struct Reply: Decodable { struct Label: Decodable { var value: String }; struct Item: Decodable { var labels: [String: Label]? }; var entities: [String: Item] }
            let reply = try JSONDecoder().decode(Reply.self, from: await ask("www.wikidata.org", ["action": "wbgetentities", "ids": ids.prefix(8).joined(separator: "|"), "props": "labels", "languages": "en-gb|en|mul"]))
            for (id, item) in reply.entities { names[id] = (item.labels?["en-gb"] ?? item.labels?["en"] ?? item.labels?["mul"])?.value }
        }
        return want.answer(title, found, names: names, today: today)
    }

    private func ask(_ host: String, _ query: [String: String]) async throws -> Data {
        try Task.checkCancellation()
        var url = URLComponents(string: "https://\(host)/w/api.php")!
        url.queryItems = (query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }) + [URLQueryItem(name: "format", value: "json"), URLQueryItem(name: "formatversion", value: "2")]
        // "AT&T" and "C++" would otherwise be read as something else.
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        // Asked again, it can answer straight away.
        if !isPretend, let known = known[url.url!] { return known }
        var data = Data()
        for attempt in 0..<2 {
            do {
                data = try await fetch(url.url!)
                // When it's busy it can also say so in an ordinary reply.
                struct Reply: Decodable { struct Problem: Decodable { var code: String }; var error: Problem? }
                if data.count < 2000, (try? JSONDecoder().decode(Reply.self, from: data))?.error != nil { throw Busy(wait: 3) }
                break
            } catch let busy as Busy {
                guard attempt == 0, !isPretend else { throw URLError(.badServerResponse) }
                try await Task.sleep(for: .seconds(min(max(busy.wait, 1), 6)))
            }
        }
        if known.count > 40 { known = [:] }
        if !isPretend { known[url.url!] = data }
        return data
    }
    private struct Busy: Error { var wait: Double }
    private var known: [URL: Data] = [:]

    private static func pages(_ data: Data) -> [Page] {
        struct Reply: Decodable { struct Query: Decodable { var pages: [Item]? }; struct Props: Decodable { var wikibase_item: String? }
            struct Item: Decodable { var title: String, index: Int?, extract: String?, pageprops: Props? }; var query: Query? }
        let all = (try? JSONDecoder().decode(Reply.self, from: data))?.query?.pages ?? []
        return all.sorted { ($0.index ?? 0) < ($1.index ?? 0) }.map { Page(title: $0.title, item: $0.pageprops?.wikibase_item, text: $0.extract ?? "") }
    }
}
