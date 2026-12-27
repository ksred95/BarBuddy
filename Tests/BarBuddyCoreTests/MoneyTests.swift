import Foundation
import Testing
@testable import BarBuddyCore

struct MoneyTests {
    private func short(_ text: String, _ home: String = "GBP") -> String? {
        MoneyPhrase.read(text, home: home).map { "\($0.amount) \($0.from.code)" + ($0.to.map { " > " + $0.code } ?? "") }
    }

    @Test(arguments: [
        ("£5", "5 GBP"), ("5gbp", "5 GBP"), ("5 GBP", "5 GBP"), ("5 pounds", "5 GBP"), ("5 quid", "5 GBP"), ("gbp 5", "5 GBP"), ("£1,250.50", "1250.5 GBP"), ("£.50", "0.5 GBP"), ("50p", "0.5 GBP"), ("99 pence", "0.99 GBP"),
        ("£5 to USD", "5 GBP > USD"), ("5 gbp to $", "5 GBP > USD"), ("5 pounds in dollars", "5 GBP > USD"), ("$20 in £", "20 USD > GBP"), ("how much is 20 euros in pounds?", "20 EUR > GBP"), ("convert 100 usd into yen", "100 USD > JPY"),
        ("£5=€", "5 GBP > EUR"), ("€10 → usd", "10 EUR > USD"), ("gbp to usd", "1 GBP > USD"), ("£5 to pounds", "5 GBP"), ("5 us dollars to canadian dollars", "5 USD > CAD"), ("A$50 to nz$", "50 AUD > NZD"), ("100 kr to £", "100 SEK > GBP"),
        ("£5k", "5000 GBP"), ("£1.5m in euros", "1500000 GBP > EUR"), ("2 million yen", "2000000 JPY"), ("5 thousand baht to £", "5000 THB > GBP"), ("£20*3 to usd", "60 GBP > USD"), ("20 try to gbp", "20 TRY > GBP"), ("50 cents to £", "0.5 USD > GBP"),
        ("£5 to", "5 GBP"), ("£5 to u", "5 GBP"), ("£5 in doll", "5 GBP"),
        ("5 gbp to azerbaijan", "5 GBP > AZN"), ("5 uk to USD", "5 GBP > USD"), ("20 the US to the UK", "20 USD > GBP"), ("5 u.k. to spain", "5 GBP > EUR"), ("£5 to azer", "5 GBP"), ("50 lari to £", "50 GEL > GBP"), ("£5 to gel", "5 GBP > GEL"), ("5mdl", "5 MDL"), ("5 egyptian pounds", "5 EGP"),
    ])
    func reads(_ typed: String, _ expected: String) { #expect(short(typed) == expected, "\(typed)") }

    @Test(arguments: ["Pay Sam £5", "£5 to Sam", "£5 to Sam tomorrow", "lunch £5", "5 pounds of flour", "£", "5", "try 5", "5c", "5m", "£5 lunch with Sam", "£20*3", "£1,2", "in 5 minutes", "tea 5m", "5pm", "10 in", "", "email to usd", "buy euros", "£5 tomorrow", "won", "5 a day", "5 turkey", "uk to usa", "£5 to Jordan tomorrow", "all in", "all 5", "mad to"])
    func leavesAlone(_ typed: String) { #expect(short(typed) == nil, "\(typed)") }

    @Test func dollarsFollowTheUser() {
        #expect(short("$5", "AUD") == "5 AUD" && short("$5", "GBP") == "5 USD" && short("5 usd", "AUD") == "5 USD" && short("5 kr", "DKK") == "5 DKK")
    }

    @Test(arguments: [("5", "5 GBP"), ("5 to usd", "5 GBP > USD"), ("1,250.50 in euros", "1250.5 GBP > EUR"), ("5k to $", "5000 GBP > USD"), ("$5", "5 USD"), ("hello", nil), ("", nil), ("5 to Sam", nil)] as [(String, String?)])
    func currencyModeTakesBareNumbers(_ typed: String, _ expected: String?) {
        #expect(MoneyPhrase.readAlways(typed, home: "GBP").map { "\($0.amount) \($0.from.code)" + ($0.to.map { " > " + $0.code } ?? "") } == expected, "\(typed)")
    }

    @Test func wordsAreNeverShared() {
        let words = Currency.all.flatMap { [$0.code.lowercased()] + $0.words }
        #expect(Set(words).count == words.count && Currency.official.count == 30)
        #expect(words.allSatisfy { $0 == $0.lowercased() })
    }

    private let xml = Data("""
    <Cube><Cube time='2026-12-24'><Cube currency='USD' rate='1.0695'/><Cube currency='JPY' rate='173.21'/><Cube currency='GBP' rate='0.83718'/><Cube currency='SEK' rate='11.2380'/>
    <Cube currency='IDR' rate='19709.66'/><Cube currency='CHF' rate='0.9249'/><Cube currency='AUD' rate='1.6412'/><Cube currency='CAD' rate='1.5362'/><Cube currency='CNY' rate='7.1433'/><Cube currency='NZD' rate='1.9855'/><Cube currency='INR' rate='99.3505'/></Cube></Cube>
    """.utf8)

    @Test func converts() throws {
        let r = try #require(Rates(xml: xml, fetched: Date(timeIntervalSince1970: 0)))
        func write(_ n: Decimal, _ a: String, _ b: String) -> String? { r.convert(n, a, b).map { Currency.find(b)!.write($0) } }
        #expect(r.day == "2026-12-24" && r.perEuro.count == 12)
        #expect(write(5, "GBP", "USD") == "$6.39") // 5 × 1.0695 ÷ 0.83718 = 6.3875
        #expect(write(5, "GBP", "JPY") == "¥1,034" && write(1000, "GBP", "EUR") == "€1,194.49" && write(5, "EUR", "SEK") == "56.19 kr")
        #expect(write(1, "IDR", "GBP") == "£0.0000425" && write(0, "GBP", "USD") == "$0.00" && write(100, "USD", "USD") == "$100.00")
        #expect(r.convert(5, "GBP", "XXX") == nil)
        #expect(try JSONDecoder().decode(Rates.self, from: JSONEncoder().encode(r)) == r)
    }

    @Test func refusesAnythingElse() {
        #expect(Rates(xml: Data("<html>Please sign in to the Wi-Fi</html>".utf8), fetched: Date()) == nil)
        #expect(Rates(xml: xml.prefix(200), fetched: Date()) == nil)
    }
}
