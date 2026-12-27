#if DEBUG
import AppKit
import BarBuddyCore
import SwiftUI

/// Developer check: `BarBuddy --self-check-sport <folder>` types football and news requests into the real bar, with
/// made-up matches and stories. At the end it asks the real services once. It never opens anything.
extension SelfCheck {
    static func runSport(_ bar: BarPanel, into folder: String) async {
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
        let esc = { press(53, "\u{1b}") }, enter = { press(36, "\r") }, down = { press(125, "\u{F701}") }, up = { press(126, "\u{F700}") }

        let model = bar.model, prefs = Preferences.shared, sport = SportStore.shared, news = NewsStore.shared
        let kept = (prefs.sportEnabled, prefs.newsEnabled, prefs.eventsEnabled, prefs.appsEnabled, prefs.dimsScreen, prefs.remembersText)
        (prefs.sportEnabled, prefs.newsEnabled, prefs.eventsEnabled, prefs.appsEnabled, prefs.dimsScreen, prefs.remembersText) = (true, true, true, true, false, false)
        RateStore.shared.fetch = { throw URLError(.notConnectedToInternet) }; RateStore.more.fetch = { throw URLError(.notConnectedToInternet) }
        var opened: [URL] = []; model.openLink = { opened.append($0) }

        // Pretend matches, around a pretend three o'clock kick-off
        let realSport = sport.fetch, realNews = news.fetch
        let now = Calendar.current.date(bySettingHour: 16, minute: 17, second: 0, of: Date())!
        sport.saves = false; sport.now = { now }; sport.forget()
        var asked: [URL] = [], isOffline = false, isLate = false
        let clubs = ["FC Arsenal", "Manchester City", "Brighton & Hove Albion", "FC Liverpool", "Aston Villa", "Leeds United", "Brentford F.C.", "Hull City", "Newcastle United FC", "AFC Bournemouth", "Tottenham Hotspur FC", "Chelsea FC", "Nottingham Forest", "Everton FC", "Sunderland", "Coventry City", "Fulham FC", "Ipswich Town", "Crystal Palace FC", "Manchester United FC"]
        let utc = ISO8601DateFormatter()
        func match(_ id: Int, _ h: Int, _ a: Int, _ start: Date, round: Int, _ score: (Int, Int)?, live: [(Int, Int, Int, String)]? = nil, touched: Bool = true) -> [String: Any] {
            let german = DateFormatter(); german.locale = Locale(identifier: "en_US_POSIX"); german.timeZone = TimeZone(identifier: "Europe/Berlin"); german.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
            return ["matchID": id, "matchDateTimeUTC": utc.string(from: start), "group": ["groupOrderID": round], "matchIsFinished": score != nil, "lastUpdateDateTime": german.string(from: touched ? start.addingTimeInterval(600) : start.addingTimeInterval(-600)),
                    "team1": ["teamId": h, "teamName": clubs[h]], "team2": ["teamId": a, "teamName": clubs[a]], "matchResults": score.map { [["resultTypeID": 2, "pointsTeam1": $0.0, "pointsTeam2": $0.1]] } ?? [],
                    "goals": (live ?? []).enumerated().map { ["goalID": $0, "scoreTeam1": $1.0, "scoreTeam2": $1.1, "matchMinute": $1.2, "goalGetterName": $1.3, "isPenalty": $1.3 == "B. Saka", "isOwnGoal": false] as [String: Any] }]
        }
        func season() -> Data {
            var all: [[String: Any]] = [], id = 1
            let kick = now.addingTimeInterval(-77 * 60)
            for round in 0..<12 { for i in 0..<10 {
                // Everyone plays everyone in turn, with the better sides usually winning.
                let ring = [0] + (0..<19).map { ($0 + round) % 19 + 1 }, h = ring[i], a = ring[19 - i], day = Double(round - 9) * 7 * 86400
                if round < 9 { all.append(match(id, h, a, kick.addingTimeInterval(day), round: round + 1, ((a - h + 20) / 9, (h - a + 22) / 11), live: nil)) }
                else if round == 9 {
                    let goals: [(Int, Int, Int, String)] = i == 0 ? [(1, 0, 12, "B. Saka"), (1, 1, 31, "João Pedro")] + (isLate ? [(2, 1, 63, "M. Ødegaard")] : []) : []
                    all.append(match(id, h, a, i < 4 ? kick : kick.addingTimeInterval(3 * 3600), round: 10, nil, live: goals, touched: i != 2))
                } else { all.append(match(id, h, a, kick.addingTimeInterval(day + Double(i) * 1800), round: round + 1, nil, touched: false)) }
                id += 1
            } }
            return try! JSONSerialization.data(withJSONObject: all)
        }
        sport.fetch = { url in
            asked.append(url)
            if isOffline { throw URLError(.notConnectedToInternet) }
            try? await Task.sleep(for: .milliseconds(150))
            return url.path().contains("/pl/") ? season() : Data("[]".utf8)
        }

        bar.present(); await settle(700)
        type("arsenal"); await settle(60)
        check("a team's name is enough", model.sport == .init(.team("Arsenal")) && model.modeName == "Auto (Football)" && model.entry == nil && !model.isAsking)
        check("nothing is asked for while typing", asked.isEmpty)
        await until { sport.team("Arsenal") != nil && !model.isSeekingSport }; await settle(); snap(bar, "s01-live")
        let sheet = sport.team("Arsenal").map { TeamSheet($0, sport.matches, now: now) }
        check("shows the live score and who scored", sheet?.live?.homeScore == 1 && sheet?.live?.awayScore == 1 && sheet?.live?.goals.count == 2 && sheet?.live?.clock(now) == "about 60’")
        check("what was typed is never sent", !asked.isEmpty && asked.allSatisfy { !$0.absoluteString.lowercased().contains("arsenal") })
        await until { asked.count == 4 }; check("only that country's league and Europe are fetched", asked.count == 4 && Set(asked).count == 4)
        enter(); await settle(); check("Return moves to the fixtures", model.sportTab == .fixtures && bar.isVisible); snap(bar, "s02-fixtures")
        down(); await settle(); check("the arrows move on to the results", model.sportTab == .results); snap(bar, "s03-results")
        down(); down(); await settle(); check("and stop at the table", model.sportTab == .table && sheet?.table.count == 20); snap(bar, "s04-table"); enter(); check("Return goes round again", model.sportTab == .overview); up(); check("and up stops at the start", model.sportTab == .overview)
        let before = asked.count; esc(); type("chelsea"); await settle(700); check("another team needs nothing more", asked.count == before && model.sport == .init(.team("Chelsea"))); esc()
        isLate = true; sport.age(); type("arsenal"); await until { sheet.flatMap { s in sport.matches.first { $0.id == s.live?.id } }?.homeScore == 2 }; await settle(); check("a new goal comes through", sport.matches.contains { $0.homeScore == 2 && $0.goals.last?.scorer == "M. Ødegaard" }); snap(bar, "s05-goal"); esc()
        if let bottom = sheet?.table.last?.team.name { type(bottom + " table"); await settle(800); check("a table opens for the team at the bottom, \(bottom)", model.sportTab == .table && model.sport?.subject == .team(bottom)); snap(bar, "s04b-bottom"); esc(); let room = BarPanel.room; BarPanel.room = 460; type(bottom + " table"); await settle(900); snap(bar, "s04c-small-screen"); esc(); BarPanel.room = room }
        type("man utd fixtures"); await settle(500); check("asking for fixtures opens on them", model.sportTab == .fixtures && model.sport?.subject == .team("Manchester United")); esc()
        type("premier league table"); await settle(700); check("a whole table", model.sport == .init(.league(.premier), .table)); snap(bar, "s06-league-table"); esc()
        type("premier league"); await settle(700); snap(bar, "s07-league"); esc()
        type("football scores"); await until { !model.isSeekingSport }; await settle(600); check("everything on today", model.sport == .init(.today)); snap(bar, "s08-today"); esc()
        type("wrexham fixtures"); await settle(500); check("says what it doesn't cover", model.sport == .init(.unknown("wrexham"))); snap(bar, "s09-unknown"); esc()
        bar.appearance = NSAppearance(named: .aqua); type("arsenal"); await settle(800); snap(bar, "s10-light"); enter(); enter(); enter(); await settle(500); snap(bar, "s11-light-table"); esc(); bar.appearance = nil
        for plain in ["liverpool", "watch arsenal match tomorrow", "table for 4 at 7pm", "leeds"] { type(plain); check("“\(plain)” is left alone", model.sport == nil && model.news == nil); esc() }
        type("arsenal"); await settle(400); prefs.remembersText = true; bar.dismiss(); check("closing the bar stops the updates", !model.isFollowing); prefs.remembersText = false; bar.present(); await settle(400)
        sport.forget(); isOffline = true; type("arsenal"); await until { sport.hasFailed && !model.isSeekingSport }; await settle(400); check("says when it's offline", sport.hasFailed); snap(bar, "s12-offline"); esc(); isOffline = false

        // News
        var newsAsked: [URL] = []
        let day = DateFormatter(); day.locale = Locale(identifier: "en_US_POSIX"); day.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        func feed(_ part: String) -> Data {
            let titles = ["A \(part) story with a headline that's long enough to need a second line in the bar", "Second \(part) story", "Ministers meet over \(part)", part == "world" ? "Talks on Ukraine go into a second day" : "Another from \(part)", "Fifth \(part) story", "Sixth \(part) story", "Seventh \(part) story"]
            return Data(("<rss><channel>" + titles.enumerated().map { i, t in "<item><title>\(t)</title><link>https://example.org/\(part)/\(i)</link><description>&lt;p&gt;What happened, in a sentence or two that says a little more than the headline does.&lt;/p&gt;</description><pubDate>\(day.string(from: Date().addingTimeInterval(-Double(i + 1) * 2500)))</pubDate></item>" }.joined() + "</channel></rss>").utf8)
        }
        news.fetch = { url in
            newsAsked.append(url); if isOffline { throw URLError(.notConnectedToInternet) }
            try? await Task.sleep(for: .milliseconds(120))
            return feed(url.pathComponents.dropLast().last ?? "news")
        }
        type("news"); check("“news” is understood", model.news == .init(.top) && model.modeName == "Auto (News)" && model.entry == nil); await until { !model.stories.isEmpty }; await settle(); check("and shows headlines", model.stories.count == 6 && newsAsked.count == 2); snap(bar, "n01-news")
        down(); await settle(300); check("the arrows choose one", model.selectedStory == 1); snap(bar, "n02-second"); enter(); await settle(200); check("Return opens it", opened.last?.lastPathComponent == "1" && !bar.isVisible); bar.present(); await settle(400)
        type("tech news"); await until { !model.stories.isEmpty }; check("a section by name", model.news == .init(.technology) && model.stories.first?.title.contains("technology") == true); esc()
        type("what's the latest on Ukraine?"); await until { model.news.map(news.isReady) == true }; await settle(); check("a topic is found", model.stories.first?.title.contains("Ukraine") == true && model.news?.topic == "Ukraine"); check("without being sent", !newsAsked.contains { $0.absoluteString.lowercased().contains("ukraine") }); snap(bar, "n03-topic"); esc()
        type("Zanzibar news"); await until { model.news.map(news.isReady) == true }; await settle(); check("says when there's nothing", model.stories.isEmpty); snap(bar, "n04-nothing"); enter(); await settle(200); check("then Return searches the web for it", opened.last?.host() == "www.google.com" && opened.last?.query()?.contains("Zanzibar") == true); bar.present(); await settle(400)
        bar.appearance = NSAppearance(named: .aqua); type("news"); await settle(700); snap(bar, "n05-light"); esc(); bar.appearance = nil
        news.forget(); isOffline = true; type("news"); await until { news.hasFailed && !news.isFetching }; await settle(300); check("says when it's offline", news.hasFailed && model.stories.isEmpty); snap(bar, "n06-offline"); esc(); isOffline = false
        for plain in ["tell mum the good news", "newsletter", "watch the news at 6pm"] { type(plain); check("“\(plain)” is left alone", model.news == nil); esc() }

        // Modes, settings and switches
        model.choose(.sport); type("liverpool"); await settle(200); check("in Football mode a name is enough", model.sport?.subject == .team("Liverpool") && model.modeName == "Football"); esc()
        model.choose(.news); type("ukraine"); await settle(200); check("and in News mode a word is", model.news?.topic == "ukraine"); esc(); model.choose(.auto)
        let settingsModel = SettingsModel(hotKeys: [:], openNotes: {}), settings = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: settingsModel))); settings.title = "BarBuddy Settings"; settings.orderFrontRegardless()
        settingsModel.page = .sport; await settle(700); snap(settings, "y1-sport"); prefs.saysSoccer = true; type("arsenal"); await settle(400); check("it can be called Soccer", model.modeName == "Auto (Soccer)" && SettingsPage.sport.name == "Soccer" && EntryMode.sport.name == "Soccer"); snap(settings, "y1b-soccer"); esc(); prefs.saysSoccer = false; settingsModel.page = .news; await settle(600); snap(settings, "y2-news"); settings.orderOut(nil)
        prefs.sportEnabled = false; prefs.newsEnabled = false; let counts = (asked.count, newsAsked.count)
        type("arsenal"); await settle(500); check("Football can be turned off", model.sport == nil && !prefs.modes.contains(.sport)); esc(); type("news"); await settle(500); check("and so can News", model.news == nil && counts == (asked.count, newsAsked.count)); esc(); prefs.sportEnabled = true; prefs.newsEnabled = true

        // The real services
        sport.fetch = realSport; sport.now = { Date() }; sport.forget(); news.fetch = realNews; news.forget()
        type("arsenal"); await until(25) { !model.isSeekingSport && sport.team("Arsenal") != nil && sport.fetching.isEmpty }; await settle(600)
        let real = sport.team("Arsenal").map { TeamSheet($0, sport.matches, now: Date()) }
        check("really finds Arsenal's season: \(real?.last.map { "\($0.home.name) \($0.homeScore ?? -1)–\($0.awayScore ?? -1) \($0.away.name)" } ?? "nothing")", (real?.table.count == 20 || real?.league != .premier) && real?.last != nil); snap(bar, "z1-real-team"); esc()
        type("premier league"); await settle(700); snap(bar, "z2-real-league"); esc()
        type("champions league table"); await until(25) { !model.isSeekingSport && sport.fetching.isEmpty }; await settle(800); check("the Champions League table has every team", sport.seasons[.champions].map { LeagueRow.table($0.matches, .champions).count } == 36); snap(bar, "z4-real-champions"); esc()
        type("bayern munich"); await until(25) { !model.isSeekingSport && sport.team("Bayern Munich") != nil }; await settle(600); check("and Bayern Munich's", sport.home("Bayern Munich") == .bundesliga); snap(bar, "z3-real-bayern"); esc()
        type("news"); await until(15) { !model.stories.isEmpty }; await settle(500); check("and today's headlines", model.stories.count == 6 && model.stories.allSatisfy { $0.isNews }); for s in model.stories { print("      ", s.title) }; snap(bar, "z4-real-news"); esc()
        type("news about ukraine"); await until(25) { model.news.map(news.isReady) == true }; await settle(500); check("and searches all the sections: \(model.stories.count) found", news.feeds.count > 10); snap(bar, "z5-real-topic"); esc()
        (prefs.sportEnabled, prefs.newsEnabled, prefs.eventsEnabled, prefs.appsEnabled, prefs.dimsScreen, prefs.remembersText) = kept
        print(failures == 0 ? "All sport and news checks passed" : "\(failures) checks failed")
        exit(failures == 0 ? 0 : 1)
    }
}
#endif
