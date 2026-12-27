import AppKit
import QuartzCore

/// Darkens and blurs everything behind the bar while it's open. Clicks pass straight through.
@MainActor
final class ScreenDimmer: NSObject {
    static let shared = ScreenDimmer()
    /// Measured to look the same as the 30 the older blur used, so a chosen level still looks as it did.
    static let mostBlur = 10.5
    private static let darkness = 0.35

    private(set) var windows: [NSWindow] = []
    /// From 0, clear, to 1, fully dimmed.
    private(set) var shown = 0.0
    private var blur = 0.0
    private var from = 0.0, to = 0.0, began = 0.0
    private var link: CADisplayLink?
    static let fadeIn = 0.4, fadeOut = 0.22
    // The checks swap this, so they never cover the whole screen.
    var areas: () -> [NSRect] = { NSScreen.screens.map(\.frame) }

    /// Covers every screen, under `front`.
    func show(under front: NSWindow, level: NSWindow.Level? = nil, blur: Double) {
        let areas = areas()
        if windows.count != areas.count { windows.forEach { $0.orderOut(nil) }; windows = areas.map { _ in Self.makeWindow() } }
        for (window, area) in zip(windows, areas) {
            window.level = level ?? front.level; window.setFrame(area, display: true)
            if window.level == front.level { window.order(.below, relativeTo: front.windowNumber) } else { window.orderFrontRegardless() }
        }
        self.blur = blur
        draw(); move(to: 1)
    }
    func setBlur(_ amount: Double) { blur = amount; draw() }
    func hide() { if !windows.isEmpty { move(to: 0) } }

    /// Eases in time with the screen, so it stays smooth however busy the Mac is.
    private func move(to end: Double) {
        from = shown; to = end; began = CACurrentMediaTime()
        link?.invalidate(); link = nil
        guard from != to, let screen = windows.first?.screen ?? NSScreen.main else { finish(); return }
        link = screen.displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func tick() {
        // Closing is quicker, so it never feels in the way.
        let part = min(1, (CACurrentMediaTime() - began) / (to == 1 ? Self.fadeIn : Self.fadeOut))
        shown = from + (to - from) * part * part * (3 - 2 * part)
        draw()
        if part == 1 { finish() }
    }

    private func finish() {
        link?.invalidate(); link = nil
        shown = to
        if to == 0 { windows.forEach { $0.orderOut(nil) }; windows = [] }
    }

    #if DEBUG
    /// Freezes the fade part of the way, for the checks.
    func hold(at part: Double) { link?.invalidate(); link = nil; shown = part; draw() }
    #endif

    private func draw() {
        for window in windows {
            // The blur grows as the whole window fades in.
            window.alphaValue = shown
            (window.contentView as? BlurView)?.radius = blur * Self.mostBlur * min(1, 0.3 + shown * 0.7)
        }
    }

    private static func makeWindow() -> NSWindow {
        let window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isOpaque = false; window.backgroundColor = .clear; window.contentView = BlurView(darkness: darkness); window.hasShadow = false; window.ignoresMouseEvents = true
        window.animationBehavior = .none; window.isReleasedWhenClosed = false; window.hidesOnDeactivate = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        window.setAccessibilityElement(false)
        return window
    }

    static var canBlur: Bool { BlurView.canBlur }
}

/// Darkens and blurs whatever is behind its window, with the same kind of layer Apple's own materials use.
/// The older way, blurring the whole window with a private call, was redrawn only in patches as things
/// changed on top, and left faint boxes across the bar's glass. Screenshots never showed them.
private final class BlurView: NSView {
    private static let layerType = NSClassFromString("CABackdropLayer") as? CALayer.Type
    /// Apple's own blur has one fixed strength. This private one can be adjusted; without it, the screen only darkens.
    private static func makeFilter() -> NSObject? {
        let make = NSSelectorFromString("filterWithType:")
        guard let type = NSClassFromString("CAFilter") as? NSObject.Type, type.responds(to: make) else { return nil }
        return type.perform(make, with: "gaussianBlur")?.takeUnretainedValue() as? NSObject
    }
    static let canBlur = layerType != nil && makeFilter() != nil

    private var behind: CALayer?
    private let shade = CALayer()
    var radius = 0.0 {
        didSet {
            guard radius != oldValue, let behind else { return }
            CATransaction.begin(); CATransaction.setDisableActions(true)
            behind.isHidden = radius < 0.25
            behind.setValue(radius, forKeyPath: "filters.blur.inputRadius")
            CATransaction.commit()
        }
    }

    init(darkness: Double) {
        super.init(frame: .zero)
        layer = CALayer(); wantsLayer = true
        if let type = Self.layerType, let filter = Self.makeFilter() {
            filter.setValue("blur", forKey: "name"); filter.setValue(true, forKey: "inputNormalizeEdges"); filter.setValue(0, forKey: "inputRadius")
            let behind = type.init()
            behind.filters = [filter]; behind.isHidden = true
            behind.setValue(true, forKey: "windowServerAware")
            layer?.addSublayer(behind); self.behind = behind
        }
        shade.backgroundColor = NSColor.black.withAlphaComponent(darkness).cgColor
        layer?.addSublayer(shade)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        behind?.frame = bounds; shade.frame = bounds
        CATransaction.commit()
    }
}
