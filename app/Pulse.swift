import Darwin
import Foundation

/// Watches the main thread from a thread of its own. An app that hangs keeps its sockets, and every chat behind them would wait with
/// it, for up to a day. So it ends itself: the hooks go on as if there were no app, launchd starts it again (app/install.sh), and what
/// was said meanwhile stands in the files.
struct Pulse: Equatable {
    /// How long the main thread has not answered. What counts is the time in which this thread ran, too: a process that was stopped as a
    /// whole does not hang.
    private var silent = 0.0, last: Double?

    /// Whether it is over. `answered`: the main thread has run since the last look. `now`: a clock that stands still while the Mac sleeps.
    mutating func hangs(answered: Bool, at now: Double) -> Bool {
        defer { last = now }
        guard !answered, let last else { silent = 0; return false }
        silent += min(max(0, now - last), 2 * Design.Time.pulse)
        return silent >= Design.Time.hangs
    }

    static var clock: Double { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9 }

    /// `every`: shorter in tests, and with it everything else.
    static func watch(every: Double = Design.Time.pulse, end: @escaping @Sendable () -> Void = { giveUp() }) {
        let scale = Design.Time.pulse / every
        Thread.detachNewThread {
            let main = Ran()
            var pulse = Pulse()
            while true {
                let answered = main.take()
                if pulse.hangs(answered: answered, at: clock * scale) { end(); return }
                // One question at a time, or thousands would wait behind a long sleep.
                if answered { DispatchQueue.main.async { main.did() } }
                Thread.sleep(forTimeInterval: every)
            }
        }
    }

    private final class Ran: @unchecked Sendable {
        private let lock = NSLock()
        private var ran = true
        func did() { lock.withLock { ran = true } }
        func take() -> Bool { lock.withLock { defer { ran = false }; return ran } }
    }

    /// Not `exit`, which would clean up first and could hang there itself. Not 0, or launchd would take it for a wish of the user.
    private static func giveUp() {
        FileHandle.standardError.write(Data("\(Date()): the app did not answer for \(Int(Design.Time.hangs)) seconds and ended itself\n".utf8))
        _exit(75)
    }
}
