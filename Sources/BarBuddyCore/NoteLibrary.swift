import Foundation

public struct NoteItem: Equatable, Hashable, Sendable {
    public var url: URL
    public var modified: Date
    public var icon: String?
    public var title: String { url.deletingPathExtension().lastPathComponent }
}

public struct NoteFolder: Equatable, Sendable {
    public var url: URL
    public var folders: [NoteFolder]
    public var notes: [NoteItem]
    public var icon: String?
    public var name: String { url.lastPathComponent }

    /// Every note in this folder and the folders inside it.
    public var allNotes: [NoteItem] { notes + folders.flatMap(\.allNotes) }
    public var allFolders: [NoteFolder] { folders.flatMap { [$0] + $0.allFolders } }
}

public enum NoteError: LocalizedError, Equatable {
    case intoItself, notFound, notANote
    public var errorDescription: String? {
        switch self {
        case .intoItself: "A folder can't be moved into itself."
        case .notFound: "That's no longer there. It may have been moved on another device."
        case .notANote: "That can't be deleted from here."
        }
    }
}

/// Notes as ordinary files and folders. Every change goes through Apple's file
/// coordination, so iCloud sees a rename as a rename, and nothing here ever
/// writes over a different note.
public final class NoteLibrary: @unchecked Sendable {
    public static let deletedName = "Recently Deleted"
    public static let keepsDeletedDays = 30

    public let root: URL
    /// Set to BarBuddy's own watcher, so it isn't told about its own changes.
    public weak var presenter: (any NSFilePresenter)?
    private let now: @Sendable () -> Date
    private let files = FileManager.default
    /// Two looks at once could each save the same clash.
    private let rescuing = NSLock()

    public init(root: URL, now: @escaping @Sendable () -> Date = { Date() }) {
        self.root = root.standardizedFileURL
        self.now = now
    }

    public var deletedRoot: URL { root.appendingPathComponent(Self.deletedName, isDirectory: true) }

    public func prepare() throws { try files.createDirectory(at: root, withIntermediateDirectories: true) }

    // MARK: Looking

    public func scan() -> NoteFolder { folder(root) }

    private func folder(_ url: URL) -> NoteFolder {
        var folders: [NoteFolder] = [], notes: [NoteItem] = []
        for name in (try? files.contentsOfDirectory(atPath: url.path)) ?? [] where !name.hasPrefix(".") {
            let item = url.appendingPathComponent(name)
            if item.path == deletedRoot.path { continue }
            let info = try? item.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .contentModificationDateKey])
            if info?.isSymbolicLink == true { continue }
            if info?.isDirectory == true {
                if info?.isPackage != true { folders.append(folder(url.appendingPathComponent(name, isDirectory: true))) }
            } else if item.pathExtension.lowercased() == "rtf" {
                notes.append(NoteItem(url: item, modified: info?.contentModificationDate ?? .distantPast, icon: head(item).flatMap(Self.icon(in:))))
            }
        }
        return NoteFolder(url: url, folders: folders.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending },
                          notes: notes.sorted { ($0.modified, $1.title) > ($1.modified, $0.title) },
                          icon: url.path == root.path ? nil : folderIcon(url))
    }

    /// The start of a file, without waiting if iCloud hasn't downloaded it yet.
    private func head(_ url: URL) -> Data? {
        guard Self.isDownloaded(url), let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        return try? file.read(upToCount: 4096)
    }

    public static func isDownloaded(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus) != .notDownloaded
    }

    public func deletedNotes() -> [NoteItem] {
        folder(deletedRoot).allNotes.filter { dayDeleted($0.url) != nil }.sorted { ($0.url.path) > ($1.url.path) }
    }

    /// The path inside the library, such as "Work/Clients".
    public func relativePath(_ url: URL) -> String {
        guard url.path.hasPrefix(root.path + "/") else { return "" }
        return String(url.path.dropFirst(root.path.count + 1))
    }

    public func read(_ url: URL) throws -> Data {
        var result: Result<Data, Error> = .failure(NoteError.notFound), problem: NSError?
        NSFileCoordinator(filePresenter: presenter).coordinate(readingItemAt: url, options: .withoutChanges, error: &problem) { at in
            result = Result { try Data(contentsOf: at) }
        }
        if let problem { throw problem }
        return try result.get()
    }

    // MARK: Hidden IDs

    /// Stored inside the note as a group other apps are told to skip.
    public static func id(in data: Data) -> UUID? {
        let head = String(decoding: data.prefix(4096), as: UTF8.self)
        return head.firstMatch(of: #/\{\\\*\\barbuddyid ([0-9A-F-]{36})\}/#).flatMap { UUID(uuidString: String($0.1)) }
    }

    public static func stamp(_ data: Data, id: UUID) -> Data {
        var data = data
        let mark = Data("{\\*\\barbuddyid \(id.uuidString)}".utf8)
        if let old = Self.id(in: data), let range = data.range(of: Data("{\\*\\barbuddyid \(old.uuidString)}".utf8)) {
            data.replaceSubrange(range, with: mark)
        } else if let fonts = data.range(of: Data("{\\fonttbl".utf8)) { data.insert(contentsOf: mark, at: fonts.lowerBound) }
        else if let start = data.range(of: Data("{\\rtf1".utf8)) { data.insert(contentsOf: mark, at: start.upperBound) }
        return data
    }

    // MARK: Icons
    // A note's icon is kept inside the note, and a folder's in a small hidden
    // file inside the folder, so both follow every move and sync with iCloud.

    static let folderIconName = ".barbuddy-icon"

    private static func iconMark(in data: Data) -> (Range<Data.Index>, String)? {
        guard let start = data.prefix(4096).range(of: Data("{\\*\\barbuddyicon ".utf8)),
              let end = data[start.upperBound...].prefix(80).firstIndex(of: UInt8(ascii: "}")) else { return nil }
        return cleanIcon(String(decoding: data[start.upperBound..<end], as: UTF8.self)).map { (start.lowerBound..<(end + 1), $0) }
    }

    private static func cleanIcon(_ s: String) -> String? {
        let s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.wholeMatch(of: #/[a-z0-9.]{1,60}/#) == nil ? nil : s
    }

    public static func icon(in data: Data) -> String? { iconMark(in: data)?.1 }

    public static func stamp(_ data: Data, icon: String?) -> Data {
        var data = data
        if let (range, _) = iconMark(in: data) { data.removeSubrange(range) }
        if let icon = icon.flatMap(cleanIcon), let id = Self.id(in: data), let mark = data.range(of: Data("{\\*\\barbuddyid \(id.uuidString)}".utf8)) {
            data.insert(contentsOf: Data("{\\*\\barbuddyicon \(icon)}".utf8), at: mark.upperBound)
        }
        return data
    }

    private func folderIcon(_ folder: URL) -> String? {
        let file = folder.appendingPathComponent(Self.folderIconName)
        guard files.fileExists(atPath: file.path) else { return nil }
        guard let data = head(file) else { try? files.startDownloadingUbiquitousItem(at: file); return nil }
        return Self.cleanIcon(String(decoding: data, as: UTF8.self))
    }

    /// Sets an icon, or goes back to the usual one with nil. Returns a note's new contents.
    @discardableResult
    public func setIcon(_ icon: String?, for url: URL) throws -> Data? {
        guard files.fileExists(atPath: url.path) else { throw NoteError.notFound }
        if isDirectory(url) {
            let file = url.appendingPathComponent(Self.folderIconName)
            if let icon { try coordinateWrite(file) { try Data(icon.utf8).write(to: $0, options: .atomic) } }
            else if files.fileExists(atPath: file.path) { try coordinateWrite(file, .forDeleting) { try files.removeItem(at: $0) } }
            return nil
        }
        var result: Data?
        try coordinateWrite(url) { at in
            let old = try Data(contentsOf: at), date = try files.attributesOfItem(atPath: at.path)[.modificationDate]
            let new = Self.stamp(Self.id(in: old) == nil ? Self.stamp(old, id: UUID()) : old, icon: icon)
            if new != old {
                try new.write(to: at, options: .atomic)
                // Changing an icon shouldn't move the note to the top of the list.
                if let date { try? files.setAttributes([.modificationDate: date], ofItemAtPath: at.path) }
            }
            result = new
        }
        return result
    }

    /// Finds a note that was moved or renamed elsewhere.
    public func locate(_ id: UUID) -> URL? {
        scan().allNotes.first { head($0.url).flatMap(Self.id(in:)) == id }?.url
    }

    // MARK: Names

    /// Turns any text into a safe file name.
    public static func cleanName(_ name: String, fallback: String) -> String {
        var s = name.components(separatedBy: .newlines).joined(separator: " ")
        s = s.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-").filter { $0 != "\0" }
        s = s.trimmingCharacters(in: .whitespaces)
        while s.hasPrefix(".") { s.removeFirst() }
        while s.utf8.count > 180 { s.removeLast() }
        s = s.trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? fallback : s
    }

    /// A free name in `folder`, adding 2, 3 and so on if needed. `current` is the
    /// item being renamed, which may keep its own name.
    private func free(_ name: String, _ ext: String?, in folder: URL, except current: URL? = nil) -> URL {
        var n = 1
        while true {
            let full = (n == 1 ? name : "\(name) \(n)") + (ext.map { "." + $0 } ?? "")
            let url = folder.appendingPathComponent(full, isDirectory: ext == nil)
            let taken = files.fileExists(atPath: url.path) || (folder.path == root.path && full.caseInsensitiveCompare(Self.deletedName) == .orderedSame)
            if !taken || (current != nil && url.path.caseInsensitiveCompare(current!.path) == .orderedSame) { return url }
            n += 1
        }
    }

    // MARK: Changing

    public func createNote(titled title: String = "New Note", in folder: URL, _ data: Data) throws -> URL {
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = free(Self.cleanName(title, fallback: "New Note"), "rtf", in: folder)
        try coordinateWrite(url) { try data.write(to: $0, options: .withoutOverwriting) }
        return url
    }

    public func createFolder(named name: String = "New Folder", in folder: URL) throws -> URL {
        let url = free(Self.cleanName(name, fallback: "New Folder"), nil, in: folder)
        try coordinateWrite(url) { try files.createDirectory(at: $0, withIntermediateDirectories: true) }
        return url
    }

    public func rename(_ url: URL, to name: String) throws -> URL {
        let isFolder = isDirectory(url)
        let clean = Self.cleanName(name, fallback: isFolder ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent)
        return try transfer(url, to: free(clean, isFolder ? nil : url.pathExtension, in: url.deletingLastPathComponent(), except: url))
    }

    public func move(_ url: URL, into folder: URL) throws -> URL {
        if url.deletingLastPathComponent().path == folder.path { return url }
        let isFolder = isDirectory(url)
        if isFolder, (folder.path + "/").hasPrefix(url.path + "/") { throw NoteError.intoItself }
        let name = isFolder ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent
        return try transfer(url, to: free(name, isFolder ? nil : url.pathExtension, in: folder))
    }

    private func isDirectory(_ url: URL) -> Bool {
        var folder: ObjCBool = false
        return files.fileExists(atPath: url.path, isDirectory: &folder) && folder.boolValue
    }

    /// Moves the original file itself. It never copies, and fails rather than
    /// replacing something already there.
    private func transfer(_ from: URL, to: URL) throws -> URL {
        if from.path == to.path { return from }
        guard files.fileExists(atPath: from.path) else { throw NoteError.notFound }
        var failure: Error?, problem: NSError?
        let coordinator = NSFileCoordinator(filePresenter: presenter)
        coordinator.coordinate(writingItemAt: from, options: .forMoving, writingItemAt: to, options: [], error: &problem) { a, b in
            do {
                coordinator.item(at: a, willMoveTo: b)
                if from.path.caseInsensitiveCompare(to.path) == .orderedSame {
                    // Only the capitals changed, which moveItem can refuse.
                    if Darwin.rename(a.path, b.path) != 0 { throw CocoaError(.fileWriteUnknown) }
                } else { try files.moveItem(at: a, to: b) }
                coordinator.item(at: a, didMoveTo: b)
            } catch { failure = error }
        }
        if let error = problem ?? failure { throw error }
        return to
    }

    /// Moves everything from another notes folder into this one. Folders with the
    /// same name are joined, and notes with the same name are both kept. If it
    /// stops part-way, every note is still in one place or the other.
    public func adopt(_ other: NoteLibrary) throws {
        try prepare()
        func merge(_ from: URL, _ to: URL) throws {
            for name in try files.contentsOfDirectory(atPath: from.path) where name != ".DS_Store" {
                let item = from.appendingPathComponent(name), target = to.appendingPathComponent(name)
                if isDirectory(item), isDirectory(target) { try merge(item, target); rmdir(item.path) }
                else if !files.fileExists(atPath: target.path) { _ = try transfer(item, to: target) }
                else if !name.hasPrefix(".") {
                    let ext = item.pathExtension
                    _ = try transfer(item, to: free(item.deletingPathExtension().lastPathComponent, ext.isEmpty ? nil : ext, in: to))
                }
            }
        }
        if files.fileExists(atPath: other.root.path) { try merge(other.root, root) }
    }

    private func coordinateWrite(_ url: URL, _ options: NSFileCoordinator.WritingOptions = [], _ body: (URL) throws -> Void) throws {
        var failure: Error?, problem: NSError?
        NSFileCoordinator(filePresenter: presenter).coordinate(writingItemAt: url, options: options, error: &problem) { at in
            do { try body(at) } catch { failure = error }
        }
        if let error = problem ?? failure { throw error }
    }

    // MARK: Saving

    public struct Saved: Equatable {
        public var url: URL
        public var data: Data
        /// True if the note had changed elsewhere, so this version went into a new note.
        public var keptBoth: Bool
    }

    /// Saves a note. `expecting` is what the file held when last read or saved;
    /// if it holds something else now, both versions are kept.
    public func save(_ data: Data, id: UUID, to url: URL, expecting: Data?) throws -> Saved {
        var data = Self.stamp(Self.stamp(data, id: id), icon: expecting.flatMap(Self.icon(in:)))
        var url = url
        if !files.fileExists(atPath: url.path) {
            if let moved = locate(id) { url = moved }
            else {
                // Deleted elsewhere while being edited here: the edit is kept.
                let created = try createNote(titled: url.deletingPathExtension().lastPathComponent, in: url.deletingLastPathComponent(), data)
                return Saved(url: created, data: data, keptBoth: false)
            }
        }
        var clash = false
        try coordinateWrite(url) { at in
            let disk = try Data(contentsOf: at)
            if disk == data { return }
            if let expecting, disk != expecting {
                // Only the icon changed elsewhere, so keep that icon and this text.
                if Self.stamp(disk, icon: nil) == Self.stamp(expecting, icon: nil) { data = Self.stamp(data, icon: Self.icon(in: disk)) }
                else { clash = true; return }
            }
            try data.write(to: at, options: .atomic)
        }
        guard clash else { return Saved(url: url, data: data, keptBoth: false) }
        let copy = Self.stamp(data, id: UUID())
        let title = url.deletingPathExtension().lastPathComponent + " (edited on this Mac)"
        return Saved(url: try createNote(titled: title, in: url.deletingLastPathComponent(), copy), data: copy, keptBoth: true)
    }

    /// Turns any clashes iCloud found into separate notes. Returns how many.
    public func rescueClashes(in notes: [NoteItem]) -> Int {
        rescuing.lock(); defer { rescuing.unlock() }
        var count = 0
        for note in notes {
            for version in NSFileVersion.unresolvedConflictVersionsOfItem(at: note.url) ?? [] {
                guard let data = try? Data(contentsOf: version.url) else { continue }
                let from = version.localizedNameOfSavingComputer.map { " (from \($0))" } ?? " (other version)"
                // Only let go of iCloud's copy once ours is safely written.
                guard (try? createNote(titled: note.title + from, in: note.url.deletingLastPathComponent(), Self.stamp(data, id: UUID()))) != nil else { continue }
                version.isResolved = true
                count += 1
            }
        }
        return count
    }

    // MARK: Recently Deleted
    // Kept as Recently Deleted/<day>/<original path>, so every device knows when
    // to clear it and where to put it back.

    private static func dayFormatter() -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"; f.isLenient = false
        return f
    }

    private func deletedParts(_ url: URL) -> [String]? {
        let parts = relativePath(url).split(separator: "/").map(String.init)
        return parts.count >= 3 && parts[0] == Self.deletedName ? Array(parts.dropFirst()) : nil
    }

    private func dayDeleted(_ url: URL) -> Date? { deletedParts(url).flatMap { Self.dayFormatter().date(from: $0[0]) } }

    public func isDeleted(_ url: URL) -> Bool { (url.path + "/").hasPrefix(deletedRoot.path + "/") }

    public func daysLeft(_ url: URL) -> Int {
        guard let day = dayDeleted(url) else { return Self.keepsDeletedDays }
        let gone = Calendar.current.dateComponents([.day], from: day, to: now()).day ?? 0
        return max(0, Self.keepsDeletedDays - gone)
    }

    public func delete(_ url: URL) throws -> URL {
        let path = relativePath(url)
        guard !path.isEmpty, !isDeleted(url) else { throw NoteError.notANote }
        let place = deletedRoot.appendingPathComponent(Self.dayFormatter().string(from: now()), isDirectory: true)
            .appendingPathComponent((path as NSString).deletingLastPathComponent, isDirectory: true).standardizedFileURL
        try files.createDirectory(at: place, withIntermediateDirectories: true)
        return try move(url, into: place)
    }

    public func restore(_ url: URL) throws -> URL {
        guard let parts = deletedParts(url) else { throw NoteError.notFound }
        var folder = root, old = deletedRoot.appendingPathComponent(parts[0], isDirectory: true)
        for name in parts.dropFirst().dropLast() {
            folder.appendPathComponent(name, isDirectory: true); old.appendPathComponent(name, isDirectory: true)
            let isNew = !files.fileExists(atPath: folder.path)
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            if isNew, let icon = folderIcon(old) { _ = try? setIcon(icon, for: folder) }
        }
        let restored = try move(url, into: folder)
        tidyDeleted()
        return restored
    }

    /// Only ever removes notes that are already in Recently Deleted.
    public func deleteForever(_ url: URL) throws {
        guard dayDeleted(url) != nil else { throw NoteError.notANote }
        try coordinateWrite(url, .forDeleting) { try files.removeItem(at: $0) }
        tidyDeleted()
    }

    /// Clears anything deleted more than 30 days ago.
    public func clearExpired() {
        let format = Self.dayFormatter()
        for name in (try? files.contentsOfDirectory(atPath: deletedRoot.path)) ?? [] {
            guard let day = format.date(from: name), format.string(from: day) == name,
                  let age = Calendar.current.dateComponents([.day], from: day, to: now()).day, age > Self.keepsDeletedDays else { continue }
            try? coordinateWrite(deletedRoot.appendingPathComponent(name, isDirectory: true), .forDeleting) { try files.removeItem(at: $0) }
        }
    }

    /// Removes empty folders left inside Recently Deleted. rmdir refuses anything not empty.
    private func tidyDeleted() {
        func tidy(_ url: URL) {
            for name in (try? files.contentsOfDirectory(atPath: url.path)) ?? [] {
                let item = url.appendingPathComponent(name, isDirectory: true)
                guard isDirectory(item) else { continue }
                tidy(item)
                if (try? files.contentsOfDirectory(atPath: item.path)) == [Self.folderIconName] { try? files.removeItem(at: item.appendingPathComponent(Self.folderIconName)) }
                rmdir(item.path)
            }
        }
        tidy(deletedRoot)
    }
}
