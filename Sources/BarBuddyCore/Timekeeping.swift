import Foundation

// Every "now" here is seconds on a clock that only goes forward, so changing the
// Mac's date or time zone can't upset a timer.

/// Counts time while running, and holds it while paused.
public struct RunningClock: Equatable, Sendable {
    private var banked = 0.0
    private var since: Double?
    public init() {}

    public var isRunning: Bool { since != nil }
    public func elapsed(at now: Double) -> Double { banked + (since.map { max(0, now - $0) } ?? 0) }
    public mutating func start(at now: Double) { if since == nil { since = now } }
    public mutating func pause(at now: Double) { banked = elapsed(at: now); since = nil }
    public mutating func set(_ seconds: Double, at now: Double) { banked = max(0, seconds); if since != nil { since = now } }
}

public struct Lap: Equatable, Sendable, Identifiable {
    public var number: Int
    public var time: Double
    /// How much longer than the lap before. The first lap has nothing to compare with.
    public var delta: Double?
    public var id: Int { number }
}

public struct Stopwatch: Equatable, Sendable {
    public var clock = RunningClock()
    public private(set) var laps: [Lap] = []
    private var lapStart = 0.0
    public init() {}

    public mutating func lap(at now: Double) {
        let total = clock.elapsed(at: now), time = max(0, total - lapStart)
        laps.append(Lap(number: laps.count + 1, time: time, delta: laps.last.map { time - $0.time }))
        lapStart = total
    }

    public mutating func reset() { self = Stopwatch() }

    /// Changes the time by hand. Finished laps stay as they were.
    public mutating func set(_ seconds: Double, at now: Double) {
        clock.set(seconds, at: now)
        lapStart = min(lapStart, max(0, seconds))
    }
}

public struct Countdown: Equatable, Sendable {
    public private(set) var total: Double
    public var clock = RunningClock()
    public init(_ total: Double) { self.total = total }

    /// Goes below zero once time is up, by how late it is.
    public func remaining(at now: Double) -> Double { total - clock.elapsed(at: now) }
    public mutating func restart(_ seconds: Double, at now: Double) { self = Countdown(seconds); clock.start(at: now) }
}

public struct Pomodoro: Equatable, Sendable {
    public enum Phase: Sendable { case work, rest }
    public var work: Double
    public var rest: Double
    public private(set) var phase = Phase.work
    public var countdown: Countdown

    public init(work: Double, rest: Double) { self.work = work; self.rest = rest; countdown = Countdown(work) }

    /// Moves on when the current part is over, and returns the part that ended.
    /// If the Mac was asleep, the next part starts in full instead of being skipped.
    public mutating func advance(at now: Double) -> Phase? {
        let left = countdown.remaining(at: now)
        guard countdown.clock.isRunning, left <= 0 else { return nil }
        let ended = phase
        phase = ended == .work ? .rest : .work
        countdown.restart(phase == .work ? work : rest, at: left > -2 ? now + left : now)
        return ended
    }
}

public enum TimeText {
    public static let longest = 99 * 3600 + 59 * 60 + 59

    /// For example 25:00 or 1:05:00. Part of a second counts as a whole one, so a
    /// countdown starts on its full length and reaches 0:00 only when it's over.
    public static func countdown(_ seconds: Double) -> String { whole(Int(max(0, seconds - 0.0005).rounded(.up))) }

    public static func whole(_ s: Int) -> String {
        s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    /// For example 00:12.34 or 1:02:03.45.
    public static func stopwatch(_ seconds: Double) -> String {
        let h = Int(max(0, seconds) * 100 + 0.0001), s = h / 100
        let tail = String(format: "%02d:%02d.%02d", s / 60 % 60, s % 60, h % 100)
        return s >= 3600 ? "\(s / 3600):" + tail : tail
    }

    /// For example +0.52 or −1:02.50.
    public static func delta(_ seconds: Double) -> String {
        let h = Int((abs(seconds) * 100).rounded()), s = h / 100
        let sign = h == 0 ? "±" : seconds < 0 ? "−" : "+"
        return sign + (s >= 60 ? String(format: "%d:%02d.%02d", s / 60, s % 60, h % 100) : String(format: "%d.%02d", s, h % 100))
    }

    /// Reads a typed length in seconds. "25" means minutes; "25:30" and "1:05:00" work too.
    public static func read(_ text: String) -> Int? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false).map { Int($0) }
        guard (1...3).contains(parts.count), !parts.contains(nil) else { return nil }
        let n = parts.map { min($0!, 9999) }
        guard n.allSatisfy({ $0 >= 0 }) else { return nil }
        let total = n.count == 1 ? n[0] * 60 : n.reduce(0) { $0 * 60 + $1 }
        return min(total, longest)
    }

    /// For example "1 hour, 30 minutes".
    public static func words(_ s: Int) -> String {
        let parts = [(s / 3600, "hour"), (s / 60 % 60, "minute"), (s % 60, "second")].filter { $0.0 > 0 }
        return parts.isEmpty ? "0 seconds" : parts.map { "\($0.0) \($0.1)\($0.0 == 1 ? "" : "s")" }.joined(separator: ", ")
    }
}
