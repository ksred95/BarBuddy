import BarBuddyCore
import SwiftUI

/// The box under the bar for football: a team, a competition, or everything on today.
struct SportCard: View {
    var model: BarModel
    var phrase: SportPhrase
    private var store: SportStore { .shared }

    var body: some View {
        // Moves the match clock along while the bar is open.
        TimelineView(.periodic(from: .now, by: 20)) { _ in
            let now = store.now()
            VStack(alignment: .leading, spacing: 12) {
                switch phrase.subject {
                case .team(let name):
                    if let team = store.team(name) { sheet(TeamSheet(team, store.matches, now: now), now) } else { waiting(name) }
                case .league(let league):
                    if let season = store.seasons[league], !season.matches.isEmpty { competition(league, season.matches, now) } else { waiting(league.name) }
                case .today: today(now)
                case .unknown(let name): words("I don't have “\(name)”", "\(Preferences.shared.footballName) covers the Premier League, Champions League, Europa League, Conference League, German leagues and Eredivisie.")
                }
            }
        }
    }

    private func words(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.bar(17, .semibold)).lineLimit(1)
            Text(detail).font(.bar(12.5)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func waiting(_ name: String) -> some View {
        if model.isSeekingSport { HStack(spacing: 12) { TypingDots(color: Theme.sport); Text("Getting “\(name)”").font(.bar(14)).foregroundStyle(Theme.quiet).lineLimit(1) } }
        else if store.hasFailed { words("I can't reach the football scores", "Check your internet connection, then try again.") }
        else { words("Nothing for “\(name)” this season", "It isn't in any of the competitions covered.") }
    }

    // MARK: Parts

    /// The tabs, which the arrows and Return step through.
    private func tabs(_ all: [SportPhrase.Focus]) -> some View {
        HStack(spacing: 6) {
            ForEach(all, id: \.self) { tab in
                let isPicked = model.sportTab == tab
                Button { model.showSport(tab) } label: {
                    Text(tab == .overview ? "Overview" : tab.rawValue.capitalized).font(.bar(12, isPicked ? .semibold : .regular)).lineLimit(1)
                        .padding(.horizontal, 11).frame(height: 25).background(isPicked ? Theme.brightSport.opacity(0.28) : Color.primary.opacity(0.06), in: .capsule).contentShape(.capsule)
                }
                .buttonStyle(SpringPress()).accessibilityAddTraits(isPicked ? .isSelected : [])
            }
            Spacer(minLength: 8)
            if store.hasFailed { Text("Couldn't update").font(.bar(11.5)).foregroundStyle(.orange) }
        }
    }

    private func badge(_ outcome: Match.Outcome) -> some View {
        let color: Color = switch outcome { case .won: .green; case .drew: .gray; case .lost: .red }
        return Text(outcome.rawValue).font(.bar(11, .bold)).foregroundStyle(.white).frame(width: 20, height: 20).background(color.gradient, in: .rect(cornerRadius: 6))
            .accessibilityLabel(outcome == .won ? "Won" : outcome == .drew ? "Drew" : "Lost")
    }

    static func day(_ date: Date, _ now: Date) -> String {
        let c = Calendar.current, time = date.formatted(date: .omitted, time: .shortened)
        let days = c.dateComponents([.day], from: c.startOfDay(for: now), to: c.startOfDay(for: date)).day ?? 0
        return switch days {
        case 0: "Today, \(time)"
        case 1: "Tomorrow, \(time)"
        case -1: "Yesterday"
        case 2...6: "\(date.formatted(.dateTime.weekday(.wide))), \(time)"
        case 7...: "\(date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))), \(time)"
        default: date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        }
    }

    /// One match, large, with who scored under each side.
    private func hero(_ m: Match, _ now: Date) -> some View {
        let state = m.state(now), score = state == .live ? m.liveScore : m.homeScore.flatMap { h in m.awayScore.map { (h, $0) } }
        return VStack(spacing: 6) {
            HStack(spacing: 6) {
                if state == .live {
                    Circle().fill(.red).frame(width: 7, height: 7)
                    Text("Live, \(m.clock(now))").foregroundStyle(.red).fontWeight(.semibold)
                } else { Text(state == .finished ? "Full time" : "Next match").fontWeight(.semibold) }
                Text("·  \(m.league.name)" + (state == .live ? "" : "  ·  \(Self.day(m.kickoff, now))")).foregroundStyle(Theme.quiet)
            }
            .font(.bar(12)).lineLimit(1)
            HStack(alignment: .center, spacing: 12) {
                Text(m.home.name).frame(maxWidth: .infinity, alignment: .trailing)
                if let score, state != .upcoming { Text("\(score.home) – \(score.away)").font(.bar(30, .bold)).monospacedDigit().fixedSize().contentTransition(.numericText()) }
                else { Text("v").font(.bar(18)).foregroundStyle(Theme.quiet) }
                Text(m.away.name).frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.bar(16, .semibold)).lineLimit(2).minimumScaleFactor(0.8)
            if state == .live, score == nil { Text("Under way, but no score has been entered yet").font(.bar(12)).foregroundStyle(Theme.quiet) }
            if state != .upcoming, !m.goals.isEmpty {
                HStack(alignment: .top, spacing: 40) {
                    ForEach([true, false], id: \.self) { side in
                        VStack(alignment: side ? .trailing : .leading, spacing: 2) { ForEach(Array(m.goals.enumerated()).filter { $0.element.isHome == side }, id: \.offset) { Text($0.element.words) } }
                            .frame(maxWidth: .infinity, alignment: side ? .trailing : .leading)
                    }
                }
                .font(.bar(12)).foregroundStyle(Theme.quiet).lineLimit(1)
            }
        }
        .padding(.vertical, 10).padding(.horizontal, 12).frame(maxWidth: .infinity)
        .background(.primary.opacity(0.06), in: .rect(cornerRadius: 14)).accessibilityElement(children: .combine)
    }

    /// A line for each match. With a team, results show whether it won.
    private func list(_ matches: [Match], _ now: Date, for team: Team? = nil) -> some View {
        VStack(spacing: 0) {
            ForEach(matches) { m in
                let state = m.state(now), score = state == .live ? m.liveScore : m.homeScore.flatMap { h in m.awayScore.map { (h, $0) } }
                HStack(spacing: 10) {
                    if let team, let outcome = m.outcome(for: team) { badge(outcome) }
                    Text(m.home.name).fontWeight(team == m.home ? .semibold : .regular).frame(maxWidth: .infinity, alignment: .trailing)
                    Group {
                        if let score, state != .upcoming { Text("\(score.home) – \(score.away)").fontWeight(.bold).foregroundStyle(state == .live ? .red : .primary) } else { Text("v").foregroundStyle(Theme.quiet) }
                    }
                    .monospacedDigit().frame(width: 46)
                    Text(m.away.name).fontWeight(team == m.away ? .semibold : .regular).frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(state == .live ? m.clock(now) : Self.day(m.kickoff, now)).foregroundStyle(state == .live ? AnyShapeStyle(.red) : AnyShapeStyle(Theme.quiet))
                        if team != nil { Text(m.league.name).foregroundStyle(Theme.quiet) }
                    }
                    .font(.bar(11)).frame(width: 118, alignment: .trailing)
                }
                .font(.bar(13)).lineLimit(1).minimumScaleFactor(0.8).frame(height: 33).accessibilityElement(children: .combine)
            }
        }
    }

    /// The whole table. If the screen hasn't room for it, it scrolls, starting with the team in view.
    @ViewBuilder private func table(_ rows: [LeagueRow], _ picked: Team? = nil) -> some View {
        let row: CGFloat = 20, room = max(row * 6, BarPanel.room - 211), scrolls = CGFloat(rows.count) * row > room
        VStack(spacing: 0) {
            line("", scrolls ? "Team  ·  scroll for all \(rows.count)" : "Team", ["P", "W", "D", "L", "GD", "Pts"]).font(.bar(11)).foregroundStyle(Theme.quiet).frame(height: row)
            let all = VStack(spacing: 0) {
                ForEach(rows) { r in
                    let isPicked = r.team.id == picked?.id
                    line("\(r.place)", r.team.name, ["\(r.played)", "\(r.won)", "\(r.drawn)", "\(r.lost)", r.difference > 0 ? "+\(r.difference)" : "\(r.difference)", "\(r.points)"], isBold: true)
                        .font(.bar(12.5, isPicked ? .semibold : .regular)).monospacedDigit().frame(height: row)
                        .background { if isPicked { RoundedRectangle(cornerRadius: 5).fill(Theme.brightSport.opacity(0.22)).padding(.horizontal, -7) } }
                        .accessibilityElement(children: .combine).id(r.id)
                }
            }
            if scrolls {
                ScrollViewReader { reader in
                    // A scroll bar would push the figures out of line with their headings, so the edges fade instead.
                    ScrollView { all.padding(.horizontal, 8) }.scrollIndicators(.never).contentMargins(.vertical, 8, for: .scrollContent).padding(.horizontal, -8)
                        .mask { VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 10); Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 18) }.padding(.horizontal, -8) }
                        .frame(height: room)
                        .onAppear { if let picked { reader.scrollTo(picked.id, anchor: .center) } }
                }
            } else { all }
        }
    }
    private func line(_ place: String, _ name: String, _ figures: [String], isBold: Bool = false) -> some View {
        HStack(spacing: 8) {
            Text(place).foregroundStyle(Theme.quiet).frame(width: 18, alignment: .trailing)
            Text(name).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            ForEach(Array(figures.enumerated()), id: \.offset) { i, f in Text(f).fontWeight(isBold && i == 5 ? .bold : nil).frame(width: 28, alignment: .trailing) }
        }
    }

    private var credit: some View { Text("Kept up by volunteers at OpenLigaDB, so live scores can lag.").font(.bar(11)).foregroundStyle(Theme.quiet) }

    // MARK: A team

    @ViewBuilder private func sheet(_ s: TeamSheet, _ now: Date) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(s.team.name).font(.bar(17, .semibold)).lineLimit(1)
                if let row = s.row, let league = s.league { Text("\(place(row.place)) in the \(league.name)  ·  \(row.points) points").font(.bar(12.5)).foregroundStyle(Theme.quiet).lineLimit(1) }
            }
            Spacer(minLength: 8)
            if !s.form.isEmpty { HStack(spacing: 4) { ForEach(Array(s.form.enumerated()), id: \.offset) { badge($0.element) } }.help("The last \(s.form.count) results, newest on the right") }
        }
        tabs(model.sportTabs)
        switch model.sportTab {
        case .overview:
            if let live = s.live { hero(live, now) }
            if s.live == nil, let last = s.last { hero(last, now) }
            if let next = s.next { hero(next, now) }
            if s.live != nil, let last = s.last { list([last], now, for: s.team) }
            if s.live != nil { credit }
        case .fixtures: if s.fixtures.isEmpty { words("No fixtures yet", "None are listed in the competitions covered.") } else { list(Array(s.fixtures.prefix(8)), now, for: s.team) }
        case .results: if s.results.isEmpty { words("No results yet", "The season may not have started.") } else { list(Array(s.results.prefix(8)), now, for: s.team) }
        case .table: table(s.table, s.team)
        }
    }
    private func place(_ n: Int) -> String { let f = NumberFormatter(); f.numberStyle = .ordinal; f.locale = Locale(identifier: "en_GB"); return f.string(from: n as NSNumber) ?? "\(n)" }

    // MARK: A competition, or today

    @ViewBuilder private func competition(_ league: League, _ all: [Match], _ now: Date) -> some View {
        Text(league.name).font(.bar(17, .semibold))
        tabs(model.sportTabs)
        let live = all.filter { $0.state(now) == .live }, done = all.filter { $0.state(now) == .finished }.sorted { $0.kickoff > $1.kickoff }, coming = all.filter { $0.state(now) == .upcoming }.sorted { $0.kickoff < $1.kickoff }
        switch model.sportTab {
        case .overview:
            let today = all.filter { Calendar.current.isDate($0.kickoff, inSameDayAs: now) }.sorted { $0.kickoff < $1.kickoff }
            list(today.isEmpty ? Array(done.prefix(3).reversed()) + Array(coming.prefix(5)) : today, now)
            if !live.isEmpty { credit }
        case .fixtures: if coming.isEmpty { words("No fixtures yet", "The next round hasn't been listed.") } else { list(Array(coming.prefix(10)), now) }
        case .results: if done.isEmpty { words("No results yet", "The season may not have started.") } else { list(Array(done.prefix(10)), now) }
        case .table: table(LeagueRow.table(all, league))
        }
    }

    @ViewBuilder private func today(_ now: Date) -> some View {
        let all = store.matches.filter { $0.state(now) == .live || Calendar.current.isDate($0.kickoff, inSameDayAs: now) }.sorted { ($0.state(now) == .live ? 0 : 1, $0.kickoff) < ($1.state(now) == .live ? 0 : 1, $1.kickoff) }
        if all.isEmpty { if model.isSeekingSport || store.seasons.isEmpty { waiting("today's matches") } else { words("No matches today", "None in the competitions covered.") } }
        else {
            Text("Today's \(Preferences.shared.footballName.lowercased())").font(.bar(17, .semibold))
            list(Array(all.prefix(12)), now)
            if all.count > 12 { Text("And \(all.count - 12) more").font(.bar(12)).foregroundStyle(Theme.quiet) }
            if all.contains(where: { $0.state(now) == .live }) { credit }
        }
    }
}
