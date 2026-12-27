import Foundation
import Testing
@testable import BarBuddyCore

private func report(_ change: (inout SyncFacts) -> Void) -> SyncReport {
    var f = SyncFacts(); f.notes = 3; change(&f)
    return .judge(f)
}

@Test func greenOnlyWhenNothingIsWrong() {
    #expect(report { _ in }.isGood)
    #expect(report { $0.waiting = 1; $0.longestWait = 20 }.title == "Syncing now")
    #expect(report { $0.folderExists = false; $0.folderIsSynced = false }.title == "Ready to sync")
    let bad: [(inout SyncFacts) -> Void] = [
        { $0.keptOnThisMac = true }, { $0.cloudIsOn = false }, { $0.folderIsSynced = false }, { $0.canWrite = false },
        { $0.storageIsFull = true }, { $0.problem = "x" }, { $0.isOnline = false }, { $0.waiting = 2; $0.longestWait = 3600 },
    ]
    for change in bad { let r = report(change); #expect(!r.isGood && !r.detail.isEmpty) }
    #expect(report { $0.keptOnThisMac = true }.fix == .moveToCloud)
    #expect(report { $0.keptOnThisMac = true; $0.cloudIsOn = false }.fix == .openSettings)
}

@Test func anOrdinaryFolderIsNotCalledSynced() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("BarBuddyTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    #expect(!SyncReport.judge(SyncReport.facts(root: root, cloudIsOn: true, isOnline: true)).isGood)
}
