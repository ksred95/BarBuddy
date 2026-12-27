import AppKit
import ImageIO
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// Turns copied pictures and files into something that can be shown in the history.
enum ClipPreview {
    private static let longest: CGFloat = 320

    // MARK: Pictures on the clipboard

    /// The kinds of picture on the clipboard, best first.
    static func pictures(in types: [NSPasteboard.PasteboardType]) -> [NSPasteboard.PasteboardType] {
        let usual: [NSPasteboard.PasteboardType] = [.png, .tiff, .init("public.jpeg")]
        // HEIC, WebP, AVIF, GIF, SVG and so on. An icon isn't a picture anyone copied.
        let others = types.filter { type in
            guard !usual.contains(type), let kind = UTType(type.rawValue) else { return false }
            return kind.conforms(to: .image) && !kind.conforms(to: .icns)
        }
        return usual.filter(types.contains) + others + [.pdf].filter(types.contains)
    }

    static func png(_ data: Data, isPNG: Bool) -> (data: Data, width: Int, height: Int)? {
        if let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            return isPNG ? (data, image.width, image.height) : encode(image)
        }
        // SVG and PDF are drawings, not dots, so they're drawn at twice their size to stay sharp.
        guard let image = NSImage(data: data), image.size.width >= 1, image.size.height >= 1 else { return nil }
        let scale = min(2, 4096 / max(image.size.width, image.size.height))
        let width = max(1, Int(image.size.width * scale)), height = max(1, Int(image.size.height * scale))
        guard let canvas = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: canvas, flipped: false)
        image.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.restoreGraphicsState()
        return canvas.makeImage().flatMap(encode)
    }

    private static func encode(_ image: CGImage) -> (data: Data, width: Int, height: Int)? {
        NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]).map { ($0, image.width, image.height) }
    }

    // MARK: Copied files

    /// A small picture of the first copied file that has one: pictures, videos and PDFs.
    static func ofFiles(_ paths: [String]) async -> Data? {
        for path in paths.prefix(4) {
            let url = URL(filePath: path)
            guard let kind = UTType(filenameExtension: url.pathExtension), [.image, .movie, .pdf].contains(where: kind.conforms(to:)) else { continue }
            let file = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
            // Looking at a file that's only in iCloud would download it.
            if file?.isUbiquitousItem == true, file?.ubiquitousItemDownloadingStatus == .notDownloaded { continue }
            let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: longest, height: longest), scale: 1, representationTypes: .thumbnail)
            if let made = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request), let small = encode(made.cgImage) { return small.data }
            if kind.conforms(to: .image), let small = small(url), let made = encode(small) { return made.data }
        }
        return nil
    }

    static func isPicture(_ url: URL) -> Bool { UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true }

    static func small(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: longest, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary)
    }
}
