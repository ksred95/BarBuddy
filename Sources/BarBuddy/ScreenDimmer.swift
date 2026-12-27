import AppKit
import QuartzCore

/// Darkens and blurs everything behind the bar while it's open. Clicks pass straight through.
@MainActor
final class ScreenDimmer: NSObject {
    static let shared = ScreenDimmer()
    static let mostBlur = 30.0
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
            window.backgroundColor = NSColor.black.withAlphaComponent(max(0.01, Self.darkness))
            // The blur grows as the whole layer fades in. The blur only moves in whole steps, and the fade hides them.
            window.alphaValue = shown
            Self.setBlur?(Self.connection?() ?? 0, Int32(window.windowNumber), Int32((blur * Self.mostBlur * min(1, 0.3 + shown * 0.7)).rounded()))
        }
    }

    private static func makeWindow() -> NSWindow {
        let window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isOpaque = false; window.hasShadow = false; window.ignoresMouseEvents = true
        window.animationBehavior = .none; window.isReleasedWhenClosed = false; window.hidesOnDeactivate = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        window.setAccessibilityElement(false)
        return window
    }

    // Apple's own blur has one fixed strength. This private one can be adjusted; without it, the screen only darkens.
    private static let connection = function("CGSMainConnectionID", (@convention(c) () -> Int32).self)
    private static let setBlur = function("CGSSetWindowBackgroundBlurRadius", (@convention(c) (Int32, Int32, Int32) -> Int32).self)
    static var canBlur: Bool { connection != nil && setBlur != nil }
    private static func function<T>(_ name: String, _ type: T.Type) -> T? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) }
    }
}
