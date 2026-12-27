import AppKit

/// Someone who downloads BarBuddy may open it straight from the disk image. It would then set itself
/// to start at login from a place that disappears, so it asks to be put in Applications first.
@MainActor
enum Placement {
    /// Disk images, and the temporary spot macOS runs a downloaded app from before it is moved.
    nonisolated static func isTemporary(_ app: URL) -> Bool {
        guard app.pathExtension == "app" else { return false }
        return app.path.contains("/AppTranslocation/") || (try? app.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true
    }

    static func askToMove() {
        let alert = NSAlert()
        alert.messageText = "Move BarBuddy to Applications first"
        alert.informativeText = "Drag BarBuddy onto the Applications folder, then open it from there."
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
        exit(0)
    }
}
