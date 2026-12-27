import Foundation

/// A typed calculation, such as "20% of 85" or "(12+34)*2.5". It follows the same rules as
/// Apple's Calculator, so opening the sum there always shows the same answer.
public struct Sum: Equatable, Sendable {
    /// The sum tidied up for reading, such as "20% × 85".
    public var shown: String
    /// Nil when there is no answer, such as when dividing by zero.
    public var value: Decimal?
    public var problem: String?
    /// The sum as Calculator reads it.
    var expression: String

    /// Opens Calculator with the sum already worked out.
    public var link: URL? {
        var allowed = CharacterSet.alphanumerics.intersection(CharacterSet(charactersIn: "\u{0}"..."\u{7f}"))
        allowed.insert(charactersIn: "-.*()")
        return expression.addingPercentEncoding(withAllowedCharacters: allowed).flatMap { URL(string: "calc://" + $0) }
    }

    /// The answer for reading, with commas.
    public var answer: String? { value.map { Self.text($0, grouped: true) } }
    /// The answer for pasting elsewhere, without commas.
    public var plainAnswer: String? { value.map { Self.text($0, grouped: false) } }

    /// Reads text that is a sum and nothing else.
    public static func read(_ text: String) -> Sum? {
        guard var tokens = tokens(text) else { return nil }
        // While "12+3*" is being typed, "12+3" is still worth answering.
        while let last = tokens.last, last.isUnfinished { tokens.removeLast() }
        guard hasWork(tokens) else { return nil }
        let open = tokens.reduce(0) { $0 + ($1 == .open ? 1 : $1 == .close ? -1 : 0) }
        if open > 0 { tokens += Array(repeating: .close, count: open) }
        var reader = Reader(tokens: tokens)
        do {
            let value = try reader.whole()
            return Sum(shown: tokens.map(\.shown).joined(), value: value, problem: nil, expression: tokens.map(\.typed).joined())
        } catch Problem.zero { return Sum(shown: tokens.map(\.shown).joined(), value: nil, problem: "Can't divide by zero", expression: "") }
        catch Problem.tooBig { return Sum(shown: tokens.map(\.shown).joined(), value: nil, problem: "That's too big to work out", expression: "") }
        catch Problem.noAnswer { return Sum(shown: tokens.map(\.shown).joined(), value: nil, problem: "That doesn't have an answer", expression: "") }
        catch { return nil }
    }

    /// True for the start of a sum, such as "12+" or "(", which isn't an event or a reminder either.
    public static func isStarted(_ text: String) -> Bool {
        guard let tokens = tokens(text), let last = tokens.last else { return false }
        return last.isUnfinished || hasWork(tokens)
    }

    /// Whether there's something to work out, as "-5" and "50%" aren't really sums.
    private static func hasWork(_ tokens: [Token]) -> Bool {
        tokens.enumerated().contains { i, t in
            switch t {
            case .plus, .minus: i > 0 && !tokens[i - 1].isUnfinished
            case .times, .over, .power, .root, .factorial: true
            default: false
            }
        }
    }

    // MARK: Splitting it up

    enum Token: Equatable {
        case number(Decimal, String), pi, plus, minus, times, over, power, root, percent, factorial, open, close

        var isUnfinished: Bool { [.plus, .minus, .times, .over, .power, .root, .open].contains(self) }
        var shown: String {
            switch self {
            case .number(let n, let typed): typed.contains(".") ? Sum.grouped(typed) : Sum.text(n, grouped: true)
            case .plus: " + "; case .minus: " − "; case .times: " × "; case .over: " ÷ "
            default: typed
            }
        }
        var typed: String {
            switch self {
            case .number(_, let typed): typed
            case .pi: "π"; case .plus: "+"; case .minus: "-"; case .times: "*"; case .over: "/"; case .power: "^"
            case .root: "√"; case .percent: "%"; case .factorial: "!"; case .open: "("; case .close: ")"
            }
        }
    }

    static func tokens(_ text: String) -> [Token]? {
        guard text.count < 300, !text.contains(where: \.isNewline) else { return nil }
        var s = " " + text.lowercased() + " "
        func swap(_ pattern: String, _ with: String) { s = PhraseScanner.regex(pattern).stringByReplacingMatches(in: s, range: NSRange(location: 0, length: s.utf16.count), withTemplate: with) }
        // Dates and phone numbers aren't sums: 25/12/2026, 2026-12-25, 05/12, 07700 900-123.
        if PhraseScanner.regex(#"\b\d{1,2}([/.-])\d{1,2}\1(?:\d{2}|\d{4})\b|\b\d{4}-\d{2}-\d{2}\b|(?<![\d.])0\d"#).firstMatch(in: s, range: NSRange(location: 0, length: s.utf16.count)) != nil { return nil }
        swap(#"^\s*(?:what(?:'|’)?s|what\s+is|calculate|calc|work\s+out|how\s+much\s+is)\b"#, " ")
        swap(#"[?=\s]+$"#, " ")
        swap(#"[£$€¥]"#, " ")
        swap(#"(?<=\d),(?=\d{3}(?!\d))"#, "")
        // "20% off 50" is 50 − 20%.
        swap(#"^\s*(\d+(?:\.\d+)?)\s*(?:%|percent|per\s+cent)\s+off\s+(\d+(?:\.\d+)?)\s*$"#, " $2-$1%")
        swap(#"\bper\s?cent\b"#, "%")
        swap(#"(?<=%)\s*of\b"#, "*")
        swap(#"\b(?:multiplied\s+by|times|lots\s+of)\b"#, "*"); swap(#"\b(?:divided\s+by|over)\b"#, "/")
        swap(#"\bplus\b"#, "+"); swap(#"\b(?:minus|take\s+away|less)\b"#, "-")
        swap(#"\bto\s+the\s+power\s+(?:of\b)?"#, "^"); swap(#"\bsquared\b"#, "^2"); swap(#"\bcubed\b"#, "^3")
        swap(#"\b(?:the\s+)?square\s+root(?:\s+of)?\b|\bsqrt(?![a-z])"#, "√"); swap(#"\bpi\b"#, "π")
        // An x between numbers is a times sign.
        swap(#"(?<=[\d)%π!])\s*x\s*(?=[\d(√π.-]|$)"#, "*")
        s = s.replacingOccurrences(of: "**", with: "^")

        var found: [Token] = [], i = s.startIndex
        while i < s.endIndex {
            let c = s[i]
            if c.isWhitespace { i = s.index(after: i); continue }
            if c.isASCII, c.isNumber || c == "." {
                var end = i
                while end < s.endIndex, s[end].isASCII, s[end].isNumber || s[end] == "." { end = s.index(after: end) }
                var word = String(s[i..<end])
                // Two numbers in a row, such as "5 10", isn't a sum.
                guard word.filter({ $0 == "." }).count <= 1, word != ".", word.count <= 30 else { return nil }
                if case .number = found.last { return nil }
                if word.hasPrefix(".") { word = "0" + word }
                guard let n = Decimal(string: word, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
                found.append(.number(n, word)); i = end; continue
            }
            switch c {
            case "+": found.append(.plus)
            case "-", "−", "–": found.append(.minus)
            case "*", "×", "·": found.append(.times)
            case "/", "÷": found.append(.over)
            case "^": found.append(.power)
            case "²": found += [.power, .number(2, "2")]
            case "³": found += [.power, .number(3, "3")]
            case "√": found.append(.root)
            case "%": found.append(.percent)
            case "!": found.append(.factorial)
            case "π": found.append(.pi)
            case "(": found.append(.open)
            case ")": found.append(.close)
            default: return nil
            }
            i = s.index(after: i)
        }
        // A root needs brackets for Calculator to see how far it reaches.
        var tidy: [Token] = []
        for (n, token) in found.enumerated() {
            tidy.append(token)
            if n > 0, found[n - 1] == .root, token != .open {
                switch token { case .number, .pi: tidy.insert(.open, at: tidy.count - 1); tidy.append(.close); default: return nil }
            }
        }
        return tidy.isEmpty ? nil : tidy
    }

    // MARK: Working it out

    private enum Problem: Error { case unreadable, zero, tooBig, noAnswer }

    /// Reads left to right, with brackets, powers, then × and ÷, then + and −.
    private struct Reader {
        var tokens: [Token]
        var at = 0
        var depth = 0
        var next: Token? { at < tokens.count ? tokens[at] : nil }

        mutating func take(_ t: Token) -> Bool { if next == t { at += 1; return true }; return false }

        mutating func whole() throws -> Decimal {
            let v = try sum()
            guard next == nil else { throw Problem.unreadable }
            return try Sum.checked(v)
        }

        mutating func sum() throws -> Decimal {
            depth += 1; defer { depth -= 1 }
            guard depth < 60 else { throw Problem.unreadable }
            var total = try product().value
            while next == .plus || next == .minus {
                let adds = next == .plus; at += 1
                let part = try product()
                // "200 + 10%" adds a tenth of the 200.
                let change = part.isPercent ? try Sum.checked(total * part.value) : part.value
                total = try Sum.checked(adds ? total + change : total - change)
            }
            return total
        }

        mutating func product() throws -> (value: Decimal, isPercent: Bool) {
            var (value, isPercent) = try signed()
            while let t = next {
                if t == .times { at += 1; value *= try signed().value }
                else if t == .over {
                    at += 1
                    let by = try signed().value
                    if by == 0 { throw Problem.zero }
                    value /= by
                } else if t == .open || t == .root || t == .pi { value *= try signed().value } // "2(3+4)"
                else { break }
                value = try Sum.checked(value); isPercent = false
            }
            return (value, isPercent)
        }

        mutating func signed() throws -> (value: Decimal, isPercent: Bool) {
            depth += 1; defer { depth -= 1 }
            guard depth < 60 else { throw Problem.unreadable }
            if take(.minus) { let v = try signed(); return (-v.value, v.isPercent) }
            if take(.plus) { return try signed() }
            return try powered()
        }

        mutating func powered() throws -> (value: Decimal, isPercent: Bool) {
            let (base, isPercent) = try ended()
            guard take(.power) else { return (base, isPercent) }
            return (try Sum.raise(base, to: try signed().value), false) // From the right: 2^3^2 is 2^9.
        }

        mutating func ended() throws -> (value: Decimal, isPercent: Bool) {
            var value: Decimal, isPercent = false
            guard let t = next else { throw Problem.unreadable }
            at += 1
            switch t {
            case .number(let n, _): value = n
            case .pi: value = Decimal.pi
            case .open: value = try sum(); guard take(.close) else { throw Problem.unreadable }
            case .root:
                guard take(.open) else { throw Problem.unreadable }
                let inside = try sum()
                guard take(.close) else { throw Problem.unreadable }
                guard inside >= 0 else { throw Problem.noAnswer }
                value = try Sum.exact((inside as NSDecimalNumber).doubleValue.squareRoot())
            default: throw Problem.unreadable
            }
            while let t = next {
                if t == .percent { at += 1; value /= 100; isPercent = true }
                else if t == .factorial { at += 1; value = try Sum.factorial(value); isPercent = false }
                else { break }
            }
            return (value, isPercent)
        }
    }

    private static func checked(_ v: Decimal) throws -> Decimal {
        guard !v.isNaN, abs(v) < Decimal(sign: .plus, exponent: 100, significand: 1) else { throw Problem.tooBig }
        return v
    }

    private static func exact(_ d: Double) throws -> Decimal {
        if d.isNaN { throw Problem.noAnswer }
        guard d.isFinite, abs(d) < 1e100 else { throw Problem.tooBig }
        if abs(d) < 1e-100 { return 0 }
        return Decimal(string: "\(d)", locale: Locale(identifier: "en_US_POSIX")) ?? Decimal(d)
    }

    private static func raise(_ base: Decimal, to power: Decimal) throws -> Decimal {
        let b = (base as NSDecimalNumber).doubleValue, p = (power as NSDecimalNumber).doubleValue
        if b == 0, p < 0 { throw Problem.zero }
        let rough = try exact(pow(b, p))
        // Whole powers of whole numbers are worked out exactly while they fit.
        guard p >= 0, p <= 400, p == p.rounded(), abs(rough) < Decimal(sign: .plus, exponent: 36, significand: 1) else { return rough }
        var result = Decimal(1)
        for _ in 0..<Int(p) { result = try checked(result * base) }
        return result
    }

    private static func factorial(_ n: Decimal) throws -> Decimal {
        let d = (n as NSDecimalNumber).doubleValue
        guard d >= 0, d == d.rounded() else { throw Problem.noAnswer }
        guard d <= 69 else { throw Problem.tooBig }
        return try (0...Int(d)).dropFirst().reduce(Decimal(1)) { try checked($0 * Decimal($1)) }
    }

    // MARK: Writing it out

    private static func grouped(_ typed: String) -> String {
        let parts = typed.split(separator: ".", omittingEmptySubsequences: false)
        return (Decimal(string: String(parts[0])).map { text($0, grouped: true) } ?? String(parts[0])) + "." + (parts.dropFirst().first ?? "")
    }

    /// Whole numbers in full, and others to 15 figures, so 0.1 + 0.2 is 0.3 and 1 ÷ 3 × 3 is 1.
    static func text(_ value: Decimal, grouped: Bool) -> String {
        var v = value, whole = Decimal()
        NSDecimalRound(&whole, &v, 0, .plain)
        let size = abs((v as NSDecimalNumber).doubleValue)
        if whole != v || size >= 1e30 {
            let digits = size == 0 ? 1 : Int(log10(size).rounded(.down)) + 1
            var rounded = Decimal()
            NSDecimalRound(&rounded, &v, min(100, 15 - digits), .plain)
            v = rounded
        }
        if size != 0, size >= 1e21 || size < 1e-9 {
            let parts = String(format: "%.9e", (v as NSDecimalNumber).doubleValue).split(separator: "e")
            var front = String(parts[0])
            while front.hasSuffix("0") { front.removeLast() }
            if front.hasSuffix(".") { front.removeLast() }
            return front + "e\(Int(parts[1]) ?? 0)"
        }
        // Written by hand, because Apple's formatter drops the last figures of very long numbers.
        var plain = (v as NSDecimalNumber).description(withLocale: Locale(identifier: "en_US_POSIX"))
        guard grouped, !plain.contains("e") else { return plain }
        let isNegative = plain.hasPrefix("-")
        if isNegative { plain.removeFirst() }
        let parts = plain.split(separator: ".", maxSplits: 1)
        var front = ""
        for (n, digit) in parts[0].enumerated() {
            if n > 0, (parts[0].count - n) % 3 == 0 { front += "," }
            front.append(digit)
        }
        return (isNegative ? "-" : "") + front + (parts.count > 1 ? "." + parts[1] : "")
    }
}
