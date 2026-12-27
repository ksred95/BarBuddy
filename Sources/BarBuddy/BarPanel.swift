import AppKit
import SwiftUI

/// The floating bar. It takes typing without bringing BarBuddy to the front,
/// so the app underneath stays active.
@MainActor
final class BarPanel: NSPanel, NSWindowDelegate {
    /// Clear space around the bar, so its shadow isn't cut off.
    static let margin: CGFloat = 48
    /// More room above, for the bar to fall through as it opens.
    static let headroom: CGFloat = 190
    static let barWidth: CGFloat = 700, buttonSize: CGFloat = 56, gap: CGFloat = 10
    /// Room to the right for the round buttons once they spread out.
    /// How far down from the top of the bar can be seen, which is less on a small screen.
    static var room: CGFloat = 612
    static let size = NSSize(width: barWidth + (buttonSize + gap) * 4 + margin * 2, height: 612 + margin * 2 + headroom)
    /// From the bottom: the menu bar and Dock, the dimming, any timers, then the bar.
    static let dimLevel = NSWindow.Level.statusBar
    static let timerLevel = NSWindow.Level(dimLevel.rawValue + 1), barLevel = NSWindow.Level(dimLevel.rawValue + 2)
    let model = BarModel()

    init(openSettings: @escaping () -> Void) {
        super.init(contentRect: NSRect(origin: .zero, size: Self.size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = false
        level = Self.barLevel; animationBehavior = .none; isReleasedWhenClosed = false; hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        title = "BarBuddy"
        delegate = self
        contentView = NSHostingView(rootView: BarView(model: model) { [weak self] in self?.dismiss(); openSettings() })
        model.close = { [weak self] in self?.dismiss() }
        model.dimmingChanged = { [weak self] in
            guard let self, isVisible else { return }
            dim()
        }
        model.fieldHasKeyboard = { [weak self] in
            guard let self, let field = contentView?.firstSubview(of: FocusingField.self) else { return true }
            return field.currentEditor() != nil
        }
    }

    override var canBecomeKey: Bool {
        #if DEBUG
        // A click in a check would otherwise take the keyboard from whoever is using the Mac.
        if SelfCheck.isRunning { return false }
        #endif
        return true
    }
    /// The clear space may go off the top of the screen. macOS would push the bar down instead.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    /// Command-C copies an answer, unless some of the typed text is selected.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // Shift-Command-Delete, in the clipboard history.
        if event.type == .keyDown, event.keyCode == 51, model.showsClips, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == [.command, .shift] {
            model.neverRememberSelectedClip(); return true
        }
        if event.type == .keyDown, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command, event.charactersIgnoringModifiers == "c",
           model.sum?.value != nil || model.quick != nil || model.money != nil || model.assistant.isDone, (firstResponder as? NSTextView)?.selectedRange.length ?? 0 == 0 {
            model.copyAnswer(); return true
        }
        if event.type == .keyDown, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command, event.charactersIgnoringModifiers == "v", model.pastePicture() { return true }
        return super.performKeyEquivalent(with: event)
    }

    /// Escape, when one of the detail editors has the keyboard.
    override func cancelOperation(_ sender: Any?) { model.escape() }

    private func dim() {
        if Preferences.shared.dimsScreen { ScreenDimmer.shared.show(under: self, level: Self.dimLevel, blur: Preferences.shared.dimBlur) } else { ScreenDimmer.shared.hide() }
    }

    func toggle() { isVisible ? dismiss() : present() }

    func present() {
        // Before the bar takes the keyboard.
        Selection.shared.mark()
        model.opened()
        let mouse = NSEvent.mouseLocation
        let area = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame
        if let area {
            setFrameOrigin(NSPoint(x: area.midX - Self.barWidth / 2 - Self.margin, y: area.maxY - area.height * 0.2 - Self.size.height + Self.margin + Self.headroom - 24))
            Self.room = min(612, area.height * 0.8 + 16)
        }
        alphaValue = 0
        if let area { TimerCenter.shared.barOpened(in: area) }
        #if DEBUG
        // The self-check must not take the keyboard from whoever is using the Mac.
        if SelfCheck.isRunning { orderFrontRegardless() } else { makeKeyAndOrderFront(nil) }
        #else
        makeKeyAndOrderFront(nil)
        #endif
        dim()
        contentView?.layoutSubtreeIfNeeded()
        if let field = contentView?.firstSubview(of: FocusingField.self) { makeFirstResponder(field) }
        Preferences.shared.entrance.play(self, bar: NSRect(x: Self.margin, y: Self.margin + Self.headroom, width: Self.barWidth, height: 60))
    }

    func dismiss() {
        guard isVisible else { return }
        orderOut(nil)
        ScreenDimmer.shared.hide()
        TimerCenter.shared.barClosed()
        model.isShowing = false
        model.clear()
        NewsStore.shared.tidy()
        Selection.shared.forget()
        Clipboard.shared.rest()
        contentView?.layoutSubtreeIfNeeded()
    }

    func windowDidResignKey(_ notification: Notification) { if !model.isBusy { dismiss() } }
}

extension NSView {
    func firstSubview<T: NSView>(of type: T.Type) -> T? {
        for view in subviews {
            if let match = view as? T ?? view.firstSubview(of: type) { return match }
        }
        return nil
    }
}
