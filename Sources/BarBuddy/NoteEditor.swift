import AppKit

/// The right-hand side: a title, the text, and a message strip when needed.
@MainActor
final class NoteEditor: NSViewController, NSTextViewDelegate {
    let text = NoteTextView.make()
    let titleField = NoteTitleView.make()
    private let scroll = NSScrollView()
    private let banner = NSTextField(wrappingLabelWithString: "")
    private let bannerButton = NSButton(title: "", target: nil, action: nil)
    private let bannerRow = NSStackView()
    private let empty = NSStackView()
    private let words = NSTextField(labelWithString: "")
    /// What the new note prompt says, or nil if it isn't showing.
    var prompt: String? { empty.isHidden ? nil : words.stringValue }
    private var bannerAction: () -> Void = {}
    private var isLoading = false

    var onEdit: () -> Void = {}
    var onRename: (String) -> Void = { _ in }
    var onNewNote: () -> Void = {}

    override func loadView() {
        titleField.onCommit = { [weak self] in self.map { $0.onRename($0.titleField.stringValue) } }
        titleField.onReturn = { [weak self] in self.map { _ = $0.view.window?.makeFirstResponder($0.text) } }
        text.delegate = self
        scroll.documentView = text; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.drawsBackground = false

        banner.font = .systemFont(ofSize: 12)
        bannerButton.bezelStyle = .push; bannerButton.controlSize = .small; bannerButton.target = self; bannerButton.action = #selector(bannerPressed)
        bannerRow.setViews([banner, bannerButton], in: .leading)
        bannerRow.edgeInsets = NSEdgeInsets(top: 7, left: 12, bottom: 7, right: 12); bannerRow.wantsLayer = true
        bannerRow.layer?.cornerRadius = 10; bannerRow.layer?.backgroundColor = NSColor.systemOrange.withAlphaComponent(0.18).cgColor

        let picture = NSImageView(image: NSImage(systemSymbolName: "note.text", accessibilityDescription: nil)!)
        picture.symbolConfiguration = .init(pointSize: 44, weight: .light); picture.contentTintColor = .systemOrange
        words.textColor = .secondaryLabelColor
        let button = NSButton(title: "New Note", target: self, action: #selector(newNotePressed)); button.bezelStyle = .push; button.controlSize = .large
        empty.setViews([picture, words, button], in: .center); empty.orientation = .vertical; empty.spacing = 12

        let column = NSStackView(views: [bannerRow, titleField, scroll])
        column.orientation = .vertical; column.alignment = .leading; column.spacing = 6; column.distribution = .fill
        column.setCustomSpacing(12, after: bannerRow)
        let holder = NSView()
        for view in [column, empty] as [NSView] { view.translatesAutoresizingMaskIntoConstraints = false; holder.addSubview(view) }
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: holder.safeAreaLayoutGuide.topAnchor, constant: 14), column.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
            column.leadingAnchor.constraint(equalTo: holder.leadingAnchor), column.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
            bannerRow.leadingAnchor.constraint(equalTo: column.leadingAnchor, constant: 32), bannerRow.trailingAnchor.constraint(lessThanOrEqualTo: column.trailingAnchor, constant: -32),
            titleField.leadingAnchor.constraint(equalTo: column.leadingAnchor, constant: 34), titleField.trailingAnchor.constraint(equalTo: column.trailingAnchor, constant: -34),
            scroll.leadingAnchor.constraint(equalTo: column.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            empty.centerXAnchor.constraint(equalTo: holder.centerXAnchor), empty.centerYAnchor.constraint(equalTo: holder.centerYAnchor),
        ])
        view = holder
        clear()
    }

    func clear(message: String? = nil, prompt: String = "Pick a note, or start a new one") {
        isLoading = true
        text.string = ""; titleField.stringValue = ""
        isLoading = false
        titleField.isHidden = true; scroll.isHidden = true
        empty.isHidden = message != nil; words.stringValue = prompt
        show(message)
    }

    func load(title: String, _ rtf: Data, editable: Bool, keepingPlace: Bool = false) {
        let place = text.selectedRange()
        isLoading = true
        text.family = Preferences.shared.notesFont
        titleField.font = NoteFonts.font(text.family, 28, bold: true)
        titleField.stringValue = title; titleField.isEditable = editable
        // This loader keeps bullets and numbers; NSAttributedString's drops them.
        text.replaceCharacters(in: NSRange(location: 0, length: (text.string as NSString).length), withRTF: rtf)
        let length = (text.string as NSString).length
        text.isEditable = editable
        if length == 0 { text.typingAttributes = text.bodyAttributes }
        text.undoManager?.removeAllActions()
        text.setSelectedRange(NSRange(location: keepingPlace ? min(place.location, length) : 0, length: 0))
        if !keepingPlace { text.scroll(.zero) }
        isLoading = false
        empty.isHidden = true; titleField.isHidden = false; scroll.isHidden = false
        show(nil)
        text.onFormatChange()
    }

    var rtf: Data? {
        guard let storage = text.textStorage else { return nil }
        return storage.rtf(from: NSRange(location: 0, length: storage.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
    }

    func show(_ message: String?, button: String? = nil, _ action: @escaping () -> Void = {}) {
        bannerRow.isHidden = message == nil
        banner.stringValue = message ?? ""
        bannerButton.isHidden = button == nil; bannerButton.title = button ?? ""
        bannerAction = action
    }
    var message: String? { bannerRow.isHidden ? nil : banner.stringValue }

    @objc private func bannerPressed() { bannerAction() }
    @objc private func newNotePressed() { onNewNote() }

    func textDidChange(_ note: Notification) { if !isLoading { onEdit() } }
    func textViewDidChangeSelection(_ note: Notification) { if !isLoading { text.onFormatChange() } }
}
