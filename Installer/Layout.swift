// Writes the .DS_Store file that tells Finder how to show the disk image: window size, picture and icon places.
// Run by make-dmg.sh with the path of the mounted disk image.
import Foundation
let disk = URL(filePath: CommandLine.arguments[1]), picture = disk.appending(path: ".background/background.tiff")
func big(_ n: UInt32) -> Data { withUnsafeBytes(of: n.bigEndian) { Data($0) } }
func plist(_ d: [String: Any]) -> Data { try! PropertyListSerialization.data(fromPropertyList: d, format: .binary, options: 0) }
func blob(_ d: Data) -> Data { Data("blob".utf8) + big(UInt32(d.count)) + d }

/// The older kind of file reference, which Finder still reads from here.
func alias(_ url: URL) -> Data? {
    typealias MakeRef = @convention(c) (UnsafePointer<CChar>, UnsafeMutableRawPointer, UnsafeMutableRawPointer?) -> Int32
    typealias NewAlias = @convention(c) (UnsafeRawPointer?, UnsafeRawPointer, UnsafeMutablePointer<UnsafeMutablePointer<UnsafeMutableRawPointer>?>) -> Int16
    typealias Size = @convention(c) (UnsafeMutablePointer<UnsafeMutableRawPointer>) -> Int
    let me = UnsafeMutableRawPointer(bitPattern: -2)
    dlopen("/System/Library/Frameworks/CoreServices.framework/CoreServices", RTLD_NOW)
    guard let a = dlsym(me, "FSPathMakeRef"), let b = dlsym(me, "FSNewAlias"), let c = dlsym(me, "GetAliasSize") else { return nil }
    let ref = UnsafeMutableRawPointer.allocate(byteCount: 80, alignment: 8), base = UnsafeMutableRawPointer.allocate(byteCount: 80, alignment: 8)
    guard unsafeBitCast(a, to: MakeRef.self)(url.path, ref, nil) == 0, unsafeBitCast(a, to: MakeRef.self)(disk.path, base, nil) == 0 else { return nil }
    var handle: UnsafeMutablePointer<UnsafeMutableRawPointer>?
    guard unsafeBitCast(b, to: NewAlias.self)(base, ref, &handle) == 0, let handle else { return nil }
    return Data(bytes: handle.pointee, count: unsafeBitCast(c, to: Size.self)(handle))
}
var view: [String: Any] = ["viewOptionsVersion": 1, "backgroundType": 2, "backgroundColorRed": 1.0, "backgroundColorGreen": 1.0, "backgroundColorBlue": 1.0, "iconSize": 112.0, "textSize": 13.0,
    "arrangeBy": "none", "gridOffsetX": 0.0, "gridOffsetY": 0.0, "gridSpacing": 100.0, "labelOnBottom": true, "showIconPreview": true, "showItemInfo": false]
if let a = alias(picture) { view["backgroundImageAlias"] = a } else { print("no alias") }
let window: [String: Any] = ["WindowBounds": "{{360, 260}, {660, 480}}", "ShowSidebar": false, "ShowToolbar": false, "ShowStatusBar": false, "ShowPathbar": false, "ShowTabView": false, "ContainerShowSidebar": false, "SidebarWidth": 0]
func place(_ x: UInt32, _ y: UInt32) -> Data { blob(big(x) + big(y) + Data([255, 255, 255, 255, 255, 255, 0, 0])) }
let bookmark = try! picture.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
let records: [(String, String, Data)] = [
    (".", "bwsp", blob(plist(window))), (".", "icvp", blob(plist(view))), (".", "pBBk", blob(bookmark)), (".", "vSrn", Data("long".utf8) + big(1)),
    (".background", "Iloc", place(330, 900)), (".fseventsd", "Iloc", place(500, 900)),
    ("Applications", "Iloc", place(480, 210)), ("BarBuddy.app", "Iloc", place(180, 210))]
var node = big(0) + big(UInt32(records.count))
for (name, code, value) in records { node += big(UInt32(name.utf16.count)); for u in name.utf16 { node += withUnsafeBytes(of: u.bigEndian) { Data($0) } }; node += Data(code.utf8) + value }
precondition(node.count <= 4096, "too much for one page: \(node.count)")

// A "buddy" file: small numbered blocks, with a list saying where each one is and which space is free.
var file = Data(count: 0x3000)
func put(_ d: Data, _ at: Int) { file.replaceSubrange(at..<at + d.count, with: d) }
put(Data("Bud1".utf8) + big(0x2000) + big(0x800) + big(0x2000), 0)
put(big(2) + big(0) + big(UInt32(records.count)) + big(1) + big(0x1000), 0x20)
put(node, 0x1000)
var info = big(3) + big(0) + big(0x2000 | 11) + big(0x20 | 5) + big(0x1000 | 12) + Data(count: 253 * 4)
info += big(1) + Data([4]) + Data("DSDB".utf8) + big(1)
for power in 0..<32 {
    let free: [UInt32] = switch power { case 6...10: [1 << power]; case 11: [0x800, 0x2800]; case 12: [0x3000]; case 14...30: [1 << power]; default: [] }
    info += big(UInt32(free.count)); for f in free { info += big(f) }
}
put(info, 0x2000)
try! (big(1) + file).write(to: disk.appending(path: ".DS_Store"))
