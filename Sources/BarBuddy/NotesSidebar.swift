import AppKit
import BarBuddyCore

final class NoteNode: NSObject {
    enum Kind { case folder, note, deletedNote }
    let kind: Kind
    let url: URL
    let title: String
    var detail: String?
    var icon: String?
    var children: [NoteNode]

    init(_ kind: Kind, _ url: URL, _ title: String, icon: String? = nil, detail: String? = nil, children: [NoteNode] = []) {
        self.icon = icon; self.kind = kind; self.url = url; self.title = title; self.detail = detail; self.children = children
    }
}

/// The list of folders and notes, with dragging, renaming and right-click menus.
@MainActor
final class NotesSidebar: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate, NSMenuDelegate, NSSearchFieldDelegate {
    unowned let controller: NotesController
    let outline = NSOutlineView()
    let search = NSSearchField()
    let deletedButton = DeletedButton()
    private(set) lazy var deletedPanel = DeletedPanel(self)
    private(set) var isShowingDeleted = false
    private var panelTop: NSLayoutConstraint!
    private let listScroll = NSScrollView()
    private(set) var nodes: [NoteNode] = []
    private var isUpdating = false
    private weak var renaming: NSTextField?
    private var missedUpdate = false
    private var commitsAtOnce = false
    /// True while a name is being typed. The list waits, so typing isn't cut short.
    var isRenaming: Bool { renaming?.currentEditor() != nil }
    /// Paths of what's selected. Kept here so that refreshing the list never changes it.
    private(set) var selection: Set<String> = []
    private var openFolders = Set(UserDefaults.standard.stringArray(forKey: "openNoteFolders") ?? [])
    static let dragType = NSPasteboard.PasteboardType("local.barbuddy.note-path")

    init(_ controller: NotesController) { self.controller = controller; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let column = NSTableColumn(identifier: .init("name"))
        outline.addTableColumn(column); outline.outlineTableColumn = column
        outline.headerView = nil; outline.style = .sourceList; outline.rowHeight = 30; outline.indentationPerLevel = 14
        outline.dataSource = self; outline.delegate = self
        outline.allowsMultipleSelection = true
        outline.registerForDraggedTypes([Self.dragType])
        outline.setDraggingSourceOperationMask(.move, forLocal: true)
        outline.target = self; outline.doubleAction = #selector(doubleClicked)
        outline.setAccessibilityLabel("Notes and folders")
        let menu = NSMenu(); menu.delegate = self; outline.menu = menu

        let scroll = listScroll
        scroll.documentView = outline; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.drawsBackground = false
        search.placeholderString = "Search notes"; search.delegate = self
        deletedButton.target = self; deletedButton.action = #selector(deletedClicked)
        deletedButton.allowed = { [unowned self] in $0.filter(canDelete) }
        deletedButton.dropped = { [unowned self] in drop(ontoDeleted: $0) }
        deletedPanel.isHidden = true
        let holder = NSView()
        panelTop = deletedPanel.topAnchor.constraint(equalTo: holder.safeAreaLayoutGuide.topAnchor, constant: 0)
        for view in [search, scroll, deletedButton, deletedPanel] as [NSView] { view.translatesAutoresizingMaskIntoConstraints = false; holder.addSubview(view) }
        NSLayoutConstraint.activate([
            search.topAnchor.constraint(equalTo: holder.safeAreaLayoutGuide.topAnchor, constant: 4),
            search.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: 12), search.trailingAnchor.constraint(equalTo: holder.trailingAnchor, constant: -12),
            scroll.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 8), scroll.leadingAnchor.constraint(equalTo: holder.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: holder.trailingAnchor), scroll.bottomAnchor.constraint(equalTo: deletedButton.topAnchor, constant: -6),
            deletedButton.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: 10), deletedButton.trailingAnchor.constraint(equalTo: holder.trailingAnchor, constant: -10),
            deletedButton.bottomAnchor.constraint(equalTo: holder.bottomAnchor, constant: -10), deletedButton.heightAnchor.constraint(equalToConstant: 30),
            panelTop, deletedPanel.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: 8), deletedPanel.trailingAnchor.constraint(equalTo: holder.trailingAnchor, constant: -8),
            deletedPanel.bottomAnchor.constraint(equalTo: holder.bottomAnchor, constant: -8),
        ])
        view = holder
    }

    // MARK: Recently Deleted

    @objc private func deletedClicked() { showDeleted(true) }

    /// Grows Recently Deleted out of its button, over the list, or shrinks it back.
    func showDeleted(_ show: Bool) {
        guard show != isShowingDeleted else { return }
        if show { finishRename() }
        isShowingDeleted = show
        let covered = [search, listScroll, deletedButton] as [NSView]
        let small = max(0, view.safeAreaRect.height - 38)
        if show {
            deletedPanel.clearSelection()
            if deletedPanel.isHidden { panelTop.constant = small; deletedPanel.alphaValue = 0 }
            deletedPanel.isHidden = false
            view.layoutSubtreeIfNeeded()
        } else { covered.forEach { $0.isHidden = false } }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : show ? 0.32 : 0.24
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
            panelTop.animator().constant = show ? 2 : small
            deletedPanel.animator().alphaValue = show ? 1 : 0
            covered.forEach { $0.animator().alphaValue = show ? 0 : 1 }
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                // It may have been opened or closed again in the meantime.
                if self.isShowingDeleted { covered.forEach { $0.isHidden = true } } else { self.deletedPanel.isHidden = true }
            }
        }
        if show { view.window?.makeFirstResponder(deletedPanel.list) }
        controller.deletedPanelChanged(isOpen: show)
    }

    private func canDelete(_ path: String) -> Bool { !path.hasPrefix(controller.deletedRoot.path + "/") }

    func drop(ontoDeleted paths: [String]) -> Bool {
        let urls = paths.filter(canDelete).map { URL(fileURLWithPath: $0) }
        return !urls.isEmpty && controller.delete(urls)
    }

    // MARK: Contents

    func show(_ nodes: [NoteNode]) {
        if isRenaming { missedUpdate = true; return }
        missedUpdate = false
        isUpdating = true
        defer { isUpdating = false }
        let open = openFolders
        self.nodes = nodes
        outline.reloadData()
        func expand(_ list: [NoteNode]) {
            for node in list where !node.children.isEmpty || node.kind == .folder {
                if open.contains(key(node)) { outline.expandItem(node); expand(node.children) }
            }
        }
        expand(nodes)
        // Puts the selection back without opening folders the user has closed.
        var rows = IndexSet()
        for row in 0..<outline.numberOfRows where (outline.item(atRow: row) as? NoteNode).map({ selection.contains($0.url.path) }) == true { rows.insert(row) }
        outline.selectRowIndexes(rows, byExtendingSelection: false)
    }

    /// Selects one item, opening the folders around it.
    func select(_ url: URL?) {
        if let url, canDelete(url.path) { showDeleted(false) }
        selection = url.map { [$0.path] } ?? []
        let was = isUpdating
        isUpdating = true
        defer { isUpdating = was }
        guard let url, let chain = path(to: url, in: nodes) else { outline.deselectAll(nil); return }
        chain.dropLast().forEach { outline.expandItem($0) }
        let row = outline.row(forItem: chain.last)
        if row >= 0 { outline.selectRowIndexes([row], byExtendingSelection: false); outline.scrollRowToVisible(row) }
    }

    private func path(to url: URL, in list: [NoteNode]) -> [NoteNode]? {
        for node in list {
            if node.url.path == url.path { return [node] }
            if let rest = path(to: url, in: node.children) { return [node] + rest }
        }
        return nil
    }

    func node(at url: URL) -> NoteNode? { path(to: url, in: nodes)?.last }
    private func key(_ node: NoteNode) -> String { controller.relativePath(node.url) }

    var selectedNode: NoteNode? { outline.selectedRow < 0 ? nil : outline.item(atRow: outline.selectedRow) as? NoteNode }

    /// Everything selected, leaving out items inside a folder that's also selected.
    var selectedNodes: [NoteNode] {
        let all = outline.selectedRowIndexes.compactMap { outline.item(atRow: $0) as? NoteNode }
        return all.filter { node in !all.contains { $0 !== node && node.url.path.hasPrefix($0.url.path + "/") } }
    }

    func beginRename(_ url: URL) {
        guard let node = node(at: url), node.kind == .folder || node.kind == .note else { return }
        select(url)
        let row = outline.row(forItem: node)
        guard row >= 0, let cell = outline.view(atColumn: 0, row: row, makeIfNecessary: true) as? NSTableCellView else { return }
        cell.textField?.isEditable = true
        view.window?.makeFirstResponder(cell.textField)
        renaming = cell.textField
    }

    /// Accepts a half-typed name straight away, before something else changes the list.
    func finishRename() {
        guard isRenaming else { return }
        commitsAtOnce = true
        view.window?.makeFirstResponder(nil)
        commitsAtOnce = false
    }

    // MARK: Outline

    func outlineView(_ v: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int { (item as? NoteNode)?.children.count ?? nodes.count }
    func outlineView(_ v: NSOutlineView, child i: Int, ofItem item: Any?) -> Any { (item as? NoteNode)?.children[i] ?? nodes[i] }
    func outlineView(_ v: NSOutlineView, isItemExpandable item: Any) -> Bool {
        guard let node = item as? NoteNode else { return false }
        return node.kind == .folder
    }

    func outlineView(_ v: NSOutlineView, viewFor column: NSTableColumn?, item: Any) -> NSView? {
        (item as? NoteNode).map(cell)
    }

    func cell(_ node: NoteNode) -> NSView {
        let cell = NSTableCellView(), icon = NSImageView(), label = NSTextField(labelWithString: node.title)
        let (symbol, color): (String, NSColor) = switch node.kind {
        case .folder: ("folder.fill", .systemPurple)
        case .note: ("note.text", .systemOrange)
        case .deletedNote: ("note.text", .secondaryLabelColor)
        }
        let kindName = node.kind == .folder ? "Folder" : "Note"
        icon.image = node.icon.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: kindName) } ?? NSImage(systemSymbolName: symbol, accessibilityDescription: kindName)
        icon.contentTintColor = color
        label.lineBreakMode = .byTruncatingTail; label.font = .systemFont(ofSize: 13)
        label.delegate = self; label.toolTip = node.title
        cell.textField = label; cell.imageView = icon
        let stack = NSStackView(views: [icon, label])
        if let detail = node.detail {
            let small = NSTextField(labelWithString: detail)
            small.font = .systemFont(ofSize: 11); small.textColor = .secondaryLabelColor; small.lineBreakMode = .byTruncatingHead
            // The days left matter more than the end of a long name.
            small.setContentCompressionResistancePriority(node.kind == .deletedNote ? .defaultHigh : .defaultLow, for: .horizontal)
            stack.addArrangedSubview(small)
        }
        label.setContentCompressionResistancePriority(.defaultLow + 1, for: .horizontal)
        stack.spacing = 7; stack.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(stack)
        NSLayoutConstraint.activate([icon.widthAnchor.constraint(equalToConstant: 18), stack.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                                     stack.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -4), stack.centerYAnchor.constraint(equalTo: cell.centerYAnchor)])
        return cell
    }

    func outlineViewSelectionDidChange(_ note: Notification) {
        guard !isUpdating else { return }
        selection = Set(outline.selectedRowIndexes.compactMap { (outline.item(atRow: $0) as? NoteNode)?.url.path })
        // With several selected, the open note stays as it is.
        if outline.numberOfSelectedRows == 1, let node = selectedNode { controller.clicked(node) }
    }

    func outlineViewItemDidExpand(_ note: Notification) { remember(note, true) }
    func outlineViewItemDidCollapse(_ note: Notification) { remember(note, false) }
    private func remember(_ note: Notification, _ isOpen: Bool) {
        guard let node = note.userInfo?["NSObject"] as? NoteNode else { return }
        if isOpen { openFolders.insert(key(node)) } else { openFolders.remove(key(node)) }
        UserDefaults.standard.set(Array(openFolders), forKey: "openNoteFolders")
    }

    /// Keeps an item selected, and a folder open, when it's renamed or moved.
    func itemMoved(_ from: URL, _ to: URL) {
        selection = Set(selection.map { $0 == from.path ? to.path : $0.hasPrefix(from.path + "/") ? to.path + $0.dropFirst(from.path.count) : $0 })
        let old = controller.relativePath(from), new = controller.relativePath(to)
        let moved = Set(openFolders.map { $0 == old ? new : $0.hasPrefix(old + "/") ? new + $0.dropFirst(old.count) : $0 })
        if moved != openFolders { openFolders = moved; UserDefaults.standard.set(Array(openFolders), forKey: "openNoteFolders") }
    }

    // MARK: Renaming

    @objc private func doubleClicked() {
        if outline.clickedRow >= 0, let node = outline.item(atRow: outline.clickedRow) as? NoteNode { beginRename(node.url) }
    }

    func controlTextDidEndEditing(_ note: Notification) {
        guard let field = note.object as? NSTextField, field !== search else { return }
        field.isEditable = false
        renaming = nil
        let row = outline.row(for: field)
        guard row >= 0, let node = outline.item(atRow: row) as? NoteNode else { return }
        let name = field.stringValue
        let isEmpty = name.trimmingCharacters(in: .whitespaces).isEmpty
        if isEmpty, node.kind == .note {
            field.stringValue = node.title
            if commitsAtOnce { controller.clearTitle(node.url) } else { DispatchQueue.main.async { [controller] in controller.clearTitle(node.url) } }
            return
        }
        if isEmpty || name == node.title {
            field.stringValue = node.title
            if missedUpdate { DispatchQueue.main.async { [controller] in controller.refreshSoon() } }
            return
        }
        if commitsAtOnce { controller.rename(node.url, to: name); return }
        // Wait for editing to finish before the list is rebuilt.
        DispatchQueue.main.async { [controller] in controller.rename(node.url, to: name) }
    }

    /// Escape puts the old name back.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard control !== search, selector == #selector(NSResponder.cancelOperation(_:)) else { return false }
        textView.string = selectedNode?.title ?? ""
        view.window?.makeFirstResponder(outline)
        return true
    }

    func controlTextDidChange(_ note: Notification) {
        if note.object as? NSSearchField === search { controller.search(search.stringValue) }
    }

    // MARK: Dragging

    func outlineView(_ v: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? {
        guard let node = item as? NoteNode else { return nil }
        let entry = NSPasteboardItem()
        entry.setString(node.url.path, forType: Self.dragType)
        return entry
    }

    /// The folder a drop would go into, or nil if it isn't allowed.
    func dropFolder(_ path: String, on target: NoteNode?) -> URL? {
        let folder = target == nil ? controller.root : target!.kind == .folder ? target!.url : target!.url.deletingLastPathComponent()
        if (folder.path + "/").hasPrefix(path + "/") || URL(fileURLWithPath: path).deletingLastPathComponent().path == folder.path { return nil }
        return folder
    }

    func outlineView(_ v: NSOutlineView, validateDrop info: NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation {
        let paths = Self.paths(info)
        var target = item as? NoteNode
        if target?.kind == .note { target = v.parent(forItem: target) as? NoteNode }
        guard paths.contains(where: { dropFolder($0, on: target) != nil }) else { return [] }
        v.setDropItem(target, dropChildIndex: NSOutlineViewDropOnItemIndex)
        return .move
    }

    func outlineView(_ v: NSOutlineView, acceptDrop info: NSDraggingInfo, item: Any?, childIndex: Int) -> Bool {
        drop(Self.paths(info), on: item as? NoteNode)
    }

    static func paths(_ info: NSDraggingInfo) -> [String] {
        let all = (info.draggingPasteboard.pasteboardItems ?? []).compactMap { $0.string(forType: dragType) }
        return all.filter { path in !all.contains { path.hasPrefix($0 + "/") } }
    }

    func drop(_ paths: [String], on target: NoteNode?) -> Bool {
        let allowed = paths.filter { dropFolder($0, on: target) != nil }
        guard let first = allowed.first, let folder = dropFolder(first, on: target) else { return false }
        let urls = allowed.map { URL(fileURLWithPath: $0) }
        return controller.move(urls, into: folder)
    }

    // MARK: Right-click menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let clicked = outline.clickedRow < 0 ? nil : outline.item(atRow: outline.clickedRow) as? NoteNode
        if isRenaming {
            finishRename()
            if let clicked, node(at: clicked.url) == nil { return }
        }
        // Right-clicking inside a group acts on the group; elsewhere, on that item only.
        let group = selectedNodes
        if let clicked, outline.numberOfSelectedRows > 1, selection.contains(clicked.url.path) { fill(menu, forGroup: group) }
        else { fill(menu, for: clicked) }
    }

    private func add(_ title: String, _ symbol: String, to menu: NSMenu, _ action: @escaping () -> Void) {
        let item = ClosureItem(title, action)
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        menu.addItem(item)
    }

    func fill(_ menu: NSMenu, forGroup group: [NoteNode]) {
        let c = controller, live = group.filter { $0.kind == .note || $0.kind == .folder }, gone = group.filter { $0.kind == .deletedNote }
        if live.isEmpty {
            guard !gone.isEmpty else { return }
            let urls = gone.map(\.url), count = gone.count == 1 ? "1 Note" : "\(gone.count) Notes"
            add("Put Back \(count)", "arrow.uturn.backward", to: menu) { c.restore(urls) }
            menu.addItem(.separator())
            add("Delete \(count) Permanently…", "trash.slash", to: menu) { c.confirmDeleteForever(urls) }
            return
        }
        if live.count == 1 { fill(menu, for: live[0]); return }
        let urls = live.map(\.url), kinds = Set(live.map(\.kind))
        let places = NSMenu()
        add("New Folder…", "folder.badge.plus", to: places) { c.newFolder(in: urls[0].deletingLastPathComponent(), containing: urls) }
        places.addItem(.separator())
        for (folder, name) in c.folderChoices() where urls.contains(where: { dropFolder($0.path, on: NoteNode(.folder, folder, "")) != nil }) {
            add(name, folder == c.root ? "tray" : "folder", to: places) { [weak self] in _ = self?.drop(urls.map(\.path), on: NoteNode(.folder, folder, "")) }
        }
        let move = NSMenuItem(title: "Add to Folder", action: nil, keyEquivalent: "")
        move.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil); move.submenu = places
        menu.addItem(move); menu.addItem(.separator())
        add("Delete \(live.count) \(kinds == [.note] ? "Notes" : kinds == [.folder] ? "Folders" : "Items")", "trash", to: menu) { _ = c.delete(urls) }
    }

    func fill(_ menu: NSMenu, for node: NoteNode?) {
        let c = controller
        switch node?.kind {
        case nil:
            add("New Note", "square.and.pencil", to: menu) { c.newNote(in: c.root) }
            add("New Folder", "folder.badge.plus", to: menu) { c.newFolder(in: c.root) }
        case .note, .folder:
            let node = node!, url = node.url
            if node.kind == .folder {
                add("New Note", "square.and.pencil", to: menu) { c.newNote(in: url) }
                add("New Folder Inside", "folder.badge.plus", to: menu) { c.newFolder(in: url) }
                menu.addItem(.separator())
            }
            let places = NSMenu()
            add("New Folder…", "folder.badge.plus", to: places) { c.newFolder(in: url.deletingLastPathComponent(), containing: [url]) }
            places.addItem(.separator())
            for (folder, name) in c.folderChoices() where dropFolder(url.path, on: NoteNode(.folder, folder, "")) != nil {
                add(name, folder == c.root ? "tray" : "folder", to: places) { _ = c.move([url], into: folder) }
            }
            let move = NSMenuItem(title: "Add to Folder", action: nil, keyEquivalent: "")
            move.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil); move.submenu = places
            menu.addItem(move)
            let icons = NSMenu(), grid = NSMenuItem()
            grid.view = NoteIconGrid(current: node.icon, tint: node.kind == .folder ? .systemPurple : .systemOrange) { c.setIcon($0, for: url) }
            icons.addItem(grid); icons.addItem(.separator())
            add("Use Standard Icon", node.kind == .folder ? "folder.fill" : "note.text", to: icons) { c.setIcon(nil, for: url) }
            let choose = NSMenuItem(title: "Choose Icon", action: nil, keyEquivalent: "")
            choose.image = NSImage(systemSymbolName: "face.smiling", accessibilityDescription: nil); choose.submenu = icons
            menu.addItem(choose)
            add("Rename", "pencil", to: menu) { c.sidebar.beginRename(url) }
            add("Show in Finder", "finder", to: menu) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            menu.addItem(.separator())
            add("Delete", "trash", to: menu) { _ = c.delete([url]) }
        case .deletedNote:
            let url = node!.url
            add("Put Back", "arrow.uturn.backward", to: menu) { c.restore([url]) }
            menu.addItem(.separator())
            add("Delete Permanently…", "trash.slash", to: menu) { c.confirmDeleteForever([url]) }
        }
    }
}

private final class ClosureItem: NSMenuItem {
    private let run: () -> Void
    init(_ title: String, _ run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { run() }
}
