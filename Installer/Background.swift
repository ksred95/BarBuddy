// Draws the picture behind the icons in the disk image. Run by make-dmg.sh.
import AppKit
let size = NSSize(width: 660, height: 500), out = NSImage(size: size)
for scale in [1.0, 2.0] {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(660 * scale), pixelsHigh: Int(500 * scale), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGradient(starting: NSColor(white: 0.93, alpha: 1), ending: .white)!.draw(in: NSRect(origin: .zero, size: size), angle: 90)
    func text(_ s: String, _ y: CGFloat, _ font: NSFont, _ color: NSColor) {
        let a = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color]); a.draw(at: NSPoint(x: (660 - a.size().width) / 2, y: y))
    }
    text("Drag BarBuddy to Applications", 426, .systemFont(ofSize: 25, weight: .bold), NSColor(white: 0.12, alpha: 1))
    text("Then open it from there.", 400, .systemFont(ofSize: 14, weight: .medium), NSColor(white: 0.45, alpha: 1))
    let arrow = NSBezierPath(); arrow.lineWidth = 7; arrow.lineCapStyle = .round; arrow.lineJoinStyle = .round
    arrow.move(to: NSPoint(x: 290, y: 290)); arrow.line(to: NSPoint(x: 370, y: 290)); arrow.move(to: NSPoint(x: 346, y: 314)); arrow.line(to: NSPoint(x: 370, y: 290)); arrow.line(to: NSPoint(x: 346, y: 266))
    NSColor(red: 0.48, green: 0.30, blue: 1, alpha: 1).setStroke(); arrow.stroke()
    NSGraphicsContext.restoreGraphicsState(); out.addRepresentation(rep)
}
try! out.tiffRepresentation!.write(to: URL(filePath: CommandLine.arguments[1]))
