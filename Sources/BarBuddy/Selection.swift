import AppKit
import ApplicationServices
import BarBuddyCore

/// Reads the text highlighted in another app, and swaps it for an answer. macOS calls this Accessibility.
/// It only happens when AI is asked to do something that could be about some text, never in the background.
@MainActor
final class Selection {
    static let shared = Selection()

    struct Found: Equatable { var text: String, app: String?, canReplace: Bool }

    /// The part of another app that has the keyboard. Safe to pass around, though Swift can't tell.
    private struct Element: @unchecked Sendable { var ref: AXUIElement }
    private struct Spot { var app: NSRunningApplication?, element: Element?; weak var ours: NSTextView? }
    private var spot: Spot?

    // The checks swap this.
    var isAllowed: () -> Bool = { AXIsProcessTrusted() }
    var notesText: () -> NSTextView? = { NSApp.isActive ? NSApp.keyWindow?.firstResponder as? NSTextView : nil }
    /// Turned on in Settings, but macOS doesn't allow it. An update to BarBuddy can cause this.
    var isBlocked: Bool { Preferences.shared.readsSelection && !isAllowed() }
    private var isOn: Bool { Preferences.shared.readsSelection && isAllowed() }

    /// Makes macOS explain the permission and offer to open System Settings.
    static func askForAccess() { _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary) }

    /// Notes where the keyboard is, just before the bar takes it. No text is read.
    func mark() {
        spot = nil
        guard Preferences.shared.readsSelection else { return }
        let ours = notesText()
        // An app asking macOS about its own windows can lock up, so BarBuddy's notes are read directly.
        if let ours, !ours.isFieldEditor { spot = Spot(ours: ours); return }
        guard isAllowed(), !NSApp.isActive, let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() else { return }
        spot = Spot(app: app, element: Self.focused(app.processIdentifier, wait: 0.15))
    }

    func forget() { spot = nil }

    /// The highlighted text, or nil if there isn't any.
    func read() async -> Found? {
        guard let spot else { return nil }
        if let view = spot.ours {
            let text = (view.string as NSString).substring(with: view.selectedRange())
            return text.contains { !$0.isWhitespace } ? Found(text: text, app: "Notes", canReplace: view.isEditable) : nil
        }
        guard isOn, let app = spot.app, !app.isTerminated else { return nil }
        let pid = app.processIdentifier, element = spot.element, needsWaking = Self.isWebBased(app)
        let result = await Task.detached { () -> (Element, String, Bool)? in
            if let element = element ?? Self.focused(pid, wait: 0.5), let text = Self.text(element) { return (element, text, Self.canEdit(element)) }
            // Chrome and apps built on it describe their pages only once asked, and take a moment.
            guard needsWaking else { return nil }
            let whole = AXUIElementCreateApplication(pid)
            if AXUIElementSetAttributeValue(whole, "AXManualAccessibility" as CFString, kCFBooleanTrue) != .success {
                AXUIElementSetAttributeValue(whole, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
            }
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(200))
                if let element = Self.focused(pid, wait: 0.5), let text = Self.text(element) { return (element, text, Self.canEdit(element)) }
            }
            return nil
        }.value
        guard let (found, text, canEdit) = result, self.spot?.app == app else { return nil }
        self.spot?.element = found
        return Found(text: text, app: app.localizedName, canReplace: canEdit)
    }

    /// `body` is all the words without the title, for counting. `isPart` is when there was too much to read.
    struct Window: Equatable { var text: String, app: String?, isCut: Bool, body: String? = nil, isPart = false }
    /// Whether there's a window behind the bar that could be read. Nothing is read to find out.
    var hasWindow: Bool {
        guard Preferences.shared.readsSelection else { return false }
        if windowText != nil { return true }
        guard let spot else { return false }
        if let view = spot.ours { return !view.string.isEmpty }
        guard isOn, let app = spot.app else { return false }
        return !app.isTerminated && !Clipboard.isPrivate(app.bundleIdentifier)
    }
    // The checks swap this, so no real window is read.
    var windowText: (() -> Window?)?
    /// The words in the window behind the bar, only when a request is about it.
    func readWindow() async -> Window? {
        guard Preferences.shared.readsSelection else { return nil }
        if let windowText { return windowText() }
        guard let spot else { return nil }
        if let view = spot.ours { return view.string.isEmpty ? nil : Window(text: String(view.string.prefix(WindowText.most)), app: "Notes", isCut: view.string.count > WindowText.most, body: view.string) }
        guard isOn, let app = spot.app, !app.isTerminated, !Clipboard.isPrivate(app.bundleIdentifier) else { return nil }
        let pid = app.processIdentifier, needsWaking = Self.isWebBased(app), name = app.localizedName
        return await Task.detached { await WindowReader.read(pid, needsWaking: needsWaking) }.value.map { Window(text: $0.text, app: name, isCut: $0.isCut, body: $0.body, isPart: $0.isPart) }
    }

    /// Whether the same words are still highlighted, so nothing else can be overwritten.
    func isStill(_ text: String) async -> Bool { await read()?.text == text }

    /// Swaps the highlighted text once the bar has gone. False if it couldn't, with the clipboard left alone.
    func replace(_ original: String, with new: String, _ spot: Any?) async -> Bool {
        guard let spot = spot as? Spot else { return false }
        if let view = spot.ours {
            let range = view.selectedRange()
            guard view.isEditable, (view.string as NSString).substring(with: range) == original else { return false }
            view.breakUndoCoalescing(); view.insertText(new, replacementRange: range); view.breakUndoCoalescing()
            return true
        }
        guard isOn, let app = spot.app, !app.isTerminated, let element = spot.element else { return false }
        // The app needs a moment to get the keyboard back from the bar.
        try? await Task.sleep(for: .milliseconds(150))
        let isWeb = Self.isWebBased(app)
        let result = await Task.detached { () -> Bool? in
            guard Self.text(element) == original else { return false }
            guard !isWeb, Self.isSettable(element, kAXSelectedTextAttribute) else { return nil }
            guard AXUIElementSetAttributeValue(element.ref, kAXSelectedTextAttribute as CFString, new as CFString) == .success else { return nil }
            // Some apps say yes but do nothing.
            for _ in 0..<8 {
                try? await Task.sleep(for: .milliseconds(60))
                if Self.text(element) != original { return true }
            }
            return nil
        }.value
        if let result { return result }
        // Pasting works nearly everywhere else, as long as that app is still in front.
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else { return false }
        await Clipboard.shared.lend(new) {
            for isDown in [true, false] {
                // 9 is V.
                let key = CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: 9, keyDown: isDown)
                key?.flags = .maskCommand
                key?.postToPid(app.processIdentifier)
            }
        }
        return true
    }
    /// Kept by whoever is about to close the bar, which forgets it.
    var current: Any? { spot }

    // MARK: Asking other apps

    nonisolated private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var found: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &found) == .success ? found : nil
    }

    nonisolated private static func focused(_ pid: pid_t, wait: Float) -> Element? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, wait)
        guard let found = value(app, kAXFocusedUIElementAttribute), CFGetTypeID(found) == AXUIElementGetTypeID() else { return nil }
        return Element(ref: found as! AXUIElement)
    }

    /// Never from a password box.
    nonisolated private static func text(_ element: Element) -> String? {
        AXUIElementSetMessagingTimeout(element.ref, 0.5)
        guard value(element.ref, kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole, let text = value(element.ref, kAXSelectedTextAttribute) as? String else { return nil }
        return text.contains { !$0.isWhitespace } ? text : nil
    }

    nonisolated private static func isSettable(_ element: Element, _ name: String) -> Bool {
        var can: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(element.ref, name as CFString, &can) == .success && can.boolValue
    }

    nonisolated private static func canEdit(_ element: Element) -> Bool {
        if isSettable(element, kAXValueAttribute) { return true }
        return isSettable(element, kAXSelectedTextAttribute) && [kAXTextAreaRole, kAXTextFieldRole, kAXComboBoxRole].contains(value(element.ref, kAXRoleAttribute) as? String ?? "")
    }

    private static let webBrowsers: Set<String> = ["com.google.chrome", "com.microsoft.edgemac", "com.brave.browser", "com.vivaldi.vivaldi", "company.thebrowser.browser", "com.operasoftware.opera", "org.chromium.chromium"]
    private static func isWebBased(_ app: NSRunningApplication) -> Bool {
        if webBrowsers.contains(app.bundleIdentifier?.lowercased() ?? "") { return true }
        guard let url = app.bundleURL else { return false }
        return FileManager.default.fileExists(atPath: url.appending(path: "Contents/Frameworks/Electron Framework.framework").path)
    }
}
