import AppKit
import QuartzCore
import SwiftUI

/// The small window behind a pill. It stays above everything, can be dragged from
/// anywhere on it, and only takes the keyboard while times are being chosen.
@MainActor
final class PillPanel: NSPanel {
    let pill: TimerPill
    /// Where the pointer is. Checks replace it, so they never move the real one.
    static var pointer: () -> NSPoint = { NSEvent.mouseLocation }

    private var grab: (pointer: NSPoint, origin: NSPoint)?
    private var isDragging = false
    private var wanted = NSSize.zero
    private var settling: Task<Void, Never>?
    private(set) var pop: PillPop?

    init(_ pill: TimerPill) {
        self.pill = pill
        super.init(contentRect: NSRect(x: 0, y: 0, width: 200, height: 60), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = true
        level = .screenSaver; isReleasedWhenClosed = false; hidesOnDeactivate = false; animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        title = "BarBuddy Timer"
        let host = PillHost(rootView: PillView(pill: pill) { [weak self] in self?.fit($0) })
        host.sizingOptions = []
        host.hoverChanged = { [weak pill] in pill?.isHovering = $0 }
        contentView = host
        pill.setUpChanged = { [weak self] in self?.followSetUp() }
    }

    /// Timers float above everything, except the bar while it's open.
    var isUnderBar = false {
        didSet {
            level = isUnderBar ? BarPanel.timerLevel : .screenSaver
            pop?.stage?.level = level
        }
    }
    var wantsKeyboard: Bool { pill.isSettingUp }
    override var canBecomeKey: Bool {
        #if DEBUG
        // A click in a check would otherwise take the keyboard from whoever is using the Mac.
        if SelfCheck.isRunning { return false }
        #endif
        return wantsKeyboard
    }
    override func cancelOperation(_ sender: Any?) { if pill.isSettingUp { pill.cancelSetUp() } }

    // MARK: Size and place

    private var area: NSRect { (screen ?? NSScreen.main)?.visibleFrame ?? .zero }

    func present(avoiding others: [NSRect]) {
        let mouse = NSEvent.mouseLocation
        let area = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame ?? .zero
        // Measured with a view of its own, because this one hasn't been laid out yet.
        let size = NSHostingController(rootView: PillView(pill: pill).fixedSize()).sizeThatFits(in: NSSize(width: 2000, height: 2000))
        let usual = NSRect(x: area.maxX - size.width - 10, y: area.maxY - size.height - 6, width: size.width, height: size.height)
        let first = remembered(size) ?? usual
        // Clear of any others that are in the way: below them, or above if there's no room.
        func clear(_ down: Bool) -> NSRect? {
            var spot = first
            let bounds = NSScreen.screens.first { $0.frame.intersects(first) }?.visibleFrame ?? area
            while let other = others.first(where: { $0.intersects(spot) }) { spot.origin.y = down ? other.minY - spot.height : other.maxY }
            return spot == first || bounds.insetBy(dx: -20, dy: -8).contains(spot) ? spot : nil
        }
        let spot = clear(true) ?? clear(false) ?? first
        setFrame(spot, display: true)
        noteSide()
        orderFrontRegardless()
        contentView?.layoutSubtreeIfNeeded()
        pop = PillPop(self, scale: Preferences.shared.scale(pill.kind) * Preferences.normalPill)
        if pill.isSettingUp { followSetUp() }
    }

    // MARK: Lining up while the bar is open

    /// The top corner nearest its side of the screen, which stays put as the pill changes size.
    private struct Spot { var x: CGFloat, top: CGFloat, isOnRight: Bool }
    /// Where to go back to when the bar closes. Nil unless it's lined up with the others.
    private var home: Spot?
    /// Dragged out of the line, so it stays where it was put.
    private(set) var wasPulledOut = false
    private var glide: (from: NSPoint, to: Spot, began: Double, link: CADisplayLink)?
    var isLinedUp: Bool { home != nil }
    /// Its own place, wherever it is just now.
    var homeFrame: NSRect { home.map { NSRect(origin: origin($0), size: frame.size) } ?? frame }

    private func origin(_ spot: Spot) -> NSPoint { NSPoint(x: spot.isOnRight ? spot.x - frame.width : spot.x, y: spot.top - frame.height) }

    /// Moves into line, with its top right corner here.
    func lineUp(x: CGFloat, top: CGFloat) {
        if home == nil { home = Spot(x: pill.isOnRight ? frame.maxX : frame.minX, top: frame.maxY, isOnRight: pill.isOnRight) }
        pop?.finish()
        move(to: Spot(x: x, top: top, isOnRight: true))
    }

    func goHome() {
        wasPulledOut = false
        guard let spot = home else { return }
        home = nil
        move(to: spot)
    }

    private func move(to spot: Spot) {
        if pill.isOnRight != spot.isOnRight { pill.isOnRight = spot.isOnRight }
        if let glide, glide.to.x == spot.x, glide.to.top == spot.top { return }
        stopGliding()
        let end = origin(spot)
        guard hypot(end.x - frame.minX, end.y - frame.minY) > 0.5 else { return }
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, let link = (screen ?? NSScreen.main)?.displayLink(target: self, selector: #selector(glideOn)) else { setFrameOrigin(end); return }
        glide = (frame.origin, spot, CACurrentMediaTime(), link)
        link.add(to: .main, forMode: .common)
    }

    @objc private func glideOn() {
        guard let glide else { return }
        let part = min(1, max(0, (CACurrentMediaTime() - glide.began) / 0.45)), eased = 1 - pow(1 - part, 4), end = origin(glide.to)
        setFrameOrigin(NSPoint(x: glide.from.x + (end.x - glide.from.x) * eased, y: glide.from.y + (end.y - glide.from.y) * eased))
        if part == 1 { stopGliding() }
    }
    private func stopGliding() { glide?.link.invalidate(); glide = nil }

    /// Where this kind was last dragged to, if Settings says to remember. Nil if that's off every screen.
    private func remembered(_ size: NSSize) -> NSRect? {
        let prefs = Preferences.shared, kind = pill.kind.rawValue
        guard prefs.rememberedPills.contains(kind), let s = prefs.pillSpots[kind], s.count == 3 else { return nil }
        var spot = NSRect(x: s[2] > 0 ? s[0] - size.width : s[0], y: s[1] - size.height, width: size.width, height: size.height)
        guard let area = NSScreen.screens.map(\.visibleFrame).first(where: { $0.intersection(spot).width > 30 && $0.intersection(spot).height > 15 }) else { return nil }
        spot.origin.x = min(max(spot.minX, area.minX - 7), area.maxX - spot.width + 7)
        spot.origin.y = min(max(spot.minY, area.minY - 7), area.maxY - spot.height + 7)
        return spot
    }

    private func noteSide() { let right = frame.midX > area.midX; if pill.isOnRight != right { pill.isOnRight = right } }

    /// The shadow is drawn by macOS, which has to be told when the pill has changed shape.
    private func refreshShadow() {
        Task { [weak self] in for ms in [60, 100, 120, 160] { try? await Task.sleep(for: .milliseconds(ms)); self?.invalidateShadow() } }
    }

    /// Makes room at once when the pill grows, but waits for it to finish shrinking.
    private func fit(_ size: CGSize) {
        guard size.width > 1, size.height > 1 else { return }
        // Its shape is changing for another reason, such as being started, so show all of it.
        if abs(size.width - frame.width) > 12 || abs(size.height - frame.height) > 12 { pop?.finish() }
        wanted = size
        resize(to: NSSize(width: max(size.width, frame.width), height: max(size.height, frame.height)))
        settling?.cancel()
        settling = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(380))
            guard let self, !Task.isCancelled else { return }
            resize(to: wanted)
        }
        refreshShadow()
    }

    /// The top stays put, and so does the side nearest the screen's edge.
    private func resize(to size: NSSize) {
        guard abs(size.width - frame.width) > 0.5 || abs(size.height - frame.height) > 0.5 else { return }
        let old = frame
        var f = NSRect(x: frame.minX, y: frame.maxY - size.height, width: size.width, height: size.height)
        if pill.isOnRight { f.origin.x = frame.maxX - size.width }
        if size.height > frame.height, f.minY < area.minY, frame.minY >= area.minY { f.origin.y = area.minY }
        setFrame(f, display: true)
        if isLinedUp { TimerCenter.shared.lineUp() }
        // Dragging carries on from the new place.
        if isDragging, let g = grab { grab = (g.pointer, NSPoint(x: g.origin.x + f.minX - old.minX, y: g.origin.y + f.minY - old.minY)) }
    }

    func bringIntoView() {
        guard !NSScreen.screens.contains(where: { $0.visibleFrame.intersection(frame).width > 40 }) else { return }
        setFrameOrigin(NSPoint(x: area.maxX - frame.width - 10, y: area.maxY - frame.height - 6))
    }

    private func followSetUp() {
        #if DEBUG
        // The self-check must not take the keyboard from whoever is using the Mac.
        if SelfCheck.isRunning { return }
        #endif
        if pill.isSettingUp {
            makeKeyAndOrderFront(nil)
            DispatchQueue.main.async { [weak self] in
                guard let self, pill.isSettingUp else { return }
                contentView?.layoutSubtreeIfNeeded()
                if let field = PillTextField.all(in: contentView).first(where: { $0.takesFirstFocus }) { makeFirstResponder(field) }
            }
        } else if isKeyWindow {
            // Leaving and coming back hands the keyboard to the app underneath.
            orderOut(nil); orderFrontRegardless()
        }
    }

    // MARK: Dragging

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            let hit = contentView?.hitTest(event.locationInWindow)
            // Dragging across typed text selects it instead.
            grab = hit is NSText || hit is NSTextField ? nil : (Self.pointer(), frame.origin)
            isDragging = false
        case .leftMouseDragged:
            guard let grab, !pill.isHolding else { break }
            let p = Self.pointer(), dx = p.x - grab.pointer.x, dy = p.y - grab.pointer.y
            if !isDragging, hypot(dx, dy) > 3 {
                isDragging = true
                if isLinedUp || self.glide != nil {
                    // Taken out of the line on purpose, so this is its place now.
                    stopGliding(); home = nil; wasPulledOut = true
                    self.grab = (grab.pointer, frame.origin)
                    TimerCenter.shared.lineUp()
                }
                // Let go of any button far away from it, so dragging never presses one.
                if let up = NSEvent.mouseEvent(with: .leftMouseUp, location: NSPoint(x: -9000, y: -9000), modifierFlags: [], timestamp: event.timestamp,
                                               windowNumber: windowNumber, context: nil, eventNumber: event.eventNumber, clickCount: 1, pressure: 0) { super.sendEvent(up) }
            }
            if isDragging, let grab = self.grab { setFrameOrigin(NSPoint(x: grab.origin.x + p.x - grab.pointer.x, y: grab.origin.y + p.y - grab.pointer.y)) }
            return
        case .leftMouseUp:
            grab = nil
            if isDragging {
                isDragging = false
                noteSide()
                Preferences.shared.pillSpots[pill.kind.rawValue] = [pill.isOnRight ? frame.maxX : frame.minX, frame.maxY, pill.isOnRight ? 1 : 0]
                return
            }
            super.sendEvent(event)
            // The + and − buttons hear about this a moment later, which could let one more step through.
            pill.stopHold()
            return
        default: break
        }
        super.sendEvent(event)
    }
}

/// Notices the pointer and takes clicks even while another app is in front.
private final class PillHost: NSHostingView<PillView> {
    var hoverChanged: (Bool) -> Void = { _ in }
    private var area: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: ["pill": true])
        addTrackingArea(area!)
        // The pill may have grown or shrunk under a still pointer.
        if let window { hoverChanged(bounds.contains(convert(window.convertPoint(fromScreen: PillPanel.pointer()), from: nil))) }
    }
    override func mouseEntered(with event: NSEvent) { if event.trackingArea === area { hoverChanged(true) } else { super.mouseEntered(with: event) } }
    override func mouseExited(with event: NSEvent) { if event.trackingArea === area { hoverChanged(false) } else { super.mouseExited(with: event) } }
}
