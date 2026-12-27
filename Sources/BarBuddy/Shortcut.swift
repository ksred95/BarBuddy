import AppKit
import Carbon.HIToolbox

struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    /// Carbon modifier flags.
    var modifiers: UInt32
    var keyName: String

    static let optionSpace = Shortcut(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey), keyName: "Space")
    static let controlSpace = Shortcut(keyCode: UInt32(kVK_Space), modifiers: UInt32(controlKey), keyName: "Space")

    static let commandSpace = Shortcut(keyCode: UInt32(kVK_Space), modifiers: UInt32(cmdKey), keyName: "Space")

    func isSameKeys(_ other: Shortcut?) -> Bool { keyCode == other?.keyCode && modifiers == other?.modifiers }

    init(keyCode: UInt32, modifiers: UInt32, keyName: String) {
        self.keyCode = keyCode; self.modifiers = modifiers; self.keyName = keyName
    }

    /// Nil unless the key is held with Control, Option or Command.
    init?(_ event: NSEvent) {
        var flags = 0
        if event.modifierFlags.contains(.control) { flags |= controlKey }
        if event.modifierFlags.contains(.option) { flags |= optionKey }
        if event.modifierFlags.contains(.command) { flags |= cmdKey }
        guard flags != 0 else { return nil }
        if event.modifierFlags.contains(.shift) { flags |= shiftKey }
        let special: [Int: String] = [kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫",
            kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓"]
        guard let name = special[Int(event.keyCode)] ?? event.charactersIgnoringModifiers?.uppercased(), !name.isEmpty else { return nil }
        self.init(keyCode: UInt32(event.keyCode), modifiers: UInt32(flags), keyName: name)
    }

    var label: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + " " + keyName
    }

    /// True if macOS already uses this combination for something.
    var clashesWithSystem: Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let keys = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        return keys.contains {
            $0[kHISymbolicHotKeyEnabled] as? Bool == true
                && ($0[kHISymbolicHotKeyCode] as? NSNumber)?.uint32Value == keyCode
                && ($0[kHISymbolicHotKeyModifiers] as? NSNumber)?.uint32Value == modifiers
        }
    }
}

/// Listens for one shortcut anywhere on the Mac. Needs no special permission.
@MainActor
final class HotKey {
    private var ref: EventHotKeyRef?
    private let id: UInt32
    private static var actions: [UInt32: () -> Void] = [:]
    private static var isListening = false

    init(action: @escaping () -> Void) {
        id = UInt32(Self.actions.count + 1)
        Self.actions[id] = action
        guard !Self.isListening else { return }
        Self.isListening = true
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var pressed = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &pressed)
            let id = pressed.id
            MainActor.assumeIsolated { HotKey.actions[id]?() }
            return noErr
        }, 1, &type, nil, nil)
    }

    #if DEBUG
    /// Sends the same event macOS sends when the shortcut is pressed.
    func simulatePress() {
        var event: EventRef?, me = EventHotKeyID(signature: 0x43424152, id: id)
        CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &event)
        SetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &me)
        SendEventToEventTarget(event, GetApplicationEventTarget())
    }
    #endif

    /// Returns false if the shortcut could not be claimed.
    @discardableResult
    func register(_ shortcut: Shortcut?) -> Bool {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        guard let shortcut else { return true }
        return RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, EventHotKeyID(signature: 0x43424152, id: id), GetApplicationEventTarget(), 0, &ref) == noErr
    }
}
