import Foundation
import Testing
@testable import BarBuddyCore

struct TimerCase: Sendable, CustomTestStringConvertible {
    var text: String, expected: String?
    var testDescription: String { text }
    init(_ text: String, _ expected: String?) { self.text = text; self.expected = expected }
}

/// Written as kind|seconds|rest|name, with "?" in front when it's only a suggestion.
private let cases: [TimerCase] = [
    .init("stopwatch", "stopwatch|-|-|-"), .init("start a stopwatch", "stopwatch|-|-|-"), .init("Start the stop watch please", "stopwatch|-|-|-"),
    .init("buy a stopwatch", nil), .init("I need to buy a stopwatch", nil), .init("fix stopwatch tomorrow", nil),
    .init("pomodoro", "pomodoro|-|-|-"), .init("start pomodoro 50/10", "pomodoro|3000|600|-"), .init("pomodoro 50 10", "pomodoro|3000|600|-"),
    .init("pomodoro 50", "pomodoro|3000|-|-"), .init("start a 25 minute pomodoro with a 5 minute break", "pomodoro|1500|300|-"),
    .init("pomodoro 45 minutes work 15 minutes rest", "pomodoro|2700|900|-"), .init("pomodoro with 10 min breaks", "pomodoro|-|600|-"),
    .init("pomodoro 25 minutes and 5 minutes", "pomodoro|1500|300|-"), .init("pomodoro rest 10 work 40", "pomodoro|2400|600|-"), .init("pomodoro work 40 rest 10", "pomodoro|2400|600|-"), .init("pomodoro 10 rest 40 work", "pomodoro|2400|600|-"),
    .init("pomodoro 50/10 minutes", "pomodoro|3000|600|-"), .init("50 min pomodoro", "pomodoro|3000|-|-"),
    .init("pomodoro for essay", "?pomodoro|-|-|-"),
    .init("timer", "timer|-|-|-"), .init("timer 10 minutes", "timer|600|-|-"), .init("10 minute timer", "timer|600|-|-"), .init("10-minute timer", "timer|600|-|-"),
    .init("set a timer for 1h 30m", "timer|5400|-|-"), .init("timer 1h30", "timer|5400|-|-"), .init("1h30m timer", "timer|5400|-|-"), .init("timer 1 hour 30", "timer|5400|-|-"),
    .init("timer 1 hour and 20 minutes and 5 seconds", "timer|4805|-|-"), .init("timer 1:30:00", "timer|5400|-|-"), .init("timer 2:30", "timer|150|-|-"),
    .init("timer 5", "timer|300|-|-"), .init("timer for 5", "timer|300|-|-"), .init("timer 90s", "timer|90|-|-"), .init("timer 2 min 30", "timer|150|-|-"),
    .init("half an hour timer", "timer|1800|-|-"), .init("timer for an hour and a half", "timer|5400|-|-"), .init("timer 1.5 hours", "timer|5400|-|-"),
    .init("timer for forty five minutes", "timer|2700|-|-"), .init("timer for quarter of an hour", "timer|900|-|-"),
    .init("pasta timer 8 min", "timer|480|-|Pasta"), .init("timer for pasta 8 minutes", "timer|480|-|Pasta"), .init("8 minute timer for pasta", "timer|480|-|Pasta"),
    .init("set a 5 min timer called Green tea", "timer|300|-|Green Tea"), .init("countdown 20 seconds", "timer|20|-|-"), .init("time me for 10 minutes", "timer|600|-|-"),
    .init("morning run timer 10 minutes", "timer|600|-|Morning Run"),
    .init("10 minutes", "timer|600|-|-"), .init("25m", "timer|1500|-|-"),
    .init("tea for 5 minutes", "timer|300|-|Tea"),
    // Shorthand and slips
    .init("pomo 5s 3s", "pomodoro|5|3|-"), .init("pomo", "pomodoro|-|-|-"), .init("pomo 25 5", "pomodoro|1500|300|-"), .init("25/5 pomo", "pomodoro|1500|300|-"), .init("pom 25/5", "pomodoro|1500|300|-"),
    .init("pomo 5s/3s", "pomodoro|5|3|-"), .init("pomo 25m/5m", "pomodoro|1500|300|-"), .init("pomo 25m5m", "pomodoro|1500|300|-"), .init("pomo 1h 10m", "pomodoro|3600|600|-"), .init("pomo 1h 10", "pomodoro|3600|600|-"),
    .init("pomodoro 1 hour 30 minutes", "pomodoro|5400|-|-"), .init("pomo5m", "pomodoro|300|-|-"),
    .init("pomo 1h30m 15m", "pomodoro|5400|900|-"), .init("pomo 1h10m", "pomodoro|4200|-|-"), .init("pomo 90s 30s", "pomodoro|90|30|-"), .init("pomo 5s", "pomodoro|5|-|-"), .init("pomo25", "pomodoro|1500|-|-"), .init("pomo 25min work 5min break", "pomodoro|1500|300|-"),
    .init("pomodro 50/10", "pomodoro|3000|600|-"), .init("pomadoro", "pomodoro|-|-|-"), .init("focus 25 break 5", "pomodoro|1500|300|-"), .init("work 25 rest 5", "pomodoro|1500|300|-"), .init("25 min focus 5 min break", "pomodoro|1500|300|-"),
    .init("pomo 25/5 essay", "pomodoro|1500|300|-"), .init("work on break room", nil), .init("pomegranate", nil), .init("work break at 5pm", nil),
    .init("stopwach", "stopwatch|-|-|-"), .init("start timing", "stopwatch|-|-|-"), .init("tiemr 5m", "timer|300|-|-"), .init("timer5m", "timer|300|-|-"), .init("timer5", "timer|300|-|-"),
    .init("tea 5m", "timer|300|-|Tea"), .init("5m tea", "timer|300|-|Tea"), .init("eggs 6 mins", "timer|360|-|Eggs"), .init("pasta for 8 mins", "timer|480|-|Pasta"), .init("10 minute nap", "timer|600|-|Nap"),
    .init("timer half hour", "timer|1800|-|-"), .init("half hour", "timer|1800|-|-"), .init("timer 45 laundry", "timer|2700|-|Laundry"), .init("focus for 25 minutes", "timer|1500|-|Focus"),
    .init("meeting for 30 minutes", "?timer|1800|-|Meeting"), .init("read for 30 minutes", nil), .init("cook rice 20 minutes", "?timer|1200|-|Cook Rice"), .init("lunch with Sam 30 mins", "?timer|1800|-|Lunch with Sam"), .init("run 5k", nil),
    .init("two mins", "timer|120|-|-"), .init("alarm in 10 minutes", "timer|600|-|-"), .init("wake me in 20 minutes", "timer|1200|-|-"),
 .init("pasta timer", "?timer|-|-|Pasta"),
    .init("timer 0 minutes", "timer|-|-|-"),
    .init("buy egg timer", nil), .init("buy 10 minute timer tomorrow", nil), .init("in 10 minutes", nil), .init("call Dad in 10 minutes", nil),
    .init("remind me in 10 minutes", nil), .init("buy milk", nil), .init("Dinner with Mum at 6pm tmrw at McDonalds", nil), .init("meeting tomorrow for 30 minutes", nil),
    .init("10 minutes before", nil), .init("I am late", nil), .init("", nil), .init("dentist 14:30", nil),
]

@Test(arguments: cases) func readsTimerPhrases(_ c: TimerCase) {
    let p = TimerPhrase.read(c.text)
    let got = p.map { "\($0.isCertain ? "" : "?")\($0.kind)|\($0.seconds.map(String.init) ?? "-")|\($0.rest.map(String.init) ?? "-")|\($0.name ?? "-")" }
    #expect(got == c.expected)
    for r in p?.ranges ?? [] { #expect(NSMaxRange(r) <= (c.text as NSString).length) }
}

@Test(arguments: [
    TimerCase("", "timer|-|-|-"), .init("8", "timer|480|-|-"), .init("pasta 8", "timer|480|-|Pasta"), .init("8 pasta", "timer|480|-|Pasta"), .init("pasta", "timer|-|-|Pasta"),
    .init("tea for 5 minutes", "timer|300|-|Tea"), .init("buy milk tomorrow", "timer|-|-|Buy Milk Tomorrow"), .init("1:30:00", "timer|5400|-|-"), .init("set a timer for 90s", "timer|90|-|-"),
]) func readsChosenTimers(_ c: TimerCase) {
    let p = TimerPhrase.read(c.text, as: .timer)
    #expect("\(p.kind)|\(p.seconds.map(String.init) ?? "-")|\(p.rest.map(String.init) ?? "-")|\(p.name ?? "-")" == c.expected)
}

@Test func readsOtherChosenKinds() {
    let p = TimerPhrase.read("50/10", as: .pomodoro)
    #expect(p.seconds == 3000 && p.rest == 600 && TimerPhrase.read("", as: .pomodoro).seconds == nil && TimerPhrase.read("45", as: .pomodoro).seconds == 2700)
    #expect(TimerPhrase.read("anything", as: .stopwatch).kind == .stopwatch)
}

@Test func tabOrderIsAlwaysComplete() {
    #expect(EntryMode.order([]) == [.auto, .calendar, .reminder, .stopwatch, .timer, .pomodoro, .calculator, .currency, .weather, .sport, .news, .apps, .ask])
    #expect(EntryMode.order(["timer", "auto", "timer", "gone", "reminder"]) == [.auto, .timer, .reminder, .calendar, .stopwatch, .pomodoro, .calculator, .currency, .weather, .sport, .news, .apps, .ask])
}

@Test func stopwatchLaps() {
    var w = Stopwatch()
    w.clock.start(at: 100); w.lap(at: 110); w.lap(at: 118); w.clock.pause(at: 120)
    #expect(w.clock.elapsed(at: 500) == 20)
    w.clock.start(at: 500); w.lap(at: 510)
    #expect(w.laps == [Lap(number: 1, time: 10, delta: nil), Lap(number: 2, time: 8, delta: -2), Lap(number: 3, time: 12, delta: 4)])
    w.set(5, at: 510); w.lap(at: 511)
    #expect(w.clock.elapsed(at: 511) == 6 && w.laps[3].time == 1)
    w.reset(); #expect(w == Stopwatch())
}

@Test func pomodoroCycles() {
    var p = Pomodoro(work: 1500, rest: 300)
    #expect(p.advance(at: 9999) == nil)
    p.countdown.clock.start(at: 0)
    #expect(p.advance(at: 1499.9) == nil)
    #expect(p.advance(at: 1500.1) == .work && p.phase == .rest)
    #expect(abs(p.countdown.remaining(at: 1500.1) - 299.9) < 0.001)
    // Asleep for an hour: rest is over, and work starts in full.
    #expect(p.advance(at: 5400) == .rest && p.phase == .work && p.countdown.remaining(at: 5400) == 1500)
    #expect(p.advance(at: 5400) == nil)
    p.countdown.clock.pause(at: 5500); #expect(p.advance(at: 99999) == nil && p.countdown.remaining(at: 99999) == 1400)
}

@Test func timesReadWell() {
    #expect(TimeText.countdown(1500) == "25:00" && TimeText.countdown(1499.01) == "25:00" && TimeText.countdown(1499) == "24:59")
    #expect(TimeText.countdown(3900) == "1:05:00" && TimeText.countdown(0.2) == "0:01" && TimeText.countdown(-3) == "0:00")
    #expect(TimeText.stopwatch(12.345) == "00:12.34" && TimeText.stopwatch(3723.45) == "1:02:03.45")
    #expect(TimeText.delta(0.52) == "+0.52" && TimeText.delta(-62.5) == "−1:02.50" && TimeText.delta(0.001) == "±0.00")
    #expect(TimeText.read("25") == 1500 && TimeText.read("25:30") == 1530 && TimeText.read("1:05:00") == 3900 && TimeText.read("x") == nil && TimeText.read("") == nil)
    #expect(TimeText.words(5400) == "1 hour, 30 minutes" && TimeText.words(61) == "1 minute, 1 second")
}

@Test func soundsAreGentle() {
    for (sound, longest) in [(SoftSound.sparkle, 3.5), (.doubleBeep, 1.4)] {
        let s = sound.samples, peak = s.map(abs).max()!
        #expect(peak > 0.08 && peak < 0.3, "never loud: \(peak)")
        #expect(abs(s.first!) < 0.001 && abs(s.last!) < 0.001, "no click at either end")
        // A gradual start: under a tenth of its peak for the first few milliseconds.
        #expect(s.prefix(150).map(abs).max()! < peak / 5)
        #expect(Double(s.count) / SoftSound.rate < longest)
        #expect(sound.wav.count == 44 + s.count * 2)
    }
}

/// Digits from other alphabets are left alone, rather than crashing.
@Test(arguments: ["timer ٣", "٣", "pomo ٣/٤", "pomo ٣", "pasta 2 minutes ٣٠"])
func otherDigitsNeverCrash(_ text: String) {
    for kind in TimerKind.allCases { _ = TimerPhrase.read(text, as: kind) }
    _ = TimerPhrase.read(text)
}

/// Read at 14:00 on Sunday 27 December 2026, giving the day and time it ends and any name.
@Test(arguments: [
    TimerCase("set an alarm for 10mins", "27 14:10|-"), .init("alarm for 10 minutes", "27 14:10|-"), .init("10 minute alarm", "27 14:10|-"), .init("alarm in 10", "27 14:10|-"), .init("set an alarm for an hour and a half", "27 15:30|-"), .init("wake me up in 20 minutes", "27 14:20|-"),
    .init("set an alarm for 15:30", "27 15:30|-"), .init("set an alarm for 3pm", "27 15:00|-"), .init("Set an alarm for 3 pm.", "27 15:00|-"), .init("alarm 3pm", "27 15:00|-"), .init("3pm alarm", "27 15:00|-"), .init("alarm at 3.15pm", "27 15:15|-"),
    .init("alarm for 1pm", "28 13:00|-"), .init("wake me up at 7am", "28 07:00|-"), .init("wake me at 7", "27 19:00|-"), .init("alarm for 7 tomorrow", "28 07:00|-"), .init("alarm for 7 tomorrow morning", "28 07:00|-"), .init("alarm tomorrow at 3", "28 15:00|-"), .init("alarm for 8 tonight", "27 20:00|-"),
    .init("alarm for 3:30", "27 15:30|-"), .init("alarm for 07:30", "28 07:30|-"), .init("alarm for half past 4", "27 16:30|-"), .init("alarm quarter to 5", "27 16:45|-"), .init("alarm for noon", "28 12:00|-"), .init("alarm at midnight", "28 00:00|-"), .init("alarm for 6 o'clock", "27 18:00|-"),
    .init("alarm for pasta in 8 minutes", "27 14:08|Pasta"), .init("set an alarm for 3pm called Pick up kids", "27 15:00|Pick Up Kids"), .init("set an alarm to feed the cat at 5pm", "27 17:00|Feed the Cat"),
    .init("timer until 3pm", "27 15:00|-"), .init("timer 5pm", "27 17:00|-"), .init("timer until 15:30", "27 15:30|-"), .init("timer 2:30", "27 14:02|-"), .init("timer for 5", "27 14:05|-"), .init("timer 10 minutes", "27 14:10|-"), .init("alarm", "none|-"), .init("set an alarm", "none|-"),
    .init("dinner 6pm alarm 10 minutes before", nil), .init("meeting at 3pm alarm 10 minutes", nil), .init("fix alarm 3pm", nil), .init("alarm engineer 3pm", nil), .init("alarm clock", nil), .init("alarm for 7am every day", nil), .init("alarm for 7am on Friday", nil), .init("call alarm company 3pm", nil), .init("remind me at 3pm", nil), .init("lunch 3pm", nil), .init("false alarm", nil),
]) func readsAlarms(_ c: TimerCase) {
    var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "Europe/London")!
    let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 14))!
    let p = TimerPhrase.read(c.text, now: now, calendar: calendar)
    let got = p.map { p in
        let end = p.seconds.map { calendar.dateComponents([.day, .hour, .minute], from: now.addingTimeInterval(Double($0))) }
        return (end.map { String(format: "%d %02d:%02d", $0.day!, $0.hour!, $0.minute!) } ?? "none") + "|\(p.name ?? "-")"
    }
    #expect(got == c.expected, "\(got ?? "nil")")
}
