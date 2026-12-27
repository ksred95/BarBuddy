import Foundation
import Testing
@testable import BarBuddyCore

struct QuickTests {
    private let london = TimeZone(identifier: "Europe/London")!, gb = Locale(identifier: "en_GB")
    private let now = Date(timeIntervalSince1970: 1_798_372_800) // Sunday 27 December 2026, 12:00 in London
    private var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = london; return c }
    private func read(_ t: String) -> QuickPhrase? { QuickPhrase.read(t, now: now, calendar: calendar, locale: gb) }
    private func line(_ t: String) -> QuickAnswer.Line? {
        guard let p = read(t) else { return nil }
        let found = p.places.compactMap { WorldClock.spots($0) }
        return found.count == p.places.count ? p.answer(found, home: london)?.lines(now: now, home: london, locale: gb).first : nil
    }

    @Test(arguments: [("time in thailand", "19:00", "7 hours ahead of you"), ("what is the time in thailand?", "19:00", "7 hours ahead"), ("What’s the time in Tokyo right now", "21:00", "9 hours ahead"), ("what time is it in New York", "7:00", "5 hours behind"),
                      ("thailand time", "19:00", "7 hours"), ("current time in india", "17:30", "5 hours 30 minutes ahead"), ("time in the usa", "7:00", "5 hours behind"), ("whats the time in spain", "13:00", "1 hour ahead"), ("time in scotland", "12:00", "same time as you"), ("what's the time in ukraine", "14:00", "2 hours ahead"), ("time in mumbai", "17:30", "ahead")])
    func tellsTheTime(_ typed: String, _ value: String, _ detail: String) { let l = line(typed); #expect(l?.value == value && l?.detail.contains(detail) == true, "\(typed): \(String(describing: l))") }

    @Test func otherQuickAnswers() {
        #expect(line("time difference between London and Tokyo")?.value == "9 hours" && line("time difference with Thailand")?.title == "Thailand is ahead of you")
        #expect(line("how many days until christmas")?.value == "363 days")
        #expect(line("days until easter")?.detail == "Sunday, 28 March 2027")
        #expect(line("how long until 5 january")?.value == "9 days")
        #expect(line("what's the date")?.value == "Sunday" && line("what day is it today?")?.value == "Sunday")
        #expect(line("5 miles in km")?.value == "8.05 km" && line("convert 100 f to c")?.value == "37.8°C" && line("6 feet in cm")?.value == "182.9 cm" && line("what is 12 stone in kg")?.value == "76.2 kg")
        #expect(read("time in Bedford") == .time("Bedford", isSure: false) && read("what's the time in Bedford") == .time("Bedford", isSure: true))
    }

    @Test(arguments: ["lunch time", "bed time", "time", "time off", "time to go", "time in", "call mum", "5 miles run", "2 pints", "10 minutes to go", "5 pounds to dollars", "how long until 5pm", "date in London on Friday", "screen time", "time in 5 minutes", "what time is dinner", "what time is the match"])
    func leavesAlone(_ typed: String) { #expect(read(typed) == nil, "\(typed): \(String(describing: read(typed)))") }

    @Test(arguments: [("how old is gordon ramsey?", "gordon ramsey", FactAsk.Want.age), ("gordon ramsay age", "gordon ramsay", .age), ("what is the capital of france", "France", .capital), ("population of japan", "Japan", .population), ("who is the prime minister of the uk?", "United Kingdom", .headOfGovernment),
                      ("how tall is mount everest", "mount everest", .height), ("how tall is the eiffel tower", "eiffel tower", .height), ("when was Adele born", "Adele", .born), ("who wrote Dune", "Dune", .author), ("who is the president of the US", "United States", .headOfState), ("ceo of apple", "apple", .chief), ("When did world war 1 start?", "world war 1", .start), ("when did ww2 end", "ww2", .end), ("when was the battle of hastings", "battle of hastings", .start), ("who invented the telephone", "telephone", .inventor), ("who painted the mona lisa", "mona lisa", .artist)])
    func knowsWhatToLookUp(_ typed: String, _ search: String, _ want: FactAsk.Want) { let f = FactAsk.read(typed); #expect(f == FactAsk(search: search, want: want), "\(typed): \(String(describing: f))") }

    @Test func looksUpOtherFacts() {
        #expect(FactAsk.read("who won the 2022 world cup") == FactAsk(search: "won the 2022 world cup") && FactAsk.read("when did the titanic sink") == FactAsk(search: "titanic sink"))
        #expect(FactAsk.read("how tall is he?", about: "Gordon Ramsay") == FactAsk(search: "Gordon Ramsay", want: .height) && FactAsk.read("how tall is he?") == nil)
    }
    @Test(arguments: ["how old am i", "what should I cook", "why is the sky blue", "how do I boil an egg", "who is my MP", "what does this mean", "what can you do", "what's the best way to learn piano", "how many days in a year", "write me a poem", "what's on my calendar"])
    func staysOnTheMac(_ typed: String) { #expect(FactAsk.read(typed) == nil, "\(typed)") }

    @Test func readsFacts() {
        func claim(_ value: String, _ more: String = "") -> String { #"{"mainsnak":{"datavalue":{"value":"# + value + #"}},"rank":"normal""# + more + "}" }
        func list(_ claims: String...) -> [FactValue] { FactValue.list(Data(#"{"claims":{"P1":["#.appending(claims.joined(separator: ",")).appending("]}}").utf8), ["P1"])["P1"]! }
        let born = list(claim(#"{"time":"+1966-11-08T00:00:00Z","precision":11}"#)), cal = calendar
        #expect(born == [.date(year: 1966, month: 11, day: 8, precision: 11)])
        #expect(FactAsk.Want.age.answer("Gordon Ramsay", ["P569": born], names: [:], today: now, calendar: cal) == FactAnswer("60 years old", "Gordon Ramsay was born on 8 November 1966."))
        #expect(FactAsk.Want.age.answer("X", ["P569": [.date(year: 1966, month: 12, day: 28, precision: 11)]], names: [:], today: now, calendar: cal)?.short == "59 years old")
        #expect(list(claim(#"{"id":"Q1"}"#, #","qualifiers":{"P582":[{}]}"#), claim(#"{"id":"Q2"}"#)) == [.item("Q2")])
        #expect(FactAsk.Want.headOfGovernment.answer("United Kingdom", ["P6": [.item("Q2")]], names: ["Q2": "Someone"], today: now) == FactAnswer("Someone", "The current head of government of the United Kingdom."))
        #expect(FactAsk.Want.start.answer("World War I", ["P580": [.date(year: 1914, month: 7, day: 28, precision: 11)], "P582": [.date(year: 1918, month: 11, day: 11, precision: 11)]], names: [:], today: now) == FactAnswer("28 July 1914", "World War I ended on 11 November 1918."))
        #expect(FactAsk.Want.height.answer("Mount Everest", ["P2044": [.amount(8848.86, unit: "Q11573", year: nil)]], names: [:], today: now) == FactAnswer("8,848.86 metres", "Mount Everest is 29,032 feet high."))
    }
}

struct WindowTests {
    private func say(_ t: String) -> WindowPart { WindowPart("AXStaticText", text: t) }
    private let long = String(repeating: "The boiler will be serviced on Tuesday. ", count: 8)

    @Test func findsTheEmail() {
        let list = WindowPart("AXTable", (1...30).map { WindowPart("AXRow", [say("Another email number \($0) with a long subject line")]) })
        let body = WindowPart("AXWebArea", [WindowPart("AXGroup", [say("Hi Sam,")]), WindowPart("AXGroup", [say("The boiler will be serviced on "), WindowPart("AXLink", [say("Tuesday")]), say(".")]), WindowPart("AXButton", text: "Unsubscribe")])
        let found = WindowText.read(WindowPart("AXWindow", [WindowPart("AXToolbar", [say("Reply")]), list, WindowPart("AXScrollArea", [body])]), title: "Boiler service")
        #expect(found?.text == "Title: Boiler service\n\nHi Sam,\n\nThe boiler will be serviced on Tuesday.", "\(String(describing: found))")
    }
    @Test func findsTheMainPartOfAPage() {
        let page = WindowPart("AXWebArea", [WindowPart("AXGroup", subrole: "AXLandmarkNavigation", [say("Inbox Sent Drafts")]), WindowPart("AXGroup", subrole: "AXLandmarkMain", [say(long)])])
        #expect(WindowText.read(WindowPart("AXWindow", [page]), title: nil)?.text == long.trimmingCharacters(in: .whitespaces))
    }
    @Test func otherWindows() {
        #expect(WindowText.read(WindowPart("AXWindow", [say("side"), WindowPart("AXTextArea", text: long)]), title: nil)?.text.hasPrefix("The boiler") == true)
        #expect(WindowText.read(WindowPart("AXWindow", [WindowPart("AXTable", [WindowPart("AXRow", [say("Sam"), say("See you at six")]), WindowPart("AXRow", [say("Me"), say("Great")])])]), title: nil)?.text == "Sam See you at six\n\nMe Great")
        #expect(WindowText.read(WindowPart("AXWindow", [WindowPart("AXImage")]), title: "Photo") == nil)
        let huge = WindowText.read(WindowPart("AXWindow", [WindowPart("AXTextArea", text: String(repeating: long, count: 100))]), title: nil)
        #expect(huge?.isCut == true && huge!.text.count <= WindowText.most)
    }
    @Test(arguments: ["summarise this email", "Summarise this email.", "what does this email say", "explain this article", "translate this page", "what's on my screen", "give me the key points of this page", "when is the meeting in this email?", "draft a reply to this email", "who sent this message", "summarise the email", "summarise what I'm reading"])
    func meansTheWindow(_ t: String) { #expect(Ask.namesWindow(t) && Ask.needsText(t) && Ask.isMeant(t, hasDay: false) && FactAsk.read(t) == nil, "\(t)") }
    @Test(arguments: ["print this page", "send this email", "finish this report", "who wrote the story of o", "email Sam", "summarise this: the page is long and boring", "what is the longest recipe in the world"])
    func doesNotMeanTheWindow(_ t: String) { #expect(!Ask.namesWindow(t) || !Ask.isMeant(t, hasDay: false), "\(t)") }
}
