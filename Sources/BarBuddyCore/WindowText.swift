import Foundation

/// One part of another app's window, as macOS describes it.
public struct WindowPart: Sendable {
    public var role: String, subrole: String?, text: String?, children: [WindowPart]
    public init(_ role: String, subrole: String? = nil, text: String? = nil, _ children: [WindowPart] = []) { self.role = role; self.subrole = subrole; self.text = text; self.children = children }
}

/// Picks out what's being read, such as an email or an article, from everything else in the window.
public enum WindowText {
    /// More than this is too much for the AI.
    public static let most = 12_000
    /// Buttons, menus and the like, which nobody is reading.
    public static let skipped: Set<String> = ["AXMenuBar", "AXMenu", "AXToolbar", "AXButton", "AXMenuButton", "AXPopUpButton", "AXScrollBar", "AXTabGroup", "AXSplitter", "AXCheckBox", "AXRadioButton", "AXSlider", "AXImage", "AXTextField", "AXComboBox"]
    private static let aside: Set<String> = ["AXLandmarkNavigation", "AXLandmarkBanner", "AXLandmarkContentInfo", "AXLandmarkComplementary", "AXLandmarkSearch", "AXSecureTextField"]

    public static func read(_ window: WindowPart, title: String?) -> (text: String, isCut: Bool, body: String)? {
        // An email's body, or a web page. A conversation in Mail has one for each email.
        let pages = tidy(all("AXWebArea", in: window).map { page in
            let main = tidy(all(sub: "AXLandmarkMain", in: page).map(words).joined(separator: "\n"))
            return main.count > 200 ? main : tidy(words(page))
        }.joined(separator: "\n\n"))
        // Page layouts can hold a text area for each page.
        let laidOut = all("AXLayoutArea", in: window).map { all("AXTextArea", in: $0).compactMap(\.text).joined(separator: "\n") }
        let document = tidy((all("AXTextArea", in: window).compactMap(\.text) + laidOut).max { $0.count < $1.count } ?? "")
        var text = pages.count >= document.count ? pages : document
        // Chats and other apps with neither.
        if text.count < 40 { let rest = tidy(words(window)); if rest.count > text.count { text = rest } }
        guard text.contains(where: \.isLetter) else { return nil }
        let body = text
        if let title = title?.trimmingCharacters(in: .whitespacesAndNewlines), title.count > 3, !text.hasPrefix(title) { text = "Title: \(title)\n\n" + text }
        guard text.count > most else { return (text, false, body) }
        let cut = text.prefix(most)
        return (String(cut[..<(cut.lastIndex(where: \.isWhitespace) ?? cut.endIndex)]), true, body)
    }

    /// The outermost parts of one kind.
    private static func all(_ role: String? = nil, sub: String? = nil, in part: WindowPart) -> [WindowPart] {
        if let sub, part.subrole == sub { return [part] }
        if let role, part.role == role { return [part] }
        return part.children.flatMap { all(role, sub: sub, in: $0) }
    }

    private static func words(_ part: WindowPart) -> String {
        if skipped.contains(part.role) || aside.contains(part.subrole ?? "") { return "" }
        if part.children.isEmpty { return ["AXStaticText", "AXTextArea", "AXHeading", "AXLink"].contains(part.role) ? part.text ?? "" : "" }
        let inside = part.children.map(words).filter { !$0.isEmpty }.joined(separator: part.role == "AXRow" || part.role == "AXLink" ? " " : "")
        return ["AXLink", "AXStaticText"].contains(part.role) ? inside : "\n" + inside + "\n"
    }

    private static func tidy(_ text: String) -> String {
        text.replacingOccurrences(of: "[\u{FFFC}\u{200B}\u{200C}\u{200D}\u{FEFF}\u{034F}]", with: "", options: .regularExpression).replacingOccurrences(of: #"[ \t\u00A0]+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #" *\n *"#, with: "\n", options: .regularExpression).replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
