import Foundation
import Testing
@testable import BarBuddyCore

struct SumTests {
    /// Answers marked * were checked against Apple's Calculator.
    @Test(arguments: [
        ("(12+34)*2.5", "115") /* * */, ("200+10%", "220") /* * */, ("15%*80", "12") /* * */, ("√(16)+2^3", "12") /* * */, ("80-25%*2", "79.5") /* * */,
        ("-2^2", "-4") /* * */, ("2^3^2", "512") /* * */, ("10%+5", "5.1") /* * */, ("2(3+4)", "14") /* * */,
        ("0.1+0.2", "0.3"), ("1/3*3", "1"), ("1/3", "0.333333333333333"), ("123456789*987654321", "121,932,631,112,635,269"), ("1,250 + 750", "2,000"),
        ("5 x 3", "15"), ("5x3", "15"), ("5 × 3 ÷ 2", "7.5"), ("5 plus 3", "8"), ("12 divided by 4", "3"), ("7 times 6", "42"), ("what's 5*3?", "15"), ("5*3=", "15"),
        ("20% of 85", "17"), ("20% off 50", "40"), ("15 percent of 200", "30"), ("£45.50 + 20%", "54.6"), ("9 squared", "81"), ("square root of 144", "12"), ("sqrt(2)^2", "2"), ("√9", "3"),
        ("5!", "120"), ("2*pi", "6.28318530717959"), (".5*4", "2"), ("25/12", "2.08333333333333"), ("10-4", "6"), ("--5+1", "6"), ("3 - -2", "5"), ("2**10", "1,024"), ("5²", "25"),
        ("2^64", "18,446,744,073,709,551,616"), ("1000000*1000000", "1,000,000,000,000"), ("4^0.5", "2"), ("2^-1", "0.5"), ("8-20", "-12"), ("(1+2", "3"), ("12+3*", "15"),
    ])
    func answers(_ typed: String, _ answer: String) { #expect(Sum.read(typed)?.answer == answer, "\(typed)") }

    @Test(arguments: ["Dinner with Mum", "25/12/2026", "2026-12-25", "05/12", "07700-900123", "12", "-5", "50%", "", "buy 3+ eggs", "14:30", "5 10", "3-5pm", "tea 5m", "pomo 25/5", "lunch 25/12", "+", "()", "1.2.3+4", "x", "5 x a week",
                      "3-10 aug", "urgent!!", "call mum - urgent"])
    func notSums(_ typed: String) { #expect(Sum.read(typed)?.answer == nil && Sum.read(typed)?.problem == nil, "\(typed)") }

    @Test func problems() {
        #expect(Sum.read("5/0")?.problem == "Can't divide by zero")
        #expect(Sum.read("√(-4)")?.problem == "That doesn't have an answer")
        #expect(Sum.read("9^999")?.problem == "That's too big to work out")
        #expect(Sum.read("100!")?.problem == "That's too big to work out")
        #expect(Sum.read(String(repeating: "(", count: 200) + "1+1") == nil)
    }

    @Test func half() {
        #expect(Sum.isStarted("12+") && Sum.isStarted("12*(") && !Sum.isStarted("12") && !Sum.isStarted("dinner -") && !Sum.isStarted("25/12/2026"))
    }

    @Test func writing() {
        let s = Sum.read("1250.50*2")!
        #expect(s.shown == "1,250.50 × 2" && s.answer == "2,501" && s.plainAnswer == "2501")
        #expect(s.link?.absoluteString == "calc://1250.50*2")
        #expect(Sum.read("20% of 85")?.link?.absoluteString == "calc://20%25*85")
        #expect(Sum.read("√9+1")?.link.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.host } == "√(9)+1")
        #expect(Sum.read("0.0000000001/1000")?.answer == "1e-13")
    }
}
