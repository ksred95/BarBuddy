import BarBuddyCore
import Foundation
import Observation

@MainActor @Observable
final class Preferences {
    static let shared = Preferences()

    var barShortcut: Shortcut? {
        didSet {
            save(try? JSONEncoder().encode(barShortcut), "barShortcut")
            // Choosing Command-Space turns Spotlight's shortcut off, and choosing another brings it back.
            let was = oldValue?.isSameKeys(.commandSpace) == true, now = barShortcut?.isSameKeys(.commandSpace) == true
            if now, !was, !pausesSpotlight { pausesSpotlight = true; pausedForShortcut = true }
            if was, !now, pausedForShortcut { pausesSpotlight = false }
        }
    }
    /// The order Tab and the mode list go in. Auto is always first.
    var tabOrder: [EntryMode] { didSet { save(tabOrder.map(\.rawValue), "tabOrder") } }
    /// The modes in use, in Tab order.
    var modes: [EntryMode] {
        tabOrder.filter {
            switch $0 {
            case .auto, .calendar, .reminder: true
            case .stopwatch, .timer, .pomodoro: timersEnabled
            case .calculator: sumsEnabled
            case .currency: moneyEnabled
            case .apps: appsEnabled
            }
        }
    }
    /// Features that can each be turned off.
    var sumsEnabled: Bool { didSet { save(sumsEnabled, "sumsEnabled") } }
    /// Darkens and blurs the rest of the screen while the bar is open.
    var dimsScreen: Bool { didSet { save(dimsScreen, "dimsScreen") } }
    /// From 0 to 1.
    var dimBlur: Double { didSet { save(dimBlur, "dimBlur") } }
    var moneyEnabled: Bool { didSet { save(moneyEnabled, "moneyEnabled") } }
    /// The currency "$" and lists lean towards, where blank follows the Mac's region.
    var homeCode: String { didSet { save(homeCode, "homeCurrency") } }
    var home: String {
        let code = homeCode.isEmpty ? Locale.current.currency?.identifier ?? "" : homeCode
        return Currency.find(code) == nil ? "EUR" : code
    }
    /// The currencies an amount by itself is shown in.
    var moneyCodes: [String] { didSet { save(moneyCodes, "moneyCurrencies") } }
    var timersEnabled: Bool { didSet { save(timersEnabled, "timersEnabled") } }
    var clipsEnabled: Bool { didSet { save(clipsEnabled, "clipsEnabled") } }
    /// Finding and opening apps from the bar.
    var appsEnabled: Bool { didSet { save(appsEnabled, "appsEnabled") } }
    /// How often each app has been opened from the bar, so favourites come first.
    var appUses: [String: Int] { didSet { save(appUses, "appUses") } }
    /// Whether Spotlight's own Command-Space is turned off while BarBuddy runs.
    var pausesSpotlight: Bool { didSet { save(pausesSpotlight, "pausesSpotlight"); if !pausesSpotlight { pausedForShortcut = false } } }
    /// Whether that was turned on by choosing Command-Space, rather than by hand.
    private(set) var pausedForShortcut: Bool { didSet { save(pausedForShortcut, "pausedForShortcut") } }
    /// How many seconds copied things are kept, where 0 is for good, and how many of them.
    var clipSeconds: Int { didSet { save(clipSeconds, "clipSeconds") } }
    var clipLimit: Int { didSet { save(clipLimit, "clipLimit") } }
    var clipsKeepFiles: Bool { didSet { save(clipsKeepFiles, "clipsKeepFiles") } }
    var clipsKeepImages: Bool { didSet { save(clipsKeepImages, "clipsKeepImages") } }
    /// How the bar arrives.
    var entrance: Entrance { didSet { save(entrance.rawValue, "entrance") } }
    var calendarID: String { didSet { save(calendarID, "calendarID") } }
    var listID: String { didSet { save(listID, "listID") } }
    var eventMinutes: Int { didSet { save(eventMinutes, "eventMinutes") } }
    /// Minutes after midnight for each part of the day.
    var dayParts: [String: Int] { didSet { save(dayParts, "dayParts") } }
    var remembersText: Bool { didSet { save(remembersText, "remembersText") } }
    var font: BarFont { didSet { save(font.rawValue, "barFont") } }
    /// Whether place names are looked up with Apple Maps, which needs the internet.
    var searchesMaps: Bool { didSet { save(searchesMaps, "searchesMaps") } }
    /// Notes are an optional extra, off until turned on in Settings.
    var notesEnabled: Bool { didSet { save(notesEnabled, "notesEnabled") } }
    var notesShortcut: Shortcut? { didSet { save(try? JSONEncoder().encode(notesShortcut), "notesShortcut") } }
    var notesFont: String { didSet { save(notesFont, "notesFont") } }
    /// The faint <h1>, <b> and so on beside each line.
    var notesShowsStyles: Bool { didSet { save(notesShowsStyles, "notesShowsStyles") } }
    /// Chosen only if iCloud Drive is turned off.
    var notesOnThisMac: Bool { didSet { save(notesOnThisMac, "notesOnThisMac") } }
    /// Starting lengths for timers, in seconds.
    var workSeconds: Int { didSet { save(workSeconds, "workSeconds") } }
    var restSeconds: Int { didSet { save(restSeconds, "restSeconds") } }
    var timerSeconds: Int { didSet { save(timerSeconds, "timerSeconds") } }
    /// Whether the stopwatch button starts it, or just opens it.
    var stopwatchStartsAtOnce: Bool { didSet { save(stopwatchStartsAtOnce, "stopwatchStartsAtOnce") } }
    /// How big each kind of pill is, where 1 is the normal size.
    var pillScales: [String: Double] { didSet { save(pillScales, "pillSizes") } }
    /// What the normal size is, compared with the sizes the pill was designed in.
    static let normalPill = 1.15
    /// Kinds that open where they were last dragged to, and where that was.
    var rememberedPills: [String] { didSet { save(rememberedPills, "rememberedPills") } }
    var pillSpots: [String: [Double]] { didSet { save(pillSpots, "pillSpots") } }
    var timerSounds: Bool { didSet { save(timerSounds, "timerSounds") } }
    var timerVolume: Double { didSet { save(timerVolume, "timerVolume") } }
    var showsMenuBarIcon: Bool { didSet { save(showsMenuBarIcon, "showsMenuBarIcon") } }

    private init() {
        let d = UserDefaults.standard
        if let data = d.data(forKey: "barShortcut") {
            barShortcut = try? JSONDecoder().decode(Shortcut?.self, from: data)
        } else { barShortcut = .optionSpace }
        // The older setting only chose between Calendar and Reminder first.
        tabOrder = EntryMode.order(d.stringArray(forKey: "tabOrder") ?? (d.object(forKey: "calendarFirst") as? Bool == false ? ["reminder", "calendar"] : []))
        sumsEnabled = d.object(forKey: "sumsEnabled") as? Bool ?? true
        dimsScreen = d.object(forKey: "dimsScreen") as? Bool ?? false
        dimBlur = min(1, max(0, d.object(forKey: "dimBlur") as? Double ?? 0.25))
        moneyEnabled = d.object(forKey: "moneyEnabled") as? Bool ?? true
        homeCode = d.string(forKey: "homeCurrency") ?? ""
        moneyCodes = d.stringArray(forKey: "moneyCurrencies") ?? ["GBP", "USD", "EUR", "JPY", "AUD", "CAD", "CHF"]
        timersEnabled = d.object(forKey: "timersEnabled") as? Bool ?? true
        clipsEnabled = d.object(forKey: "clipsEnabled") as? Bool ?? true
        appsEnabled = d.object(forKey: "appsEnabled") as? Bool ?? true
        appUses = d.dictionary(forKey: "appUses") as? [String: Int] ?? [:]
        pausesSpotlight = d.bool(forKey: "pausesSpotlight")
        pausedForShortcut = d.bool(forKey: "pausedForShortcut")
        clipSeconds = d.object(forKey: "clipSeconds") as? Int ?? 7 * 86400
        clipLimit = d.object(forKey: "clipLimit") as? Int ?? 200
        clipsKeepFiles = d.object(forKey: "clipsKeepFiles") as? Bool ?? true
        clipsKeepImages = d.object(forKey: "clipsKeepImages") as? Bool ?? true
        entrance = Entrance(rawValue: d.string(forKey: "entrance") ?? "") ?? .pop
        calendarID = d.string(forKey: "calendarID") ?? ""
        listID = d.string(forKey: "listID") ?? ""
        eventMinutes = d.object(forKey: "eventMinutes") as? Int ?? 60
        var parts: [String: Int] = [:]
        for (part, time) in ParserSettings.standardDayParts { parts[part.rawValue] = time.hour * 60 + time.minute }
        dayParts = parts.merging(d.dictionary(forKey: "dayParts") as? [String: Int] ?? [:]) { $1 }
        remembersText = d.bool(forKey: "remembersText")
        font = BarFont(rawValue: d.string(forKey: "barFont") ?? "") ?? .futura
        searchesMaps = d.object(forKey: "searchesMaps") as? Bool ?? true
        notesEnabled = d.bool(forKey: "notesEnabled")
        if let data = d.data(forKey: "notesShortcut") {
            notesShortcut = try? JSONDecoder().decode(Shortcut?.self, from: data)
        } else { notesShortcut = .controlSpace }
        notesFont = d.string(forKey: "notesFont") ?? "Futura"
        notesShowsStyles = d.object(forKey: "notesShowsStyles") as? Bool ?? true
        notesOnThisMac = d.bool(forKey: "notesOnThisMac")
        workSeconds = d.object(forKey: "workSeconds") as? Int ?? 25 * 60
        restSeconds = d.object(forKey: "restSeconds") as? Int ?? 5 * 60
        timerSeconds = d.object(forKey: "timerSeconds") as? Int ?? 5 * 60
        stopwatchStartsAtOnce = d.bool(forKey: "stopwatchStartsAtOnce")
        // Sizes chosen before the normal size went up stay as big as they were.
        pillScales = d.dictionary(forKey: "pillSizes") as? [String: Double]
            ?? (d.dictionary(forKey: "pillScales") as? [String: Double] ?? [:]).mapValues { $0 / Self.normalPill }
        rememberedPills = d.stringArray(forKey: "rememberedPills") ?? []
        pillSpots = d.dictionary(forKey: "pillSpots") as? [String: [Double]] ?? [:]
        timerSounds = d.object(forKey: "timerSounds") as? Bool ?? true
        timerVolume = d.object(forKey: "timerVolume") as? Double ?? 0.7
        showsMenuBarIcon = d.bool(forKey: "showsMenuBarIcon")
    }

    private func save(_ value: Any?, _ key: String) { UserDefaults.standard.set(value, forKey: key) }

    func scale(_ kind: TimerKind) -> Double { min(2, max(0.8, pillScales[kind.rawValue] ?? 1)) }

    func parserSettings(calendars: [String], lists: [String]) -> ParserSettings {
        let locale = Locale.current
        let order = DateFormatter.dateFormat(fromTemplate: "dM", options: 0, locale: locale) ?? "d/M"
        let clock = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale) ?? "h a"
        var parts: [DayPart: TimeOfDay] = [:]
        for part in DayPart.allCases { let m = dayParts[part.rawValue] ?? 540; parts[part] = TimeOfDay(m / 60, m % 60) }
        return ParserSettings(
            now: Date(), calendar: .current,
            dayFirst: (order.firstIndex(of: "d") ?? order.startIndex) < (order.firstIndex(of: "M") ?? order.endIndex),
            uses24Hour: !clock.contains("a"), dayParts: parts, defaultMinutes: eventMinutes,
            calendarNames: calendars, listNames: lists)
    }
}
