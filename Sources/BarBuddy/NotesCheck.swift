#if DEBUG
import AppKit
import BarBuddyCore
import SwiftUI

/// Developer check: `BarBuddy --self-check-notes <folder>` drives the real notes
/// window using a temporary folder. It never touches real notes or iCloud.
extension SelfCheck {
    static func runNotes(into folder: String) async {
        setvbuf(stdout, nil, _IONBF, 0)
        var failures = 0
        func check(_ name: String, _ ok: Bool) { print(ok ? "ok   " : "FAIL ", name); if !ok { failures += 1 } }
        func settle(_ ms: Int = 1300) async { try? await Task.sleep(for: .milliseconds(ms)) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("BarBuddyNotesCheck-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let notes = NotesController(testRoot: root)
        notes.show()
        guard let window = notes.window else { print("FAIL  no window"); exit(1) }
        func snap(_ name: String) {
            guard let image = capture(window) else { return }
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
        }
        let editor = notes.editor, text = editor.text, side = notes.sidebar
        func type(_ s: String) { for c in s { c == "\n" ? text.insertNewline(nil) : text.insertText(String(c), replacementRange: NSRange(location: NSNotFound, length: 0)) } }
        func disk(_ url: URL?) -> NSAttributedString? { url.flatMap { try? Data(contentsOf: $0) }.flatMap { NSAttributedString(rtf: $0, documentAttributes: nil) } }
        func paths() -> [String] { notes.library.scan().allNotes.map { notes.relativePath($0.url) }.sorted() }
        await settle(600); snap("n1-empty")

        // The switch in Settings
        let prefs = Preferences.shared
        check("notes are on by default", prefs.notesEnabled)
        prefs.notesEnabled = false
        let model = SettingsModel(hotKeys: [:], openNotes: {})
        check("no notes shortcut while off", model.shortcut(.notes) == nil)
        let settings = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
        settings.title = "BarBuddy Settings"; settings.isReleasedWhenClosed = false; settings.orderFrontRegardless()
        func snapSettings(_ name: String, scroll: CGFloat = 420) async {
            await settle(500)
            func scroller(_ v: NSView) -> NSScrollView? { v as? NSScrollView ?? v.subviews.lazy.compactMap(scroller).first }
            if let s = settings.contentView.flatMap(scroller) { s.contentView.scroll(to: NSPoint(x: 0, y: scroll)); s.reflectScrolledClipView(s.contentView) }
            await settle(400)
            if let image = capture(settings) { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png")) }
        }
        await snapSettings("n6-off")
        prefs.notesEnabled = true
        check("Control + Space once on", model.shortcut(.notes)?.isSameKeys(.controlSpace) == true)
        prefs.notesShortcut = prefs.barShortcut; model.claimShortcuts()
        check("warns if both shortcuts match", model.warnings[.notes] != nil)
        prefs.notesShortcut = .controlSpace; model.warnings = [:]
        await snapSettings("n7-on")
        model.page = .notes
        await settle(1200)
        print("       your sync light:", model.sync.report.map { "\($0.isGood ? "green" : "amber"), \($0.title), \($0.detail)" } ?? "none")
        await snapSettings("n10-notes-page", scroll: 0)
        prefs.notesEnabled = false
        for key in ["notesEnabled", "notesShortcut"] { UserDefaults.standard.removeObject(forKey: key) }
        settings.close()

        // Start at login, using a pretend folder so the real setting isn't touched
        let realFolder = LoginItem.folder
        LoginItem.folder = FileManager.default.temporaryDirectory.appendingPathComponent("BarBuddyLogin-\(UUID().uuidString)", isDirectory: true)
        try? LoginItem.set(true, app: URL(fileURLWithPath: "/Applications/BarBuddy.app"))
        check("start at login turns on", LoginItem.isOn && LoginItem.savedPath == "/Applications/BarBuddy.app")
        try? FileManager.default.copyItem(at: LoginItem.file, to: URL(fileURLWithPath: folder).appendingPathComponent("login.plist"))
        LoginItem.followMove(to: URL(filePath: "/tmp/build")); check("a copy that isn't the app leaves it alone", LoginItem.savedPath == "/Applications/BarBuddy.app")
        LoginItem.followMove(to: URL(filePath: "/Users/Shared/BarBuddy.app")); check("start at login follows a move", LoginItem.savedPath == "/Users/Shared/BarBuddy.app")
        let program = ((try? PropertyListSerialization.propertyList(from: Data(contentsOf: LoginItem.file), format: nil)) as? [String: Any])?["ProgramArguments"] as? [String]
        check("macOS will call the login item BarBuddy", program?.first?.hasSuffix("/BarBuddy") == true && !LoginItem.isOld)
        try? Data("<plist/>".utf8).write(to: LoginItem.folder.appending(path: "local.calebar.CaleBar.login.plist")); try? LoginItem.set(false); OldName.moveLogin(in: LoginItem.folder)
        check("the old login item is replaced", (try? FileManager.default.contentsOfDirectory(atPath: LoginItem.folder.path)) == ["local.barbuddy.BarBuddy.login.plist"])
        try? LoginItem.set(false); check("start at login turns off", !LoginItem.isOn)
        try? FileManager.default.removeItem(at: LoginItem.folder); LoginItem.folder = realFolder

        // Two shortcuts, each opening only its own window
        var barPresses = 0, notesPresses = 0
        let barKey = HotKey { barPresses += 1 }, notesKey = HotKey { notesPresses += 1 }
        notesKey.simulatePress(); check("notes shortcut opens only notes", barPresses == 0 && notesPresses == 1)
        barKey.simulatePress(); check("bar shortcut opens only the bar", barPresses == 1 && notesPresses == 1)
        check("Control + Space is free to use", notesKey.register(.controlSpace)); notesKey.register(nil)

        // Writing and autosave
        notes.newNote(nil)
        check("new note opens in Futura", text.currentFont.familyName == "Futura" && text.currentFont.pointSize == 15)
        text.setStyle(.heading); type("Trip to Wales\n")
        check("line after a heading is normal", text.currentStyle == .body)
        type("Pack the "); text.toggle(.boldFontMask); type("tent"); text.toggle(.boldFontMask); type(" and stove\n- Boots\nCoat\n\nAfterwards")
        check("dash starts a list, Return continues it, twice ends it", text.string == "Trip to Wales\nPack the tent and stove\n\t•\tBoots\n\t•\tCoat\nAfterwards")
        check("list has ended", text.currentList == nil)
        await settle()
        let saved = disk(notes.openURL)
        check("saves by itself", saved?.string == "Trip to Wales\nPack the tent and stove\nBoots\nCoat\nAfterwards")
        let bold = (saved!.string as NSString).range(of: "tent").location
        check("bold is kept in the file", (saved?.attribute(.font, at: bold, effectiveRange: nil) as? NSFont)?.fontName == "Futura-Bold")
        check("bold stops where it should", (saved?.attribute(.font, at: bold + 6, effectiveRange: nil) as? NSFont)?.fontName == "Futura-Medium")
        let boots = (saved!.string as NSString).range(of: "Boots").location
        check("bullets are kept in the file", (saved?.attribute(.paragraphStyle, at: boots, effectiveRange: nil) as? NSParagraphStyle)?.textLists.count == 1)

        // Lists must look the same after reopening
        let trip = notes.openURL!
        func reopen() { notes.save(); editor.clear(); editor.load(title: "New Note", try! Data(contentsOf: trip), editable: true) }
        let listed = text.string
        reopen(); check("bullets are still there after reopening", text.string == listed)
        text.setSelectedRange((text.string as NSString).range(of: "Coat")); text.setSelectedRange(NSRange(location: NSMaxRange(text.selectedRange()), length: 0))
        check("reopened list is still a list", text.currentList == .disc)
        text.toggleList(.decimal); type("\nHat"); await settle()
        let numbered = text.string
        check("numbers count up", numbered.contains("\t1.\tCoat\n\t2.\tHat"))
        reopen(); check("numbers are still there after reopening", text.string == numbered)
        await settle(300); snap("n5-lists")
        await settle(50)

        // Typed styles, and the faint column
        text.setSelectedRange(NSRange(location: (text.string as NSString).length, length: 0))
        let start = text.string
        type("\n")
        for (code, style) in [("/h1/", NoteStyle.heading), ("/h2/", .subheading), ("/b/", .body), ("<h>", .heading), ("<h2>", .subheading), ("<T>", .title), ("<b>", .body), ("/h/", .heading)] {
            type(code); check("\(code) sets \(style.name.lowercased())", text.string == start + "\n" && text.currentStyle == style)
        }
        type("Packing"); check("text after a code uses that style", text.currentStyle == .heading && NoteStyle(text.textStorage!.attribute(.font, at: (start as NSString).length + 1, effectiveRange: nil) as! NSFont) == .heading)
        type("\nand/b/or a <b> x"); check("codes in the middle of a line are left alone", text.string.hasSuffix("\nand/b/or a <b> x"))
        type("\n/h2/")
        let tags = text.styleTags(in: text.bounds)
        check("the column shows a style only when it changes", tags.map(\.0) == ["<h1>", "<b>", "<h1>", "<b>", "<h2>"])
        let coat = text.layoutManager!.lineFragmentRect(forGlyphAt: text.layoutManager!.glyphIndexForCharacter(at: (text.string as NSString).range(of: "Coat").location), effectiveRange: nil)
        let lower = text.styleTags(in: NSRect(x: 0, y: coat.midY + text.textContainerOrigin.y - 2, width: 34, height: 4)).map(\.0)
        check("scrolling doesn't bring back a repeated style \(lower)", lower.isEmpty)
        check("the column goes down the page in order", zip(tags, tags.dropFirst()).allSatisfy { $0.1 < $1.1 })
        /// Counts pixels in the column that differ from the background.
        func inkInColumn() -> Int {
            guard let image = capture(window) else { return -1 }
            let bitmap = NSBitmapImageRep(cgImage: image), scale = CGFloat(image.width) / window.frame.width
            let box = text.convert(NSRect(x: 2, y: 0, width: NoteTextView.gutter - 4, height: min(text.visibleRect.height, 260)), to: nil)
            var count = 0
            func gray(_ x: Int, _ y: Int) -> CGFloat { bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)?.brightnessComponent ?? 0 }
            let left = Int(box.minX * scale), top = Int((window.frame.height - box.maxY) * scale), base = gray(left, top)
            for x in left..<Int(box.maxX * scale) { for y in top..<Int((window.frame.height - box.minY) * scale) where abs(gray(x, y) - base) > 0.08 { count += 1 } }
            return count
        }
        await settle(300); snap("n11-column"); let shown = inkInColumn()
        text.showsStyles = false; await settle(300); snap("n12-no-column"); let hidden = inkInColumn(); text.showsStyles = true
        check("the column is really drawn, and really goes (\(shown), \(hidden))", shown > 200 && hidden == 0)
        text.setSelectedRange(NSRange(location: 0, length: 0)); type("\n"); text.setSelectedRange(NSRange(location: 0, length: 0))
        type("/h2/A"); check("a code works on a blank line higher up", NoteStyle(text.textStorage!.attribute(.font, at: 0, effectiveRange: nil) as! NSFont) == .subheading)
        text.insertText("", replacementRange: NSRange(location: 0, length: 2))
        text.insertText("", replacementRange: NSRange(location: (start as NSString).length, length: (text.string as NSString).length - (start as NSString).length))
        check("back to where it was", text.string == start)
        await settle()

        // Formatting a selection, and undoing it
        text.setSelectedRange(NSRange(location: 0, length: 4))
        for (name, on, act) in [("italic", { text.has(.italicFontMask) }, { text.toggle(.italicFontMask) }), ("underline", { text.hasLine(.underlineStyle) }, { text.toggleLine(.underlineStyle) }),
                                ("strikethrough", { text.hasLine(.strikethroughStyle) }, { text.toggleLine(.strikethroughStyle) })] as [(String, () -> Bool, () -> Void)] {
            act(); let first = on(); act(); check("\(name) turns on and off", first && !on())
        }
        text.setFamily("Georgia"); text.setSize(30)
        check("font and size change", text.currentFont.familyName == "Georgia" && text.currentFont.pointSize == 30)
        let before = text.string
        await settle(100)
        text.selectAll(nil); text.toggleList(.decimal)
        check("numbered list", text.string.hasPrefix("\t1.\tTrip") && text.string.contains("\t3.\tBoots"))
        await settle(100)
        text.toggleList(.decimal); check("list comes off cleanly", !text.string.contains("\t"))
        await settle(100)
        text.undoManager?.undo(); text.undoManager?.undo()
        check("undo brings it all back", text.string == before)

        // Naming, folders and dragging
        check("keeps its name while open", notes.openURL?.lastPathComponent == "New Note.rtf")
        notes.newNote(nil)
        check("untitled note is named after its first line", paths() == ["New Note.rtf", "Trip to Wales.rtf"])
        type("Milk, eggs"); editor.onRename("Shopping")
        check("title renames the file", notes.openURL?.lastPathComponent == "Shopping.rtf" && disk(notes.openURL)?.string == "Milk, eggs")
        // Deleting a title
        let namedNote = notes.openURL!
        notes.window?.makeFirstResponder(editor.titleField); editor.titleField.stringValue = ""; notes.window?.makeFirstResponder(text)
        check("an emptied title becomes New Note", editor.titleField.stringValue == "New Note" && paths() == ["New Note.rtf", "Trip to Wales.rtf"])
        print("      ", editor.titleField.stringValue, paths()); snap("n-cleared-title")
        let cleared = notes.openURL!; notes.openNote(root.appendingPathComponent("Trip to Wales.rtf")); notes.openNote(cleared)
        check("and isn't named after its first line", notes.openURL == cleared && editor.text.string == "Milk, eggs" && !FileManager.default.fileExists(atPath: namedNote.path))
        editor.onRename("Shopping"); check("it can be named again", notes.openURL?.lastPathComponent == "Shopping.rtf" && editor.titleField.stringValue == "Shopping")
        side.beginRename(notes.openURL!); (notes.window?.firstResponder as? NSTextView)?.string = ""; side.finishRename(); await settle(300)
        check("the list does the same", editor.titleField.stringValue.hasPrefix("New Note") && !FileManager.default.fileExists(atPath: namedNote.path)); editor.onRename("Shopping")
        notes.newFolder(in: root); notes.rename(root.appendingPathComponent("New Folder"), to: "Work")
        let work = root.appendingPathComponent("Work", isDirectory: true)
        notes.newFolder(in: work); notes.rename(work.appendingPathComponent("New Folder"), to: "Clients")
        let clients = work.appendingPathComponent("Clients", isDirectory: true)
        let shopping = root.appendingPathComponent("Shopping.rtf")
        check("a new folder shows the new note prompt", editor.prompt != nil && notes.openURL == nil)
        notes.openNote(shopping); text.setSelectedRange(NSRange(location: (text.string as NSString).length, length: 0))
        let dragged = side.node(at: shopping).flatMap { side.outlineView(side.outline, pasteboardWriterForItem: $0) } as? NSPasteboardItem
        check("a note can be picked up", dragged?.string(forType: NotesSidebar.dragType) == shopping.path)
        check("dropping it on a folder moves it", side.drop([shopping.path], on: side.node(at: clients)) && paths().contains("Work/Clients/Shopping.rtf"))
        check("the open note follows", notes.openURL?.path == clients.appendingPathComponent("Shopping.rtf").path)
        check("a folder can't go inside itself", side.dropFolder(work.path, on: side.node(at: clients)) == nil)
        type(", bread"); await settle()
        check("typing after a move saves to the new place", disk(clients.appendingPathComponent("Shopping.rtf"))?.string == "Milk, eggs, bread" && paths().count == 2)
        let menu = NSMenu(); side.fill(menu, for: side.node(at: clients.appendingPathComponent("Shopping.rtf")))
        check("right-click offers folders", menu.item(withTitle: "Add to Folder")?.submenu?.items.map(\.title).contains("Work") == true)
        check("right-click offers a new folder", menu.item(withTitle: "Add to Folder")?.submenu?.items.first?.title == "New Folder…")
        await settle(500); snap("n2-notes")

        // Search
        notes.search("BREAD"); check("search looks inside notes", side.nodes.map(\.title) == ["Shopping"])
        notes.search(""); check("clearing search shows everything", side.nodes.contains { $0.title == "Work" })

        // Naming a folder while iCloud changes the list
        notes.newFolder(in: root)
        func nameEditor() -> NSTextView? { window.firstResponder as? NSTextView }
        check("a new folder is ready to name", side.isRenaming && nameEditor()?.string == "New Folder")
        nameEditor()?.insertText("Rec", replacementRange: NSRange(location: NSNotFound, length: 0))
        try! FileManager.default.createDirectory(at: root.appendingPathComponent("From elsewhere"), withIntermediateDirectories: false)
        notes.refreshNow(); notes.refreshSoon(); await settle(700)
        check("a refresh doesn't interrupt typing", side.isRenaming && nameEditor()?.string == "Rec")
        nameEditor()?.insertText("ipes", replacementRange: NSRange(location: NSNotFound, length: 0))
        window.makeFirstResponder(nil); await settle(200)
        let folders = { notes.library.scan().allFolders.map(\.name).sorted() }
        check("the typed name is kept", folders() == ["Clients", "From elsewhere", "Recipes", "Work"] && side.node(at: root.appendingPathComponent("Recipes")) != nil)
        check("the list catches up afterwards", side.nodes.contains { $0.title == "From elsewhere" })
        notes.newFolder(in: root); nameEditor()?.insertText("One", replacementRange: NSRange(location: NSNotFound, length: 0))
        notes.newNoteFolder(nil); nameEditor()?.insertText("Two", replacementRange: NSRange(location: NSNotFound, length: 0))
        window.makeFirstResponder(nil); await settle(200)
        check("two new folders in a row keep both names", folders().contains("One") && folders().contains("Two") && !folders().contains { $0.hasPrefix("New Folder") })
        for name in ["One", "From elsewhere"] { _ = notes.delete([root.appendingPathComponent(name)]) }

        // Icons
        check("every icon exists", NoteIcons.all.allSatisfy { NSImage(systemSymbolName: $0.symbol, accessibilityDescription: nil) != nil })
        let listFile = clients.appendingPathComponent("Shopping.rtf")
        notes.setIcon("cart.fill", for: listFile); notes.setIcon("briefcase.fill", for: work); notes.setIcon("fork.knife", for: root.appendingPathComponent("Recipes"))
        check("icons show in the list", side.node(at: listFile)?.icon == "cart.fill" && side.node(at: work)?.icon == "briefcase.fill")
        notes.openNote(listFile); type("!"); notes.save()
        check("the icon check really typed", disk(listFile)?.string.contains("!") == true)
        check("typing keeps the icon, with no false clash", paths().count == 2 && (try? Data(contentsOf: listFile)).flatMap(NoteLibrary.icon(in:)) == "cart.fill")
        text.deleteBackward(nil); notes.save()
        let iconMenu = NSMenu(); side.fill(iconMenu, for: side.node(at: listFile))
        let grid = iconMenu.item(withTitle: "Choose Icon")?.submenu?.items.first?.view
        check("right-click offers icons", grid?.subviews.count == NoteIcons.all.count)
        if let grid {
            let holder = NSWindow(contentRect: grid.frame, styleMask: [.titled], backing: .buffered, defer: false)
            holder.isReleasedWhenClosed = false; holder.contentView = grid; holder.orderFrontRegardless(); await settle(300)
            if let image = capture(holder) { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("n8-icons.png")) }
            (grid.subviews[0] as? NSButton)?.performClick(nil); await settle(200); holder.close()
            check("clicking an icon sets it", side.node(at: listFile)?.icon == "star.fill")
            notes.setIcon("cart.fill", for: listFile)
        }
        await settle(300); snap("n9-list")

        // A new Mac: the same files, with nothing remembered
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("BarBuddyNewMac-\(UUID().uuidString)", isDirectory: true)
        try! FileManager.default.copyItem(at: root, to: copy)
        let other = NotesController(testRoot: copy); other.show(); await settle(400)
        func outline(_ nodes: [NoteNode]) -> [String] { nodes.flatMap { n in ["\(n.title)|\(n.icon ?? "-")"] + outline(n.children) } }
        check("a new Mac shows the same folders, notes and icons", outline(other.sidebar.nodes) == outline(side.nodes) && outline(side.nodes).contains("Shopping|cart.fill"))
        other.openNote(copy.appendingPathComponent("Work/Clients/Shopping.rtf"))
        check("a new Mac shows the same text", other.editor.text.string == text.string && !text.string.isEmpty)
        _ = other.shutDown(); try? FileManager.default.removeItem(at: copy)
        window.orderFrontRegardless()

        // Without iCloud Drive, using pretend folders
        do {
            let real = (CloudDrive.drive, CloudDrive.local, CloudDrive.isOn), base = FileManager.default.temporaryDirectory.appendingPathComponent("BarBuddyCloud-\(UUID().uuidString)", isDirectory: true)
            var isOn = true
            CloudDrive.drive = base.appendingPathComponent("drive", isDirectory: true); CloudDrive.local = base.appendingPathComponent("local", isDirectory: true); CloudDrive.isOn = { isOn }
            try! FileManager.default.createDirectory(at: CloudDrive.drive, withIntermediateDirectories: true)
            UserDefaults.standard.removeObject(forKey: "lastNote")
            let c = NotesController(); c.show()
            check("no folder is made before the first note", !FileManager.default.fileExists(atPath: CloudDrive.folder.path))
            c.newNote(nil)
            func add(_ s: String) { c.editor.text.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0)) }
            add("Written with iCloud"); c.editor.onRename("Diary")
            check("the first note makes the folder", FileManager.default.fileExists(atPath: CloudDrive.folder.appendingPathComponent("Diary.rtf").path))
            isOn = false; try! FileManager.default.removeItem(at: CloudDrive.drive)
            add(" and more")
            check("iCloud turned off mid-note: says so and keeps the text", !c.save() && c.editor.message?.contains("turned off") == true && c.editor.text.string == "Written with iCloud and more")
            check("the window won't close and lose it", { c.close(); return c.isOpen }())
            c.keepOnThisMac()
            let localNote = CloudDrive.local.appendingPathComponent("Diary.rtf")
            check("Keep on This Mac saves it here", prefs.notesOnThisMac && disk(localNote)?.string == "Written with iCloud and more" && c.openURL?.path == localNote.path)
            c.editor.text.setSelectedRange(NSRange(location: (c.editor.text.string as NSString).length, length: 0))
            add("!"); check("and carries on saving", c.save() && disk(localNote)?.string.hasSuffix("more!") == true)
            isOn = true; try! FileManager.default.createDirectory(at: CloudDrive.folder, withIntermediateDirectories: true)
            try! Data(contentsOf: localNote).write(to: CloudDrive.folder.appendingPathComponent("Diary.rtf"))
            check("moving to iCloud works", c.moveToCloud() == nil && !prefs.notesOnThisMac)
            check("and keeps both notes with the same name", disk(CloudDrive.folder.appendingPathComponent("Diary 2.rtf"))?.string.hasSuffix("more!") == true && disk(CloudDrive.folder.appendingPathComponent("Diary.rtf")) != nil)
            _ = c.shutDown(); try? FileManager.default.removeItem(at: base)
            (CloudDrive.drive, CloudDrive.local, CloudDrive.isOn) = real
            for key in ["notesOnThisMac", "lastNote"] { UserDefaults.standard.removeObject(forKey: key) }
        }

        // Selecting, in a folder tree of its own
        do {
            let base = FileManager.default.temporaryDirectory.appendingPathComponent("BarBuddySelect-\(UUID().uuidString)", isDirectory: true)
            let c = NotesController(testRoot: base); c.show()
            let bar = c.sidebar, list = bar.outline, l = c.library!
            let box = try! l.createFolder(named: "Box", in: base), bare = try! l.createFolder(named: "Bare", in: base)
            var made: [URL] = []
            for name in ["A", "B", "C", "D"] {
                let s = NSAttributedString(string: "text \(name)", attributes: [.font: NoteFonts.font("Futura", 15)])
                made.append(try! l.createNote(titled: name, in: name == "A" ? box : base, NoteLibrary.stamp(s.rtf(from: NSRange(location: 0, length: s.length))!, id: UUID())))
            }
            c.refreshNow()
            func row(_ url: URL) -> Int { list.row(forItem: bar.node(at: url)) }
            /// Selects rows the way a click does, telling the list about it.
            func click(_ urls: URL...) { list.selectRowIndexes(IndexSet(urls.map(row)), byExtendingSelection: false) }
            func picked() -> [String] { bar.selectedNodes.map(\.title).sorted() }
            func body() -> String { c.editor.text.string }
            list.expandItem(bar.node(at: box))

            click(made[0]); check("clicking a note opens it", body() == "text A")
            c.editor.text.insertText("x", replacementRange: NSRange(location: 0, length: 0))
            click(made[1]); check("clicking another note while one is unsaved stays on it", picked() == ["B"] && body() == "text B" && disk(made[0])?.string == "xtext A")
            click(made[0]); click(box); c.refreshNow(); c.refreshSoon(); await settle(700)
            check("a folder stays selected when the list refreshes", picked() == ["Box"] && body() == "xtext A")
            list.collapseItem(bar.node(at: box)); c.refreshNow()
            check("a closed folder stays closed", !list.isItemExpanded(bar.node(at: box)) && picked() == ["Box"])
            c.newNote(in: base); c.editor.text.insertText("Fresh", replacementRange: NSRange(location: 0, length: 0))
            click(made[2]); check("leaving a new unnamed note doesn't pull you back", picked() == ["C"] && body() == "text C" && bar.nodes.contains { $0.title == "Fresh" })

            click(bare); check("an empty folder offers a new note", c.editor.prompt == "This folder is empty" && c.openURL == nil && picked() == ["Bare"])
            await settle(300)
            if let image = capture(c.window!) { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("n13-empty-folder.png")) }
            c.editor.onNewNote(); check("and makes it in that folder", c.openURL?.deletingLastPathComponent().path == bare.path && c.editor.prompt == nil)
            _ = c.delete([c.openURL!])

            check("several can be selected", list.allowsMultipleSelection)
            click(made[1]); click(made[1], made[2], made[3]); c.refreshNow(); c.refreshSoon(); await settle(700)
            check("a group stays selected when the list refreshes", picked() == ["B", "C", "D"] && body() == "text B")
            if let image = capture(c.window!) { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("n14-group.png")) }
            let menu = NSMenu(); bar.fill(menu, forGroup: bar.selectedNodes)
            check("right-click offers to delete the group", menu.items.last?.title == "Delete 3 Notes")
            check("a group can be dragged into a folder", bar.drop([made[1].path, made[2].path], on: bar.node(at: box)) && l.scan().folders.first { $0.name == "Box" }?.notes.count == 3)
            list.expandItem(bar.node(at: box))
            click(box, box.appendingPathComponent("B.rtf"), made[3]); let mixed = NSMenu(); bar.fill(mixed, forGroup: bar.selectedNodes)
            check("a folder and a note inside it count once", mixed.items.last?.title == "Delete 2 Items")
            mixed.performActionForItem(at: mixed.numberOfItems - 1)
            check("deleting a group moves it all to Recently Deleted", l.scan().allNotes.map(\.title) == ["Fresh"] && Set(l.deletedNotes().map(\.title)).isSuperset(of: ["A", "B", "C", "D"]))
            let gone = bar.deletedPanel.nodes
            let back = NSMenu(); bar.fill(back, forGroup: gone)
            check("a deleted group can be put back", back.items.first?.title == "Put Back \(gone.count) Notes")
            back.performActionForItem(at: 0)
            check("and goes back where it was", l.deletedNotes().isEmpty && l.scan().folders.first { $0.name == "Box" }?.notes.count == 3)
            _ = c.shutDown(); try? FileManager.default.removeItem(at: base)
        }

        // Dock icon
        notes.show(); check("Dock icon while notes is open", NSApp.activationPolicy() == .regular)
        window.miniaturize(nil); await settle(900)
        check("Dock icon stays when minimised", window.isMiniaturized && notes.isOpen && NSApp.activationPolicy() == .regular)
        notes.toggle(); await settle(900)
        check("shortcut brings back a minimised window", window.isVisible && !window.isMiniaturized)
        notes.close(); check("Dock icon goes when closed", !notes.isOpen && NSApp.activationPolicy() == .accessory)
        notes.show(); window.performClose(nil); await settle(300)
        check("Dock icon goes with the red button", !notes.isOpen && NSApp.activationPolicy() == .accessory)
        notes.show(); notes.openNote(listFile)

        // Changes made by another device
        guard let here = notes.openURL, disk(here) != nil else { print("FAIL  no open note to continue with", paths()); exit(1) }
        let current = notes.openURL!
        let outside = NSMutableAttributedString(attributedString: disk(current)!)
        outside.append(NSAttributedString(string: " and jam"))
        let id = NoteLibrary.id(in: try! Data(contentsOf: current))!
        try! NoteLibrary.stamp(outside.rtf(from: NSRange(location: 0, length: outside.length))!, id: id).write(to: current)
        notes.refreshNow(); check("picks up a change from elsewhere", text.string.hasSuffix("and jam"))
        type("X"); try! NoteLibrary.stamp(outside.rtf(from: NSRange(location: 0, length: 4))!, id: id).write(to: current)
        notes.save()
        check("a clash keeps both versions", paths().count == 3 && disk(current)?.string == "Milk" && notes.openURL != current && editor.message?.contains("both versions") == true)

        check("folders stay open", side.outline.isItemExpanded(side.node(at: clients)))

        // Deleting and putting back
        let mine = notes.openURL!
        _ = notes.delete([mine])
        check("delete goes to Recently Deleted", !paths().contains(notes.relativePath(mine)) && side.deletedPanel.nodes.contains { $0.title == mine.deletingPathExtension().lastPathComponent } && side.nodes.allSatisfy { $0.kind != .deletedNote } && notes.openURL == nil)
        let bin = side.deletedPanel
        side.deletedButton.performClick(nil); await settle(120); snap("n3b-opening"); await settle(600)
        check("the button opens Recently Deleted over the list", side.isShowingDeleted && !bin.isHidden && side.search.isHidden && side.outline.enclosingScrollView!.isHidden && bin.frame.height > side.view.safeAreaRect.height - 20)
        check("and lists what was deleted", bin.list.numberOfRows == bin.nodes.count && bin.nodes.count > 0)
        bin.list.selectRowIndexes([0], byExtendingSelection: false)
        check("deleted notes are read-only", notes.openURL == bin.nodes[0].url && !text.isEditable)
        await settle(300); snap("n3-deleted")
        bin.close.performClick(nil); await settle(500)
        check("the x closes it", !side.isShowingDeleted && bin.isHidden && !side.search.isHidden && side.search.alphaValue == 1 && notes.openURL == nil)
        side.showDeleted(true); side.showDeleted(false); side.showDeleted(true); await settle(600)
        check("quick clicks leave it as asked", !bin.isHidden && bin.alphaValue == 1 && side.search.isHidden)
        bin.list.cancelOperation(nil); await settle(500); check("Escape closes it", !side.isShowingDeleted && bin.isHidden)
        side.showDeleted(true); await settle(500)
        notes.restore([bin.nodes[0].url]); await settle(500)
        check("putting a note back closes it and shows the note", !side.isShowingDeleted && notes.openURL.map { !$0.path.hasPrefix(notes.deletedRoot.path) } == true)
        side.showDeleted(true); await settle(500); snap("n3c-empty"); side.showDeleted(false); await settle(500)
        _ = side.drop(ontoDeleted: [mine.path]); check("dropping on the button deletes", !paths().contains(notes.relativePath(mine)) && bin.nodes.count == 1)
        notes.restore([bin.nodes[0].url])

        // Shortcuts and style codes
        func items() -> [NSToolbarItem] { window.toolbar?.items ?? [] }
        let pick = items().first { $0.itemIdentifier.rawValue == "style" }?.view as? NSPopUpButton
        check("the style menu shows what to type", pick?.itemArray.map { $0.badge?.stringValue ?? "-" } == ["<t>", "<h1>", "<h2>", "<b>"])
        func hints(_ id: String) -> [String] { (items().first { $0.itemIdentifier.rawValue == id }?.view as? NSSegmentedControl).map { c in (0..<c.segmentCount).map { c.toolTip(forSegment: $0) ?? "-" } } ?? [] }
        check("buttons show their shortcuts", hints("looks") + hints("lists") == ["Bold  ⌘B", "Italic  ⌘I", "Underline  ⌘U", "Strikethrough  ⇧⌘X", "Bullet points  ⇧⌘7", "Numbered list  ⇧⌘9"])
        // Every shortcut a button shows has to be a real one.
        let real = Set((NSApp.mainMenu?.items ?? []).flatMap { $0.submenu?.items ?? [] }.filter { !$0.keyEquivalent.isEmpty }.map { item -> String in
            let key = item.keyEquivalent, shift = key != key.lowercased() || item.keyEquivalentModifierMask.contains(.shift)
            return (shift ? "⇧" : "") + "⌘" + key.uppercased()
        })
        let promised = (hints("looks") + hints("lists") + items().compactMap(\.toolTip)).compactMap { $0.components(separatedBy: "  ").dropFirst().first }
        check("and every one works", promised.count == 8 && promised.allSatisfy(real.contains))
        // Command-N, wherever the cursor is in the window
        let newItem = NSApp.mainMenu?.items.compactMap(\.submenu).flatMap(\.items).first { $0.keyEquivalent == "n" && $0.keyEquivalentModifierMask == .command }
        let commandN = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "n", charactersIgnoringModifiers: "n", isARepeat: false, keyCode: 45)!
        var reaches = newItem?.action == #selector(NotesController.newNote(_:)) && newItem?.target == nil && window.delegate === notes
        for view in [text, editor.titleField, side.search] as [NSView] {
            window.makeFirstResponder(view); var r = window.firstResponder
            while let at = r, at !== window { if at.responds(to: #selector(NotesController.newNote(_:))) { reaches = false }; r = at.nextResponder }
            if window.performKeyEquivalent(with: commandN) { reaches = false }
        }
        check("Command-N reaches the notes from anywhere in them", reaches); window.makeFirstResponder(text)
        text.setSelectedRange(NSRange(location: 0, length: 2))
        notes.noteStrikethrough(nil); check("strikethrough by shortcut", text.hasLine(.strikethroughStyle)); notes.noteStrikethrough(nil)
        notes.noteBullets(nil); check("bullets by shortcut", text.currentList == .disc)
        notes.noteNumbers(nil); check("numbers by shortcut", text.currentList == .decimal); notes.noteNumbers(nil)
        let switchItem = items().first { $0.itemIdentifier.rawValue == "column" }?.view as? NSSegmentedControl
        let columnWas = prefs.notesShowsStyles, columnSaved = UserDefaults.standard.object(forKey: "notesShowsStyles")
        prefs.notesShowsStyles = true; await settle(200)
        check("the column button follows Settings", switchItem?.isSelected(forSegment: 0) == true && text.showsStyles)
        switchItem?.setSelected(false, forSegment: 0); _ = switchItem?.sendAction(switchItem?.action, to: switchItem?.target); await settle(200)
        check("the column button changes Settings", !prefs.notesShowsStyles && !text.showsStyles)
        prefs.notesShowsStyles = true; await settle(200); snap("n15-column-on")
        prefs.notesShowsStyles = columnWas; await settle(200)
        if columnSaved == nil { UserDefaults.standard.removeObject(forKey: "notesShowsStyles") }
        if let pick, let found = pick.menu {
            nonisolated(unsafe) let menu = found
            let timer = Timer(timeInterval: 0.5, repeats: false) { _ in MainActor.assumeIsolated {
                for w in NSApp.windows where w.isVisible && w !== window {
                    print("       menu picture from", w.className, w.frame.size)
                    if let image = capture(w) { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("n11-styles-\(Int(w.frame.width)).png")) }
                }
                menu.cancelTracking()
            } }
            RunLoop.main.add(timer, forMode: .common)
            menu.popUp(positioning: nil, at: .zero, in: pick)
        }
        check("put back where it was", paths().contains(notes.relativePath(mine)) && text.isEditable)

        // Closing straight after typing
        type(" last words"); notes.close()
        check("closing saves at once", disk(mine)?.string.contains("last words") == true && !window.isVisible)
        notes.show(); check("reopens on the same note", notes.openURL?.path == mine.path)
        window.appearance = NSAppearance(named: .aqua); await settle(500); snap("n4-light")
        check("turning notes off saves and closes", notes.shutDown() && !window.isVisible && paths_after(root) == 3)
        print(failures == 0 ? "All notes checks passed" : "\(failures) notes checks failed")
        try? FileManager.default.removeItem(at: root)
        exit(failures == 0 ? 0 : 1)
    }

    private static func paths_after(_ root: URL) -> Int { NoteLibrary(root: root).scan().allNotes.count }
}
#endif
