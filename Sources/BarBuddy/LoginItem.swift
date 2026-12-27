import Foundation
import ServiceManagement

/// Starts BarBuddy at login with a small file in ~/Library/LaunchAgents.
/// Apple's newer login items are tied to one exact build when an app has no
/// signing certificate, so they stop working after an update.
@MainActor
enum LoginItem {
    static var folder = URL.libraryDirectory.appending(path: "LaunchAgents", directoryHint: .isDirectory)
    static var file: URL { folder.appending(path: "local.barbuddy.BarBuddy.login.plist") }

    static var isOn: Bool { FileManager.default.fileExists(atPath: file.path) }
    static var isBlocked: Bool { isOn && SMAppService.statusForLegacyPlist(at: file) == .requiresApproval }

    static func set(_ on: Bool, app: URL = Bundle.main.bundleURL) throws {
        // Lets go of the older kind, if macOS will allow it.
        try? SMAppService.mainApp.unregister()
        guard on else {
            if isOn { try FileManager.default.removeItem(at: file) }
            return
        }
        let contents: [String: Any] = [
            "Label": "local.barbuddy.BarBuddy.login",
            // macOS shows people the name of whatever is first here, so it has to be BarBuddy itself. The app's path must come last.
            "ProgramArguments": [app.appending(path: "Contents/MacOS/BarBuddy").path, flag, app.path],
            "AssociatedBundleIdentifiers": ["local.barbuddy.BarBuddy"],
            "RunAtLoad": true, "LimitLoadToSessionType": "Aqua",
        ]
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: contents, format: .xml, options: 0).write(to: file, options: .atomic)
    }

    static var savedPath: String? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        let contents = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        return (contents?["ProgramArguments"] as? [String])?.last
    }
    private static let flag = "--at-login"
    /// Passed to the app itself, so it doesn't show Settings every time the Mac starts.
    static let quietFlag = "--opened-at-login"
    /// Older versions started through "open" or "sh", and macOS showed those names.
    static var isOld: Bool { (try? Data(contentsOf: file)).map { !String(decoding: $0, as: UTF8.self).contains(flag) } ?? false }

    /// At login, opens the app the usual way and steps aside, so there's never a second copy.
    static func openIfAsked() {
        guard CommandLine.arguments.contains(flag) else { return }
        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/open"); open.arguments = ["-g", Bundle.main.bundlePath, "--args", quietFlag]
        if (try? open.run()) != nil { open.waitUntilExit() }
        exit(0)
    }

    /// Keeps working if BarBuddy is moved to another folder.
    static func followMove(to app: URL = Bundle.main.bundleURL) {
        // Only the real app. A copy run straight from the build folder would point login at itself.
        guard app.pathExtension == "app" else { return }
        if isOn, savedPath != app.path || isOld { try? set(true, app: app) }
    }
}
