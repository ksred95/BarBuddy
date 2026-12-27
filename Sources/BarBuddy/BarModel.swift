import BarBuddyCore
import EventKit
import Foundation
import Observation
import SwiftUI

/// Everything needed to create an item, from typed words and buttons together.
struct Draft {
    var entry: Entry
    var container: EKCalendar?
    var place: Place?
    var isFree = false
}

/// A value set with a button. It lasts until the matching words are retyped,
/// so whichever was changed last wins.
struct Manual<Value: Equatable> {
    private(set) var value: Value?
    private var words: String?

    mutating func set(_ value: Value, over words: String?) { self.value = value; self.words = words ?? "" }
    mutating func current(_ words: String?) -> Value? {
        if value != nil, self.words != (words ?? "") { value = nil }
        return value
    }
}

@MainActor @Observable
final class BarModel {
    enum Panel { case times, place, notes, link }
    struct Times: Equatable { var start: Date, end: Date, hasTime: Bool, isAllDay: Bool }

    /// What is in the text field: the entry itself, or the reply to a prompt.
    var input = "" { didSet { if input != oldValue { inputChanged() } } }
    private(set) var mode: EntryMode = .auto
    private(set) var draft: Draft?
    /// Set when Return will start a timer.
    private(set) var timer: TimerPhrase?
    /// Set when the text is a calculation.
    private(set) var sum: Sum?
    /// Set when the text is an amount of money.
    private(set) var money: MoneyPhrase?
    private(set) var selectedMoney = 0
    /// The amount that was just copied.
    private(set) var copiedMoney: String?
    /// Turns on for a moment after the answer is copied.
    private(set) var hasCopied = false
    /// Apps whose names match, best first, and the one Return opens.
    private(set) var apps: [InstalledApp] = []
    private(set) var selectedApp = 0
    /// Opens a sum in Calculator. The checks swap this, so they never open anything.
    @ObservationIgnored var openSum: (URL) -> Void = { url in
        NSWorkspace.shared.open(url, configuration: .init()) { app, _ in
            // The link isn't one Apple promises to keep, so at least open Calculator.
            if app == nil, let plain = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.calculator") {
                NSWorkspace.shared.openApplication(at: plain, configuration: .init())
            }
        }
    }
    /// Changes whenever the box below goes, so the next one never starts with old contents.
    private(set) var boxNumber = 0
    /// The list of modes, opened by clicking the mode's name.
    private(set) var isChoosingMode = false
    var highlightedMode: EntryMode?
    /// These go up to set off an animation.
    private(set) var tabPresses = 0
    private(set) var shakes = 0
    /// Turns on just after something new is shown, so its parts can move into place.
    private(set) var hasArrived = true
    private func arrive() {
        hasArrived = false
        Task { try? await Task.sleep(for: .milliseconds(25)); hasArrived = true }
    }
    /// The original text, while a missing detail is being asked for.
    private(set) var pending: String?
    private(set) var created: ItemStore.Created?
    private(set) var message: String?
    private(set) var accessProblem = false
    /// Stops the bar closing while macOS shows a permission question.
    private(set) var isBusy = false
    /// True until typing pauses, while the "..." shows.
    private(set) var isThinking = false
    private(set) var openPanel: Panel?
    private(set) var selectedSuggestion: Int?
    /// Goes up each time the text field should take the keyboard back.
    private(set) var focusRequests = 0
    var gearSpins = 0
    /// Whether the round buttons are spread out, and which one the pointer is over.
    var stackIsOpen = false
    var hoveredButton: SideButton?
    /// The label under the settings button, once the pointer has rested there a moment.
    private(set) var showsGearLabel = false
    @ObservationIgnored private var gearRest: Task<Void, Never>?

    func hoverGear(_ isOver: Bool) {
        gearRest?.cancel()
        guard isOver else { showsGearLabel = false; return }
        gearSpins += 1
        gearRest = Task {
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { showsGearLabel = true }
        }
    }
    private(set) var showsBlurLabel = false
    @ObservationIgnored private var blurRest: Task<Void, Never>?
    func hoverBlur(_ isOver: Bool) {
        blurRest?.cancel()
        guard isOver else { showsBlurLabel = false; return }
        blurRest = Task {
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { showsBlurLabel = true }
        }
    }
    // The clipboard history, which the bar turns into.
    private(set) var showsClips = false
    /// Which kind of thing the history shows.
    var clipFilter = ClipFilter.all { didSet { if clipFilter != oldValue { hoveredClip = nil; selectedClip = foundClips.first?.id } } }
    var clipSearch = "" { didSet { if clipSearch != oldValue { selectedClip = foundClips.first?.id } } }
    private(set) var selectedClip: Clip.ID?
    var hoveredClip: Clip.ID?
    private(set) var copiedClip: Clip.ID?
    private(set) var missingClip: Clip.ID?
    private var stillClips: [Clip]?
    /// The row whose "never remember" button the pointer is over.
    var hoveredNever: Clip.ID?
    /// A few words at the bottom of the history, for a moment.
    private(set) var clipNotice: String?
    @ObservationIgnored private var noticeRest: Task<Void, Never>?
    var close: () -> Void = {}
    let places = PlaceFinder()

    var entry: Entry? { draft?.entry }

    private var times = Manual<Times>()
    private var eventContainer = Manual<String>()
    private var reminderContainer = Manual<String>()
    private var repeats = Manual<Repeat?>()
    private var alert = Manual<Int?>()
    private var priority = Manual<Priority?>()
    private var place = Manual<Place?>()
    private var notes = Manual<String>()
    private var link = Manual<String>()
    private var free = false
    private var leaving: Bool?
    private var placeDraft = ""
    private var thinking: Task<Void, Never>?
    private var resolving: Task<Void, Never>?

    var settings: ParserSettings {
        let store = ItemStore.shared
        return Preferences.shared.parserSettings(calendars: store.calendars.map(\.title), lists: store.lists.map(\.title))
    }

    /// What to colour in the bar.
    var highlights: [Highlight] {
        if money != nil || sum != nil || !apps.isEmpty { return [] }
        if let timer { return timer.ranges.map { Highlight(range: $0, meaning: .when) } }
        return pending == nil ? entry?.highlights ?? [] : []
    }

    var modeName: String {
        if mode == .auto, money != nil { return "Auto (Currency)" }
        if mode == .auto, sum != nil { return "Auto (Calculator)" }
        if mode == .auto, !apps.isEmpty { return "Auto (App)" }
        if let timer { return mode == .auto ? "Auto (\(timer.kind.name))" : timer.kind.name }
        return switch mode {
        case .calendar: "Calendar"
        case .reminder: "Reminder"
        case .stopwatch, .timer, .pomodoro, .calculator, .currency, .apps: mode.name
        case .auto: entry.map { $0.kind == .event ? "Auto (Calendar)" : "Auto (Reminder)" } ?? "Auto"
        }
    }

    var placeholder: String {
        guard pending != nil else {
            return switch mode {
            case .auto: "What's on your mind?"
            case .calendar: "New event"
            case .reminder: "New reminder"
            case .stopwatch: "Press Return to start"
            case .timer: "How long? Try “pasta 8 minutes”"
            case .pomodoro: "Work and rest, like “50/10”"
            case .calculator: "Type a sum, like “20% of 85”"
            case .currency: "Type an amount, like “£5 to $”"
            case .apps: "Find an app"
            }
        }
        if entry?.missing.contains(.date) == true { return "When? Try “tomorrow morning”" }
        return "What time? Try “5pm” or “tomorrow morning”"
    }

    // MARK: Opening and closing

    func opened() {
        clear()
        gearSpins += 1
        places.refreshStatus()
        Task { await AppFinder.shared.refresh() }
        Task { await RateStore.refreshAll() }
    }

    /// Tidies up out of sight, and without animating, so nothing old shows next time.
    func clear() {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            if !Preferences.shared.remembersText { reset() }
            created = nil; message = nil; accessProblem = false; mode = .auto; openPanel = nil; isChoosingMode = false
            stackIsOpen = false; hoveredButton = nil; showsClips = false; clipFilter = .all; clipSearch = ""; copiedClip = nil; stillClips = nil; missingClip = nil; hoveredClip = nil; hoveredNever = nil; clipNotice = nil; hasCopied = false; copiedMoney = nil; isThinking = false; gearRest?.cancel(); showsGearLabel = false; hoverBlur(false)
            refresh()
        }
    }

    func reset() {
        pending = nil; input = ""; message = nil; accessProblem = false
        forgetButtons()
        draft = nil; timer = nil; sum = nil; money = nil; apps = []; isChoosingMode = false
    }

    private func forgetButtons() {
        times = .init(); eventContainer = .init(); reminderContainer = .init(); repeats = .init(); alert = .init()
        priority = .init(); place = .init(); notes = .init(); link = .init()
        free = false; leaving = nil; placeDraft = ""; openPanel = nil; selectedSuggestion = nil
        places.search(nil)
    }

    func escape() {
        if showsClips { hideClips() }
        else if isChoosingMode { isChoosingMode = false }
        else if openPanel != nil, !fieldHasKeyboard() { closePanel() }
        else if !input.isEmpty { input = "" }
        else if let text = pending { pending = nil; input = text }
        else { close() }
    }
    var fieldHasKeyboard: () -> Bool = { true }

    // MARK: Reading the text

    private func inputChanged() {
        if !input.isEmpty { created = nil }
        message = nil; accessProblem = false; selectedSuggestion = nil; isChoosingMode = false; selectedApp = 0; selectedMoney = 0; copiedMoney = nil; hasCopied = false
        if input.isEmpty, pending == nil { forgetButtons() }
        refresh()
        think()
    }

    private func think() {
        thinking?.cancel()
        guard draft != nil || timer != nil, !input.isEmpty else { isThinking = false; return }
        isThinking = true
        thinking = Task {
            try? await Task.sleep(for: .milliseconds(450))
            if !Task.isCancelled { isThinking = false }
        }
    }

    private func refresh() {
        read()
        if draft == nil, timer == nil, sum == nil, money == nil, apps.isEmpty { boxNumber += 1 }
    }

    private func read() {
        let text = pending ?? input, prefs = Preferences.shared, isAuto = mode == .auto && pending == nil
        sum = nil; apps = []; money = nil
        // These modes read only their own kind of thing.
        if !mode.makesEntry, mode.timer == nil {
            draft = nil; timer = nil; openPanel = nil; places.search(nil)
            switch mode {
            case .calculator: sum = Sum.read(text)
            case .currency: money = MoneyPhrase.readAlways(text, home: prefs.home)
            default: apps = AppFinder.shared.matches(text); selectedApp = min(selectedApp, max(0, apps.count - 1))
            }
            return
        }
        money = isAuto && prefs.moneyEnabled ? MoneyPhrase.read(text, home: prefs.home) : nil
        if money != nil { draft = nil; timer = nil; openPanel = nil; places.search(nil); return }
        sum = isAuto && prefs.sumsEnabled ? Sum.read(text) : nil
        // "12+" is on its way to being a sum, so it isn't offered as a reminder.
        if sum != nil || (isAuto && prefs.sumsEnabled && Sum.isStarted(text)) { draft = nil; timer = nil; openPanel = nil; places.search(nil); return }
        if let kind = mode.timer { timer = TimerPhrase.read(text, as: kind) }
        else if isAuto, prefs.timersEnabled, let phrase = TimerPhrase.read(text), phrase.isCertain { timer = phrase }
        else { timer = nil }
        if timer != nil { draft = nil; openPanel = nil; places.search(nil); return }
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { draft = nil; places.search(nil); return }
        let s = settings, answer = pending == nil ? nil : input
        var e = Parser.parse(text, answer: answer, mode: mode, settings: s)
        // A reminder always has a day, so words that match an app and say no day mean the app.
        if isAuto, prefs.appsEnabled, e.start == nil {
            let found = AppFinder.shared.matches(text)
            if !found.isEmpty { apps = found; selectedApp = min(selectedApp, found.count - 1); draft = nil; openPanel = nil; places.search(nil); return }
        }
        let picked = place.current(e.typed[.place])
        if e.kind == .reminder, e.arrival != nil, (picked ?? nil)?.location != nil {
            e = Parser.parse(text, answer: answer, mode: mode, placePicked: true, settings: s)
        }

        if let t = times.current(e.typed[.when]) { e.setTimes(start: t.start, end: t.end, hasTime: t.hasTime, isAllDay: t.isAllDay, s) }
        if let rule = repeats.current(e.typed[.repeats]) { e.setRepeat(rule, s) }
        if let minutes = alert.current(e.typed[.alert]) { e.alertMinutes = minutes }
        if e.kind == .reminder, let level = priority.current(e.typed[.priority]) { e.priority = level }
        if let text = notes.current(e.typed[.notes]) { e.notes = text.isEmpty ? nil : text }
        if let text = link.current(e.typed[.link]) { e.link = text.isEmpty ? nil : text }
        if e.kind == .event, let picked { e.setLocation(picked?.title, s) }

        let byWords = e.typed[.container]
        let id = e.kind == .event ? eventContainer.current(byWords) : reminderContainer.current(byWords)
        let container = ItemStore.shared.container(e.kind, id: id, name: e.container)
        draft = Draft(entry: e, container: container, place: picked ?? nil, isFree: free && e.kind == .event)

        if openPanel == .place { places.search(place.value == nil ? placeDraft : nil) }
        else { places.search(picked == nil ? (e.kind == .event ? e.location : e.arrival?.place) : nil) }
    }

    func cycleMode(backwards: Bool = false) {
        let order = Preferences.shared.modes
        let i = order.firstIndex(of: mode) ?? 0
        tabPresses += 1
        choose(order[(i + (backwards ? order.count - 1 : 1)) % order.count])
    }

    func choose(_ new: EntryMode) {
        // Only events and reminders ask questions, so the words go back in the bar.
        if !new.makesEntry, let text = pending { pending = nil; input = text }
        mode = new
        openPanel = nil; isChoosingMode = false; created = nil; message = nil
        refresh()
    }

    func toggleModes() {
        isChoosingMode.toggle()
        highlightedMode = isChoosingMode ? mode : nil
        if isChoosingMode { arrive() }
        focusRequests += 1
    }

    // MARK: Buttons

    private func words(_ meaning: Meaning) -> String? { entry?.typed[meaning] }

    func toggle(_ panel: Panel) {
        if openPanel == panel { closePanel(); return }
        if panel == .place { placeDraft = draft?.place?.title ?? entry?.location ?? entry?.arrival?.place ?? "" }
        openPanel = panel; selectedSuggestion = nil
        refresh()
    }

    func closePanel() { openPanel = nil; focusRequests += 1; refresh() }

    /// The times shown in the date editor, with sensible ones where none are set.
    var editorTimes: Times {
        get {
            let c = Calendar.current, now = Date()
            let nextHour = c.nextDate(after: now, matching: DateComponents(minute: 0), matchingPolicy: .nextTime) ?? now
            guard let e = entry, let start = e.start else {
                return Times(start: nextHour, end: nextHour.addingTimeInterval(Double(Preferences.shared.eventMinutes) * 60), hasTime: false, isAllDay: false)
            }
            return Times(start: start, end: e.end ?? start.addingTimeInterval(Double(Preferences.shared.eventMinutes) * 60), hasTime: e.hasTime, isAllDay: e.isAllDay)
        }
        set { times.set(newValue, over: words(.when)); refresh() }
    }

    /// Moving the start keeps the length the same.
    func moveStart(to date: Date) {
        var t = editorTimes
        t.end = date.addingTimeInterval(max(0, t.end.timeIntervalSince(t.start))); t.start = date
        editorTimes = t
    }

    /// Changes the time of day, turning a date into a timed entry.
    func setClock(_ date: Date) {
        var t = editorTimes
        let c = Calendar.current, p = c.dateComponents([.hour, .minute], from: date)
        let length = t.hasTime ? max(0, t.end.timeIntervalSince(t.start)) : Double(Preferences.shared.eventMinutes) * 60
        t.start = c.date(bySettingHour: p.hour!, minute: p.minute!, second: 0, of: t.start) ?? date
        t.end = t.start.addingTimeInterval(length); t.hasTime = true; t.isAllDay = false
        editorTimes = t
    }

    func setHasTime(_ on: Bool) {
        let morning = Preferences.shared.dayParts["morning"] ?? 540
        if on { setClock(Calendar.current.date(bySettingHour: morning / 60, minute: morning % 60, second: 0, of: Date()) ?? Date()) }
        else { var t = editorTimes; t.hasTime = false; t.isAllDay = false; editorTimes = t }
    }

    func setAllDay(_ on: Bool) {
        if !on { setHasTime(true); return }
        var t = editorTimes
        t.isAllDay = true; t.hasTime = false; t.end = max(t.start, t.end)
        editorTimes = t
    }

    func setContainer(_ id: String) {
        if entry?.kind == .event { eventContainer.set(id, over: words(.container)) } else { reminderContainer.set(id, over: words(.container)) }
        refresh()
    }
    func setRepeat(_ rule: Repeat?) { repeats.set(rule, over: words(.repeats)); refresh() }
    func setAlert(_ minutes: Int?) { alert.set(minutes, over: words(.alert)); refresh() }
    func setPriority(_ level: Priority?) { priority.set(level, over: words(.priority)); refresh() }
    func setFree(_ on: Bool) { free = on; refresh() }

    var notesText: String { get { entry?.notes ?? "" } set { notes.set(newValue, over: words(.notes)); refresh() } }
    var linkText: String { get { entry?.link ?? "" } set { link.set(newValue, over: words(.link)); refresh() } }

    // MARK: Removing details

    /// Whether a detail was typed or chosen, rather than filled in by default.
    func canRemove(_ meaning: Meaning) -> Bool {
        if let typed = words(meaning), !typed.isEmpty { return true }
        return switch meaning {
        case .when: times.value != nil
        case .repeats: (repeats.value ?? nil) != nil
        case .place: (place.value ?? nil) != nil
        case .container: (entry?.kind == .event ? eventContainer.value : reminderContainer.value) != nil
        case .priority: (priority.value ?? nil) != nil
        case .alert: (alert.value ?? nil) != nil
        case .notes: !notesText.isEmpty
        case .link: !linkText.isEmpty
        }
    }

    /// Removes a detail, along with any typed words that asked for it.
    func remove(_ meaning: Meaning) {
        let ranges = (entry?.highlights ?? []).filter { $0.meaning == meaning }.map(\.range)
        switch meaning {
        case .when: times = .init(); if pending != nil { input = "" }
        case .repeats: repeats = .init()
        case .place: place = .init(); placeDraft = ""; leaving = nil; selectedSuggestion = nil
        case .container: if entry?.kind == .event { eventContainer = .init() } else { reminderContainer = .init() }
        case .priority: priority = .init()
        case .alert: alert = .init()
        case .notes: notes = .init()
        case .link: link = .init()
        }
        openPanel = nil
        if !ranges.isEmpty {
            let text = NSMutableString(string: pending ?? input)
            var unwanted = IndexSet()
            for range in ranges { if let r = Range(range) { unwanted.formUnion(IndexSet(integersIn: r)) } }
            for r in unwanted.rangeView.reversed() where r.upperBound <= text.length { text.replaceCharacters(in: NSRange(r), with: " ") }
            let tidy = (text as String).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if pending != nil { pending = tidy } else { input = tidy }
        }
        focusRequests += 1
        refresh()
    }

    // MARK: Places

    var isLeaving: Bool { get { leaving ?? entry?.arrival?.leaving ?? false } set { leaving = newValue } }

    var placeText: String {
        get { placeDraft }
        set {
            guard newValue != placeDraft else { return }
            placeDraft = newValue; selectedSuggestion = nil
            place = .init()
            // An event can have any words as its place; a reminder needs a real one.
            if entry?.kind == .event { place.set(newValue.isEmpty ? nil : Place(title: newValue), over: words(.place)) }
            refresh()
            places.search(newValue)
        }
    }

    var suggestions: [PlaceSuggestion] { pending == nil || openPanel == .place ? places.suggestions : [] }

    func moveSelection(_ step: Int) -> Bool {
        if isChoosingMode {
            let order = Preferences.shared.modes, i = order.firstIndex(of: highlightedMode ?? mode) ?? 0
            highlightedMode = order[(i + step + order.count) % order.count]
            return true
        }
        if money != nil { selectedMoney = min(max(0, selectedMoney + step), max(0, moneyRows.count - 1)); return true }
        if !apps.isEmpty { selectedApp = min(max(0, selectedApp + step), apps.count - 1); return true }
        let count = suggestions.count
        guard count > 0 else { return false }
        if let i = selectedSuggestion { selectedSuggestion = i + step < 0 ? nil : min(i + step, count - 1) }
        else if step > 0 { selectedSuggestion = 0 }
        return true
    }

    func pick(_ s: PlaceSuggestion) {
        selectedSuggestion = nil
        if s.source == .askForContacts {
            isBusy = true
            Task { await places.requestContacts(); isBusy = false; focusRequests += 1 }
            return
        }
        if s.source == .askForLocation {
            isBusy = true
            Task { await Whereabouts.shared.requestAccess(); isBusy = false; focusRequests += 1 }
            return
        }
        let over = words(.place)
        place.set(Place(title: s.title, address: s.subtitle), over: over)
        openPanel = nil; focusRequests += 1
        refresh()
        resolving = Task {
            let found = await places.resolve(s)
            // Skip if something else was typed or picked meanwhile.
            guard let now = place.value ?? nil, now.title == s.title, now.address == s.subtitle else { return }
            place.set(found, over: over)
            refresh()
            if entry?.kind == .reminder, found.location == nil {
                place = .init(); refresh()
                message = "Couldn't find that place on the map, so it can't trigger a reminder."
            }
        }
    }

    // MARK: Creating

    func submit() {
        guard !isBusy else { return }
        if isChoosingMode { choose(highlightedMode ?? mode); return }
        if let i = selectedSuggestion, suggestions.indices.contains(i) { pick(suggestions[i]); return }
        refresh()
        if money != nil { finishMoney(); return }
        if let sum { finish(sum); return }
        if apps.indices.contains(selectedApp) { launch(apps[selectedApp]); return }
        if let timer { startTimer(timer); return }
        guard let entry else {
            guard !input.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            switch mode {
            case .calculator: message = "That isn't a sum I can read. Try “20% of 85”."; shakes += 1
            case .currency: message = "I couldn't read that amount. Try “£5 to dollars”."; shakes += 1
            case .apps: message = "No app matches that."; shakes += 1
            default: break
            }
            return
        }
        if entry.missing.contains(.title) { message = "Add a name for it first."; shakes += 1; return }
        if !entry.missing.isEmpty {
            if pending == nil { let text = input; pending = text; input = ""; refresh() }
            else if !input.isEmpty { message = "I couldn't read that. Try “5pm” or “tomorrow morning”."; shakes += 1 }
            return
        }
        isBusy = true
        Task {
            defer { isBusy = false }
            await resolving?.value
            guard await ItemStore.shared.requestAccess(entry.kind) else {
                message = ItemStore.Problem.noAccess(entry.kind).localizedDescription
                accessProblem = true
                return
            }
            refresh()
            guard let draft else { return }
            do {
                let made = try ItemStore.shared.create(draft, leaving: isLeaving)
                reset()
                created = made
                arrive()
            } catch { message = error.localizedDescription }
        }
    }

    /// Return copies the answer, then gets out of the way so it can be pasted.
    private func finish(_ sum: Sum) {
        guard sum.value != nil else { shakes += 1; return }
        guard !hasCopied else { reset(); close(); return }
        copyAnswer()
        Task {
            try? await Task.sleep(for: .milliseconds(480))
            if self.sum == sum, hasCopied { reset(); close() }
        }
    }

    func openInCalculator() {
        guard let link = sum?.link, sum?.value != nil else { return }
        reset(); close()
        openSum(link)
    }

    /// Set by the bar's window, to dim or clear the screen while it's open.
    @ObservationIgnored var dimmingChanged: () -> Void = {}
    /// The small button on the bar. The blur's strength is kept.
    func toggleDimming() {
        Preferences.shared.dimsScreen.toggle()
        dimmingChanged(); focusRequests += 1
    }

    // MARK: Money

    struct MoneyRow: Identifiable, Equatable {
        var currency: Currency
        var text: String
        var id: String { currency.code }
    }

    /// The conversions to show: just the one asked for, or the most used with the user's own first.
    var moneyRows: [MoneyRow] {
        guard let money, let rates = RateStore.all else { return [] }
        let prefs = Preferences.shared
        let codes = money.to.map { [$0.code] } ?? ([prefs.home] + Currency.all.map(\.code).filter { $0 != prefs.home && prefs.moneyCodes.contains($0) }).filter { $0 != money.from.code }
        return codes.compactMap { code in
            guard let currency = Currency.find(code), let value = rates.convert(money.amount, money.from.code, code) else { return nil }
            return MoneyRow(currency: currency, text: currency.write(value))
        }
    }

    /// For example "1 GBP = 1.2775 USD".
    var moneyRate: String? {
        guard let money, let to = money.to, let one = RateStore.all?.convert(1, money.from.code, to.code) else { return nil }
        let figures = (one as NSDecimalNumber).doubleValue.formatted(.number.precision(.significantDigits(1...5)).grouping(.automatic))
        return "1 \(money.from.code) = \(figures) \(to.code)"
    }

    func hoverMoney(_ i: Int) { selectedMoney = i }

    /// Copies one of the amounts. The tick stays for a moment.
    func copyMoney(_ row: MoneyRow) {
        Clipboard.shared.put(row.text)
        copiedMoney = row.id; focusRequests += 1
        let copied = money
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            if money == copied, copiedMoney == row.id { copiedMoney = nil }
        }
    }

    /// Return copies the picked amount, then gets out of the way so it can be pasted.
    private func finishMoney() {
        let rows = moneyRows
        guard rows.indices.contains(selectedMoney) else { shakes += 1; return }
        guard copiedMoney == nil || copiedMoney != rows[selectedMoney].id else { reset(); close(); return }
        copyMoney(rows[selectedMoney])
        let copied = money
        Task {
            try? await Task.sleep(for: .milliseconds(480))
            if money == copied, copiedMoney != nil { reset(); close() }
        }
    }

    func copyAnswer() {
        if money != nil {
            if moneyRows.indices.contains(selectedMoney) { copyMoney(moneyRows[selectedMoney]) }
            return
        }
        guard let answer = sum?.plainAnswer else { return }
        Clipboard.shared.put(answer)
        hasCopied = true; focusRequests += 1
        let copied = sum
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            if sum == copied { hasCopied = false }
        }
    }

    func launch(_ app: InstalledApp) {
        reset(); close()
        AppFinder.shared.launch(app)
    }

    func hoverApp(_ i: Int) { if apps.indices.contains(i) { selectedApp = i } }

    // MARK: Clipboard history

    var foundClips: [Clip] {
        // Kept still while the tick shows, or the copied one would fly off to the top.
        let all = (stillClips ?? Clipboard.shared.clips).filter(clipFilter.includes)
        return clipSearch.trimmingCharacters(in: .whitespaces).isEmpty ? all : all.filter { $0.matches(clipSearch) }
    }

    func showClips() {
        guard Preferences.shared.clipsEnabled, !showsClips else { return }
        Clipboard.shared.look()
        Clipboard.shared.refreshAccess()
        isChoosingMode = false; stackIsOpen = false; hoveredButton = nil; created = nil; message = nil
        gearRest?.cancel(); showsGearLabel = false; hoverBlur(false)
        clipFilter = .all; clipSearch = ""; copiedClip = nil; stillClips = nil; missingClip = nil; hoveredClip = nil
        selectedClip = foundClips.first?.id
        showsClips = true; focusRequests += 1
        arrive()
    }

    func hideClips() {
        guard showsClips else { return }
        showsClips = false; hoveredClip = nil; hoveredNever = nil; clipNotice = nil; focusRequests += 1
    }

    func filterClips(_ filter: ClipFilter) {
        guard copiedClip == nil else { return }
        clipFilter = filter; focusRequests += 1
    }

    func cycleClipFilter(_ step: Int) {
        let all = ClipFilter.allCases, i = all.firstIndex(of: clipFilter) ?? 0
        filterClips(all[(i + step + all.count) % all.count])
    }

    func moveClip(_ step: Int) {
        let found = foundClips
        guard !found.isEmpty else { return }
        let i = found.firstIndex { $0.id == selectedClip } ?? (step > 0 ? -1 : found.count)
        selectedClip = found[min(max(0, i + step), found.count - 1)].id
        hoveredClip = nil
    }

    func copySelectedClip() { if let clip = foundClips.first(where: { $0.id == selectedClip }) { copy(clip) } }

    /// Copies something again, shows a tick, then gets out of the way so it can be pasted.
    func copy(_ clip: Clip) {
        guard copiedClip == nil else { return }
        selectedClip = clip.id; stillClips = Clipboard.shared.clips
        guard Clipboard.shared.copy(clip) else { stillClips = nil; missingClip = clip.id; shakes += 1; return }
        copiedClip = clip.id
        Task {
            try? await Task.sleep(for: .milliseconds(480))
            if showsClips, copiedClip == clip.id { close() }
        }
    }

    func remove(_ clip: Clip) {
        takeOut(clip) { Clipboard.shared.remove(clip.id) }
    }

    /// Removes something and doesn't save it again if it's copied another time.
    func neverRemember(_ clip: Clip) {
        takeOut(clip) { Clipboard.shared.neverRemember(clip.id) }
        guard Clipboard.shared.problem == nil else { return }
        clipNotice = "That won't be saved again"
        noticeRest?.cancel()
        noticeRest = Task { try? await Task.sleep(for: .seconds(2.5)); if !Task.isCancelled { clipNotice = nil } }
    }
    func neverRememberSelectedClip() { if let clip = foundClips.first(where: { $0.id == selectedClip }) { neverRemember(clip) } }

    private func takeOut(_ clip: Clip, _ action: () -> Void) {
        guard copiedClip == nil else { return }
        let found = foundClips, i = found.firstIndex { $0.id == clip.id } ?? 0
        action(); hoveredNever = nil
        // The next one down takes its place, so several can be removed in a row.
        if selectedClip == clip.id { let left = foundClips; selectedClip = left.isEmpty ? nil : left[min(i, left.count - 1)].id }
        focusRequests += 1
    }

    func removeSelectedClip() { if let clip = foundClips.first(where: { $0.id == selectedClip }) { remove(clip) } }

    private func startTimer(_ phrase: TimerPhrase) {
        // The bar goes first, so a timer that needs a length can take the keyboard.
        reset(); close()
        TimerCenter.shared.start(phrase)
    }

    func press(_ button: SideButton) {
        switch button {
        case .timer(let kind): openTimer(kind)
        case .clips: showClips()
        }
    }

    /// One of the round buttons beside the bar.
    func openTimer(_ kind: TimerKind) {
        close()
        TimerCenter.shared.open(kind)
    }

    func undo() {
        guard let item = created else { return }
        do {
            try ItemStore.shared.undo(item)
            created = nil
            message = "Removed “\(item.draft.entry.title)”."
        } catch { message = "Couldn't undo: \(error.localizedDescription)" }
        focusRequests += 1
    }

    func edit() {
        guard let item = created else { return }
        close()
        ItemStore.shared.openInApple(item)
    }
}

/// The round buttons beside the bar.
enum SideButton: Hashable {
    case timer(TimerKind), clips

    var name: String { switch self { case .timer(let kind): kind.name; case .clips: "Clipboard History" } }

    /// The ones whose features are turned on. Clipboard history stands by itself beside the bar, and the timers are stacked after it.
    @MainActor static var shown: [SideButton] { (Preferences.shared.clipsEnabled ? [.clips] : []) + stack }
    @MainActor static var stack: [SideButton] { Preferences.shared.timersEnabled ? TimerKind.allCases.map(SideButton.timer) : [] }
}
