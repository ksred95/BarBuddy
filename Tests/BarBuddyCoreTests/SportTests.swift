import Foundation
import Testing
@testable import BarBuddyCore

struct SportTests {
    private let kickoff = ISO8601DateFormatter().date(from: "2026-12-27T14:00:00Z")!

    @Test(arguments: [("arsenal", "Arsenal", SportPhrase.Focus.overview), ("Arsenal FC", "Arsenal", .overview), ("man utd fixtures", "Manchester United", .fixtures), ("spurs", "Tottenham Hotspur", .overview), ("what's the arsenal score?", "Arsenal", .overview), ("did chelsea win", "Chelsea", .overview), ("Liverpool results", "Liverpool", .results), ("leeds score", "Leeds United", .overview),
                      ("when do arsenal play next?", "Arsenal", .fixtures), ("arsenal league table", "Arsenal", .table), ("who scored for chelsea", "Chelsea", .overview), ("bayern munich form", "Bayern Munich", .results), ("Arsenal vs Chelsea", "Arsenal", .overview), ("how did everton get on yesterday", "Everton", .overview), ("Brighton & Hove Albion", "Brighton & Hove Albion", .overview), ("are fulham winning", "Fulham", .overview), ("next game for villa", "Aston Villa", .fixtures), ("arsenal’s next match", "Arsenal", .fixtures)])
    func readsTeams(_ typed: String, _ team: String, _ focus: SportPhrase.Focus) { #expect(SportPhrase.read(typed) == SportPhrase(.team(team), focus)) }

    @Test func readsLeagues() {
        #expect(SportPhrase.read("premier league table") == .init(.league(.premier), .table)); #expect(SportPhrase.read("Champions League") == .init(.league(.champions)))
        #expect(SportPhrase.read("premier league fixtures today") == .init(.league(.premier), .fixtures)); #expect(SportPhrase.read("who's top of the premier league?") == .init(.league(.premier), .table))
        #expect(SportPhrase.read("football scores") == .init(.today)); #expect(SportPhrase.read("live scores") == .init(.today)); #expect(SportPhrase.read("wrexham fixtures") == .init(.unknown("wrexham")))
    }

    @Test(arguments: ["watch arsenal match tomorrow", "arsenal game saturday 3pm", "buy arsenal tickets", "liverpool", "leeds", "paris", "city", "united", "villa", "book a table", "test results", "table", "score", "dinner in brighton", "football with sam at 6", "football", "match", "set the table", "exam results", "nice", "inter", "table for 4", "pick up results", "liverpool trip", "hull meeting", "game", "credit score"])
    func leavesOtherThingsAlone(_ typed: String) { #expect(SportPhrase.read(typed) == nil) }

    @Test func aNameIsEnoughInSportMode() {
        #expect(SportPhrase.read("liverpool", always: true) == .init(.team("Liverpool"))); #expect(SportPhrase.read("Lakers", always: true) == .init(.unknown("Lakers")))
        #expect(SportPhrase.read("Wrexham", known: ["Wrexham"]) == .init(.team("Wrexham")))
    }

    @Test func tidiesNames() {
        for (raw, name) in [("FC Arsenal", "Arsenal"), ("Chelsea FC", "Chelsea"), ("Brentford F.C.", "Brentford"), ("AFC Bournemouth", "AFC Bournemouth"), ("FC Bayern München", "Bayern Munich"), ("SSC Napoli ", "Napoli"), ("Manchester United FC", "Manchester United"), ("Villarreal CF", "Villarreal"), ("1. FC Magdeburg", "Magdeburg")] { #expect(TeamName.tidy(raw) == name) }
    }

    private func reply(_ finished: Bool, _ results: String, _ goals: String, changed: String = "2026-12-27T15:52:45.83", id: Int = 1, home: String = "Coventry City", away: String = "Chelsea FC", start: String = "2026-12-27T14:00:00Z") -> String {
        #"{"matchID":\#(id),"matchDateTimeUTC":"\#(start)","group":{"groupOrderID":17},"lastUpdateDateTime":"\#(changed)","matchIsFinished":\#(finished),"matchResults":[\#(results)],"goals":[\#(goals)],"team1":{"teamId":\#(home.count),"teamName":"\#(home)"},"team2":{"teamId":\#(100 + away.count),"teamName":"\#(away)"}}"#
    }
    private func match(_ s: String) -> Match { Match.list(Data("[\(s)]".utf8), league: .premier)![0] }

    @Test func followsALiveMatch() {
        let first = #"{"goalID":1,"scoreTeam1":0,"scoreTeam2":1,"matchMinute":7,"goalGetterName":"João Pedro","isPenalty":false,"isOwnGoal":false}"#, second = #"{"goalID":2,"scoreTeam1":1,"scoreTeam2":1,"matchMinute":null,"goalGetterName":null,"isPenalty":true,"isOwnGoal":false}"#
        let m = match(reply(false, #"{"resultTypeID":1,"pointsTeam1":0,"pointsTeam2":1}"#, second + "," + first))
        #expect(m.state(kickoff.addingTimeInterval(3600)) == .live && m.homeScore == 1 && m.awayScore == 1)
        #expect(m.goals.map(\.words) == ["João Pedro 7’", "Goal (pen)"] && m.goals.map(\.isHome) == [false, true])
        #expect(m.clock(kickoff.addingTimeInterval(600)) == "about 10’" && m.clock(kickoff.addingTimeInterval(55 * 60)) == "around half-time" && m.clock(kickoff.addingTimeInterval(77 * 60)) == "about 60’" && m.clock(kickoff.addingTimeInterval(115 * 60)) == "near full time")
        #expect(m.state(kickoff.addingTimeInterval(-60)) == .upcoming && m.state(kickoff.addingTimeInterval(4 * 3600)) == .unknown)
    }

    @Test func saysNothingWhenNobodyHasStarted() {
        // Last touched at 13:56 in London, before kick-off.
        #expect(match(reply(false, "", "", changed: "2026-12-27T14:56:16.367")).liveScore == nil)
        #expect(match(reply(false, "", "")).liveScore?.home == 0)
    }

    @Test func worksOutTablesAndForm() {
        func done(_ id: Int, _ h: Int, _ a: Int, _ day: String) -> String { reply(true, #"{"resultTypeID":1,"pointsTeam1":0,"pointsTeam2":0},{"resultTypeID":2,"pointsTeam1":\#(h),"pointsTeam2":\#(a)}"#, "", id: id, start: "2026-12-\(day)T14:00:00Z") }
        let all = Match.list(Data("[\(done(1, 2, 0, "01")),\(done(2, 1, 1, "08")),\(done(3, 0, 3, "15")),\(reply(false, "", "", id: 4, start: "2027-01-02T15:00:00Z"))]".utf8), league: .premier)!
        let table = LeagueRow.table(all, .premier)
        #expect(table.map(\.team.name) == ["Chelsea", "Coventry City"] && table.map(\.points) == [4, 4] && table[0].difference == 1 && table[0].played == 3)
        let sheet = TeamSheet(all[0].home, all, now: kickoff)
        #expect(sheet.form == [.won, .drew, .lost] && sheet.next?.id == 4 && sheet.last?.id == 3 && sheet.live == nil && sheet.row?.place == 2 && sheet.league == .premier)
        #expect(LeagueRow.table(all, .germanCup).isEmpty && Match.list(Data("{}".utf8), league: .premier) == nil)
    }

    // MARK: News

    @Test(arguments: [("news", NewsPhrase.Section.top, ""), ("what's in the news?", .top, ""), ("latest headlines", .top, ""), ("tech news", .technology, ""), ("sports news", .sport, ""), ("world news today", .world, ""), ("news about Ukraine", .top, "Ukraine"), ("what's the latest on climate change", .environment, ""), ("Arsenal news", .top, "Arsenal"), ("What’s happening in Gaza?", .top, "Gaza"), ("latest on the budget", .top, "budget"), ("Taylor Swift news", .top, "Taylor Swift"), ("breaking news", .top, "")])
    func readsNews(_ typed: String, _ section: NewsPhrase.Section, _ topic: String) { #expect(NewsPhrase.read(typed) == NewsPhrase(section, topic: topic)) }

    @Test(arguments: ["newsletter", "tell mum the good news", "send news to Dad", "watch the news at 6pm", "write newsletter", "good news", "email the news team", "newspaper", "stories for the kids", "share our news", "renew passport", "news meeting tomorrow", "bedtime stories", "arsenal"])
    func leavesOtherNewsAlone(_ typed: String) { #expect(NewsPhrase.read(typed) == nil) }

    @Test func findsStories() {
        func story(_ n: Int, _ title: String, _ about: String = "", _ tags: [String] = [], days: Double = 0) -> Story { Story(title: title, about: about, link: URL(string: "https://example.org/\(n)")!, date: kickoff.addingTimeInterval(-days * 86400), tags: tags, source: "Test") }
        let all = [story(1, "Rain in Spain"), story(2, "Talks go on in Kyiv", "", ["Ukraine"]), story(3, "Budget row", "It also mentions Ukraine"), story(4, "Ukraine's allies meet", "", ["Ukraine"], days: 1), story(5, "Painting sold", "He said again"), story(2, "Talks go on in Kyiv", "", ["Ukraine"])]
        #expect(Story.find("Ukraine", in: all, now: kickoff).map(\.link.lastPathComponent) == ["4", "2"])
        #expect(Story.find("AI", in: all, now: kickoff).isEmpty && Story.find("the", in: all, now: kickoff).isEmpty && Story.find("budget row", in: all, now: kickoff).count == 1)
    }

    @Test func tellsNewsFromFeatures() {
        func isNews(_ path: String, _ title: String = "Talks begin") -> Bool { Story(title: title, link: URL(string: "https://www.theguardian.com/" + path)!, date: kickoff, source: "Test").isNews }
        #expect(isNews("world/2026/dec/27/talks") && isNews("uk-news/2026/dec/27/a") && !isNews("commentisfree/2026/dec/27/a") && !isNews("lifeandstyle/2026/dec/27/a") && !isNews("world/2026/dec/27/a", "Why it matters | Jo Smith") && !isNews("world/gallery/2026/dec/27/a"))
    }

    @Test func readsAFeed() {
        let feed = #"<rss xmlns:content="x"><channel><title>Paper</title><item><title>Cats &amp; dogs</title><link>https://example.org/a</link><description>&lt;p&gt;First.&lt;/p&gt;&lt;p&gt;Second &amp;amp; third&lt;/p&gt;</description><category domain="d">Pets</category><pubDate>Sun, 27 Dec 2026 14:53:06 GMT</pubDate></item><item><title>Bad</title><link>file:///etc/passwd</link><pubDate>Sun, 27 Dec 2026 09:56:47 -0500</pubDate></item><item><title><![CDATA[Other]]></title><link>https://example.org/b</link><pubDate>Sun, 27 Dec 2026 09:56:47 -0500</pubDate></item></channel></rss>"#
        let found = Story.list(Data(feed.utf8), source: "Paper")!
        #expect(found.map(\.title) == ["Cats & dogs", "Other"] && found[0].about == "First. Second & third" && found[0].tags == ["Pets"] && found[0].date.timeIntervalSince(kickoff) == 3186 && found[1].date.timeIntervalSince(kickoff) == 3407)
        #expect(Story.list(Data("nonsense".utf8), source: "Paper") == nil)
    }
}
