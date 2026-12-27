import Foundation
import Testing
@testable import BarBuddyCore

/// Fixed "now": Wednesday 6 January 2027, 10:00 in London.
private let settings: ParserSettings = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/London")!
    c.locale = Locale(identifier: "en_GB")
    let now = c.date(from: DateComponents(year: 2027, month: 1, day: 6, hour: 10))!
    return ParserSettings(now: now, calendar: c, calendarNames: ["Work", "Home"], listNames: ["Shopping", "Reminders"])
}()

struct Phrase: Sendable, CustomTestStringConvertible {
    var text: String, kind: EntryKind, title: String, details: String
    var testDescription: String { text }
    init(_ text: String, _ kind: EntryKind, _ title: String, _ details: String) {
        self.text = text; self.kind = kind; self.title = title; self.details = details
    }
}

private let phrases: [Phrase] = [
    // The spec's examples
    .init("Dinner with Mum at 6pm tmrw at McDonalds", .event, "Dinner with Mum", "Tomorrow, 6–7pm · McDonalds"),
    .init("Take Vitamins daily at 5pm", .reminder, "Take Vitamins", "Today, 5pm · Every day"),
    .init("remind me to brush my teeth tomorrow night", .reminder, "Brush My Teeth", "Tomorrow, 8pm"),
    .init("buy milk tomorrow", .reminder, "Buy Milk", "Tomorrow"),
    .init("call Dad at 5pm", .reminder, "Call Dad", "Today, 5pm"),
    .init("call Dad at 9am", .reminder, "Call Dad", "Tomorrow, 9am"),
    // Shorthand and slips
    .init("dentist on teusday at 3", .event, "Dentist", "Tue 12 Jan, 3–4pm"),
    .init("lunch w sam fri 1pm", .event, "Lunch with Sam", "Fri 8 Jan, 1–2pm"),
    .init("read George W Bush book tomorrow", .reminder, "Read George W Bush Book", "Tomorrow"),
    .init("dinner w/ Tom @ Nandos fri 7pm", .event, "Dinner with Tom", "Fri 8 Jan, 7–8pm · Nandos"),
    .init("coffee with Jo thurs 11", .event, "Coffee with Jo", "Tomorrow, 11am–12pm"),
    .init("movie tonight 8", .event, "Movie", "Today, 8–9pm"),
    .init("holiday 3-10 aug", .event, "Holiday", "Tue 3 Aug–Tue 10 Aug"),
    .init("holiday 28 july to 4 august", .event, "Holiday", "Wed 28 Jul–Wed 4 Aug"),
    .init("conference march 3-5", .event, "Conference", "Wed 3 Mar–Fri 5 Mar"),
    .init("dr appt nxt wed 10am", .event, "Dr Appt", "Wed 13 Jan, 10–11am"),
    .init("wednesday week dentist 2pm", .event, "Dentist", "Wed 20 Jan, 2–3pm"),
    .init("email Sue eod", .reminder, "Email Sue", "Today, 5pm"),
    .init("send report by end of day friday", .reminder, "Send Report", "Fri 8 Jan, 5pm"),
    .init("buy eggs tomorrow 12 pack", .reminder, "Buy Eggs 12 Pack", "Tomorrow"),
    .init("meeting monday 3-5pm", .event, "Meeting", "Mon 11 Jan, 3–5pm"),
    // Times
    .init("Dentist tomorrow at 3", .event, "Dentist", "Tomorrow, 3–4pm"),
    .init("Lunch with Sam at Nando's on Friday 1pm", .event, "Lunch with Sam", "Fri 8 Jan, 1–2pm · Nando's"),
    .init("Lunch at Nando's with Sam on Friday 1pm", .event, "Lunch with Sam", "Fri 8 Jan, 1–2pm · Nando's"),
    .init("Meeting tomorrow 3 to 4:30pm", .event, "Meeting", "Tomorrow, 3–4:30pm"),
    .init("Workshop tomorrow 11-1pm", .event, "Workshop", "Tomorrow, 11am–1pm"),
    .init("Meeting from 2 to 3 tomorrow", .event, "Meeting", "Tomorrow, 2–3pm"),
    .init("Party on Saturday from 8pm until midnight", .event, "Party", "Sat 9 Jan, 8pm–12am"),
    .init("Coffee with Jo at half past 3 tomorrow", .event, "Coffee with Jo", "Tomorrow, 3:30–4:30pm"),
    .init("Breakfast with Jo tomorrow at 7", .event, "Breakfast with Jo", "Tomorrow, 7–8am"),
    .init("Dinner with Jo tomorrow at 8", .event, "Dinner with Jo", "Tomorrow, 8–9pm"),
    .init("Gym class at 18:30 today", .event, "Gym Class", "Today, 6:30–7:30pm"),
    .init("wake up at 6 tomorrow morning", .reminder, "Wake Up", "Tomorrow, 6am"),
    .init("drinks with Tom tonight", .event, "Drinks with Tom", "Today, 8–9pm"),
    .init("Meeting with Ana tomorrow at 2pm for 2 hours", .event, "Meeting with Ana", "Tomorrow, 2–4pm"),
    .init("Meeting with Ana tomorrow at 2pm for an hour and a half", .event, "Meeting with Ana", "Tomorrow, 2–3:30pm"),
    .init("quarter to 5 tomorrow call bank", .reminder, "Call Bank", "Tomorrow, 4:45pm"),
    // Dates
    .init("pay rent next Friday", .reminder, "Pay Rent", "Fri 15 Jan"),
    .init("pay rent on 1 February", .reminder, "Pay Rent", "Mon 1 Feb"),
    .init("renew passport 3rd of January", .reminder, "Renew Passport", "Mon 3 Jan 2028"),
    .init("submit form 12/02", .reminder, "Submit Form", "Fri 12 Feb"),
    .init("pay rent on the 1st", .reminder, "Pay Rent", "Mon 1 Feb"),
    .init("take bins out in 2 days", .reminder, "Take Bins Out", "Fri 8 Jan"),
    .init("check oven in 20 minutes", .reminder, "Check Oven", "Today, 10:20am"),
    .init("check oven in half an hour", .reminder, "Check Oven", "Today, 10:30am"),
    .init("Holiday 14 July all day", .event, "Holiday", "Wed 14 Jul, all day"),
    // Repeats
    .init("Team standup every weekday at 9:30am", .event, "Team Standup", "Tomorrow, 9:30–10:30am · Every weekday"),
    .init("bins every other Tuesday at 7pm", .reminder, "Bins", "Tue 12 Jan, 7pm · Every 2 weeks on Tue"),
    .init("gym every Monday and Thursday at 6pm", .reminder, "Gym", "Tomorrow, 6pm · Every Mon, Thu"),
    .init("take pills every morning", .reminder, "Take Pills", "Tomorrow, 9am · Every day"),
    .init("pay rent monthly on the 1st", .reminder, "Pay Rent", "Mon 1 Feb · Every month"),
    // Choosing a calendar or list
    .init("Budget review tomorrow 2pm in my Work calendar", .event, "Budget Review", "Tomorrow, 2–3pm · Work"),
    .init("eggs tomorrow on my shopping list", .reminder, "Eggs", "Tomorrow · Shopping"),
    // Title case, without the lead-in
    .init("go buy a bottle of water for dad tomorrow", .reminder, "Buy a Bottle of Water for Dad", "Tomorrow"),
    .init("i need to update my iPhone tomorrow", .reminder, "Update My iPhone", "Tomorrow"),
    .init("go to the gym tomorrow", .reminder, "Go to the Gym", "Tomorrow"),
    .init("follow-up with GP tomorrow 9am", .event, "Follow-Up with GP", "Tomorrow, 9–10am"),
    // Priority, alerts and extras
    .init("urgent call the bank tomorrow", .reminder, "Call the Bank", "Tomorrow · High priority"),
    .init("pay rent tomorrow !!", .reminder, "Pay Rent", "Tomorrow · Medium priority"),
    .init("tidy shed on Saturday low priority", .reminder, "Tidy Shed", "Sat 9 Jan · Low priority"),
    .init("Urgent meeting with Sam tomorrow 2pm", .event, "Urgent Meeting with Sam", "Tomorrow, 2–3pm"),
    .init("Dinner with Mum tomorrow 6pm, remind me 30 mins before", .event, "Dinner with Mum", "Tomorrow, 6–7pm · 30 min before"),
    .init("Flight tomorrow at 2pm with a 2 hour alert", .event, "Flight", "Tomorrow, 2–3pm · 2 hours before"),
    .init("yoga class every Monday at 6pm until 1 March", .event, "Yoga Class", "Mon 11 Jan, 6–7pm · Every Mon until Mon 1 Mar"),
    // Words that only look like dates, times or places
    .init("buy sun cream tomorrow", .reminder, "Buy Sun Cream", "Tomorrow"),
    .init("put the washing on tomorrow", .reminder, "Put the Washing On", "Tomorrow"),
    .init("look at flats tomorrow at 5pm", .reminder, "Look at Flats", "Tomorrow, 5pm"),
    .init("buy milk at Tesco tomorrow", .reminder, "Buy Milk at Tesco", "Tomorrow"),
    .init("Meeting tomorrow 2pm at 10 Downing Street", .event, "Meeting", "Tomorrow, 2–3pm · 10 Downing Street"),
    .init("watch 24 tomorrow", .reminder, "Watch 24", "Tomorrow"),
]

@Test(arguments: phrases)
func understands(_ p: Phrase) {
    let e = Parser.parse(p.text, settings: settings)
    #expect(e.kind == p.kind)
    #expect(e.title == p.title)
    #expect(e.details(settings) == p.details)
    #expect(e.missing.isEmpty)
}

@Test func asksForMissingDetails() {
    #expect(Parser.parse("Dinner with Mum tomorrow", settings: settings).missing == [.time])
    #expect(Parser.parse("buy milk", settings: settings).missing == [.date])
    #expect(Parser.parse("Dinner with Mum", settings: settings).missing == [.date, .time])
    #expect(Parser.parse("tomorrow at 5pm", settings: settings).missing == [.title])
    #expect(Parser.parse("buy milk tomorrow", settings: settings).hint == "Add a time, like 5pm or evening")
}

@Test(arguments: [
    ("5pm", "Fri 8 Jan, 5–6pm"), ("7", "Fri 8 Jan, 7–8pm"), ("evening", "Fri 8 Jan, 5–6pm"),
    ("tomorrow morning", "Tomorrow, 9–10am"), ("all day", "Fri 8 Jan, all day"), ("2-4pm", "Fri 8 Jan, 2–4pm"),
])
func acceptsAnswers(_ answer: String, _ expected: String) {
    let e = Parser.parse("Dinner with Mum on Friday", answer: answer, settings: settings)
    #expect(e.title == "Dinner with Mum")
    #expect(e.details(settings) == expected)
    #expect(e.missing.isEmpty)
}

@Test func modeOverridesGuess() {
    #expect(Parser.parse("buy milk tomorrow 5pm", mode: .calendar, settings: settings).kind == .event)
    #expect(Parser.parse("Dinner with Mum tomorrow 6pm", mode: .reminder, settings: settings).kind == .reminder)
}

@Test func usesCustomTimesAndLength() {
    var s = settings
    s.dayParts[.night] = .init(21, 30)
    s.defaultMinutes = 30
    #expect(Parser.parse("remind me to read tomorrow night", settings: s).details(s) == "Tomorrow, 9:30pm")
    #expect(Parser.parse("Dentist tomorrow 3pm", settings: s).details(s) == "Tomorrow, 3–3:30pm")
}

/// Every partly typed phrase is parsed for the preview, so none may crash.
@Test func survivesPartialTyping() {
    for p in phrases + [.init("🎂 Mum’s birthday 31/02 at 99:99 every 0 days in 5", .event, "", "")] {
        for i in p.text.indices { _ = Parser.parse(String(p.text[...i]), settings: settings).details(settings) }
    }
}

@Test func readsNotesAndLinks() {
    let e = Parser.parse("Call with Ana tomorrow 2pm https://example.com/a?b=12:30 notes: bring the 3pm figures", settings: settings)
    #expect(e.title == "Call with Ana")
    #expect(e.link == "https://example.com/a?b=12:30")
    #expect(e.notes == "bring the 3pm figures")
    #expect(e.details(settings) == "Tomorrow, 2–3pm")
}

/// Without a chosen place, nothing the user typed may be lost.
@Test func keepsArrivalWordsUntilAPlaceIsPicked() {
    let text = "buy milk when I get to Tesco tomorrow"
    let typed = Parser.parse(text, settings: settings), picked = Parser.parse(text, placePicked: true, settings: settings)
    #expect(typed.title == "Buy Milk When I Get to Tesco")
    #expect(typed.arrival == Arrival(place: "Tesco", leaving: false))
    #expect(picked.title == "Buy Milk")
    #expect(Parser.parse("post letter when I leave work tomorrow", settings: settings).arrival == Arrival(place: "work", leaving: true))
}

@Test func highlightsTheRightWords() {
    let text = "Dinner with Mum at 6pm tmrw at McDonalds"
    let words = Parser.parse(text, settings: settings).highlights.map { (text as NSString).substring(with: $0.range).trimmingCharacters(in: .whitespaces) }
    #expect(words == ["at 6pm", "tmrw", "at McDonalds"])
}

@Test func buttonsChangeTheEntry() {
    var e = Parser.parse("Dinner with Mum tomorrow", settings: settings)
    let day = e.start!
    e.setTimes(start: day.addingTimeInterval(18 * 3600), end: day.addingTimeInterval(17 * 3600), hasTime: true, isAllDay: false, settings)
    #expect(e.missing.isEmpty)
    #expect(e.details(settings) == "Tomorrow, 6–7pm")
    e.setRepeat(Repeat(.week, weekdays: [2]), settings)
    #expect(e.details(settings) == "Mon 11 Jan, 6–7pm · Every Mon")
}

/// None of these mean anything sensible, but they mustn't crash the app.
@Test(arguments: ["every 99999999999999999999 days", "party in 99999999999999999999 days", "party in 99999999999999999999 weeks", "party in 99999999999999999999 months",
                  "party in 99999999999999999999 years", "party in 99999999999999999999 hours", "lunch tomorrow at 1pm remind me 99999999999999999999 minutes before",
                  "lunch tomorrow at 1pm for 99999999999999999999 hours", "dinner at ٣pm", "dinner at 3:٣٠", "dinner ٣/٤", "dinner ٣ march", "dinner on the ٣rd", "quarter to 0", "half past 0"])
func oddNumbersNeverCrash(_ text: String) {
    let e = Parser.parse(text, settings: settings)
    #expect(!e.title.isEmpty || !e.missing.isEmpty)
    _ = e.details(settings)
}

@Test func quarterToMidnightIsLate() {
    #expect(PhraseScanner.clock("quarter to 0")?.hour == 23 && PhraseScanner.clock("quarter to 1")?.hour == 12 && PhraseScanner.clock("quarter to 13")?.hour == 12)
}
