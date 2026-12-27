import AppKit

/// Pauses Spotlight's own Command-Space. macOS only forgets the pause when the Mac restarts,
/// so BarBuddy always hands the shortcut back when it quits, however it stops.
@MainActor
enum SpotlightKey {
    /// The number macOS gives "Show Spotlight search".
    private static let number: Int32 = 64
    private static func function<T>(_ name: String, _ type: T.Type) -> T? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) }
    }
    // The checks swap these, so they never touch the real shortcut.
    static var isOn: () -> Bool = { function("CGSIsSymbolicHotKeyEnabled", (@convention(c) (Int32) -> Bool).self)?(number) ?? true }
    static var set: (Bool) -> Void = { _ = function("CGSSetSymbolicHotKeyEnabled", (@convention(c) (Int32, Bool) -> Int32).self)?(number, $0) }
    static var defaults = UserDefaults.standard

    /// Pauses Spotlight's shortcut, or gives it back if it was BarBuddy that paused it.
    static func pause(_ wanted: Bool) {
        if wanted {
            if isOn() {
                // Noted first, so that it's given back even if BarBuddy stops unexpectedly.
                defaults.set(true, forKey: "pausedSpotlight")
                set(false)
            }
            if defaults.bool(forKey: "pausedSpotlight") { startLookout() }
        } else {
            if defaults.bool(forKey: "pausedSpotlight") {
                set(true)
                defaults.set(false, forKey: "pausedSpotlight")
            }
            lookout?.terminate(); lookout = nil
        }
    }

    // MARK: If BarBuddy is force quit or crashes

    private static var lookout: Process?
    private static let flag = "--spotlight-lookout"

    /// A tiny second copy that waits for this one to stop, then gives Spotlight back.
    private static func startLookout() {
        #if DEBUG
        if SelfCheck.isRunning { return }
        #endif
        guard lookout?.isRunning != true, let program = Bundle.main.executableURL else { return }
        let process = Process()
        process.executableURL = program
        process.arguments = [flag, String(getpid())]
        try? process.run()
        lookout = process
    }

    /// Runs instead of the app when started as the lookout.
    static func keepLookoutIfAsked() {
        let words = CommandLine.arguments
        guard let i = words.firstIndex(of: flag), words.indices.contains(i + 1), let app = pid_t(words[i + 1]) else { return }
        // macOS wakes this when the app stops, so waiting uses nothing at all.
        let queue = kqueue()
        var wait = kevent(ident: UInt(app), filter: Int16(EVFILT_PROC), flags: UInt16(EV_ADD | EV_ONESHOT), fflags: UInt32(NOTE_EXIT), data: 0, udata: nil), event = kevent()
        while kill(app, 0) == 0 {
            if kevent(queue, &wait, 1, &event, 1, nil) != 1 || Int32(event.flags) & EV_ERROR != 0 { usleep(500_000) }
        }
        // Opened again straight away, so that copy looks after it now.
        sleep(1)
        let id = Bundle.main.bundleIdentifier ?? ""
        if !id.isEmpty, NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0.processIdentifier != getpid() }) { exit(0) }
        pause(false)
        defaults.synchronize()
        exit(0)
    }
}
