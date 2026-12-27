import Foundation

public struct Story: Equatable, Sendable, Identifiable {
    public var title: String, about: String, link: URL, date: Date, tags: [String], source: String
    public var id: URL { link }
    public init(title: String, about: String = "", link: URL, date: Date, tags: [String] = [], source: String) { self.title = title; self.about = about; self.link = link; self.date = date; self.tags = tags; self.source = source }

    /// Whether it's news, rather than an opinion or a feature, which newspapers mix in on the front page.
    public var isNews: Bool {
        let path = link.pathComponents.dropFirst(), sections: Set<String> = ["world", "uk-news", "politics", "business", "us-news", "australia-news", "technology", "science", "environment", "society", "law", "media", "education", "global-development", "sport", "football", "money"]
        guard link.host()?.hasSuffix("theguardian.com") == true else { return true }
        return sections.contains(path.first ?? "") && !title.contains(" | ") && !path.contains { ["picture", "gallery", "ng-interactive", "audio", "video", "commentisfree"].contains($0) } && !tags.contains { ["Features", "Comment", "Opinion", "Newsletters"].contains($0) }
    }

    /// How well it fits what was asked about: 0 if any of the words is missing.
    func fit(_ words: [String]) -> Int {
        let t = Self.words(title), g = Self.words(tags.joined(separator: " ")), a = Self.words(about)
        var total = 0
        for w in words {
            func has(_ list: [String]) -> Bool { list.contains { $0 == w || w.count > 3 && ($0 == w + "s" || $0 + "s" == w || $0 == w + "n" || $0 == w + "ian") } }
            let n = (has(t) ? 4 : 0) + (has(g) ? 3 : 0) + (has(a) ? 1 : 0)
            if n == 0 { return 0 }
            total += n
        }
        return total
    }
    static func words(_ s: String) -> [String] { WeatherPlace.fold(s.replacingOccurrences(of: "'s", with: " ").replacingOccurrences(of: "’s", with: " ")).split(separator: " ").map(String.init) }

    private static let dull: Set<String> = ["the", "a", "an", "in", "on", "of", "and", "to", "for", "with", "at", "about", "is", "are", "news", "latest", "today"]
    private static let same: [String: String] = ["usa": "us", "america": "us", "britain": "uk", "ai": "ai"]
    /// The stories about something, the closest and newest first. Done on the Mac, so what's asked about is never sent.
    public static func find(_ topic: String, in all: [Story], now: Date, most: Int = 6) -> [Story] {
        let wanted = words(topic).filter { !dull.contains($0) }.map { same[$0] ?? $0 }
        guard !wanted.isEmpty else { return [] }
        let hits = all.map { ($0, $0.fit(wanted)) }.filter { $0.1 > 0 }
        // A mention in passing only counts when nothing is really about it.
        let best = hits.map(\.1).max() ?? 0, floor = best >= 3 * wanted.count ? 3 * wanted.count : 1
        func rank(_ s: Story, _ n: Int) -> Double { Double(n) / Double(wanted.count) - max(0, now.timeIntervalSince(s.date)) / 86400 * 1.5 }
        return Array(unique(hits.filter { $0.1 >= floor }.sorted { rank($0.0, $0.1) > rank($1.0, $1.1) }.map(\.0)).prefix(most))
    }
    /// The same story can be in several sections.
    public static func unique(_ all: [Story]) -> [Story] { var seen: Set<String> = []; return all.filter { seen.insert($0.link.absoluteString).inserted && seen.insert(WeatherPlace.fold($0.title)).inserted } }

    // MARK: Reading a feed

    public static func list(_ data: Data, source: String) -> [Story]? {
        let reader = Reader(source: source), parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false; parser.delegate = reader
        // A feed cut short still has good stories in it.
        return parser.parse() || !reader.found.isEmpty ? reader.found : nil
    }

    private final class Reader: NSObject, XMLParserDelegate {
        let source: String
        var found: [Story] = [], isInItem = false, text = "", title = "", about = "", link = "", date = "", tags: [String] = []
        let dates = DateFormatter()
        init(source: String) { self.source = source; dates.locale = Locale(identifier: "en_US_POSIX"); dates.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z" }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            text = ""
            if name == "item" { isInItem = true; title = ""; about = ""; link = ""; date = ""; tags = [] }
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
        func parser(_ parser: XMLParser, foundCDATA block: Data) { text += String(decoding: block, as: UTF8.self) }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            guard isInItem else { return }
            switch name {
            case "title": title = Story.plain(text)
            case "description": about = Story.plain(text)
            case "link": link = text.trimmingCharacters(in: .whitespacesAndNewlines)
            case "pubDate": date = text.trimmingCharacters(in: .whitespacesAndNewlines)
            case "category": tags.append(text)
            case "item":
                isInItem = false
                // Only ordinary web links, as these get opened.
                if !title.isEmpty, let url = URL(string: link), url.scheme == "https", url.host() != nil, let day = dates.date(from: date.replacingOccurrences(of: "GMT", with: "+0000")) { found.append(Story(title: title, about: about, link: url, date: day, tags: tags, source: source)) }
            default: break
            }
        }
    }

    /// Without the web page formatting.
    static func plain(_ html: String) -> String {
        var t = html.replacingOccurrences(of: #"</p>|<br\s*/?>|</li>"#, with: " ", options: .regularExpression).replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
        for (code, letter) in [("&nbsp;", " "), ("&quot;", "\""), ("&apos;", "'"), ("&#39;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&")] { t = t.replacingOccurrences(of: code, with: letter) }
        return t.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// A request such as "news", "tech news" or "what's the latest on Ukraine?".
public struct NewsPhrase: Equatable, Sendable {
    public enum Section: String, CaseIterable, Sendable {
        case top, world, politics, business, technology, science, environment, sport, football, culture, us, money, film, music
        public var name: String { switch self { case .top: "Top stories"; case .us: "US news"; default: rawValue.capitalized } }
        var words: String {
            switch self {
            case .top: "top|breaking|main|latest|todays|uk|british|national"
            case .world: "world|international|global|foreign"
            case .politics: "politics|political|westminster"
            case .business: "business|economy|economic|financial|finance|markets?|stock market"
            case .technology: "tech|technology"
            case .science: "science|space|scientific"
            case .environment: "environment|environmental|climate|climate change"
            case .sport: "sports?|sporting"
            case .football: "football|soccer|transfer"
            case .culture: "culture|entertainment|arts|celebrity|tv|showbiz"
            case .us: "us|usa|american|america"
            case .money: "money|personal finance"
            case .film: "films?|movies?|cinema"
            case .music: "music"
            }
        }
    }
    public var section: Section, topic: String
    public init(_ section: Section = .top, topic: String = "") { self.section = section; self.topic = topic }

    public static func read(_ text: String, always: Bool = false) -> NewsPhrase? {
        let plain = text.replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: CharacterSet(charactersIn: " \t\n?!.")), t = plain.lowercased().replacingOccurrences(of: "'s", with: "s")
        guard !t.isEmpty, t.count < 80, !t.contains("\n") else { return nil }
        func ask(_ p: String) -> [String]? { QuickPhrase.groups("^(?:" + p + ")$", t) }
        let word = "(?:news|headlines|news headlines|news stories)", tail = "(?: (?:today|now|right now|please|this morning|tonight|this week))?"
        let lead = "(?:(?:show|get|give|read) me |what(?:s| is| are) |whats? )?(?:the )?(?:all the )?(?:latest |todays |breaking |recent |top |current )*"
        if ask(lead + "(?:news|headlines|news headlines|top stories|news stories)" + tail) != nil || ask("(?:whats|what is|anything) (?:in|on) the news" + tail) != nil || ask("whats (?:happening|going on) in the world" + tail) != nil { return .init(.top) }
        func subject(_ s: String) -> NewsPhrase? {
            let s = s.hasPrefix("the ") ? String(s.dropFirst(4)) : s
            for section in Section.allCases where QuickPhrase.groups("^(?:" + section.words + ")$", s) != nil { return .init(section) }
            // Someone's own news, or good news, isn't in the papers.
            guard s.count > 1, s.split(separator: " ").count < 6, QuickPhrase.groups(#"\b(?:my|our|your|his|her|their|good|bad|great|big|fake|old|no|any|some|sad|happy|exciting|baby|family|share|tell|send|write|post|email|call|text|ask|check|watch|read|buy|remind|discuss|deliver|break|record|at|by|before|after|tomorrow|every)\b|\d(?:am|pm)|\d:\d"#, s) == nil else { return nil }
            // Taken from what was typed, to keep its capitals.
            let shown = plain.range(of: s, options: .caseInsensitive).map { String(plain[$0]) } ?? s
            return .init(topic: shown)
        }
        if let g = ask(lead + word + " (?:about|on|from|for|in|regarding) (.+?)" + tail) { return subject(g[0]) }
        if let g = ask("(?:whats|what is) (?:the latest|new|happening|going on) (?:on|with|in|about|from) (.+?)" + tail) { return subject(g[0]) }
        if let g = ask("(?:the )?latest (?:on|about|from) (.+?)" + tail) { return subject(g[0]) }
        if let g = ask(lead + "(.+?) " + word + tail) { return subject(g[0]) }
        return always ? subject(t) ?? .init(topic: plain) : nil
    }
}
