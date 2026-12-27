#if DEBUG
import AppKit
import BarBuddyCore
import SwiftUI

/// Developer check: `BarBuddy --self-check-ai <folder>` tries AI mode with pretend answers, a pretend
/// clipboard and a small text window of its own, then asks the real AI two things.
extension SelfCheck {
    static func runAI(_ bar: BarPanel, into folder: String) async {
        setvbuf(stdout, nil, _IOLBF, 0)
        var failures = 0
        func check(_ name: String, _ ok: Bool) { print(ok ? "ok   " : "FAIL ", name); if !ok { failures += 1 } }
        func settle(_ ms: Int = 450) async { try? await Task.sleep(for: .milliseconds(ms)) }
        func until(_ seconds: Double = 5, _ done: () -> Bool) async { let end = Date() + seconds; while !done(), Date() < end { await settle(30) } }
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
        /// How far down the box below the bar reaches, from its picture.
        func boxHeight() -> CGFloat {
            guard let image = capture(bar) else { return 9999 }
            let rep = NSBitmapImageRep(cgImage: image), scale = CGFloat(image.width) / bar.frame.width, x = Int((BarPanel.margin + 350) * scale), top = Int((BarPanel.margin + BarPanel.headroom + 70) * scale)
            let solid = (rep.colorAt(x: x, y: top + 20)?.alphaComponent ?? 0) * 0.97
            var y = top + 20; while y < image.height, (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) >= solid { y += 1 }
            return CGFloat(y - top) / scale
        }
        let up = { press(126, "\u{F700}") }, down = { press(125, "\u{F701}") }, esc = { press(53, "\u{1b}") }, enter = { press(36, "\r") }
        let model = bar.model, ai = model.assistant, prefs = Preferences.shared, clipboard = Clipboard.shared, selection = Selection.shared
        let kept = (prefs.askEnabled, prefs.readsSelection, prefs.clipsEnabled, prefs.appsEnabled, prefs.dimsScreen, prefs.remembersText), keptStatus = Assistant.status
        (prefs.askEnabled, prefs.readsSelection, prefs.clipsEnabled, prefs.appsEnabled, prefs.dimsScreen, prefs.remembersText) = (true, false, true, true, false, false)
        let place = FileManager.default.temporaryDirectory.appending(path: "BarBuddyAI-\(UUID().uuidString)", directoryHint: .isDirectory)
        clipboard.board = NSPasteboard.withUniqueName(); clipboard.folder = place; clipboard.frontApp = { ("Mail", "com.apple.mail") }; clipboard.follow(true)
        selection.isAllowed = { false }; selection.notesText = { nil }
        Assistant.status = { .ready }
        var prompts: [String] = [], pictures = 0, answers = ["The sky scatters blue light the most."], slow = false
        ai.reply = { prompt, picture in
            prompts.append(prompt); if picture != nil { pictures += 1 }
            let words = (answers.count > 1 ? answers.removeFirst() : answers[0]).split(separator: " ", omittingEmptySubsequences: false), wait = slow ? 200 : 15
            return AsyncThrowingStream { c in Task { var said = ""; for w in words { said += (said.isEmpty ? "" : " ") + w; c.yield(said); try? await Task.sleep(for: .milliseconds(wait)) }; c.finish() } }
        }

        // AI_PART splits this check in two, to run side by side: "facts" does only the real lookups, "rest" does everything else.
        let part = ProcessInfo.processInfo.environment["AI_PART"]
        if part != "rest", keptStatus() == .ready {
            let pretend = ai.reply; ai.reply = nil; Assistant.status = keptStatus; bar.present(); await settle(400)
            for (typed, right) in [("how old is gordon ramsey?", "years old"), ("When did world war 1 start?", "1914"), ("who won the 2022 world cup", "Argentina"), ("who is the prime minister of the uk", ""), ("how tall is mount everest", "8,84"), ("who invented the telephone", "Bell"), ("how long is the nile", "kilometres")] {
                let start = Date(); type(typed); enter(); await until(20) { ai.question == typed && !ai.isWorking }
                print("       \(typed) \(String(format: "%.1f", -start.timeIntervalSinceNow))s: [\(ai.headline ?? "-")]", ai.answer, "|", ai.source?.title ?? ai.note ?? "", ai.problem ?? ""); check("the real thing knows: \(typed)", ai.headline != nil && (right.isEmpty || ai.headline!.contains(right)))
                if typed.contains("war") { await settle(400); snap(bar, "f6-real-war") }; esc(); await settle(700)
            }
            bar.dismiss(); model.clear(); ai.reply = pretend; Assistant.status = { .ready }
        }
        if part == "facts" { print(failures == 0 ? "All AI checks passed" : "\(failures) checks failed"); exit(failures == 0 ? 0 : 1) }

        // Questions
        check("the keyboard is left alone", !bar.canBecomeKey)
        bar.present(); await settle(700)
        type("why is the sky blue"); await settle(); check("Auto spots a question", model.isAsking && model.modeName == "Auto (AI)" && model.entry == nil && model.apps.isEmpty); snap(bar, "a1-ready")
        check("nothing is asked before Return", prompts.isEmpty)
        enter(); await until { ai.isDone }; await settle(400)
        check("the box is no taller than a short answer needs", boxHeight() < 150); check("Return asks it and shows the answer", ai.answer == "The sky scatters blue light the most." && prompts == ["why is the sky blue"] && model.input.isEmpty && model.mode == .ask); snap(bar, "a2-answer")
        press(8, "c", .command); await settle(150); check("Command-C copies the answer", clipboard.board.string(forType: .string) == ai.answer && bar.isVisible)
        ai.hasCopied = false; answers = ["Blue light scatters."]; type("shorter"); await settle(250); check("what's typed next is a follow-up", model.isAsking && ai.question == "why is the sky blue"); snap(bar, "a3-follow-up")
        enter(); await until { ai.isDone && ai.answer == "Blue light scatters." }; check("which the AI is told is about its last answer", prompts.last?.contains("last reply") == true && prompts.last?.contains("shorter") == true)
        enter(); await settle(150); check("Return on its own copies it", clipboard.board.string(forType: .string) == "Blue light scatters."); await settle(700); check("then closes the bar", !bar.isVisible && ai.question == nil)

        // Stopping
        bar.present(); await settle(300); slow = true; answers = ["One two three four five six seven eight nine ten"]
        type("how do magnets work"); enter(); await settle(100); snap(bar, "a4-working"); await settle(700); esc(); let partial = ai.answer; await settle(500)
        check("Escape stops it, keeping what's there", !ai.isWorking && !partial.isEmpty && ai.answer == partial && bar.isVisible)
        slow = false; answers = ["Fine."]; type("make it shorter"); enter(); await until { ai.answer == "Fine." }; check("and that can still be changed", prompts.last?.contains("<text>\n\(partial)\n</text>") == true)
        await until { ai.isDone }; esc(); check("Escape clears an answer", ai.question == nil && bar.isVisible); esc(); check("and then closes", !bar.isVisible)

        // Other things still work
        bar.present(); await settle(300)
        for (words, ok) in [("call mum tomorrow", { model.entry?.kind == .reminder }), ("6*7", { model.sum != nil }), ("timer 5 minutes", { model.timer != nil }), ("cal", { !model.apps.isEmpty })] as [(String, () -> Bool)] { type(words); check("“\(words)” isn't for the AI", !model.isAsking && ok()); esc() }
        prefs.askEnabled = false; type("why is the sky blue"); check("AI can be turned off", !model.isAsking && !prefs.modes.contains(.ask)); esc(); prefs.askEnabled = true
        Assistant.status = { .turnedOff }; type("why is the sky blue"); check("Auto leaves it alone when macOS can't", !model.isAsking); esc()
        model.choose(.ask); type("why"); await settle(300); snap(bar, "a5-off"); let asked = prompts.count; enter(); await settle(200); check("and AI mode says why", prompts.count == asked && Assistant.status().problem != nil); esc(); model.choose(.auto); Assistant.status = { .ready }

        // Times, dates and units, which the Mac works out by itself
        let earlier = prompts.count
        for (typed, value) in [("time in thailand", "Thailand"), ("what is the time in the usa", "New York"), ("days until christmas", "Christmas"), ("5 miles in km", "5 miles")] {
            type(typed); await settle(350); check("“\(typed)” is answered at once", model.quick?.lines().first?.title.contains(value) == true && model.entry == nil && model.modeName == "Auto (AI)"); snap(bar, "q-" + typed.replacingOccurrences(of: " ", with: "-")); esc()
        }
        type("time in thailand"); enter(); await settle(150); check("Return copies the time", clipboard.board.string(forType: .string) == model.quick?.copy()); await settle(700); check("then closes the bar", !bar.isVisible && prompts.count == earlier); bar.present(); await settle(300)
        type("lunch time"); check("“lunch time” isn't a place", model.quick == nil); esc()
        // Facts, from a pretend Wikipedia
        let finder = FactFinder.shared, keptFetch = finder.fetch; var sent: [String] = [], opened: [URL] = []; finder.isPretend = true; model.openLink = { opened.append($0) }
        finder.fetch = { url in
            let q = url.absoluteString.removingPercentEncoding ?? ""; sent.append(q)
            if q.contains("wbgetclaims"), sent.contains(where: { $0.contains("ramsay") }), sent.count == 2 { return Data(#"{"claims":{"P569":[{"mainsnak":{"datavalue":{"value":{"time":"+1966-11-08T00:00:00Z","precision":11}}},"rank":"normal"}]}}"#.utf8) }
            if q.contains("wbget") { return Data(#"{"claims":{}}"#.utf8) }
            let title = q.contains("ramsay") ? "Gordon Ramsay" : "World War I"
            return Data(#"{"query":{"pages":[{"title":"\#(title)","index":1,"extract":"About \#(title).","pageprops":{"wikibase_item":"Q1"}}]}}"#.utf8)
        }
        type("how old is gordon ramsay"); await settle(); check("a fact says it will be looked up", model.isAsking && model.willLookUp && sent.isEmpty); snap(bar, "f1-ready")
        enter(); await until { ai.isDone }; await settle(400); check("an age is worked out without the AI", ai.headline?.hasSuffix("years old") == true && ai.answer.contains("8 November 1966") && prompts.count == earlier); snap(bar, "f2-age")
        check("only the subject is sent", sent.first?.contains("gsrsearch=gordon ramsay&") == true)
        press(8, "c", .command); await settle(150); check("Command-C copies the short answer", clipboard.board.string(forType: .string) == ai.headline && bar.isVisible)
        enter(); await settle(300); check("Return opens its page", opened.map(\.absoluteString) == ["https://en.wikipedia.org/wiki/Gordon_Ramsay"] && !bar.isVisible); bar.present(); await settle(300)
        answers = ["28 July 1914\nThe war ended on 11 November 1918."]; type("When did world war 1 start?"); enter(); await until { ai.isDone }; await settle(400); check("the answer comes first, then its context", ai.headline == "28 July 1914" && ai.answer.contains("1918") && prompts.last?.contains("About World War I") == true); snap(bar, "f3-war")
        bar.appearance = NSAppearance(named: .aqua); await settle(400); snap(bar, "f4-light"); bar.appearance = nil; esc()
        finder.fetch = { _ in throw URLError(.notConnectedToInternet) }; answers = ["In 1912."]; type("when did the titanic sink"); enter(); await until { ai.isDone }; check("without the internet it says it's from memory", ai.answer == "In 1912." && ai.source == nil && ai.note?.contains("memory") == true); await settle(300); snap(bar, "f5-offline"); esc()
        prefs.looksUpFacts = false; type("who is adele"); check("looking up can be turned off", model.isAsking && !model.willLookUp); esc(); prefs.looksUpFacts = true
        finder.fetch = keptFetch; finder.isPretend = false

        // Copied text
        let askedSoFar = prompts.count; clipboard.board.clearContents(); clipboard.look(); type("make this friendlier"); enter(); await settle(400); check("says so when there's no text to use", ai.problem?.contains("can't see any text") == true && prompts.count == askedSoFar); snap(bar, "a6-no-text")
        clipboard.board.clearContents(); clipboard.board.setString("send me the figures now", forType: .string); clipboard.look()
        type("make this friendlier"); await until { ai.material != nil }; await settle(350); check("uses what was copied last", ai.material?.note == "Using 5 words you copied" && !model.canReplace); snap(bar, "a7-copied")
        answers = ["Could you send me the figures?"]; enter(); await until { ai.isDone }; check("and sends it along", prompts.last?.contains("<text>\nsend me the figures now\n</text>") == true); esc()
        clipboard.board.clearContents(); clipboard.board.setString("hunter2", forType: .string); clipboard.board.setString("", forType: .init("org.nspasteboard.ConcealedType")); clipboard.look()
        type("make this shorter"); await settle(300); check("but never a copied password", ai.material == nil); esc()
        clipboard.frontApp = { ("Passwords", "com.apple.Passwords") }; clipboard.board.clearContents(); clipboard.board.setString("hunter3", forType: .string); clipboard.look()
        type("make this shorter"); await settle(300); check("even an unmarked one from a password app", ai.material == nil); esc(); clipboard.frontApp = { ("Mail", "com.apple.mail") }

        // The window behind the bar, pretend
        var looks = 0; selection.isAllowed = { true }; prefs.readsSelection = true
        selection.windowText = { looks += 1; return .init(text: "Title: Boiler service\n\nHi Sam, the boiler will be serviced on Tuesday 5 January at 10am. It costs £85. Please be in to let us in. Thanks, Priya", app: "Mail", isCut: false) }
        clipboard.frontApp = { ("Mail", "com.apple.mail") }; clipboard.board.clearContents(); clipboard.board.setString("something copied earlier", forType: .string); clipboard.look(); bar.dismiss(); bar.present(); await settle(300)
        type("why is the sky blue"); await settle(200); check("the window isn't read for other questions", looks == 0); esc()
        type("summarise this email"); await until { ai.material != nil }; await settle(300); check("“this email” reads the window, not what was copied", model.isAsking && looks == 1 && ai.material?.note.hasSuffix("in Mail") == true && !model.canReplace); snap(bar, "w1-window")
        answers = ["Boiler service on Tuesday 5 January at 10am, £85."]; enter(); await until { ai.isDone }; await settle(300); check("and the AI is given it", prompts.last?.contains("Priya") == true); snap(bar, "w2-summary"); esc(); esc()
        // "This" by itself: the screen first, with buttons for the rest
        bar.present(); await settle(300); looks = 0; answers = ["It's about a boiler."]; type("summarise this"); await until { ai.material != nil }; await settle(300)
        check("“this” means what's on screen, not what was copied", model.textSource == .window && ai.material?.text?.contains("boiler") == true && model.textSources == [.window, .copied] && looks == 1); snap(bar, "p1-screen")
        down(); await until { ai.material?.source == .copied }; await settle(400); check("the down arrow switches to the clipboard", ai.material?.text == "something copied earlier" && model.textSource == .copied); snap(bar, "p2-clipboard")
        type(" please"); await settle(300); check("which sticks while typing", model.textSource == .copied); up(); await until { ai.material?.source == .window }; check("and up goes back, without reading it twice", looks == 1)
        enter(); await until { ai.isDone }; await settle(400); check("the buttons stay beside the answer", model.canSwitchSource && prompts.last?.contains("Priya") == true); snap(bar, "p3-answer")
        answers = ["Something from earlier."]; model.pickSource(.copied); await until { ai.isDone && ai.answer == "Something from earlier." }; await settle(400); check("and ask again of the other text", ai.question == "summarise this please" && prompts.last?.contains("something copied earlier") == true && prompts.last?.contains("Priya") == false); snap(bar, "p4-switched")
        answers = ["Shorter."]; type("shorter"); enter(); await until { ai.isDone && ai.answer == "Shorter." }; check("but not once the talk has moved on", !model.canSwitchSource); esc(); esc()
        bar.present(); await settle(300); type("summarise what I copied"); await until { ai.material != nil }; check("“what I copied” uses the clipboard", ai.material?.source == .copied); esc()
        type("make this friendlier"); await until { ai.material != nil }; await settle(200); check("rewriting still starts from what was copied", ai.material?.source == .copied && model.textSources.count == 2); esc()
        type("summarise this"); await until { ai.material != nil }; check("a new request goes back to the screen", ai.material?.source == .window); esc()
        // Counting, with words tried by hand
        let fog = "The fog clung to the moor like damp wool. Elara walked the path, boots crunching on frost-laced earth. She found a rusted key half-buried in the mud. It felt heavy, strange. The cottage ahead had no light, yet the door stood ajar. Inside, a single candle flickered. She stepped in, the key trembling in her hand. The room held only a mirror, clouded with age. Her reflection blinked—then did not move. She pulled back, heart pounding. The mirror showed someone else. She did not know the face. The key lay on the floor, cold now."
        let boiler = selection.windowText; selection.windowText = { .init(text: "Title: The Fog\n\n" + fog, app: "Microsoft Word", isCut: false, body: fog) }
        bar.dismiss(); bar.present(); await settle(300); let unasked = prompts.count
        type("how many words is this"); await until { ai.material != nil }; await settle(300); check("the note counts as Word does", ai.material?.note == "Using 96 words in Microsoft Word"); snap(bar, "c1-count")
        enter(); await settle(500); check("and so does the answer, without the AI", ai.headline == "96 words" && prompts.count == unasked && !ai.isWorking); snap(bar, "c2-counted")
        press(8, "c", .command); await settle(150); check("which can be copied", clipboard.board.string(forType: .string) == "96 words"); clipboard.look()
        type("how many sentences"); enter(); await settle(300); check("asking for sentences next counts the same text", ai.headline == "13 sentences")
        answers = ["Elara finds a key."]; type("summarise it"); enter(); await until { ai.isDone && ai.answer == "Elara finds a key." }; check("and so does anything else asked next", prompts.last?.contains("rusted key") == true); esc(); esc()
        selection.windowText = { nil }; bar.present(); await settle(300); type("summarise this"); await until { ai.material != nil }; check("a window with no words falls back to the clipboard", ai.material?.source == .copied && !model.canSwitchSource); esc(); esc()
        selection.windowText = boiler
        prefs.readsSelection = false; let looked = looks; bar.present(); await settle(300); type("summarise this email"); await settle(400); check("never without the setting", looks == looked && ai.material?.note.hasSuffix("in Mail") != true); esc(); esc(); selection.isAllowed = { false }
        let emailWindow = selection.windowText; selection.windowText = { nil }; clipboard.board.clearContents(); clipboard.look(); answers = ["Could you send me the figures?"]

        // Highlighted text, in a small window of its own
        let window = NSWindow(contentRect: NSRect(x: 60, y: 60, width: 420, height: 120), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.title = "Check"
        let page = NSTextView(frame: NSRect(x: 0, y: 0, width: 420, height: 120)); page.allowsUndo = true; window.contentView = page
        page.string = "Dear Sam. send me the figures now  Thanks."; let range = NSRange(location: 9, length: 26); page.setSelectedRange(range); window.orderFrontRegardless(); window.makeFirstResponder(page)
        selection.notesText = { page }; bar.dismiss(); bar.present(); await settle(300)
        type("make this friendlier"); await settle(300); check("highlighted text isn't read while that's off", ai.material == nil); esc(); bar.dismiss()
        prefs.readsSelection = true; bar.present(); await settle(300)
        type("why is the sky blue"); await settle(200); check("nor for a question that isn't about it", ai.material == nil); esc()
        type("make this friendlier"); await until { ai.material != nil }; await settle(300); check("it's used when asked for", ai.material?.note == "Using 5 words highlighted in Notes"); snap(bar, "a8-highlighted")
        esc(); type("how many words is this"); await until { ai.material != nil }; enter(); await settle(400); check("counting a highlight can't overwrite it", ai.headline == "5 words" && !model.canReplace); esc()
        clipboard.board.clearContents(); clipboard.board.setString("something copied earlier", forType: .string); clipboard.look(); selection.windowText = emailWindow; bar.dismiss(); bar.present(); await settle(300); type("summarise this"); await until { ai.material != nil }; await settle(300); check("a highlight comes before the screen", model.textSource == .highlighted && model.textSources == [.highlighted, .window, .copied]); snap(bar, "p5-three"); esc(); selection.windowText = { nil }; bar.dismiss(); bar.present(); await settle(300)
        type("make this friendlier"); await until { ai.material != nil }; await settle(300)
        enter(); await until { ai.isDone }; await settle(350); check("and can be replaced", model.canReplace && page.string.contains("send me the figures now")); snap(bar, "a9-replace")
        enter(); await until { !bar.isVisible }; await settle(400); check("Return replaces it, keeping the spaces around it", page.string == "Dear Sam. Could you send me the figures?  Thanks."); print("      ", page.string)
        page.undoManager?.undo(); check("and it can be undone", page.string == "Dear Sam. send me the figures now  Thanks.")
        page.setSelectedRange(range); bar.present(); await settle(300); type("make this friendlier"); enter(); await until { ai.isDone }
        page.setSelectedRange(NSRange(location: 0, length: 4)); enter(); await settle(500)
        check("nothing else is overwritten if the highlight moves", page.string == "Dear Sam. send me the figures now  Thanks." && bar.isVisible && clipboard.board.string(forType: .string) == "Could you send me the figures?" && !model.canReplace); snap(bar, "a10-moved"); bar.dismiss()
        // Requests that never say "this", as typed by hand
        page.setSelectedRange(range); bar.present(); await settle(300); model.choose(.ask); type("make every word begin with the letter A"); await until { ai.material != nil }; await settle(300)
        check("an odd request uses the highlight too", ai.material?.text?.contains("send me the figures") == true); snap(bar, "a20-every"); enter(); await until { ai.isDone }; check("and can replace it", model.canReplace); bar.dismiss(); bar.present(); await settle(300)
        model.choose(.ask); type("swap figures for numbers"); await until { ai.material != nil }; check("so does swapping words", ai.material?.canReplace == true); model.ignoreText(); await settle(200); type(" now"); await settle(200); check("the x leaves the text out", ai.material == nil); esc()
        bar.dismiss(); bar.present(); await settle(300); model.choose(.ask); type("plan a birthday party"); await settle(300); check("a new piece leaves the highlight alone", ai.material == nil); esc(); bar.dismiss()
        // Auto takes an edit as AI only when there's something highlighted
        page.setSelectedRange(range); bar.present(); await settle(300); let before = prompts.count
        type("add a kiss after each sentence"); await until { ai.material != nil }; await settle(300); check("Auto spots an edit of the highlight", model.mode == .auto && model.isAsking && ai.material?.canReplace == true); snap(bar, "a22-auto"); esc()
        bar.dismiss(); bar.present(); await settle(300); type("add a kiss after each sentence"); enter(); await until { ai.isDone }; check("even if Return is quick", prompts.count == before + 1 && model.pending == nil && model.message == nil); bar.dismiss()
        page.setSelectedRange(range); bar.present(); await settle(300); type("swap figures for numbers"); enter(); await until { ai.isDone }; check("a plain swap is exact, without the AI", ai.answer.contains("send me the numbers now") && prompts.count == before + 1); bar.dismiss()
        page.setSelectedRange(NSRange(location: 0, length: 0)); bar.present(); await settle(300); type("add milk to every list"); await settle(400); check("with nothing highlighted it's still a reminder", !model.isAsking && model.entry != nil); esc(); bar.dismiss(); page.setSelectedRange(range)
        let allowed = selection.isAllowed; selection.isAllowed = { false }; selection.notesText = { nil }
        bar.present(); await settle(300); model.choose(.ask); type("make every word begin with the letter A"); await settle(300); check("says so when macOS blocks it", ai.material == nil && model.cannotSeeText); snap(bar, "a21-blocked")
        enter(); await until { ai.problem != nil }; check("and doesn't make something up", ai.answer.isEmpty && ai.problem?.contains("isn't letting") == true); esc(); bar.dismiss(); selection.isAllowed = allowed; selection.notesText = { page }
        // Pasting for apps that need it
        clipboard.board.clearContents(); clipboard.board.setString("mine", forType: .string); clipboard.look(); let saved = clipboard.clips.count; var during: String?
        await clipboard.lend("lent") { during = clipboard.board.string(forType: .string) }; clipboard.look()
        check("the clipboard is put back after pasting", during == "lent" && clipboard.board.string(forType: .string) == "mine" && clipboard.clips.count == saved && !clipboard.clips.contains { $0.text == "lent" })
        prefs.readsSelection = false; selection.notesText = { nil }; window.orderOut(nil)

        // Pictures
        let art = NSImage(size: NSSize(width: 640, height: 400), flipped: false) { r in
            NSColor.white.setFill(); r.fill(); ("Closed on Monday" as NSString).draw(at: NSPoint(x: 60, y: 170), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 56), .foregroundColor: NSColor.black]); return true }
        bar.present(); await settle(300); clipboard.board.clearContents(); clipboard.board.writeObjects([art])
        press(9, "v", .command); await settle(400); check("a picture can be pasted in", ai.material?.picture != nil && model.mode == .ask && model.input.isEmpty); snap(bar, "a11-picture")
        answers = ["It says closed on Monday."]; type("what does this say"); await settle(300); snap(bar, "a12-picture-ask"); enter(); await until { ai.isDone }; check("and asked about", pictures == 1); esc()
        clipboard.board.clearContents(); clipboard.board.setString("words", forType: .string); check("words are pasted as usual", !model.pastePicture()); esc()

        // A long answer, in both looks
        bar.dismiss(); bar.present(); await settle(300); answers = [(1...14).map { "Point \($0) is a sentence that goes on for long enough to need a second line when it's shown in the bar's own font." }.joined(separator: "\n")]
        type("explain everything"); enter(); await until(8) { ai.isDone }; await settle(400); snap(bar, "a13-long"); bar.appearance = NSAppearance(named: .aqua); await settle(400); snap(bar, "a14-light"); bar.appearance = nil; bar.dismiss()

        // The real thing
        ai.reply = nil; Assistant.status = keptStatus
        if Assistant.status() == .ready {
            clipboard.board.clearContents(); clipboard.board.setString("hey mike, the meeting yesterday went really badly and nobody new who was doing what. can we chat tomorow at 3", forType: .string); clipboard.look()
            bar.present(); await settle(300); type("fix the grammar"); await until { ai.material != nil }; var start = Date(); enter(); await until(20) { ai.question != nil && !ai.isWorking }
            print("       real AI, \(String(format: "%.1f", -start.timeIntervalSinceNow))s:", ai.answer, ai.problem ?? ""); check("the real AI fixes some text", ai.isDone && ai.answer.contains("tomorrow") && ai.answer.contains("knew") && ai.answer.contains("Mike")); await settle(300); snap(bar, "a15-real")
            start = Date(); let first = ai.answer; type("make it more formal"); enter(); await until(20) { ai.question == "make it more formal" && !ai.isWorking }
            print("       follow-up, \(String(format: "%.1f", -start.timeIntervalSinceNow))s:", ai.answer, ai.problem ?? ""); check("and follows up", ai.isDone && ai.answer != first && ai.answer.contains("3")); esc()
            for (typed, isRight) in [("make every word begin with the letter A", { (t: String) in let w = t.lowercased().split { !$0.isLetter && $0 != "'" && $0 != "’" }; return w.count > 3 && w.filter { $0.first == "a" }.count * 10 >= w.count * 3 /* it manages about two thirds at best, and varies */ }), ("remove every full stop", { !$0.contains(".") && $0.contains("laptop") }), ("swap Friday for Monday", { $0.contains("Monday") && !$0.contains("Friday") })] as [(String, (String) -> Bool)] {
                model.choose(.ask); type(typed); await settle(150); ai.use(.init(origin: .copied, text: "We are meeting on Friday to talk about the new office. Please bring your laptop and some ideas.")); ai.ask(typed)
                await until(20) { ai.question == typed && !ai.isWorking }; print("       \(typed):", ai.answer, ai.problem ?? ""); check("the real AI can: \(typed)", isRight(ai.answer)); esc(); esc()
            }
            // Just as it was first tried
            let moor = "The fog clung to the moor like damp wool. Elara walked the path, boots crunching on frost-laced earth. She found a rusted key half-buried in the mud. It felt heavy, strange. The cottage ahead had no light, yet the door stood ajar. Inside, a single candle flickered. She stepped in, the key trembling in her hand. The room held only a mirror, clouded with age. Her reflection blinked—then did not move. She pulled back, heart pounding. The mirror showed someone else. She did not know the face. The key lay on the floor, cold now."
            let story = NSTextView(frame: NSRect(x: 0, y: 0, width: 420, height: 300)); story.string = moor; story.setSelectedRange(NSRange(location: 0, length: (moor as NSString).length))
            let holder = NSWindow(contentRect: NSRect(x: 60, y: 60, width: 420, height: 300), styleMask: [.titled], backing: .buffered, defer: false); holder.isReleasedWhenClosed = false; holder.contentView = story; holder.orderFrontRegardless(); holder.makeFirstResponder(story)
            prefs.readsSelection = true; selection.notesText = { story }; model.choose(.auto); bar.dismiss(); bar.present(); await settle(300)
            func count(_ t: String) -> Int { t.split { $0.isWhitespace || $0 == "—" }.count }
            type("add a fullstop after each word"); await until { ai.material != nil }; await settle(300); check("the request is spotted in Auto", model.isAsking && model.mode == .auto); start = Date(); enter(); await until(20) { ai.question != nil && !ai.isWorking }
            print("       full stops, \(String(format: "%.1f", -start.timeIntervalSinceNow))s:", ai.answer, ai.problem ?? ""); check("and done right the first time", ai.answer.hasPrefix("The. fog. clung. to. the. moor.") && ai.answer.filter { $0 == "." }.count >= count(moor) - 1); await settle(300); snap(bar, "a23-stops")
            type("no, I wanted a comma after every word"); enter(); await until(20) { ai.question?.hasPrefix("no,") == true && !ai.isWorking }; print("       corrected:", ai.answer, ai.problem ?? ""); check("a correction starts again from the text", ai.answer.hasPrefix("The, fog, clung, to,") && !ai.answer.contains("fog.")); esc()
            for (typed, least, most) in [("cut it in half", 12, 62), ("make it shorter", 12, 80)] { type(typed); await until { ai.material != nil }; enter(); await until(25) { ai.question == typed && !ai.isWorking }; print("       \(typed), \(count(moor)) to \(count(ai.answer)):", ai.answer, ai.problem ?? ""); check("the real AI can: \(typed)", (least...most).contains(count(ai.answer))); esc() }
            bar.dismiss(); prefs.readsSelection = false; selection.notesText = { nil }; holder.orderOut(nil)
            bar.present(); await settle(300)
            model.choose(.ask)
            prefs.readsSelection = true; selection.isAllowed = { true }; selection.windowText = emailWindow; model.choose(.ask)
            for (typed, right) in [("summarise this email", "Tuesday"), ("how much will it cost in this email?", "85"), ("draft a reply to this email saying yes", "Priya")] {
                type(typed); await until { ai.material != nil }; enter(); await until(20) { ai.question == typed && !ai.isWorking }; print("       \(typed):", ai.answer, ai.problem ?? ""); check("the real AI can: \(typed)", ai.answer.contains(right)); esc()
            }
            prefs.readsSelection = false; selection.isAllowed = { false }; selection.windowText = { nil }
            model.choose(.ask)
            for typed in ["turn on dark mode", "text Mum that I'm late", "what's on tomorrow?"] {
                type(typed); enter(); await until(20) { ai.question == typed && !ai.isWorking }
                let said = ai.answer.lowercased(); print("       \(typed):", ai.answer, ai.problem ?? ""); check("the real AI says it can't: \(typed)", said.contains("can't") || said.contains("can’t") || said.contains("cannot") || said.contains("don't") || said.contains("don’t") || said.contains("do not") || said.contains("unable")); esc()
            }
            clipboard.board.clearContents(); clipboard.board.writeObjects([art]); press(9, "v", .command); type("what does this say"); enter(); await until(20) { ai.question != nil && !ai.isWorking }
            print("       picture:", ai.answer, ai.problem ?? ""); check("and reads a picture", ai.answer.lowercased().contains("closed on monday")); esc()
            clipboard.board.clearContents(); clipboard.board.setString(String(repeating: "This sentence is here to make the text far too long. ", count: 900), forType: .string); clipboard.look()
            type("make this shorter"); await until { ai.material != nil }; enter(); await until(20) { ai.question != nil && !ai.isWorking }; check("and says when text is too long", ai.problem?.contains("too long") == true); print("      ", ai.problem ?? "no problem"); bar.dismiss()
        } else { print("       skipped the real AI:", Assistant.status().problem ?? "") }

        // Settings
        let settingsModel = SettingsModel(hotKeys: [:], openNotes: {}); settingsModel.page = .ask
        let settings = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: settingsModel)))
        settings.title = "BarBuddy Settings"; settings.orderFrontRegardless(); await settle(700); snap(settings, "a16-settings")
        selection.isAllowed = { false }; prefs.readsSelection = true; await settle(1800); check("the light asks for the permission", settingsModel.light(.ask)?.colour == .amber); snap(settings, "a17-permission")
        selection.isAllowed = { true }; await settle(1800); check("and goes green by itself", settingsModel.light(.ask)?.colour == .green); snap(settings, "a18-allowed")
        if let scroll = settings.contentView?.firstSubview(of: NSScrollView.self), let page = scroll.documentView { page.scroll(NSPoint(x: 0, y: page.isFlipped ? page.bounds.maxY : 0)); await settle(400); snap(settings, "a19-limits") }
        settings.orderOut(nil); clipboard.follow(false); try? FileManager.default.removeItem(at: place); clipboard.board.releaseGlobally()
        (prefs.askEnabled, prefs.readsSelection, prefs.clipsEnabled, prefs.appsEnabled, prefs.dimsScreen, prefs.remembersText) = kept
        print(failures == 0 ? "All AI checks passed" : "\(failures) checks failed")
        exit(failures == 0 ? 0 : 1)
    }
}
#endif
