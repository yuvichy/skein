import AppKit
@testable import HubCore

// How soon the app knows. What a hook reports stands on the screen within half a second.

private extension Yard {
    /// The chat ends its turn in its log. Its own file says so only when all Stop hooks of the user are through.
    func ended(_ id: String, _ words: String) { tell(id, "assistant", [["type": "text", "text": words]], ends: true) }
    func state(_ id: String) -> Chat.Status? { news?.state.chats.first { $0.id == id }?.state }
    /// A chat at work, and nothing else to hear of for a while.
    func begins(_ id: String) {
        tell(id, "user", [["type": "text", "text": "Go"]])
        chat(id, "busy", ["statusUpdatedAt": Int(Date().timeIntervalSince1970 * 1000) - 5])
        check(wait(5) { self.state(id) == .working }, "\(id) does not work")
        usleep(300_000)
    }
    /// It has been at work for a while and wrote lines, and the last look at everything is some seconds old.
    func worksOn(_ id: String) { for n in 0 ..< 8 { tell(id, "assistant", [["type": "tool_use", "id": "w\(n)", "name": "Read", "input": ["file_path": "/x\(n)"]]]); usleep(300_000) } }
    static var form: [String: Any] { ["questions": [["question": "Which blue?", "header": "Blue", "multiSelect": false, "options": [["label": "Light"], ["label": "Dark"]]]]] }
    func form(_ id: String) { tell(id, "assistant", [["type": "tool_use", "id": "q1", "name": "AskUserQuestion", "input": Self.form]]) }
    /// The command that its chat shows as asked.
    var first: String? { news?.state.chats.first?.needs.flatMap { $0.request == nil ? nil : $0.command } }
    /// Seconds from now until that is so.
    func until(_ most: Double = 12, _ f: () -> Bool) -> Double { let t = CACurrentMediaTime(); while !f(), CACurrentMediaTime() - t < most { usleep(2000) }; return CACurrentMediaTime() - t }

    // What only a log tells, with the page closed: the four ways in which it happens, and how late each is known.
    func hookThenLog(_ id: String) -> Double {
        begins(id); worksOn(id)
        let h = hook("PermissionRequest", Scenes.hook(id, "AskUserQuestion", Self.form, folder: "/work/garden")); defer { h.end() }
        usleep(150_000); form(id); return until { state(id) == .needsYou }
    }
    func logAlone(_ id: String) -> Double { begins(id); worksOn(id); form(id); return until { state(id) == .needsYou } }
    func secondRequest(_ id: String) -> Double {
        begins(id); call(id, "make", as: "t1"); call(id, "paint", as: "t2")
        let h = ask(id, "make"); usleep(60_000); let k = ask(id, "paint"); defer { h.end(); k.end() }
        chat(id, "waiting"); check(wait(5) { first == "make" }); usleep(3_000_000)
        result(id, of: "t1"); return until { first == "paint" }
    }
    func lastWords(_ id: String) -> Double { begins(id); worksOn(id); chat(id, "idle"); usleep(2_500_000); ended(id, "Blue it is."); return until { news?.state.inbox.replies.contains { $0.chatId == id && $0.text.contains("Blue it is") } == true } }
    static var ways: [(what: String, late: (Yard) -> Double)] { [("a hook asks, its log says so 0.15 s later, its file says busy", { $0.hookThenLog("a") }), ("a question only in the log", { $0.logAlone("a") }),
                                                     ("the first of two requests is answered in Claude: until the second shows", { $0.secondRequest("a") }), ("the last words, 2.5 s after idle", { $0.lastWords("a") })] }
}

@MainActor let speedTests: [Test] = [
    ("speed: a file that changes wakes it, without a look by the clock", {
        // It looks by itself only once in ten minutes. (Real time, so with room.)
        let y = Yard(every: 600)
        _ = wait(3) { y.news != nil }
        // The folder of the logs is not there yet.
        y.tell("a", "user", [["type": "text", "text": "Go"]]); y.chat("a", "busy")
        check(wait(3) { y.state("a") == .working }, "begins")
        // What it does just now shows only the page.
        y.watch.opened(true)
        y.tell("a", "assistant", [["type": "tool_use", "id": "t1", "name": "Bash", "input": ["command": "make", "description": "Paints the door"]]])
        check(wait(3) { y.news?.state.chats.first?.step?.text == "Paints the door" }, "\(String(describing: y.news?.state.chats.first?.step))")
        y.watch.opened(false)
        y.chat("a", "waiting"); check(wait(3) { y.state("a") == .needsYou }, "asks")
        y.chat("a", "busy"); check(wait(3) { y.state("a") == .working }, "goes on")
        y.result("a", of: "t1"); y.ended("a", "Blue."); y.chat("a", "idle"); check(wait(3) { y.waits("a") && y.state("a") == .done }, "ends")
        y.write(".claude/autopilot/state.json", ["enabled": true, "status": "idle", "detail": "Waits for the night"])
        check(wait(3) { y.news?.state.autopilot.enabled == true }, "autopilot")
    }),
    ("speed: a Stop is the end as soon as the log has it, however long other hooks run", {
        let y = Yard(every: 600)
        y.begins("a"); y.ended("a", "The door is blue.")
        let h = y.stop("a")
        check(wait(3) { y.waits("a") && y.state("a") == .done }, "\(String(describing: y.state("a")))")
        // The last words can come after the hook.
        y.begins("b"); let k = y.stop("b"); usleep(300_000)
        check(wait(3) { y.news?.replies.contains("b") == true || y.state("b") == .working }); check(!y.waits("b"))
        y.ended("b", "Two coats."); usleep(400_000); check(y.state("b") == .working, "its end was said after the hook")
        y.chat("b", "idle"); check(wait(3) { y.waits("b") }, "ends")
        h.end(); k.end()
    }),
    ("speed: a permission is there when both the hook and the chat's file have said it, whoever is first", {
        let y = Yard(every: 600)
        y.begins("a"); y.begins("b")
        let h = y.ask("a", "make"); usleep(200_000); y.chat("a", "waiting")
        check(y.isOpen(["make"], within: 3))
        y.chat("b", "waiting"); usleep(200_000); let k = y.ask("b", "paint")
        check(y.isOpen(["make", "paint"], within: 3))
        h.end(); k.end()
    }),
    ("speed: what the files tell first is there at once, and what the hook brings fills it in, once", {
        func news(_ h: inout Herald, _ c: Chat) -> [String] { h.news([c], takes: { _ in true }, skips: { _ in false }) }
        var h = Herald(), c = Scenes.permission; c.needs!.request = nil
        same(news(&h, c), ["orrery"]); same(news(&h, c), [])
        // The hook has a time of its own.
        let at = c.opens.at!; c.needs!.request = "r1"; c.opens.at = at + 0.4; same(news(&h, c), [])
        // Another request is another question, also in the same moment.
        c.needs!.request = "r2"; same(news(&h, c), ["orrery"])
        // Without a hook the next one is told by its time.
        c.needs!.request = nil; c.opens.at = at + 30; same(news(&h, c), ["orrery"])
        // And its hook is no second line, although the chat had one before.
        c.needs!.request = "r3"; c.opens.at = at + 30.3; same(news(&h, c), [])
        c.needs!.request = "r4"; c.opens.at = at + 31; same(news(&h, c), ["orrery"])
    }),
    ("speed: with the page closed the main thread hears only of what can be seen, and with it open of every step", {
        let y = Yard(every: 600)
        y.begins("a"); usleep(1_600_000)
        let n = y.told
        for i in 0 ..< 4 { y.tell("a", "assistant", [["type": "tool_use", "id": "t\(i)", "name": "Bash", "input": ["command": "make", "description": "Step \(i)"]]]); usleep(200_000) }
        same(y.told, n)
        y.watch.opened(true); check(wait(3) { y.news?.state.chats.first?.step?.text == "Step 3" })
        y.tell("a", "assistant", [["type": "tool_use", "id": "t9", "name": "Bash", "input": ["command": "make", "description": "Step 9"]]])
        check(wait(3) { y.news?.state.chats.first?.step?.text == "Step 9" })
        // Once it is closed, all that goes.
        check(y.news?.state.chats.first?.work != nil); y.watch.opened(false); check(wait(3) { y.news?.state.chats.first?.work == nil && y.news?.acts.isEmpty == true })
        y.chat("a", "waiting"); check(wait(3) { y.state("a") == .needsYou })
    }),
    ("speed: another chat before the eyes is known at once, although Claude keeps its log open, and also after that began anew", {
        let y = Yard(every: 600), folder = y.home + "/Library/Logs/Claude", files = FileManager.default
        y.watch.stop()
        try files.createDirectory(atPath: folder, withIntermediateDirectories: true); files.createFile(atPath: folder + "/main.log", contents: nil)
        let day = DateFormatter(); (day.locale, day.dateFormat) = (Locale(identifier: "en_US_POSIX"), "yyyy-MM-dd HH:mm:ss")
        func line(_ id: String) -> Data { Data((day.string(from: Date()) + " [info] [CCD] LocalSessions.setFocusedSession: sessionId=\(id)\n").utf8) }
        var log = FileHandle(forWritingAtPath: folder + "/main.log")!
        y.watch.start(); y.watch.front(Front.claude, getpid())
        y.chat("a", "idle"); y.chat("b", "idle"); check(wait(5) { y.news?.state.chats.count == 2 }); usleep(1_500_000)
        for id in ["a", "b", "a"] { try log.write(contentsOf: line("local_" + id)); check(wait(3) { y.news?.inFront == id }, "\(id): \(y.news?.inFront ?? "none")") }
        // At 10 MB it is put away, and a new one begins.
        try files.moveItem(atPath: folder + "/main.log", toPath: folder + "/main1.log"); files.createFile(atPath: folder + "/main.log", contents: line("local_b"))
        check(wait(4) { y.news?.inFront == "b" }, "a new file"); try log.close()
        log = FileHandle(forWritingAtPath: folder + "/main.log")!; try log.seekToEnd(); usleep(1_200_000)
        try log.write(contentsOf: line("local_a")); check(wait(3) { y.news?.inFront == "a" }, "goes on in the new file"); try log.close()
    }),
    ("speed: what a chat runs is read once with the page closed, before anybody looks", {
        let y = Yard(every: 600)
        y.begins("a"); check(wait(3) { y.news?.knows == true }, "nothing is known"); check(y.news?.isFull == false)
    }),
    ("speed: a chat that waits for an instant never shows, one that goes on waiting does, and what a hook asks at once", {
        let y = Yard(every: 600)
        for id in ["a", "b", "c"] { y.begins(id) }
        func shown(_ id: String) -> Bool { y.everything.contains { n in n.state.chats.contains { $0.id == id && $0.state == .needsYou } || n.state.inbox.replies.contains { $0.chatId == id && $0.kind != .tells } } }
        y.chat("a", "waiting"); usleep(200_000); y.chat("a", "busy"); usleep(900_000); check(!shown("a"), "it flashed")
        // Two short ones are not one long one.
        for _ in 0 ..< 3 { y.chat("a", "waiting"); usleep(250_000); y.chat("a", "busy"); usleep(250_000) }; usleep(500_000); check(!shown("a"), "several flashed")
        var from = Date(); y.chat("b", "waiting"); check(wait(3) { y.state("b") == .needsYou }); let late = Date().timeIntervalSince(from)
        check(late >= Watch.settles - 0.02 && late < 1.5, "\(late)")
        // Real time, so with room: far less than it would have to stand without a hook.
        from = Date(); y.chat("c", "waiting"); usleep(50_000); let h = y.ask("c", "make"); check(y.isOpen(["make"], within: 3)); check(shown("c")); h.end()
    }),
    ("speed: whichever way a question comes, it opens the sheet once", {
        for hookAt in [nil, 0.05, 0.7] as [Double?] {
            let y = Yard(every: 600); y.begins("a")
            let m = Model(place: Place(Render.macBook), material: .blend, clock: { Clock(now: Date()) }); m.canShow = true; m.take(y.news!); m.startsFresh()
            var opened: [String?] = [], h: Hook?; let from = CACurrentMediaTime(); y.chat("a", "waiting")
            while CACurrentMediaTime() - from < 2 {
                if let hookAt, h == nil, CACurrentMediaTime() - from >= hookAt { h = y.ask("a", "make") }
                if let n = y.news { m.take(n); m.refresh(at: CACurrentMediaTime()) }
                if opened.last != m.machine.asked { opened.append(m.machine.asked) }
                usleep(10_000)
            }
            check(opened.compactMap { $0 } == ["c:a"], "hook at \(hookAt.map { "\($0)" } ?? "never"): \(opened)"); check(m.machine.stack.isEmpty, "\(m.machine.stack)"); h?.end()
        }
    }),
    ("speed: ten chats that write all the time are read no more often than one", {
        var p = Patience(); let t = Date()
        same(p.wait(.news, isOpen: false, now: t), 0); same(p.wait(.log, isOpen: false, now: t), 0)
        same(p.glimpse(now: t), 0); p.glimpsedAt = t; near(p.glimpse(now: t + 0.1), Patience.glimpse - 0.1); same(p.glimpse(now: t + 0.4), 0); same(p.glimpse(now: t - 5), 0)
        p.readAt = t + 1; near(p.wait(.log, isOpen: false, now: t + 2), Patience.shut - 1); near(p.wait(.log, isOpen: true, now: t + 1.6), Patience.open - 0.6); near(p.wait(.log, isOpen: true, now: t + 2.1), 0); p.readAt = t + 2; near(p.wait(.log, isOpen: true, now: t + 2.1), Patience.open - 0.1); p.readAt = t + 1; same(p.wait(.log, isOpen: false, now: t + 1 + Patience.shut), 0)
        // A clock that was set back waits for nothing.
        same(p.wait(.log, isOpen: false, now: t - 5), 0)
        let places = Sign.folders.map { ("/h/" + $0.0, $0.1) }
        for (path, sign) in [("/.claude/sessions/12.json", Sign.news), ("/.claude/projects/-work/a.jsonl", .log), ("/.claude/projects/-work/a/subagents/agent-b.jsonl", .log), ("/.claude/projects/-work/a/subagents/agent-b.meta.json", .news), ("/.claude/autopilot/queue.md", .news), ("/.claude/autopilot/logs/x.log", nil),
                             ("/.claude/status/status.json", .news), ("/.claude/sessionsx/1.json", nil), ("/.config/autopilot-app/config.json", .news), ("/.claude/history.jsonl", nil)] as [(String, Sign?)] { same(Sign.of("/h" + path, in: places), sign) }
    }),
    ("speed: what lies behind a link is followed, too, and nothing is heard of what lies elsewhere", {
        let home = "/tmp/nh-fol-\(getpid())", files = FileManager.default; defer { try? files.removeItem(atPath: home) }
        try files.createDirectory(atPath: home + "/real/in", withIntermediateDirectories: true); try files.createDirectory(atPath: home + "/other", withIntermediateDirectories: true)
        try files.createSymbolicLink(atPath: home + "/link", withDestinationPath: home + "/real")
        nonisolated(unsafe) var heard: [String] = []; let queue = DispatchQueue(label: "ears")
        let place = Follow.real(home + "/link/in/later"); check(place.hasPrefix("/private/tmp/") && place.hasSuffix("/real/in/later"), place)
        let f = Follow([place], on: queue) { heard += $0 }; check(f != nil); usleep(300_000)
        try "x".write(toFile: home + "/other/a", atomically: false, encoding: .utf8)
        try files.createDirectory(atPath: home + "/real/in/later", withIntermediateDirectories: true); try "x".write(toFile: home + "/link/in/later/b", atomically: true, encoding: .utf8)
        check(wait(3) { queue.sync { heard.contains(place + "/b") } }, "\(queue.sync { heard })"); check(!queue.sync { heard.contains { $0.contains("other") } })
        withExtendedLifetime(f) {}
    }),
    ("speed: a request that comes soon after a wait without one, with work in between, is a question of its own", {
        func news(_ h: inout Herald, _ c: Chat) -> [String] { h.news([c], takes: { _ in true }, skips: { _ in false }) }
        var h = Herald(), c = Scenes.permission; c.needs!.request = nil; let at = c.opens.at!
        same(news(&h, c), ["orrery"])
        var w = c; (w.state, w.needs, w.opens.now) = (.working, nil, false); same(news(&h, w), [])
        c.needs!.request = "r1"; c.opens.at = at + 3; same(news(&h, c), ["orrery"])
    }),
    ("speed: a background chat whose job says some seconds after the turn that it asks", {
        let y = Yard(every: 600)
        func job(_ more: [String: Any]) { y.write(".claude/jobs/j1/state.json", ["state": "working", "tempo": "idle", "intent": "Paint", "inFlight": ["tasks": 0]].merging(more) { $1 }) }
        job([:]); y.tell("a", "user", [["type": "text", "text": "Go"]]); y.chat("a", "busy", ["kind": "bg", "jobId": "j1"]); check(wait(5) { y.state("a") == .working })
        y.ended("a", "I looked at both."); y.chat("a", "idle", ["kind": "bg", "jobId": "j1"]); usleep(3_000_000)
        let from = Date(); job(["state": "blocked", "needs": "Which blue?", "needsAsk": ["id": "q", "text": "Which blue?"]])
        check(wait(14) { y.state("a") == .needsYou }, "never"); let late = Date().timeIntervalSince(from); check(late < 1, "\(late)")
    }),
    ("speed: what only a log tells is known within a second with the page closed, if it needs the user or ends a turn", {
        // The first of them is told by a hook, so it does not even have to stand for a moment.
        for (i, w) in Yard.ways.enumerated() { let y = Yard(every: 600), late = w.late(y); check(late < (i == 0 ? 0.35 : 1), "\(w.what): \(late)") }
    }),
    ("speed: when the system tells nothing of files any more it is asked anew, and meanwhile the clock looks each second", {
        nonisolated(unsafe) var asked = 0
        // The first time it tells of another folder, the second time not even that; then it is well again.
        let dead = "/tmp/nh-deaf-\(getpid())"; try FileManager.default.createDirectory(atPath: dead, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(atPath: dead) }
        // Or it would tell that this folder is new.
        usleep(1_000_000)
        let y = Yard(every: 4, ears: { asked += 1; return asked == 1 ? Follow([dead], on: $1, tell: $2) : asked == 2 ? nil : Follow($0, on: $1, tell: $2) })
        _ = wait(3) { y.news != nil }; y.tell("a", "user", [["type": "text", "text": "Go"]]); y.chat("a", "busy"); check(y.until { y.state("a") == .working } < 6, "never looked")
        usleep(1_000_000)
        for _ in 0 ..< 2 { y.chat("a", "waiting"); var late = y.until { y.state("a") == .needsYou }; check(late < 2.2, "asks: \(late)"); y.chat("a", "busy"); late = y.until { y.state("a") == .working }; check(late < 1.6, "goes on: \(late)") }
        check(y.until(20) { y.chat("a", "busy"); usleep(300_000); return asked == 3 } < 15, "asked \(asked) times"); usleep(500_000)
        for _ in 0 ..< 4 { y.chat("a", "waiting"); var late = y.until { y.state("a") == .needsYou }; check(late < 0.9, "asks: \(late)"); y.chat("a", "busy"); late = y.until { y.state("a") == .working }; check(late < 0.5, "goes on: \(late)") }
        same(asked, 3)
    }),
    ("speed: a system that tells of every file is asked once", {
        nonisolated(unsafe) var asked = 0
        let y = Yard(every: 1, ears: { asked += 1; return Follow($0, on: $1, tell: $2) })
        y.begins("a"); for on in [true, false, true, false] { y.watch.opened(on); usleep(700_000); y.chat("a", on ? "waiting" : "busy"); y.call("a", "make", as: "t\(on)"); usleep(600_000) }
        let h = y.ask("a", "make"); usleep(1_500_000); h.end(); same(asked, 1)
    }),
    ("speed: a request holds while its chat's file says something else for an instant and others change", {
        let y = Yard(every: 600); y.begins("a"); y.begins("b"); let h = y.ask("a", "make"); usleep(50_000); y.chat("a", "waiting"); check(y.isOpen(["make"], within: 5)); usleep(1_000_000)
        y.chat("a", "busy"); for _ in 0 ..< 3 { usleep(60_000); y.chat("b", "busy") }; y.chat("a", "waiting"); usleep(1_500_000)
        check(h.process.isRunning, "its hook was sent away"); check(y.isOpen(["make"], within: 1), "it cannot be answered")
        // Over for longer than that: it goes.
        y.chat("a", "busy"); check(h.end(within: 3) != nil, "it still waits"); h.end()
    }),
    ("speed: a chat that is killed while it asks is gone at the next look of the clock", {
        let y = Yard(every: 3); y.begins("a"); y.chat("a", "waiting"); check(wait(5) { y.state("a") == .needsYou }); y.kill("a"); let late = y.until { y.state("a") == nil }; check(late < 5, "\(late)")
    }),
    ("speed: words older than seven days leave the file", {
        let home = "/tmp/nh-old-\(getpid())", path = home + "/.local/state/autopilot-app/unsent.json"; defer { try? FileManager.default.removeItem(atPath: home) }
        check(Unsent(home: home).keep(["idea": "A bell"], now: Date() - Unsent.longest - 60))
        let next = Unsent(home: home); same(next.words, [:]); next.keep([:]); check(try !String(contentsOfFile: path, encoding: .utf8).contains("A bell"), "still on the disk")
    }),
]

// MARK: how long it takes

/// Each part of the way from a hook or a line in a log to the model, and what it costs, with invented chats in real time.
@MainActor func measureSpeed(_ seconds: Double) {
    func say(_ s: String, _ all: [Double]) {
        let a = all.sorted(); guard !a.isEmpty else { return print(s, "nothing") }
        print(s.padding(toLength: 62, withPad: " ", startingAt: 0) + String(format: "middle %5.0f   slowest %5.0f ms", a[a.count / 2] * 1000, a.last! * 1000))
    }
    /// From here until that is so; and a pause that is never the same, so that no clock is met at the same place.
    func time(_ f: () -> Bool) -> Double { let t = CACurrentMediaTime(); while !f(), CACurrentMediaTime() - t < 6 { usleep(2000) }; return CACurrentMediaTime() - t }
    func rest() { usleep(1_200_000 + UInt32.random(in: 0 ..< 1_000_000)) }
    func each(_ what: String, _ n: Int = 8, _ f: (Yard, String) -> Double) { let y = Yard(); say(what, (0 ..< n).map { i in y.begins("c\(i)"); rest(); return f(y, "c\(i)") }) }

    each("shell, nc and the socket: until a line is heard") { y, _ in
        let n = y.pings.count, h = Hook(["/bin/sh", "-c", "echo '{\"kind\":\"ping\"}' | nc -U '\(y.socket)'"], Data(), ["PATH": "/usr/bin:/bin"]); defer { h.end() }
        return time { y.pings.count > n }
    }
    for (late, name) in [(0.17, "0.17 s"), (2.2, "2.2 s")] {
        each("a Stop; its file says idle \(name) later: until the state has it") { y, c in
            y.ended(c, "Done \(c)."); let h = y.stop(c); defer { h.end() }
            nonisolated(unsafe) let y = y
            DispatchQueue.global().asyncAfter(deadline: .now() + late) { DispatchQueue.main.async {}; y.idle(c) }
            return time { y.state(c) == .done && !y.replies(c).isEmpty }
        }
    }
    each("a permission; its file says waiting 0.05 s later") { y, c in
        let h = y.ask(c, "make " + c); defer { h.end(); y.chat(c, "busy") }
        usleep(50_000); y.chat(c, "waiting")
        return 0.05 + time { y.open.contains { $0.chat == c } }
    }
    each("a chat asks without a hook: until the state has it") { y, c in y.chat(c, "waiting"); return time { y.state(c) == .needsYou } }
    each("a chat ends without a hook: until the state has it") { y, c in y.ended(c, "Done \(c)."); y.chat(c, "idle"); return time { y.state(c) == .done && !y.replies(c).isEmpty } }
    each("a line in the log, page open: until its bead is there") { y, c in
        y.watch.opened(true); usleep(300_000)
        y.tell(c, "assistant", [["type": "tool_use", "id": "t" + c, "name": "Bash", "input": ["command": "make", "description": "Paints " + c]]])
        return time { y.news?.state.chats.first { $0.id == c }?.step?.text == "Paints " + c && y.news?.acts[c]?.isEmpty == false }
    }
    for (what, f) in Yard.ways { say(what, (0 ..< 4).map { _ in f(Yard()) }) }
    // The main thread, with a day as full as a real one.
    let m = Model(place: Place(Render.macBook), material: .blend, clock: { Scenes.clock }), s = Scenes.history(12)
    var main: [Double] = []
    for i in 0 ..< 30 {
        var s = s; s.chats[0].step = Step(text: "Step \(i)", source: .tool)
        let t = CACurrentMediaTime(); m.state = s; m.refresh(at: Double(i)); main.append(CACurrentMediaTime() - t)
    }
    say("the main thread takes the news in (closed)", Array(main.dropFirst()))

    measureCost(seconds)
}

/// What it costs while ten invented chats work, and while none does.
@MainActor func measureCost(_ seconds: Double) {
    func cost(_ what: String) {
        func cpu() -> Double { var u = rusage(); getrusage(RUSAGE_SELF, &u); return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6 }
        Thread.sleep(forTimeInterval: 2)
        let c = cpu(), t = CACurrentMediaTime(); Thread.sleep(forTimeInterval: seconds)
        print(what.padding(toLength: 62, withPad: " ", startingAt: 0) + String(format: "%.2f %% of one core", (cpu() - c) / (CACurrentMediaTime() - t) * 100))
    }
    let y = Yard(); for i in 0 ..< 10 { y.begins("c\(i)") }
    cost("ten chats, nothing happens")
    // Another process writes, so that what it needs is not counted.
    let text = "import time,json,datetime\nn=0\nwhile n<4000:\n  for i in range(10):\n    n+=1\n    t=datetime.datetime.utcnow().strftime('%Y-%m-%dT%H:%M:%S.')+'%03dZ'%(n%1000)\n    r={'type':'assistant','timestamp':t,'message':{'role':'assistant','id':'m%d'%n,'stop_reason':'tool_use','content':[{'type':'tool_use','id':'t%d'%n,'name':'Read','input':{'file_path':'/x%d'%n}}]}}\n    open('\(y.home)/.claude/projects/-work-garden/c%d.jsonl'%i,'a').write(json.dumps(r)+'\\n')\n    time.sleep(0.05)\n"
    let p = Process(); (p.executableURL, p.arguments) = (URL(fileURLWithPath: "/usr/bin/python3"), ["-W", "ignore", "-c", text])
    try? p.run()
    cost("ten chats at work, 20 lines a second")
    y.watch.opened(true); cost("  and the page is open")
    p.terminate()
}

private extension Yard {
    /// As `chat`, from any thread.
    func idle(_ id: String) { chat(id, "idle") }
}
