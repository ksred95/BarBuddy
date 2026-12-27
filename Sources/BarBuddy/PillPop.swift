import AppKit

/// A new pill bursts out from almost nothing, swells well past its full size, then wobbles into place.
///
/// The pill's own window fits it too closely for that, so a picture of it plays in a larger clear
/// window on top. The real pill is underneath from the start, counting and taking what's typed,
/// and the picture is kept up to date with it.
@MainActor
final class PillPop {
    private(set) var isPlaying = false
    /// The larger window, for the checks to photograph.
    private(set) var stage: NSPanel?
    private weak var window: NSWindow?
    /// The black shape, and what's drawn on it.
    private let picture = CALayer(), face = CALayer()

    private static let length = 0.95

    /// `scale` is the pill's own, for matching its edge.
    init(_ window: NSWindow, scale k: CGFloat) {
        self.window = window
        guard let view = window.contentView, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            window.alphaValue = 0
            NSAnimationContext.runAnimationGroup { $0.duration = 0.15; window.animator().alphaValue = 1 }
            return
        }
        isPlaying = true
        window.alphaValue = 0
        let size = window.frame.size, room = max(size.width, size.height) * 0.35 + 30
        let stage = NSPanel(contentRect: window.frame.insetBy(dx: -room, dy: -room), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        stage.isOpaque = false; stage.backgroundColor = .clear; stage.hasShadow = false; stage.ignoresMouseEvents = true
        stage.level = window.level; stage.collectionBehavior = window.collectionBehavior
        stage.isReleasedWhenClosed = false; stage.hidesOnDeactivate = false; stage.animationBehavior = .none
        let holder = NSView(frame: NSRect(origin: .zero, size: stage.frame.size))
        holder.wantsLayer = true
        stage.contentView = holder
        stage.setAccessibilityElement(false)
        self.stage = stage

        CATransaction.begin(); CATransaction.setDisableActions(true)
        // The edge is drawn here, because a picture of the pill gets its rounded ends slightly wrong.
        let edge = 7 * k, trim = 4 * k, body = CGSize(width: size.width - edge * 2, height: size.height - edge * 2), corner = min(23 * k, body.height / 2)
        picture.bounds = CGRect(origin: .zero, size: body)
        picture.backgroundColor = .black; picture.cornerRadius = corner; picture.cornerCurve = .continuous
        picture.borderWidth = 1; picture.borderColor = CGColor(gray: 1, alpha: 0.14)
        let clip = CALayer()
        clip.frame = picture.bounds.insetBy(dx: trim, dy: trim); clip.cornerRadius = corner - trim; clip.cornerCurve = .continuous; clip.masksToBounds = true
        face.frame = CGRect(x: -edge - trim, y: -edge - trim, width: size.width, height: size.height)
        face.contentsScale = window.backingScaleFactor
        clip.addSublayer(face); picture.addSublayer(clip)
        picture.position = CGPoint(x: room + size.width / 2, y: room + size.height / 2)
        picture.shadowOpacity = 0.4; picture.shadowRadius = 10; picture.shadowOffset = CGSize(width: 0, height: -5)
        redraw(view)
        holder.layer?.addSublayer(picture)

        let steps = Int(Self.length * 120), pop = CAKeyframeAnimation(keyPath: "transform")
        pop.values = (0...steps).map { i -> NSValue in
            let t = Double(i) / 120, left = max(0, (t / Self.length - 0.75) / 0.25)
            guard i < steps else { return NSValue(caTransform3D: CATransform3DIdentity) }
            // Overshoots by about a third, while squashing one way and then the other like jelly.
            let s = 0.04 + 0.96 * Entrance.spring(t, calm: 6, speed: 17), jelly = 0.13 * exp(-5 * t) * sin(24 * t)
            let tilt = 0.24 * (1 - Entrance.spring(t, calm: 6, speed: 14))
            let shape = CATransform3DRotate(CATransform3DMakeScale(s + jelly, s - jelly, 1), tilt, 0, 0, 1)
            return NSValue(caTransform3D: Entrance.mix(shape, left))
        }
        pop.duration = Self.length; pop.calculationMode = .linear
        picture.add(pop, forKey: "pop")
        CATransaction.commit()
        stage.orderFrontRegardless()

        Task { [weak self] in
            let end = ContinuousClock.now + .seconds(Self.length)
            while ContinuousClock.now < end {
                try? await Task.sleep(for: .milliseconds(60))
                guard let self, isPlaying, let view = self.window?.contentView else { return }
                CATransaction.begin(); CATransaction.setDisableActions(true)
                redraw(view)
                CATransaction.commit()
            }
            self?.finish()
        }
    }

    private func redraw(_ view: NSView) {
        guard let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: image)
        face.contents = image.cgImage
    }

    /// Shows the real pill, now.
    func finish() {
        guard isPlaying else { return }
        isPlaying = false
        window?.alphaValue = 1; window?.invalidateShadow()
        // A moment of overlap, so there's never a gap between them.
        let stage = stage
        self.stage = nil
        Task { try? await Task.sleep(for: .milliseconds(30)); stage?.orderOut(nil) }
    }

    /// Takes the picture away too, for a pill closed while it's still arriving.
    func cancel() { isPlaying = false; stage?.orderOut(nil); stage = nil }
}
