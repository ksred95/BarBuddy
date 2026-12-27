import AppKit
import BarBuddyCore

/// Hears about changes iCloud or other apps make to the notes folder.
private final class NotesWatcher: NSObject, NSFilePresenter, @unchecked Sendable {
    let presentedItemURL: URL?
    let presentedItemOperationQueue = OperationQueue()
    private let changed: @Sendable () -> Void

    init(_ url: URL, _ changed: @escaping @Sendable () -> Void) {
        presentedItemURL = url; self.changed = changed
        presentedItemOperationQueue.maxConcurrentOperationCount = 1
    }
    func presentedItemDidChange() { changed() }
    func presentedSubitemDidChange(at url: URL) { changed() }
    func presentedSubitemDidAppear(at url: URL) { changed() }
    func presentedSubitem(at old: URL, didMoveTo new: URL) { changed() }
    func presentedSubitem(at url: URL, didGain version: NSFileVersion) { changed() }
    func accommodatePresentedSubitemDeletion(at url: URL) async throws { changed() }
}

@MainActor
final class NotesController: NSObject, NSWindowDelegate, NSToolbarDelegate, NSToolbarItemValidation {
    private struct Open {
        var url: URL, id: UUID, data: Data
        var isDirty = false
    }
    private struct Cached: Sendable { var modified: Date, text: String }

    private(set) var library: NoteLibrary!
    private var watcher: NotesWatcher?
    private(set) var window: NSWindow?
    private(set) lazy var sidebar = NotesSidebar(self)
    let editor = NoteEditor()
    private var open: Open?
    private var tree: NoteFolder?
    private var deleted: [NoteItem] = []
    private var texts: [String: Cached] = [:]
    private var query = ""
    /// A note that was clicked before iCloud had downloaded it.
    private var wanted: URL?
    private var saveTimer: Timer?
    private var scanning: Task<Void, Never>?
    private var generation = 0
    private var previousApp: NSRunningApplication?
    private let testRoot: URL?

    init(testRoot: URL? = nil) {
        self.testRoot = testRoot
        super.init()
        if testRoot == nil { clearedTitles = Set(UserDefaults.standard.stringArray(forKey: "clearedNoteTitles") ?? []) }
        editor.onEdit = { [weak self] in self?.edited() }
        editor.onRename = { [weak self] in self?.renameOpen(to: $0) }
        editor.onNewNote = { [weak self] in self?.newNote(nil) }
        editor.text.onFormatChange = { [weak self] in self?.updateToolbar() }
        // Ends by itself when notes are turned off.
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
    }
    @objc private func willSleep() { save() }

    var root: URL { library.root }
    var deletedRoot: URL { library.deletedRoot }
    var openURL: URL? { open?.url }
    func relativePath(_ url: URL) -> String { library.relativePath(url) }

    // MARK: Where notes live

    static var usesCloud: Bool { !Preferences.shared.notesOnThisMac }
    static var folder: URL { usesCloud ? CloudDrive.folder : CloudDrive.local }

    /// Returns false if there's nowhere to keep notes yet.
    private func prepare() -> Bool {
        if library != nil {
            // Left running for weeks, it still has to clear old deleted notes.
            guard cloudWentAway else { library.clearExpired(); return true }
            guard shutDown() else { return true }
        }
        if cloudWentAway {
            let alert = NSAlert()
            alert.messageText = "iCloud Drive is turned off"
            alert.informativeText = "BarBuddy keeps notes in iCloud Drive so they're on all your devices. Turn it on in System Settings, or keep notes on this Mac only."
            alert.addButton(withTitle: "Open System Settings"); alert.addButton(withTitle: "Keep on This Mac"); alert.addButton(withTitle: "Cancel")
            NSApp.activate(ignoringOtherApps: true)
            switch alert.runModal() {
            case .alertFirstButtonReturn: NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preferences.AppleIDPrefPane")!); return false
            case .alertSecondButtonReturn: Preferences.shared.notesOnThisMac = true
            default: return false
            }
        }
        if testRoot == nil, Self.usesCloud { OldName.moveNotes(in: CloudDrive.drive) }
        let library = NoteLibrary(root: testRoot ?? Self.folder)
        // In iCloud the folder is made with the first note, not before. On a new Mac,
        // making it early could clash with the real one that's still arriving.
        if testRoot != nil || !Self.usesCloud {
            do { try library.prepare() } catch {
                NSApp.activate(ignoringOtherApps: true)
                NSAlert(error: error).runModal()
                return false
            }
        }
        let watcher = NotesWatcher(library.root) { [weak self] in
            // While the window's closed there's nothing to keep up to date. Opening it looks again.
            Task { @MainActor in if let self, self.isOpen { self.refreshSoon() } }
        }
        NSFileCoordinator.addFilePresenter(watcher)
        library.presenter = watcher
        self.library = library; self.watcher = watcher
        library.clearExpired()
        return true
    }

    /// Notes belong in iCloud Drive, but it's switched off.
    private var cloudWentAway: Bool { testRoot == nil && Self.usesCloud && !CloudDrive.isOn() }

    /// iCloud Drive was switched off mid-note: carries on with this note on this Mac.
    func keepOnThisMac() {
        guard let current = open, let data = editor.rtf else { return }
        let name = title(current.url), stamped = NoteLibrary.stamp(NoteLibrary.stamp(data, id: current.id), icon: NoteLibrary.icon(in: current.data))
        let local = NoteLibrary(root: CloudDrive.local)
        do {
            try local.prepare()
            let url = try local.createNote(titled: name, in: local.root, stamped)
            if let watcher { NSFileCoordinator.removeFilePresenter(watcher) }
            watcher = nil; library = nil; open = nil
            Preferences.shared.notesOnThisMac = true
            guard prepare() else { return }
            refreshNow(); openNote(url)
        } catch { editor.show("Couldn't save: \(error.localizedDescription) Your text is still here.", button: "Try Again") { [weak self] in self?.keepOnThisMac() } }
    }

    /// Moves notes kept on this Mac into iCloud Drive. Returns a problem, if there was one.
    func moveToCloud() -> String? {
        guard Preferences.shared.notesOnThisMac else { return nil }
        guard CloudDrive.isOn() else { return "iCloud Drive is off." }
        let wasOpen = isOpen
        guard library == nil || shutDown() else { return "A note couldn't be saved, so nothing was moved." }
        do {
            try NoteLibrary(root: CloudDrive.folder).adopt(NoteLibrary(root: CloudDrive.local))
            Preferences.shared.notesOnThisMac = false
        } catch { return "Not everything could be moved: \(error.localizedDescription) Nothing was lost. Try again." }
        if wasOpen { show() }
        return nil
    }

    // MARK: Window

    func toggle() {
        if let window, window.isVisible, window.isKeyWindow { close() } else { show() }
    }

    func show() {
        guard prepare() else { return }
        if window == nil { makeWindow() }
        // In the Dock while the window is open or minimised.
        NSApp.setActivationPolicy(.regular)
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        refreshNow()
        if open == nil, sidebar.selection.isEmpty, let last = UserDefaults.standard.string(forKey: "lastNote") {
            let url = root.appendingPathComponent(last)
            if tree?.allNotes.contains(where: { $0.url.path == url.path }) == true { openNote(url) }
        }
        #if DEBUG
        if SelfCheck.isRunning { window?.orderFrontRegardless(); return }
        #endif
        if NSWorkspace.shared.frontmostApplication != .current { previousApp = NSWorkspace.shared.frontmostApplication }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        if open != nil { window?.makeFirstResponder(editor.text) }
    }

    /// Always saves first. If saving fails the window stays, so nothing is lost.
    func close() {
        guard let window, window.isVisible, windowShouldClose(window) else { return }
        window.close()
    }

    /// Open on screen or minimised to the Dock.
    var isOpen: Bool { window.map { $0.isVisible || $0.isMiniaturized } ?? false }

    func windowShouldClose(_ sender: NSWindow) -> Bool { finish() }
    func windowWillClose(_ notification: Notification) {
        returnToPreviousApp()
        NSApp.setActivationPolicy(.accessory)
    }
    func windowDidResignKey(_ notification: Notification) { save() }
    func windowDidBecomeKey(_ notification: Notification) { refreshSoon() }

    private func returnToPreviousApp() {
        guard let app = previousApp, !app.isTerminated, NSApp.isActive else { return }
        previousApp = nil
        NSApp.yieldActivation(to: app)
        app.activate()
    }

    /// For quitting, or turning notes off. False if something couldn't be saved.
    func shutDown() -> Bool {
        guard finish() else { return false }
        if isOpen { window?.close() }
        if let watcher { NSFileCoordinator.removeFilePresenter(watcher) }
        watcher = nil; library = nil; open = nil; scanning?.cancel()
        if window != nil { editor.clear() }
        return true
    }

    private func makeWindow() {
        let split = NSSplitViewController()
        let side = NSSplitViewItem(sidebarWithViewController: sidebar)
        side.minimumThickness = 210; side.maximumThickness = 380
        let main = NSSplitViewItem(viewController: editor); main.minimumThickness = 460
        split.addSplitViewItem(side); split.addSplitViewItem(main)
        let window = NSWindow(contentViewController: split)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.title = "Notes"; window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false; window.delegate = self
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenPrimary]
        let toolbar = NSToolbar(identifier: "notes")
        toolbar.delegate = self; toolbar.displayMode = .iconOnly
        window.toolbar = toolbar; window.toolbarStyle = .unified
        window.setContentSize(NSSize(width: 1020, height: 640)); window.minSize = NSSize(width: 860, height: 420)
        split.splitView.setPosition(256, ofDividerAt: 0)
        window.center()
        if testRoot == nil { window.setFrameAutosaveName("notes") }
        self.window = window
        updateToolbar()
        followStyleSetting()
    }

    private func followStyleSetting() {
        let isOn = withObservationTracking { Preferences.shared.notesShowsStyles } onChange: { [weak self] in
            Task { @MainActor in self?.followStyleSetting() }
        }
        editor.text.showsStyles = isOn
        showColumnState(isOn)
    }

    private func showColumnState(_ isOn: Bool) {
        guard column.segmentCount > 0 else { return }
        column.setSelected(isOn, forSegment: 0)
        column.setToolTip(isOn ? "Hide the style column" : "Show the style column", forSegment: 0)
    }

    // MARK: Listing

    private var refreshing: Task<Void, Never>?

    func refreshSoon(after delay: Int = 350) {
        refreshing?.cancel()
        refreshing = Task {
            try? await Task.sleep(for: .milliseconds(delay))
            // Not in the middle of a click or drag.
            while !Task.isCancelled, NSEvent.pressedMouseButtons != 0 { try? await Task.sleep(for: .milliseconds(100)) }
            if !Task.isCancelled, library != nil { refreshNow() }
        }
    }

    func refreshNow() {
        guard let library else { return }
        apply(library.scan(), library.deletedNotes())
        generation += 1
        let mine = generation, notes = tree?.allNotes ?? [], old = texts
        scanning?.cancel()
        // Reading every note for search can be slow, so it happens in the background.
        scanning = Task { [weak self] in
            let reading = Task.detached { () -> ([String: Cached], Int, Bool) in
                var out: [String: Cached] = [:], waiting = !FileManager.default.fileExists(atPath: library.root.path)
                for note in notes {
                    if Task.isCancelled { break }
                    if let hit = old[note.url.path], hit.modified == note.modified { out[note.url.path] = hit; continue }
                    if !NoteLibrary.isDownloaded(note.url) { waiting = true; try? FileManager.default.startDownloadingUbiquitousItem(at: note.url); continue }
                    if let data = try? Data(contentsOf: note.url), let text = NSAttributedString(rtf: data, documentAttributes: nil)?.string {
                        out[note.url.path] = Cached(modified: note.modified, text: text)
                    }
                }
                return (out, Task.isCancelled ? 0 : library.rescueClashes(in: notes), waiting)
            }
            let (found, rescued, waiting) = await withTaskCancellationHandler { await reading.value } onCancel: { reading.cancel() }
            guard let self, mine == self.generation, self.library === library else { return }
            // A note saved while this was running is newer than what was read.
            self.texts = found.merging(self.texts.filter { found[$0.key] != nil }) { $0.modified >= $1.modified ? $0 : $1 }
            if rescued > 0 { self.refreshNow(); self.editor.show("A note was changed in two places, so both versions were kept.") }
            else if !self.query.isEmpty { self.list() }
            // Keep looking while notes are still arriving from iCloud.
            if waiting, self.isOpen { self.refreshSoon(after: 3000) }
        }
    }

    private func apply(_ tree: NoteFolder, _ deleted: [NoteItem]) {
        self.tree = tree; self.deleted = deleted
        checkOpenNote()
        list()
    }

    /// Follows the open note if another device moved, changed or deleted it.
    private func checkOpenNote() {
        if open == nil, let url = wanted, FileManager.default.fileExists(atPath: url.path), NoteLibrary.isDownloaded(url) { openNote(url) }
        guard let current = open, !library.isDeleted(current.url) else { return }
        if !FileManager.default.fileExists(atPath: current.url.path) {
            if let moved = library.locate(current.id) { sidebar.itemMoved(current.url, moved); open?.url = moved; editor.titleField.stringValue = title(moved) }
            else if !current.isDirty { open = nil; editor.clear(); updateToolbar() }
            return
        }
        if !current.isDirty, !editor.titleField.isBeingEdited, let disk = try? Data(contentsOf: current.url), disk != current.data { load(current.url, disk, keepingPlace: true) }
    }

    private func list() {
        guard let tree else { return }
        func nodes(_ folder: NoteFolder) -> [NoteNode] {
            folder.folders.map { NoteNode(.folder, $0.url, $0.name, icon: $0.icon, children: nodes($0)) } + folder.notes.map { NoteNode(.note, $0.url, $0.title, icon: $0.icon) }
        }
        var all: [NoteNode]
        if query.isEmpty {
            all = nodes(tree)
        } else {
            all = tree.allNotes.filter { $0.title.localizedStandardContains(query) || texts[$0.url.path]?.text.localizedStandardContains(query) == true }.map {
                let place = (relativePath($0.url) as NSString).deletingLastPathComponent
                return NoteNode(.note, $0.url, $0.title, icon: $0.icon, detail: place.isEmpty ? nil : place)
            }
        }
        sidebar.show(all)
        sidebar.deletedPanel.show(deleted.map {
            let days = library.daysLeft($0.url)
            return NoteNode(.deletedNote, $0.url, $0.title, icon: $0.icon, detail: days == 1 ? "1 day left" : "\(days) days left")
        })
        // A note may have arrived in a folder that was empty.
        if editor.prompt == Self.emptyFolder, !emptyFolderIsSelected { editor.clear() }
    }

    func search(_ text: String) {
        save()
        query = text.trimmingCharacters(in: .whitespaces)
        list()
    }

    func folderChoices() -> [(URL, String)] {
        [(root, "Top Level")] + (tree?.allFolders.map { ($0.url, relativePath($0.url).replacingOccurrences(of: "/", with: " › ")) } ?? [])
    }

    // MARK: Opening and saving

    private func title(_ url: URL) -> String { url.deletingPathExtension().lastPathComponent }

    private static let emptyFolder = "This folder is empty"

    private var emptyFolderIsSelected: Bool {
        guard sidebar.selection.count == 1, let path = sidebar.selection.first else { return false }
        return tree?.allFolders.first { $0.url.path == path }?.allNotes.isEmpty == true
    }

    func clicked(_ node: NoteNode) {
        switch node.kind {
        case .note, .deletedNote: openNote(node.url)
        case .folder:
            wanted = nil
            if emptyFolderIsSelected { showEmptyFolder() }
        }
    }

    /// The note to go back to when Recently Deleted closes.
    private var beforeDeleted: URL?

    func deletedPanelChanged(isOpen: Bool) {
        if isOpen { beforeDeleted = open?.url; return }
        // Nothing in the list would match a deleted note left on screen.
        guard let current = open, library.isDeleted(current.url) else { return }
        open = nil; editor.clear(); updateToolbar()
        if let back = beforeDeleted, FileManager.default.fileExists(atPath: back.path) { openNote(back) } else { sidebar.select(nil) }
    }

    /// Offers a new note instead of leaving the last one on screen.
    private func showEmptyFolder() {
        guard finish() else { sidebar.select(open?.url); return }
        open = nil
        editor.clear(prompt: Self.emptyFolder)
        updateToolbar()
    }

    func openNote(_ url: URL) {
        if open?.url.path == url.path { return }
        guard finish() else { sidebar.select(open?.url); return }
        open = nil; wanted = nil
        if !sidebar.selection.contains(url.path) { sidebar.select(url) }
        if !NoteLibrary.isDownloaded(url) {
            wanted = url
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
            editor.clear(message: "Downloading this note from iCloud. It will open by itself.")
            updateToolbar()
            return
        }
        do { load(url, try library.read(url)) } catch { editor.clear(message: "Couldn't open this note: \(error.localizedDescription)") }
        updateToolbar()
    }

    private func load(_ url: URL, _ data: Data, keepingPlace: Bool = false) {
        guard NSAttributedString(rtf: data, documentAttributes: nil) != nil else {
            // Never open something unreadable for editing, or a save could destroy it.
            open = nil
            editor.clear(message: "This note can't be read, so BarBuddy has left it alone.")
            return
        }
        open = Open(url: url, id: NoteLibrary.id(in: data) ?? UUID(), data: data)
        let isDeleted = library.isDeleted(url)
        editor.load(title: title(url), data, editable: !isDeleted, keepingPlace: keepingPlace)
        if isDeleted {
            editor.show("Deleted. It will be removed for good in \(library.daysLeft(url)) days.", button: "Put Back") { [weak self] in self?.restore([url]) }
        } else if testRoot == nil { UserDefaults.standard.set(relativePath(url), forKey: "lastNote") }
    }

    private func edited() {
        open?.isDirty = true
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: false) { [weak self] _ in MainActor.assumeIsolated { _ = self?.save() } }
    }

    @discardableResult
    func save() -> Bool {
        saveTimer?.invalidate()
        guard let current = open, current.isDirty, library != nil else { return true }
        guard let data = editor.rtf else { return false }
        if cloudWentAway, !FileManager.default.fileExists(atPath: current.url.path) {
            editor.show("iCloud Drive has been turned off, so this note has nowhere to save. Your text is still here.", button: "Keep on This Mac") { [weak self] in self?.keepOnThisMac() }
            return false
        }
        do {
            let saved = try library.save(data, id: current.id, to: current.url, expecting: current.data)
            open = Open(url: saved.url, id: NoteLibrary.id(in: saved.data) ?? current.id, data: saved.data)
            // So search finds words typed a moment ago.
            let modified = try? FileManager.default.attributesOfItem(atPath: saved.url.path)[.modificationDate] as? Date
            texts[saved.url.path] = Cached(modified: modified ?? Date(), text: editor.text.string)
            if saved.url.path != current.url.path {
                editor.titleField.stringValue = title(saved.url)
                sidebar.itemMoved(current.url, saved.url)
                refreshNow()
            }
            if saved.keptBoth { editor.show("This note was also changed somewhere else, so both versions were kept. This is the one from this Mac.") }
            else if editor.message?.hasPrefix("Couldn't save") == true { editor.show(nil) }
            return true
        } catch {
            editor.show("Couldn't save: \(error.localizedDescription) Your text is still here.", button: "Try Again") { [weak self] in self?.save() }
            return false
        }
    }

    /// Saves, and names a new note after its first line if it was never given a title.
    private func finish() -> Bool {
        if window != nil { sidebar.finishRename() }
        if let current = open, editor.titleField.isBeingEdited, !library.isDeleted(current.url) { renameOpen(to: editor.titleField.stringValue) }
        guard save() else { return false }
        if let current = open, !library.isDeleted(current.url), isUnnamed(current.url), !clearedTitles.contains(current.id.uuidString),
           let line = editor.text.string.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }).first(where: { !$0.isEmpty }) {
            renameOpen(to: String(line.prefix(60)))
        }
        return true
    }

    // MARK: Changes

    private func attempt(_ work: () throws -> Void) -> Bool {
        if window != nil { sidebar.finishRename() }
        do { try work(); refreshNow(); return true }
        catch { refreshNow(); editor.show(error.localizedDescription); return false }
    }

    /// Updates the open note's address after it, or a folder around it, moves.
    private func follow(_ old: URL, _ new: URL) {
        sidebar.itemMoved(old, new)
        guard let current = open?.url.path else { return }
        if current == old.path { open?.url = new }
        else if current.hasPrefix(old.path + "/") { open?.url = new.appendingPathComponent(String(current.dropFirst(old.path.count + 1))) }
        if let url = open?.url { editor.titleField.stringValue = title(url) }
    }

    private func renameOpen(to name: String) {
        guard let url = open?.url, !library.isDeleted(url) else { return }
        if name.trimmingCharacters(in: .whitespaces).isEmpty { clearTitle(url); return }
        if name == title(url) { editor.titleField.stringValue = title(url); return }
        rename(url, to: name)
    }

    private func isUnnamed(_ url: URL) -> Bool { title(url).wholeMatch(of: #/New Note( \d+)?/#) != nil }

    /// Notes whose title was deleted on purpose. They stay "New Note" instead of being named after their first line.
    private var clearedTitles: Set<String> = [] {
        didSet { if testRoot == nil { UserDefaults.standard.set(Array(clearedTitles), forKey: "clearedNoteTitles") } }
    }

    /// A title can't be blank, as it's also the file's name, so an emptied one goes back to "New Note".
    func clearTitle(_ url: URL) {
        if !isUnnamed(url) {
            guard save() else { return }
            let id = open?.url.path == url.path ? open?.id : (try? library.read(url)).flatMap { NoteLibrary.id(in: $0) }
            guard attempt({ follow(url, try library.rename(url, to: "New Note")) }) else { return }
            if let id { clearedTitles.insert(id.uuidString) }
        }
        if let current = open?.url { editor.titleField.stringValue = title(current) }
    }

    func rename(_ url: URL, to name: String) {
        guard save() else { return }
        _ = attempt { follow(url, try library.rename(url, to: name)) }
    }

    func setIcon(_ icon: String?, for url: URL) {
        guard save() else { return }
        _ = attempt {
            let data = try library.setIcon(icon, for: url)
            if let data, open?.url.path == url.path { open?.data = data; open?.id = NoteLibrary.id(in: data) ?? UUID() }
        }
    }

    func move(_ urls: [URL], into folder: URL) -> Bool {
        guard save() else { return false }
        return attempt { for url in urls { follow(url, try library.move(url, into: folder)) } }
    }

    func delete(_ urls: [URL]) -> Bool {
        guard save() else { return false }
        if let current = open?.url.path, urls.contains(where: { current == $0.path || current.hasPrefix($0.path + "/") }) { open = nil; editor.clear(); updateToolbar() }
        return attempt { for url in urls { _ = try library.delete(url) } }
    }

    func restore(_ urls: [URL]) {
        guard save() else { return }
        var back: URL?
        // The open one is about to move, so let go of it first.
        if let current = open?.url.path, urls.contains(where: { $0.path == current }) { open = nil; editor.clear() }
        _ = attempt { for url in urls { back = try library.restore(url) } }
        if let back { openNote(back) } else { updateToolbar() }
    }

    func confirmDeleteForever(_ urls: [URL]) {
        guard let window, let first = urls.first else { return }
        let alert = NSAlert()
        alert.messageText = urls.count == 1 ? "Permanently delete “\(title(first))”?" : "Permanently delete \(urls.count) notes?"
        alert.informativeText = "This removes it from all your devices and can't be undone."
        alert.addButton(withTitle: "Delete").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] answer in
            if answer == .alertFirstButtonReturn { self?.deleteForever(urls) }
        }
    }

    func deleteForever(_ urls: [URL]) {
        if let current = open?.url.path, urls.contains(where: { $0.path == current }) { open = nil; editor.clear(); updateToolbar() }
        _ = attempt { for url in urls { try library.deleteForever(url) } }
    }

    /// New items go beside whatever is selected.
    private var selectedFolder: URL {
        guard let node = sidebar.selectedNode, query.isEmpty else { return root }
        return switch node.kind { case .folder: node.url; case .note: node.url.deletingLastPathComponent(); default: root }
    }

    func newNote(in folder: URL) {
        guard finish() else { return }
        clearSearch()
        let blank = NSAttributedString(string: "", attributes: [:]).rtf(from: NSRange(location: 0, length: 0), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]) ?? Data("{\\rtf1\\ansi}".utf8)
        var made: URL?
        _ = attempt { made = try library.createNote(in: folder, NoteLibrary.stamp(blank, id: UUID())) }
        guard let made else { return }
        openNote(made)
        sidebar.select(made)
        window?.makeFirstResponder(editor.text)
    }

    /// Makes a folder and starts renaming it. `item` is moved inside, if given.
    func newFolder(in folder: URL, containing items: [URL] = []) {
        guard save() else { return }
        clearSearch()
        var made: URL?
        _ = attempt {
            let new = try library.createFolder(in: folder)
            made = new
            for item in items { follow(item, try library.move(item, into: new)) }
        }
        guard let made else { return }
        sidebar.select(made)
        if items.isEmpty { showEmptyFolder() }
        sidebar.beginRename(made)
    }

    private func clearSearch() { sidebar.search.stringValue = ""; query = "" }

    // MARK: Menu and toolbar commands

    @objc func newNote(_ sender: Any?) { sidebar.finishRename(); newNote(in: selectedFolder) }
    @objc func newNoteFolder(_ sender: Any?) { sidebar.finishRename(); newFolder(in: selectedFolder) }
    @objc func deleteNote(_ sender: Any?) { sidebar.finishRename(); if let urls = toolbarDeletes { _ = delete(urls) } }

    /// The toolbar's trash takes the open note, or everything if several are
    /// selected. With one folder selected it's off, so it's never unclear what goes.
    private var toolbarDeletes: [URL]? {
        let live = sidebar.selectedNodes.filter { $0.kind == .note || $0.kind == .folder }
        if sidebar.selection.count > 1 { return live.isEmpty ? nil : live.map(\.url) }
        if live.first?.kind == .folder { return nil }
        return open.flatMap { library.isDeleted($0.url) ? nil : [$0.url] }
    }
    @objc func noteBold(_ sender: Any?) { format { $0.toggle(.boldFontMask) } }
    @objc func noteItalic(_ sender: Any?) { format { $0.toggle(.italicFontMask) } }
    @objc func noteUnderline(_ sender: Any?) { format { $0.toggleLine(.underlineStyle) } }
    @objc func noteStrikethrough(_ sender: Any?) { format { $0.toggleLine(.strikethroughStyle) } }
    @objc func noteBullets(_ sender: Any?) { format { $0.toggleList(.disc) } }
    @objc func noteNumbers(_ sender: Any?) { format { $0.toggleList(.decimal) } }
    @objc func searchNotes(_ sender: Any?) { sidebar.showDeleted(false); window?.makeFirstResponder(sidebar.search) }

    private func format(_ change: (NoteTextView) -> Void) {
        guard editor.text.isEditable, open != nil, !editor.titleField.isBeingEdited else { return }
        change(editor.text)
        updateToolbar()
    }

    private let stylePicker = NSPopUpButton(), fontPicker = NSPopUpButton(), sizePicker = NSPopUpButton()
    private let looks = NSSegmentedControl(), lists = NSSegmentedControl(), column = NSSegmentedControl()

    @objc private func styleChosen() { format { $0.setStyle(NoteStyle(rawValue: stylePicker.indexOfSelectedItem) ?? .body) }; focusText() }
    @objc private func fontChosen() { if let name = fontPicker.titleOfSelectedItem { format { $0.setFamily(name) } }; focusText() }
    @objc private func sizeChosen() { if let size = sizePicker.titleOfSelectedItem.flatMap(Double.init) { format { $0.setSize(size) } }; focusText() }
    @objc private func lookChosen() {
        format {
            switch looks.selectedSegment {
            case 0: $0.toggle(.boldFontMask)
            case 1: $0.toggle(.italicFontMask)
            case 2: $0.toggleLine(.underlineStyle)
            default: $0.toggleLine(.strikethroughStyle)
            }
        }
    }
    @objc private func listChosen() { format { $0.toggleList(lists.selectedSegment == 0 ? .disc : .decimal) } }
    /// The same setting as in the Settings window, so each follows the other.
    @objc private func columnChosen() { Preferences.shared.notesShowsStyles = column.isSelected(forSegment: 0) }
    private func focusText() { window?.makeFirstResponder(editor.text) }

    func updateToolbar() {
        let text = editor.text, on = open != nil && text.isEditable
        for control in [stylePicker, fontPicker, sizePicker, looks, lists] as [NSControl] { control.isEnabled = on }
        guard on, sizePicker.numberOfItems > 0 else { return }
        if let style = text.currentStyle { stylePicker.selectItem(at: style.rawValue) } else { stylePicker.select(nil) }
        func choose(_ picker: NSPopUpButton, _ title: String) {
            // Pasted text can use a font or size that isn't in the list.
            if picker.item(withTitle: title) == nil { picker.addItem(withTitle: title) }
            picker.selectItem(withTitle: title)
        }
        choose(fontPicker, text.currentFont.familyName ?? text.family)
        choose(sizePicker, "\(Int(text.currentFont.pointSize.rounded()))")
        for (i, isOn) in [text.has(.boldFontMask), text.has(.italicFontMask), text.hasLine(.underlineStyle), text.hasLine(.strikethroughStyle)].enumerated() {
            looks.setSelected(isOn, forSegment: i)
        }
        lists.setSelected(text.currentList == .disc, forSegment: 0); lists.setSelected(text.currentList == .decimal, forSegment: 1)
    }

    func validateToolbarItem(_ item: NSToolbarItem) -> Bool {
        item.itemIdentifier.rawValue != "delete" || library != nil && toolbarDeletes != nil
    }

    private static let items: [NSToolbarItem.Identifier] = ["note", "folder", "style", "font", "size", "looks", "lists", "delete", "column"].map { .init($0) }

    /// "Bold  ⌘B", shown when the pointer rests on a button.
    private static func hint(_ label: String, _ keys: String?) -> String { keys.map { "\(label)  \($0)" } ?? label }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        let i = Self.items
        return [.flexibleSpace, i[1], i[0], .sidebarTrackingSeparator, i[8], i[2], i[3], i[4], i[5], i[6], .flexibleSpace, i[7]]
    }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(toolbar) }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: id)
        func button(_ label: String, _ symbol: String, _ action: Selector, keys: String? = nil) {
            item.label = label; item.toolTip = Self.hint(label, keys); item.isBordered = true
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label); item.target = self; item.action = action
        }
        func picker(_ label: String, _ picker: NSPopUpButton, _ titles: [String], _ width: CGFloat, _ action: Selector) {
            picker.removeAllItems(); picker.addItems(withTitles: titles); picker.target = self; picker.action = action
            picker.selectItem(withTitle: titles.contains("Body") ? "Body" : titles.contains("15") ? "15" : titles[0])
            picker.widthAnchor.constraint(equalToConstant: width).isActive = true
            picker.setAccessibilityLabel(label)
            item.label = label; item.toolTip = label; item.view = picker
        }
        func segments(_ label: String, _ control: NSSegmentedControl, _ parts: [(String, String, String)], _ action: Selector) {
            control.segmentCount = parts.count; control.trackingMode = .selectAny; control.target = self; control.action = action
            for (i, part) in parts.enumerated() {
                control.setImage(NSImage(systemSymbolName: part.0, accessibilityDescription: part.1), forSegment: i); control.setToolTip(Self.hint(part.1, part.2), forSegment: i)
            }
            item.label = label; item.view = control
        }
        switch id.rawValue {
        case "note": button("New Note", "square.and.pencil", #selector(newNote(_:)), keys: "⌘N")
        case "folder": button("New Folder", "folder.badge.plus", #selector(newNoteFolder(_:)), keys: "⇧⌘N")
        case "delete": button("Delete", "trash", #selector(deleteNote(_:)))
        case "style":
            picker("Style", stylePicker, NoteStyle.allCases.map(\.name), 118, #selector(styleChosen))
            // What to type for each style, whether or not the column that shows them is on.
            for (entry, style) in zip(stylePicker.itemArray, NoteStyle.allCases) { entry.badge = NSMenuItemBadge(string: style.tag) }
        case "font":
            picker("Font", fontPicker, NoteFonts.families, 142, #selector(fontChosen))
            for entry in fontPicker.itemArray { entry.attributedTitle = NSAttributedString(string: entry.title, attributes: [.font: NoteFonts.font(entry.title, 13)]) }
        case "size": picker("Size", sizePicker, NoteFonts.sizes.map(String.init), 66, #selector(sizeChosen))
        case "looks": segments("Format", looks, [("bold", "Bold", "⌘B"), ("italic", "Italic", "⌘I"), ("underline", "Underline", "⌘U"), ("strikethrough", "Strikethrough", "⇧⌘X")], #selector(lookChosen))
        case "lists": segments("Lists", lists, [("list.bullet", "Bullet points", "⇧⌘7"), ("list.number", "Numbered list", "⇧⌘9")], #selector(listChosen))
        case "column":
            segments("Style Column", column, [("chevron.left.forwardslash.chevron.right", "Style column", "")], #selector(columnChosen))
            showColumnState(Preferences.shared.notesShowsStyles)
        default: return nil
        }
        return item
    }
}
