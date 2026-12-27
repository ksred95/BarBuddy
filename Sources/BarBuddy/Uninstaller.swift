import AppKit

/// Puts the Mac back as it was before BarBuddy. Notes, events and reminders are never touched.
@MainActor
enum Uninstaller {
    /// Set once the user has confirmed. The work happens as the app quits, after notes are saved.
    static var isWanted = false

    static func run() {
        SpotlightKey.pause(false)
        try? LoginItem.set(false)
        Clipboard.shared.follow(false)
        removeData(in: URL.applicationSupportDirectory.appending(path: "BarBuddy", directoryHint: .isDirectory))
        if let id = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: id)
            // Forgets the permissions that were given to BarBuddy, and only those.
            let reset = Process()
            reset.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil"); reset.arguments = ["reset", "All", id]
            reset.standardOutput = FileHandle.nullDevice; reset.standardError = FileHandle.nullDevice
            if (try? reset.run()) != nil { reset.waitUntilExit() }
        }
        do { try FileManager.default.trashItem(at: Bundle.main.bundleURL, resultingItemURL: nil) } catch {
            let alert = NSAlert()
            alert.messageText = "Drag BarBuddy to the Trash to finish"
            alert.informativeText = "Everything else has been put back, but BarBuddy couldn't move itself to the Trash."
            alert.runModal()
        }
    }

    /// Clipboard history and exchange rates. Weather favourites go with the settings. Notes kept on this Mac live in the same folder, and stay.
    static func removeData(in folder: URL) {
        let files = FileManager.default
        for name in ["Clipboard", "rates.json", "more-rates.json"] { try? files.removeItem(at: folder.appending(path: name)) }
        if (try? files.contentsOfDirectory(atPath: folder.path))?.allSatisfy({ $0 == ".DS_Store" }) == true { try? files.removeItem(at: folder) }
    }
}
