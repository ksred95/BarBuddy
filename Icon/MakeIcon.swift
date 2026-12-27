// Draws BarBuddy's icon. Run: swift Icon/MakeIcon.swift  (writes Icon/AppIcon.icns)
import AppKit
import SwiftUI

/// White Buddy: the dark bar as a friendly face, its eyes like two typing cursors, over a soft rainbow glow.
struct IconArt: View {
    let tile = RoundedRectangle(cornerRadius: 186, style: .continuous)

    func color(_ hex: UInt32) -> Color {
        Color(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [.white, color(0xEDEDF2)], startPoint: .top, endPoint: .bottom)
            // The glow, in the bar's own colours
            Capsule(style: .circular)
                .fill(LinearGradient(colors: [color(0x7A4DFF), color(0xFF5C8A), color(0xFFA02E), color(0x2ED3E6)], startPoint: .leading, endPoint: .trailing))
                .frame(width: 600, height: 250).blur(radius: 50).offset(y: 78)
            // The bar, with its eyes
            HStack(spacing: 100) {
                ForEach(0..<2, id: \.self) { _ in
                    Capsule(style: .circular).fill(LinearGradient(colors: [.white, color(0xE4E0FF)], startPoint: .top, endPoint: .bottom)).frame(width: 66, height: 150)
                }
            }
            .frame(width: 660, height: 316)
            .background {
                Capsule(style: .circular).fill(LinearGradient(colors: [color(0x2B2B31), color(0x111114)], startPoint: .top, endPoint: .bottom))
                    .overlay { Capsule(style: .circular).strokeBorder(LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0.05), .white.opacity(0.12)], startPoint: .top, endPoint: .bottom), lineWidth: 6) }
            }
            .shadow(color: .black.opacity(0.25), radius: 18, y: 12)
        }
        .frame(width: 824, height: 824)
        .clipShape(tile)
        .overlay { tile.strokeBorder(LinearGradient(colors: [.white, .black.opacity(0.10)], startPoint: .top, endPoint: .bottom), lineWidth: 5) }
        .shadow(color: .black.opacity(0.28), radius: 14, y: 10)
        .frame(width: 1024, height: 1024)
    }
}

@MainActor func run() throws {
    let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    let set = FileManager.default.temporaryDirectory.appendingPathComponent("BarBuddy-\(UUID().uuidString).iconset")
    try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: set) }
    for (name, pixels) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256),
                           ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
        let renderer = ImageRenderer(content: IconArt())
        renderer.scale = CGFloat(pixels) / 1024
        let data = NSBitmapImageRep(cgImage: renderer.cgImage!).representation(using: .png, properties: [:])!
        try data.write(to: set.appendingPathComponent("icon_\(name).png"))
    }
    let tool = Process()
    tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    tool.arguments = ["-c", "icns", set.path, "-o", here.appendingPathComponent("AppIcon.icns").path]
    try tool.run(); tool.waitUntilExit()
    print(tool.terminationStatus == 0 ? "Wrote Icon/AppIcon.icns" : "iconutil failed")
}
try MainActor.assumeIsolated { try run() }
