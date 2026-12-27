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
    let sync = SyncMonitor()
    var moveProblem: String?
    /// While the clipboard history is asking whether to clear it.
    var isClearing = false
    var isResetting = false
    /// While General is asking whether to uninstall.
    var isUninstalling = false
    @ObservationIgnored let openNotes: () -> Void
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
        case .timers: timersPage
        case .clips: clipsPage
        case .apps: appsPage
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
                if let toggle = page.toggle { Toggle(page.name, isOn: toggle).labelsHidden().toggleStyle(.switch) }
            }
            if let light = model.light(page), page != .events { LightRow(light: light) }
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
                        if let toggle = page.toggle { Toggle(page.name, isOn: toggle).labelsHidden().toggleStyle(.switch).controlSize(.small) }
                        else { Text("Always on").font(.callout).foregroundStyle(.secondary).allowsHitTesting(false) }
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
                Text("Green means ready. Amber needs something from you, and red isn't working until it's put right.").font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var sumsPage: some View {
        Form {
            heading(.sums)
            if prefs.sumsEnabled {
                Section("Things to try") {
                    ForEach([("20% of 85", "17"), ("(12 + 34) × 2.5", "115"), ("20% off 50", "40"), ("square root of 144", "12")], id: \.0) { typed, answer in
                        LabeledContent(typed) { Text(answer).monospacedDigit() }
                    }
                }
                Section {
                    LabeledContent("Copy the answer") { Text("Return").foregroundStyle(.secondary) }
                    LabeledContent("Open the sum in Calculator") { Text("Click Calculator").foregroundStyle(.secondary) }
                }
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
                    Text("Shown first, and settles whose dollars “$” means.").font(.callout).foregroundStyle(.secondary)
                }
                Section {
                    LabeledContent("£5") { Text("Every currency ticked below").foregroundStyle(.secondary) }
                    LabeledContent("5 gbp to $") { Text("Just that one").foregroundStyle(.secondary) }
                    LabeledContent("5 uk to Japan") { Text("Country names work too").foregroundStyle(.secondary) }
                    LabeledContent("Copy the picked amount") { Text("Return").foregroundStyle(.secondary) }
                }
                Section { ticks(Currency.official) } header: { Text("Currencies to show") } footer: {
                    Text("Up to nine, counting the ones below. These rates come from the European Central Bank.").font(.callout).foregroundStyle(.secondary)
                }
                Section { ticks(Currency.more) } header: { Text("More currencies") } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("You can convert any of these by name or code, ticked or not. All rates are a guide: banks and cards add their own charges. Whole lists are fetched at once, so what you type is never sent.")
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

    private var clipsPage: some View {
        Form {
            heading(.clips)
            if prefs.clipsEnabled {
                Section {
                    Picker("Keep things for", selection: $prefs.clipSeconds) {
                        ForEach([(3600, "1 hour"), (86400, "1 day"), (7 * 86400, "1 week"), (14 * 86400, "2 weeks"), (30 * 86400, "1 month"), (90 * 86400, "3 months"), (0, "Until I remove them")], id: \.0) { Text($0.1).tag($0.0) }
                    }
                    Picker("Keep at most", selection: $prefs.clipLimit) { ForEach([50, 100, 200, 500], id: \.self) { Text("\($0) items").tag($0) } }
                    Toggle("Save pictures", isOn: $prefs.clipsKeepImages)
                    Toggle("Save copied files", isOn: $prefs.clipsKeepFiles)
                } header: { Text("History") } footer: {
                    Text("Text is always saved. Turning pictures or files off affects new copies only. Choosing a shorter time or fewer items removes the extra ones straight away.").font(.callout).foregroundStyle(.secondary)
                }
                .onChange(of: [prefs.clipSeconds, prefs.clipLimit]) { Clipboard.shared.tidy() }
            }
            Section {
                LabeledContent("Saved now") {
                    let clips = Clipboard.shared.clips
                    Text(clips.isEmpty ? "Nothing" : "\(clips.count == 1 ? "1 item" : "\(clips.count) items"), \(Clipboard.shared.size.formatted(.byteCount(style: .file)))").foregroundStyle(.secondary)
                }
                LabeledContent(model.isClearing ? "This can't be undone" : "Clear everything") {
                    if model.isClearing {
                        HStack {
                            Button("Cancel") { model.isClearing = false }
                            Button("Clear", role: .destructive) { Clipboard.shared.removeAll(); model.isClearing = false }.tint(.red)
                        }
                    } else { Button("Clear History…") { model.isClearing = true }.disabled(Clipboard.shared.clips.isEmpty) }
                }
                LabeledContent(model.isResetting ? "Let these be saved again?" : "Never remembered") {
                    HStack {
                        let count = Clipboard.shared.neverCount
                        Text(count == 0 ? "Nothing" : count == 1 ? "1 copy" : "\(count) copies").foregroundStyle(.secondary)
                        if model.isResetting {
                            Button("Cancel") { model.isResetting = false }
                            Button("Reset") { Clipboard.shared.forgetNever(); model.isResetting = false }
                        } else { Button("Reset…") { model.isResetting = true }.disabled(count == 0) }
                    }
                }
            } header: { Text("Privacy") } footer: {
                Text("The history stays on this Mac. It isn't synced or backed up. Passwords copied from Apple's Passwords app, Bitwarden, 1Password and similar apps aren't saved, but ones copied from a web page can be. For those, choose “Never remember this copy” beside it in the history. BarBuddy then keeps only a small scrambled fingerprint, not the copy itself. Reset lets them all be saved again.\(prefs.clipsEnabled ? "" : " Turning this off stops saving, but keeps what's already here until it's cleared.")")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onDisappear { model.isClearing = false; model.isResetting = false }
    }

    private var appsPage: some View {
        Form {
            heading(.apps)
            if prefs.appsEnabled {
                Section {
                    LabeledContent("Open the picked app") { Text("Return").foregroundStyle(.secondary) }
                    LabeledContent("Pick another") { Text("↑ ↓").foregroundStyle(.secondary) }
                    LabeledContent("Favourites") { Button("Forget Which Apps I Open") { prefs.appUses = [:] }.disabled(prefs.appUses.isEmpty) }
                } footer: {
                    Text("Apps you open most from the bar come first. If you add a day, such as “music tomorrow”, it's a reminder instead.").font(.callout).foregroundStyle(.secondary)
                }
                if prefs.barShortcut?.isSameKeys(.commandSpace) != true {
                    Section {
                        LabeledContent("Use the bar in place of Spotlight") { Button("Open It with ⌘ Space") { prefs.barShortcut = .commandSpace; model.claimShortcuts() } }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var timersPage: some View {
        Form {
            heading(.timers)
            if prefs.timersEnabled {
            Section("Stopwatch") {
                Toggle("Start as soon as it opens", isOn: $prefs.stopwatchStartsAtOnce)
                size(.stopwatch)
            }
            Section("Pomodoro") {
                LabeledContent("Work") { LengthField(seconds: $prefs.workSeconds, smallest: 60, largest: 10 * 3600) }
                LabeledContent("Rest") { LengthField(seconds: $prefs.restSeconds, smallest: 60, largest: 10 * 3600) }
                size(.pomodoro)
            }
            Section("Timer") {
                LabeledContent("Starting time") { LengthField(seconds: $prefs.timerSeconds, smallest: 1, largest: TimeText.longest) }
                size(.timer)
            }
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
                    LabeledContent("Work or a timer is over") { Button("Play") { TimerCenter.shared.play(.sparkle, always: true) } }
                    LabeledContent("Rest is over") { Button("Play") { TimerCenter.shared.play(.doubleBeep, always: true) } }
                }
            } header: { Text("Sounds") } footer: {
                Text("Type times as minutes, like 25, or in full, like 1:30:00.").font(.callout).foregroundStyle(.secondary)
            }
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
        Toggle("Remember position", isOn: Binding { prefs.rememberedPills.contains(kind.rawValue) } set: { on in
            prefs.rememberedPills.removeAll { $0 == kind.rawValue }
            if on { prefs.rememberedPills.append(kind.rawValue) }
        })
        .help("New ones open where you last dragged one to")
        Toggle("Show a preview on screen", isOn: Binding { TimerCenter.shared.previews[kind] != nil } set: { TimerCenter.shared.setPreview(kind, $0) })
    }

    private var notesPage: some View {
        Form {
            heading(.notes)
            if prefs.notesEnabled {
            Section("Opening") {
                LabeledContent("Open notes") { ShortcutRecorder(shortcut: $prefs.notesShortcut, key: .notes, model: model) }
                if let warning = model.warnings[.notes] { Label(warning, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.secondary) }
                LabeledContent("Notes window") { Button("Open Notes", action: model.openNotes) }
            }
            Section {
                Picker("Font for new notes", selection: $prefs.notesFont) {
                    ForEach(NoteFonts.families, id: \.self) { Text($0).font(Font(NoteFonts.font($0, 13) as CTFont)).tag($0) }
                }
                Toggle("Show line styles in the margin", isOn: $prefs.notesShowsStyles)
            } header: { Text("Writing") } footer: {
                Text("At the start of a line, type /t/ for a title, /h1/ for a heading, /h2/ for a subheading or /b/ for body text. <h1> works too.").font(.callout).foregroundStyle(.secondary)
            }
            } else {
                Section { Text("Turning this off hides notes but never deletes them.").font(.callout).foregroundStyle(.secondary) }
            }
        }
        .formStyle(.grouped)
    }

    private var barPage: some View {
        Form {
            Section("Shortcuts") {
                LabeledContent("Open the bar") { ShortcutRecorder(shortcut: $prefs.barShortcut, key: .bar, model: model) }
                if let warning = model.warnings[.bar] { Label(warning, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.secondary) }
                Toggle("Turn off Spotlight's shortcut (⌘ Space)", isOn: $prefs.pausesSpotlight)
                if let light = model.spotlightLight { LightRow(light: light) }
                if prefs.barShortcut?.isSameKeys(.commandSpace) == true, !prefs.appsEnabled { LabeledContent("Spotlight also opens apps") { Button("Turn On App Search") { prefs.appsEnabled = true } } }
            }
            Section("Opening") {
                LabeledContent("Opening animation") {
                    HStack {
                        Picker("Opening animation", selection: $prefs.entrance) { ForEach(Entrance.allCases, id: \.self) { Text($0.name).tag($0) } }.labelsHidden().fixedSize()
                        Button("Try It", action: model.tryBar)
                    }
                }
                Toggle("Remember unfinished text", isOn: $prefs.remembersText)
            }
            Section {
                Toggle("Dim the rest of the screen", isOn: $prefs.dimsScreen)
                if prefs.dimsScreen, ScreenDimmer.canBlur {
                    LabeledContent("Blur") {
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
                Text(prefs.dimsScreen ? "Darkens everything behind the bar while it's open. Drag the slider to see the blur behind this window. The small half-filled circle on the bar turns this on and off too." : "Darkens and softly blurs everything behind the bar while it's open.").font(.callout).foregroundStyle(.secondary)
            }
            Section("Look") {
                Picker("Font", selection: $prefs.font) {
                    ForEach(BarFont.allCases, id: \.self) { Text($0.name).font($0.font(13)).tag($0) }
                }
                Text("Dinner with Mum, tomorrow at 6pm").font(prefs.font.font(20)).frame(maxWidth: .infinity, alignment: .center).padding(.vertical, 6)
            }
            Section {
                TabOrderList(model: model)
            } header: { Text("Tab order") } footer: {
                Text("Drag to rearrange. Tab and the bar's mode list both use this order. Shift-Tab goes backwards.").font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var eventsPage: some View {
        Form {
            heading(.events)
            Section("Access") {
                LightRow(light: model.access(.event))
                LightRow(light: model.access(.reminder))
                LightRow(light: model.contactsLight)
                LightRow(light: model.locationLight)
            }
            Section("New items") {
                Picker("Calendar", selection: $prefs.calendarID) {
                    Text("Apple Calendar's default").tag("")
                    ForEach(store.calendars, id: \.calendarIdentifier) { Text($0.title).tag($0.calendarIdentifier) }
                }
                Picker("Reminder list", selection: $prefs.listID) {
                    Text("Apple Reminders' default").tag("")
                    ForEach(store.lists, id: \.calendarIdentifier) { Text($0.title).tag($0.calendarIdentifier) }
                }
                Picker("Event length", selection: $prefs.eventMinutes) {
                    ForEach([15, 30, 45, 60, 90, 120, 180], id: \.self) { Text(Self.length($0)).tag($0) }
                }
            }
            Section("Times of day") {
                ForEach(DayPart.allCases, id: \.self) { part in
                    DatePicker(part.rawValue.capitalized, selection: time(part), displayedComponents: .hourAndMinute)
                }
            }
            Section {
                Toggle("Suggest places from Apple Maps", isOn: $prefs.searchesMaps)
            } header: { Text("Places") } footer: {
                Text("Sends Apple only the words typed as a place and, if you allow it, your location. BarBuddy never saves your location. Contacts are searched on this Mac.").font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var generalPage: some View {
        Form {
            Section {
                Toggle("Start at login", isOn: $model.startsAtLogin).onChange(of: model.startsAtLogin) { _, on in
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
                Text("Puts your Mac back as it was: Spotlight's shortcut returns, BarBuddy stops opening at login, and its settings, permissions and clipboard history are deleted for good. The app goes to the Trash. Your notes, events and reminders are kept.").font(.callout).foregroundStyle(.secondary)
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
