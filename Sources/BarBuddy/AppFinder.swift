import AppKit
import BarBuddyCore
import Observation

struct InstalledApp: Identifiable, Equatable, Sendable {
    var name: String
    var url: URL
    var id: String { url.path }
}

/// The apps on this Mac, read from the Applications folders.
@MainActor @Observable
final class AppFinder {
    static let shared = AppFinder()
    private(set) var apps: [InstalledApp] = []
    @ObservationIgnored private var icons: [String: NSImage] = [:]
    @ObservationIgnored private var isLooking = false
    /// Opens an app. The checks swap this, so they never open anything.
    @ObservationIgnored var open: (URL) -> Void = {
        NSWorkspace.shared.openApplication(at: $0, configuration: .init())
    }

    @ObservationIgnored var openSettings: () -> Void = {}

    /// Looks again in the background, so newly installed apps appear.
    func refresh() async {
        guard Preferences.shared.appsEnabled, !isLooking else { return }
        isLooking = true
        let found = await Task.detached(priority: .userInitiated) { Self.find() }.value
        if found != apps { apps = found }
        isLooking = false
    }

    func matches(_ typed: String) -> [InstalledApp] {
        AppMatch.rank(typed, apps.map(\.name), uses: Preferences.shared.appUses).map { apps[$0] }
    }

    func icon(_ app: InstalledApp) -> NSImage {
        if let icon = icons[app.id] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: app.url.path)
        icons[app.id] = icon
        return icon
    }

    func launch(_ app: InstalledApp) {
        Preferences.shared.appUses[app.name, default: 0] += 1
        // BarBuddy is already open, so picking it shows its settings.
        if app.url.lastPathComponent == "BarBuddy.app" { openSettings() } else { open(app.url) }
    }

    nonisolated private static func find() -> [InstalledApp] {
        var found: [InstalledApp] = [], names: Set<String> = []
        func add(_ url: URL) {
            var name = FileManager.default.displayName(atPath: url.path)
            if name.hasSuffix(".app") { name.removeLast(4) }
            if names.insert(name).inserted { found.append(InstalledApp(name: name, url: url)) }
        }
        func look(_ folder: URL, _ depth: Int) {
            let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []
            for item in items {
                if item.pathExtension == "app" { add(item) }
                else if depth > 0, (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true { look(item, depth - 1) }
            }
        }
        look(URL(filePath: "/Applications"), 2)
        look(URL.homeDirectory.appending(path: "Applications"), 2)
        look(URL(filePath: "/System/Applications"), 1)
        // Safari lives here, though Finder shows it in Applications.
        look(URL(filePath: "/System/Cryptexes/App/System/Applications"), 0)
        look(URL(filePath: "/System/Library/CoreServices/Applications"), 0)
        add(URL(filePath: "/System/Library/CoreServices/Finder.app"))
        return found
    }
}
