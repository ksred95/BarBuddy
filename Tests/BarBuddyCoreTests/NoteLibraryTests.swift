import AppKit
import Foundation
import Testing
@testable import BarBuddyCore

/// Each test gets its own temporary folder, never the real notes.
private final class Box {
    let library: NoteLibrary
    let root: URL
    init(now: @escaping @Sendable () -> Date = { Date() }) throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("BarBuddyTests-\(UUID().uuidString)", isDirectory: true)
        library = NoteLibrary(root: root, now: now)
        try library.prepare()
    }
    deinit { try? FileManager.default.removeItem(at: root) }
    func path(_ url: URL) -> String { library.relativePath(url) }
    var tree: [String] { library.scan().allNotes.map { path($0.url) }.sorted() }
}

private func rtf(_ text: String) -> Data {
    let s = NSAttributedString(string: text, attributes: [.font: NSFont(name: "Futura-Medium", size: 15)!])
    return s.rtf(from: NSRange(location: 0, length: s.length))!
}
private func text(_ data: Data) -> String? { NSAttributedString(rtf: data, documentAttributes: nil)?.string }

@Test func hiddenIDSurvivesAndStaysHidden() {
    let id = UUID(), other = UUID()
    let data = NoteLibrary.stamp(rtf("Hello £5 – café 🎂"), id: id)
    #expect(NoteLibrary.id(in: data) == id)
    #expect(text(data) == "Hello £5 – café 🎂")
    let again = NoteLibrary.stamp(data, id: other)
    #expect(NoteLibrary.id(in: again) == other)
    #expect(again.count == data.count)
}

@Test func sameNamesNeverOverwrite() throws {
    let b = try Box(), l = b.library
    let one = try l.createNote(titled: "Ideas", in: l.root, rtf("one"))
    let two = try l.createNote(titled: "ideas", in: l.root, rtf("two"))
    let work = try l.createFolder(named: "Work", in: l.root)
    let three = try l.createNote(titled: "Ideas", in: work, rtf("three"))
    let moved = try l.move(three, into: l.root)
    let renamed = try l.rename(two, to: "Ideas")
    #expect(try text(l.read(one)) == "one")
    #expect(try text(l.read(moved)) == "three")
    #expect(try text(l.read(renamed)) == "two")
    #expect(b.tree.count == 3)
}

@Test func namesAreMadeSafe() throws {
    let b = try Box(), l = b.library
    #expect(b.path(try l.createNote(titled: "../a/b: c\nd", in: l.root, rtf(""))) == "-a-b- c d.rtf")
    #expect(b.path(try l.createNote(titled: "  ", in: l.root, rtf(""))) == "New Note.rtf")
    #expect(b.path(try l.createFolder(named: "Recently Deleted", in: l.root)) == "Recently Deleted 2")
    let long = try l.createNote(titled: String(repeating: "é", count: 400), in: l.root, rtf("long"))
    #expect(try text(l.read(long)) == "long")
    let caps = try l.rename(try l.createNote(titled: "todo", in: l.root, rtf("x")), to: "TODO")
    #expect(caps.lastPathComponent == "TODO.rtf" && b.tree.contains("TODO.rtf"))
}

@Test func foldersNestAndMoveWhole() throws {
    let b = try Box(), l = b.library
    let work = try l.createFolder(named: "Work", in: l.root), clients = try l.createFolder(named: "Clients", in: work)
    let smith = try l.createFolder(named: "Smith", in: clients)
    _ = try l.createNote(titled: "Plan", in: smith, rtf("plan"))
    #expect(throws: NoteError.intoItself) { try l.move(work, into: smith) }
    #expect(throws: NoteError.intoItself) { try l.move(work, into: work) }
    _ = try l.move(clients, into: l.root)
    #expect(b.tree == ["Clients/Smith/Plan.rtf"])
    #expect(l.scan().allFolders.map(\.name).sorted() == ["Clients", "Smith", "Work"])
}

/// Renaming must move the same file, not make a copy, or iCloud would see a
/// deletion and a new note.
@Test func renameKeepsTheSameFile() throws {
    let b = try Box(), l = b.library
    let note = try l.createNote(titled: "A", in: l.root, rtf("a"))
    let before = try FileManager.default.attributesOfItem(atPath: note.path)[.systemFileNumber] as? Int
    let after = try l.move(try l.rename(note, to: "B"), into: try l.createFolder(named: "F", in: l.root))
    #expect(try FileManager.default.attributesOfItem(atPath: after.path)[.systemFileNumber] as? Int == before)
}

@Test func savesFollowANoteMovedElsewhere() throws {
    let b = try Box(), l = b.library, id = UUID()
    let first = NoteLibrary.stamp(rtf("v1"), id: id)
    let note = try l.createNote(titled: "A", in: l.root, first)
    let folder = try l.createFolder(named: "F", in: l.root)
    try FileManager.default.moveItem(at: note, to: folder.appendingPathComponent("Renamed.rtf"))
    let saved = try l.save(rtf("v2"), id: id, to: note, expecting: first)
    #expect(b.path(saved.url) == "F/Renamed.rtf" && !saved.keptBoth)
    #expect(b.tree == ["F/Renamed.rtf"])
    #expect(try text(l.read(saved.url)) == "v2")
}

@Test func editsInTwoPlacesAreBothKept() throws {
    let b = try Box(), l = b.library, id = UUID()
    let first = NoteLibrary.stamp(rtf("v1"), id: id)
    let note = try l.createNote(titled: "A", in: l.root, first)
    try NoteLibrary.stamp(rtf("from elsewhere"), id: id).write(to: note)
    let saved = try l.save(rtf("from here"), id: id, to: note, expecting: first)
    #expect(saved.keptBoth && saved.url != note)
    #expect(try text(l.read(note)) == "from elsewhere")
    #expect(try text(l.read(saved.url)) == "from here")
    #expect(NoteLibrary.id(in: saved.data) != id)
}

@Test func editingANoteDeletedElsewhereKeepsTheEdit() throws {
    let b = try Box(), l = b.library, id = UUID()
    let first = NoteLibrary.stamp(rtf("v1"), id: id)
    let note = try l.createNote(titled: "A", in: try l.createFolder(named: "F", in: l.root), first)
    try FileManager.default.removeItem(at: note.deletingLastPathComponent())
    let saved = try l.save(rtf("v2"), id: id, to: note, expecting: first)
    #expect(try text(l.read(saved.url)) == "v2" && b.tree == ["F/A.rtf"])
}

@Test func deletedNotesGoBackWhereTheyWere() throws {
    let b = try Box(), l = b.library
    let folder = try l.createFolder(named: "Clients", in: try l.createFolder(named: "Work", in: l.root))
    _ = try l.createNote(titled: "Plan", in: folder, rtf("plan"))
    let work = l.root.appendingPathComponent("Work", isDirectory: true)
    _ = try l.delete(work)
    #expect(b.tree.isEmpty && l.deletedNotes().map(\.title) == ["Plan"])
    #expect(l.daysLeft(l.deletedNotes()[0].url) == 30)
    _ = try l.restore(l.deletedNotes()[0].url)
    #expect(b.tree == ["Work/Clients/Plan.rtf"] && l.deletedNotes().isEmpty)
    #expect(try FileManager.default.contentsOfDirectory(atPath: l.deletedRoot.path).isEmpty)
}

@Test func onlyOldDeletedNotesAreCleared() throws {
    let day = Date(timeIntervalSince1970: 1_800_000_000)
    let b = try Box(now: { day }), l = b.library
    let keep = try l.createNote(titled: "Keep", in: l.root, rtf("keep"))
    #expect(throws: NoteError.notANote) { try l.deleteForever(keep) }
    _ = try l.delete(try l.createNote(titled: "Gone", in: l.root, rtf("gone")))
    let extra = l.deletedRoot.appendingPathComponent("My own folder", isDirectory: true)
    try FileManager.default.createDirectory(at: extra, withIntermediateDirectories: true)
    NoteLibrary(root: b.root, now: { day.addingTimeInterval(29 * 86400) }).clearExpired()
    #expect(l.deletedNotes().count == 1)
    NoteLibrary(root: b.root, now: { day.addingTimeInterval(32 * 86400) }).clearExpired()
    #expect(l.deletedNotes().isEmpty && b.tree == ["Keep.rtf"])
    #expect(FileManager.default.fileExists(atPath: extra.path))
}

@Test func iconsFollowNotesAndFolders() throws {
    let b = try Box(), l = b.library, id = UUID()
    let work = try l.createFolder(named: "Work", in: l.root), home = try l.createFolder(named: "Home", in: l.root)
    let first = NoteLibrary.stamp(rtf("v1"), id: id)
    let note = try l.createNote(titled: "Plan", in: work, first)
    let old = Date(timeIntervalSince1970: 1_700_000_000)
    try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: note.path)
    try l.setIcon("star.fill", for: work)
    let marked = try #require(try l.setIcon("airplane", for: note))
    #expect(l.scan().allNotes[0].icon == "airplane" && l.scan().allNotes[0].modified == old)
    #expect(NoteLibrary.id(in: marked) == id && text(marked) == "v1")
    let moved = try l.rename(try l.move(work, into: home), to: "Office")
    #expect(l.scan().allFolders.first { $0.name == "Office" }?.icon == "star.fill" && l.scan().allNotes[0].icon == "airplane")
    let saved = try l.save(rtf("v2"), id: id, to: moved.appendingPathComponent("Plan.rtf"), expecting: marked)
    #expect(NoteLibrary.icon(in: saved.data) == "airplane" && !saved.keptBoth)
    _ = try l.delete(moved)
    _ = try l.restore(l.deletedNotes()[0].url)
    #expect(b.tree == ["Home/Office/Plan.rtf"] && l.scan().allNotes[0].icon == "airplane")
    #expect(l.scan().allFolders.first { $0.name == "Office" }?.icon == "star.fill")
    #expect(try FileManager.default.contentsOfDirectory(atPath: l.deletedRoot.path).isEmpty)
    let office = home.appendingPathComponent("Office", isDirectory: true)
    try l.setIcon(nil, for: office); try l.setIcon(nil, for: office.appendingPathComponent("Plan.rtf"))
    #expect(l.scan().allNotes[0].icon == nil && l.scan().allFolders.allSatisfy { $0.icon == nil })
}

@Test func iconChangedElsewhereIsNotAClash() throws {
    let b = try Box(), l = b.library, id = UUID()
    let first = NoteLibrary.stamp(rtf("v1"), id: id)
    let note = try l.createNote(titled: "A", in: l.root, first)
    try l.setIcon("leaf.fill", for: note)
    let saved = try l.save(rtf("v2"), id: id, to: note, expecting: first)
    #expect(!saved.keptBoth && b.tree == ["A.rtf"] && NoteLibrary.icon(in: saved.data) == "leaf.fill")
    #expect(try text(l.read(note)) == "v2")
}

@Test func movingToICloudKeepsEverything() throws {
    let a = try Box(), b = try Box(), from = a.library, to = b.library
    for l in [from, to] {
        let work = try l.createFolder(named: "Work", in: l.root)
        _ = try l.createNote(titled: "Plan", in: work, rtf(l === from ? "mac" : "cloud"))
    }
    try from.setIcon("star.fill", for: from.root.appendingPathComponent("Work", isDirectory: true))
    _ = try from.createNote(titled: "Only here", in: try from.createFolder(named: "Home", in: from.root), rtf("x"))
    _ = try from.delete(try from.createNote(titled: "Old", in: from.root, rtf("old")))
    try to.adopt(from)
    #expect(b.tree == ["Home/Only here.rtf", "Work/Plan 2.rtf", "Work/Plan.rtf"] && a.tree.isEmpty)
    #expect(try text(to.read(b.root.appendingPathComponent("Work/Plan.rtf"))) == "cloud" && text(to.read(b.root.appendingPathComponent("Work/Plan 2.rtf"))) == "mac")
    #expect(to.scan().folders.first { $0.name == "Work" }?.icon == "star.fill" && to.deletedNotes().map(\.title) == ["Old"])
}
