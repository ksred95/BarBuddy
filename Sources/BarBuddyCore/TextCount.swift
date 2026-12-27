import Foundation

/// "How many words is this", counted by the Mac. The AI guesses: it once made 96 words 123.
public struct TextCount: Equatable, Sendable {
    public enum Unit: Equatable, Sendable { case words, characters, sentences, paragraphs, mentions(String) }
    public var unit: Unit

    // Only words that point at some text. "How many words in a novel" is a question for the AI.
    private static let place = #"(?:(?:are|is|were|does|do|did|has|have|i['’]?ve|i|there|in|of|for|the|this|that|it|its|my|these|here|written|typed|contain|long|so|far|total|altogether|now|currently|please|highlighted|selected|copied|clipboard|on|screen|word|text|document|doc|pdf|page|web ?page|article|e-?mail|message|letter|essay|report|story|post|note|passage|paragraph|selection|chapter|draft|file|window|with|without|including|excluding|spaces|and)\s*)*"#

    public static func read(_ typed: String) -> TextCount? {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard t.count < 120, !t.contains("\n") else { return nil }
        let end = #"\s*[?.!]*$"#, units = "(words?|characters?|letters|sentences|paragraphs)"
        func groups(_ pattern: String) -> [String]? { QuickPhrase.groups(pattern, t) }
        let found = groups(#"^(?:please\s+|can you\s+|could you\s+)?(?:tell me\s+)?(?:how many|count(?: up)?(?: all)?(?: of)?(?: the)?|(?:what(?:['’]?s| is) )?(?:the )?(?:total )?number of)\s+"# + units + #"(?:\s+"# + place + ")?" + end)
            ?? groups(#"^(?:(?:what(?:['’]?s| is)|show(?: me)?|give me|get|check)\s+)?(?:the\s+|a\s+)?(?:total\s+)?(word|character|letter|sentence|paragraph) count(?:\s+"# + place + ")?" + end)
        if let unit = found?.first {
            return TextCount(unit: unit.hasPrefix("w") ? .words : unit.hasPrefix("s") ? .sentences : unit.hasPrefix("p") ? .paragraphs : .characters)
        }
        let inText = #"\s+in (?:this|that|it|the (?:text|document|doc|page|article|e-?mail|message|selection))(?:\s+(?:text|document|doc|page|article|e-?mail|message|paragraph|word document))?"#
        if let g = groups(#"^how many times (?:does|do|is|are|did|have i|has)\s+(?:i\s+)?(?:the (?:word|phrase)\s+)?["“'‘]?(.+?)["”'’]?\s+(?:appears?|used?|mentioned|come up|comes up|written|said|occurs?|show up|been used)"# + inText + end) { return TextCount(unit: .mentions(g[0])) }
        return nil
    }

    /// The way Word does it: gaps between words are spaces and long dashes, so "frost-laced" is one word and "blinked—then" is two.
    public static func words(in text: String) -> Int {
        // Chinese, Japanese and Thai have no gaps, so macOS has to find the words.
        if text.unicodeScalars.contains(where: { (0x3040...0x30FF).contains($0.value) || (0x3400...0x9FFF).contains($0.value) || (0x0E00...0x0E7F).contains($0.value) }) {
            var n = 0
            text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, _ in n += 1 }
            return n
        }
        return text.split { $0.isWhitespace || $0 == "—" || $0 == "\u{FFFC}" }.count
    }
    static func sentences(in text: String) -> Int {
        var n = 0
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { s, _, _, _ in if s?.contains(where: { $0.isLetter || $0.isNumber }) == true { n += 1 } }
        return n
    }
    static func paragraphs(in text: String) -> Int { text.split(whereSeparator: \.isNewline).filter { $0.contains { !$0.isWhitespace } }.count }
    static func mentions(of phrase: String, in text: String) -> Int {
        func plain(_ s: String) -> String { s.replacingOccurrences(of: "’", with: "'") }
        let pattern = #"(?<![\p{L}\p{N}])"# + NSRegularExpression.escapedPattern(for: plain(phrase)) + #"(?![\p{L}\p{N}])"#, text = plain(text)
        return (try? NSRegularExpression(pattern: pattern, options: .caseInsensitive))?.numberOfMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length)) ?? 0
    }

    /// The figure asked for, then the others.
    public func answer(for text: String) -> FactAnswer {
        func say(_ n: Int, _ one: String, _ many: String? = nil) -> String { "\(n.formatted()) \(n == 1 ? one : many ?? one + "s")" }
        let characters = text.filter { !$0.isNewline && $0 != "\u{FFFC}" }.count, close = text.filter { !$0.isWhitespace && $0 != "\u{FFFC}" }.count
        let words = say(Self.words(in: text), "word"), sentences = say(Self.sentences(in: text), "sentence"), paragraphs = say(Self.paragraphs(in: text), "paragraph")
        let letters = "\(say(characters, "character")), or \(close.formatted()) without spaces"
        return switch unit {
        case .words: FactAnswer(words, "\(letters). \(sentences) in \(paragraphs).")
        case .characters: FactAnswer(say(characters, "character"), "\(close.formatted()) without spaces. \(words) in \(sentences).")
        case .sentences: FactAnswer(sentences, "\(words) in \(paragraphs).")
        case .paragraphs: FactAnswer(paragraphs, "\(words) in \(sentences).")
        case .mentions(let phrase): FactAnswer(say(Self.mentions(of: phrase, in: text), "time"), "“\(phrase)” in \(words). Capital letters don't matter, and only whole words count.")
        }
    }
}
