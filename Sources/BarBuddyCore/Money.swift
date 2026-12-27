import Foundation

public struct Currency: Sendable, Equatable, Identifiable {
    public var code: String, name: String, flag: String
    /// How amounts are written. Dollars and crowns say whose they are.
    var before = "", after = ""
    /// Other ways people write it, besides the code.
    var words: [String]
    /// Currencies without small change, such as yen.
    var isWhole = false
    public var id: String { code }

    init(_ code: String, _ name: String, _ flag: String, before: String = "", after: String = "", whole: Bool = false, _ words: [String]) {
        self.code = code; self.name = name; self.flag = flag; self.before = before; self.after = after; isWhole = whole; self.words = words
    }

    /// Every currency there are rates for.
    public static let all = official + more

    /// The ones the European Central Bank sets rates for, with the most used first.
    public static let official: [Currency] = [
        .init("GBP", "British Pound", "🇬🇧", before: "£", ["£", "pound", "pounds", "quid", "sterling", "pounds sterling", "pound sterling", "british pound", "british pounds", "uk pounds"]),
        .init("USD", "US Dollar", "🇺🇸", before: "$", ["us$", "us dollar", "us dollars", "american dollar", "american dollars", "bucks"]),
        .init("EUR", "Euro", "🇪🇺", before: "€", ["€", "euro", "euros"]),
        .init("JPY", "Japanese Yen", "🇯🇵", before: "¥", whole: true, ["¥", "yen", "japanese yen"]),
        .init("AUD", "Australian Dollar", "🇦🇺", before: "A$", ["a$", "au$", "australian dollar", "australian dollars", "aussie dollar", "aussie dollars"]),
        .init("CAD", "Canadian Dollar", "🇨🇦", before: "C$", ["c$", "ca$", "canadian dollar", "canadian dollars"]),
        .init("CHF", "Swiss Franc", "🇨🇭", before: "CHF ", ["franc", "francs", "swiss franc", "swiss francs"]),
        .init("CNY", "Chinese Yuan", "🇨🇳", before: "CN¥", ["yuan", "rmb", "renminbi", "cn¥", "chinese yuan"]),
        .init("INR", "Indian Rupee", "🇮🇳", before: "₹", ["₹", "rupee", "rupees", "indian rupee", "indian rupees"]),
        .init("NZD", "New Zealand Dollar", "🇳🇿", before: "NZ$", ["nz$", "new zealand dollar", "new zealand dollars", "kiwi dollars"]),
        .init("SEK", "Swedish Krona", "🇸🇪", after: " kr", ["swedish krona", "swedish kronor", "krona", "kronor"]),
        .init("NOK", "Norwegian Krone", "🇳🇴", after: " kr", ["norwegian krone", "norwegian kroner"]),
        .init("DKK", "Danish Krone", "🇩🇰", after: " kr", ["danish krone", "danish kroner"]),
        .init("PLN", "Polish Zloty", "🇵🇱", after: " zł", ["zł", "zloty", "zlotys", "złoty", "polish zloty"]),
        .init("CZK", "Czech Koruna", "🇨🇿", after: " Kč", ["kč", "koruna", "korunas", "czech koruna", "czech crowns"]),
        .init("HUF", "Hungarian Forint", "🇭🇺", after: " Ft", whole: true, ["forint", "forints", "hungarian forint"]),
        .init("RON", "Romanian Leu", "🇷🇴", after: " lei", ["leu", "lei", "romanian leu", "romanian lei"]),
        .init("ISK", "Icelandic Króna", "🇮🇸", after: " kr", whole: true, ["icelandic krona", "icelandic króna"]),
        .init("TRY", "Turkish Lira", "🇹🇷", before: "₺", ["₺", "lira", "turkish lira"]),
        .init("HKD", "Hong Kong Dollar", "🇭🇰", before: "HK$", ["hk$", "hong kong dollar", "hong kong dollars"]),
        .init("SGD", "Singapore Dollar", "🇸🇬", before: "S$", ["s$", "singapore dollar", "singapore dollars"]),
        .init("KRW", "South Korean Won", "🇰🇷", before: "₩", whole: true, ["₩", "won", "korean won"]),
        .init("THB", "Thai Baht", "🇹🇭", before: "฿", ["฿", "baht", "thai baht"]),
        .init("ZAR", "South African Rand", "🇿🇦", before: "R ", ["rand", "south african rand"]),
        .init("MXN", "Mexican Peso", "🇲🇽", before: "MX$", ["mx$", "peso", "pesos", "mexican peso", "mexican pesos"]),
        .init("BRL", "Brazilian Real", "🇧🇷", before: "R$", ["r$", "reais", "brazilian real", "brazilian reais"]),
        .init("IDR", "Indonesian Rupiah", "🇮🇩", before: "Rp ", whole: true, ["rupiah", "indonesian rupiah"]),
        .init("ILS", "Israeli Shekel", "🇮🇱", before: "₪", ["₪", "shekel", "shekels", "israeli shekel", "israeli shekels"]),
        .init("MYR", "Malaysian Ringgit", "🇲🇾", before: "RM ", ["ringgit", "malaysian ringgit"]),
        .init("PHP", "Philippine Peso", "🇵🇭", before: "₱", ["₱", "philippine peso", "philippine pesos"]),
    ]

    /// A chosen few that it doesn't, with rates from ExchangeRate-API.
    public static let more: [Currency] = [
        .init("GEL", "Georgian Lari", "🇬🇪", after: " ₾", ["₾", "lari", "laris", "georgian lari"]),
        .init("AED", "UAE Dirham", "🇦🇪", before: "AED ", ["dirham", "dirhams", "uae dirham", "uae dirhams", "emirati dirham", "emirati dirhams"]),
        .init("SAR", "Saudi Riyal", "🇸🇦", before: "SAR ", ["saudi riyal", "saudi riyals"]),
        .init("QAR", "Qatari Riyal", "🇶🇦", before: "QAR ", ["qatari riyal", "qatari riyals"]),
        .init("KWD", "Kuwaiti Dinar", "🇰🇼", before: "KWD ", ["kuwaiti dinar", "kuwaiti dinars"]),
        .init("BHD", "Bahraini Dinar", "🇧🇭", before: "BHD ", ["bahraini dinar", "bahraini dinars"]),
        .init("OMR", "Omani Rial", "🇴🇲", before: "OMR ", ["omani rial", "omani rials"]),
        .init("JOD", "Jordanian Dinar", "🇯🇴", before: "JOD ", ["jordanian dinar", "jordanian dinars"]),
        .init("EGP", "Egyptian Pound", "🇪🇬", before: "E£", ["e£", "egyptian pound", "egyptian pounds"]),
        .init("MAD", "Moroccan Dirham", "🇲🇦", before: "MAD ", ["moroccan dirham", "moroccan dirhams"]),
        .init("TND", "Tunisian Dinar", "🇹🇳", before: "TND ", ["tunisian dinar", "tunisian dinars"]),
        .init("UAH", "Ukrainian Hryvnia", "🇺🇦", before: "₴", ["₴", "hryvnia", "hryvnias", "ukrainian hryvnia"]),
        .init("RSD", "Serbian Dinar", "🇷🇸", after: " RSD", ["serbian dinar", "serbian dinars"]),
        .init("ALL", "Albanian Lek", "🇦🇱", after: " L", ["lek", "albanian lek"]),
        .init("BAM", "Bosnian Mark", "🇧🇦", after: " KM", ["bosnian mark", "bosnian marks"]),
        .init("MKD", "Macedonian Denar", "🇲🇰", after: " MKD", ["denar", "denars", "macedonian denar"]),
        .init("MDL", "Moldovan Leu", "🇲🇩", after: " MDL", ["moldovan leu", "moldovan lei"]),
        .init("AMD", "Armenian Dram", "🇦🇲", after: " ֏", ["֏", "armenian dram", "armenian drams"]),
        .init("AZN", "Azerbaijani Manat", "🇦🇿", before: "₼", ["₼", "manat", "azerbaijani manat"]),
        .init("KZT", "Kazakhstani Tenge", "🇰🇿", before: "₸", ["₸", "tenge", "kazakh tenge", "kazakhstani tenge"]),
        .init("UZS", "Uzbekistani Som", "🇺🇿", after: " UZS", whole: true, ["uzbek som", "uzbekistani som"]),
        .init("VND", "Vietnamese Dong", "🇻🇳", after: " ₫", whole: true, ["₫", "dong", "vietnamese dong"]),
        .init("TWD", "Taiwan Dollar", "🇹🇼", before: "NT$", ["nt$", "taiwan dollar", "taiwan dollars", "taiwanese dollar", "taiwanese dollars"]),
        .init("PKR", "Pakistani Rupee", "🇵🇰", before: "PKR ", ["pakistani rupee", "pakistani rupees"]),
        .init("LKR", "Sri Lankan Rupee", "🇱🇰", before: "LKR ", ["sri lankan rupee", "sri lankan rupees"]),
        .init("BDT", "Bangladeshi Taka", "🇧🇩", before: "৳", ["৳", "taka", "bangladeshi taka"]),
        .init("NPR", "Nepalese Rupee", "🇳🇵", before: "NPR ", ["nepalese rupee", "nepalese rupees"]),
        .init("KHR", "Cambodian Riel", "🇰🇭", before: "៛", whole: true, ["៛", "riel", "riels", "cambodian riel"]),
        .init("ARS", "Argentine Peso", "🇦🇷", before: "AR$", ["ar$", "argentine peso", "argentine pesos", "argentinian peso", "argentinian pesos"]),
        .init("CLP", "Chilean Peso", "🇨🇱", before: "CL$", whole: true, ["cl$", "chilean peso", "chilean pesos"]),
        .init("COP", "Colombian Peso", "🇨🇴", before: "CO$", whole: true, ["co$", "colombian peso", "colombian pesos"]),
        .init("PEN", "Peruvian Sol", "🇵🇪", before: "S/ ", ["peruvian sol", "peruvian soles"]),
        .init("UYU", "Uruguayan Peso", "🇺🇾", before: "UYU ", ["uruguayan peso", "uruguayan pesos"]),
        .init("CRC", "Costa Rican Colón", "🇨🇷", before: "₡", ["₡", "costa rican colon", "costa rican colón", "costa rican colones"]),
        .init("DOP", "Dominican Peso", "🇩🇴", before: "RD$", ["rd$", "dominican peso", "dominican pesos"]),
        .init("JMD", "Jamaican Dollar", "🇯🇲", before: "J$", ["j$", "jamaican dollar", "jamaican dollars"]),
        .init("KES", "Kenyan Shilling", "🇰🇪", before: "KSh ", ["ksh", "kenyan shilling", "kenyan shillings"]),
        .init("NGN", "Nigerian Naira", "🇳🇬", before: "₦", ["₦", "naira", "nigerian naira"]),
        .init("GHS", "Ghanaian Cedi", "🇬🇭", before: "GH₵", ["₵", "gh₵", "cedi", "cedis", "ghanaian cedi", "ghanaian cedis"]),
        .init("MUR", "Mauritian Rupee", "🇲🇺", before: "MUR ", ["mauritian rupee", "mauritian rupees"]),
    ]
    private static let moreCodes = Set(more.map(\.code))
    public var isMore: Bool { Self.moreCodes.contains(code) }
    /// These divide into a thousand, not a hundred.
    private static let thousandths: Set<String> = ["KWD", "BHD", "OMR", "JOD", "TND"]
    /// Codes that are also everyday words, so they only count after an amount.
    static let everydayWords: Set<String> = ["try", "all", "mad", "pen", "cop"]
    public static func find(_ code: String) -> Currency? { all.first { $0.code == code } }
    public static func == (a: Currency, b: Currency) -> Bool { a.code == b.code }

    /// Where each one is spent. Typing the place means its currency.
    private static let places: [String: [String]] = [
        "GBP": ["uk", "united kingdom", "britain", "great britain", "england", "scotland", "wales", "northern ireland", "isle of man", "jersey", "guernsey"],
        "USD": ["us", "usa", "united states", "united states of america", "america", "puerto rico", "ecuador", "el salvador", "panama"],
        "EUR": ["europe", "eurozone", "austria", "belgium", "bulgaria", "croatia", "cyprus", "estonia", "finland", "france", "germany", "greece", "ireland", "republic of ireland", "italy", "latvia", "lithuania", "luxembourg", "malta", "netherlands", "holland", "portugal", "slovakia", "slovenia", "spain", "andorra", "monaco", "san marino", "vatican", "vatican city", "montenegro", "kosovo"],
        "JPY": ["japan"],
        "AUD": ["australia", "kiribati", "nauru", "tuvalu"],
        "CAD": ["canada"],
        "CHF": ["switzerland", "liechtenstein"],
        "CNY": ["china"],
        "INR": ["india"],
        "NZD": ["new zealand", "cook islands", "niue"],
        "SEK": ["sweden"],
        "NOK": ["norway"],
        "DKK": ["denmark", "greenland", "faroe islands"],
        "PLN": ["poland"],
        "CZK": ["czechia", "czech republic"],
        "HUF": ["hungary"],
        "RON": ["romania"],
        "ISK": ["iceland"],
        "TRY": ["turkey", "turkiye", "türkiye"],
        "HKD": ["hong kong"],
        "SGD": ["singapore"],
        "KRW": ["south korea", "korea"],
        "THB": ["thailand"],
        "ZAR": ["south africa"],
        "MXN": ["mexico"],
        "BRL": ["brazil"],
        "IDR": ["indonesia", "bali"],
        "ILS": ["israel", "palestine"],
        "MYR": ["malaysia"],
        "PHP": ["philippines"],
        "GEL": ["georgia"],
        "AED": ["uae", "united arab emirates", "emirates", "dubai", "abu dhabi"],
        "SAR": ["saudi arabia", "saudi"],
        "QAR": ["qatar"],
        "KWD": ["kuwait"],
        "BHD": ["bahrain"],
        "OMR": ["oman"],
        "JOD": ["jordan"],
        "EGP": ["egypt"],
        "MAD": ["morocco"],
        "TND": ["tunisia"],
        "UAH": ["ukraine"],
        "RSD": ["serbia"],
        "ALL": ["albania"],
        "BAM": ["bosnia", "bosnia and herzegovina"],
        "MKD": ["north macedonia", "macedonia"],
        "MDL": ["moldova"],
        "AMD": ["armenia"],
        "AZN": ["azerbaijan"],
        "KZT": ["kazakhstan"],
        "UZS": ["uzbekistan"],
        "VND": ["vietnam"],
        "TWD": ["taiwan"],
        "PKR": ["pakistan"],
        "LKR": ["sri lanka"],
        "BDT": ["bangladesh"],
        "NPR": ["nepal"],
        "KHR": ["cambodia"],
        "ARS": ["argentina"],
        "CLP": ["chile"],
        "COP": ["colombia"],
        "PEN": ["peru"],
        "UYU": ["uruguay"],
        "CRC": ["costa rica"],
        "DOP": ["dominican republic"],
        "JMD": ["jamaica"],
        "KES": ["kenya"],
        "NGN": ["nigeria"],
        "GHS": ["ghana"],
        "MUR": ["mauritius"],
    ]
    private static let codeByPlace = Dictionary(uniqueKeysWithValues: places.flatMap { code, names in names.map { ($0, code) } })
    static func place(_ name: String) -> Currency? {
        codeByPlace[name.hasPrefix("the ") ? String(name.dropFirst(4)) : name].flatMap(find)
    }

    /// "$" and "kr" mean the user's own, if theirs is written that way.
    static func meaning(_ word: String, home: String) -> Currency? {
        switch word {
        case "$", "dollar", "dollars": find(["AUD", "CAD", "NZD", "HKD", "SGD"].contains(home) ? home : "USD")
        case "kr", "krone", "kroner", "crowns": find(["SEK", "NOK", "DKK", "ISK"].contains(home) ? home : word == "kr" ? "SEK" : "NOK")
        default: all.first { $0.code.lowercased() == word || $0.words.contains(word) }
        }
    }
    static func isStart(_ word: String) -> Bool {
        word.isEmpty || (["dollars", "kroner"] + all.flatMap { [$0.code.lowercased()] + $0.words }).contains { $0.hasPrefix(word) } || "the ".hasPrefix(word)
            || codeByPlace.keys.contains { $0.hasPrefix(word.hasPrefix("the ") ? String(word.dropFirst(4)) : word) }
    }

    /// For example "£1,250.50", "¥866" or "56.19 kr".
    public func write(_ amount: Decimal) -> String {
        let usual = isWhole ? 0 : Self.thousandths.contains(code) ? 3 : 2
        var v = abs(amount), rounded = Decimal(), places = usual
        // Tiny amounts keep enough figures to mean something.
        let size = (v as NSDecimalNumber).doubleValue
        if size > 0, size < (isWhole ? 1 : 0.1) { places = min(12, 2 - Int(log10(size).rounded(.up)) + 1) }
        NSDecimalRound(&rounded, &v, places, .plain)
        var text = Sum.text(rounded, grouped: true)
        if places == usual, usual > 0, !text.contains("e") {
            let parts = text.split(separator: ".")
            text = parts[0] + "." + (parts.count > 1 ? String(parts[1]) : "").padding(toLength: usual, withPad: "0", startingAt: 0)
        }
        return (amount < 0 ? "-" : "") + before + text + after
    }
}

/// A typed amount of money, such as "£5", "5 pounds" or "5 gbp to $".
public struct MoneyPhrase: Equatable, Sendable {
    public var amount: Decimal
    public var from: Currency
    /// Nil shows the most used currencies.
    public var to: Currency?

    /// Reads text that is an amount of money and nothing else. `home` settles whose dollars "$" means.
    /// Without a conversion, "5 turkey" is more likely to be shopping, unless it's `surelyMoney`.
    public static func read(_ text: String, home: String = "GBP", surelyMoney: Bool = false) -> MoneyPhrase? {
        guard text.count < 120 else { return nil }
        var s = text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        func swap(_ pattern: String, _ with: String) { s = PhraseScanner.regex(pattern).stringByReplacingMatches(in: s, range: NSRange(location: 0, length: s.utf16.count), withTemplate: with) }
        swap(#"^(?:please )?(?:convert|exchange|what(?:'|’)?s|what is|how much is|how much are)\b ?"#, "")
        swap(#"[?. ]+$"#, "")
        swap(#"\bu\.s\.a\b\.?"#, "usa"); swap(#"\bu\.s\b\.?"#, "us"); swap(#"\bu\.k\b\.?"#, "uk")
        // Split at "to", "in", "=" and so on.
        var front = s, back: String?
        if let r = s.range(of: #" ?(?:\b(?:to|in|into|as|is)\b|=|→|->|>) ?"#, options: .regularExpression), r.lowerBound > s.startIndex {
            front = String(s[..<r.lowerBound]); back = String(s[r.upperBound...])
            if let rest = back, rest.hasPrefix("in ") || rest.hasPrefix("to ") { back = String(rest.dropFirst(3)) }
        }
        guard let (amount, from) = money(front, home, isAlone: back == nil, places: back != nil || surelyMoney) else { return nil }
        guard let back else { return MoneyPhrase(amount: amount, from: from) }
        guard let to = Currency.meaning(back, home: home) ?? Currency.place(back) else {
            // "£5 to u" is probably on its way to "£5 to usd".
            return Currency.isStart(back) ? MoneyPhrase(amount: amount, from: from) : nil
        }
        return MoneyPhrase(amount: amount, from: from, to: to == from ? nil : to)
    }

    /// Reads text already known to be about money, so a bare number is in the user's own currency.
    public static func readAlways(_ text: String, home: String) -> MoneyPhrase? {
        if let phrase = read(text, home: home, surelyMoney: true) { return phrase }
        guard let r = text.range(of: #"^\s*[\d.,]+( ?(k|m|bn|thousand|million|billion)\b)?"#, options: [.regularExpression, .caseInsensitive]) else { return nil }
        return read(text[r] + " " + home + text[r.upperBound...], home: home)
    }

    private static func money(_ text: String, _ home: String, isAlone: Bool, places: Bool) -> (Decimal, Currency)? {
        func meaning(_ word: String) -> Currency? { Currency.meaning(word, home: home) ?? (places ? Currency.place(word) : nil) }
        // "gbp to usd" means one pound.
        if !isAlone, !Currency.everydayWords.contains(text), let c = Currency.meaning(text, home: home) { return (1, c) }
        if let m = match(#"^(\d[\d,]*(?:\.\d+)?) ?(p|pence|c|cents?)$"#, text), let n = number(m[0]) {
            guard m[1].hasPrefix("c") else { return (n / 100, Currency.find("GBP")!) }
            // "5c" alone could be anything.
            return isAlone && m[1] == "c" ? nil : Currency.meaning("$", home: home).map { (n / 100, home == "EUR" ? Currency.find("EUR")! : $0) }
        }
        let figure = #"(\d[\d,]*(?:\.\d+)?|\.\d+)(k|m|bn|b| thousand| million| billion)?"#
        var amount: String, size: String, word: String
        if let m = match("^([^\\d.,]+?) ?" + figure + "$", text) { (word, amount, size) = (m[0], m[1], m[2]) }
        else if let m = match("^" + figure + " ?([^\\d.,]+)$", text) { (amount, size, word) = (m[0], m[1], m[2]) }
        // "£20*3 to usd" works the sum out first.
        else if !isAlone, let symbol = ["£", "€", "$", "¥", "₹"].first(where: text.contains), let v = Sum.read(text)?.value, v >= 0, let c = Currency.meaning(symbol, home: home) { return (v, c) }
        else { return nil }
        // The "m" of "5mdl" isn't a million.
        if !size.isEmpty, !size.hasPrefix(" "), meaning(word) == nil, meaning(size + word) != nil { word = size + word; size = "" }
        if meaning(word) == nil {
            // "5 million pounds" and "5 bucks" are split differently from "5m".
            guard let m = match(#"^(k|m|bn|b|thousand|million|billion) (.+)$"#, word), size.isEmpty else { return nil }
            size = m[0]; word = m[1]
        }
        // "try 5" is far more likely to be the word.
        if Currency.everydayWords.contains(word), !text.hasPrefix(amount) { return nil }
        guard var n = number(amount), let c = meaning(word) else { return nil }
        switch size.trimmingCharacters(in: .whitespaces) {
        case "k", "thousand": n *= 1000
        case "m", "million": n *= 1_000_000
        case "bn", "b", "billion": n *= 1_000_000_000
        default: break
        }
        return n < Decimal(sign: .plus, exponent: 18, significand: 1) ? (n, c) : nil
    }

    private static func number(_ text: String) -> Decimal? {
        if text.contains(","), match(#"^(\d{1,3}(?:,\d{3})+(?:\.\d+)?)$"#, text) == nil { return nil }
        let plain = text.replacingOccurrences(of: ",", with: "")
        return plain.count < 25 ? Decimal(string: plain.hasPrefix(".") ? "0" + plain : plain, locale: Locale(identifier: "en_US_POSIX")) : nil
    }

    private static func match(_ pattern: String, _ text: String) -> [String]? {
        let ns = text as NSString
        guard let m = PhraseScanner.regex(pattern).firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (1..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
    }
}

/// One day's exchange rates, from the European Central Bank or ExchangeRate-API.
public struct Rates: Codable, Equatable, Sendable {
    /// How much of each currency one euro buys.
    public var perEuro: [String: Decimal]
    /// The day they were set, such as "2026-12-24".
    public var day: String
    /// When they were last fetched.
    public var fetched: Date

    public init?(xml: Data, fetched: Date) {
        let text = String(decoding: xml, as: UTF8.self), ns = text as NSString, all = NSRange(location: 0, length: ns.length)
        func find(_ pattern: String) -> [[String]] {
            (try? NSRegularExpression(pattern: pattern))?.matches(in: text, range: all).map { m in (1..<m.numberOfRanges).map { ns.substring(with: m.range(at: $0)) } } ?? []
        }
        guard let day = find(#"time=['"](\d{4}-\d{2}-\d{2})['"]"#).first?[0] else { return nil }
        var found: [String: Decimal] = ["EUR": 1]
        for m in find(#"currency=['"]([A-Z]{3})['"]\s+rate=['"]([\d.]+)['"]"#) {
            if let rate = Decimal(string: m[1], locale: Locale(identifier: "en_US_POSIX")), rate > 0 { found[m[0]] = rate }
        }
        // A sign-in page on public Wi-Fi, or half a file, mustn't replace good rates.
        guard found["USD"] != nil, found["GBP"] != nil, found.count > 10 else { return nil }
        self.perEuro = found; self.day = day; self.fetched = fetched
    }

    /// Reads ExchangeRate-API's list, keeping only the currencies the central bank leaves out.
    public init?(json: Data, fetched: Date) {
        struct Reply: Decodable { var result: String, base_code: String, time_last_update_unix: Double, rates: [String: Decimal] }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: json), reply.result == "success", reply.base_code == "EUR" else { return nil }
        var found: [String: Decimal] = ["EUR": 1]
        for c in Currency.more { if let rate = reply.rates[c.code], rate > 0 { found[c.code] = rate } }
        guard found.count > 10 else { return nil }
        perEuro = found; self.fetched = fetched
        day = Self.day(Date(timeIntervalSince1970: reply.time_last_update_unix))
    }

    /// The date in London in winter, which is when both sources change theirs.
    public static func day(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(secondsFromGMT: 0); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    /// Both lists together. Where both have a currency, this one's rate is kept.
    public func adding(_ other: Rates?) -> Rates {
        var both = self
        if let other { both.perEuro.merge(other.perEuro) { mine, _ in mine } }
        return both
    }

    public func convert(_ amount: Decimal, _ from: String, _ to: String) -> Decimal? {
        guard let a = perEuro[from], let b = perEuro[to] else { return nil }
        return amount * b / a
    }

    public var date: Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return f.date(from: day)
    }
}
