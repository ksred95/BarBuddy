import AppKit
import BarBuddyCore

/// The app was called CaleBar until 26 December 2026. The first time it opens under its new
/// name, this carries everything over, so the old name isn't left anywhere on the Mac.
@MainActor
enum OldName {
    static let name = "CaleBar", id = "local.calebar.CaleBar"

    /// Runs before anything reads a setting or a file.
    static func leaveBehind() {
        guard let new = Bundle.main.bundleIdentifier, new != id else { return }
        // An older copy that's still open would keep using the old places.
        let older = NSRunningApplication.runningApplications(withBundleIdentifier: id)
        older.forEach { $0.terminate() }
        let limit = Date().addingTimeInterval(6)
        while older.contains(where: { !$0.isTerminated && kill($0.processIdentifier, 0) == 0 }), Date() < limit { usleep(100_000) }

        moveData(in: .applicationSupportDirectory)
        moveSettings(from: id, to: .standard)
        moveLogin(in: LoginItem.folder)
    }

    /// Settings already changed under the new name win.
    static func moveSettings(from old: String, to new: UserDefaults) {
        guard let saved = new.persistentDomain(forName: old), !saved.isEmpty else { return }
        for (key, value) in saved where new.object(forKey: key) == nil { new.set(value, forKey: key) }
        new.removePersistentDomain(forName: old)
        guard old == id else { return }
        // Clears the old name's entries from Privacy & Security.
        let reset = Process()
        reset.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil"); reset.arguments = ["reset", "All", id]
        reset.standardOutput = FileHandle.nullDevice; reset.standardError = FileHandle.nullDevice
        if (try? reset.run()) != nil { reset.waitUntilExit() }
    }

    /// Clipboard history, exchange rates, and any notes kept on this Mac.
    static func moveData(in support: URL) { join(support.appending(path: name, directoryHint: .isDirectory), into: support.appending(path: "BarBuddy", directoryHint: .isDirectory)) }

    /// The notes folder in iCloud Drive. Another Mac may bring the old one back, so this is tried whenever notes open.
    static func moveNotes(in drive: URL) { join(drive.appending(path: name, directoryHint: .isDirectory), into: drive.appending(path: "BarBuddy", directoryHint: .isDirectory)) }

    static func moveLogin(in folder: URL) {
        let old = folder.appending(path: "\(id).login.plist")
        guard FileManager.default.fileExists(atPath: old.path), (try? FileManager.default.removeItem(at: old)) != nil else { return }
        try? LoginItem.set(true)
    }

    /// Renames the folder, or adds what's in it to the new one, keeping both of anything that clashes.
    private static func join(_ old: URL, into new: URL) {
        let files = FileManager.default
        guard files.fileExists(atPath: old.path) else { return }
        if !files.fileExists(atPath: new.path) { try? files.moveItem(at: old, to: new); return }
        try? NoteLibrary(root: new).adopt(NoteLibrary(root: old))
        if (try? files.contentsOfDirectory(atPath: old.path))?.allSatisfy({ $0 == ".DS_Store" }) == true { try? files.removeItem(at: old) }
    }
}
