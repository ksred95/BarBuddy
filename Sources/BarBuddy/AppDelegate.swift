import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private lazy var panel = BarPanel { [weak self] in self?.showSettings() }
    private lazy var hotKey = HotKey { [weak self] in self?.panel.toggle() }
    private lazy var notesHotKey = HotKey { [weak self] in self?.notes?.toggle() }
    private var notes: NotesController?
    private lazy var settings = SettingsModel(hotKeys: [.bar: hotKey, .notes: notesHotKey], openNotes: { [weak self] in self?.notes?.show() },
                                                  moveNotes: { [weak self] in self?.notes?.moveToCloud() })
    private var settingsWindow: NSWindow?
    /// Where the settings window was last left.
    private var settingsSpot: NSPoint?
    private lazy var weather = WeatherWindow()
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMenu()
        #if DEBUG
        if let folder = SelfCheck.notesFolder { Task { await SelfCheck.runNotes(into: folder) }; return }
        if let folder = SelfCheck.aiFolder { Task { await SelfCheck.runAI(panel, into: folder) }; return }
        if let folder = SelfCheck.weatherFolder { Task { await SelfCheck.runWeather(panel, into: folder) }; return }
        if let folder = SelfCheck.sportFolder { Task { await SelfCheck.runSport(panel, into: folder) }; return }
        if let folder = SelfCheck.featuresFolder { Task { await SelfCheck.runFeatures(panel, into: folder) }; return }
        if let folder = SelfCheck.timersFolder {
            showSettings()
            Task { await SelfCheck.runTimers(panel, settingsWindow!, settings, into: folder) }
            return
        }
        if let folder = SelfCheck.folder {
            showSettings()
            Task { await SelfCheck.run(panel, settingsWindow!, into: folder) }
            return
        }
        #endif
        if Placement.isTemporary(Bundle.main.bundleURL) { return Placement.askToMove() }

        AppFinder.shared.openSettings = { [weak self] in self?.showSettings() }
        panel.model.openWeather = { [weak self] place, phrase in self?.weather.show(place, phrase) }
        settings.openWeather = { [weak self] in self?.weather.show() }
        settings.tryBar = { [weak self] in self?.panel.present() }
        settings.comeBack = { [weak self] in self?.showSettings() }
        settings.claimShortcuts()
        followMenuBarSetting()
        followNotesSetting()
        followClipsSetting()
        Task { await RateStore.refreshAll() }
        // Waking or logging back in can bring Spotlight's own shortcut back.
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { SpotlightKey.pause(Preferences.shared.pausesSpotlight) }
            }
        }

        LoginItem.followMove()
        if CloudDrive.isOn() { OldName.moveNotes(in: CloudDrive.drive) }
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: "hasLaunched") {
            defaults.set(true, forKey: "hasLaunched")
            try? LoginItem.set(true)
        }
        if Self.showsSettings(CommandLine.arguments) || settings.warnings[.bar]?.hasPrefix("That shortcut") == true { showSettings() }
        if CommandLine.arguments.contains("--show-bar") { panel.present() }
    }

    /// Whoever opens BarBuddy sees its settings, as nothing else would appear. Starting at login stays quiet.
    static func showsSettings(_ arguments: [String]) -> Bool { !arguments.contains(LoginItem.quietFlag) && !arguments.contains("--show-bar") }

    /// Opening BarBuddy again from Applications is the way in when no icon is showing.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        // Clicking the Dock icon brings notes back; otherwise this is the way to Settings.
        if let notes, notes.isOpen { notes.show() } else { showSettings() }
        return false
    }

    @objc private func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: settings)))
            window.title = "BarBuddy Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            if let settingsSpot { window.setFrameOrigin(settingsSpot) }
            NotificationCenter.default.addObserver(self, selector: #selector(settingsClosed), name: NSWindow.willCloseNotification, object: window)
            settingsWindow = window
        }
        ItemStore.shared.refresh()
        settings.isShown = true
        #if DEBUG
        if SelfCheck.isRunning { return }
        #endif
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    /// Lets go of the window once it's closed, so it doesn't use memory or keep itself up to date out of sight.
    @objc private func settingsClosed(_ note: Notification) {
        settingsSpot = settingsWindow?.frame.origin
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self, !settings.isShown, settingsWindow?.isVisible == false else { return }
            settingsWindow = nil
        }
    }

    @objc private func showBar() { panel.present() }
    @objc private func showClips() { if !panel.isVisible { panel.present() }; panel.model.showClips() }
    @objc private func showWeather() { weather.show() }
    @objc private func showNotes() { notes?.show() }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let notes, !notes.shutDown() else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "A note couldn't be saved"
        alert.informativeText = "If you quit now, its latest changes will be lost."
        alert.addButton(withTitle: "Go Back"); alert.addButton(withTitle: "Quit Anyway")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn { return .terminateNow }
        notes.show()
        Uninstaller.isWanted = false
        return .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        #if DEBUG
        if SelfCheck.isRunning { return }
        #endif
        if Uninstaller.isWanted { Uninstaller.run() } else { SpotlightKey.pause(false) }
    }

    private func followClipsSetting() {
        let on = withObservationTracking { Preferences.shared.clipsEnabled } onChange: { [weak self] in
            Task { @MainActor in self?.followClipsSetting() }
        }
        Clipboard.shared.follow(on)
    }

    private func followNotesSetting() {
        let on = withObservationTracking { Preferences.shared.notesEnabled } onChange: { [weak self] in
            Task { @MainActor in self?.followNotesSetting() }
        }
        if on { if notes == nil { notes = NotesController() } }
        else if let notes {
            if notes.shutDown() { self.notes = nil } else { Preferences.shared.notesEnabled = true; settings.claimShortcuts(); notes.show() }
        }
    }

    private func followMenuBarSetting() {
        let show = withObservationTracking { Preferences.shared.showsMenuBarIcon } onChange: { [weak self] in
            Task { @MainActor in self?.followMenuBarSetting() }
        }
        if show, statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.image = NSImage(systemSymbolName: "calendar", accessibilityDescription: "BarBuddy")
            let menu = NSMenu()
            let bar = menu.addItem(withTitle: "New Event or Reminder", action: #selector(showBar), keyEquivalent: ""); bar.target = self; bar.tag = 1
            menu.addItem(withTitle: "Clipboard History", action: #selector(showClips), keyEquivalent: "").target = self
            menu.addItem(withTitle: "Weather", action: #selector(showWeather), keyEquivalent: "").target = self
            menu.addItem(withTitle: "Notes", action: #selector(showNotes), keyEquivalent: "").target = self
            menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: "").target = self
            menu.autoenablesItems = false
            menu.delegate = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "Quit BarBuddy", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
            item.menu = menu
            statusItem = item
        } else if !show, let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.item(withTag: 1)?.title = Preferences.shared.eventsEnabled ? "New Event or Reminder" : "Open the Bar"
        menu.item(withTitle: "Weather")?.isHidden = !Preferences.shared.weatherEnabled
        menu.item(withTitle: "Notes")?.isHidden = !Preferences.shared.notesEnabled
        menu.item(withTitle: "Clipboard History")?.isHidden = !Preferences.shared.clipsEnabled
    }

    /// Never visible, but without it Copy, Paste and Undo don't work.
    private func makeMenu() -> NSMenu {
        let main = NSMenu(), app = NSMenu(), edit = NSMenu(title: "Edit"), window = NSMenu(title: "Window")
        app.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        app.addItem(withTitle: "Hide BarBuddy", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quit BarBuddy", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        window.addItem(withTitle: "Minimise", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        // These reach the notes window only while it's in front.
        let notes = NSMenu(title: "Notes")
        notes.addItem(withTitle: "New Note", action: #selector(NotesController.newNote(_:)), keyEquivalent: "n")
        notes.addItem(withTitle: "New Folder", action: #selector(NotesController.newNoteFolder(_:)), keyEquivalent: "N")
        notes.addItem(withTitle: "Search Notes", action: #selector(NotesController.searchNotes(_:)), keyEquivalent: "F")
        notes.addItem(withTitle: "Bold", action: #selector(NotesController.noteBold(_:)), keyEquivalent: "b")
        notes.addItem(withTitle: "Italic", action: #selector(NotesController.noteItalic(_:)), keyEquivalent: "i")
        notes.addItem(withTitle: "Underline", action: #selector(NotesController.noteUnderline(_:)), keyEquivalent: "u")
        notes.addItem(withTitle: "Strikethrough", action: #selector(NotesController.noteStrikethrough(_:)), keyEquivalent: "X")
        for (title, action, key) in [("Bullet Points", #selector(NotesController.noteBullets(_:)), "7"), ("Numbered List", #selector(NotesController.noteNumbers(_:)), "9")] {
            notes.addItem(withTitle: title, action: action, keyEquivalent: key).keyEquivalentModifierMask = [.command, .shift]
        }
        let find = edit.addItem(withTitle: "Find in Note", action: #selector(NSTextView.performFindPanelAction(_:)), keyEquivalent: "f")
        find.tag = Int(NSFindPanelAction.showFindPanel.rawValue)
        for menu in [app, edit, notes, window] {
            let item = NSMenuItem(); item.submenu = menu; main.addItem(item)
        }
        return main
    }
}
