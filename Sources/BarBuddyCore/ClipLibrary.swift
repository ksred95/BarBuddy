import CryptoKit
import Foundation

/// One thing that was copied.
public struct Clip: Codable, Identifiable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case text, image, files }
    public var id: UUID
    public var kind: Kind
    /// When it was last copied.
    public var date: Date
    public var text: String?
    /// Formatting that came with text, so copying it again brings that back too.
    public var rich: Data?
    public var files: [String]?
    /// The app it was copied from.
    public var app: String?
    /// The picture's size in pixels.
    public var width: Int?
    public var height: Int?
    /// Tells whether two clips are the same.
    var mark: String

    public static func text(_ text: String, rich: Data? = nil, app: String? = nil) -> Clip {
        Clip(id: UUID(), kind: .text, date: Date(), text: text, rich: rich, app: app, mark: mark(Data(text.utf8)))
    }
    public static func files(_ paths: [String], app: String? = nil) -> Clip {
        Clip(id: UUID(), kind: .files, date: Date(), files: paths, app: app, mark: mark(Data(paths.joined(separator: "\n").utf8)))
    }
    public static func image(_ png: Data, width: Int, height: Int, app: String? = nil) -> Clip {
        Clip(id: UUID(), kind: .image, date: Date(), app: app, width: width, height: height, mark: mark(png))
    }
    private static func mark(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    /// Whether a file sits in an app's own working folder, as CleanShot X's screenshots do, where
    /// it can disappear at any time. iCloud Drive and other cloud folders are the user's own.
    public static func isBorrowed(_ path: String, home: String = NSHomeDirectory()) -> Bool {
        if ["/tmp/", "/private/tmp/", "/var/folders/", "/private/var/folders/"].contains(where: path.hasPrefix) { return true }
        return path.hasPrefix(home + "/Library/") && !["Mobile Documents/", "CloudStorage/"].contains { path.hasPrefix(home + "/Library/" + $0) }
    }

    /// Whether the words that came along with a picture only describe it, such as its address, file
    /// name or caption. Spreadsheets and documents add a picture of their text, which stays text.
    public static func isJustPicture(text: String?, html: String?) -> Bool {
        let words = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if words.isEmpty { return true }
        if words.hasPrefix("http") || words.hasPrefix("data:image/"), !words.contains(where: \.isWhitespace) { return true }
        if !words.contains(where: \.isNewline), words.range(of: #"\.(png|jpe?g|gif|webp|heic|avif|tiff?|svg|bmp)$"#, options: [.regularExpression, .caseInsensitive]) != nil { return true }
        guard let html, html.range(of: "<img", options: .caseInsensitive) != nil else { return false }
        // Nothing but a picture once the tags are gone.
        return html.replacingOccurrences(of: #"(?is)<!--.*?-->|<(style|title|script)\b.*?</\1>|<[^>]*>|&nbsp;|\s"#, with: "", options: .regularExpression).isEmpty
    }

    public func matches(_ search: String) -> Bool {
        let words = search.split(whereSeparator: \.isWhitespace)
        let all = [text, files?.joined(separator: " "), app, kind == .image ? "image picture photo screenshot" : nil].compactMap { $0 }.joined(separator: " ")
        return words.allSatisfy { all.localizedStandardContains($0) }
    }
}

/// Everything copied lately, newest first. Each clip is a small file of its own in a
/// folder only this account can read, and never leaves this Mac.
public final class ClipLibrary {
    public private(set) var clips: [Clip] = []
    let folder: URL
    /// Longer text than this isn't kept, so one huge copy can't slow everything down.
    public static let longestText = 1_000_000, largestImage = 60_000_000

    public init(folder: URL) {
        self.folder = folder
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        // One damaged file mustn't lose the rest.
        if let data = try? Data(contentsOf: neverURL), let saved = try? JSONDecoder().decode(Never.self, from: data) { never = saved }
        clips = files.filter { $0.pathExtension == "clip" }.compactMap { try? JSONDecoder().decode(Clip.self, from: Data(contentsOf: $0)) }
            .sorted { $0.date > $1.date }
    }

    // MARK: Never remembering

    /// Things not to save again. Only a scrambled fingerprint of each is kept, never the thing
    /// itself. The secret mixed in is random and stays on this Mac, so a fingerprint can't be
    /// looked up in a ready-made list of common passwords.
    private struct Never: Codable {
        var secret: Data
        var prints: Set<Data> = []
    }
    private var never = Never(secret: SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) })
    private var neverURL: URL { folder.appending(path: "never.json") }

    private func fingerprint(_ clip: Clip) -> Data {
        // A stray space or new line around a password doesn't make it a different one.
        let what = clip.kind == .text ? (clip.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines) : clip.mark
        return Data(HMAC<SHA256>.authenticationCode(for: Data((clip.kind.rawValue + "\n" + what).utf8), using: SymmetricKey(data: never.secret)))
    }

    public var neverCount: Int { never.prints.count }
    public func isNever(_ clip: Clip) -> Bool { !never.prints.isEmpty && never.prints.contains(fingerprint(clip)) }

    /// Removes something, along with anything that counts as the same, and doesn't save it again.
    public func neverRemember(_ id: Clip.ID) throws {
        guard let clip = clips.first(where: { $0.id == id }) else { return }
        try makeFolder()
        var new = never
        new.prints.insert(fingerprint(clip))
        try write(JSONEncoder().encode(new), to: neverURL)
        never = new
        clips.filter(isNever).map(\.id).forEach(remove)
    }

    /// Lets everything be saved again.
    public func forgetNever() {
        never.prints = []
        try? FileManager.default.removeItem(at: neverURL)
    }

    public func imageURL(_ clip: Clip) -> URL { folder.appending(path: clip.id.uuidString + ".png") }
    private func fileURL(_ clip: Clip) -> URL { folder.appending(path: clip.id.uuidString + ".clip") }

    private func makeFolder() throws {
        guard !FileManager.default.fileExists(atPath: folder.path) else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Time Machine would keep things long after they'd been cleared here.
        var url = folder, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    private func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    /// Adds something, or moves it to the top if it's already here. Nil if it's never to be remembered.
    @discardableResult
    public func add(_ new: Clip, png: Data? = nil) throws -> Clip? {
        if isNever(new) { return nil }
        try makeFolder()
        var clip = new
        if let i = clips.firstIndex(where: { $0.kind == new.kind && $0.mark == new.mark }) {
            clip.id = clips[i].id
            clip.app = new.app ?? clips[i].app
        } else if let png { try write(png, to: imageURL(clip)) }
        try write(JSONEncoder().encode(clip), to: fileURL(clip))
        clips.removeAll { $0.id == clip.id }
        clips.insert(clip, at: clips.firstIndex { $0.date <= clip.date } ?? clips.count)
        return clip
    }

    /// Keeps a small picture of copied files beside them.
    public func setPreview(_ png: Data, for clip: Clip) throws {
        guard clip.kind == .files, clips.contains(where: { $0.id == clip.id }) else { return }
        try write(png, to: imageURL(clip))
    }

    public func remove(_ id: Clip.ID) {
        guard let clip = clips.first(where: { $0.id == id }) else { return }
        try? FileManager.default.removeItem(at: fileURL(clip))
        if clip.kind != .text { try? FileManager.default.removeItem(at: imageURL(clip)) }
        clips.removeAll { $0.id == id }
    }

    public func removeAll() { clips.map(\.id).forEach(remove) }

    /// Clears anything too old, then the oldest beyond the limit. Nil keeps things for good.
    public func tidy(keepFor seconds: TimeInterval?, most: Int, now: Date = Date()) {
        let old = seconds.map { s in clips.filter { now.timeIntervalSince($0.date) > s } } ?? []
        (old + clips.dropFirst(max(1, most))).map(\.id).forEach(remove)
    }

    /// What the history takes up on disk.
    public var size: Int {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }
}
