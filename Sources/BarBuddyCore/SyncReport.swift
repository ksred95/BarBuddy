import Foundation

/// What's known about syncing, gathered from macOS.
public struct SyncFacts: Equatable, Sendable {
    public var keptOnThisMac = false
    /// iCloud Drive is switched on for this Mac.
    public var cloudIsOn = true
    public var folderExists = true
    /// iCloud is looking after the notes folder.
    public var folderIsSynced = true
    public var canWrite = true
    public var isOnline = true
    public var notes = 0
    /// Items not yet uploaded, and how long the oldest has waited.
    public var waiting = 0
    public var longestWait: TimeInterval = 0
    public var notDownloaded = 0
    public var storageIsFull = false
    public var problem: String?
    public init() {}
}

/// The light shown in Settings. Amber always says why.
public struct SyncReport: Equatable, Sendable {
    public enum Fix: Sendable { case moveToCloud, openSettings }
    public var isGood: Bool
    public var title: String
    public var detail: String
    public var fix: Fix?

    public static func judge(_ f: SyncFacts) -> SyncReport {
        func amber(_ title: String, _ detail: String, _ fix: Fix? = nil) -> SyncReport { .init(isGood: false, title: title, detail: detail, fix: fix) }
        func count(_ n: Int, _ one: String, _ many: String) -> String { n == 1 ? "1 \(one)" : "\(n) \(many)" }

        if f.keptOnThisMac {
            return f.cloudIsOn ? amber("Notes are only on this Mac", "They're saved, but not synced or backed up by iCloud. iCloud Drive is on, so you can move them there now.", .moveToCloud)
                : amber("Notes are only on this Mac", "They're saved, but not synced. To sync them, turn on iCloud Drive in System Settings, then come back here to move them.", .openSettings)
        }
        if !f.cloudIsOn { return amber("iCloud Drive is off", "Turn it on in System Settings, under your name and iCloud, to sync your notes.", .openSettings) }
        if f.folderExists {
            if !f.folderIsSynced { return amber("The notes folder isn't syncing", "iCloud isn't looking after the BarBuddy folder. Check in Finder that it's inside iCloud Drive.") }
            if !f.canWrite { return amber("BarBuddy can't save to the notes folder", "Check the BarBuddy folder's permissions in Finder, using Get Info.") }
        }
        if f.storageIsFull { return amber("iCloud storage is full", "New changes are saved on this Mac but can't sync until you free up some iCloud storage.", .openSettings) }
        if let problem = f.problem { return amber("Some notes aren't syncing", "macOS says: \(problem)") }
        if !f.isOnline {
            return amber("No internet connection", f.waiting == 0 ? "Notes still save on this Mac, and will sync when you're back online."
                : "\(count(f.waiting, "change is", "changes are")) saved on this Mac and will sync when you're back online.")
        }
        if f.waiting > 0, f.longestWait > 600 {
            return amber("Syncing is taking longer than usual", "\(count(f.waiting, "change has", "changes have")) been waiting over 10 minutes. They're safe on this Mac. iCloud may be busy or paused.")
        }
        let good: (String, String) = if !f.folderExists { ("Ready to sync", "Your notes will go in a BarBuddy folder in iCloud Drive.") }
            else if f.waiting > 0 { ("Syncing now", "Uploading \(count(f.waiting, "change", "changes")).") }
            else if f.notDownloaded > 0 { ("Syncing now", "Downloading \(count(f.notDownloaded, "item", "items")) from iCloud.") }
            else { ("Synced", "\(count(f.notes, "note is", "notes are")) in iCloud Drive, with nothing waiting to upload.") }
        return SyncReport(isGood: true, title: good.0, detail: good.1)
    }

    /// Reads what macOS says about every item in the notes folder. Doesn't open any notes.
    public static func facts(root: URL, cloudIsOn: Bool, isOnline: Bool, now: Date = Date()) -> SyncFacts {
        var f = SyncFacts()
        f.cloudIsOn = cloudIsOn; f.isOnline = isOnline
        let files = FileManager.default
        f.folderExists = files.fileExists(atPath: root.path)
        guard f.folderExists else { return f }
        f.canWrite = files.isWritableFile(atPath: root.path)
        let keys: Set<URLResourceKey> = [.isUbiquitousItemKey, .ubiquitousItemIsUploadedKey, .ubiquitousItemUploadingErrorKey, .ubiquitousItemDownloadingStatusKey,
                                         .ubiquitousItemDownloadingErrorKey, .ubiquitousItemIsExcludedFromSyncKey, .contentModificationDateKey, .attributeModificationDateKey]
        let top = try? root.resourceValues(forKeys: keys)
        f.folderIsSynced = top?.isUbiquitousItem == true && top?.ubiquitousItemIsExcludedFromSync != true
        let deleted = root.appendingPathComponent(NoteLibrary.deletedName).path + "/"
        for case let url as URL in files.enumerator(at: root, includingPropertiesForKeys: Array(keys)) ?? .init() {
            guard url.lastPathComponent != ".DS_Store", let v = try? url.resourceValues(forKeys: keys) else { continue }
            if url.pathExtension.lowercased() == "rtf", !url.path.hasPrefix(deleted) { f.notes += 1 }
            if v.ubiquitousItemIsUploaded == false {
                f.waiting += 1
                let changed = max(v.contentModificationDate ?? .distantPast, v.attributeModificationDate ?? .distantPast)
                f.longestWait = max(f.longestWait, now.timeIntervalSince(changed))
            }
            if v.ubiquitousItemDownloadingStatus == .notDownloaded { f.notDownloaded += 1 }
            if let error = v.ubiquitousItemUploadingError ?? v.ubiquitousItemDownloadingError {
                if error.code == NSUbiquitousFileNotUploadedDueToQuotaError { f.storageIsFull = true } else { f.problem = error.localizedDescription }
            }
        }
        return f
    }
}
