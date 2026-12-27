import Foundation

/// An exact change to some text, such as "put a full stop after every word". The AI on the Mac is good at
/// understanding one of these and poor at carrying it out over a long piece, so it only fills this in.
public struct Recipe: Equatable, Sendable {
    public enum Piece: String, CaseIterable, Sendable { case letters, vowels, words, sentences, lines, paragraphs, numbers, spaces, lineBreaks = "line breaks", punctuation, phrase, everything }
    public enum Which: String, CaseIterable, Sendable { case all, first, last, notFirst = "all but the first", notLast = "all but the last", everyOther = "every other", shorter = "shorter than", longer = "longer than" }
    public enum Action: String, CaseIterable, Sendable {
        case before = "put before", after = "put after", between = "put between", around = "put around", replace = "replace with", delete, keep = "keep only", duplicate = "repeat"
        case upper = "capitals", lower = "lower case", title = "capital first letter", backwards = "spell backwards"
        case reverse = "reverse the order", az = "sort A to Z", za = "sort Z to A", shortest = "sort shortest first", longest = "sort longest first", unique = "remove duplicates", swapEnds = "swap first and last"
        case number, multiply = "multiply by", plus = "add to"
        /// Two words changing places. Read without the AI, so it isn't offered this.
        case exchange
        public static let offered = allCases.filter { $0 != .exchange }
    }

    public var piece: Piece, which: Which, action: Action
    /// The word or mark to look for, when the piece is a phrase.
    public var phrase: String
    /// What to put in.
    public var value: String
    /// How many pieces, how many letters, or what to multiply by.
    public var amount: Double
    /// For "the first word of every line", the lines.
    public var inside: Piece?

    public init(piece: Piece, which: Which = .all, action: Action, phrase: String = "", value: String = "", amount: Double = 0) {
        self.piece = piece; self.which = which; self.action = action; self.phrase = phrase; self.value = value; self.amount = amount
    }

    /// The changed text, or nil if this doesn't make sense or changes nothing.
    public func apply(to text: String) -> String? {
        guard text.contains(where: { !$0.isWhitespace }), let result = inside == nil ? change(text) : changeInside(text), result != text else { return nil }
        return result.contains { !$0.isWhitespace } ? result : nil
    }

    private static let word = #"\d+(?:[.,:]\d+)*|[\p{L}\p{N}]+(?:['’\-‑][\p{L}\p{N}]+)*"#
    fileprivate static let marks: [String: String] = ["new line": "\n", "newline": "\n", "line break": "\n", "\\n": "\n", "a new line": "\n", "blank line": "\n\n", "\\n\\n": "\n\n", "space": " ", "a space": " ", "nothing": "", "none": "", "tab": "\t", "\\t": "\t",
                                                "full stop": ".", "period": ".", "comma": ",", "dash": "-", "hyphen": "-", "bullet": "• ", "bullet point": "• ", "star": "*", "asterisk": "*", "exclamation mark": "!", "question mark": "?", "underscore": "_", "semicolon": ";", "colon": ":"]
    /// The mark meant by a name such as "full stops", or the words as they are.
    fileprivate static func mark(_ name: String) -> String {
        let key = name.lowercased().trimmingCharacters(in: .whitespaces)
        return marks[key] ?? (key.hasSuffix("s") ? marks[String(key.dropLast())] : nil) ?? (key.hasSuffix("es") ? marks[String(key.dropLast(2))] : nil) ?? name
    }
    private var filling: String { Self.mark(value) }

    fileprivate func ranges(_ text: NSString) -> [NSRange] {
        let whole = NSRange(location: 0, length: text.length)
        func find(_ pattern: String, _ options: NSRegularExpression.Options = []) -> [NSRange] {
            (try? NSRegularExpression(pattern: pattern, options: options))?.matches(in: text as String, range: whole).map(\.range).filter { $0.length > 0 } ?? []
        }
        switch piece {
        case .letters: return find(#"\p{L}"#)
        case .vowels: return find("[aeiouáéíóúàèìòùâêîôûäëïöü]", .caseInsensitive)
        case .words: return find(Self.word)
        case .lines: return find(#"[^\n]*\S[^\n]*"#)
        case .paragraphs: return find(#"\S[^\n]*(?:\n(?!\s*\n)[^\n]+)*"#)
        case .numbers: return find(#"\d+(?:[.,]\d+)*"#)
        case .spaces: return find("[ \\u00A0]+")
        case .lineBreaks: return find(#"[ \t]*\n\s*"#)
        case .punctuation: return find(#"[\p{P}]"#)
        case .everything: return find(#"\S[\s\S]*\S|\S"#)
        case .phrase:
            let wanted = Self.mark(phrase)
            guard !wanted.isEmpty else { return [] }
            let safe = NSRegularExpression.escapedPattern(for: wanted)
            let start = wanted.first!.isLetter || wanted.first!.isNumber ? #"(?<![\p{L}\p{N}])"# : "", end = wanted.last!.isLetter || wanted.last!.isNumber ? #"(?![\p{L}\p{N}])"# : ""
            return find(start + safe + end, .caseInsensitive)
        case .sentences:
            var found: [NSRange] = []
            text.enumerateSubstrings(in: whole, options: [.bySentences, .substringNotRequired]) { _, range, _, _ in
                // Without the spaces after it.
                var range = range
                while range.length > 0, let c = UnicodeScalar(text.character(at: range.location + range.length - 1)), CharacterSet.whitespacesAndNewlines.contains(c) { range.length -= 1 }
                if range.length > 0 { found.append(range) }
            }
            return found
        }
    }

    private func picks(_ all: [NSRange], in text: NSString) -> Set<Int> {
        let n = max(1, Int(min(100_000, max(0, amount)))), count = all.count
        func length(_ i: Int) -> Int { text.substring(with: all[i]).filter { $0.isLetter || $0.isNumber }.count }
        return Set((0..<count).filter { i in
            switch which {
            case .all: true
            case .first: i < n
            case .last: i >= count - n
            case .notFirst: i >= n
            case .notLast: i < count - n
            case .everyOther: i % 2 == 1
            case .shorter: length(i) < n
            case .longer: length(i) > n
            }
        })
    }

    private func changeInside(_ original: String) -> String? {
        guard let inside else { return nil }
        let text = original as NSString; var inner = self, out = "", at = 0
        inner.inside = nil
        for range in Recipe(piece: inside, action: .keep).ranges(text) {
            let old = text.substring(with: range)
            out += text.substring(with: NSRange(location: at, length: range.location - at)) + (inner.change(old) ?? old); at = NSMaxRange(range)
        }
        return out + text.substring(from: at)
    }

    private func change(_ original: String) -> String? {
        let text = original as NSString, all = ranges(text), picked = picks(all, in: text)
        guard !all.isEmpty, !picked.isEmpty else { return nil }
        let old = all.map { text.substring(with: $0) }, new = filling
        /// Puts pieces back where they came from, keeping everything around them.
        func rebuild(_ pieces: [String]) -> String {
            var out = "", at = 0
            for (i, range) in all.enumerated() { out += text.substring(with: NSRange(location: at, length: range.location - at)) + pieces[i]; at = NSMaxRange(range) }
            return out + text.substring(from: at)
        }
        func each(_ f: (String) -> String) -> String { rebuild(old.enumerated().map { picked.contains($0) ? f($1) : $1 }) }
        /// Words put beside words need a space between.
        func isWord(_ s: String, _ end: KeyPath<String, Character?>) -> Bool { s[keyPath: end].map { $0.isLetter || $0.isNumber } ?? false }
        let spacer = piece != .letters && piece != .vowels && new.contains(where: \.isLetter) ? " " : ""
        let joiner = piece == .lines ? "\n" : piece == .paragraphs ? "\n\n" : piece == .letters ? "" : " "
        /// Joins what's left, as if the rest had never been there.
        func only(_ keep: [Int]) -> String? {
            guard !keep.isEmpty else { return nil }
            guard piece != .words, piece != .phrase else { return nil }
            return keep.map { old[$0] }.joined(separator: joiner)
        }
        switch action {
        case .before: return new.isEmpty ? nil : each { new + (isWord(new, \.last) && isWord($0, \.first) ? spacer : "") + $0 }
        case .after:
            guard !new.isEmpty else { return nil }
            var pieces = old
            for i in picked {
                let end = NSMaxRange(all[i]), rest = text.substring(from: end)
                // A word that already ends in a full stop doesn't get two.
                if old[i].hasSuffix(new) || (new.count == 1 && new.first!.isPunctuation && rest.hasPrefix(new)) { continue }
                pieces[i] += (isWord(new, \.first) && isWord(old[i], \.last) ? spacer : "") + new
            }
            let out = rebuild(pieces)
            // "A new line after every comma" shouldn't leave a space at the start of each line.
            return new.hasSuffix("\n") ? out.replacingOccurrences(of: #"\n[ \t]+"#, with: "\n", options: .regularExpression) : out
        case .between:
            if piece == .words || piece == .numbers {
                var out = "", at = 0
                for (i, range) in all.enumerated() {
                    let gap = text.substring(with: NSRange(location: at, length: range.location - at)); at = NSMaxRange(range)
                    if i == 0 { out += gap }
                    else if new.contains(where: \.isWhitespace) || !gap.contains(where: \.isWhitespace) { out += gap.trimmingCharacters(in: .whitespaces) + new }
                    else if new.contains(where: \.isLetter) { out += gap.trimmingCharacters(in: .whitespaces) + " \(new) " }
                    else { out += (gap.hasPrefix(new) ? "" : new) + gap }
                    out += old[i]
                }
                return out + text.substring(from: at)
            }
            return old.map { piece == .lines ? $0.trimmingCharacters(in: .whitespaces) : $0 }.joined(separator: new == "," || new == ";" ? new + " " : new.contains(where: \.isLetter) ? " \(new) " : new)
        case .around:
            guard let first = new.first else { return nil }
            let pairs: [Character: String] = ["(": ")", ")": "(", "[": "]", "{": "}", "<": ">", "“": "”", "‘": "’", "«": "»"]
            if new.count == 2, let a = new.first, let b = new.last { return each { "\(a)\($0)\(b)" } }
            return each { new + $0 + (new.count == 1 ? pairs[first] ?? new : new) }
        case .replace:
            // "She" becomes "He", not "he".
            return each { piece == .phrase && $0.first!.isUppercase && new.first?.isLowercase == true ? new.prefix(1).uppercased() + new.dropFirst() : new }
        case .delete:
            if [.sentences, .lines, .paragraphs].contains(piece) { return only((0..<all.count).filter { !picked.contains($0) }) }
            if piece == .lineBreaks { return each { _ in " " } }
            let out = each { _ in "" }
            guard piece == .words || piece == .phrase || piece == .numbers else { return out }
            return out.replacingOccurrences(of: #"[ \t]{2,}"#, with: " ", options: .regularExpression).replacingOccurrences(of: #" +([,.;:!?])"#, with: "$1", options: .regularExpression)
                .replacingOccurrences(of: #"(?m)^[ \t]+|[ \t]+$"#, with: "", options: .regularExpression)
        case .keep:
            if piece == .words { return picked.sorted().map { old[$0] }.joined(separator: " ") }
            return only(picked.sorted())
        case .duplicate:
            let times = min(20, max(2, Int(min(20, max(0, amount))))), gap = piece == .numbers || piece == .phrase ? " " : joiner
            return each { Array(repeating: $0, count: times).joined(separator: gap) }
        case .upper: return each { $0.uppercased() }
        case .lower: return each { $0.lowercased() }
        case .title: return each { $0.prefix(1).uppercased() + $0.dropFirst() }
        case .backwards: return each { String($0.reversed()) }
        case .reverse: return rebuild(old.reversed())
        case .swapEnds: var pieces = old; pieces.swapAt(0, old.count - 1); return rebuild(pieces)
        case .az: return rebuild(old.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
        case .za: return rebuild(old.sorted { $0.localizedStandardCompare($1) == .orderedDescending })
        case .shortest, .longest:
            let order = old.enumerated().sorted { a, b in a.element.count == b.element.count ? a.offset < b.offset : (a.element.count < b.element.count) == (action == .shortest) }
            return rebuild(order.map(\.element))
        case .unique:
            var seen = Set<String>(), kept: [String] = []
            for piece in old where seen.insert(piece.trimmingCharacters(in: .whitespaces).lowercased()).inserted { kept.append(piece) }
            return kept.joined(separator: joiner)
        case .exchange:
            let other = value as NSString
            var spots = all.map { ($0, value) }
            for range in Recipe(piece: .phrase, action: .replace, phrase: value).ranges(text) { spots.append((range, phrase)) }
            guard other.length > 0, spots.count > all.count else { return nil }
            var out = "", at = 0
            for (range, new) in spots.sorted(by: { $0.0.location < $1.0.location }) where range.location >= at {
                let isCapital = text.substring(with: range).first!.isUppercase
                out += text.substring(with: NSRange(location: at, length: range.location - at)) + (isCapital ? new.prefix(1).uppercased() + new.dropFirst() : new); at = NSMaxRange(range)
            }
            return out + text.substring(from: at)
        case .number: return rebuild(old.enumerated().map { "\($0 + 1). \($1)" })
        case .multiply, .plus:
            guard piece == .numbers, amount.isFinite, abs(amount) < 1e9 else { return nil }
            return each { was in
                guard let n = Double(was.replacingOccurrences(of: ",", with: "")), n < 1e12 else { return was }
                let decimals = was.split(separator: ".").count == 2 ? was.split(separator: ".")[1].count : 0, value = action == .multiply ? n * amount : n + amount
                let isWhole = value == value.rounded()
                return value.formatted(.number.precision(.fractionLength(isWhole && decimals == 0 ? 0 : max(decimals, isWhole ? 0 : 2))).grouping(was.contains(",") ? .automatic : .never).locale(Locale(identifier: "en_GB")))
            }
        }
    }
}

extension Recipe {
    /// Teaches the AI to fill one in. The examples cover each kind of choice once.
    public static let lesson = """
    You turn a request about some writing into one exact rule that a computer can carry out, then judge whether that rule does the whole job. Take every word of the request literally.

    piece: what the rule acts on. Use "phrase" for one particular word, name or mark, and put it in "phrase". Otherwise leave "phrase" empty.
    which: which of those pieces.
    action: what happens to each one. "put between" goes only in the gaps.
    value: the exact characters to put in, and nothing else. Leave it empty if nothing is put in.
    amount: how many pieces for first or last, how many letters for shorter or longer, how many times, or the number to multiply by or add. Otherwise 0.
    kind: "rule" if the rule does everything the request asks. "judgement" if someone has to read and understand the writing to do it, as with tone, style, rewriting, grammar, mistakes, tense, summaries, length, translation, new ideas, emojis that fit, kinds of word such as nouns or names, words that begin with a certain letter, or two jobs at once.

    "put a hash in front of every sentence": sentences, all, put before, value #, rule
    "slash after every letter": letters, all, put after, value /, rule
    "drop the last 3 lines": lines, last, delete, amount 3, rule
    "change dog to cat": phrase, phrase dog, all, replace with, value cat, rule
    "every semicolon should be a colon": phrase, phrase ;, all, replace with, value :, rule
    "take out the word really": phrase, phrase really, all, delete, rule
    "put big in front of dog": phrase, phrase dog, all, put before, value big, rule
    "a space after each full stop": phrase, phrase ., all, put after, value space, rule
    "each paragraph in capitals": paragraphs, all, capitals, rule
    "put the lines in the opposite order": lines, all, reverse the order, rule
    "take out words over 9 letters": words, longer than, delete, amount 9, rule
    "brackets round the first word": words, first, put around, value (, amount 1, rule
    "say each line three times": lines, all, repeat, amount 3, rule
    "one word per line": words, all, put between, value new line, rule
    "squash it into one line": line breaks, all, replace with, value space, rule
    "triple the numbers": numbers, all, multiply by, amount 3, rule
    "every other line in lower case": lines, every other, lower case, rule
    "order the lines by length": lines, all, sort shortest first, rule
    "make this more cheerful": everything, all, replace with, judgement
    "put it in Spanish": everything, all, replace with, judgement
    "delete the boring parts": sentences, all, delete, judgement
    "cut it down to 50 words": words, first, keep only, amount 50, judgement
    """

    /// What the AI is told about the writing: its shape only, so none of the words end up in the rule.
    public static func question(_ request: String, about text: String) -> String {
        func count(_ piece: Piece) -> Int { Recipe(piece: piece, action: .keep).ranges(text as NSString).count }
        let lines = count(.lines), sentences = count(.sentences)
        let shape = lines > 1 && sentences <= lines ? "a list of \(lines) lines, one item on each. \"These\" and \"each one\" mean the lines" : "ordinary writing with \(count(.words)) words, \(sentences) sentences and \(lines) lines"
        return "The writing is \(shape).\nRequest: \(request)"
    }

    /// Jobs that never need understanding, whatever the AI thought.
    public var isPlain: Bool { [.upper, .lower, .title, .backwards, .reverse, .az, .za, .shortest, .longest, .unique, .number, .swapEnds].contains(action) }

    /// Checks the AI's answer against the request, putting small slips right. Nil if it can't be trusted.
    public func settled(for request: String) -> Recipe? {
        var r = self
        let asked = " " + request.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : $0.isWhitespace ? " " : String($0) }.joined() + " "
        func mentions(_ s: String) -> Bool {
            let s = s.lowercased().trimmingCharacters(in: .whitespaces)
            guard !s.isEmpty else { return false }
            if s.allSatisfy({ $0.isLetter || $0.isNumber || $0 == " " }) {
                if asked.range(of: #"(?<![\p{L}\p{N}])"# + NSRegularExpression.escapedPattern(for: s) + #"(?![\p{L}\p{N}])"#, options: .regularExpression) != nil { return true }
            } else if asked.contains(s) { return true }
            // "Full stop" for ".", in any of its names.
            let mark = Self.mark(s)
            let close: [String: [String]] = [".": ["fullstop", "stop", "dot", "period"], "\n": ["line", "row"], "\n\n": ["line", "paragraph"], " ": ["space", "one line", "join", "line break"], "\"": ["quote", "speech mark"], "“": ["quote", "speech mark"], "'": ["quote"], "(": ["bracket", "parenthes"], "()": ["bracket", "parenthes"], "[": ["bracket"], "-": ["dash", "hyphen", "bullet"], "•": ["bullet"], "• ": ["bullet"], "–": ["dash"], "—": ["dash"], "*": ["star", "asterisk", "bullet"], "#": ["hash"], "/": ["slash"], "!": ["exclamation"], "?": ["question mark"], "&": ["and"], "": [" "]]
            return Self.marks.contains { $0.value == mark && !$0.key.isEmpty && asked.contains($0.key) } || (close[mark] ?? close[mark.trimmingCharacters(in: .whitespaces)] ?? []).contains { asked.contains($0) }
        }
        func says(_ pattern: String) -> Bool { asked.range(of: pattern, options: .regularExpression) != nil }
        let named = r.phrase.lowercased().trimmingCharacters(in: .whitespaces)
        let generic: Set<String> = ["", "all", "word", "letter", "line", "sentence", "number", "each", "every", "it", "this", "these", "each one", "every one", "one", "price", "everything", "text", "first", "last", "paragraph", "every other", "shorter than", "longer than", "duplicate", "space", "line break", "vowel"]
        let isGeneric = generic.contains(named) || generic.contains(String(named.dropLast())) || named.hasPrefix("every ") || named.hasPrefix("each ")

        // The kind of piece can end up in the wrong place.
        if r.piece != .phrase, let named = Piece(rawValue: named) ?? Piece(rawValue: named + "s"), [.vowels, .spaces, .lineBreaks].contains(named) { r.piece = named }
        let grounded = !isGeneric && mentions(r.phrase), fills: Set<Action> = [.before, .after, .between, .around]
        if r.piece != .phrase, grounded {
            if fills.contains(r.action), !mentions(r.value) { r.value = r.phrase }
            else if [.words, .punctuation, .sentences, .everything].contains(r.piece), [.delete, .replace, .before, .after, .around, .upper].contains(r.action), r.value.lowercased() != named || r.action == .delete, says(#"\b(?:the word|every|each|all|the|any|before|after|front of|behind|remove|delete|change|replace|swap|round|around)\b"#) || r.action == .replace {
                // "But" in "start every sentence with But" is what to put in, not what to look for.
                if r.action == .delete || r.action == .replace || r.piece == .punctuation || r.piece == .words && !says(#"\b(?:every|each|all) (?:\w+ )?words?\b"#) { r.piece = .phrase }
            }
        }
        if r.piece == .phrase, !mentions(r.phrase) { return nil }

        if fills.contains(r.action) || r.action == .replace, says("blank line|empty line"), Self.mark(r.value) == "\n" { r.value = "\n\n" }
        // Sorting by price or importance takes understanding.
        if says(#"\b(?:sort|order|arrange|rank)\w*\b.*\bby (?!length|alphabet|name|first|size|how long)"#) { return nil }

        // "Add three exclamation marks after every word" puts something in, and doesn't swap anything.
        if r.action == .replace, says(#"^ (?:please |can you |could you )?(?:add|put|insert|stick|place)\b"#) {
            if says(#"\bafter\b"#) { r.action = .after } else if says(#"\b(?:before|in front of)\b"#) { r.action = .before }
        }

        // What it does has to match the words used.
        if !says("no cap|without cap|remove .*capital"), says("uppercase|upper case|capitals|all caps|in caps|block caps|shout"), r.action == .lower || r.action == .title || r.action == .replace { r.action = .upper }
        if says("lowercase|lower case|small letters|no cap|without cap|remove .*capital"), r.action == .upper || r.action == .title || r.action == .replace || r.action == .delete { r.action = .lower }
        if says("(?:first|initial) letter|title case|(?:begin|start)s? with a capital"), r.action == .upper || r.action == .before { r.action = .title; if r.piece == .letters { r.piece = .words }; if r.which == .first, says("every|each|all") { r.which = .all } }
        if says(#"duplicat|repeated|\brepeats\b|\bunique\b"#), [.delete, .keep, .replace].contains(r.action) { r.action = .unique; r.which = .all; if r.piece == .everything || r.piece == .phrase { r.piece = .lines } }
        if says("alphabet|a to z|a-z"), [.shortest, .longest, .za, .reverse, .replace].contains(r.action) { r.action = says("revers|backward|z to a") ? .za : .az }
        if says("z to a|z-a"), r.action == .az { r.action = .za }
        if says(#"\b(?:sort|order|arrange|rank)\b"#), says("length|short|long") {
            let long = asked.range(of: "long"), short = asked.range(of: "short")
            r.action = long != nil && (short == nil || long!.lowerBound < short!.lowerBound) ? .longest : .shortest; r.which = .all
        }
        if says(#"\b(?:every|each) (?:other|second)\b"#) { r.which = .everyOther }
        let isMeasured = says(#"\b(?:letters|characters)\b"#) && says(#"\d|\bone\b|\btwo\b|three|four|five|six|seven|eight|nine|ten"#)
        if isMeasured, says(#"\b(?:shorter|under|less|fewer|smaller)\b"#) { r.which = .shorter } else if isMeasured, says(#"\b(?:longer|over|more|bigger)\b"#) { r.which = .longer }
        // "The first word of every line"
        if let m = asked.range(of: #"\b(?:first|last) (?:word|letter|sentence|line)s? (?:of|in|on|from) (?:each|every|all|the) (?:\w+ )?(?:word|sentence|line|paragraph)"#, options: .regularExpression) {
            let parts = asked[m].split(separator: " ").map(String.init), pieces: [String: Piece] = ["word": .words, "letter": .letters, "sentence": .sentences, "line": .lines, "paragraph": .paragraphs]
            func piece(_ s: String) -> Piece? { pieces[s] ?? pieces[String(s.dropLast())] }
            r.inside = piece(parts.last!); r.piece = piece(parts[1]) ?? r.piece; r.which = parts[0] == "first" ? .first : .last; r.amount = 1
            if r.action == .title, r.piece == .letters || says("uppercase|capitals|caps") { r.action = .upper }
        }
        // "Reverse each word" turns the letters round; "reverse the words" moves them.
        if r.action == .reverse, says(#"\b(?:each|every) (?:single )?(?:word|line|sentence)\b"#) { r.action = .backwards }
        if r.action == .backwards, r.piece != .phrase, !says(#"\b(?:words?|lines?|sentences?|paragraphs?)\b"#) { r.piece = .everything }
        if r.action != .between, fills.contains(r.action) || r.action == .replace, says(#"\b(?:between|in between)\b"#), [.words, .letters, .lines, .sentences, .paragraphs, .numbers].contains(r.piece) { r.action = .between; r.which = .all }
        let needs: String? = switch r.action {
        case .upper: "uppercase|upper case|capital|caps|shout"
        case .lower: "lowercase|lower case|small letter|no capital"
        case .title: "capital|title case|upper ?case"
        case .backwards: "backward|revers|mirror|flip"
        case .reverse: "revers|opposite|backward|flip|upside|bottom to top|other way"
        case .az, .za: "sort|order|alphabet|arrange"
        case .shortest, .longest: "sort|order|arrange|rank"
        case .unique: "duplicat|unique|repeat|same"
        case .number: "number|1, ?2|count"
        case .delete: #"remov|delet|take out|take away|drop|get rid|without|strip|cut|lose|erase|clear|omit|\bno\b|leave out|scrap"#
        case .keep: "keep|only|just|leave"
        case .duplicate: "repeat|times|twice|double|again|duplicat"
        case .multiply: "multipl|times|double|triple|halve|half|twice"
        case .plus: "add|plus|increase|more|raise"
        case .swapEnds, .exchange: "swap|switch|exchange"
        case .before: "before|front|start|begin|add|prefix|preced|put|insert"
        case .after: "after|end|add|follow|finish|put|insert|behind"
        case .between: "between|join|separat|combine|merge|split|per|each|every|line|apart|gap"
        case .around: "around|round|wrap|surround|quote|bracket|in |either side|both sides"
        case .replace: "replace|change|swap|switch|turn|should be|with|become|make|into|instead|join|one line|get rid|remove"
        }
        if let needs, !says(needs) { return nil }
        // Joining things, or putting each on its own line.
        if r.action == .replace, r.piece == .lines, says(#"\b(?:join|combine|merge|one line|single line)\b"#) { r.action = .between }

        switch r.action {
        case .before, .after, .between, .around, .replace:
            // Something the person never mentioned isn't put into their text.
            guard mentions(r.value) || (r.action == .replace && r.value.isEmpty) else { return nil }
            if r.action == .replace, r.value.isEmpty { guard says("remov|delet|get rid|nothing") else { return nil }; r.action = .delete }
            // Nobody means "swap every sentence for an exclamation mark".
            if r.action == .replace, [.everything, .sentences, .lines, .paragraphs].contains(r.piece) { return nil }
            if r.piece == .phrase, r.value.lowercased() == named { return nil }
        default: break
        }
        // "Change Tom to uppercase" is about Tom, not every word.
        if [.upper, .lower, .title].contains(r.action), r.piece != .phrase, grounded, !r.covers(request) { r.piece = .phrase }

        // The right kind of piece, too.
        let named2: String? = switch r.piece {
        case .letters: "letter|character|first|capital"
        case .vowels: "vowel"
        case .words: r.action == .upper || r.action == .lower || r.action == .title ? nil : #"\bword"#
        case .sentences: "sentence"
        case .lines: #"\blines?\b|\brows?\b|\blist\b|\bitems?\b|\bthese\b|\bones?\b|\bthem\b|duplicat|alphabet|sort"#
        case .paragraphs: "paragraph"
        case .numbers: "number|digit|figure"
        case .spaces: "space|gap"
        case .lineBreaks: "line|break|row"
        case .punctuation: "punctuation"
        case .phrase, .everything: nil
        }
        if let named2, !says(named2) { return nil }
        guard r.covers(request) else { return nil }

        // Places a rule can't point to: "the full stops at the end of each line", "everything after the comma".
        if [.delete, .keep, .replace, .upper, .lower].contains(r.action), r.inside == nil, says(#"\b(?:before|after|between|behind|in front|(?:end|ends|start|beginning|top|bottom) of)\b"#) { return nil }
        if r.inside == nil, r.action != .swapEnds, r.action != .title {
            let first = says(#"\bfirst\b"#), last = says(#"\blast\b"#)
            if first, last { return nil }
            if first, r.which == .all { r.which = .first } else if last, r.which == .all { r.which = .last }
            if !first, r.which == .first || r.which == .notFirst { return nil }
            if !last, r.which == .last || r.which == .notLast { return nil }
        }
        if says(#"\bsecond\b"#), r.which != .everyOther { return nil }
        if r.which == .everyOther, !says(#"\b(?:other|second|alternate)\b"#) { return nil }

        // Every number has to be used for something.
        let numbers: [String: Double] = ["two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "twice": 2, "double": 2, "doubled": 2, "triple": 3, "halve": 0.5, "half": 0.5]
        let said = asked.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "." }).compactMap { word -> Double? in
            let word = word.trimmingCharacters(in: CharacterSet(charactersIn: ".")); return numbers[word] ?? Double(word)
        }.filter { n in let shown = n.formatted(.number.grouping(.never)); return n != 1 && !(r.value.contains(shown) || r.phrase.contains(shown)) }
        let counts = [.first, .last, .notFirst, .notLast, .shorter, .longer].contains(r.which) || [.duplicate, .multiply, .plus].contains(r.action)
        if said.count == 1, !counts, fills.contains(r.action), Self.mark(r.value).count == 1, let n = said.first, n == n.rounded(), (2...20).contains(n), says(#"^ (?:please |can you |could you )?(?:add|put|insert|stick|place) (?:\d+|two|three|four|five|six|seven|eight|nine|ten)\b"#) {
            r.value = String(repeating: Self.mark(r.value), count: Int(n))
        } else if said.count > 1 || (said.count == 1 && !counts) { return nil }
        if let n = said.first { r.amount = n } else if [.first, .last, .notFirst, .notLast].contains(r.which) { r.amount = 1 }
        // Spelled the way it was typed.
        if let range = request.range(of: r.value, options: .caseInsensitive), r.value.contains(where: \.isLetter) { r.value = String(request[range]) }
        if r.action == .delete || r.action == .keep, r.which == .all, r.piece == .words || r.piece == .everything || r.piece == .sentences || r.piece == .lines || r.piece == .paragraphs { return nil }
        if r.which == .shorter || r.which == .longer || r.action == .multiply || r.action == .plus { guard r.amount > 0 else { return nil } }
        return r
    }

    private static let known: Set<String> = Set("""
        a an the of in on at to into with for from and or be is are it it's its this these that them they i i'd want need like you can could would should have has please just my me so then there also up own all every each any both other second first last one two three four five six seven eight nine ten single whole entire everything same exactly
        word words letter letters character characters sentence sentences line lines row rows list item items paragraph paragraphs number numbers numbered numbering digit digits figure figures space spaces gap gaps vowel vowels punctuation mark marks text ones
        upper lower case uppercase lowercase capital capitals capitalise capitalised capitalize capitalized caps shout title block small initial no
        write say type do add put insert place stick pop remove delete take out away strip get rid drop cut lose erase clear omit leave keep only replace change swap switch exchange turn make start begin begins starts end ends finish wrap surround around round between before after front behind either side sides beginning top bottom separate separated separating join combine merge split per new blank empty break breaks
        full stop stops fullstop fullstops dot dots period periods comma commas dash dashes hyphen hyphens bullet bullets point points star stars asterisk asterisks exclamation question underscore underscores semicolon semicolons colon colons slash slashes hash quote quotes quotation speech bracket brackets parentheses apostrophe apostrophes ampersand tab
        sort sorted order arrange rank alphabetical alphabetically alphabet z reverse reversed backwards backward opposite flip mirror spell way length long longest short shortest shorter longer than under over less fewer more duplicate duplicates duplicated repeat repeated repeats twice times time double doubled triple halve multiply multiplied by plus increase unique
        """.split(whereSeparator: \.isWhitespace).map(String.init))

    /// Whether this accounts for every word of the request. Anything left over, like "heroic", means there's more to it than a rule,
    /// and a wrong rule makes nonsense of the text.
    func covers(_ request: String) -> Bool {
        func words(_ s: String) -> [String] { s.lowercased().replacingOccurrences(of: "’", with: "'").components(separatedBy: CharacterSet.letters.union(CharacterSet(charactersIn: "'")).inverted).filter { $0.contains(where: \.isLetter) } }
        let mine = Set((piece == .phrase ? words(phrase) : []) + ([.before, .after, .between, .around, .replace].contains(action) ? words(value) : []))
        return words(request).allSatisfy { Self.known.contains($0) || mine.contains($0) || mine.contains($0.trimmingCharacters(in: CharacterSet(charactersIn: "'"))) }
    }

    /// Whether it's worth asking the AI for a rule, which takes a second or two.
    public static func isWorthAsking(_ request: String) -> Bool {
        let words = request.lowercased().replacingOccurrences(of: "’", with: "'").components(separatedBy: CharacterSet.letters.union(CharacterSet(charactersIn: "'")).inverted).filter { !$0.isEmpty }
        guard let first = words.first, !request.hasSuffix("?"), words.count <= 40 else { return false }
        if ["why", "what", "who", "how", "when", "where", "which", "is", "are", "does", "do", "explain", "summarise", "summarize", "translate", "reply", "respond", "rewrite", "reword", "rephrase", "shorten", "improve", "proofread", "simplify", "fix", "correct", "check"].contains(first) { return false }
        // Enough of it has to be about words, lines and marks. What's left could be what to put in.
        return words.contains { known.contains($0) } && words.filter { !known.contains($0) }.count <= 5
    }

    /// The plainest requests, which need no AI to understand.
    public static func plain(_ request: String, in text: String) -> Recipe? {
        if let recipe = swap(request, in: text) { return recipe }
        let ask = request.trimmingCharacters(in: CharacterSet(charactersIn: " .!?\n")) as NSString
        func match(_ pattern: String) -> [String]? {
            guard let m = try? NSRegularExpression(pattern: "^(?:please\\s+|can you\\s+|could you\\s+)?" + pattern + "(?:\\s+please)?$", options: .caseInsensitive).firstMatch(in: ask as String, range: NSRange(location: 0, length: ask.length)) else { return nil }
            return (1..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ask.substring(with: m.range(at: $0)).trimmingCharacters(in: CharacterSet(charactersIn: "\"“”‘’' ")) }
        }
        func isThere(_ r: Recipe) -> Recipe? { r.ranges(text as NSString).isEmpty ? nil : r }
        if let m = match(#"(?:add|put|insert)\s+(?:the\s+words?\s+)?(\S+(?:\s\S+)?)\s+(before|after|in front of)\s+(?:(?:every|each|all|any|the)\s+)?(?:words?\s+)?(\S+(?:\s\S+)?)"#),
           Self.mark(m[0]) == m[0], m[0].contains(where: \.isLetter), !["a", "an", "some", "the"].contains(m[0].lowercased().split(separator: " ")[0]), !m[2].lowercased().split(separator: " ").contains(where: { known.contains(String($0)) }) {
            return isThere(Recipe(piece: .phrase, action: m[1].lowercased() == "after" ? .after : .before, phrase: m[2], value: m[0]))
        }
        let what = #"(?:all\s+)?(?:of\s+)?(?:the\s+|every\s+|each\s+|any\s+)?(.+?)"#
        if let m = match("(?:remove|delete|strip out|strip|take out|take away|get rid of|lose|erase|drop)\\s+" + what) ?? match("(?:take|strip|cut)\\s+" + what + "\\s+out") {
            let name = m[0].lowercased()
            if let piece = [Piece.vowels, .spaces, .lineBreaks, .punctuation, .numbers].first(where: { $0.rawValue == name || $0.rawValue == name + "s" }) { return isThere(Recipe(piece: piece, action: .delete)) }
            let mark = Self.mark(name)
            if mark != name, !mark.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return isThere(Recipe(piece: .phrase, action: .delete, phrase: mark.trimmingCharacters(in: .whitespaces))) }
            if name.hasPrefix("word "), name.split(separator: " ").count == 2 { return isThere(Recipe(piece: .phrase, action: .delete, phrase: String(name.dropFirst(5)).trimmingCharacters(in: CharacterSet(charactersIn: "\"“”‘’' ")))) }
        }
        return nil
    }

    /// The commonest request needs no AI: "change Elara to Tom", as long as the text has an Elara in it.
    public static func swap(_ request: String, in text: String) -> Recipe? {
        let ask = request.trimmingCharacters(in: .whitespacesAndNewlines) as NSString
        let pattern = try! NSRegularExpression(pattern: #"^(?:please\s+|can you\s+|could you\s+)?(?:(?:replace|swap)\s+(.+?)\s+(?:with|for|by)|(?:change|replace)\s+(.+?)\s+(?:to|into))\s+(.+?)[.!?]?$"#, options: .caseInsensitive)
        guard let m = pattern.firstMatch(in: ask as String, range: NSRange(location: 0, length: ask.length)) else { return nil }
        func clean(_ s: String) -> String {
            s.replacingOccurrences(of: #"^(?:(?:every|each|all|any)\s+)?(?:(?:of\s+)?the\s+(?:words?|names?)\s+|(?:words?|names?)\s+)?"#, with: "", options: [.regularExpression, .caseInsensitive]).trimmingCharacters(in: CharacterSet(charactersIn: "\"“”‘’' "))
        }
        let old = clean(ask.substring(with: m.range(at: m.range(at: 1).location == NSNotFound ? 2 : 1))), new = clean(ask.substring(with: m.range(at: 3)))
        guard !old.isEmpty, !new.isEmpty, old.split(separator: " ").count <= 3, new.split(separator: " ").count <= 3, !["it", "this", "that", "these", "the text", "everything"].contains(old.lowercased()),
              new.range(of: #"(?i)\b(?:tense|person|case|capitals?|style|tone|letters?|plural|singular|synonym|something|someone|somebody|else|better|another|other|different|a|an|and|more|less|next|previous|following|day|words?|version|uppercase|lowercase|caps|bold|italics?|underlined|past|present|future|english|french|spanish|german|italian|portuguese|dutch|welsh|chinese|japanese|korean|arabic|hindi|latin)\b"#, options: .regularExpression) == nil else { return nil }
        // Marks have names, and those need no special care: "change commas to full stops".
        let recipe = Recipe(piece: .phrase, action: .replace, phrase: old, value: new)
        guard !recipe.ranges(text as NSString).isEmpty else { return nil }
        // "Swap salt with pepper", when both are there, means exchange them.
        if ask.range(of: "swap", options: .caseInsensitive).location != NSNotFound, !Recipe(piece: .phrase, action: .replace, phrase: new).ranges(text as NSString).isEmpty {
            return Recipe(piece: .phrase, action: .exchange, phrase: old, value: new)
        }
        return recipe
    }

    /// Splits "make it lowercase and remove the commas" into its jobs.
    public static func jobs(_ request: String) -> [String] {
        let verbs = "make|remove|delete|add|put|change|replace|swap|turn|fix|correct|capitali[sz]e|sort|number|reverse|keep|take|get|translate|rewrite|reword|summari[sz]e|shorten|join|split|double|start|end|wrap|repeat|convert|give|use|write"
        let marked = request.replacingOccurrences(of: #"(?i)(?:\s*[,;.]\s*|\s+)(?:and then|and also|then|and)\s+(?=(?:"# + verbs + #")\b)"#, with: "\u{1}", options: .regularExpression)
        // "Delete the first and last lines" is two jobs.
        if let both = try? NSRegularExpression(pattern: #"^(.*?(?:remove|delete|cut|drop|take out|get rid of)\s+the\s+)first and last\s+(\w+?)(s?)$"#, options: .caseInsensitive),
           let m = both.firstMatch(in: request, range: NSRange(location: 0, length: (request as NSString).length)) {
            let ns = request as NSString, start = ns.substring(with: m.range(at: 1)), what = ns.substring(with: m.range(at: 2))
            return ["first", "last"].map { "\(start)\($0) \(what)" }
        }
        return marked.split(separator: "\u{1}").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}
