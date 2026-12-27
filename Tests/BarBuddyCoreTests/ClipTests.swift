import Foundation
import Testing
@testable import BarBuddyCore

struct ClipTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: "BarBuddyClips-\(UUID().uuidString)")

    @Test func remembersAndForgets() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let a = ClipLibrary(folder: folder)
        #expect(!FileManager.default.fileExists(atPath: folder.path), "nothing is made until something is copied")
        var one = Clip.text("Hello", app: "Notes"); one.date = Date(timeIntervalSinceNow: -100)
        try a.add(one)
        try a.add(.image(Data([1, 2, 3]), width: 4, height: 5), png: Data([1, 2, 3]))
        try a.add(.files(["/tmp/a.txt"]))
        #expect(a.clips.map(\.kind) == [.files, .image, .text])
        // Reopening brings it all back in order.
        let b = ClipLibrary(folder: folder)
        #expect(b.clips.map(\.id) == a.clips.map(\.id) && b.clips.last?.text == "Hello" && b.clips.last?.app == "Notes")
        #expect(try Data(contentsOf: b.imageURL(b.clips[1])) == Data([1, 2, 3]))
        // Copying the same thing again moves it up instead of adding it twice.
        try b.add(.text("Hello"))
        #expect(b.clips.count == 3 && b.clips[0].text == "Hello" && b.clips[0].id == one.id && b.clips[0].app == "Notes")
        b.remove(b.clips.first { $0.kind == .image }!.id)
        #expect(b.clips.count == 2 && ClipLibrary(folder: folder).clips.count == 2)
        b.removeAll()
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @Test func onlyThisAccountCanRead() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let a = ClipLibrary(folder: folder)
        try a.add(.text("Private"))
        func mode(_ p: String) throws -> Int { try FileManager.default.attributesOfItem(atPath: p)[.posixPermissions] as! Int }
        #expect(try mode(folder.path) == 0o700)
        for f in try FileManager.default.contentsOfDirectory(atPath: folder.path) { #expect(try mode(folder.path + "/" + f) == 0o600) }
        #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test func tidiesUp() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let a = ClipLibrary(folder: folder), now = Date()
        for i in 0..<10 { var c = Clip.text("\(i)"); c.date = now.addingTimeInterval(Double(-i) * 3600); try a.add(c) }
        a.tidy(keepFor: nil, most: 100, now: now); #expect(a.clips.count == 10)
        a.tidy(keepFor: 5.5 * 3600, most: 100, now: now); #expect(a.clips.map(\.text) == ["0", "1", "2", "3", "4", "5"])
        a.tidy(keepFor: nil, most: 2, now: now); #expect(a.clips.map(\.text) == ["0", "1"])
        #expect(ClipLibrary(folder: folder).clips.count == 2)
    }

    @Test func aDamagedFileLosesNothingElse() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try ClipLibrary(folder: folder).add(.text("Fine"))
        try Data("junk".utf8).write(to: folder.appending(path: "bad.clip"))
        #expect(ClipLibrary(folder: folder).clips.map(\.text) == ["Fine"])
    }

    @Test func neverRemembers() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let a = ClipLibrary(folder: folder), secret = "Tr0ub4dor&3"
        try a.add(.text("Fine")); try a.add(.text(secret)); try a.add(.text(secret + "\n"))
        try a.neverRemember(a.clips[0].id)
        #expect(a.clips.map(\.text) == ["Fine"] && a.neverCount == 1, "copies with a stray new line go too")
        #expect(try a.add(.text(" " + secret)) == nil && a.clips.count == 1)
        let png = Data([9, 8, 7])
        let picture = try #require(try a.add(.image(png, width: 1, height: 1), png: png))
        try a.neverRemember(picture.id)
        #expect(!FileManager.default.fileExists(atPath: a.imageURL(picture).path))
        // Still refused after reopening, and clearing the history doesn't forget it.
        let b = ClipLibrary(folder: folder); b.removeAll()
        #expect(try b.add(.text(secret)) == nil && b.add(.image(png, width: 1, height: 1), png: png) == nil && b.add(.text("Tr0ub4dor&4")) != nil)
        // Neither the secret nor its plain hash is anywhere on disk, and it takes next to no room.
        b.removeAll()
        for f in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            let data = try Data(contentsOf: f), text = String(decoding: data, as: UTF8.self)
            #expect(!text.contains(secret) && !text.contains(Clip.text(secret).mark) && data.count < 400)
        }
        b.forgetNever()
        #expect(try b.add(.text(secret)) != nil && b.neverCount == 0)
    }

    @Test func searches() {
        #expect(Clip.text("Dinner at Costa", app: "Notes").matches("cos din") && !Clip.text("Dinner").matches("lunch"))
        #expect(Clip.image(Data(), width: 1, height: 1, app: "Safari").matches("safari image"))
    }
}

struct AppMatchTests {
    let names = ["Calculator", "Calendar", "Messages", "Microsoft Word", "FaceTime", "QuickTime Player", "Notes", "System Settings", "Visual Studio Code", "Music", "Time Machine", "Café", "AltTab", "World of Warcraft"]
    private func best(_ typed: String, _ uses: [String: Int] = [:]) -> [String] { AppMatch.rank(typed, names, uses: uses).map { names[$0] } }

    @Test func findsApps() {
        #expect(best("notes") == ["Notes"])
        #expect(best("cal") == ["Calendar", "Calculator"])
        #expect(best("cal", ["Calculator": 3]) == ["Calculator", "Calendar"])
        #expect(best("word").first == "Microsoft Word" && best("ms w").isEmpty && best("mic word") == ["Microsoft Word"])
        #expect(best("vsc") == ["Visual Studio Code"] && best("face time") == ["FaceTime"] && best("wow") == ["World of Warcraft"])
        #expect(best("time") == ["Time Machine", "FaceTime", "QuickTime Player"])
        #expect(best("cafe") == ["Café"] && best("settings") == ["System Settings"])
    }

    @Test func leavesOtherThingsAlone() {
        for typed in ["call mum", "buy milk", "dinner with Sam", "", " ", "message Sam", "notes for class", "q"] where typed != "q" { #expect(best(typed).isEmpty, "\(typed)") }
    }

    @Test(arguments: [(nil, nil, true), ("https://a.com/cat.webp", nil, true), ("holiday photo.HEIC", nil, true), ("A cat", "<meta charset='utf-8'><img src=\"a.png\" alt=\"A cat\">", true),
                      ("Total 5", nil, false), ("A cat", "<p>A cat <img src='a.png'></p>", false), ("see this\ncat.png", nil, false)] as [(String?, String?, Bool)])
    func picturesWithWords(_ text: String?, _ html: String?, _ expected: Bool) {
        #expect(Clip.isJustPicture(text: text, html: html) == expected, "\(text ?? "nothing")")
    }

    @Test(arguments: [("/Users/a/Library/Application Support/CleanShot/media/x/shot.png", true), ("/var/folders/x/shot.png", true), ("/Users/a/Desktop/shot.png", false),
                      ("/Users/a/Library/Mobile Documents/com~apple~CloudDocs/shot.png", false), ("/Users/a/Library/CloudStorage/Dropbox/shot.png", false)])
    func screenshotAppsFilesAreBorrowed(_ path: String, _ expected: Bool) { #expect(Clip.isBorrowed(path, home: "/Users/a") == expected) }

    @Test func previewsGoWithTheirFiles() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = ClipLibrary(folder: folder), clip = try #require(try library.add(.files(["/a.png"])))
        try library.setPreview(Data([1]), for: clip)
        #expect(FileManager.default.fileExists(atPath: library.imageURL(clip).path))
        library.remove(clip.id)
        #expect(!FileManager.default.fileExists(atPath: library.imageURL(clip).path))
    }
}
