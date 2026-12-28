import Darwin
import Foundation

/// The app without its windows: it listens, and after a second its main thread is stuck. Everything goes ten times as fast.
@MainActor func hang(_ home: String) -> Never {
    nonisolated(unsafe) var watch: Watch!
    watch = Watch(home: home) { e in if case let .ping(line) = e { DispatchQueue.main.async { watch.alive(line) } } }
    guard watch.listen() else { exit(3) }
    watch.start()
    Pulse.watch(every: Design.Time.pulse / 10)
    RunLoop.main.run(until: Date() + 1.5)
    print("stuck")
    while true { sleep(1) }
}

@MainActor let pulseTests: [Test] = [
    ("a main thread that says nothing for ten seconds is over, one that is only slow is not", {
        var p = Pulse()
        for t in stride(from: 0.0, through: 100, by: 2) { check(!p.hangs(answered: true, at: t)) }
        for t in [102.0, 104, 106, 108] { check(!p.hangs(answered: false, at: t)) }
        check(!p.hangs(answered: true, at: 109.9))
        for t in [111.9, 113.9, 115.9, 117.9] { check(!p.hangs(answered: false, at: t), "\(t)") }
        check(p.hangs(answered: false, at: 119.9))
    }),
    ("neither sleep nor a process that was stopped as a whole counts", {
        // The clock itself stands still in sleep. A jump of it is one look at most.
        var p = Pulse()
        check(!p.hangs(answered: true, at: 0) && !p.hangs(answered: false, at: 40_000) && !p.hangs(answered: false, at: 40_002) && !p.hangs(answered: true, at: 40_004))
        check(!p.hangs(answered: false, at: 40_006))
        let a = Pulse.clock; usleep(20_000)
        check((0.015 ... 2).contains(Pulse.clock - a))
    }),
    ("a ping is hung up on, without a word, only once the main thread has run", {
        let y = Yard()
        func ping() -> Hook { y.hook("PermissionRequest", Data(#"{"kind":"ping"}"#.utf8)) }
        // The main thread is busy here, and the socket's own queue goes on.
        let h = ping()
        check(wait(2) { y.pings.count == 1 })
        usleep(400_000)
        check(h.process.isRunning, "answered without the main thread")
        y.watch.alive(y.pings[0])
        same(h.end(within: 1)?.out, "")
    }),
    ("for real: an app that hangs ends itself with an error, and nobody waits behind it any more", {
        let y = Yard(listens: false), app = Process(), out = Pipe()
        (app.executableURL, app.arguments, app.standardOutput, app.standardError) = (URL(fileURLWithPath: CommandLine.arguments[0]), ["--hangs", y.home], out, FileHandle.nullDevice)
        y.chat("a", "waiting")
        try app.run()
        defer { app.terminate() }
        check(wait(5) { FileManager.default.fileExists(atPath: y.socket) })
        let ask = y.ask("a", "make a"), first = y.hook("PermissionRequest", Data(#"{"kind":"ping"}"#.utf8))
        same(first.end(within: 1)?.out, "")
        check(String(decoding: out.fileHandleForReading.availableData, as: UTF8.self).contains("stuck"))
        let late = y.hook("PermissionRequest", Data(#"{"kind":"ping"}"#.utf8))
        usleep(300_000)
        check(ask.process.isRunning && late.process.isRunning && app.isRunning)
        check(wait(3) { !app.isRunning })
        // With an error: only then launchd starts it again. "Quit" ends with 0.
        check(app.terminationReason == .exit && app.terminationStatus == 75, "\(app.terminationStatus)")
        same(ask.end(within: 1)?.out, ""); same(late.end(within: 1)?.code, 0)
        let job = try String(contentsOfFile: ((#filePath as NSString).deletingLastPathComponent as NSString).deletingLastPathComponent + "/install.sh", encoding: .utf8)
        check(job.contains("<key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>"))
    }),
]
