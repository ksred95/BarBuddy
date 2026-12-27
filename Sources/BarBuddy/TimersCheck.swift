#if DEBUG
import AppKit
import BarBuddyCore
import SwiftUI

private final class ClickHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Developer check: `BarBuddy --self-check-timers <folder>` drives real timers with
/// real clicks inside its own windows, on a pretend clock, without making a sound.
extension SelfCheck {
    static func runTimers(_ bar: BarPanel, _ settings: NSWindow, _ settingsModel: SettingsModel, into folder: String) async {
        setvbuf(stdout, nil, _IOLBF, 0) // So that nothing is lost if it is stopped early.
        var failures = 0
        func check(_ name: String, _ ok: Bool) { print(ok ? "ok   " : "FAIL ", name); if !ok { failures += 1 } }
        func settle(_ ms: Int = 450) async { try? await Task.sleep(for: .milliseconds(ms)) }
        func snap(_ window: NSWindow, _ name: String) {
            guard let image = capture(window) else { print("no picture:", name); return }
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
        }
        let center = TimerCenter.shared, prefs = Preferences.shared, model = bar.model
        let kept = (prefs.pillScales, prefs.workSeconds, prefs.restSeconds, prefs.timerSeconds, prefs.stopwatchStartsAtOnce, prefs.timerSounds)
        // The size the button positions below were measured at.
        let designed = Dictionary(uniqueKeysWithValues: TimerKind.allCases.map { ($0.rawValue, 1 / Preferences.normalPill) })
        prefs.pillScales = designed; prefs.workSeconds = 1500; prefs.restSeconds = 300; prefs.timerSeconds = 300; prefs.stopwatchStartsAtOnce = false; prefs.timerSounds = true

        var clock = 1000.0
        TimerCenter.now = { clock }
        var pointer = NSPoint(x: -5000, y: -5000)
        PillPanel.pointer = { pointer }
        func send(_ type: NSEvent.EventType, _ p: PillPanel, _ x: CGFloat, _ fromTop: CGFloat) {
            let at = NSPoint(x: x, y: p.frame.height - fromTop)
            pointer = p.convertPoint(toScreen: at)
            p.sendEvent(NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: p.windowNumber,
                                           context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!)
        }
        func click(_ p: PillPanel, _ x: CGFloat, _ fromTop: CGFloat) async { send(.leftMouseDown, p, x, fromTop); await settle(60); send(.leftMouseUp, p, x, fromTop); await settle() }
        // Where the buttons are at normal size, from the right.
        func lapX(_ p: PillPanel) -> CGFloat { p.frame.width - 29.5 }
        func pauseX(_ p: PillPanel) -> CGFloat { p.frame.width - 65.5 }

        // Stopwatch
        center.open(.stopwatch); await settle(1050)
        guard let sw = center.panels.first else { print("FAIL  no stopwatch"); exit(1) }
        let area = sw.screen!.visibleFrame
        check("opens at the top right", abs(sw.frame.maxX - area.maxX) < 30 && abs(sw.frame.maxY - area.maxY) < 30)
        check("above every other window", sw.level == .screenSaver && sw.collectionBehavior.contains([.canJoinAllSpaces, .fullScreenAuxiliary]))
        check("leaves the keyboard alone", !sw.wantsKeyboard)
        snap(sw, "t1-stopwatch-new")
        await click(sw, pauseX(sw), 30)
        check("the start button starts it", sw.pill.isRunning)
        clock += 41.27; await settle(150)
        check("it counts", sw.pill.time == "00:41.27")
        let top = sw.frame.maxY, right = sw.frame.maxX, height = sw.frame.height
        await click(sw, lapX(sw), 30); clock += 38.75; await click(sw, lapX(sw), 30); clock += 45.1; await click(sw, lapX(sw), 30)
        check("laps and deltas", sw.pill.stopwatch.laps.map { TimeText.stopwatch($0.time) + ($0.delta.map(TimeText.delta) ?? "") } == ["00:41.27", "00:38.75−2.52", "00:45.10+6.35"])
        check("grows downwards", sw.frame.height > height + 50 && abs(sw.frame.maxY - top) < 1 && abs(sw.frame.maxX - right) < 1)
        snap(sw, "t2-laps")
        send(.leftMouseDown, sw, 40, 30)
        let from = sw.frame.origin, held = pointer
        for i in 1...10 {
            pointer = NSPoint(x: held.x - CGFloat(i) * 20, y: held.y - CGFloat(i) * 10)
            sw.sendEvent(NSEvent.mouseEvent(with: .leftMouseDragged, location: .init(x: 40, y: 20), modifierFlags: [], timestamp: 0, windowNumber: sw.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        }
        send(.leftMouseUp, sw, 40, 30)
        check("drags", sw.frame.origin == NSPoint(x: from.x - 200, y: from.y - 100))
        let x = pauseX(sw)
        send(.leftMouseDown, sw, x, 30); await settle(60)
        pointer.x -= 60
        sw.sendEvent(NSEvent.mouseEvent(with: .leftMouseDragged, location: .init(x: x, y: 20), modifierFlags: [], timestamp: 0, windowNumber: sw.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        send(.leftMouseUp, sw, x, 30); await settle()
        check("dragging by a button moves it without pressing the button", sw.pill.isRunning && abs(sw.frame.origin.x - (from.x - 260)) < 1)
        await click(sw, pauseX(sw), 30)
        let paused = sw.pill.time; clock += 10; sw.pill.update()
        check("pauses", !sw.pill.isRunning && sw.pill.time == paused)
        await click(sw, 40, 24)
        check("clicking a paused time changes it", sw.pill.isSettingUp)
        snap(sw, "t3-stopwatch-edit")
        sw.pill.minutes = 90; sw.pill.toggle(); await settle(100)
        check("a typed 90 minutes becomes 1:30", sw.pill.time.hasPrefix("1:30:05"))
        sw.pill.toggle(); await settle(); await click(sw, lapX(sw), 30)
        check("reset clears time and laps", sw.pill.time == "00:00.00" && sw.pill.stopwatch.laps.isEmpty)
        check("shrinks again", abs(sw.frame.height - height) < 1)
        center.open(.stopwatch); await settle(100)
        check("only one stopwatch, which flashes", center.panels.count == 1 && sw.pill.isFlashing)
        clock += 3; await settle(250); check("the flash ends", !sw.pill.isFlashing)
        sw.pill.isHovering = true; await settle(); snap(sw, "t4-close-button")
        for _ in 0..<12 { if !sw.pill.isRunning { sw.pill.toggle() }; clock += 5; sw.pill.lapOrReset() }
        await settle(); snap(sw, "t5-many-laps")
        check("many laps scroll instead of filling the screen", sw.frame.height < 260)
        sw.pill.isHovering = true; await settle(); await click(sw, 11, 11)
        check("x closes it", center.panels.isEmpty && !sw.isVisible)

        // Pomodoro
        center.open(.pomodoro); await settle(1050)
        guard let po = center.panels.first else { print("FAIL  no pomodoro"); exit(1) }
        check("offers both times first", po.pill.isSettingUp && !po.pill.isRunning && po.wantsKeyboard && !po.canBecomeKey)
        snap(po, "t6-pomodoro-setup")
        let plus = po.frame.width - 7 - 14 - 37.7 - 14 - 10.5
        await click(po, plus, 31.5)
        check("+ adds a minute", po.pill.work == 26 * 60)
        send(.leftMouseDown, po, plus, 31.5); try? await Task.sleep(for: .milliseconds(1500)); send(.leftMouseUp, po, plus, 31.5)
        let after = po.pill.work / 60; await settle(); let soon = po.pill.work / 60; await settle()
        print("       held for 1.5 seconds: 26 to \(after) minutes, then \(soon) and \(po.pill.work / 60) after letting go")
        check("holding + climbs steadily, and stops when let go", (31...37).contains(after) && po.pill.work / 60 == after)
        po.pill.work = 1500; po.pill.rest = 300
        po.pill.toggle(); await settle()
        check("work starts", po.pill.isRunning && po.pill.label == "Work" && po.pill.time == "25:00" && !po.wantsKeyboard)
        snap(po, "t7-work")
        clock += 1494; await settle(200); check("no flash with 6 seconds left", !po.pill.isFlashing)
        clock += 1.5; await settle(200); check("flashes for the last 5 seconds", po.pill.isFlashing)
        await settle(300); snap(po, "t8-flash")
        clock += 5; await settle(250)
        check("rest follows, with a sparkle", po.pill.label == "Rest" && po.pill.isRunning && center.played.last == .sparkle && center.played.count == 1)
        clock += 301; await settle(250)
        check("then work again, with a double beep", po.pill.label == "Work" && center.played.last == .doubleBeep && center.played.count == 2)
        po.pill.toggle(); po.pill.edit(); po.pill.cancelSetUp(); await settle(100)
        check("cancelling a change keeps the time", !po.pill.isSettingUp && !po.pill.isRunning && ["24:59", "25:00"].contains(po.pill.time))
        center.open(.pomodoro); check("only one Pomodoro", center.panels.count == 1)

        // Timers
        center.open(.timer); await settle(1050); let t1 = center.panels.last!
        snap(t1, "t9-timer-setup")
        t1.pill.name = "Pasta"; t1.pill.hours = 0; t1.pill.minutes = 8; t1.pill.seconds = 30; t1.pill.toggle(); await settle()
        snap(t1, "t10-timer-named")
        center.start(TimerPhrase.read("timer 10 minutes")!); center.open(.timer); await settle(1050)
        check("many timers at once, none overlapping", center.panels.count == 4 && !center.panels.indices.contains { i in center.panels.indices.contains { $0 != i && center.panels[$0].frame.intersects(center.panels[i].frame) } })
        let t2 = center.panels[2]
        check("no name shows nothing", t2.pill.label.isEmpty && t2.pill.isRunning && t2.pill.time == "10:00"); snap(t2, "t11-timer-plain")
        clock += 510.05; await settle(250)
        check("a finished timer flashes and sparkles", t1.pill.isDone && t1.pill.isFlashing && t1.pill.time == "0:00" && center.played.last == .sparkle && center.played.count == 3)
        await settle(300); snap(t1, "t12-timer-done")
        clock += 6; await settle(250); check("the border stops flashing", !t1.pill.isFlashing)
        t1.pill.toggle(); check("it can be started again", t1.pill.isRunning && t1.pill.time == "8:30")
        prefs.timerSounds = false; clock += 511; await settle(250); check("sounds can be turned off", center.played.count == 3 && t1.pill.isDone); prefs.timerSounds = true
        prefs.pillScales = ["timer": 2]; await settle(); snap(t1, "t13-timer-large")
        check("size setting changes the window", t1.frame.height > 100); prefs.pillScales = designed
        for p in center.panels { p.pill.close() }
        check("all closed", center.panels.isEmpty)

        // The orange that's really drawn on the border, not just whether it should be
        func orange(_ p: PillPanel) -> Double {
            guard let image = capture(p) else { return -1 }
            let rep = NSBitmapImageRep(cgImage: image), scale = CGFloat(image.width) / p.frame.width
            return (6...10).compactMap { y in rep.colorAt(x: image.width / 2, y: Int(CGFloat(y) * scale))?.usingColorSpace(.sRGB).map { Double($0.redComponent - $0.blueComponent) * Double($0.alphaComponent) } }.max() ?? -1
        }
        func brightest(_ p: PillPanel) async -> Double { var most = -1.0; for _ in 0..<12 { most = max(most, orange(p)); await settle(80) }; return most }
        center.start(TimerPhrase.read("pomo 20s 20s")!); await settle(1050); let round = center.panels.last!
        var lit: [Double] = [], dark: [Double] = []
        for _ in 0..<6 { dark.append(orange(round)); clock += 17; await settle(200); lit.append(await brightest(round)); clock += 4; await settle(250) }
        print("       six rounds, lit:", lit.map { String(format: "%.2f", $0) }, "dark:", dark.map { String(format: "%.2f", $0) })
        check("every round of a Pomodoro glows, work and rest", lit.allSatisfy { $0 > 0.5 } && dark.allSatisfy { $0 < 0.2 }); round.pill.close()
        // In real time, from different ways of starting
        let started = ProcessInfo.processInfo.systemUptime, base = clock
        TimerCenter.now = { base + ProcessInfo.processInfo.systemUptime - started }
        center.start(TimerPhrase.read("timer 8 seconds")!); let typed = center.panels.last!
        center.open(.timer); let clicked = center.panels.last!; clicked.pill.hours = 0; clicked.pill.minutes = 0; clicked.pill.seconds = 8; clicked.pill.toggle()
        center.start(TimerPhrase.read("pomo 8s 8s")!); let pomo = center.panels.last!
        for (name, p) in [("typed timer", typed), ("clicked timer", clicked), ("Pomodoro", pomo)] { print("       \(name) starts at", p.pill.time) }
        var seen: [String: Double] = [:], early = 0.0
        while ProcessInfo.processInfo.systemUptime - started < 7.8 {
            for (name, p) in [("typed timer", typed), ("clicked timer", clicked), ("Pomodoro", pomo)] {
                let shown = p.pill.time, level = orange(p)
                if ["0:05", "0:04", "0:03", "0:02", "0:01"].contains(shown) { seen[name + " " + shown] = max(seen[name + " " + shown] ?? 0, level) } else if ["0:08", "0:07"].contains(shown), p.pill.hasStarted { early = max(early, level) }
            }
            await settle(40)
        }
        print("       in real time:", seen.sorted { $0.key < $1.key }.map { "\($0.key) \(String(format: "%.2f", $0.value))" }.joined(separator: ", "))
        check("every kind glows in each of its last 5 seconds", seen.count == 15 && seen.values.allSatisfy { $0 > 0.5 }); check("and not before", early < 0.2)
        await settle(400); clicked.pill.toggle(); await settle(3500); clicked.pill.toggle(); clicked.pill.toggle(); check("pausing and resuming keeps it", await brightest(clicked) > 0.5)
        for p in center.panels { p.pill.close() }; TimerCenter.now = { clock }

        // Typing into the bar
        func press(_ code: UInt16, _ text: String) {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                bar.sendEvent(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: bar.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!)
            }
        }
        func type(_ text: String) { for c in text { press(0, String(c)) } }
        let tab = { press(48, "\t") }, esc = { press(53, "\u{1b}") }, enter = { press(36, "\r") }
        /// How far the bar, as drawn, is from the middle of the screen. The window being centred isn't enough.
        func offCentre() -> CGFloat {
            guard let image = capture(bar), let screen = bar.screen else { return .infinity }
            let picture = NSBitmapImageRep(cgImage: image), dots = CGFloat(picture.pixelsWide) / bar.frame.width, row = Int((BarPanel.margin + BarPanel.headroom + 30) * dots)
            guard let left = (0..<picture.pixelsWide).first(where: { (picture.colorAt(x: $0, y: row)?.alphaComponent ?? 0) > 0.8 }) else { return .infinity }
            return bar.frame.minX + CGFloat(left) / dots + BarPanel.barWidth / 2 - screen.visibleFrame.midX
        }
        bar.toggle(); await settle(1050); snap(bar, "b1-buttons")
        let plain = offCentre(); model.stackIsOpen = true; await settle(500); let spread = offCentre(); model.stackIsOpen = false
        model.toggleModes(); await settle(500); let listed = offCentre(); model.toggleModes(); await settle(500)
        print("       from the middle of the screen: \(plain) at rest, \(spread) with the buttons spread out, \(listed) with the list open")
        check("the bar itself is centred, and stays put", [plain, spread, listed].allSatisfy { abs($0) <= 1 })
        model.hoverGear(true); await settle(200); check("no settings label at first", !model.showsGearLabel)
        await settle(600); check("then it appears", model.showsGearLabel); snap(bar, "b8-gear")
        model.hoverGear(false); check("and goes when the pointer leaves", !model.showsGearLabel)
        model.hoverBlur(true); await settle(200); check("no blur label at first", !model.showsBlurLabel); await settle(700)
        check("then the blur button says what it does", model.showsBlurLabel); snap(bar, "b8-blur"); model.hoverBlur(false); check("and that goes too", !model.showsBlurLabel); await settle(300)
        model.hoverGear(true); model.hoverGear(false); await settle(600); check("a quick pass never shows it", !model.showsGearLabel)
        type("pasta timer 8 minutes"); await settle(900)
        model.hoverGear(true); await settle(800); snap(bar, "b9-gear-box"); model.hoverGear(false)
        print("       typed:", model.input, "| timer:", model.timer.map { "\($0.name ?? "-") \($0.seconds ?? 0)" } ?? "none", "|", model.modeName, "| draft:", model.draft != nil, model.entry?.title ?? "-")
        check("label shows a timer", model.modeName == "Auto (Timer)" && model.timer?.name == "Pasta" && model.draft == nil)
        snap(bar, "b2-timer")
        tab(); check("Tab can overrule it", model.mode == .calendar && model.timer == nil && model.entry != nil)
        model.choose(.auto)
        enter(); await settle()
        check("Return starts it and closes the bar", !bar.isVisible && center.panels.count == 1 && center.panels[0].pill.isRunning && center.panels[0].pill.label == "Pasta" && center.panels[0].pill.time == "8:00")
        bar.toggle(); await settle(200)
        type("meeting for 30 minutes"); check("a maybe stays with Auto's first guess", model.timer == nil && model.entry != nil)
        model.clear(); await settle(200); type("set an alarm for 10 mins"); await settle(700); check("an alarm for 10 minutes is a timer", model.timer?.seconds == 600 && model.entry == nil); snap(bar, "b8-alarm-length")
        do {
            let soon = Date().addingTimeInterval(2 * 3600), c = Calendar.current.dateComponents([.hour, .minute], from: soon)
            model.clear(); await settle(200); type(String(format: "set an alarm for %02d:%02d", c.hour!, c.minute!)); await settle(700)
            check("an alarm for a time counts down to it", model.timer?.target.map { abs($0.timeIntervalSince(soon)) < 61 } == true && abs((model.timer?.seconds ?? 0) - 7200) < 62); snap(bar, "b9-alarm-time")
        }
        model.clear(); await settle(200); type("pomo 5s 3s"); print("       typed:", model.input, "| read as", model.timer.map { "\($0.kind) \($0.seconds ?? 0) \($0.rest ?? 0)" } ?? "nothing", "|", model.modeName); check("pomo 5s 3s is a Pomodoro", model.timer?.kind == .pomodoro && model.timer?.seconds == 5 && model.timer?.rest == 3 && model.modeName == "Auto (Pomodoro)")
        model.clear(); await settle(200); type("tea for 5 minutes"); model.choose(.timer); check("but choosing Timer reads it as one", model.timer?.seconds == 300 && model.timer?.name == "Tea" && model.draft == nil)
        model.choose(.auto); esc()

        // The list of modes
        model.toggleModes(); await settle(); snap(bar, "b5-modes")
        check("the list's rows have arrived", model.hasArrived)
        press(125, "\u{F701}"); press(125, "\u{F701}"); check("arrows move through the list", model.isChoosingMode && model.highlightedMode == .reminder)
        enter(); check("Return picks a mode without making anything", model.mode == .reminder && !model.isChoosingMode && bar.isVisible)
        model.toggleModes(); esc(); check("Escape closes only the list", !model.isChoosingMode && bar.isVisible)
        model.toggleModes(); type("a"); check("typing closes the list and isn't lost", !model.isChoosingMode && model.input == "a"); esc()
        model.choose(.stopwatch); await settle(); snap(bar, "b6-stopwatch-mode"); check("an empty stopwatch mode is ready to start", model.timer?.kind == .stopwatch)
        model.choose(.auto)
        model.stackIsOpen = true; model.hoveredButton = .timer(.timer); await settle(); snap(bar, "b7-stack-open"); model.stackIsOpen = false; model.hoveredButton = nil
        let screen = bar.screen!.visibleFrame
        check("the bar is where it always was", abs(bar.frame.maxY - BarPanel.margin - BarPanel.headroom - (screen.maxY - screen.height * 0.2 - 24)) < 1)
        check("the window is centred", abs(bar.frame.minX + BarPanel.margin + BarPanel.barWidth / 2 - screen.midX) < 1)
        // Closed in the middle of things, to see that none of it shows next time.
        model.choose(.stopwatch); model.stackIsOpen = true; await settle(700); bar.dismiss()

        // Opening animations
        let entrance = prefs.entrance
        for (style, below) in [(Entrance.drop, false), (.rise, true)] {
            prefs.entrance = style; bar.toggle(); try? await Task.sleep(for: .milliseconds(40))
            // Layers in a window count upwards, so below is negative.
            let y = bar.contentView?.layer?.presentation()?.transform.m42 ?? 0, up = bar.contentView?.layer?.superlayer?.contentsAreFlipped() == true ? -y : y
            check("\(style.name) comes from \(below ? "below" : "above")", below ? up < -20 : up > 20); bar.dismiss()
        }
        for style in Entrance.allCases {
            prefs.entrance = style; bar.toggle()
            type("hi"); check("\(style.name): typing works from the first moment", model.input == "hi")
            for n in 1...6 { try? await Task.sleep(for: .milliseconds(45)); snap(bar, "e-\(style.rawValue)\(n)") }
            await settle(max(100, Int(style.length * 1000) - 270 + 120))
            check("\(style.name): ends in place", bar.alphaValue == 1 && bar.contentView?.layer?.presentation().map { abs($0.transform.m11 - 1) < 0.002 && abs($0.transform.m42) < 0.5 } != false)
            bar.dismiss(); check("\(style.name): nothing is left for next time", model.input.isEmpty && model.draft == nil)
        }
        prefs.entrance = entrance

        // New pills pop in
        center.start(TimerPhrase.read("pasta timer 8 minutes")!); let popped = center.panels.last!
        check("a new pill pops in, already counting", popped.pop?.isPlaying == true && popped.pill.isRunning)
        for n in 1...8 { try? await Task.sleep(for: .milliseconds(45)); if let stage = popped.pop?.stage { snap(stage, "p-timer\(n)") } }
        await settle(1200); check("and ends as the real pill", popped.pop?.isPlaying == false && popped.pop?.stage == nil && popped.alphaValue == 1); snap(popped, "p-timer9")
        popped.pill.close()
        center.open(.pomodoro); let half = center.panels.last!; await settle(250)
        if let stage = half.pop?.stage { snap(stage, "p-setup1") }
        half.pill.toggle(); await settle(100)
        check("starting it straight away shows the real pill", half.pop?.isPlaying == false && half.alphaValue == 1); half.pill.close(); await settle(300)
        center.open(.timer); let gone = center.panels.last!; await settle(100); gone.pill.close(); await settle(400)
        check("closing one early leaves nothing behind", gone.pop?.stage == nil && !gone.isVisible)
        bar.toggle(); await settle(200)
        type("start a pomodoro 50/10"); await settle(900); check("reads a Pomodoro", model.modeName == "Auto (Pomodoro)"); snap(bar, "b3-pomodoro"); enter(); await settle()
        check("Pomodoro starts with those times", center.panels.last?.pill.time == "50:00" && center.panels.last?.pill.pomodoro.rest == 600)
        bar.toggle(); await settle(200); type("stopwatch"); await settle(900); snap(bar, "b4-stopwatch"); enter(); await settle()
        check("stopwatch starts", center.panels.last?.pill.kind == .stopwatch && center.panels.last?.pill.isRunning == true)
        bar.toggle(); await settle(200); type("timer"); enter(); await settle()
        check("a timer with no length asks for one", center.panels.last?.pill.isSettingUp == true && center.panels.count == 4)
        for p in center.panels { p.pill.close() }

        // Settings: previews, remembered positions and the Tab order
        await settle(300)
        let keptMore = (prefs.rememberedPills, prefs.pillSpots, prefs.tabOrder)
        prefs.rememberedPills = []; prefs.pillSpots = [:]; prefs.pillScales = [:]
        settingsModel.page = .timers; settings.orderFrontRegardless(); await settle(600)
        for kind in TimerKind.allCases { center.setPreview(kind, true) }
        await settle(700); snap(settings, "s1-timers")
        for kind in TimerKind.allCases { snap(center.previews[kind]!, "p-\(kind.rawValue)") }
        check("previews are real pills, but nothing is being timed", center.previews.count == 3 && center.panels.isEmpty && center.previews.values.allSatisfy { $0.isVisible && $0.level == .screenSaver })
        let shown = center.previews[.timer]!
        clock += 5; await settle(200); check("a preview doesn't count", shown.pill.time == "5:00")
        prefs.timerSeconds = 600; await settle(200); check("a preview follows the starting time", shown.pill.time == "10:00"); prefs.timerSeconds = 300
        send(.leftMouseDown, shown, 40, 30)
        let start = pointer; pointer = NSPoint(x: start.x - 500, y: start.y - 200)
        shown.sendEvent(NSEvent.mouseEvent(with: .leftMouseDragged, location: .init(x: 40, y: 20), modifierFlags: [], timestamp: 0, windowNumber: shown.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        send(.leftMouseUp, shown, 40, 30)
        let left = shown.frame
        center.hidePreviews(); await settle(); check("previews go away", center.previews.isEmpty && !shown.isVisible)
        center.open(.timer); await settle(); check("without the setting, new timers open at the top right", center.panels[0].frame.maxX > screen.maxX - 30); center.panels[0].pill.close()
        prefs.rememberedPills = ["timer"]
        center.open(.timer); await settle()
        let again = center.panels[0], corner = { (p: NSRect) in prefs.pillSpots["timer"]![2] > 0 ? p.maxX : p.minX }
        check("with it, they open where one was dragged to", abs(corner(again.frame) - corner(left)) < 1 && abs(again.frame.maxY - left.maxY) < 1)
        center.open(.timer); await settle(); check("a second one there doesn't cover the first", !center.panels[1].frame.intersects(again.frame))
        prefs.pillSpots["timer"] = [90000, 90000, 1]
        center.open(.timer); await settle(); check("a position on a missing screen is ignored", NSScreen.screens.contains { $0.frame.contains(center.panels[2].frame) })
        for p in center.panels { p.pill.close() }

        prefs.tabOrder = EntryMode.order([])
        settingsModel.page = .bar; settings.orderOut(nil)
        // A copy of Settings that takes clicks without taking the keyboard from whoever is using the Mac.
        let probe = NSPanel(contentRect: NSRect(x: 60, y: 60, width: SettingsView.size.width, height: 640), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        probe.contentView = ClickHost(rootView: SettingsView(model: settingsModel)); probe.orderFrontRegardless(); await settle(600)
        if let scroll = probe.contentView?.firstSubview(of: NSScrollView.self), let doc = scroll.documentView {
            doc.scroll(NSPoint(x: 0, y: settingsModel.orderFrame.minY - 200)); await settle()
        }
        snap(probe, "s2-order")
        let list = settingsModel.orderFrame
        func mouse(_ type: NSEvent.EventType, _ y: CGFloat) {
            probe.sendEvent(NSEvent.mouseEvent(with: type, location: NSPoint(x: list.midX, y: 640 - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: probe.windowNumber,
                                               context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!)
        }
        func dragRow(_ from: Int, to: Int) async {
            let a = list.minY + (CGFloat(from) + 0.5) * TabOrderList.row, b = list.minY + (CGFloat(to) + 0.5) * TabOrderList.row
            mouse(.leftMouseDown, a); for i in 1...12 { mouse(.leftMouseDragged, a + (b - a) * CGFloat(i) / 12); await settle(15); if i == 8, from == 5 { snap(probe, "s3-dragging") } }
            mouse(.leftMouseUp, b); await settle(400)
        }
        await dragRow(5, to: 1); check("dragging rearranges the Tab order", prefs.tabOrder == [.auto, .pomodoro, .calendar, .reminder, .stopwatch, .timer, .calculator, .currency, .weather, .sport, .news, .apps, .ask])
        await dragRow(1, to: 0); check("nothing can go above Auto", prefs.tabOrder.first == .auto && prefs.tabOrder[1] == .pomodoro)
        await dragRow(0, to: 3); check("Auto can't be moved", prefs.tabOrder.first == .auto)
        bar.toggle(); tab(); check("Tab follows the new order", model.mode == .pomodoro); bar.dismiss(); probe.orderOut(nil)
        (prefs.rememberedPills, prefs.pillSpots, prefs.tabOrder) = keptMore
        (prefs.pillScales, prefs.workSeconds, prefs.restSeconds, prefs.timerSeconds, prefs.stopwatchStartsAtOnce, prefs.timerSounds) = kept
        print(failures == 0 ? "All timer checks passed" : "\(failures) checks failed")
        exit(failures == 0 ? 0 : 1)
    }
}
#endif
