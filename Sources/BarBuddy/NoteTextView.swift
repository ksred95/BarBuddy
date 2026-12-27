import AppKit

enum NoteStyle: Int, CaseIterable {
    case title, heading, subheading, body
    var name: String { switch self { case .title: "Title"; case .heading: "Heading"; case .subheading: "Subheading"; case .body: "Body" } }
    var size: CGFloat { switch self { case .title: 26; case .heading: 21; case .subheading: 17; case .body: 15 } }
    var isBold: Bool { self != .body }
    var tag: String { switch self { case .title: "<t>"; case .heading: "<h1>"; case .subheading: "<h2>"; case .body: "<b>" } }

    /// Reads "/h1/", "<h1>" and so on.
    init?(typed: String) {
        guard let m = typed.lowercased().wholeMatch(of: #/(?:/([a-z0-9]+)/|<([a-z0-9]+)>)/#), let name = m.1 ?? m.2 else { return nil }
        switch name {
        case "t", "title": self = .title
        case "h", "h1", "heading": self = .heading
        case "h2", "subheading": self = .subheading
        case "b", "body": self = .body
        default: return nil
        }
    }

    /// Anything that isn't exactly a heading counts as body text.
    init(_ font: NSFont) {
        let bold = NSFontManager.shared.traits(of: font).contains(.boldFontMask)
        self = NoteStyle.allCases.first { $0 != .body && $0.size == font.pointSize && bold } ?? .body
    }
}

enum NoteFonts {
    static let families = ["Futura", "Avenir Next", "Helvetica Neue", "Gill Sans", "Optima", "Georgia", "Charter"]
    static let sizes: [Int] = [11, 12, 13, 14, 15, 17, 19, 21, 24, 26, 30, 36, 48]

    static func font(_ family: String, _ size: CGFloat, bold: Bool = false) -> NSFont {
        let manager = NSFontManager.shared
        let base = manager.font(withFamily: family, traits: [], weight: 5, size: size) ?? NSFont(name: "HelveticaNeue", size: size) ?? .systemFont(ofSize: size)
        return bold ? manager.convert(base, toHaveTrait: .boldFontMask) : base
    }
}

/// The writing area, with the formatting commands the toolbar uses. Every change
/// goes through the text view's own editing calls, so Undo works throughout.
final class NoteTextView: NSTextView {
    var family = "Futura"
    var onFormatChange: () -> Void = {}
    var showsStyles = true { didSet { column.isHidden = !showsStyles } }
    private let column = StyleColumn()

    // MARK: The faint column

    static let gutter: CGFloat = 34

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        column.frame = NSRect(x: 0, y: 0, width: Self.gutter, height: size.height)
        redrawGutter()
    }

    /// A line's style, or nil for a blank line without the cursor on it.
    private func style(ofLine line: NSRange) -> NoteStyle? {
        let caret = selectedRange()
        if text.substring(with: line).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard caret.length == 0, caret.location >= line.location, caret.location < NSMaxRange(line) else { return nil }
            return NoteStyle(typingAttributes[.font] as? NSFont ?? currentFont)
        }
        return NoteStyle(textStorage?.attribute(.font, at: line.location, effectiveRange: nil) as? NSFont ?? currentFont)
    }

    /// The style in use just before a position, looking past blank lines.
    private func style(before position: Int) -> NoteStyle? {
        var at = position
        while at > 0 {
            let line = text.paragraphRange(for: NSRange(location: at - 1, length: 0))
            if let style = style(ofLine: line) { return style }
            at = line.location
        }
        return nil
    }

    /// The tag for each line where the style changes, and where its baseline is.
    func styleTags(in rect: NSRect) -> [(String, CGFloat)] {
        guard let layoutManager, let textContainer, let storage = textStorage else { return [] }
        layoutManager.ensureLayout(for: textContainer)
        var out: [(String, CGFloat)] = []
        let origin = textContainerOrigin, caret = selectedRange()
        let area = NSRect(x: 0, y: rect.minY - origin.y, width: textContainer.size.width, height: rect.height)
        let shown = layoutManager.characterRange(forGlyphRange: layoutManager.glyphRange(forBoundingRect: area, in: textContainer), actualGlyphRange: nil)
        var at = text.paragraphRange(for: NSRange(location: min(shown.location, storage.length), length: 0)).location
        var last = style(before: at)
        while at < min(NSMaxRange(shown), storage.length) {
            let line = text.paragraphRange(for: NSRange(location: at, length: 0))
            at = NSMaxRange(line)
            guard let style = style(ofLine: line), style != last else { continue }
            last = style
            let glyph = layoutManager.glyphIndexForCharacter(at: line.location)
            out.append((style.tag, layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY + layoutManager.location(forGlyphAt: glyph).y + origin.y))
        }
        // The empty line at the very end has no text of its own.
        if caret.length == 0, caret.location == storage.length, storage.length == 0 || string.hasSuffix("\n") {
            let font = typingAttributes[.font] as? NSFont ?? currentFont, end = layoutManager.extraLineFragmentRect
            let isInView = end.maxY + origin.y >= rect.minY && end.minY + origin.y <= rect.maxY
            if isInView, NoteStyle(font) != style(before: storage.length) { out.append((NoteStyle(font).tag, end.minY + origin.y + layoutManager.defaultBaselineOffset(for: font))) }
        }
        return out
    }

    private func redrawGutter() { column.needsDisplay = true }
    override func didChangeText() { super.didChangeText(); redrawGutter() }
    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        redrawGutter()
    }

    static func make() -> NoteTextView {
        let storage = NSTextStorage(), layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        storage.addLayoutManager(layout); layout.addTextContainer(container)
        let view = NoteTextView(frame: .zero, textContainer: container)
        view.keptStorage = storage
        view.isRichText = true; view.importsGraphics = false; view.allowsUndo = true
        view.isVerticallyResizable = true; view.autoresizingMask = [.width]
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        view.textContainerInset = NSSize(width: 34, height: 10)
        view.usesAdaptiveColorMappingForDarkAppearance = true
        view.usesFindBar = true; view.isIncrementalSearchingEnabled = true
        view.isAutomaticLinkDetectionEnabled = true
        view.drawsBackground = false
        view.insertionPointColor = .systemPurple
        view.setAccessibilityLabel("Note")
        view.addSubview(view.column)
        return view
    }
    private var keptStorage: NSTextStorage?

    var bodyAttributes: [NSAttributedString.Key: Any] { [.font: NoteFonts.font(family, NoteStyle.body.size), .paragraphStyle: Self.plainParagraph] }

    static let plainParagraph: NSParagraphStyle = {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 3; p.paragraphSpacing = 4
        return p
    }()

    // MARK: What's at the cursor

    private var text: NSString { string as NSString }

    func attribute<T>(_ key: NSAttributedString.Key, as type: T.Type = T.self) -> T? {
        let r = selectedRange()
        if r.length > 0, let storage = textStorage { return storage.attribute(key, at: r.location, effectiveRange: nil) as? T }
        return typingAttributes[key] as? T
    }

    var currentFont: NSFont { attribute(.font) ?? NoteFonts.font(family, NoteStyle.body.size) }

    func has(_ trait: NSFontTraitMask) -> Bool { NSFontManager.shared.traits(of: currentFont).contains(trait) }
    func hasLine(_ key: NSAttributedString.Key) -> Bool { (attribute(key, as: Int.self) ?? 0) != 0 }

    var currentStyle: NoteStyle? {
        let f = currentFont
        return NoteStyle.allCases.first { $0.size == f.pointSize && $0.isBold == NSFontManager.shared.traits(of: f).contains(.boldFontMask) }
    }

    var currentList: NSTextList.MarkerFormat? { attribute(.paragraphStyle, as: NSParagraphStyle.self)?.textLists.last?.markerFormat }

    // MARK: Fonts

    private func changeFonts(in range: NSRange, _ change: (NSFont) -> NSFont) {
        if range.length > 0, let storage = textStorage, shouldChangeText(in: range, replacementString: nil) {
            storage.beginEditing()
            storage.enumerateAttribute(.font, in: range) { value, part, _ in
                storage.addAttribute(.font, value: change(value as? NSFont ?? currentFont), range: part)
            }
            storage.endEditing()
            didChangeText()
        }
        if range.length == 0 || NSMaxRange(range) == text.length { typingAttributes[.font] = change(typingAttributes[.font] as? NSFont ?? currentFont) }
        onFormatChange()
    }

    func toggle(_ trait: NSFontTraitMask) {
        let on = !has(trait), manager = NSFontManager.shared
        changeFonts(in: selectedRange()) { on ? manager.convert($0, toHaveTrait: trait) : manager.convert($0, toNotHaveTrait: trait) }
    }

    func setFamily(_ name: String) { changeFonts(in: selectedRange()) { NSFontManager.shared.convert($0, toFamily: name) } }
    func setSize(_ size: CGFloat) { changeFonts(in: selectedRange()) { NSFontManager.shared.convert($0, toSize: size) } }

    func setStyle(_ style: NoteStyle) {
        let manager = NSFontManager.shared
        changeFonts(in: text.paragraphRange(for: selectedRange())) {
            let sized = manager.convert($0, toSize: style.size)
            return style.isBold ? manager.convert(sized, toHaveTrait: .boldFontMask) : manager.convert(sized, toNotHaveTrait: .boldFontMask)
        }
        // On a blank line there's no text to change, so set what's typed next.
        if selectedRange().length == 0 {
            typingAttributes[.font] = NoteFonts.font(currentFont.familyName ?? family, style.size, bold: style.isBold)
            onFormatChange()
        }
        redrawGutter()
    }

    func toggleLine(_ key: NSAttributedString.Key) {
        let r = selectedRange(), value = hasLine(key) ? 0 : NSUnderlineStyle.single.rawValue
        if r.length == 0 { typingAttributes[key] = value }
        else if shouldChangeText(in: r, replacementString: nil) { textStorage?.addAttribute(key, value: value, range: r); didChangeText() }
        onFormatChange()
    }

    // MARK: Lists

    private static func prefixLength(_ s: String) -> Int {
        guard let m = s.prefixMatch(of: #/\t[^\t\n]{1,6}\t/#) else { return 0 }
        return (String(m.output) as NSString).length
    }

    func toggleList(_ format: NSTextList.MarkerFormat) {
        guard let storage = textStorage else { return }
        let picked = selectedRange(), whole = text.paragraphRange(for: picked)
        var lines: [NSRange] = [], at = whole.location
        repeat {
            let line = text.paragraphRange(for: NSRange(location: at, length: 0))
            lines.append(line); at = NSMaxRange(line)
        } while at < NSMaxRange(whole)

        func style(_ line: NSRange) -> NSParagraphStyle {
            (line.length > 0 ? storage.attribute(.paragraphStyle, at: line.location, effectiveRange: nil) : typingAttributes[.paragraphStyle]) as? NSParagraphStyle ?? Self.plainParagraph
        }
        let removing = lines.allSatisfy { style($0).textLists.last?.markerFormat == format }
        let list = NSTextList(markerFormat: format, options: 0)
        let out = NSMutableAttributedString()
        var firstShift = 0, newStyle: NSParagraphStyle = Self.plainParagraph
        for (i, line) in lines.enumerated() {
            let part = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: line))
            let cut = style(line).textLists.isEmpty ? 0 : Self.prefixLength(part.string)
            if cut > 0 { part.deleteCharacters(in: NSRange(location: 0, length: cut)) }
            let p = Self.plainParagraph.mutableCopy() as! NSMutableParagraphStyle
            var added = 0
            if !removing {
                p.textLists = [list]; p.headIndent = 30
                p.tabStops = [NSTextTab(textAlignment: .left, location: 10), NSTextTab(textAlignment: .left, location: 30)]
                var attributes = part.length > 0 ? part.attributes(at: 0, effectiveRange: nil) : typingAttributes
                attributes[.underlineStyle] = nil; attributes[.strikethroughStyle] = nil; attributes[.link] = nil
                let marker = list.marker(forItemNumber: i + 1) + (format == .decimal && !list.marker(forItemNumber: 1).hasSuffix(".") ? "." : "")
                let prefix = NSAttributedString(string: "\t\(marker)\t", attributes: attributes)
                part.insert(prefix, at: 0); added = prefix.length
            }
            part.addAttribute(.paragraphStyle, value: p, range: NSRange(location: 0, length: part.length))
            if i == 0 { firstShift = added - cut }
            newStyle = p
            out.append(part)
        }
        guard shouldChangeText(in: whole, replacementString: out.string) else { return }
        storage.replaceCharacters(in: whole, with: out)
        didChangeText()
        setSelectedRange(picked.length == 0 ? NSRange(location: max(whole.location, picked.location + firstShift), length: 0)
                                            : NSRange(location: whole.location, length: out.length))
        typingAttributes[.paragraphStyle] = newStyle
        onFormatChange()
    }

    // MARK: Typing

    /// "- " or "1. " at the start of a line begins a list.
    override func insertText(_ string: Any, replacementRange: NSRange) {
        super.insertText(string, replacementRange: replacementRange)
        if let typed = string as? String, typed == "/" || typed == ">" { applyTypedStyle(); return }
        guard string as? String == " ", currentList == nil else { return }
        let caret = selectedRange().location, line = text.paragraphRange(for: NSRange(location: caret, length: 0))
        let typed = text.substring(with: NSRange(location: line.location, length: caret - line.location))
        guard let format: NSTextList.MarkerFormat = ["- ": .disc, "* ": .disc, "1. ": .decimal][typed] else { return }
        super.insertText("", replacementRange: NSRange(location: line.location, length: (typed as NSString).length))
        toggleList(format)
    }

    /// "/h1/" or "<h1>" at the start of a line sets that line's style.
    private func applyTypedStyle() {
        let caret = selectedRange().location, line = text.paragraphRange(for: NSRange(location: caret, length: 0))
        let before = text.substring(with: NSRange(location: line.location, length: caret - line.location))
        let skip = currentList == nil ? 0 : Self.prefixLength(before)
        let typed = (before as NSString).substring(from: skip)
        guard let style = NoteStyle(typed: typed) else { return }
        super.insertText("", replacementRange: NSRange(location: line.location + skip, length: (typed as NSString).length))
        setStyle(style)
    }

    override func insertNewline(_ sender: Any?) {
        let caret = selectedRange(), line = text.paragraphRange(for: caret)
        let content = text.substring(with: line).trimmingCharacters(in: .newlines)
        if let format = currentList, caret.length == 0 {
            // Return on an empty item ends the list; otherwise it adds the next one.
            if Self.prefixLength(content) == (content as NSString).length { toggleList(format); return }
            let number = content.firstMatch(of: #/^\t(\d+)/#).flatMap { Int($0.1) }
            let marker = number.map { "\($0 + 1)." } ?? NSTextList(markerFormat: format, options: 0).marker(forItemNumber: 1)
            var plain = typingAttributes
            plain[.link] = nil
            super.insertText(NSAttributedString(string: "\n\t\(marker)\t", attributes: plain), replacementRange: caret)
            return
        }
        let endsHeading = currentStyle.map { $0 != .body } == true && caret.location >= NSMaxRange(line) - (text.substring(with: line).hasSuffix("\n") ? 1 : 0)
        super.insertNewline(sender)
        // The line after a heading goes back to normal text.
        if endsHeading { typingAttributes[.font] = NoteFonts.font(currentFont.familyName ?? family, NoteStyle.body.size); onFormatChange() }
    }
}

/// Draws the faint <h1>, <b> and so on beside each line. Clicks pass through it.
private final class StyleColumn: NSView {
    private static let font = NSFont.monospacedSystemFont(ofSize: 10, weight: .regular)
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }

    override func draw(_ dirty: NSRect) {
        guard let text = superview as? NoteTextView else { return }
        let attributes: [NSAttributedString.Key: Any] = [.font: Self.font, .foregroundColor: NSColor.tertiaryLabelColor]
        for (tag, baseline) in text.styleTags(in: dirty) {
            let width = (tag as NSString).size(withAttributes: attributes).width
            (tag as NSString).draw(at: NSPoint(x: bounds.width - 3 - width, y: baseline - Self.font.ascender), withAttributes: attributes)
        }
    }
}

/// The note's title. A text view rather than a text field, because text fields
/// draw Futura and a few other fonts too high.
final class NoteTitleView: NSTextView {
    var onCommit: () -> Void = {}
    var onReturn: () -> Void = {}
    private var keptStorage: NSTextStorage?

    static func make() -> NoteTitleView {
        let storage = NSTextStorage(), layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        storage.addLayoutManager(layout); layout.addTextContainer(container)
        let view = NoteTitleView(frame: .zero, textContainer: container)
        view.keptStorage = storage
        view.isRichText = false; view.drawsBackground = false; view.allowsUndo = false
        view.isVerticallyResizable = false; view.isHorizontallyResizable = false
        view.insertionPointColor = .systemPurple; view.textColor = .labelColor
        view.setContentHuggingPriority(.required, for: .vertical)
        view.setContentCompressionResistancePriority(.required, for: .vertical)
        view.setAccessibilityLabel("Note title")
        return view
    }

    var stringValue: String {
        get { string }
        set { if string != newValue { string = newValue; invalidateIntrinsicContentSize() } }
    }
    var isBeingEdited: Bool { window?.firstResponder === self }

    override var intrinsicContentSize: NSSize {
        guard let layoutManager, let textContainer else { return super.intrinsicContentSize }
        layoutManager.ensureLayout(for: textContainer)
        return NSSize(width: NSView.noIntrinsicMetric, height: max(34, ceil(layoutManager.usedRect(for: textContainer).height)))
    }
    override func didChangeText() { super.didChangeText(); invalidateIntrinsicContentSize() }
    override func setFrameSize(_ size: NSSize) {
        let changed = size.width != frame.width
        super.setFrameSize(size)
        if changed { invalidateIntrinsicContentSize() }
    }
    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok { onCommit() }
        return ok
    }
    override func insertNewline(_ sender: Any?) { onReturn() }
    override func insertTab(_ sender: Any?) { onReturn() }
}
