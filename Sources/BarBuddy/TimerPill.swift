import AppKit
import BarBuddyCore
import Observation

/// One floating stopwatch, Pomodoro or timer.
@MainActor @Observable
final class TimerPill: Identifiable {
    nonisolated let id = UUID()
    let kind: TimerKind
    /// True while its times are being chosen, before starting or while paused.
    private(set) var isSettingUp = false
    /// True once it has been started, so there is something to go back to.
    private(set) var hasStarted = false
    private(set) var isRunning = false
    private(set) var isDone = false
    private(set) var isFlashing = false { didSet { if isFlashing, !oldValue { flashBegan = Date() } } }
    /// So the glow starts bright instead of part way through a fade.
    @ObservationIgnored private(set) var flashBegan = Date()
    private(set) var time = ""
    var name = ""
    var isHovering = false
    /// Which side of the screen it is on, so it grows and shrinks away from the edge.
    var isOnRight = true
    /// An example for Settings. It looks as if it's running, but nothing is being timed.
    private(set) var isSample = false

    private(set) var stopwatch = Stopwatch()
    private(set) var pomodoro: Pomodoro
    private var countdown: Countdown

    /// The numbers being edited.
    var hours = 0
    var minutes = 0
    var seconds = 0
    var work: Int
    var rest: Int
    private var before = [0, 0, 0]

    @ObservationIgnored private var ticker: Timer?
    @ObservationIgnored private var flashUntil = 0.0
    @ObservationIgnored private var holding: Task<Void, Never>?
    /// Called when setting up starts or ends, and to close.
    @ObservationIgnored var setUpChanged: () -> Void = {}
    @ObservationIgnored var close: () -> Void = {}

    static let holdDelay = Duration.milliseconds(400), holdRate = Duration.milliseconds(130)

    init(_ kind: TimerKind, work: Int? = nil, rest: Int? = nil, seconds: Int? = nil, name: String = "") {
        let prefs = Preferences.shared
        self.kind = kind; self.name = name
        let work = work ?? prefs.workSeconds, rest = rest ?? prefs.restSeconds
        self.work = work; self.rest = rest
        pomodoro = Pomodoro(work: Double(work), rest: Double(rest))
        let length = seconds ?? prefs.timerSeconds
        countdown = Countdown(Double(length))
        split(length)
        isSettingUp = kind != .stopwatch
        update()
    }

    private var now: Double { TimerCenter.now() }

    /// The word above the time: a timer's name, or which part of a Pomodoro this is.
    var label: String { kind == .pomodoro ? (pomodoro.phase == .work ? "Work" : "Rest") : name.trimmingCharacters(in: .whitespaces) }

    // MARK: Buttons

    /// Starts, pauses or resumes. When a timer is over, starts it again.
    func toggle() {
        if isSample { return }
        if isSettingUp { finishSetUp(); return }
        if isDone { isDone = false; flashUntil = 0; countdown.restart(countdown.total, at: now) }
        else if isRunning { change { $0.pause(at: now) } }
        else { change { $0.start(at: now) } }
        hasStarted = true
        follow()
    }

    func lapOrReset() {
        if isSample { return }
        if isRunning { stopwatch.lap(at: now) } else { stopwatch.reset(); hasStarted = false }
        follow()
    }

    private func change(_ body: (inout RunningClock) -> Void) {
        switch kind {
        case .stopwatch: body(&stopwatch.clock)
        case .pomodoro: body(&pomodoro.countdown.clock)
        case .timer: body(&countdown.clock)
        }
    }

    // MARK: Choosing times

    /// Opens the time for changing. Only while paused, so it can't be done by accident.
    func edit() {
        guard !isRunning, !isSettingUp, !isSample else { return }
        switch kind {
        case .stopwatch: split(Int(stopwatch.clock.elapsed(at: now)))
        case .timer: split(isDone ? Int(countdown.total) : Int(max(1, countdown.remaining(at: now).rounded(.up))))
        case .pomodoro: work = Int(pomodoro.work); rest = Int(pomodoro.rest)
        }
        flashUntil = 0; isFlashing = false
        isSettingUp = true
        setUpChanged()
    }

    func cancelSetUp() {
        stopHold()
        guard hasStarted || kind == .stopwatch else { close(); return }
        isSettingUp = false
        follow(); setUpChanged()
    }

    var canStart: Bool {
        switch kind {
        case .stopwatch: true
        case .timer: total > 0
        case .pomodoro: work > 0 && rest > 0
        }
    }

    private func finishSetUp() {
        guard canStart else { return }
        stopHold(); tidyParts()
        // An unchanged time carries on exactly, without losing part of a second.
        switch kind {
        case .stopwatch: if [hours, minutes, seconds] != before { stopwatch.set(Double(total), at: now) }
        case .timer: if !hasStarted || isDone || [hours, minutes, seconds] != before { countdown = Countdown(Double(total)) }
        case .pomodoro:
            let current = pomodoro.phase == .work ? pomodoro.work : pomodoro.rest, wanted = Double(pomodoro.phase == .work ? work : rest)
            pomodoro.work = Double(work); pomodoro.rest = Double(rest)
            if !hasStarted || current != wanted { pomodoro.countdown = Countdown(wanted) }
        }
        isSettingUp = false; isDone = false; hasStarted = true
        change { $0.start(at: now) }
        follow(); setUpChanged()
    }

    var total: Int { min(TimeText.longest, hours * 3600 + minutes * 60 + seconds) }
    private func split(_ s: Int) { hours = s / 3600; minutes = s / 60 % 60; seconds = s % 60; before = [hours, minutes, seconds] }
    /// Turns 90 typed as minutes into 1 hour 30.
    func tidyParts() {
        let s = total, kept = before
        split(s); before = kept
    }

    func step(_ part: ReferenceWritableKeyPath<TimerPill, Int>, by amount: Int) {
        if part == \.work || part == \.rest {
            // Uneven times go to the next whole minute first.
            let value = self[keyPath: part], next = amount > 0 ? (value / 60 + 1) * 60 : (value - 1) / 60 * 60
            self[keyPath: part] = min(10 * 3600, max(60, next))
        } else {
            let unit = part == \.hours ? 3600 : part == \.minutes ? 60 : 1, kept = before
            let next = total + unit * amount
            if next >= 0, next <= TimeText.longest { split(next); before = kept }
        }
    }

    /// Steps once, then steadily at one speed for as long as it's held.
    func startHold(_ part: ReferenceWritableKeyPath<TimerPill, Int>, by amount: Int) {
        guard holding == nil else { return }
        step(part, by: amount)
        holding = Task { [weak self] in
            try? await Task.sleep(for: Self.holdDelay)
            while !Task.isCancelled {
                self?.step(part, by: amount)
                try? await Task.sleep(for: Self.holdRate)
            }
        }
    }
    func stopHold() { holding?.cancel(); holding = nil }
    var isHolding: Bool { holding != nil }

    // MARK: Keeping time

    /// Flashes the border, to show where this is or that something happened.
    func flash(for length: Double) { flashUntil = now + length; follow() }

    func stop() { ticker?.invalidate(); ticker = nil; stopHold() }

    private func follow() {
        update()
        let needed = isRunning || flashUntil > now
        if needed, ticker == nil {
            let timer = Timer(timeInterval: kind == .stopwatch ? 1.0 / 30 : 0.1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.update() } }
            // Common, so it carries on while a menu is open or a window is dragged.
            if kind != .stopwatch { timer.tolerance = 0.02 }
            RunLoop.main.add(timer, forMode: .common)
            ticker = timer
        } else if !needed { ticker?.invalidate(); ticker = nil }
        TimerCenter.shared.runningChanged()
    }

    func update() {
        if isSample { return }
        let now = now
        var left = Double.infinity
        switch kind {
        case .stopwatch: set(\.time, TimeText.stopwatch(stopwatch.clock.elapsed(at: now))); set(\.isRunning, stopwatch.clock.isRunning)
        case .pomodoro:
            if let ended = pomodoro.advance(at: now) { TimerCenter.shared.play(ended == .work ? .sparkle : .doubleBeep) }
            left = pomodoro.countdown.remaining(at: now)
            set(\.time, TimeText.countdown(left)); set(\.isRunning, pomodoro.countdown.clock.isRunning)
        case .timer:
            left = countdown.remaining(at: now)
            if countdown.clock.isRunning, left <= 0 {
                countdown.clock.pause(at: now)
                isDone = true; flashUntil = now + 5
                TimerCenter.shared.play(.sparkle)
            }
            set(\.time, TimeText.countdown(left)); set(\.isRunning, countdown.clock.isRunning)
        }
        set(\.isFlashing, flashUntil > now || (isRunning && left <= 5))
        if !isRunning, flashUntil <= now, ticker != nil { ticker?.invalidate(); ticker = nil; TimerCenter.shared.runningChanged() }
    }

    /// Changes a value only when it's different, so the pill isn't redrawn for nothing.
    private func set<T: Equatable>(_ path: ReferenceWritableKeyPath<TimerPill, T>, _ value: T) { if self[keyPath: path] != value { self[keyPath: path] = value } }

    /// A still example for Settings.
    static func sample(_ kind: TimerKind) -> TimerPill {
        let pill = TimerPill(kind, name: kind == .timer ? "Pasta" : "")
        pill.isSettingUp = false; pill.hasStarted = true
        if kind == .stopwatch {
            pill.stopwatch.clock.set(41.27, at: 0); pill.stopwatch.lap(at: 0)
            pill.stopwatch.clock.set(80.02, at: 0); pill.stopwatch.lap(at: 0)
            pill.stopwatch.clock.set(95.34, at: 0)
        }
        pill.update()
        pill.isSample = true; pill.isRunning = true
        return pill
    }

    /// Keeps an example in step with the starting times in Settings.
    func followDefaults() {
        guard isSample, kind != .stopwatch else { return }
        set(\.time, TimeText.whole(kind == .timer ? Preferences.shared.timerSeconds : Preferences.shared.workSeconds))
    }
}
