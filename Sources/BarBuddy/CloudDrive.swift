import BarBuddyCore
import Foundation
import Network
import Observation

/// Where notes are kept, and whether iCloud Drive is on. Tests swap these for pretend ones.
@MainActor
enum CloudDrive {
    static var drive = URL.homeDirectory.appending(path: "Library/Mobile Documents/com~apple~CloudDocs", directoryHint: .isDirectory)
    static var local = URL.applicationSupportDirectory.appending(path: "BarBuddy/Notes", directoryHint: .isDirectory)
    static var isOn: () -> Bool = { FileManager.default.ubiquityIdentityToken != nil && FileManager.default.isUbiquitousItem(at: drive) }
    static var folder: URL {
        let new = drive.appending(path: "BarBuddy", directoryHint: .isDirectory), old = drive.appending(path: OldName.name, directoryHint: .isDirectory)
        // If the old folder couldn't be renamed, its notes must still be found.
        return !FileManager.default.fileExists(atPath: new.path) && FileManager.default.fileExists(atPath: old.path) ? old : new
    }
}

/// Keeps the light in Settings up to date while it's on screen.
@MainActor @Observable
final class SyncMonitor {
    private(set) var report: SyncReport?
    private var isOnline = true
    @ObservationIgnored private var network: NWPathMonitor?

    func check() async {
        if network == nil {
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { [weak self] path in
                let online = path.status == .satisfied
                Task { @MainActor in self?.isOnline = online }
            }
            monitor.start(queue: .main)
            network = monitor
            try? await Task.sleep(for: .milliseconds(150))
        }
        let isOn = CloudDrive.isOn(), online = isOnline, root = CloudDrive.folder
        if Preferences.shared.notesOnThisMac {
            var facts = SyncFacts(); facts.keptOnThisMac = true; facts.cloudIsOn = isOn
            report = .judge(facts)
        } else {
            report = await Task.detached { SyncReport.judge(SyncReport.facts(root: root, cloudIsOn: isOn, isOnline: online)) }.value
        }
    }

    func watch() async {
        while !Task.isCancelled {
            await check()
            try? await Task.sleep(for: .seconds(3))
        }
        network?.cancel(); network = nil
    }
}
