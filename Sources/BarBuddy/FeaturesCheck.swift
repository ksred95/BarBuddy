#if DEBUG
import AppKit
import BarBuddyCore
import SwiftUI

/// Developer check: `BarBuddy --self-check-features <folder>` tries the calculator, clipboard
/// history, app search and settings. It uses a pretend clipboard, history and Spotlight
/// shortcut, and opens nothing.
extension SelfCheck {
    static func runFeatures(_ bar: BarPanel, into folder: String) async {
        setvbuf(stdout, nil, _IOLBF, 0)
        var failures = 0
        func check(_ name: String, _ ok: Bool) { print(ok ? "ok   " : "FAIL ", name); if !ok { failures += 1 } }
        func settle(_ ms: Int = 450) async { try? await Task.sleep(for: .milliseconds(ms)) }
        func snap(_ window: NSWindow, _ name: String) {
            guard let image = capture(window) else { print("no picture:", name); return }
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
        }
        func press(_ code: UInt16, _ text: String, _ flags: NSEvent.ModifierFlags = []) {
            let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: bar.windowNumber, context: nil,
                                     characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!
            if flags.contains(.command), bar.performKeyEquivalent(with: e) { return }
            bar.sendEvent(e)
        }
        func type(_ text: String) { for c in text { press(0, String(c)) } }
        func click(_ x: CGFloat, _ y: CGFloat) async {
            // Measured from the top left corner of the bar.
            let at = NSPoint(x: BarPanel.margin + x, y: bar.frame.height - BarPanel.margin - BarPanel.headroom - y)
            for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                bar.sendEvent(NSEvent.mouseEvent(with: t, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: bar.windowNumber,
                                                 context: nil, eventNumber: 0, clickCount: 1, pressure: t == .leftMouseUp ? 0 : 1)!)
                await settle(40)
            }
        }
        let esc = { press(53, "\u{1b}") }, enter = { press(36, "\r") }, down = { press(125, "\u{F701}") }, up = { press(126, "\u{F700}") }
        check("the keyboard is left alone", !bar.canBecomeKey)
        let model = bar.model, prefs = Preferences.shared, clipboard = Clipboard.shared
        let keptSpots = prefs.pillSpots; defer { prefs.pillSpots = keptSpots }
        RateStore.more.fetch = { throw URLError(.notConnectedToInternet) }
        RateStore.more.file = FileManager.default.temporaryDirectory.appending(path: "BarBuddyMoreRates-\(UUID().uuidString).json")
        let kept = (prefs.sumsEnabled, prefs.timersEnabled, prefs.clipsEnabled, prefs.appsEnabled, prefs.appUses, prefs.pausesSpotlight, prefs.clipSeconds, prefs.clipLimit, prefs.clipsKeepImages, prefs.tabOrder)
        defer { (prefs.sumsEnabled, prefs.timersEnabled, prefs.clipsEnabled, prefs.appsEnabled, prefs.appUses, prefs.pausesSpotlight, prefs.clipSeconds, prefs.clipLimit, prefs.clipsKeepImages, prefs.tabOrder) = kept }
        (prefs.sumsEnabled, prefs.timersEnabled, prefs.clipsEnabled, prefs.appsEnabled, prefs.appUses, prefs.pausesSpotlight, prefs.clipSeconds, prefs.clipLimit, prefs.clipsKeepImages) = (true, true, true, false, [:], false, 7 * 86400, 200, true)
        prefs.tabOrder = EntryMode.order([])
        let keptWeather = prefs.weatherEnabled; prefs.weatherEnabled = true; defer { prefs.weatherEnabled = keptWeather }
        let keptAI = prefs.askEnabled; prefs.askEnabled = true; defer { prefs.askEnabled = keptAI }

        let place = FileManager.default.temporaryDirectory.appending(path: "BarBuddyFeatures-\(UUID().uuidString)", directoryHint: .isDirectory)
        clipboard.board = NSPasteboard.withUniqueName(); clipboard.folder = place
        var front: (name: String?, id: String?) = ("Safari", "com.apple.Safari")
        clipboard.frontApp = { front }
        clipboard.follow(true)
        var opened: [URL] = []
        model.openSum = { opened.append($0) }; AppFinder.shared.open = { opened.append($0) }

        // Calculator
        bar.present(); await settle(700)
        type("(12+34)*2.5"); await settle()
        check("a sum shows its answer", model.sum?.answer == "115" && model.modeName == "Auto (Calculator)" && model.entry == nil)
        snap(bar, "f1-sum")
        press(8, "c", .command); await settle(200)
        check("Command-C copies the answer", clipboard.board.string(forType: .string) == "115" && model.hasCopied); snap(bar, "f2-copied")
        esc(); type("6*7"); await settle(200); enter(); await settle(150); check("Return copies the answer", clipboard.board.string(forType: .string) == "42" && model.hasCopied && opened.isEmpty)
        await settle(700); check("then closes the bar", !bar.isVisible)
        bar.present(); await settle(300); type("(12+34)*2.5"); await settle(); model.openInCalculator()
        check("the Calculator button opens the finished sum", opened.last?.absoluteString == "calc://(12%2B34)*2.5" && !bar.isVisible)
        bar.present(); await settle(200)
        type("12+"); check("half a sum isn't a reminder", model.entry == nil && model.sum == nil); type("3"); check("then it's answered", model.sum?.answer == "15"); esc()
        type("123456789*987654321/7"); await settle(300); snap(bar, "f3-long"); esc()
        type("5/0"); await settle(300); snap(bar, "f4-zero"); let before = opened.count; enter(); check("nothing opens without an answer", bar.isVisible && opened.count == before); esc()
        type("25/12 dinner with Sam 7pm"); check("dates still work", model.entry?.kind == .event && model.sum == nil); esc()
        type("pomo 25/5"); check("timers still work", model.timer?.kind == .pomodoro); esc()
        prefs.sumsEnabled = false; type("5*3"); check("the calculator can be turned off", model.sum == nil); esc(); prefs.sumsEnabled = true

        // Dimming, over a small striped window instead of the whole screen
        let dimmer = ScreenDimmer.shared, keptDim = (prefs.dimsScreen, prefs.dimBlur), keptAreas = dimmer.areas
        prefs.dimsScreen = false; bar.present(); await settle(300); check("no dimming unless it's turned on", dimmer.windows.isEmpty); bar.dismiss()
        if let screen = NSScreen.main?.visibleFrame {
            let area = NSRect(x: screen.minX + 40, y: screen.minY + 40, width: 320, height: 160)
            let stripes = NSWindow(contentRect: area, styleMask: .borderless, backing: .buffered, defer: false)
            stripes.isReleasedWhenClosed = false; stripes.ignoresMouseEvents = true; stripes.level = .statusBar
            let art = NSImage(size: area.size, flipped: false) { all in
                NSColor.white.setFill(); all.fill(); NSColor.black.setFill()
                for x in stride(from: 0.0, to: all.width, by: 40) { NSRect(x: x, y: 0, width: 20, height: all.height).fill() }
                return true
            }
            stripes.contentView = NSImageView(image: art); stripes.orderFrontRegardless()
            dimmer.areas = { [area] }; prefs.dimsScreen = true
            /// The lightest point across the stripes, and how sharp their sharpest edge is.
            func look(_ name: String) -> (light: Double, edge: Double) {
                typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
                guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"), let top = NSScreen.screens.first?.frame.maxY else { return (0, 0) }
                let part = area.insetBy(dx: 60, dy: 50)
                guard let image = unsafeBitCast(symbol, to: Capture.self)(CGRect(x: part.minX, y: top - part.maxY, width: part.width, height: part.height), 1, 0, 0)?.takeRetainedValue() else { return (0, 0) }
                let rep = NSBitmapImageRep(cgImage: image)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
                let row = (0..<image.width).map { Double(rep.colorAt(x: $0, y: image.height / 2)?.usingColorSpace(.sRGB)?.brightnessComponent ?? 0) }
                let light = row.max() ?? 0, edge = zip(row, row.dropFirst(3)).map { abs($0 - $1) }.max() ?? 0
                print(String(format: "       %@: lightest %.2f, sharpest edge %.2f", name, light, edge))
                return (light, edge)
            }
            await settle(300); let clear = look("d0-clear")
            prefs.dimBlur = 0; bar.present(); await settle(600); let dim = look("d1-dim")
            let order = (CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { $0[kCGWindowNumber as String] as? Int }
            let front = order.firstIndex(of: bar.windowNumber), back = order.firstIndex(of: dimmer.windows.first?.windowNumber ?? -1)
            check("dims without blurring", dim.light < clear.light - 0.15 && dim.edge > 0.6)
            check("sits under the bar, and lets clicks through", front != nil && back != nil && front! < back! && dimmer.windows[0].ignoresMouseEvents)
            bar.dismiss(); await settle(500); check("clears when the bar closes", dimmer.windows.isEmpty && dimmer.shown == 0)
            prefs.dimBlur = 0.25; bar.present(); await settle(600); let soft = look("d2-soft")
            dimmer.setBlur(1); await settle(200); let strong = look("d3-strong")
            check("the slider makes it blurrier", ScreenDimmer.canBlur && soft.edge < dim.edge - 0.2 && strong.edge < soft.edge - 0.1)
            bar.dismiss(); await settle(600); prefs.dimBlur = 1; bar.present()
            // Steps through the fade by hand, as a busy Mac could miss the moment.
            var steps: [(light: Double, edge: Double)] = []
            for (i, part) in [0.0, 0.25, 0.5, 0.75, 1].enumerated() { dimmer.hold(at: part); await settle(120); steps.append(look("d4-fade\(i)")) }
            check("blur and darkness both fade in gradually", steps[0].edge > 0.95 && zip(steps, steps.dropFirst()).allSatisfy { $1.edge < $0.edge && $1.light < $0.light + 0.01 && $0.edge - $1.edge < 0.6 })
            bar.dismiss(); await settle(400)
            // The small button beside the gear
            prefs.dimsScreen = false; prefs.dimBlur = 0.6; bar.present(); await settle(400); type("Lunch"); snap(bar, "f19-off")
            let spot = BarPanel.barWidth - 18 - 22 - 11 - 11
            await click(spot, 30); await settle(700)
            check("the small button blurs, keeping the bar and what's typed", prefs.dimsScreen && dimmer.shown == 1 && bar.isVisible && model.input == "Lunch"); snap(bar, "f20-on")
            // A timer stays clear, but never covers the bar
            func stacking(_ w: NSWindow?) -> Int { (CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []).firstIndex { $0[kCGWindowNumber as String] as? Int == w?.windowNumber } ?? -1 }
            let center = TimerCenter.shared
            center.open(.stopwatch); await settle(1200)
            if let pill = center.panels.last {
                check("a timer opened under the blur is above it, and under the bar", stacking(bar) >= 0 && stacking(bar) < stacking(pill) && stacking(pill) < stacking(dimmer.windows.first))
                bar.dismiss(); await settle(100); check("timers go back above everything", pill.level == .screenSaver); await settle(400)
                bar.present(); await settle(700); check("a running timer isn't blurred", stacking(bar) < stacking(pill) && stacking(pill) < stacking(dimmer.windows.first) && stacking(pill) > 0)
                model.toggleDimming(); await settle(500); check("the bar is on top without the blur too", dimmer.windows.isEmpty && stacking(bar) >= 0 && stacking(bar) < stacking(pill)); model.toggleDimming(); await settle(600)
                // Lining up at the top right, then going back
                bar.dismiss(); await settle(700)
                center.open(.pomodoro); await settle(1200); center.open(.timer); await settle(1200)
                if center.panels.count == 3, let screen = bar.screen?.visibleFrame {
                    let all = center.panels
                    // One on each side of the screen, and one left in its usual place.
                    all[0].setFrameOrigin(NSPoint(x: screen.minX + 60, y: screen.minY + 220)); all[0].pill.isOnRight = false
                    all[1].setFrameOrigin(NSPoint(x: screen.maxX - 420, y: screen.minY + 120))
                    let homes = all.map(\.frame)
                    bar.present(); await settle(150); let moving = all[0].frame.origin; await settle(800)
                    let line = all.map(\.frame)
                    print("       in line:", line.map { "\(Int(screen.maxX - $0.maxX)) from the right, \(Int(screen.maxY - $0.maxY)) down" })
                    check("timers line up from the top right, growing down", line.allSatisfy { abs(screen.maxX - 10 - $0.maxX) < 1 } && abs(screen.maxY - 6 - line[0].maxY) < 1 && abs(line[1].maxY - line[0].minY) < 1 && abs(line[2].maxY - line[1].minY) < 1)
                    check("they glide there", moving != homes[0].origin && moving != line[0].origin)
                    bar.dismiss(); await settle(800)
                    check("and go back to exactly where they were", zip(all, homes).allSatisfy { abs($0.frame.minX - $1.minX) < 1 && abs($0.frame.maxY - $1.maxY) < 1 } && !all[0].pill.isOnRight && all[1].pill.isOnRight)
                    bar.present(); await settle(80); bar.dismiss(); await settle(800)
                    check("even if the bar closes at once", zip(all, homes).allSatisfy { abs($0.frame.minX - $1.minX) < 1 && abs($0.frame.maxY - $1.maxY) < 1 })
                    bar.present(); await settle(700); all[0].pill.close(); await settle(800)
                    check("closing one moves the rest up", abs(screen.maxY - 6 - all[1].frame.maxY) < 1 && abs(all[2].frame.maxY - all[1].frame.minY) < 1)
                    // Dragged out while lined up
                    let at = NSPoint(x: all[1].frame.midX, y: all[1].frame.maxY - 14), realPointer = PillPanel.pointer
                    var pointer = at; PillPanel.pointer = { pointer }
                    for (t, x) in [(NSEvent.EventType.leftMouseDown, 0.0), (.leftMouseDragged, -150), (.leftMouseDragged, -300), (.leftMouseUp, -300)] {
                        pointer = NSPoint(x: at.x + x, y: at.y)
                        all[1].sendEvent(NSEvent.mouseEvent(with: t, location: NSPoint(x: all[1].frame.width / 2, y: all[1].frame.height - 14), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: all[1].windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
                        await settle(30)
                    }
                    PillPanel.pointer = realPointer; await settle(700)
                    let pulled = all[1].frame; check("one can be pulled out of the line", pulled.maxX < screen.maxX - 200 && abs(screen.maxY - 6 - all[2].frame.maxY) < 1)
                    bar.dismiss(); await settle(800); check("and stays where it was put", abs(all[1].frame.minX - pulled.minX) < 1 && abs(all[1].frame.maxY - pulled.maxY) < 1)
                    bar.present(); await settle(400)
                } else { check("three timers open", false) }
                center.panels.forEach { $0.pill.close() }; await settle(300)
            } else { check("a stopwatch opens", false) }
            await click(spot, 30); await settle(700)
            check("and clears again, remembering the level", !prefs.dimsScreen && dimmer.windows.isEmpty && bar.isVisible && prefs.dimBlur == 0.6)
            esc(); prefs.dimsScreen = true; bar.dismiss(); await settle(400)
            bar.dismiss(); bar.present(); await settle(600); check("opening again quickly stays dimmed", dimmer.shown == 1 && dimmer.windows.first?.isVisible == true)
            bar.dismiss(); await settle(500); stripes.orderOut(nil)
        }
        (prefs.dimsScreen, prefs.dimBlur) = keptDim; dimmer.areas = keptAreas
        bar.present(); await settle(400)

        // Currency, with pretend rates
        let store = RateStore.shared, keptMoney = (prefs.moneyEnabled, prefs.homeCode, prefs.moneyCodes)
        prefs.homeCode = "GBP"; prefs.moneyCodes = ["GBP", "USD", "EUR", "JPY", "AUD", "CAD", "CHF"]; prefs.moneyEnabled = true
        store.file = place.appending(path: "rates.json"); store.fetch = { throw URLError(.notConnectedToInternet) }; store.load()
        type("£5"); await settle(300); check("says so when there have never been any rates", model.money != nil && model.moneyRows.isEmpty); snap(bar, "m1-none")
        enter(); check("and there's nothing to copy", bar.isVisible); esc()
        store.fetch = { Data(("<Cube time='2026-12-24'>" + [("USD", "1.0695"), ("JPY", "173.21"), ("GBP", "0.83718"), ("AUD", "1.6412"), ("CAD", "1.5362"), ("CHF", "0.9249"), ("CNY", "7.1433"), ("SEK", "11.238"), ("INR", "99.35"), ("NZD", "1.98"), ("THB", "36.2")]
            .map { "<Cube currency='\($0.0)' rate='\($0.1)'/>" }.joined()).utf8) }
        await store.refresh(force: true)
        type("5 pounds"); await settle(); check("an amount shows the popular currencies", model.moneyRows.map(\.id) == ["USD", "EUR", "JPY", "AUD", "CAD", "CHF"] && model.moneyRows[0].text == "$6.39" && model.modeName == "Auto (Currency)" && model.entry == nil); snap(bar, "m2-list")
        down(); press(8, "c", .command); await settle(200); check("Command-C copies the picked one", clipboard.board.string(forType: .string) == "€5.97" && bar.isVisible); esc()
        type("5 gbp to $"); await settle(); check("asking for one shows just that", model.moneyRows.map(\.text) == ["$6.39"] && model.moneyRate == "1 GBP = 1.2775 USD"); snap(bar, "m3-single")
        enter(); await settle(150); check("Return copies it", clipboard.board.string(forType: .string) == "$6.39" && model.copiedMoney == "USD"); await settle(700); check("then closes the bar", !bar.isVisible)
        bar.present(); await settle(200); type("$20"); check("your own currency comes first", model.moneyRows.first?.id == "GBP"); esc()
        type("£5 to Sam tomorrow"); check("paying someone is still a reminder", model.money == nil && model.entry != nil); esc()
        type("£20*3"); check("sums with a £ still work", model.sum?.answer == "60" && model.money == nil); esc()
        store.fetch = { throw URLError(.notConnectedToInternet) }; await store.refresh(force: true)
        type("£5 in euros"); await settle(300); check("works offline with the saved rates, and says so", model.moneyRows.first?.text == "€5.97" && store.note.hasPrefix("Couldn't update. Rates from")); snap(bar, "m4-offline"); esc()
        store.load(); check("rates are saved on this Mac", store.rates?.day == "2026-12-24")
        prefs.moneyEnabled = false; type("£5"); check("currency can be turned off", model.money == nil); esc(); prefs.moneyEnabled = true
        defer { (prefs.moneyEnabled, prefs.homeCode, prefs.moneyCodes) = keptMoney }

        // Clipboard: what is and isn't saved
        func copy(_ text: String, _ mark: String? = nil) { clipboard.board.clearContents(); clipboard.board.setString(text, forType: .string); if let mark { clipboard.board.setString("", forType: .init(mark)) }; clipboard.look() }
        clipboard.removeAll()
        copy("Meet at the café on Mill Street at 6, and bring the tickets.\n\nThey're in the blue folder on the hall table, next to the keys, and we'll need all four of them to get in.")
        copy("https://www.apple.com/uk/macos/")
        copy("hunter2", "org.nspasteboard.ConcealedType"); check("marked passwords aren't saved", clipboard.clips.count == 2)
        front = ("Bitwarden", "com.bitwarden.desktop"); copy("hunter3"); check("nothing is saved from a password app", clipboard.clips.count == 2); front = ("Notes", "com.apple.Notes")
        copy("   \n"); check("blank text isn't saved", clipboard.clips.count == 2)
        let picture = NSImage(size: NSSize(width: 640, height: 400), flipped: false) { r in NSGradient(starting: .systemPink, ending: .systemIndigo)!.draw(in: r, angle: 40); return true }
        clipboard.board.clearContents(); clipboard.board.writeObjects([picture]); clipboard.look(); await settle(500)
        check("pictures are saved", clipboard.clips.first?.kind == .image && (clipboard.clips.first?.width ?? 0) >= 640)
        clipboard.board.clearContents(); clipboard.board.writeObjects([URL(filePath: "/System/Applications/Calendar.app") as NSURL]); clipboard.look()
        check("files are saved", clipboard.clips.first?.kind == .files)
        for i in 1...12 { copy("Shopping list \(i): bread, milk and eggs") }
        check("newest first", clipboard.clips.count == 16 && clipboard.clips[0].text?.hasPrefix("Shopping list 12") == true)

        // The bar turning into the history, and back
        await settle(200); let atRest = opened.count
        model.stackIsOpen = true; await settle(); snap(bar, "f5-spread"); model.stackIsOpen = false
        model.hoveredButton = .clips; await settle(); snap(bar, "f5-circle")
        check("clipboard history stands alone before the timers", SideButton.shown.first == .clips && !SideButton.stack.contains(.clips) && !model.stackIsOpen)
        // Clicked while the timers are still stacked up.
        await click(BarPanel.barWidth + BarPanel.gap + 28, 30)
        check("the circle opens the history", model.showsClips)
        snap(bar, "f6-growing1"); await settle(60); snap(bar, "f6-growing2"); await settle(80); snap(bar, "f6-growing3"); await settle(700); snap(bar, "f7-history")
        check("the search box has the keyboard", (bar.firstResponder as? NSTextView)?.delegate is ClipSearchField)
        await click(31, 30); await settle(700)
        check("the back arrow returns to the bar", !model.showsClips && bar.isVisible); snap(bar, "f8-back")
        check("the bar has the keyboard again", (bar.firstResponder as? NSTextView)?.delegate is FocusingField)
        type("hello"); check("and can be typed in", model.input == "hello"); esc()
        model.showClips(); await settle(120); esc(); await settle(60); type("ab"); await settle(600)
        check("Escape returns too, even part way through", !model.showsClips && model.input == "ab" && bar.isVisible); esc()

        model.showClips(); await settle(600)
        down(); down(); check("arrows move the choice", model.selectedClip == clipboard.clips[2].id); up()
        for _ in 0..<13 { down() }; await settle(500); snap(bar, "f9-scrolled")
        func scrolled() -> CGFloat { bar.contentView?.firstSubview(of: NSScrollView.self)?.contentView.bounds.minY ?? -1 }
        let low = scrolled()
        for _ in 0..<13 { up() }; await settle(400)
        check("the list follows the arrows both ways", low > 300 && scrolled() >= 0 && scrolled() < 80)
        /// Below the search box, the filters and a little space.
        let listTop: CGFloat = 60 + 39 + 10
        let second = clipboard.clips[1]
        enter(); await settle(120); snap(bar, "f10-copied")
        check("Return copies it again", clipboard.board.string(forType: .string) == second.text && clipboard.clips[0].id == second.id && clipboard.clips.count == 16)
        await settle(700); check("then the bar closes, ready to paste", !bar.isVisible); clipboard.look(); check("without saving it twice", clipboard.clips.count == 16)

        bar.present(); await settle(300); model.showClips(); await settle(600)
        let third = clipboard.clips[2]; await click(200, listTop + 58 * 2 + 28); await settle(150); check("a click copies one too", clipboard.board.string(forType: .string) == third.text); await settle(700)
        bar.present(); await settle(300); check("reopens as the bar", !model.showsClips); model.showClips(); await settle(600)
        let top = clipboard.clips[0]; await click(BarPanel.barWidth - 51, listTop + 28); await settle(400)
        check("the x removes one", clipboard.clips.count == 15 && !clipboard.clips.contains { $0.id == top.id } && bar.isVisible && model.copiedClip == nil)
        let next = clipboard.clips[0]; press(51, "\u{7f}", .command); await settle(300); check("so does Command-Delete", clipboard.clips.count == 14 && !clipboard.clips.contains { $0.id == next.id })
        // Never remembering one, with its button and then with the keys.
        let secret = clipboard.clips[0], secret2 = clipboard.clips[1]
        model.hoveredNever = secret.id; await settle(300); snap(bar, "f17-never"); model.hoveredNever = nil; await settle(300)
        await click(BarPanel.barWidth - 83, listTop + 28); await settle(300); snap(bar, "f18-gone")
        check("a copy can be never remembered", clipboard.neverCount == 1 && !clipboard.clips.contains { $0.id == secret.id } && model.clipNotice != nil && bar.isVisible)
        press(51, "\u{7f}", [.command, .shift]); check("or with Shift-Command-Delete", clipboard.neverCount == 2 && !clipboard.clips.contains { $0.id == secret2.id })
        copy(secret.text!); copy(secret2.text!); check("and neither comes back when copied again", clipboard.clips.count == 12)
        clipboard.forgetNever(); copy(secret2.text!); copy(secret.text!); check("until that's undone in Settings", clipboard.clips.count == 14 && clipboard.neverCount == 0)
        prefs.clipsKeepFiles = false; clipboard.board.clearContents(); clipboard.board.writeObjects([URL(filePath: "/System/Applications/Clock.app") as NSURL]); clipboard.look()
        check("files can be left out", clipboard.clips.count == 14); prefs.clipsKeepFiles = true
        prefs.clipsKeepImages = false; clipboard.board.clearContents(); clipboard.board.writeObjects([NSImage(size: NSSize(width: 30, height: 30), flipped: false) { NSColor.red.setFill(); $0.fill(); return true }]); clipboard.look(); await settle(200)
        check("pictures can be left out", clipboard.clips.count == 14); prefs.clipsKeepImages = true
        type("image"); await settle(400); check("search finds pictures", model.foundClips.count == 1); snap(bar, "f11-search")
        enter(); await settle(200); check("a picture goes back on the clipboard", clipboard.board.data(forType: .png) != nil && clipboard.board.data(forType: .tiff) != nil); await settle(600)
        bar.present(); await settle(200); model.showClips(); type("zzzz"); await settle(500); snap(bar, "f12-nothing"); bar.dismiss()
        prefs.clipLimit = 5; clipboard.tidy(); check("the limit is kept", clipboard.clips.count == 5); prefs.clipLimit = 200
        // Previews, for every way a picture can be copied
        let files = FileManager.default, art = place.appending(path: "art"); clipboard.isBorrowed = { $0.contains("CleanShot") }; try? files.createDirectory(at: art, withIntermediateDirectories: true); defer { try? files.removeItem(at: art) }
        let dots = NSBitmapImageRep(data: picture.tiffRepresentation!)!.cgImage!
        func write(_ name: String, _ type: String) -> URL {
            let url = art.appending(path: name), to = CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil)!
            CGImageDestinationAddImage(to, dots, nil); CGImageDestinationFinalize(to); return url
        }
        let pdf = art.appending(path: "Map.pdf"); do { var box = CGRect(x: 0, y: 0, width: 300, height: 200); let c = CGContext(pdf as CFURL, mediaBox: &box, nil)!; c.beginPDFPage(nil); c.setFillColor(NSColor.systemTeal.cgColor); c.fill(box.insetBy(dx: 40, dy: 40)); c.endPDFPage(); c.closePDF() }
        let svg = Data("<svg xmlns='http://www.w3.org/2000/svg' width='90' height='60'><rect width='90' height='60' fill='orange'/></svg>".utf8)
        let png = write("Holiday.png", "public.png"), heic = write("Garden.heic", "public.heic")
        prefs.clipLimit = 200; clipboard.removeAll()
        for url in [png, heic, pdf] {
            clipboard.board.clearContents(); clipboard.board.writeObjects([url as NSURL]); clipboard.look()
            for _ in 0..<40 where clipboard.clips.first.flatMap({ clipboard.thumbnails[$0.id] }) == nil { await settle(100) }
            check("a copied \(url.pathExtension) file has a preview", clipboard.clips.first.map { $0.kind == .files && clipboard.thumbnails[$0.id] != nil } == true)
        }
        let shot = place.appending(path: "CleanShot.png"); try? files.copyItem(at: png, to: shot)
        clipboard.board.clearContents(); clipboard.board.writeObjects([shot as NSURL]); clipboard.look(); await settle(500); try? files.removeItem(at: shot)
        check("a CleanShot screenshot is kept whole", clipboard.clips.first.map { $0.kind == .image && $0.width == dots.width && clipboard.copy($0) } == true && clipboard.board.data(forType: .png) != nil)
        for (name, type, data) in [("HEIC", "public.heic", try! Data(contentsOf: heic)), ("SVG", "public.svg-image", svg), ("PDF", "com.adobe.pdf", try! Data(contentsOf: pdf))] {
            let before = clipboard.clips.count
            clipboard.board.clearContents(); clipboard.board.setData(data, forType: .init(type)); clipboard.look(); await settle(500)
            check("a copied \(name) picture is kept", clipboard.clips.count == before + 1 && clipboard.clips.first?.kind == .image)
        }
        clipboard.board.clearContents(); clipboard.board.setData(try! Data(contentsOf: png), forType: .png); clipboard.board.setString("Sunset", forType: .string); clipboard.board.setString("<img src='a.png' alt='Sunset'>", forType: .html); clipboard.look(); await settle(400)
        check("a picture with a caption is kept as a picture", clipboard.clips.first?.kind == .image)
        copy("https://www.apple.com")
        try? files.removeItem(at: png); bar.present(); model.showClips(); await settle(1200); snap(bar, "f26-previews")
        check("the preview outlives the file", clipboard.clips.filter { $0.kind != .text }.allSatisfy { clipboard.thumbnails[$0.id] != nil })
        bar.dismiss(); clipboard.removeAll(); for i in 1...5 { copy("Kept \(i)") }
        clipboard.follow(false); copy("not this"); check("nothing is saved when it's off", clipboard.clips.count == 5); check("nothing else was opened", opened.count == atRest)
        clipboard.follow(true)
        prefs.clipsEnabled = false; bar.present(); await settle(300); model.showClips(); check("no history when it's off", !model.showsClips && !SideButton.shown.contains(.clips)); prefs.clipsEnabled = true

        // Apps
        check("app search can be turned off", { type("calc"); return model.apps.isEmpty }()); esc()
        prefs.appsEnabled = true; await AppFinder.shared.refresh(); bar.dismiss(); bar.present(); await settle(600)
        print("       found \(AppFinder.shared.apps.count) apps"); check("finds the usual apps", ["Safari", "Finder", "Calculator", "Terminal", "System Settings"].allSatisfy { n in AppFinder.shared.apps.contains { $0.name == n } })
        check("the placeholder is right", model.placeholder == "What's on your mind?"); snap(bar, "f13-placeholder")
        type("cal"); await settle(); check("apps are listed", model.apps.contains { $0.name == "Calendar" } && model.modeName == "Auto (App)"); snap(bar, "f14-apps")
        down(); let picked = model.apps[model.selectedApp]; enter(); check("Return opens the picked one", opened.last == picked.url && !bar.isVisible)
        bar.present(); await settle(200); type("cal"); check("favourites come first", model.apps.first == picked); esc()
        type("barb"); check("BarBuddy finds itself", model.apps.first?.name == "BarBuddy"); await settle(200); snap(bar, "f21-self")
        var shownSettings = 0; let openedSoFar = opened.count; AppFinder.shared.openSettings = { shownSettings += 1 }
        enter(); check("and opens its settings", shownSettings == 1 && opened.count == openedSoFar && !bar.isVisible); prefs.appUses = [:]; bar.present(); await settle(300)
        check("opening it by hand shows settings, but not at login", AppDelegate.showsSettings(["BarBuddy"]) && !AppDelegate.showsSettings(["BarBuddy", LoginItem.quietFlag]))
        // The newer modes
        model.toggleModes(); await settle(700); snap(bar, "f22-modes"); check("the list shows every feature", prefs.modes == [.auto, .calendar, .reminder, .stopwatch, .timer, .pomodoro, .calculator, .currency, .weather, .sport, .news, .apps, .ask]); model.toggleModes()
        model.choose(.currency); type("5"); await settle(300); check("Currency takes a bare number", model.money?.from.code == "GBP" && model.moneyRows.count > 1 && model.modeName == "Currency"); snap(bar, "f23-currency"); esc()
        type("hello"); enter(); check("and says if it can't read something", model.message != nil && model.entry == nil); await settle(200); snap(bar, "f24-unread"); esc()
        model.choose(.calculator); type("6*7"); check("Calculator answers sums", model.sum?.answer == "42" && model.modeName == "Calculator"); esc()
        model.choose(.apps); type("timer"); check("Apps looks only for apps", model.timer == nil && model.entry == nil); esc(); type("cal"); await settle(300); check("and finds them", !model.apps.isEmpty && model.modeName == "Apps"); snap(bar, "f25-apps"); esc()
        prefs.moneyEnabled = false; check("features that are off leave the list", !prefs.modes.contains(.currency)); prefs.moneyEnabled = true
        model.choose(.auto)
        type("music tomorrow"); check("a day makes it a reminder", model.apps.isEmpty && model.entry?.kind == .reminder); esc()
        type("call mum"); check("other words are left alone", model.apps.isEmpty && model.entry != nil); esc()
        type("stopwatch"); check("timers come before apps", model.timer?.kind == .stopwatch); esc()
        prefs.timersEnabled = false; type("stopwatch"); check("timers can be turned off", model.timer == nil && SideButton.shown == [.clips] && prefs.modes == [.auto, .calendar, .reminder, .calculator, .currency, .weather, .sport, .news, .apps, .ask]); await settle(); snap(bar, "f15-no-timers"); esc(); prefs.timersEnabled = true
        // Events and reminders can be off too
        let keptEvents = prefs.eventsEnabled, keptNotesOn = prefs.notesEnabled, keptAsk = prefs.askEnabled; prefs.eventsEnabled = false
        check("without events, Calendar and Reminder leave the list", prefs.modes.first == .auto && !prefs.modes.contains(.calendar) && !prefs.modes.contains(.reminder))
        type("call mum tomorrow at 5pm"); await settle(300); check("and nothing is offered for the calendar", model.entry == nil && !model.isAsking); press(36, "\r"); await settle(300)
        check("Return says why", model.message?.contains("turned off") == true && model.pending == nil && model.created == nil); snap(bar, "f26-no-events"); esc()
        type("6*7"); check("sums still work", model.sum?.answer == "42"); esc(); type("timer 5 minutes"); check("so do timers", model.timer?.kind == .timer); esc()
        prefs.eventsEnabled = true; type("call mum tomorrow at 5pm"); check("events come back", model.entry?.kind == .reminder || model.entry?.kind == .event); esc()
        for page in SettingsPage.features where page != .events { page.toggle?.wrappedValue = false }
        check("all but one can be off", SettingsPage.features.filter(\.isOn) == [.events] && SettingsPage.events.isLastOn)
        SettingsPage.events.toggle?.wrappedValue = false; check("the last one stays on", prefs.eventsEnabled)
        SettingsPage.sums.toggle?.wrappedValue = true; SettingsPage.events.toggle?.wrappedValue = false; check("until another is on", !prefs.eventsEnabled && prefs.sumsEnabled && SettingsPage.sums.isLastOn && prefs.modes == [.auto, .calculator])
        SettingsPage.sums.toggle?.wrappedValue = false; check("then that one stays on", prefs.sumsEnabled)
        (prefs.timersEnabled, prefs.clipsEnabled, prefs.appsEnabled, prefs.moneyEnabled) = (true, true, true, true); prefs.weatherEnabled = true; (prefs.eventsEnabled, prefs.notesEnabled, prefs.askEnabled) = (keptEvents, keptNotesOn, keptAsk); await settle(300)
        bar.appearance = NSAppearance(named: .aqua); model.showClips(); await settle(900); snap(bar, "f16-light"); bar.appearance = nil; bar.dismiss()

        // Command-Space, with a pretend Spotlight
        var spotlight = true
        SpotlightKey.isOn = { spotlight }; SpotlightKey.set = { spotlight = $0 }
        SpotlightKey.defaults = UserDefaults(suiteName: "BarBuddyCheck")!; SpotlightKey.defaults.removeObject(forKey: "pausedSpotlight")
        let settingsModel = SettingsModel(hotKeys: [:], openNotes: {})
        let settings = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: settingsModel)))
        settings.title = "BarBuddy Settings"; settings.orderFrontRegardless(); await settle(700)
        let keptShortcut = prefs.barShortcut
        prefs.barShortcut = .optionSpace; prefs.pausesSpotlight = false; settingsModel.claimShortcuts(); check("Spotlight is left alone to start with", spotlight && settingsModel.spotlightLight == nil)
        prefs.barShortcut = .commandSpace; await settle(200); check("choosing Command-Space turns Spotlight's off", prefs.pausesSpotlight && !spotlight && settingsModel.spotlightLight?.colour == .green)
        SpotlightKey.set = { _ in }; spotlight = true; settingsModel.claimShortcuts(); check("the light says if that didn't work", settingsModel.spotlightLight?.colour == .amber); SpotlightKey.set = { spotlight = $0 }
        settingsModel.claimShortcuts(); prefs.pausesSpotlight = false; await settle(200); check("turning it back on by hand warns of the clash", spotlight && settingsModel.spotlightLight?.fix?.name == "Turn It Off")
        settingsModel.spotlightLight?.fix?.action(); await settle(200); check("which one click puts right", !spotlight && prefs.pausesSpotlight)
        prefs.barShortcut = .optionSpace; prefs.pausesSpotlight = false; prefs.barShortcut = .commandSpace; await settle(200); prefs.barShortcut = .optionSpace; await settle(200)
        check("choosing another shortcut brings Spotlight back", spotlight && !prefs.pausesSpotlight)
        prefs.pausesSpotlight = true; prefs.barShortcut = .commandSpace; prefs.barShortcut = .optionSpace; await settle(200); check("unless it was turned off by hand", prefs.pausesSpotlight)
        prefs.pausesSpotlight = false; prefs.barShortcut = keptShortcut; await settle(200)

        // The overview: anywhere on a row opens its page
        func press(_ x: CGFloat, _ y: CGFloat) async {
            for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                settings.sendEvent(NSEvent.mouseEvent(with: t, location: NSPoint(x: x, y: settings.frame.height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: settings.windowNumber,
                                                      context: nil, eventNumber: 0, clickCount: 1, pressure: t == .leftMouseUp ? 0 : 1)!)
                await settle(60)
            }
            await settle(250)
        }
        for (x, name) in [(CGFloat(345), "its words"), (590, "an empty part"), (265, "its icon"), (718, "the arrow")] {
            settingsModel.page = .overview; await settle(300); await press(x, 192); check("clicking \(name) opens the page", settingsModel.page == .sums)
        }
        settingsModel.page = .overview; await settle(300); await press(676, 192)
        check("the switch still just switches", settingsModel.page == .overview && !prefs.sumsEnabled); prefs.sumsEnabled = true
        var returns = 0; settingsModel.comeBack = { returns += 1 }; settingsModel.asking {}; await settle(600); check("comes back after a permission is answered", returns == 2)

        // Leaving the old name behind
        do {
            let base = place.appending(path: "Move")
            func put(_ path: String, _ text: String) { let at = base.appending(path: path); try? files.createDirectory(at: at.deletingLastPathComponent(), withIntermediateDirectories: true); try? Data(text.utf8).write(to: at) }
            func read(_ path: String) -> String? { try? String(contentsOf: base.appending(path: path), encoding: .utf8) }
            put("CaleBar/Clipboard/a.clip", "a"); put("CaleBar/rates.json", "r"); OldName.moveData(in: base)
            check("saved things move to the new name", read("BarBuddy/Clipboard/a.clip") == "a" && read("BarBuddy/rates.json") == "r" && !files.fileExists(atPath: base.appending(path: "CaleBar").path))
            put("CaleBar/Trips/Rome.rtf", "old"); put("CaleBar/Diary.rtf", "old"); put("BarBuddy/Diary.rtf", "new"); OldName.moveNotes(in: base)
            check("notes in both folders are all kept", read("BarBuddy/Diary.rtf") == "new" && read("BarBuddy/Diary 2.rtf") == "old" && read("BarBuddy/Trips/Rome.rtf") == "old" && !files.fileExists(atPath: base.appending(path: "CaleBar").path))
            let new = UserDefaults(suiteName: "BarBuddyCheckNew")!; new.removePersistentDomain(forName: "BarBuddyCheckNew")
            new.setPersistentDomain(["font": "futura", "dimBlur": 0.7], forName: "BarBuddyCheckOld"); new.set(0.2, forKey: "dimBlur"); OldName.moveSettings(from: "BarBuddyCheckOld", to: new)
            check("settings move, and newer ones win", new.string(forKey: "font") == "futura" && new.double(forKey: "dimBlur") == 0.2 && new.persistentDomain(forName: "BarBuddyCheckOld")?.isEmpty != false)
            new.removePersistentDomain(forName: "BarBuddyCheckNew")
        }

        // Uninstalling keeps notes
        let old = place.appending(path: "Old")
        for name in ["Clipboard", "Notes"] { try? files.createDirectory(at: old.appending(path: name), withIntermediateDirectories: true) }
        try? Data().write(to: old.appending(path: "rates.json")); Uninstaller.removeData(in: old)
        check("uninstalling clears its data but keeps notes", (try? files.contentsOfDirectory(atPath: old.path)) == ["Notes"])
        try? files.removeItem(at: old.appending(path: "Notes")); Uninstaller.removeData(in: old); check("and leaves no empty folder", !files.fileExists(atPath: old.path))

        spotlight = false; SpotlightKey.pause(true); SpotlightKey.pause(false); check("a shortcut someone else turned off stays off", !spotlight)
        SpotlightKey.defaults.removePersistentDomain(forName: "BarBuddyCheck")

        for page in SettingsPage.allCases where page != .notes {
            prefs.dimsScreen = page == .bar; settingsModel.page = page; await settle(350); snap(settings, "g-\(page.rawValue)"); prefs.dimsScreen = keptDim.0
        }
        do { // How the switches look with one feature left, and with events off
            let on = (prefs.eventsEnabled, prefs.sumsEnabled, prefs.moneyEnabled, prefs.timersEnabled, prefs.clipsEnabled, prefs.appsEnabled, prefs.notesEnabled)
            (prefs.moneyEnabled, prefs.timersEnabled, prefs.clipsEnabled, prefs.appsEnabled, prefs.notesEnabled, prefs.askEnabled, prefs.eventsEnabled, prefs.sumsEnabled) = (false, false, false, false, false, false, false, true); prefs.weatherEnabled = false
            for page in [SettingsPage.overview, .sums, .events] { settingsModel.page = page; await settle(500); snap(settings, "h-one-left-\(page.rawValue)") }
            (prefs.eventsEnabled, prefs.sumsEnabled, prefs.moneyEnabled, prefs.timersEnabled, prefs.clipsEnabled, prefs.appsEnabled, prefs.notesEnabled) = on; prefs.weatherEnabled = true
        }
        prefs.askEnabled = keptAI
        clipboard.follow(false); try? FileManager.default.removeItem(at: place); clipboard.board.releaseGlobally()
        prefs.weatherEnabled = keptWeather; settings.orderOut(nil); prefs.pillSpots = keptSpots
        (prefs.moneyEnabled, prefs.homeCode, prefs.moneyCodes) = keptMoney
        (prefs.sumsEnabled, prefs.timersEnabled, prefs.clipsEnabled, prefs.appsEnabled, prefs.appUses, prefs.pausesSpotlight, prefs.clipSeconds, prefs.clipLimit, prefs.clipsKeepImages, prefs.tabOrder) = kept
        print(failures == 0 ? "All feature checks passed" : "\(failures) checks failed")
        exit(failures == 0 ? 0 : 1)
    }
}
#endif
