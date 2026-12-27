#if DEBUG
import AppKit
import BarBuddyCore
import CoreLocation
import EventKit
import SwiftUI

/// Developer check: `BarBuddy --self-check <folder>` drives the real bar with key
/// presses and saves pictures of it. It never creates events or reminders.
@MainActor
enum SelfCheck {
    static var isRunning: Bool { folder != nil || notesFolder != nil || timersFolder != nil || featuresFolder != nil || aiFolder != nil || weatherFolder != nil || sportFolder != nil }
    static var folder: String? { argument("--self-check") }
    static var notesFolder: String? { argument("--self-check-notes") }

    static var weatherFolder: String? { argument("--self-check-weather") }
    static var sportFolder: String? { argument("--self-check-sport") }
    static var aiFolder: String? { argument("--self-check-ai") }
    static var featuresFolder: String? { argument("--self-check-features") }
    static var timersFolder: String? { argument("--self-check-timers") }

    private static func argument(_ name: String) -> String? {
        guard let i = CommandLine.arguments.firstIndex(of: name), i + 1 < CommandLine.arguments.count else { return nil }
        return CommandLine.arguments[i + 1]
    }

    /// macOS lets an app capture its own windows without any permission.
    static func capture(_ window: NSWindow) -> CGImage? {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        return unsafeBitCast(symbol, to: Capture.self)(.null, 8, UInt32(window.windowNumber), 1)?.takeRetainedValue()
    }

    static func run(_ panel: BarPanel, _ settings: NSWindow, into folder: String) async {
        let model = panel.model
        var failures = 0
        func check(_ name: String, _ ok: Bool) { print(ok ? "ok   " : "FAIL ", name); if !ok { failures += 1 } }
        func settle() async { try? await Task.sleep(for: .milliseconds(800)) }
        func press(_ code: UInt16, _ text: String, _ flags: NSEvent.ModifierFlags = []) {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                panel.sendEvent(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: panel.windowNumber,
                    context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!)
            }
        }
        func type(_ text: String) { for c in text { press(0, String(c)) } }
        func snap(_ window: NSWindow, _ name: String) {
            guard let image = capture(window) else { print("no picture:", name); return }
            let rep = NSBitmapImageRep(cgImage: image)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
        }
        /// How far the bar's text sits below the middle, in points, measured from a picture.
        func middle(_ window: NSWindow) -> Double {
            let center = Double(BarPanel.margin + BarPanel.headroom) + 30 // the bar is 60 tall
            guard let image = capture(window) else { return .infinity }
            let rep = NSBitmapImageRep(cgImage: image), scale = Double(image.width) / window.frame.width
            guard let field = window.contentView?.firstSubview(of: FocusingField.self) else { return .infinity }
            let left = Int((field.convert(field.bounds, to: nil).minX + 5) * scale)
            func light(_ x: Int, _ y: Int) -> Double { Double(rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)?.brightnessComponent ?? 0) }
            let back = light(left + Int(400 * scale), Int((center - 21) * scale)) // above the words
            let rows = (Int((center - 22) * scale)..<Int((center + 22) * scale)).filter { y in (left..<left + Int(45 * scale)).contains { abs(light($0, y) - back) > 0.15 } }
            guard let top = rows.first, let bottom = rows.last else { return .infinity }
            return Double(top + bottom + 1) / 2 / scale - center
        }
        let backTab: () -> Void = { press(48, "\u{19}", .shift) }
        let tab: () -> Void = { press(48, "\t") }, esc: () -> Void = { press(53, "\u{1b}") }, enter: () -> Void = { press(36, "\r") }

        panel.toggle(); await settle()
        check("shortcut action opens the bar", panel.isVisible)
        check("ready to type", panel.firstResponder is NSTextView)
        snap(panel, "1-empty")
        type("Dinner with Mum at 6pm tmrw at McDonalds"); await settle()
        check("typing reaches the bar", model.input == "Dinner with Mum at 6pm tmrw at McDonalds")
        check("label shows the guess", model.modeName == "Auto (Calendar)")
        let field = panel.contentView?.firstSubview(of: FocusingField.self)?.currentEditor() as? NSTextView
        let place = (model.input as NSString).range(of: "McDonalds").location
        check("place is coloured in the bar", field?.textStorage?.attribute(.foregroundColor, at: place, effectiveRange: nil) as? NSColor == .systemTeal)
        check("preview reads it", model.entry?.title == "Dinner with Mum" && model.entry?.location == "McDonalds")
        snap(panel, "2-preview")
        tab(); check("Tab switches to Calendar", model.mode == .calendar)
        tab(); check("Tab switches to Reminder", model.mode == .reminder)
        for m in [EntryMode.stopwatch, .timer, .pomodoro, .calculator, .currency, .weather, .sport, .news, .apps, .ask] { tab(); check("Tab reaches \(m.name)", model.mode == m) }
        tab(); check("Tab returns to Auto", model.mode == .auto)
        backTab(); check("Shift-Tab goes back", model.mode == .ask); tab()
        esc(); await settle()
        check("first Escape clears", model.input.isEmpty && panel.isVisible)
        esc(); check("second Escape closes", !panel.isVisible)

        panel.toggle(); await settle()
        type("buy milk tomorrow"); await settle()
        check("hint for a missing time", model.entry?.hint == "Add a time, like 5pm or evening")
        snap(panel, "3-hint")
        panel.toggle(); check("shortcut action closes the bar", !panel.isVisible)
        panel.toggle(); await settle()
        check("reopens blank", model.input.isEmpty)

        type("Dinner with Mum on Friday"); enter(); await settle()
        check("asks for the missing time", model.pending == "Dinner with Mum on Friday" && model.input.isEmpty)
        snap(panel, "4-asking")
        type("evening"); await settle()
        check("answer completes it", model.entry?.missing.isEmpty == true && model.entry?.hasTime == true)
        snap(panel, "5-answered")
        esc(); esc(); check("Escape goes back to the original text", model.input == "Dinner with Mum on Friday" && model.pending == nil)
        panel.dismiss()

        // Buttons, and whichever was changed last winning
        panel.toggle(); await settle()
        type("xyz"); esc(); type("abc"); check("typing straight after Escape starts afresh", model.input == "abc"); esc()
        type("Dinner with Mum tomorrow at 6pm"); check("dots show while typing", model.isThinking); try? await Task.sleep(for: .milliseconds(300)); snap(panel, "7-dots"); await settle()
        check("dots stop", !model.isThinking)
        model.setRepeat(.init(.week)); model.setAlert(30); model.notesText = "Bring cake"
        model.moveStart(to: model.editorTimes.start.addingTimeInterval(86400))
        check("buttons change the entry", model.entry?.details(model.settings).contains("Every week · 30 min before") == true && model.entry?.notes == "Bring cake")
        let moved = model.entry?.start
        type(" with cake"); check("button values survive more typing", model.entry?.start == moved)
        model.input = "Dinner with Mum tomorrow at 7pm with cake"; await settle(); check("retyping the time beats the button", model.entry?.start != moved)
        model.toggle(.times); await settle(); snap(panel, "8-times"); model.closePanel(); await settle()
        check("keyboard returns to the bar", model.fieldHasKeyboard())
        esc(); check("clearing forgets the buttons", model.entry == nil); type("Dinner"); check("nothing carried over", model.entry?.notes == nil && model.entry?.repeats == nil)
        esc()

        type("buy milk tomorrow urgent"); await settle()
        check("reminder label and priority", model.modeName == "Auto (Reminder)" && model.entry?.priority == .high)
        snap(panel, "9-reminder"); esc()

        // Removing details
        type("Lunch with Sam tomorrow 1pm at Costa every week, remind me 30 mins before")
        model.remove(.place)
        check("x removes a place and its words", model.entry?.location == nil && model.input == "Lunch with Sam tomorrow 1pm every week, remind me 30 mins before")
        model.remove(.alert); model.remove(.repeats)
        check("x removes an alert and a repeat", model.entry?.alertMinutes == nil && model.entry?.repeats == nil && model.input == "Lunch with Sam tomorrow 1pm")
        model.notesText = "Hello"; model.remove(.notes); check("x removes something set with a button", model.entry?.notes == nil)
        await settle(); type("!"); check("typing carries on at the end", model.input == "Lunch with Sam tomorrow 1pm!")
        model.remove(.when); check("x removes the date", model.entry?.start == nil && model.input.hasPrefix("Lunch with Sam"))
        esc()

        // Text must sit in the middle of the bar in every font, after switching live
        let chosen = Preferences.shared.font; model.choose(.auto)
        for font in BarFont.allCases {
            Preferences.shared.font = font; await settle()
            let empty = middle(panel); type("What") // the placeholder's first letters, as some are taller than others
            try? await Task.sleep(for: .milliseconds(200))
            let typed = middle(panel); esc()
            print(String(format: "       %@: placeholder %+.1f, typed %+.1f points from the middle", font.name, empty, typed))
            check("\(font.name) is centred", abs(empty) < 2 && abs(typed) < 2 && abs(empty - typed) < 1)
        }
        Preferences.shared.font = chosen; await settle()

        for font in BarFont.allCases { check("font \(font.name) is available", font == .system || font.nsFont(20) != BarFont.system.nsFont(20)) }

        // Places need the internet, and use a landmark
        type("Lunch with Sam tomorrow 1pm at Trafalgar Square")
        for _ in 0..<20 where !model.suggestions.contains(where: { $0.id.hasPrefix("map") }) { try? await Task.sleep(for: .milliseconds(250)) }
        check("Maps suggests places", model.suggestions.contains { $0.id.hasPrefix("map") })
        await settle(); snap(panel, "10-places")
        press(125, "\u{F701}"); check("Down selects a suggestion", model.selectedSuggestion == 0)
        enter()
        for _ in 0..<20 where model.draft?.place?.location == nil { try? await Task.sleep(for: .milliseconds(250)) }
        check("picked place has a map position", model.draft?.place?.location != nil)
        check("Return picked, not created", model.created == nil && model.entry?.title == "Lunch with Sam")
        if let draft = model.draft, let event = ItemStore.shared.makeItem(draft, leaving: false) as? EKEvent {
            check("event carries the map position", event.structuredLocation?.geoLocation != nil)
        } else { check("event builds", false) }
        await settle(); snap(panel, "11-picked"); esc()

        // Nearest first, pretending to be in the middle of Bedford
        Whereabouts.shared.pretend(CLLocation(latitude: 52.1360, longitude: -0.4667))
        type("Lunch with Sam tomorrow 1pm at mcdonalds")
        for _ in 0..<24 where !model.suggestions.contains(where: { $0.distance != nil }) { try? await Task.sleep(for: .milliseconds(250)) }
        await settle()
        for s in model.suggestions { print("      ", s.title, "|", s.subtitle, "|", s.distance ?? "-") }
        let metres: [Double] = model.suggestions.compactMap {
            guard case .nearby(let a, let b) = $0.source else { return nil }
            return CLLocation(latitude: a, longitude: b).distance(from: Whereabouts.shared.location!)
        }
        check("nearby places come first, closest at the top", model.suggestions.first?.distance != nil && metres.count > 1 && metres == metres.sorted() && metres[0] < 5000)
        snap(panel, "14-nearby")
        if let first = model.suggestions.first { model.pick(first); await settle(); check("nearby pick keeps its position", model.draft?.place?.location != nil) }
        esc()
        type("post letter tomorrow at 3pm urgent every week until 1 March, remind me 10 mins before"); await settle()
        if let draft = model.draft, let r = ItemStore.shared.makeItem(draft, leaving: false) as? EKReminder {
            check("reminder carries every detail", r.priority == 1 && r.alarms?.count == 2 && r.recurrenceRules?.first?.recurrenceEnd != nil && r.dueDateComponents?.hour == 15)
        } else { check("reminder builds", false) }
        snap(panel, "12-full"); panel.appearance = NSAppearance(named: .aqua); await settle(); snap(panel, "13-light"); panel.appearance = nil; esc(); panel.dismiss()

        settings.orderFrontRegardless(); await settle()
        snap(settings, "6-settings")
        let store = RateStore.shared
        store.file = FileManager.default.temporaryDirectory.appending(path: "BarBuddyRates-\(UUID().uuidString).json")
        await store.refresh(force: true)
        check("fetches today's real exchange rates", !store.hasFailed && Currency.official.allSatisfy { store.rates?.perEuro[$0.code] != nil })
        print("       \(store.note)"); try? FileManager.default.removeItem(at: store.file)
        print(failures == 0 ? "All bar checks passed" : "\(failures) checks failed")
        exit(failures == 0 ? 0 : 1)
    }
}
#endif
