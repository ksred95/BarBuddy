import Foundation

/// The football competitions BarBuddy knows, all from OpenLigaDB, which is free, open and kept up by volunteers.
public enum League: String, Codable, Sendable, CaseIterable {
    case premier, champions, europa, conference, bundesliga, bundesliga2, liga3, germanCup, eredivisie

    public var name: String {
        switch self {
        case .premier: "Premier League"
        case .champions: "Champions League"
        case .europa: "Europa League"
        case .conference: "Conference League"
        case .bundesliga: "Bundesliga"
        case .bundesliga2: "2. Bundesliga"
        case .liga3: "3. Liga"
        case .germanCup: "German Cup"
        case .eredivisie: "Eredivisie"
        }
    }
    /// The service's own name for it, which for some has the year in.
    public func code(_ season: Int) -> String {
        switch self {
        case .premier: "pl"
        case .champions: "ucl"
        case .europa: "uel\(season)"
        case .conference: "uecl\(season)"
        case .bundesliga: "bl1"
        case .bundesliga2: "bl2"
        case .liga3: "bl3"
        case .germanCup: "dfb"
        case .eredivisie: "ere"
        }
    }
    static let european: [League] = [.champions, .europa, .conference]
    /// How many rounds count towards its table, or nil for a straight knockout.
    var tableRounds: Int? { switch self { case .germanCup: nil; case .champions, .europa: 8; case .conference: 6; default: 99 } }
    public var hasTable: Bool { tableRounds != nil }
    /// Seasons are named by the year they start in, and change over in July.
    public static func season(_ now: Date) -> Int {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: now)
        return c.month! >= 7 ? c.year! : c.year! - 1
    }
}

public struct Team: Codable, Hashable, Sendable, Identifiable {
    public var id: Int, name: String
    public init(id: Int, name: String) { self.id = id; self.name = name }
}

public struct Goal: Codable, Equatable, Sendable {
    public var minute: Int?
    public var scorer: String
    public var isHome: Bool, isPenalty: Bool, isOwn: Bool
    public var words: String { [scorer.isEmpty ? "Goal" : scorer, minute.map { "\($0)’" } ?? "", isPenalty ? "(pen)" : "", isOwn ? "(own goal)" : ""].filter { !$0.isEmpty }.joined(separator: " ") }
}

public struct Match: Codable, Equatable, Sendable, Identifiable {
    public var id: Int, league: League, round: Int, kickoff: Date, home: Team, away: Team
    public var isFinished: Bool
    public var homeScore: Int?, awayScore: Int?
    public var goals: [Goal]
    /// Whether the half-time score is in, and when anyone last changed anything.
    public var hasHalfTime: Bool
    public var changed: Date?

    public enum State: Equatable, Sendable { case upcoming, live, finished, unknown }
    public func state(_ now: Date) -> State {
        if isFinished { return homeScore == nil ? .unknown : .finished }
        if now < kickoff { return .upcoming }
        // Extra time and penalties can take a match close to three hours.
        return now.timeIntervalSince(kickoff) < 3 * 3600 ? .live : .unknown
    }
    /// The volunteers may not have started on it yet, in which case nil says more than 0–0 would.
    public var liveScore: (home: Int, away: Int)? {
        if let homeScore, let awayScore { return (homeScore, awayScore) }
        return changed.map { $0 >= kickoff } == true ? (0, 0) : nil
    }
    /// Worked out from the kick-off, as the service has no match clock.
    public func clock(_ now: Date) -> String {
        let m = Int(now.timeIntervalSince(kickoff) / 60)
        if m < 46 { return "about \(max(1, m))’" }
        if m < 50, !hasHalfTime { return "about 45’" }
        if m < 63 { return "around half-time" }
        if m < 109 { return "about \(min(90, m - 17))’" }
        return "near full time"
    }
    public func has(_ team: Team) -> Bool { home.id == team.id || away.id == team.id }
    public func other(_ team: Team) -> Team { home.id == team.id ? away : home }
    public enum Outcome: String, Sendable { case won = "W", drew = "D", lost = "L" }
    public func outcome(for team: Team) -> Outcome? {
        guard isFinished, let homeScore, let awayScore else { return nil }
        let (us, them) = home.id == team.id ? (homeScore, awayScore) : (awayScore, homeScore)
        return us > them ? .won : us < them ? .lost : .drew
    }

    // MARK: Reading the service's reply

    public static func list(_ data: Data, league: League) -> [Match]? {
        struct Side: Decodable { var teamId: Int, teamName: String? }
        struct Result: Decodable { var resultTypeID: Int?, pointsTeam1: Int?, pointsTeam2: Int? }
        struct Score: Decodable { var goalID: Int?, scoreTeam1: Int?, scoreTeam2: Int?, matchMinute: Int?, goalGetterName: String?, isPenalty: Bool?, isOwnGoal: Bool? }
        struct Round: Decodable { var groupOrderID: Int? }
        struct Item: Decodable { var matchID: Int, matchDateTimeUTC: String?, team1: Side?, team2: Side?, matchIsFinished: Bool?, matchResults: [Result]?, goals: [Score]?, group: Round?, lastUpdateDateTime: String? }
        guard let items = try? JSONDecoder().decode([Item].self, from: data) else { return nil }
        let utc = ISO8601DateFormatter(), german = DateFormatter()
        german.locale = Locale(identifier: "en_US_POSIX"); german.timeZone = TimeZone(identifier: "Europe/Berlin"); german.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return items.compactMap { i in
            guard let start = i.matchDateTimeUTC.flatMap(utc.date), let a = i.team1, let b = i.team2 else { return nil }
            var goals: [Goal] = [], before = (0, 0)
            let inOrder = (i.goals ?? []).sorted { (($0.scoreTeam1 ?? 0) + ($0.scoreTeam2 ?? 0), $0.goalID ?? 0) < (($1.scoreTeam1 ?? 0) + ($1.scoreTeam2 ?? 0), $1.goalID ?? 0) }
            for g in inOrder {
                let now = (g.scoreTeam1 ?? before.0, g.scoreTeam2 ?? before.1)
                goals.append(Goal(minute: g.matchMinute.flatMap { (1...130).contains($0) ? $0 : nil }, scorer: (g.goalGetterName ?? "").trimmingCharacters(in: .whitespaces), isHome: now.0 > before.0, isPenalty: g.isPenalty ?? false, isOwn: g.isOwnGoal ?? false))
                before = now
            }
            // While it's on, the running score is the last goal's, which can be ahead of the half-time one.
            let isOver = i.matchIsFinished ?? false, results = i.matchResults ?? []
            let final = results.max { ($0.resultTypeID ?? 0) < ($1.resultTypeID ?? 0) }
            var score: (Int, Int)? = final.flatMap { r in r.pointsTeam1.flatMap { x in r.pointsTeam2.map { (x, $0) } } }
            if !isOver, !goals.isEmpty, before.0 + before.1 >= (score.map { $0.0 + $0.1 } ?? 0) { score = before }
            return Match(id: i.matchID, league: league, round: i.group?.groupOrderID ?? 0, kickoff: start, home: Team(id: a.teamId, name: TeamName.tidy(a.teamName ?? "To be decided")), away: Team(id: b.teamId, name: TeamName.tidy(b.teamName ?? "To be decided")),
                         isFinished: isOver, homeScore: score?.0, awayScore: score?.1, goals: goals, hasHalfTime: results.contains { $0.resultTypeID == 1 }, changed: i.lastUpdateDateTime.flatMap { german.date(from: String($0.prefix(19))) })
        }
    }
}

public struct LeagueRow: Equatable, Sendable, Identifiable {
    public var place: Int, team: Team, played = 0, won = 0, drawn = 0, lost = 0, scored = 0, conceded = 0
    public var id: Int { team.id }
    public var points: Int { won * 3 + drawn }
    public var difference: Int { scored - conceded }

    /// Worked out from the results. Points taken off a club as a punishment aren't in them.
    public static func table(_ matches: [Match], _ league: League) -> [LeagueRow] {
        guard let rounds = league.tableRounds else { return [] }
        var rows: [Int: LeagueRow] = [:]
        for m in matches where m.league == league && m.round <= rounds {
            for t in [m.home, m.away] where rows[t.id] == nil { rows[t.id] = LeagueRow(place: 0, team: t) }
            guard m.isFinished, let h = m.homeScore, let a = m.awayScore else { continue }
            for (t, us, them) in [(m.home.id, h, a), (m.away.id, a, h)] {
                rows[t]!.played += 1; rows[t]!.scored += us; rows[t]!.conceded += them
                if us > them { rows[t]!.won += 1 } else if us == them { rows[t]!.drawn += 1 } else { rows[t]!.lost += 1 }
            }
        }
        return rows.values.sorted { ($0.points, $0.difference, $0.scored, $1.team.name) > ($1.points, $1.difference, $1.scored, $0.team.name) }.enumerated().map { var r = $1; r.place = $0 + 1; return r }
    }
}

/// Everything known about one team, from every competition it's in.
public struct TeamSheet: Sendable {
    public var team: Team, live: Match?, last: Match?, next: Match?, results: [Match], fixtures: [Match], form: [Match.Outcome], league: League?, table: [LeagueRow]
    public var row: LeagueRow? { table.first { $0.team.id == team.id } }

    public init(_ team: Team, _ all: [Match], now: Date) {
        self.team = team
        let mine = all.filter { $0.has(team) }.sorted { $0.kickoff < $1.kickoff }
        live = mine.last { $0.state(now) == .live }
        results = mine.filter { $0.state(now) == .finished }.reversed()
        fixtures = mine.filter { $0.state(now) == .upcoming }
        last = results.first; next = fixtures.first
        form = results.prefix(5).compactMap { $0.outcome(for: team) }.reversed()
        // Its own country's league, if that's one of the ones here.
        league = [.premier, .bundesliga, .bundesliga2, .liga3, .eredivisie, .champions, .europa, .conference].first { l in mine.contains { $0.league == l } }
        table = league.map { LeagueRow.table(all, $0) } ?? []
    }
}

/// Turns the service's German names into the ones used in English, and understands what people call each team.
public enum TeamName {
    private static let english: [String: String] = [
        "FC Bayern München": "Bayern Munich", "1. FC Köln": "Cologne", "Inter Mailand": "Inter Milan", "AC Mailand": "AC Milan", "AS Rom": "Roma", "Lazio Rom": "Lazio", "SSC Napoli": "Napoli", "FC Brügge": "Club Brugge", "Slavia Prag": "Slavia Prague", "Sparta Prag": "Sparta Prague",
        "AEK Athen": "AEK Athens", "Paris St. Germain": "Paris Saint-Germain", "Paris Saint-Germain": "Paris Saint-Germain", "Atletico Madrid": "Atlético Madrid", "Feyenoord Rotterdam": "Feyenoord", "Galatasaray Istanbul": "Galatasaray", "Fenerbahçe SK": "Fenerbahçe", "Juventus Turin": "Juventus", "FC Kopenhagen": "Copenhagen",
        "Borussia Mönchengladbach": "Mönchengladbach", "Ajax Amsterdam": "Ajax", "FK Bodö/Glimt": "Bodø/Glimt", "Bayer 04 Leverkusen": "Bayer Leverkusen", "SV Werder Bremen": "Werder Bremen", "1. FSV Mainz 05": "Mainz", "FC Schalke 04": "Schalke", "1. FC Nürnberg": "Nuremberg", "Eintracht Frankfurt": "Eintracht Frankfurt",
        "Roter Stern Belgrad": "Red Star Belgrade", "Dynamo Kiew": "Dynamo Kyiv", "Dinamo Zagreb": "Dinamo Zagreb", "Olympiakos Piräus": "Olympiacos", "Sporting CP": "Sporting CP", "Benfica Lissabon": "Benfica", "SL Benfica": "Benfica", "1. FC Union Berlin": "Union Berlin", "TSG Hoffenheim": "Hoffenheim"]

    public static func tidy(_ raw: String) -> String {
        let name = raw.trimmingCharacters(in: .whitespaces)
        if let known = english[name] { return known }
        var words = name.split(separator: " ").map(String.init)
        let extras: Set<String> = ["FC", "AFC", "F.C.", "CF", "SC"]
        // "AFC Bournemouth" keeps its letters, as that's its name in English.
        if name.hasPrefix("AFC ") { return name }
        if words.count > 1, extras.contains(words.last!) { words.removeLast() }
        if words.count > 1, extras.contains(words[0]) || words[0] == "1." { words.removeFirst(); if words.count > 1, extras.contains(words[0]) { words.removeFirst() } }
        return words.joined(separator: " ")
    }

    // What people type, matched to the tidy name. The first list is plain enough by itself; the second needs a word like "score" beside it.
    private static let plain: [String: String] = [
        "man utd": "Manchester United", "man united": "Manchester United", "man u": "Manchester United", "manchester utd": "Manchester United", "mufc": "Manchester United", "man city": "Manchester City", "mcfc": "Manchester City", "spurs": "Tottenham Hotspur", "tottenham": "Tottenham Hotspur", "coys": "Tottenham Hotspur",
        "gunners": "Arsenal", "afc arsenal": "Arsenal", "nottm forest": "Nottingham Forest", "notts forest": "Nottingham Forest", "nottingham forest": "Nottingham Forest", "crystal palace": "Crystal Palace", "aston villa": "Aston Villa", "newcastle united": "Newcastle United", "newcastle utd": "Newcastle United", "leeds united": "Leeds United", "leeds utd": "Leeds United",
        "brighton and hove albion": "Brighton & Hove Albion", "bayern": "Bayern Munich", "bayern munchen": "Bayern Munich", "bayern munich": "Bayern Munich", "bvb": "Borussia Dortmund", "leverkusen": "Bayer Leverkusen", "psg": "Paris Saint-Germain", "paris saint germain": "Paris Saint-Germain", "paris st germain": "Paris Saint-Germain", "barca": "Barcelona", "atletico": "Atlético Madrid", "atletico madrid": "Atlético Madrid",
        "inter milan": "Inter Milan", "psv": "PSV Eindhoven", "werder bremen": "Werder Bremen", "schalke": "Schalke", "gladbach": "Mönchengladbach", "hsv": "Hamburger SV", "real madrid": "Real Madrid", "man utd fc": "Manchester United", "gala": "Galatasaray"]
    private static let vague: [String: String] = [
        "united": "Manchester United", "city": "Manchester City", "forest": "Nottingham Forest", "palace": "Crystal Palace", "villa": "Aston Villa", "newcastle": "Newcastle United", "leeds": "Leeds United", "brighton": "Brighton & Hove Albion", "bournemouth": "AFC Bournemouth", "hull": "Hull City", "coventry": "Coventry City", "ipswich": "Ipswich Town", "wolves": "Wolverhampton Wanderers", "west ham": "West Ham United", "hammers": "West Ham United",
        "dortmund": "Borussia Dortmund", "frankfurt": "Eintracht Frankfurt", "leipzig": "RB Leipzig", "stuttgart": "VfB Stuttgart", "wolfsburg": "VfL Wolfsburg", "hamburg": "Hamburger SV", "bremen": "Werder Bremen", "freiburg": "Freiburg", "inter": "Inter Milan", "madrid": "Real Madrid", "paris": "Paris Saint-Germain", "sporting": "Sporting CP", "ajax": "Ajax", "lille": "Lille OSC", "lens": "RC Lens", "rome": "Roma", "munich": "Bayern Munich"]
    /// Clubs known before anything has been fetched.
    private static let usual = ["Arsenal", "Aston Villa", "AFC Bournemouth", "Brentford", "Brighton & Hove Albion", "Chelsea", "Coventry City", "Crystal Palace", "Everton", "Fulham", "Hull City", "Ipswich Town", "Leeds United", "Liverpool", "Manchester City", "Manchester United", "Newcastle United", "Nottingham Forest", "Sunderland", "Tottenham Hotspur",
        "Bayern Munich", "Borussia Dortmund", "Bayer Leverkusen", "RB Leipzig", "Eintracht Frankfurt", "VfB Stuttgart", "Mönchengladbach", "Werder Bremen", "Union Berlin", "Schalke", "Hamburger SV", "Hoffenheim", "Mainz", "Augsburg", "Cologne", "Freiburg", "Real Madrid", "Barcelona", "Atlético Madrid", "Villarreal", "Real Betis", "Paris Saint-Germain", "Inter Milan", "Napoli", "Roma",
        "Porto", "Sporting CP", "PSV Eindhoven", "Feyenoord", "Ajax", "Galatasaray", "Fenerbahçe", "Lille OSC", "RC Lens", "Club Brugge", "Shakhtar Donetsk", "Slavia Prague"]
    /// These are also places or ordinary words, so by themselves they may not mean the club.
    private static let alsoWords: Set<String> = ["porto", "roma", "napoli", "barcelona", "cologne", "mainz", "augsburg", "freiburg", "copenhagen", "nuremberg", "viking", "sabah", "ajax", "sunderland", "liverpool", "como", "utrecht", "groningen", "twente", "essen", "aachen", "rostock", "magdeburg", "hannover", "kiel", "lens", "lille", "stuttgart", "sion", "genk", "gent", "celta", "nice"]

    /// The club meant, and whether the words could mean nothing else. `known` are the clubs fetched so far.
    public static func find(_ typed: String, known: [String] = []) -> (name: String, isPlain: Bool)? {
        var t = WeatherPlace.fold(typed.replacingOccurrences(of: "&", with: " and "))
        if t.hasSuffix(" fc") { t = String(t.dropLast(3)) }
        guard t.count > 1 else { return nil }
        if let name = plain[t] { return (name, true) }
        for name in known + usual where WeatherPlace.fold(name.replacingOccurrences(of: "&", with: " and ")) == t { return (name, !alsoWords.contains(t)) }
        if let name = vague[t] { return (name, false) }
        return nil
    }
}

/// A request such as "arsenal", "man utd fixtures" or "premier league table".
public struct SportPhrase: Equatable, Sendable {
    public enum Subject: Equatable, Sendable { case team(String), league(League), today, unknown(String) }
    public enum Focus: String, Sendable, CaseIterable { case overview, fixtures, results, table }
    public var subject: Subject, focus: Focus
    public init(_ subject: Subject, _ focus: Focus = .overview) { self.subject = subject; self.focus = focus }

    /// The competitions to fetch for it.
    public func leagues(_ home: League?) -> [League] {
        switch subject {
        case .league(let l): [l]
        case .today: [.premier, .champions, .europa, .conference]
        case .unknown: []
        // Where it plays isn't known until something's been fetched, so look everywhere it could be.
        case .team: switch home {
            case .premier: [.premier] + League.european
            case .bundesliga, .bundesliga2, .liga3: [home!, .germanCup] + League.european
            case .eredivisie: [.eredivisie] + League.european
            default: League.allCases
            }
        }
    }

    private static let leagueNames: [(String, League)] = [("premier league|premiership|prem|epl", .premier), ("champions league|ucl", .champions), ("europa league|uel", .europa), ("conference league", .conference), ("2 bundesliga|bundesliga 2|second bundesliga", .bundesliga2), ("bundesliga|german league", .bundesliga), ("3 liga", .liga3), ("dfb pokal|german cup", .germanCup), ("eredivisie|dutch league", .eredivisie)]
    private static let table = "league table|table|standings|position|league position|points", fixtures = "fixtures?|fixture list|schedule|next (?:game|match|fixture)|upcoming (?:games|matches|fixtures)", results = "results?|last (?:game|match|result)|previous (?:results|games|matches)|recent (?:results|games|matches)|form"
    private static let overview = "live scores?|scores?|live|game|match|football|goals?|goalscorers|scorers|latest scores?|scoreline|kick ?off(?: time)?"

    /// `always` is for Sport mode, where a name is enough whatever else it could mean.
    public static func read(_ text: String, always: Bool = false, known: [String] = []) -> SportPhrase? {
        let t = WeatherPlace.fold(text.replacingOccurrences(of: "&", with: " and ").replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "who's", with: "whos", options: .caseInsensitive).replacingOccurrences(of: "'s", with: "").replacingOccurrences(of: ".", with: " "))
        guard !t.isEmpty, t.count < 70 else { return nil }
        func ask(_ p: String) -> [String]? { QuickPhrase.groups("^(?:" + p + ")$", t) }
        let lead = "(?:(?:show|get|check) (?:me )?|whats? (?:is |are |was |were )?|when (?:is |are )?|hows? )?(?:the )?(?:current |latest |todays )?", tail = "(?: (?:today|tonight|now|right now|please|yesterday|last night))?"

        if ask(lead + "(?:football|live|live football|todays football|soccer)(?: scores?| results?| matches| games)" + tail) != nil || ask("(?:whos|who is) playing (?:today|tonight)|football (?:today|tonight)|(?:any )?football on (?:today|tonight)") != nil { return .init(.today) }
        for (names, league) in leagueNames {
            for (words, focus) in [(table, Focus.table), (fixtures, .fixtures), (results, .results), (overview + "|games|matches", .overview)] where ask(lead + "(?:" + names + ") (?:" + words + ")" + tail) != nil || ask(lead + "(?:" + words + ") (?:in|for|of) (?:the )?(?:" + names + ")" + tail) != nil { return .init(.league(league), focus) }
            if ask("(?:who is|whos) (?:top of|winning|leading) (?:the )?(?:" + names + ")") != nil { return .init(.league(league), .table) }
            if ask("(?:the )?(?:" + names + ")") != nil { return .init(.league(league)) }
        }
        func team(_ name: String, _ focus: Focus, needsPlain: Bool = false) -> SportPhrase? {
            guard let hit = TeamName.find(name.hasPrefix("the ") ? String(name.dropFirst(4)) : name, known: known), hit.isPlain || !needsPlain || always else { return nil }
            return .init(.team(hit.name), focus)
        }
        if let p = team(t, .overview, needsPlain: true) { return p }
        for (words, focus) in [(table, Focus.table), (fixtures, .fixtures), (results, .results), (overview, .overview)] {
            if let g = ask(lead + "(.+?) (?:" + words + ")" + tail), let p = team(g[0], focus) { return p }
            if let g = ask(lead + "(?:" + words + ") (?:for|of) (.+?)" + tail), let p = team(g[0], focus) { return p }
        }
        for (pattern, focus) in [("(?:did|have) (.+?) (?:win|won|lose|lost|draw|drawn|play)", Focus.overview), ("(?:are|is) (.+?) (?:winning|losing|playing|drawing)", .overview), ("(?:how|what) (?:did|have) (.+?) (?:get on|do|done|got on)", .overview), ("how are (.+?) (?:doing|getting on)", .overview),
                                 ("(?:who|whos|who has|who) (?:scored|scoring) for (.+?)", .overview), ("(?:when|what time|who) (?:do|does|are|is) (.+?) (?:play|playing|play next|playing next|kick off)", .fixtures), ("where (?:are|is) (.+?) in the (?:league|table|league table)", .table)] {
            if let g = ask(pattern + tail), let p = team(g[0], focus) { return p }
        }
        // One team against another shows the first, whose next match it may well be.
        if let g = ask(lead + "(.+?) (?:vs?|versus|against) (.+?)(?: (?:score|result|live|match|game))?" + tail), TeamName.find(g[1], known: known) != nil, let p = team(g[0], .overview) { return p }
        if always { return .init(.unknown(text.trimmingCharacters(in: .whitespaces))) }
        if let g = ask("(.+?) (?:fc )?(?:fixtures|fixture list|league table|football scores?|football results?)" + tail), g[0].split(separator: " ").count < 4 { return .init(.unknown(g[0])) }
        return nil
    }
}
