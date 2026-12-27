import AppKit
import BarBuddyCore

/// Leaves a little room inside the highlight.
private final class PaddedCell: NSButtonCell {
    override func imageRect(forBounds rect: NSRect) -> NSRect { super.imageRect(forBounds: rect).offsetBy(dx: 7, dy: 0) }
    override func titleRect(forBounds rect: NSRect) -> NSRect { super.titleRect(forBounds: rect).offsetBy(dx: 11, dy: 0) }
}

/// The Recently Deleted button at the bottom of the sidebar. Notes and folders can be dropped on it.
@MainActor
final class DeletedButton: NSButton {
    var dropped: ([String]) -> Bool = { _ in false }
    /// Which of the dragged items can be deleted.
    var allowed: ([String]) -> [String] = { _ in [] }
    override class var cellClass: AnyClass? { get { PaddedCell.self } set {} }
    private var isHovered = false { didSet { needsDisplay = true } }
    private var isTarget = false { didSet { needsDisplay = true } }

    init() {
        super.init(frame: .zero)
        title = NoteLibrary.deletedName; isBordered = false; font = .systemFont(ofSize: 13)
        image = NSImage(systemSymbolName: "trash", accessibilityDescription: nil)
        contentTintColor = .systemRed; imagePosition = .imageLeading; alignment = .left; imageHugsTitle = true
        toolTip = "Notes you've deleted in the last 30 days"
        registerForDraggedTypes([NotesSidebar.dragType])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func viewDidHide() { super.viewDidHide(); isHovered = false }

    override func draw(_ dirtyRect: NSRect) {
        if isTarget || isHovered {
            (isTarget ? NSColor.systemRed.withAlphaComponent(0.25) : .labelColor.withAlphaComponent(0.07)).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
        }
        super.draw(dirtyRect)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        isTarget = !allowed(NotesSidebar.paths(sender)).isEmpty
        return isTarget ? .move : []
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { isTarget = false }
    override func draggingEnded(_ sender: NSDraggingInfo) { isTarget = false }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool { dropped(NotesSidebar.paths(sender)) }
}

private final class DeletedList: NSTableView {
    var escape: () -> Void = {}
    override func cancelOperation(_ sender: Any?) { escape() }
}

/// Recently deleted notes, on a sheet that grows over the sidebar.
@MainActor
final class DeletedPanel: NSView, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
    unowned let sidebar: NotesSidebar
    private(set) var nodes: [NoteNode] = []
    let list: NSTableView
    let close = NSButton(), empty = NSButton()
    private let none = NSTextField(labelWithString: "Nothing here")
    private var selection: Set<String> = []
    private var isUpdating = false

    init(_ sidebar: NotesSidebar) {
        self.sidebar = sidebar
        let table = DeletedList()
        list = table
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 12; layer?.cornerCurve = .continuous; layer?.masksToBounds = true
        table.escape = { [weak sidebar] in sidebar?.showDeleted(false) }

        list.addTableColumn(NSTableColumn(identifier: .init("name")))
        list.headerView = nil; list.style = .sourceList; list.rowHeight = 30; list.allowsMultipleSelection = true
        list.dataSource = self; list.delegate = self; list.backgroundColor = .clear
        list.setAccessibilityLabel(NoteLibrary.deletedName)
        let menu = NSMenu(); menu.delegate = self; list.menu = menu
        let scroll = NSScrollView()
        scroll.documentView = list; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.drawsBackground = false

        let title = NSTextField(labelWithString: NoteLibrary.deletedName)
        title.font = .systemFont(ofSize: 13, weight: .semibold); title.lineBreakMode = .byTruncatingTail
        let about = NSTextField(wrappingLabelWithString: "Kept for 30 days. Right-click a note to put it back.")
        about.font = .systemFont(ofSize: 11); about.textColor = .secondaryLabelColor
        for text in [title, about] { text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal) }
        none.textColor = .tertiaryLabelColor; none.font = .systemFont(ofSize: 13)

        close.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Close Recently Deleted")
        close.symbolConfiguration = .init(pointSize: 16, weight: .regular)
        close.isBordered = false; close.contentTintColor = .secondaryLabelColor; close.toolTip = "Close  esc"
        close.target = self; close.action = #selector(closeClicked)
        empty.title = "Delete All Permanently…"; empty.bezelStyle = .push; empty.controlSize = .small
        empty.target = self; empty.action = #selector(emptyClicked)

        for view in [title, about, close, scroll, none, empty] as [NSView] { view.translatesAutoresizingMaskIntoConstraints = false; addSubview(view) }
        // The sheet starts out as small as the button, so its lower parts give way.
        let floor = empty.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10); floor.priority = .defaultLow
        let room = scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 0)
        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: topAnchor, constant: 10), title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            title.trailingAnchor.constraint(lessThanOrEqualTo: close.leadingAnchor, constant: -6),
            close.centerYAnchor.constraint(equalTo: title.centerYAnchor), close.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            close.widthAnchor.constraint(equalToConstant: 24), close.heightAnchor.constraint(equalToConstant: 24),
            about.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 6), about.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            about.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            scroll.topAnchor.constraint(equalTo: about.bottomAnchor, constant: 8), scroll.leadingAnchor.constraint(equalTo: leadingAnchor), scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            room, empty.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 10), empty.centerXAnchor.constraint(equalTo: centerXAnchor), floor,
            none.centerXAnchor.constraint(equalTo: centerXAnchor), none.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 40),
        ])
        show([])
    }
    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor }

    func show(_ nodes: [NoteNode]) {
        self.nodes = nodes
        isUpdating = true
        list.reloadData()
        list.selectRowIndexes(IndexSet(nodes.indices.filter { selection.contains(nodes[$0].url.path) }), byExtendingSelection: false)
        isUpdating = false
        none.isHidden = !nodes.isEmpty; empty.isHidden = nodes.isEmpty
    }

    func clearSelection() { selection = []; show(nodes) }

    @objc private func closeClicked() { sidebar.showDeleted(false) }
    @objc private func emptyClicked() { sidebar.controller.confirmDeleteForever(nodes.map(\.url)) }

    func numberOfRows(in tableView: NSTableView) -> Int { nodes.count }
    func tableView(_ v: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? { sidebar.cell(nodes[row]) }
    func tableViewSelectionDidChange(_ note: Notification) {
        guard !isUpdating else { return }
        selection = Set(list.selectedRowIndexes.map { nodes[$0].url.path })
        // With several selected, the open note stays as it is.
        if list.numberOfSelectedRows == 1 { sidebar.controller.clicked(nodes[list.selectedRow]) }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard nodes.indices.contains(list.clickedRow) else { return }
        // Right-clicking inside a group acts on the group; elsewhere, on that note only.
        let rows = list.selectedRowIndexes
        if rows.count > 1, rows.contains(list.clickedRow) { sidebar.fill(menu, forGroup: rows.map { nodes[$0] }) }
        else { sidebar.fill(menu, for: nodes[list.clickedRow]) }
    }
}
