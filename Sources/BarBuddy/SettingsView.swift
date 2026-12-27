import BarBuddyCore
import EventKit
import Observation
import SwiftUI

/// Held outside the views because SwiftUI's @State needs the full Xcode to build.
@MainActor @Observable
final class SettingsModel {
    enum Key { case bar, notes }
    @ObservationIgnored let hotKeys: [Key: HotKey]
    var page = SettingsPage.overview
    /// Whether the window is on screen, so nothing is checked while it isn't.
    var isShown = true
    /// Whether Spotlight still answers to Command-Space.
    private(set) var spotlightIsOn = true
    private(set) var selectionIsAllowed = Selection.shared.isAllowed()
    private(set) var aiStatus = Assistant.status()
    let sync = SyncMonitor()
    var moveProblem: String?
    /// While the clipboard history is asking whether to clear it.
    var isClearing = false
    var isResetting = false
    /// While General is asking whether to uninstall.
    var isUninstalling = false
    @ObservationIgnored let openNotes: () -> Void
    @ObservationIgnored var openWeather: () -> Void = {}
    @ObservationIgnored let moveNotes: () -> String?
    var startsAtLogin = LoginItem.isOn
    var loginProblem: String?
    var warnings: [Key: String] = [:]
    var recording: Key?
    @ObservationIgnored var monitor: Any?
    let places = PlaceFinder()
    /// The mode being dragged in the Tab order, and how far it is from its row.
    var dragged: EntryMode?
    var dragOffset: CGFloat = 0
    @ObservationIgnored private var dragStart = 0
    /// Where the list is in the window, for the checks.
    @ObservationIgnored var orderFrame = CGRect.zero
    @ObservationIgnored var tryBar: () -> Void = {}
    /// Brings the settings window back to the front.
    @ObservationIgnored var comeBack: () -> Void = {}

    /// Asks for a permission, then returns to this window. macOS otherwise goes back to whichever app was in front before.
    func asking(_ ask: @escaping @MainActor () async -> Void) {
        Task {
            await ask()
            comeBack()
            // macOS can still be switching apps as its question closes.
            try? await Task.sleep(for: .milliseconds(350))
            if isShown { comeBack() }
        }
    }

    /// Follows a drag, moving the row past its neighbours. Auto stays first.
    func drag(_ mode: EntryMode, by distance: CGFloat) {
        var order = Preferences.shared.tabOrder
        guard mode != .auto, let i = order.firstIndex(of: mode) else { return }
        if dragged != mode { dragged = mode; dragStart = i }
        let target = min(order.count - 1, max(1, dragStart + Int((distance / TabOrderList.row).rounded())))
        if target != i { order.remove(at: i); order.insert(mode, at: target); Preferences.shared.tabOrder = order }
        // Held to the ends of the list, so it can't be dragged over Auto.
        let highest = CGFloat(1 - dragStart) * TabOrderList.row, lowest = CGFloat(order.count - 1 - dragStart) * TabOrderList.row
        dragOffset = min(lowest, max(highest, distance)) - CGFloat(target - dragStart) * TabOrderList.row
    }
    func endDrag() { dragged = nil; dragOffset = 0 }

    init(hotKeys: [Key: HotKey], openNotes: @escaping () -> Void, moveNotes: @escaping () -> String? = { nil }) {
        self.hotKeys = hotKeys; self.openNotes = openNotes; self.moveNotes = moveNotes
    }

    func shortcut(_ key: Key) -> Shortcut? {
        let prefs = Preferences.shared
        return switch key {
        case .bar: prefs.barShortcut
        case .notes: prefs.notesEnabled ? prefs.notesShortcut : nil
        }
    }

    /// Keeps the lights right while the window is open.
    func watch() async {
        while !Task.isCancelled {
            Clipboard.shared.refreshAccess()
            if spotlightIsOn != SpotlightKey.isOn() { spotlightIsOn.toggle() }
            if selectionIsAllowed != Selection.shared.isAllowed() { selectionIsAllowed.toggle() }
            let ai = Assistant.status(); if aiStatus != ai { aiStatus = ai }
            try? await Task.sleep(for: .seconds(1.5))
        }
    }

    /// Claims every shortcut again and notes any problems.
    func claimShortcuts() {
        hotKeys.values.forEach { $0.register(nil) }
        warnings = [:]
        SpotlightKey.pause(Preferences.shared.pausesSpotlight)
        spotlightIsOn = SpotlightKey.isOn()
        for key in [Key.bar, .notes] {
            guard let wanted = shortcut(key) else { continue }
            if key == .notes, wanted.isSameKeys(shortcut(.bar)) { warnings[key] = "The bar already uses that shortcut. Pick a different one." }
            else if hotKeys[key]?.register(wanted) == false { warnings[key] = "That shortcut couldn't be claimed. Try another." }
            else if !wanted.isSameKeys(.commandSpace), wanted.clashesWithSystem { warnings[key] = "macOS already uses that shortcut, so it may not reach BarBuddy." }
        }
    }
}

struct SettingsView: View {
    @Bindable var prefs = Preferences.shared
    var store = ItemStore.shared
    @Bindable var model: SettingsModel

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            page.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .task(id: model.isShown) { if model.isShown { await model.watch() } }
        .task(id: model.isShown && prefs.notesEnabled) { if model.isShown, prefs.notesEnabled { await model.sync.watch() } }
        .onChange(of: prefs.notesEnabled) { model.claimShortcuts() }
        .onChange(of: prefs.pausesSpotlight) { model.claimShortcuts() }
        .onChange(of: prefs.timersEnabled) { if !prefs.timersEnabled { TimerCenter.shared.hidePreviews() } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in store.refresh(); model.places.refreshStatus() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { note in
            if (note.object as? NSWindow)?.title == "BarBuddy Settings" { TimerCenter.shared.hidePreviews(); model.isShown = false }
        }
    }

    static let size = CGSize(width: 756, height: 640)

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach([SettingsPage.overview, .bar, .general], id: \.self, content: link)
            Text("Features").font(.caption).fontWeight(.semibold).foregroundStyle(.secondary).padding(.leading, 10).padding(.top, 14).padding(.bottom, 3)
            ForEach(SettingsPage.features, id: \.self, content: link)
            Spacer()
        }
        .padding(10).frame(width: 226).background(.background.secondary)
    }

    private func link(_ page: SettingsPage) -> some View {
        let isPicked = model.page == page, light = model.light(page)
        return Button { model.page = page } label: {
            HStack(spacing: 8) {
                PageTile(page: page)
                Text(page.name).lineLimit(1).foregroundStyle(page.isOn ? .primary : .secondary)
                Spacer(minLength: 0)
                if !page.isOn { Text("Off").font(.caption).foregroundStyle(.tertiary) }
                else if let light, light.colour == .amber || light.colour == .red { LightDot(light: light, size: 9) }
            }
            .padding(.horizontal, 8).frame(height: 32)
            .background(.primary.opacity(isPicked ? 0.12 : 0), in: .rect(cornerRadius: 8)).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    @ViewBuilder private var page: some View {
        switch model.page {
        case .overview: overviewPage
        case .general: generalPage
        case .bar: barPage
        case .events: eventsPage
        case .sums: sumsPage
        case .money: moneyPage
        case .weather: weatherPage
        case .sport: sportPage
        case .news: newsPage
        case .timers: timersPage
        case .clips: clipsPage
        case .apps: appsPage
        case .ask: askPage
        case .notes: notesPage
        }
    }

    /// The top of each feature's page: what it is, its switch, and its light.
    @ViewBuilder private func heading(_ page: SettingsPage) -> some View {
        Section {
            HStack(spacing: 12) {
                PageTile(page: page, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(page.name).font(.title3).fontWeight(.semibold)
                    Text(page.about).font(.callout).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if let toggle = page.toggle { Toggle(page.name, isOn: toggle).labelsHidden().toggleStyle(.switch).disabled(page.isLastOn) }
            }
            if page.isLastOn { note("This is the only feature that's on. To turn it off, turn another one on first.") }
            // A plain "Ready" adds nothing beside a switch that's on.
            if let light = model.light(page), page != .events, light.colour != .green || !light.detail.isEmpty { LightRow(light: light) }
        }
    }

    private var overviewPage: some View {
        Form {
            Section {
                ForEach(SettingsPage.features, id: \.self) { page in
                    let light = model.light(page)
                    HStack(spacing: 12) {
                        PageTile(page: page, size: 30).allowsHitTesting(false)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(page.name).fontWeight(.medium).allowsHitTesting(false)
                            Text(page.about).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).allowsHitTesting(false)
                            if let light, light.colour == .amber || light.colour == .red {
                                HStack(spacing: 6) {
                                    Text(light.title).font(.callout).foregroundStyle(light.color).allowsHitTesting(false)
                                    if let fix = light.fix { Button(fix.name, action: fix.action).controlSize(.small) }
                                }
                                .padding(.top, 2)
                            }
                        }
                        Spacer(minLength: 8)
                        if let light { LightDot(light: light, size: 11).allowsHitTesting(false) }
                        if let toggle = page.toggle { Toggle(page.name, isOn: toggle).labelsHidden().toggleStyle(.switch).controlSize(.small).disabled(page.isLastOn) }
                        Image(systemName: "chevron.right").fontWeight(.semibold).foregroundStyle(.tertiary).frame(width: 16, height: 26).allowsHitTesting(false).accessibilityHidden(true)
                    }
                    // The whole row opens the page, right to its edges. Buttons and switches in it still work.
                    .padding(.vertical, 3)
                    .background {
                        Button { model.page = page } label: { Color.clear.contentShape(.rect) }
                            .buttonStyle(.plain).padding(-7).accessibilityLabel("\(page.name) settings")
                    }
                }
            } header: { Text("Features") } footer: {
                note("Green is ready, amber needs something from you, and red isn't working. At least one feature stays on.")
            }
        }
        .formStyle(.grouped)
    }

    private var sumsPage: some View {
        Form {
            heading(.sums)
            if prefs.sumsEnabled {
                Section("Try typing") {
                    ForEach([("20% of 85", "17"), ("(12 + 34) × 2.5", "115"), ("20% off 50", "40"), ("square root of 144", "12")], id: \.0) { Example(typed: $0.0, result: $0.1) }
                }
                Section { KeyRow(what: "Copy the answer", keys: ["return"]) } header: { Text("Keys") } footer: { note("You can also click Calculator, beside the answer, to open the sum there.") }
            }
        }
        .formStyle(.grouped)
    }

    private var moneyPage: some View {
        Form {
            heading(.money)
            if prefs.moneyEnabled {
                Section {
                    Picker("Your currency", selection: $prefs.homeCode) {
                        Text("Same as this Mac").tag("")
                        ForEach(Currency.all) { Text("\($0.flag)  \($0.name)").tag($0.code) }
                    }
                } footer: {
                    note("Shown first in the results. It also decides which country's dollar “$” means.")
                }
                Section("Try typing") {
                    Example(typed: "£5", result: "All the currencies you've ticked")
                    Example(typed: "5 gbp to usd", result: "US dollars only")
                    Example(typed: "5 uk to japan", result: "Japanese yen only")
                }
                Section("Keys") {
                    KeyRow(what: "Copy the highlighted amount", keys: ["return"])
                    KeyRow(what: "Highlight another", keys: ["arrow.up", "arrow.down"])
                }
                Section { ticks(Currency.official) } header: { Text("Currencies to show") } footer: {
                    note("Choose up to nine. You can still convert to any other by naming it.")
                }
                Section { ticks(Currency.more) } header: { Text("More currencies") } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Rates are a guide, as banks and cards add their own charges. What you type is never sent anywhere.")
                        Text("The main rates come from the European Central Bank.")
                        Link(RateStore.credit.name, destination: RateStore.credit.url)
                    }
                    .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .task(id: prefs.moneyEnabled) { await RateStore.refreshAll() }
    }

    private func ticks(_ currencies: [Currency]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading, spacing: 9) {
            ForEach(currencies) { currency in
                Toggle("\(currency.flag)  \(currency.name)", isOn: Binding { prefs.moneyCodes.contains(currency.code) } set: { on in
                    prefs.moneyCodes.removeAll { $0 == currency.code }
                    if on { prefs.moneyCodes.append(currency.code) }
                })
                .toggleStyle(.checkbox).lineLimit(1)
                .disabled(!prefs.moneyCodes.contains(currency.code) && prefs.moneyCodes.count >= 9)
            }
        }
    }

    private var weatherPage: some View {
        let store = WeatherStore.shared
        return Form {
            heading(.weather)
            if prefs.weatherEnabled {
                Section("Try typing") {
                    Example(typed: "Bedford weather", result: "The weather there now")
                    Example(typed: "New York rain tomorrow", result: "How much, and when")
                    Example(typed: "sunset in Paris, Texas", result: "Just the sunset")
                    Example(typed: "weather", result: "All your favourites")
                }
                Section("Keys") {
                    KeyRow(what: "Open the full forecast", keys: ["return"])
                    KeyRow(what: "Choose another place with that name", keys: ["arrow.up", "arrow.down"])
                }
                Section {
                    ForEach(store.favourites) { place in
                        LabeledContent {
                            Button { store.toggle(place) } label: { Image(systemName: "minus.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain).help("Remove").accessibilityLabel("Remove \(place.name)")
                        } label: { Text(place.name); Text(place.detail) }
                    }
                    Button(store.favourites.isEmpty ? "Add Favourites…" : "Open Weather…", action: model.openWeather)
                } header: { Text("Favourites") } footer: { note("Typing just “weather” shows these, up to \(WeatherStore.most). Add one with the star beside any forecast.") }
                Section("Units") {
                    Picker("Temperature", selection: $prefs.weatherDegrees) { Text("Same as this Mac").tag(""); Text("Celsius").tag("c"); Text("Fahrenheit").tag("f") }
                    Picker("Wind", selection: $prefs.weatherWind) { Text("Same as this Mac").tag(""); Text("Miles per hour").tag("mph"); Text("Kilometres per hour").tag("kmh"); Text("Metres per second").tag("ms") }
                    Picker("Rain and snow", selection: $prefs.weatherRain) { Text("Same as this Mac").tag(""); Text("Millimetres and centimetres").tag("mm"); Text("Inches").tag("in") }
                }
                Section {} footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("The words you type as a place are sent to Open-Meteo to find it. If it can't, Apple Maps is asked, unless you've turned Maps off under Events & Reminders. Your favourites stay on this Mac.")
                        Link(WeatherStore.credit.name, destination: WeatherStore.credit.url)
                    }
                    .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var sportPage: some View {
        Form {
            heading(.sport)
            if prefs.sportEnabled {
                Section { Toggle("Call it Soccer", isOn: $prefs.saysSoccer) } footer: { note("Changes the name of this module everywhere in BarBuddy. You can type “football” or “soccer” either way.") }
                Section("Try typing") {
                    Example(typed: "Arsenal", result: "Score, next match and form")
                    Example(typed: "Man Utd fixtures", result: "What's coming up")
                    Example(typed: "Premier League table", result: "The whole table")
                    Example(typed: "\(prefs.footballName.lowercased()) scores", result: "Everything on today")
                }
                Section("Keys") {
                    KeyRow(what: "See fixtures, results and the table", keys: ["return"])
                    KeyRow(what: "Move between them", keys: ["arrow.up", "arrow.down"])
                }
                Section {
                    LabeledContent("England", value: "Premier League")
                    LabeledContent("Europe", value: "Champions, Europa and Conference Leagues")
                    LabeledContent("Germany", value: "Top three leagues and the German Cup")
                    LabeledContent("Netherlands", value: "Eredivisie")
                } header: { Text("What's covered") } footer: { note("A place name by itself, like “Liverpool”, could mean anything, so add a word: “Liverpool score”.") }
                Section {} footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Scores are entered by volunteers, so live ones can lag or have gaps. The match clock is worked out from the kick-off time. BarBuddy asks only for a whole competition, never for what you typed. It gives its own name and web address, as OpenLigaDB asks, but nothing about you.")
                        Link(SportStore.credit.name, destination: SportStore.credit.url)
                    }
                    .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var newsPage: some View {
        Form {
            heading(.news)
            if prefs.newsEnabled {
                Section("Try typing") {
                    Example(typed: "news", result: "Today's top stories")
                    Example(typed: "tech news", result: "One section")
                    Example(typed: "news about Ukraine", result: "Anything you name")
                    Example(typed: "Arsenal news", result: "A team, person or place")
                }
                Section("Keys") {
                    KeyRow(what: "Open the article", keys: ["return"])
                    KeyRow(what: "Choose another", keys: ["arrow.up", "arrow.down"])
                }
                Section {} footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Headlines come from the Guardian and NPR. BarBuddy fetches their latest and searches them on this Mac, so what you ask about isn't sent. If there's nothing, you can choose to search Google News instead.")
                        Link("The Guardian", destination: URL(string: "https://www.theguardian.com")!)
                        Link("NPR", destination: URL(string: "https://www.npr.org")!)
                    }
                    .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var clipsPage: some View {
        Form {
            heading(.clips)
            if prefs.clipsEnabled {
                Section {
                    Picker("Keep copies for", selection: $prefs.clipSeconds) {
                        ForEach([(3600, "1 hour"), (86400, "1 day"), (7 * 86400, "1 week"), (14 * 86400, "2 weeks"), (30 * 86400, "1 month"), (90 * 86400, "3 months"), (0, "Until I remove them")], id: \.0) { Text($0.1).tag($0.0) }
                    }
                    Picker("Maximum number", selection: $prefs.clipLimit) { ForEach([50, 100, 200, 500], id: \.self) { Text("\($0) items").tag($0) } }
                    Toggle("Include pictures", isOn: $prefs.clipsKeepImages)
                    Toggle("Include files", isOn: $prefs.clipsKeepFiles)
                } header: { Text("What to keep") } footer: {
                    note("Choosing a shorter time or a smaller number deletes the oldest copies straight away.")
                }
                .onChange(of: [prefs.clipSeconds, prefs.clipLimit]) { Clipboard.shared.tidy() }
            }
            Section {
                LabeledContent("Saved now") {
                    let clips = Clipboard.shared.clips
                    Text(clips.isEmpty ? "Nothing" : "\(clips.count == 1 ? "1 item" : "\(clips.count) items"), \(Clipboard.shared.size.formatted(.byteCount(style: .file)))").foregroundStyle(.secondary)
                }
                LabeledContent(model.isClearing ? "This can't be undone" : "Delete the whole history") {
                    if model.isClearing {
                        HStack {
                            Button("Cancel") { model.isClearing = false }
                            Button("Clear", role: .destructive) { Clipboard.shared.removeAll(); model.isClearing = false }.tint(.red)
                        }
                    } else { Button("Clear History…") { model.isClearing = true }.disabled(Clipboard.shared.clips.isEmpty) }
                }
                LabeledContent(model.isResetting ? "Allow these to be saved again?" : "Blocked copies") {
                    HStack {
                        let count = Clipboard.shared.neverCount
                        Text(count == 0 ? "None" : count == 1 ? "1 copy" : "\(count) copies").foregroundStyle(.secondary)
                        if model.isResetting {
                            Button("Cancel") { model.isResetting = false }
                            Button("Unblock") { Clipboard.shared.forgetNever(); model.isResetting = false }
                        } else { Button("Unblock All…") { model.isResetting = true }.disabled(count == 0) }
                    }
                }
            } header: { Text("Privacy") } footer: {
                note("Copies from Apple's Passwords app, 1Password, Bitwarden and similar apps aren't saved, but a password copied from a web page can be. To block one, choose “Never remember this copy” beside it in the history.\(prefs.clipsEnabled ? "" : " Turning this off keeps what's already saved until you delete it.")")
                    .help("For each blocked copy, BarBuddy keeps only a small scrambled fingerprint, not the copy itself")
            }
        }
        .formStyle(.grouped)
        .onDisappear { model.isClearing = false; model.isResetting = false }
    }

    private var appsPage: some View {
        Form {
            heading(.apps)
            if prefs.appsEnabled {
                Section("Try typing") {
                    Example(typed: "saf", result: "Safari")
                    Example(typed: "system set", result: "System Settings")
                }
                Section("Keys") {
                    KeyRow(what: "Open the highlighted app", keys: ["return"])
                    KeyRow(what: "Highlight another", keys: ["arrow.up", "arrow.down"])
                }
                Section {
                    LabeledContent("Apps you open most come first") { Button("Reset") { prefs.appUses = [:] }.disabled(prefs.appUses.isEmpty) }
                } header: { Text("Order") } footer: { note("Reset makes BarBuddy forget which apps you open most.") }
                if prefs.barShortcut?.isSameKeys(.commandSpace) != true {
                    Section {
                        LabeledContent("Open the bar with ⌘ Space") { Button("Use ⌘ Space") { prefs.barShortcut = .commandSpace; model.claimShortcuts() } }
                    } header: { Text("Use instead of Spotlight") } footer: { note("You can change this back in Bar & Shortcuts.") }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var askPage: some View {
        Form {
            heading(.ask)
            if prefs.askEnabled {
                Section {
                    Toggle("Use text in other apps", isOn: $prefs.readsSelection)
                        .onChange(of: prefs.readsSelection) { _, on in if on, !Selection.shared.isAllowed() { Selection.askForAccess() } }
                    if model.aiStatus == .ready, let light = model.selectionLight, light.colour == .green { LightRow(light: light) }
                } header: { Text("Text in other apps") } footer: {
note("Highlight text in another app, open the bar and type “make this shorter”. Press Return to swap in the new version. With nothing highlighted, “summarise this” uses the window behind the bar. Buttons, or the up and down arrows, switch between highlighted text, the screen and your clipboard. Some apps don't share their text.\n\nThis needs the Accessibility permission, which lets an app read and control others. BarBuddy uses it only for this. If you leave it off, copy the text first instead.")
                }
                Section {
                    Toggle("Look up facts on Wikipedia", isOn: $prefs.looksUpFacts)
                } header: { Text("Facts") } footer: {
                    note("Questions such as “How old is Gordon Ramsay?” are looked up, because the AI's memory is patchy. The words of your question go to Wikipedia, with BarBuddy's name and web address but nothing about you. Text from your apps, copied text and personal questions are never sent. Turn this off and the AI answers from memory.")
                }
                Section {
                    ForEach([("Tell the time anywhere", "“Time in Thailand”"), ("Look up facts", "“How old is Gordon Ramsay?”"), ("Count days and convert units", "“5 miles in km”"), ("Rewrite, shorten or fix text", "“Make this more professional”"), ("Summarise or translate text", "“Translate this to French”"), ("Read the window behind the bar", "“Summarise this email”"), ("Count words exactly", "“How many words is this?”"), ("Answer simple questions", "“Why is the sky blue?”"),
                             ("Write short pieces", "“Write me a birthday message”"), ("Describe or read a picture", "Paste it in first with ⌘ V")], id: \.0) { able($0.0, $0.1, true) }
                } header: { Text("What it can do") } footer: {
                    note("This uses Apple Intelligence, the AI built into your Mac. It works with words and pictures, but it can't carry out actions like Siri can.")
                }
                Section {
                    ForEach([("Send messages or make calls", "“Text Mum I'm late”"), ("Play music or open files", "“Play some jazz”"), ("Change your Mac's settings", "“Turn on Dark Mode”"),
                             ("Follow the latest", "News, prices or scores"), ("Search your emails, calendar or files", "“What's on tomorrow?”")], id: \.0) { able($0.0, $0.1, false) }
                } header: { Text("What it can't do") } footer: {
                    note("AI can be wrong, so check anything important.")
                }
            }
        }
        .formStyle(.grouped)
    }

    private func able(_ what: String, _ example: String, _ can: Bool) -> some View {
        LabeledContent { Text(example).foregroundStyle(.secondary) } label: {
            Label { Text(what) } icon: { Image(systemName: can ? "checkmark.circle.fill" : "xmark.circle.fill").foregroundStyle(can ? .green : .red) }
        }
        .accessibilityElement(children: .combine).accessibilityHint(can ? "It can do this" : "It can't do this")
    }

    private var timersPage: some View {
        Form {
            heading(.timers)
            if prefs.timersEnabled {
            Section("Try typing") {
                Example(typed: "10 minute timer", result: "Starts a timer")
                Example(typed: "set an alarm for 3pm", result: "Counts down to 3pm")
                Example(typed: "stopwatch", result: "Opens a stopwatch")
                Example(typed: "pomodoro 50/10", result: "50 minutes of work, 10 of rest")
            }
            Section("Stopwatch") {
                Toggle("Start counting as soon as it opens", isOn: $prefs.stopwatchStartsAtOnce)
                size(.stopwatch)
            }
            Section("Pomodoro") {
                LabeledContent("Work") { LengthField(seconds: $prefs.workSeconds, smallest: 60, largest: 10 * 3600) }
                LabeledContent("Rest") { LengthField(seconds: $prefs.restSeconds, smallest: 60, largest: 10 * 3600) }
                size(.pomodoro)
            }
            Section {
                LabeledContent("Usual length") { LengthField(seconds: $prefs.timerSeconds, smallest: 1, largest: TimeText.longest) }
                size(.timer)
            } header: { Text("Timer") } footer: { note("To set a length, type 25 for 25 minutes, or 1:30:00 for an hour and a half.") }
            Section {
                Toggle("Play sounds", isOn: $prefs.timerSounds)
                if prefs.timerSounds {
                    LabeledContent("Volume") {
                        HStack {
                            Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                            Slider(value: $prefs.timerVolume, in: 0.1...1).labelsHidden().accessibilityLabel("Volume")
                            Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
                        }
                        .frame(width: 220)
                    }
                    LabeledContent("When a timer or work ends") { Button("Play") { TimerCenter.shared.play(.sparkle, always: true) } }
                    LabeledContent("When a rest ends") { Button("Play") { TimerCenter.shared.play(.doubleBeep, always: true) } }
                }
            } header: { Text("Sounds") }
            }
        }
        .formStyle(.grouped)
        .onChange(of: [prefs.workSeconds, prefs.timerSeconds]) { TimerCenter.shared.previews.values.forEach { $0.pill.followDefaults() } }
        .onDisappear { TimerCenter.shared.hidePreviews() }
    }

    /// The size, position and example for one kind of timer.
    @ViewBuilder private func size(_ kind: TimerKind) -> some View {
        LabeledContent("Size") {
            HStack {
                Slider(value: Binding { prefs.scale(kind) } set: { prefs.pillScales[kind.rawValue] = ($0 * 20).rounded() / 20 }, in: 0.8...2)
                    .labelsHidden().frame(width: 180).accessibilityLabel("\(kind.name) size")
                Text("\(Int((prefs.scale(kind) * 100).rounded()))%").monospacedDigit().foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
            }
        }
        Toggle("Open where I last put it", isOn: Binding { prefs.rememberedPills.contains(kind.rawValue) } set: { on in
            prefs.rememberedPills.removeAll { $0 == kind.rawValue }
            if on { prefs.rememberedPills.append(kind.rawValue) }
        })
        Toggle("Show an example on screen", isOn: Binding { TimerCenter.shared.previews[kind] != nil } set: { TimerCenter.shared.setPreview(kind, $0) })
    }

    private var notesPage: some View {
        Form {
            heading(.notes)
            if prefs.notesEnabled {
            Section("Opening") {
                LabeledContent("Shortcut") { ShortcutRecorder(shortcut: $prefs.notesShortcut, key: .notes, model: model) }
                if let warning = model.warnings[.notes] { Label(warning, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.secondary) }
                LabeledContent("Your notes") { Button("Open Notes", action: model.openNotes) }
            }
            Section {
                Picker("Font for new notes", selection: $prefs.notesFont) {
                    ForEach(NoteFonts.families, id: \.self) { Text($0).font(Font(NoteFonts.font($0, 13) as CTFont)).tag($0) }
                }
                Toggle("Show each line's style beside it", isOn: $prefs.notesShowsStyles)
            } header: { Text("Writing") }
            Section {
                ForEach([("/t/", "Title"), ("/h1/", "Heading"), ("/h2/", "Subheading"), ("/b/", "Body text")], id: \.0) { Example(typed: $0.0, result: $0.1) }
            } header: { Text("Quick styles") } footer: { note("Type one of these at the start of a line in a note.") }
            } else {
                Section { note("Your notes are kept while this is off.") }
            }
        }
        .formStyle(.grouped)
    }

    private var barPage: some View {
        Form {
            Section("Shortcuts") {
                LabeledContent("Open the bar") { ShortcutRecorder(shortcut: $prefs.barShortcut, key: .bar, model: model) }
                if let warning = model.warnings[.bar] { Label(warning, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.secondary) }
                Toggle("Stop ⌘ Space opening Spotlight", isOn: $prefs.pausesSpotlight)
                if let light = model.spotlightLight { LightRow(light: light) }
                if prefs.barShortcut?.isSameKeys(.commandSpace) == true, !prefs.appsEnabled { LabeledContent("Open apps from the bar too") { Button("Turn On App Search") { prefs.appsEnabled = true } } }
            }
            Section("Opening") {
                LabeledContent("Animation") {
                    HStack {
                        Picker("Opening animation", selection: $prefs.entrance) { ForEach(Entrance.allCases, id: \.self) { Text($0.name).tag($0) } }.labelsHidden().fixedSize()
                        Button("Try It", action: model.tryBar)
                    }
                }
                Toggle("Keep unfinished text when the bar closes", isOn: $prefs.remembersText)
            }
            Section {
                Toggle("Dim and blur the background", isOn: $prefs.dimsScreen)
                if prefs.dimsScreen, ScreenDimmer.canBlur {
                    LabeledContent("Blur strength") {
                        Slider(value: $prefs.dimBlur, in: 0...1) { Text("Blur") } minimumValueLabel: { Text("None") } maximumValueLabel: { Text("Strong") } onEditingChanged: { isDragging in
                            // Shows it for real, behind this window, for as long as the slider is held.
                            guard isDragging, let window = NSApp.windows.first(where: { $0.title == "BarBuddy Settings" }) else { ScreenDimmer.shared.hide(); return }
                            ScreenDimmer.shared.show(under: window, blur: prefs.dimBlur)
                        }
                        .labelsHidden().foregroundStyle(.secondary).frame(maxWidth: 300)
                        .onChange(of: prefs.dimBlur) { _, new in ScreenDimmer.shared.setBlur(new) }
                    }
                }
            } header: { Text("Background") } footer: {
                note("Helps the bar stand out. The half-filled circle on the bar turns this on and off too.")
            }
            Section("Font") {
                Picker("Font in the bar", selection: $prefs.font) {
                    ForEach(BarFont.allCases, id: \.self) { Text($0.name).font($0.font(13)).tag($0) }
                }
                Text("Dinner with Mum, tomorrow at 6pm").font(prefs.font.font(20)).frame(maxWidth: .infinity, alignment: .center).padding(.vertical, 6)
            }
            Section {
                TabOrderList(model: model)
            } header: { Text("Mode order") } footer: {
                note("Press Tab in the bar to move through these, or Shift-Tab to go back. Drag to change the order.")
            }
        }
        .formStyle(.grouped)
    }

    private var eventsPage: some View {
        Form {
            heading(.events)
            if prefs.eventsEnabled {
                Section("Try typing") {
                    Example(typed: "dinner with Mum tomorrow at 7pm", result: "An event")
                    Example(typed: "buy milk tomorrow", result: "A reminder")
                }
                Section("Permissions") {
                    LightRow(light: model.access(.event))
                    LightRow(light: model.access(.reminder))
                    LightRow(light: model.contactsLight)
                    LightRow(light: model.locationLight)
                }
                Section("New events and reminders") {
                    Picker("Add events to", selection: $prefs.calendarID) {
                        Text("Apple Calendar's default").tag("")
                        ForEach(store.calendars, id: \.calendarIdentifier) { Text($0.title).tag($0.calendarIdentifier) }
                    }
                    Picker("Add reminders to", selection: $prefs.listID) {
                        Text("Apple Reminders' default").tag("")
                        ForEach(store.lists, id: \.calendarIdentifier) { Text($0.title).tag($0.calendarIdentifier) }
                    }
                    Picker("Events last", selection: $prefs.eventMinutes) {
                        ForEach([15, 30, 45, 60, 90, 120, 180], id: \.self) { Text(Self.length($0)).tag($0) }
                    }
                }
                Section {
                    ForEach(DayPart.allCases, id: \.self) { part in
                        DatePicker(part.rawValue.capitalized, selection: time(part), displayedComponents: .hourAndMinute)
                    }
                } header: { Text("Times of day") } footer: { note("Used when you type a time in words, such as “lunch with Sam tomorrow afternoon”.") }
                Section {
                    Toggle("Suggest places from Apple Maps", isOn: $prefs.searchesMaps)
                } header: { Text("Places") } footer: {
                    note("Apple receives only the place you type and, if you allow it, your location. BarBuddy never saves your location.")
                }
            }
        }
        .formStyle(.grouped)
    }

    private var generalPage: some View {
        Form {
            Section {
                Toggle("Open BarBuddy when I log in", isOn: $model.startsAtLogin).onChange(of: model.startsAtLogin) { _, on in
                    guard on != LoginItem.isOn else { return }
                    do {
                        try LoginItem.set(on)
                        model.loginProblem = LoginItem.isBlocked ? "BarBuddy is turned off in System Settings, under Login Items." : nil
                    } catch {
                        model.loginProblem = "That couldn't be changed: \(error.localizedDescription)"
                        model.startsAtLogin = LoginItem.isOn
                    }
                }
                if let problem = model.loginProblem { Label(problem, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.secondary) }
                Toggle("Show menu bar icon", isOn: $prefs.showsMenuBarIcon)
                LabeledContent("BarBuddy runs in the background") { Button("Quit BarBuddy") { NSApp.terminate(nil) } }
            }
            Section {
                LabeledContent(model.isUninstalling ? "Remove BarBuddy from this Mac?" : "Uninstall") {
                    HStack {
                        if model.isUninstalling {
                            Button("Cancel") { model.isUninstalling = false }
                            Button("Uninstall", role: .destructive) { Uninstaller.isWanted = true; NSApp.terminate(nil) }
                        } else { Button("Uninstall BarBuddy…") { model.isUninstalling = true } }
                    }
                }
            } footer: {
                note("Moves BarBuddy to the Trash, deletes its settings, permissions and clipboard history for good, and gives ⌘ Space back to Spotlight. Your notes, events and reminders are kept.")
            }
        }
        .formStyle(.grouped)
        .onDisappear { model.isUninstalling = false }
    }

    private func time(_ part: DayPart) -> Binding<Date> {
        Binding {
            let m = prefs.dayParts[part.rawValue] ?? 540
            return Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date()
        } set: {
            let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
            prefs.dayParts[part.rawValue] = c.hour! * 60 + c.minute!
        }
    }

    private static func length(_ m: Int) -> String {
        Duration.seconds(m * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide))
    }
}

/// The small print under a section.
@MainActor private func note(_ words: String) -> some View { Text(words).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }

/// Something to type in the bar, drawn like the bar, and what it gives.
private struct Example: View {
    var typed: String
    var result: String

    var body: some View {
        HStack(spacing: 10) {
            Text(typed).padding(.horizontal, 11).padding(.vertical, 4).background(.primary.opacity(0.07), in: .capsule)
            Spacer(minLength: 8)
            Image(systemName: "arrow.right").font(.system(size: 10, weight: .bold)).foregroundStyle(.tertiary).accessibilityHidden(true)
            Text(result).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// What a key does, with the key drawn as on the keyboard.
private struct KeyRow: View {
    var what: String
    var keys: [String]

    var body: some View {
        LabeledContent(what) {
            HStack(spacing: 5) {
                if keys == ["return"] { Text("Return").foregroundStyle(.secondary) }
                ForEach(keys, id: \.self) { key in
                    Image(systemName: key).font(.system(size: 11, weight: .semibold)).frame(width: 26, height: 22)
                        .background(.background, in: .rect(cornerRadius: 6))
                        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.18), lineWidth: 1) }
                        .accessibilityLabel(key == "return" ? "Return" : key == "arrow.up" ? "Up arrow" : "Down arrow")
                }
            }
        }
    }
}

/// The modes in Tab order, rearranged by dragging.
struct TabOrderList: View {
    static let row: CGFloat = 34
    var model: SettingsModel

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(Preferences.shared.tabOrder.enumerated()), id: \.element) { i, mode in
                let isOff = !Preferences.shared.modes.contains(mode)
                let isDragged = model.dragged == mode
                HStack(spacing: 10) {
                    ModeGlyph(mode: mode).frame(width: 22, height: 22)
                    Text(mode.name).foregroundStyle(isOff ? .secondary : .primary)
                    Spacer()
                    if isOff { Text("Off").font(.caption).foregroundStyle(.tertiary) }
                    Image(systemName: mode == .auto ? "lock.fill" : "line.3.horizontal").foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 8).frame(height: Self.row)
                .background { if isDragged { RoundedRectangle(cornerRadius: 9).fill(.background.secondary).shadow(color: .black.opacity(0.3), radius: 7, y: 3) } }
                .contentShape(.rect)
                .scaleEffect(isDragged ? 1.02 : 1)
                .offset(y: isDragged ? model.dragOffset : 0)
                .zIndex(isDragged ? 1 : 0)
                .animation(isDragged ? nil : .spring(duration: 0.28, bounce: 0.2), value: Preferences.shared.tabOrder)
                .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global).onChanged { model.drag(mode, by: $0.translation.height) }
                    .onEnded { _ in withAnimation(.spring(duration: 0.28, bounce: 0.25)) { model.endDrag() } }, isEnabled: mode != .auto)
                .accessibilityElement(children: .combine)
                .accessibilityValue(mode == .auto ? "Always first" : "Position \(i + 1)")
                .accessibilityAction(named: "Move Up") { model.drag(mode, by: -Self.row); model.endDrag() }
                .accessibilityAction(named: "Move Down") { model.drag(mode, by: Self.row); model.endDrag() }
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.orderFrame = $0 }
    }
}

/// A length of time that can be typed, or changed a minute at a time.
private struct LengthField: View {
    @Binding var seconds: Int
    var smallest: Int, largest: Int

    var body: some View {
        HStack(spacing: 6) {
            TextField("Length", value: $seconds, format: LengthFormat(smallest: smallest, largest: largest))
                .labelsHidden().multilineTextAlignment(.trailing).monospacedDigit().frame(width: 80)
            Stepper("Length") { seconds = min(largest, (seconds / 60 + 1) * 60) } onDecrement: { seconds = max(smallest, (seconds - 1) / 60 * 60) }.labelsHidden()
        }
    }
}

private struct LengthFormat: ParseableFormatStyle {
    struct Strategy: ParseStrategy {
        var smallest: Int, largest: Int
        func parse(_ text: String) throws -> Int {
            guard let s = TimeText.read(text) else { throw CocoaError(.formatting) }
            return min(largest, max(smallest, s))
        }
    }
    var smallest: Int, largest: Int
    var parseStrategy: Strategy { Strategy(smallest: smallest, largest: largest) }
    func format(_ value: Int) -> String { TimeText.whole(value) }
}

private struct ShortcutRecorder: View {
    @Binding var shortcut: Shortcut?
    var key: SettingsModel.Key
    var model: SettingsModel

    private var isRecording: Bool { model.recording == key }

    var body: some View {
        HStack {
            Button(isRecording ? "Press a shortcut…" : shortcut?.label ?? "None") { isRecording ? stop() : start() }
            if shortcut != nil, !isRecording {
                Button { shortcut = nil; model.claimShortcuts() } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.tertiary).accessibilityLabel("Turn off shortcut")
            }
        }
        .onDisappear { if isRecording { stop() } }
        // Otherwise every shortcut would stay paused.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in if isRecording { stop() } }
    }

    private func start() {
        stop()
        // Pause them all, so pressing one while recording doesn't set it off. Spotlight would swallow Command-Space.
        SpotlightKey.pause(true)
        model.hotKeys.values.forEach { $0.register(nil) }
        model.recording = key
        model.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { stop(); return nil }
            guard let new = Shortcut(event) else { NSSound.beep(); return nil }
            shortcut = new
            stop()
            return nil
        }
    }

    private func stop() {
        if let monitor = model.monitor { NSEvent.removeMonitor(monitor) }
        model.monitor = nil; model.recording = nil
        model.claimShortcuts()
    }
}
