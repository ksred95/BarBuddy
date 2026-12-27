import ApplicationServices
import BarBuddyCore
import Foundation

/// Reads the words in another app's front window through Accessibility, the permission already used for highlighted text.
/// No picture is taken. Must run away from the main thread, and never on BarBuddy's own windows.
enum WindowReader {
    /// `isPart` is when there wasn't time to read it all.
    struct Found: Sendable { var text: String, isCut: Bool, body: String, isPart: Bool }

    static func read(_ pid: pid_t, needsWaking: Bool) async -> Found? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        if needsWaking, AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue) != .success {
            AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }
        // Chrome and apps built on it need a moment before they describe a page.
        for _ in 0..<(needsWaking ? 6 : 1) {
            if let window = window(of: app) {
                let limit = Limit()
                let found = words(window, limit)
                if let found, !needsWaking || found.text.count > 200 { return found }
            }
            if needsWaking { try? await Task.sleep(for: .milliseconds(250)) }
            if Task.isCancelled { return nil }
        }
        guard needsWaking, let window = window(of: app) else { return nil }
        return words(window, Limit())
    }
    private static func words(_ window: AXUIElement, _ limit: Limit) -> Found? {
        WindowText.read(part(window, limit, 0), title: value(window, kAXTitleAttribute) as? String).map { Found(text: $0.text, isCut: $0.isCut, body: $0.body, isPart: limit.isReached) }
    }

    private final class Limit { var parts = 6000; let end = Date().addingTimeInterval(2.5); var isReached: Bool { parts <= 0 || Date() > end } }

    private static func window(of app: AXUIElement) -> AXUIElement? {
        for name in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            if let found = value(app, name), CFGetTypeID(found) == AXUIElementGetTypeID() { return (found as! AXUIElement) }
        }
        return (value(app, kAXWindowsAttribute) as? [AXUIElement])?.first
    }

    private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var found: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &found) == .success ? found : nil
    }

    private static func part(_ element: AXUIElement, _ limit: Limit, _ depth: Int) -> WindowPart {
        limit.parts -= 1
        var found: CFArray?
        let names = [kAXRoleAttribute, kAXSubroleAttribute, kAXChildrenAttribute] as CFArray
        guard AXUIElementCopyMultipleAttributeValues(element, names, [], &found) == .success, let bits = found as? [Any], bits.count == 3 else { return WindowPart("") }
        let role = bits[0] as? String ?? "", subrole = bits[1] as? String
        // Nothing is ever read from a password box.
        if WindowText.skipped.contains(role) || subrole == kAXSecureTextFieldSubrole as String { return WindowPart(role, subrole: subrole) }
        let holdsText = ["AXStaticText", "AXTextArea", "AXHeading", "AXLink"].contains(role)
        let text = holdsText ? value(element, kAXValueAttribute) as? String ?? (role == "AXStaticText" ? nil : value(element, kAXTitleAttribute) as? String) : nil
        if role == "AXTextArea" { return WindowPart(role, subrole: subrole, text: text) }
        var inside = bits[2] as? [AXUIElement] ?? []
        // Long lists, such as an inbox, would use up all the time. What's showing is enough.
        if ["AXTable", "AXOutline", "AXList"].contains(role), inside.count > 60 { inside = (value(element, kAXVisibleRowsAttribute) ?? value(element, kAXVisibleChildrenAttribute)) as? [AXUIElement] ?? Array(inside.suffix(60)) }
        var children: [WindowPart] = []
        if depth < 80 { for child in inside { if limit.isReached { break }; children.append(part(child, limit, depth + 1)) } }
        return WindowPart(role, subrole: subrole, text: text, children)
    }
}
