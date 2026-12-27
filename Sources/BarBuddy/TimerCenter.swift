import AppKit
import BarBuddyCore
import Observation

/// Opens, places and closes the floating pills, and plays their sounds.
@MainActor @Observable
final class TimerCenter {
    static let shared = TimerCenter()

    /// Seconds on a clock that carries on while the Mac sleeps. Checks replace it to skip ahead.
    @ObservationIgnored static var now: () -> Double = { Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1e9 }

    private(set) var panels: [PillPanel] = []
    /// Set while the bar is open, so it's never hidden behind a timer.
    @ObservationIgnored private(set) var isUnderBar = false { didSet { for panel in panels + previews.values { panel.isUnderBar = isUnderBar } } }
    /// The part of the screen the bar opened on.
    @ObservationIgnored private var barArea = NSRect.zero

    /// Timers gather at the top right while the bar is open, then go back to where they were.
    func barOpened(in area: NSRect) { barArea = area; isUnderBar = true; lineUp() }
    func barClosed() { isUnderBar = false; panels.forEach { $0.goHome() } }

    /// Lines timers up from the usual top right place downwards, oldest first, starting another column if there's no room.
    func lineUp() {
        guard isUnderBar else { return }
        var x = barArea.maxX - 10, top = barArea.maxY - 6, widest: CGFloat = 0
        for panel in panels where !panel.wasPulledOut {
            if top - panel.frame.height < barArea.minY, widest > 0 { x -= widest; top = barArea.maxY - 6; widest = 0 }
            panel.lineUp(x: x, top: top)
            top -= panel.frame.height; widest = max(widest, panel.frame.width)
        }
    }
    /// Examples shown from Settings.
    private(set) var previews: [TimerKind: PillPanel] = [:]
    @ObservationIgnored private var sound: NSSound?
    @ObservationIgnored private var activity: NSObjectProtocol?
    #if DEBUG
    /// What has been played, for the checks.
    @ObservationIgnored private(set) var played: [SoftSound] = []
    #endif

    func isOpen(_ kind: TimerKind) -> Bool { panels.contains { $0.pill.kind == kind } }

    /// From one of the round buttons: opens it ready to set up.
    func open(_ kind: TimerKind) {
        guard !showExisting(kind) else { return }
        let pill = TimerPill(kind)
        add(pill)
        if kind == .stopwatch, Preferences.shared.stopwatchStartsAtOnce { pill.toggle() }
    }

    /// From typed words: starts straight away, unless a timer has no length.
    func start(_ phrase: TimerPhrase) {
        guard !showExisting(phrase.kind) else { return }
        let pill = TimerPill(phrase.kind, work: phrase.kind == .pomodoro ? phrase.seconds : nil, rest: phrase.rest,
                        seconds: phrase.kind == .timer ? phrase.seconds : nil, name: phrase.name ?? phrase.target.map { "Alarm \($0.formatted(date: .omitted, time: .shortened))" } ?? (phrase.isAlarm ? "Alarm" : ""))
        if phrase.kind != .timer || phrase.seconds != nil { pill.toggle() }
        add(pill)
    }

    /// There can be many timers, but only one stopwatch and one Pomodoro.
    private func showExisting(_ kind: TimerKind) -> Bool {
        guard kind != .timer, let panel = panels.first(where: { $0.pill.kind == kind }) else { return false }
        panel.orderFrontRegardless(); panel.bringIntoView()
        panel.pill.flash(for: 1.6)
        return true
    }

    private func add(_ pill: TimerPill) {
        let panel = PillPanel(pill)
        pill.close = { [weak self, weak panel] in
            guard let self, let panel else { return }
            pill.stop(); Entrance.leave(panel)
            panels.removeAll { $0 === panel }
            lineUp()
            runningChanged()
        }
        panel.present(avoiding: allFrames)
        panels.append(panel)
        if isUnderBar {
            panel.isUnderBar = true
            // Usually the bar is just closing. If it stays, the new one joins the line once it has popped in.
            Task { try? await Task.sleep(for: .seconds(1)); lineUp() }
        }
        runningChanged()
    }

    private var allFrames: [NSRect] { (panels + previews.values).map(\.homeFrame) }

    func setPreview(_ kind: TimerKind, _ on: Bool) {
        if on, previews[kind] == nil {
            let pill = TimerPill.sample(kind), panel = PillPanel(pill)
            pill.close = { [weak self] in self?.setPreview(kind, false) }
            panel.present(avoiding: allFrames)
            previews[kind] = panel
        } else if !on, let panel = previews.removeValue(forKey: kind) { Entrance.leave(panel) }
    }
    func hidePreviews() { for kind in previews.keys { setPreview(kind, false) } }

    /// Stops macOS slowing BarBuddy down while something is being timed. The Mac can still sleep.
    func runningChanged() {
        let running = panels.contains { $0.pill.isRunning }
        if running, activity == nil { activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Timing") }
        else if !running, let a = activity { ProcessInfo.processInfo.endActivity(a); activity = nil }
    }

    func play(_ which: SoftSound, always: Bool = false) {
        guard always || Preferences.shared.timerSounds else { return }
        #if DEBUG
        played.append(which)
        if SelfCheck.isRunning { return }
        #endif
        sound?.stop()
        sound = NSSound(data: which.wav)
        sound?.volume = Float(Preferences.shared.timerVolume)
        sound?.play()
    }
}
