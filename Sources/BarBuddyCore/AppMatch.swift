import Foundation

/// Finds apps by what's been typed of their names.
public enum AppMatch {
    /// Lower is better, and nil means no match.
    static func score(_ typed: String, _ name: String) -> Int? { score(folded: fold(typed), name) }

    private static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).trimmingCharacters(in: .whitespaces)
    }

    private static func score(folded t: String, _ name: String) -> Int? {
        let n = fold(name)
        guard !t.isEmpty else { return nil }
        if t == n { return 0 }
        if n.hasPrefix(t) { return 1 }
        // Capitals start words too, as in "FaceTime" and "QuickTime".
        var spaced = "", last: Character = " "
        for c in name {
            if ("a"..."z").contains(last), ("A"..."Z").contains(c) { spaced.append(" ") }
            spaced.append(c); last = c
        }
        let words = fold(spaced).split { !$0.isLetter && !$0.isNumber && $0 != "+" }.map(String.init)
        for i in words.indices.dropFirst() where words[i...].joined(separator: " ").hasPrefix(t) { return 2 }
        let joined = t.filter { !$0.isWhitespace }
        if joined.count > 1 {
            if words.joined().hasPrefix(joined) { return 2 }
            if words.count > 1, String(words.compactMap(\.first)).hasPrefix(joined) { return 3 }
        }
        // "ms word": every typed word starts one of the name's words, in order.
        let parts = t.split(separator: " ")
        if parts.count > 1 {
            var left = words[...]
            if parts.allSatisfy({ part in
                guard let i = left.firstIndex(where: { $0.hasPrefix(part) }) else { return false }
                left = left[(i + 1)...]; return true
            }) { return 3 }
        }
        return t.count > 2 && n.contains(t) ? 4 : nil
    }

    /// The best matches first. Apps opened more often from here win between equals.
    public static func rank(_ typed: String, _ names: [String], uses: [String: Int] = [:], most: Int = 6) -> [Int] {
        let folded = fold(typed)
        return names.enumerated().compactMap { i, name in score(folded: folded, name).map { (i, $0, uses[name] ?? 0, name) } }
            .sorted { a, b in
                // An often-used app beats a better-spelt one, except an exact name.
                if (a.1 == 0) != (b.1 == 0) { return a.1 == 0 }
                if a.1 / 3 != b.1 / 3 { return a.1 < b.1 }
                if a.2 != b.2 { return a.2 > b.2 }
                if a.1 != b.1 { return a.1 < b.1 }
                return a.3.count != b.3.count ? a.3.count < b.3.count : a.3 < b.3
            }
            .prefix(most).map(\.0)
    }
}
