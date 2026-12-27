import AppKit
import BarBuddyCore
import EventKit
import SwiftUI

/// A traffic light saying whether something will work, with a button to put it right.
struct Light {
    enum Colour { case green, amber, red, grey }
    var colour: Colour
    var title: String
    var detail = ""
    var fix: (name: String, action: @MainActor () -> Void)?

    var color: Color { switch colour { case .green: .green; case .amber: .orange; case .red: .red; case .grey: .gray } }
    var word: String { switch colour { case .green: "Ready"; case .amber: "Needs attention"; case .red: "Not working"; case .grey: "Optional" } }
}

struct LightDot: View {
    var light: Light
    var size: CGFloat = 14

    var body: some View {
        Circle().fill(light.color.gradient).frame(width: size, height: size)
            .shadow(color: light.color.opacity(light.colour == .grey ? 0 : 0.7), radius: size * 0.36).accessibilityLabel(light.word)
    }
}

struct LightRow: View {
    var light: Light

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            LightDot(light: light).padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(light.title).fontWeight(.medium)
                if !light.detail.isEmpty { Text(light.detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                if let fix = light.fix { Button(fix.name, action: fix.action).padding(.top, 4) }
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// The pages of the settings window. Most are a feature with its own switch.
enum SettingsPage: String, CaseIterable, Hashable {
    case overview, general, bar, events, sums, money, weather, sport, news, timers, clips, apps, ask, notes

    static let features: [SettingsPage] = [.events, .sums, .money, .weather, .sport, .news, .timers, .clips, .apps, .ask, .notes]

    @MainActor var name: String {
        switch self {
        case .overview: "Overview"
        case .general: "General"
        case .bar: "Bar & Shortcuts"
        case .events: "Events & Reminders"
        case .sums: "Calculator"
        case .money: "Currency"
        case .weather: "Weather"
        case .sport: Preferences.shared.footballName
        case .news: "News"
        case .timers: "Timers"
        case .clips: "Clipboard History"
        case .apps: "App Search"
        case .ask: "AI"
        case .notes: "Notes"
        }
    }

    var about: String {
        switch self {
        case .events: "Type an event or reminder in plain English."
        case .sums: "Type a sum and see the answer straight away."
        case .money: "Convert money as you type."
        case .weather: "Forecasts for anywhere, just by typing a place."
        case .sport: "Scores, fixtures and tables, just by typing a team."
        case .news: "The latest headlines, on anything you ask about."
        case .timers: "A stopwatch, timer and Pomodoro that float on your screen."
        case .clips: "Find anything you've copied and use it again."
        case .apps: "Open any app by typing its name."
        case .ask: "Ask questions, and rewrite text privately on this Mac."
        case .notes: "A simple notepad that syncs through iCloud."
        default: ""
        }
    }

    var symbol: String {
        switch self {
        case .overview: "square.grid.2x2.fill"
        case .general: "gearshape.fill"
        case .bar: "magnifyingglass"
        case .events: "calendar"
        case .sums: "plus.forwardslash.minus"
        case .money: "arrow.left.arrow.right"
        case .weather: "cloud.sun.fill"
        case .sport: "soccerball"
        case .news: "newspaper.fill"
        case .timers: "timer"
        case .clips: "list.clipboard.fill"
        case .apps: "app.fill"
        case .ask: "siri"
        case .notes: "note.text"
        }
    }

    var color: Color {
        switch self {
        case .overview: .purple
        case .general: .gray
        case .bar: .indigo
        case .events: .red
        case .sums: .blue
        case .money: .mint
        case .weather: Color(red: 1, green: 0.78, blue: 0)
        case .sport: Color(red: 0.45, green: 0.72, blue: 0.05)
        case .news: .pink
        case .timers: .orange
        case .clips: Color(white: 0.4)
        case .apps: .teal
        case .ask: Color(red: 0.34, green: 0.09, blue: 0.62)
        case .notes: Color(red: 0.93, green: 0.68, blue: 0.1)
        }
    }

    /// The feature's switch, for those that have one.
    @MainActor var toggle: Binding<Bool>? {
        let prefs = Preferences.shared
        func bind(_ key: ReferenceWritableKeyPath<Preferences, Bool>) -> Binding<Bool> { Binding { prefs[keyPath: key] } set: { if $0 || !isLastOn { prefs[keyPath: key] = $0 } } }
        return switch self {
        case .events: bind(\.eventsEnabled)
        case .sums: bind(\.sumsEnabled)
        case .money: bind(\.moneyEnabled)
        case .weather: bind(\.weatherEnabled)
        case .sport: bind(\.sportEnabled)
        case .news: bind(\.newsEnabled)
        case .timers: bind(\.timersEnabled)
        case .clips: bind(\.clipsEnabled)
        case .apps: bind(\.appsEnabled)
        case .ask: bind(\.askEnabled)
        case .notes: bind(\.notesEnabled)
        default: nil
        }
    }
    @MainActor var isOn: Bool { toggle?.wrappedValue ?? true }
    /// With every feature off there'd be nothing left to use, so the last one stays on.
    @MainActor var isLastOn: Bool { isOn && Self.features.filter(\.isOn) == [self] }
}

/// A coloured square with a symbol, as in System Settings.
struct PageTile: View {
    var page: SettingsPage
    var size: CGFloat = 22

    var body: some View {
        Image(systemName: page.symbol).font(.system(size: size * 0.52, weight: .semibold)).foregroundStyle(.white)
            .frame(width: size, height: size).background(page.color.gradient, in: .rect(cornerRadius: size * 0.26)).accessibilityHidden(true)
    }
}

@MainActor
func openPrivacy(_ pane: String) {
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
}

extension SettingsModel {
    /// How a page's feature is doing. Nil while it's turned off, or when there's nothing to say.
    func light(_ page: SettingsPage) -> Light? {
        guard page.isOn else { return nil }
        switch page {
        case .events:
            let bad = [access(.event), access(.reminder)].filter { $0.colour != .green }
            return bad.first { $0.colour == .red } ?? bad.first ?? Light(colour: .green, title: "Connected to Calendar and Reminders")
        case .sums, .timers, .apps: return Light(colour: .green, title: "Ready")
        case .money:
            let store = RateStore.shared
            if store.isFetching, store.rates == nil { return Light(colour: .grey, title: "Getting today's rates…") }
            let retry = ("Try Again", { Task { await RateStore.refreshAll(force: true) }; return () })
            guard let day = store.day else { return Light(colour: .amber, title: "No exchange rates yet", detail: "Connect to the internet once, and they'll be kept for when you're offline.", fix: retry) }
            if store.hasFailed { return Light(colour: .amber, title: "Using saved rates", detail: "New ones couldn't be fetched, usually because there's no internet. Conversions still work, with rates from \(day).", fix: retry) }
            let more = RateStore.more
            if more.hasFailed {
                return Light(colour: .amber, title: more.day == nil ? "Some rates are missing" : "Using some saved rates",
                             detail: "The main currencies are up to date. The others couldn't be fetched" + (more.day.map { ", so their rates are from \($0)." } ?? " yet."), fix: retry)
            }
            return Light(colour: .green, title: "Up to date", detail: store.note + ". New ones come out each working day.")
        case .weather:
            if WeatherStore.shared.hasFailed { return Light(colour: .amber, title: "The last forecast couldn't be fetched", detail: "Usually because there's no internet. It'll try again next time you ask.") }
            return Light(colour: .green, title: "Ready", detail: "Needs the internet. Only the place is sent, never who you are.")
        case .sport:
            if SportStore.shared.hasFailed { return Light(colour: .amber, title: "Some scores couldn't be fetched", detail: "Usually because there's no internet. It'll try again next time you ask.") }
            return Light(colour: .green, title: "Ready", detail: "Needs the internet. Only the competition is asked for, never what you typed.")
        case .news:
            if NewsStore.shared.hasFailed { return Light(colour: .amber, title: "The headlines couldn't be fetched", detail: "Usually because there's no internet. It'll try again next time you ask.") }
            return Light(colour: .green, title: "Ready", detail: "Needs the internet. What you ask about stays on this Mac.")
        case .ask:
            if let problem = aiStatus.problem {
                let fix = ("Open System Settings…", { _ = NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Siri-Settings.extension")!) })
                return switch aiStatus {
                case .turnedOff: Light(colour: .amber, title: "Apple Intelligence is off", detail: problem, fix: fix)
                case .gettingReady: Light(colour: .amber, title: "Getting ready", detail: problem)
                default: Light(colour: .grey, title: "Not available on this Mac", detail: problem)
                }
            }
            if let light = selectionLight, light.colour == .amber { return light }
            return Light(colour: .green, title: "Ready", detail: Preferences.shared.looksUpFacts ? "Text you work on stays on this Mac. Questions about facts are looked up on Wikipedia." : "Works offline. Nothing you ask leaves this Mac, except the names of small places when you ask the time there.")
        case .clips:
            let clipboard = Clipboard.shared
            if let problem = clipboard.problem { return Light(colour: .red, title: "The history isn't being saved", detail: problem) }
            switch clipboard.access {
            case .alwaysAllow: return Light(colour: .green, title: "Saving what you copy", detail: "The history stays on this Mac.")
            case .alwaysDeny:
                return Light(colour: .red, title: "macOS is blocking the clipboard", detail: "In System Settings, under Privacy & Security, allow BarBuddy to paste from other apps. Until then, nothing you copy is saved.",
                             fix: ("Open System Settings…", { openPrivacy("Privacy_Pasteboard") }))
            case .ask:
                return Light(colour: .amber, title: "Clipboard access is needed", detail: "macOS is set to ask every time. In System Settings, under Privacy & Security, set BarBuddy to Allow when pasting from other apps. Until then, nothing you copy is saved.",
                             fix: ("Open System Settings…", { openPrivacy("Privacy_Pasteboard") }))
            default:
                return Light(colour: .amber, title: "Clipboard access is needed", detail: "Until it's allowed, nothing you copy is saved.", fix: ("Allow…", { self.asking { clipboard.askForAccess() } }))
            }
        case .notes:
            guard let report = sync.report else { return Light(colour: .grey, title: "Checking…") }
            var light = Light(colour: report.isGood ? .green : .amber, title: report.title, detail: [report.detail, moveProblem].compactMap { $0 }.joined(separator: "\n"))
            switch report.fix {
            case .moveToCloud: light.fix = ("Move Notes to iCloud Drive", { self.moveProblem = self.moveNotes(); Task { await self.sync.check() } })
            case .openSettings: light.fix = ("Open System Settings…", { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preferences.AppleIDPrefPane")!) })
            case nil: break
            }
            return light
        case .bar:
            if let spotlight = spotlightLight, spotlight.colour != .green { return spotlight }
            return warnings[.bar].map { Light(colour: .amber, title: $0) }
        case .overview, .general: return nil
        }
    }

    /// Whether highlighted text can be used. Nil while that's turned off.
    var selectionLight: Light? {
        guard Preferences.shared.readsSelection else { return nil }
        if selectionIsAllowed { return Light(colour: .green, title: "Text in other apps can be used", detail: "It's read only when you ask AI about it, and it stays on this Mac.") }
        return Light(colour: .amber, title: "Accessibility access is needed", detail: "In System Settings, under Privacy & Security, open Accessibility and turn on BarBuddy. If it's already on, BarBuddy has been updated since: remove it with the minus button, then add it again.",
                     fix: ("Open System Settings…", { Selection.askForAccess(); openPrivacy("Privacy_Accessibility") }))
    }

    /// Who Command-Space belongs to. Nil when Spotlight has it and nobody minds.
    var spotlightLight: Light? {
        let prefs = Preferences.shared, isOurs = prefs.barShortcut?.isSameKeys(.commandSpace) == true
        guard prefs.pausesSpotlight else {
            guard isOurs, spotlightIsOn else { return nil }
            return Light(colour: .amber, title: "Spotlight is still using ⌘ Space", detail: "Turn off Spotlight's shortcut so that it reaches BarBuddy.", fix: ("Turn It Off", { prefs.pausesSpotlight = true; self.claimShortcuts() }))
        }
        if spotlightIsOn {
            return Light(colour: .amber, title: "Spotlight is still using ⌘ Space", detail: "In System Settings, open Keyboard, then Keyboard Shortcuts, then Spotlight, and turn off “Show Spotlight search”.",
                         fix: ("Open System Settings…", { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.keyboard?Shortcuts")!) }))
        }
        return Light(colour: .green, title: isOurs ? "⌘ Space opens the bar" : "Spotlight's shortcut is off", detail: "Spotlight gets it back if you quit BarBuddy or turn this off.")
    }

    func access(_ kind: EntryKind) -> Light {
        let store = ItemStore.shared, name = kind == .event ? "Calendar" : "Reminders"
        switch kind == .event ? store.calendarStatus : store.reminderStatus {
        case .fullAccess: return Light(colour: .green, title: name)
        case .notDetermined:
            return Light(colour: .amber, title: "\(name) access is needed", detail: kind == .event ? "Events can't be added until it's allowed." : "Reminders can't be added until it's allowed.",
                         fix: ("Allow…", { self.asking { _ = await store.requestAccess(kind) } }))
        default:
            return Light(colour: .red, title: "\(name) access is off", detail: "Turn it on for BarBuddy in System Settings, under Privacy & Security.",
                         fix: ("Open System Settings…", { openPrivacy(kind == .event ? "Privacy_Calendars" : "Privacy_Reminders") }))
        }
    }

    /// Extras that make places better, but that nothing depends on.
    var contactsLight: Light {
        switch places.contactsStatus {
        case .authorized: Light(colour: .green, title: "Contacts", detail: "Suggests addresses from your contacts.")
        case .notDetermined: Light(colour: .grey, title: "Contacts (optional)", detail: "Suggests addresses from your contacts.", fix: ("Allow…", { self.asking { await self.places.requestContacts() } }))
        default: Light(colour: .grey, title: "Contacts (optional)", detail: "Off, so addresses from your contacts aren't suggested.", fix: ("Open System Settings…", { openPrivacy("Privacy_Contacts") }))
        }
    }
    var locationLight: Light {
        if Whereabouts.shared.isAllowed { return Light(colour: .green, title: "Location", detail: "Lists nearby places first.") }
        if Whereabouts.shared.status == .notDetermined { return Light(colour: .grey, title: "Location (optional)", detail: "Lists nearby places first.", fix: ("Allow…", { self.asking { await Whereabouts.shared.requestAccess() } })) }
        return Light(colour: .grey, title: "Location (optional)", detail: "Off, so nearby places aren't listed first.", fix: ("Open System Settings…", { openPrivacy("Privacy_LocationServices") }))
    }
}
