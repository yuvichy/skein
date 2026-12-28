import Foundation
import HubCore

/// Times after the start of this process, or what they start would count as an earlier one's.
private func young() -> Script { Script(at: Date() - 0.95) }
private let a = "a0123456789abcdef"
/// More than is ever read, so that what comes before it is not known.
private let far = 52_000_000

private extension Script {
    mutating func start(workflow id: String) { call("t" + id, "Workflow", ["script": "x"]); result("t" + id, ["status": "async_launched", "taskId": id]) }
    mutating func start(monitor id: String) { call("t" + id, "Monitor", ["command": "x"]); result("t" + id, ["taskId": id, "timeoutMs": 300_000]) }
}

let stateTests: [Test] = [
    ("state: done only if nothing runs for sure, or it is unknown", {
        let h = Home()
        var s = young(); s.user("Go", after: 0.01); s.start(agent: a); s.padding(far); s.user("And?", after: 0.01); s.say("One. Two. Three.", end: true)
        h.chat("a", s, ["entrypoint": "claude-desktop"])
        var c = h.one()
        equal(c.state, .unknown); equal(c.running.agents, nil); equal(c.since, c.turn.endedAt)
        // Claude's own count settles it, one way or the other.
        // (The first record that is read is over an hour old, so no monitor from before it is left either.)
        var t = Script(at: Date() - 4000); t.start(agent: a); t.padding(far); t.user("And?"); t.clock = Date() - 0.5; t.say("Fine.", end: true); t.end(); h.chat("a", t); equal(h.one().state, .done)
        t = s; t.end(agents: 1); h.chat("a", t); equal(h.one().state, .working)
        // So does Claude Code's count for a background chat, but only the count.
        for (job, state) in [(["state": "done", "inFlight": ["tasks": 0]], Chat.Status.done), (["state": "done", "inFlight": ["tasks": 2]], .unknown), (["state": "done"], .unknown), (["state": "blocked"], .needsYou)] as [([String: Any], Chat.Status)] {
            h.chat("a", s, ["kind": "bg", "jobId": "j"]); h.job("j", job); equal(h.one().state, state)
        }
        // A monitor from before the part that is read could still run.
        s = young(); s.user("Go", after: 0.01); s.start(monitor: "m1"); s.padding(far); s.user("And?", after: 0.01); s.say("Fine.", end: true); s.end(); h.chat("a", s)
        c = h.one(); equal(c.running.monitors, nil); equal(c.state, .unknown)
        // None runs for longer than an hour, so after that it is over. (The file was written so much later.)
        for (later, monitors) in [(600.0, nil), (3500, nil), (3700, 0)] as [(Double, Int?)] { h.age(".claude/projects/-work-shop/a.jsonl", -later); equal(h.one().running.monitors, monitors) }
        h.age(".claude/projects/-work-shop/a.jsonl", 0)
        // Unknown and stopped by the user: not idle either.
        s.user("On"); s.record(["type": "user", "message": ["role": "user", "content": "[Request interrupted by user]"]]); h.chat("a", s); equal(h.one().state, .unknown)
    }),
    ("state: monitors, workflows, and since when something runs", {
        let h = Home()
        var s = young(); s.user("Go", after: 0.01); s.start(monitor: "m1"); s.start(workflow: "w1"); let began = s.clock; s.say("They run.", end: true, id: "z"); s.end(workflows: 1); h.chat("a", s)
        var c = h.one()
        equal([c.running.monitors, c.running.workflows, c.running.agents, c.running.shells], [1, 1, 0, 0]); equal(c.state, .working)
        check(abs(c.since!.timeIntervalSince(began)) < 2.1 && c.since! < c.turn.endedAt!, "\(c.since!) began \(began)")
        s.note("m1"); s.note("w1"); h.chat("a", s); c = h.one()
        equal([c.running.monitors, c.running.workflows], [0, 0]); equal(c.state, .done)
        // Before Claude has counted at the end of a turn, its own start and end notes count.
        s = young(); s.user("Go", after: 0.01); s.start(workflow: "w1"); s.start(workflow: "w2"); h.chat("a", s, status: "busy"); equal(h.one().running.workflows, 2)
    }),
    ("state: a background chat works as long as its job says so; one that waits, since then", {
        let h = Home()
        var s = young(); s.user("Go", after: 0.01); s.say("Fine.", end: true); s.end(); h.chat("a", s, ["kind": "bg", "jobId": "j"]); h.job("j", ["state": "working"])
        equal(h.one().state, .working)
        let changed = Int(Date().timeIntervalSince1970 * 1000) - 20_000
        h.chat("a", s, status: "waiting", ["waitingFor": "permission prompt", "statusUpdatedAt": changed])
        equal(h.one().since.map { Int($0.timeIntervalSince1970 * 1000) }, changed)
    }),
    ("state: the newer of two files of one chat counts", {
        // Both ways round: a folder lists its files in an order of its own.
        for names in [["New", "Old"], ["Old", "New"]] {
            let h = Home()
            for (n, name) in names.enumerated() {
                h.write(".claude/sessions/\(n + 1).json", json: ["pid": me, "procStart": myStart, "sessionId": "a", "name": name, "status": "idle", "updatedAt": name == "New" ? 5 : 4])
            }
            equal(h.one().name, "New")
        }
    }),
    ("state: the Terminal tab", {
        let h = Home(), p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/script"); p.arguments = ["-q", "/dev/null", "/bin/sh", "-c", "echo $$ $(tty) $(date +%s); exec sleep 20"]
        (p.standardOutput, p.standardInput) = (out, Pipe())
        try p.run()
        defer { p.terminate() }
        let words = String(decoding: out.fileHandleForReading.availableData, as: UTF8.self).split(whereSeparator: \.isWhitespace).map(String.init)
        guard let pid = words.first(where: { Int($0) != nil }).flatMap({ Int($0) }), let tty = words.first(where: { $0.hasPrefix("/dev/") }) else { return check(false, "\(words)") }
        var t = tm(), start = time_t(Int(words.last!) ?? 0)
        gmtime_r(&start, &t)
        var b = [CChar](repeating: 0, count: 64)
        strftime(&b, 64, "%a %b %d %H:%M:%S %Y", &t)
        h.chat("a", Script(), ["pid": pid, "procStart": b.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }])
        equal(h.one().tty.map { "/dev/" + $0 }, tty)
        h.chat("a", Script(), ["pid": pid, "procStart": b.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }, "entrypoint": "claude-desktop"])
        equal(h.one().tty, nil)
    }),
    ("records: what is not the chat's own, or ends nothing, is passed over", {
        let h = Home()
        var s = young(); s.record(["type": "custom-title", "customTitle": "Mine"], after: 0.01); s.record(["type": "agent-name", "agentName": "Its"], after: 0.01); s.record(["type": "ai-title", "aiTitle": "Guess"], after: 0.01)
        s.user("Go", after: 0.01); s.say("I look."); h.chat("a", s, ["name": NSNull()]); equal(h.one().name, "Mine")
        s.record(["type": "assistant", "message": ["id": "x", "model": "<synthetic>", "content": [["type": "text", "text": "No response requested."]]]]); h.chat("a", s, status: "busy"); equal(h.one().lastMessage?.text, "I look.")
        s.record(["type": "assistant", "isSidechain": true, "message": ["id": "y", "model": "claude", "content": [["type": "text", "text": "from an agent"]]]]); h.chat("a", s, status: "busy"); equal(h.one().lastMessage?.text, "I look.")
        // A stop hook that sent Claude on did not end the turn; one that let it stop did.
        s.record(["type": "system", "subtype": "stop_hook_summary", "preventedContinuation": true]); h.chat("a", s); equal(h.one().turn.endedAt, nil); equal(h.one().state, .idle)
        var t = s; t.record(["type": "system", "subtype": "stop_hook_summary", "preventedContinuation": false]); h.chat("a", t); check(h.one().turn.endedAt != nil); equal(h.one().state, .done)
        // Whatever was open when the turn ended is over.
        s.call("t1", "Bash", ["command": "ls"]); s.end(); h.chat("a", s, status: "busy"); equal(h.one().step?.tool, nil)
    }),
    ("records: a transcript that was replaced by another is read from the start", {
        let h = Home(), path = h.path + "/.claude/projects/-work-shop/a.jsonl"
        var s = young(); s.user("Old", after: 0.01); s.say("Old words.", end: true); h.chat("a", s)
        let hub = Hub(home: h.path); equal(hub.read().chats[0].lastMessage?.text, "Old words.")
        var t = young(); t.user("New", after: 0.01); t.say("New.", end: true); t.padding(100_000)
        try Data(t.text.utf8).write(to: URL(fileURLWithPath: path), options: .atomic)
        equal(hub.read().chats[0].lastMessage?.text, "New."); equal(hub.read().chats[0].userMessage?.text, "New")
    }),
    ("following: a change of any file that matters is noticed", {
        let h = Home(); h.chat("a", Script(), ["kind": "bg", "jobId": "j"])
        let hub = Hub(home: h.path); _ = hub.read(); _ = hub.hasChanged()
        equal(hub.hasChanged(), false)
        for (name, text) in [(".claude/tasks/a/1.json", "{}"), (".claude/jobs/j/state.json", "{}"), (".config/autopilot-app/config.json", "{}"), (".claude/autopilot/queue.md", "- [ ] a\n"), (".claude/autopilot/queue-journal.jsonl", ""),
                             (".claude/autopilot/state.json", "{}"), (".claude/status/status.json", "{}"), (".claude/sessions/1.json", "{}"), (".claude/projects/-work-shop/a.jsonl", "{}\n")] {
            h.write(name, text); equal(hub.hasChanged(), true); equal(hub.hasChanged(), false)
        }
    }),
    ("turns: who started it", {
        let rows: [([String: Any], Turn.Starter?)] = [(["turnOrigin": "human"], .user), (["turnOrigin": "scheduled"], .timer), (["scheduledTaskId": "c1"], .timer), (["turnOrigin": "task_notification"], .agent), (["turnOrigin": "peer"], .chat),
                                                      (["turnOrigin": "system"], .system), (["turnOrigin": "auto_continuation"], .system), (["turnOrigin": "sdk", "origin": NSNull(), "promptSource": "sdk"], nil), (["origin": ["kind": "human"]], .user),
                                                      (["origin": ["kind": "task-notification"]], .agent), (["origin": NSNull(), "promptSource": "typed"], .user), (["origin": NSNull(), "promptSource": "system"], nil)]
        for (more, who) in rows {
            let h = Home()
            var s = young(); s.user("Go", source: "system", kind: "", after: 0.01, more); s.say("Fine.", end: true); s.end(); h.chat("a", s)
            check(h.one().turn.startedBy == who, "\(more) is \(String(describing: h.one().turn.startedBy))")
        }
        // The user wrote into a turn that a timer started: now it is the user's too.
        let h = Home()
        var s = young(); s.user("Go", after: 0.01, ["turnOrigin": "scheduled"]); s.record(["type": "attachment", "attachment": ["type": "queued_command", "prompt": "And the door?", "commandMode": "prompt", "origin": ["kind": "human"]]]); s.say("Blue.", end: true); s.end(); h.chat("a", s)
        equal(h.one().turn.startedBy, .user); equal(h.one().opens.now, true)
        // A reply from the notch comes through the Stop hook. Another hook's words, or an agent that says the same, are no reply.
        for (summary, words, isReply) in [("Stop hook feedback", "The user wrote this reply in their notch app: And the \"door\"?\nBlue", true), ("Stop hook feedback", "Run the tests", false), ("Agent done", "The user wrote this reply in their notch app: Go", false)] {
            var s = young(); s.user("Go", after: 0.01); s.say("Fine.", end: true); s.end()
            s.user("<task-notification>\n<summary>\(summary)</summary>\n</task-notification>\n<system-reminder>\nStop hook blocking error from command \"Stop\": \(words)\n</system-reminder>", source: "system", kind: "task-notification"); s.start(agent: "a1"); s.say("Yes.", end: true); s.end(agents: 1); h.chat("a", s)
            let c = h.one(); equal(c.turn.startedBy, isReply ? .user : .agent); equal(c.opens.now, false); equal(c.userMessage?.text, isReply ? "And the \"door\"?\nBlue" : "Go")
        }
    }),
    ("opens: a turn of the user when no agent of it works any more; another one only with a line for the user, or when an agent ends the work", {
        let origins = ["human", "scheduled", "task_notification", "peer", "system", "sdk"]
        func opens(_ origin: String, _ text: String, agents: Int = 0, line: Int = #line) -> Bool {
            let h = Home()
            var s = young(); s.user("Go", after: 0.01, ["turnOrigin": origin]); if agents > 0 { s.start(agent: a) }
            s.say(text, end: true); s.end(agents: agents); h.chat("a", s)
            let c = h.one(); equal(c.state, text.contains("needs input") ? .needsYou : agents > 0 ? .working : .done, line: line); equal(c.opens.at, c.turn.endedAt, line: line)
            return c.opens.now
        }
        // Neither length nor structure nor a question in the text counts.
        let plain = ["Fixed.", "Shall I go on?", "| a | b |\n|---|---|\n| 1 | 2 |", "# Report\n" + String(repeating: "Many words. ", count: 200) + "\n- one\n- two\n- three", "I saw result: nothing", "```\nresult: in a log\n```"]
        for text in plain { equal(origins.map { opens($0, text) }, [true, false, true, false, true, true]); equal(origins.map { opens($0, text, agents: 1) }, Array(repeating: false, count: 6)) }
        // A server that is left running holds nothing back: nobody would ever hear that the work is done.
        do { let h = Home(); var s = young(); s.user("Go", after: 0.01); s.start(shell: "b1"); s.say("The site runs.", end: true); s.end(); h.chat("a", s); equal(h.one().state, .working); equal(h.one().opens.now, true) }
        for text in ["result: the door is blue", "All is painted.\n\n**Result:** the door is blue", "- needs input: which blue?", "Failed: no brush", String(repeating: "long ", count: 20_000) + "\nresult: blue"] {
            for agents in [0, 1] { equal(origins.map { opens($0, text, agents: agents) }, Array(repeating: true, count: 6)) }
        }
    }),
    ("state: who asks on a line of its own, or in its job, needs the user, whatever else its job says", {
        let line = "I looked at both.\n\nneeds input: Which **blue** should the door get?", idle: [String: Any] = ["state": "running", "tempo": "idle", "inFlight": ["tasks": 0]]
        func one(_ text: String, _ job: [String: Any]? = nil, status: String = "idle", stops: Bool = false, now: Date = Date()) -> Chat {
            let h = Home(); var s = young(); s.user("Go", after: 0.01); s.say(text, end: true); s.end()
            if stops { s.record(["type": "user", "message": ["role": "user", "content": "[Request interrupted by user]"]]) }
            h.chat("a", s, status: status, job == nil ? [:] : ["kind": "bg", "jobId": "j"]); if let job { h.job("j", job) }
            return h.one(at: now)
        }
        func job(_ ask: Any) -> [String: Any] { idle.merging(["needsAsk": ask]) { $1 } }
        for (c, text) in [(one(line), "Which blue should the door get?"), (one(line, idle), "Which blue should the door get?"), (one("I looked at both.", job(["id": "q", "text": "Which blue?"])), "Which blue?"),
                          (one(line, job(["id": "q", "text": "Which blue?"])), "Which blue?"), (one(line, job(["id": "q"])), "Which blue should the door get?")] {
            equal(c.state, .needsYou); equal(c.needs?.kind, .question); equal(c.needs?.text, text); equal(c.opens.now, true); equal(c.opens.at, c.turn.endedAt); equal(c.since, c.turn.endedAt)
        }
        // A question stays one, however old.
        equal(one(line, now: Date() + 200_000).state, .needsYou)
        // At work again, stopped by the user, or only a question mark.
        equal(one(line, status: "busy").state, .working); equal(one(line, job(["id": "q", "text": "Which blue?"]), stops: true).needs, nil); equal(one(line, stops: true).needs, nil)
        for text in ["Which blue should the door get?", "It says needs input: in the middle.", "```\nneeds input: in a log\n```", "needs input: which?\n\nresult: the door is blue"] { equal(one(text).state, .done); equal(one(text, idle).needs, nil) }
        for odd in ["Which?", 5, NSNull(), []] as [Any] { equal(one("Fine.", job(odd)).state, .done) }
        // Once the user has answered, the words before are none any more.
        let h = Home(); var s = young(); s.user("Go", after: 0.01); s.say(line, end: true); s.end(); s.user("The dark one", after: 0.01); s.end(); h.chat("a", s); equal(h.one().needs, nil)
    }),
    ("state: a chat that was only moved into the background is quiet; one that works there or asks is not", {
        let moved: [String: Any] = ["state": "working", "tempo": "blocked", "needs": "send a prompt to start", "detail": "(idle, send a prompt to start)", "output": NSNull(), "intent": "", "firstTerminalAt": NSNull(), "updatedAt": Script.iso(Date())]
        func one(_ job: [String: Any], status: String = "idle", ago: Double = 170_000, last: String = "The door is blue.") -> (Chat, lines: [String]) {
            let h = Home(); var s = Script(at: Date() - ago); s.user("Go", after: 0.01); s.say(last, end: true); s.end()
            h.chat("a", s, status: status, ["kind": "bg", "jobId": "j"]); h.job("j", moved.merging(job) { $1 })
            let r = Hub(home: h.path).read(); return (r.chats[0], r.inbox.waiting)
        }
        for ago in [170_000.0, 60] {
            let (c, lines) = one([:], ago: ago)
            equal(c.state, ago > 1000 ? .idle : .done); equal(c.step, nil); equal(c.needs, nil); equal(c.opens.now, false); equal(lines, []); equal(c.since, c.turn.endedAt)
        }
        // It works there: it was given something, something of it runs, or its own file says so.
        for (job, status) in [(["tempo": "active", "intent": "Paint", "detail": "paints"], "idle"), (["tempo": "active"], "idle"), (["inFlight": ["tasks": 1]], "idle"), (["intent": "Paint"], "idle"), ([:], "busy")] as [([String: Any], String)] { equal(one(job, status: status).0.state, .working) }
        // It asks: in its job, by the state of that, in its own file or in its last words.
        for (job, status, last) in [(["needsAsk": ["id": "q", "text": "Which blue?"]], "idle", "Fine."), (["state": "blocked", "needs": "pick a blue", "intent": "Paint"], "idle", "Fine."), ([:], "waiting", "Fine."), ([:], "idle", "needs input: which blue?")] as [([String: Any], String, String)] {
            equal(one(job, status: status, last: last).0.state, .needsYou)
        }
        // What is missing or odd in the file is no proof.
        for odd in [["needs": NSNull()], ["needs": ""], ["tempo": 5], ["output": "blue"]] as [[String: Any]] { equal(one(odd).0.state, .working) }
    }),
    ("state: what Claude Code tells the Stop hook is the second witness of what still runs", {
        let h = Home(), hub = Hub(home: h.path)
        func stop(_ tasks: Any?, _ crons: Any?, chat: String = "a") -> Stopped? {
            var j: [String: Any] = ["session_id": chat, "hook_event_name": "Stop"]
            (j["background_tasks"], j["session_crons"]) = (tasks, crons)
            return Stopped(hook: try! JSONSerialization.data(withJSONObject: j))
        }
        func write(_ s: Script) { unlink(h.path + "/.claude/projects/-work-shop/a.jsonl"); h.chat("a", s) }
        func told(_ tasks: Any?, _ crons: Any?, line: Int = #line) -> Chat { hub.stopped(stop(tasks, crons)!); check(hub.hasChanged(), line: line); return hub.read().chats[0] }
        var s = young(); s.user("Go", after: 0.01); s.say("Fine.", end: true); s.end(); h.chat("a", s); equal(hub.read().chats[0].state, .done)
        // The records know nothing of these.
        for (type, at) in [("subagent", \Running.agents), ("teammate", \.agents), ("workflow", \.workflows), ("shell", \.shells), ("monitor", \.monitors), ("new kind", \.shells)] {
            let c = told([["id": "x1", "type": type, "status": "running"]], []); equal(c.state, .working); equal(c.running[keyPath: at], 1); equal(c.opens.now, !["subagent", "teammate", "workflow"].contains(type))
        }
        // Its end, told later, is one; an end from before is not.
        _ = told([["id": a, "type": "subagent"]], []); s.clock = Date() - 0.999; s.note(a); h.chat("a", s); equal(hub.read().chats[0].state, .done)
        Thread.sleep(forTimeInterval: 0.01); equal(told([["id": a, "type": "subagent"]], []).state, .working)
        // Nothing runs, says Claude Code, whatever the records add up to. A missing field is not an empty one.
        s = young(); s.user("Go", after: 0.01); s.start(shell: "b1"); s.say("Fine.", end: true); write(s); equal(told([], []).state, .done); equal(told(nil, []).state, .working); equal(told(NSNull(), nil).state, .working)
        var far = young(); far.padding(52_000_000); far.user("Go", after: 0.01); far.start(monitor: "m1"); far.say("Fine.", end: true); write(far); equal(told(nil, nil).running.agents, nil); equal(told([], []).state, .done)
        // It wakes itself up later, so it has not finished. A thing that comes back for ever holds nothing back.
        var c = told([], [["id": "c1", "schedule": "5 9 * * *", "recurring": false]]); equal(c.state, .unknown); equal(c.opens.now, false)
        c = told([], [["id": "c1", "schedule": "*/30 * * * *", "recurring": true]]); equal(c.state, .done); equal(c.opens.now, true)
        // The next turn makes it old.
        s = young(); s.user("Go", after: 0.01); s.say("Fine.", end: true); s.end(); write(s); equal(told([["id": "x1", "type": "subagent"]], []).state, .working)
        s.clock = Date(); s.user("On", after: 0.001); s.say("Yes.", end: true); s.end(); write(s); equal(hub.read().chats[0].state, .done)
        // The last turn of a timer ends the work if no timer is left.
        s = young(); s.user("Go", after: 0.01, ["turnOrigin": "scheduled"]); s.say("Fine.", end: true); s.end(); write(s); equal(hub.read().chats[0].opens.now, false); equal(told([], nil).opens.now, false); equal(told([], []).opens.now, true)
        for none in ["", "[]", "{}", #"{"session_id": 5}"#] { check(Stopped(hook: Data(none.utf8)) == nil, none) }
    }),
    ("state: a turn is over as soon as the Stop hook and the log say so, while the chat's file still waits for other hooks", {
        let h = Home(), hub = Hub(home: h.path)
        func stop() { hub.stopped(Stopped(hook: try! JSONSerialization.data(withJSONObject: ["session_id": "a", "hook_event_name": "Stop", "background_tasks": [], "session_crons": []]))!) }
        func write(_ s: Script, busy: Date) { h.chat("a", s, status: "busy", ["statusUpdatedAt": Int(busy.timeIntervalSince1970 * 1000)]) }
        func now() -> Chat { hub.read().chats[0] }
        func pause() { Thread.sleep(forTimeInterval: 0.02) }
        var s = Script(at: Date() - 5); let busy = s.clock
        s.user("Go", after: 0.01); s.say("I look."); s.say("Fine.", end: true, id: "f1"); write(s, busy: busy)
        equal(now().state, .working); equal(now().turn.endedAt, nil)
        stop(); equal(now().state, .done); check(now().opens.now); check(now().turn.endedAt != nil); equal(hub.read().inbox.replies.first?.line, "Fine.")
        // Another hook sent Claude on: it works again, until the next end that a hook tells. (The script's clock goes on by a second each time.)
        pause(); s.clock = Date() - 1; s.say("One more thing.", id: "f2"); write(s, busy: busy); equal(now().state, .working)
        pause(); s.clock = Date() - 1; s.say("Now it is fine.", end: true, id: "f3"); write(s, busy: busy); equal(now().state, .working)
        pause(); stop(); equal(now().state, .done)
        // The next turn began, and its own words are not in the log yet: the end of the one before is no end of this one.
        Thread.sleep(forTimeInterval: 0.01); write(s, busy: Date()); Thread.sleep(forTimeInterval: 0.01); stop(); equal(now().state, .working)
        // Its file does not say since when: then only its own word counts.
        h.chat("a", s, status: "busy", ["statusUpdatedAt": NSNull()]); stop(); equal(now().state, .working)
        h.chat("a", s, status: "waiting"); stop(); equal(now().state, .needsYou)
    }),
    ("today: what a turn brought that just ended is there with the next look, and the day before needs no chat", {
        let h = Home(), hub = Hub(home: h.path)
        var s = young(); s.user("Go", after: 0.01); h.chat("a", s, status: "busy"); equal(hub.read().today.chats.count, 0)
        s.say("result: the door is blue", end: true); s.end(); h.chat("a", s)
        _ = hub.read(); check(hub.isUnfinished); equal(hub.read().today.chats.map(\.text), ["the door is blue"]); equal(hub.isUnfinished, false)
        let other = Hub(home: h.path); equal(other.day(hub.read().today.date).chats.map(\.text), ["the door is blue"])
    }),
    ("opens: never in the middle of a turn, for words of an earlier one, after the user stopped it, or late", {
        let h = Home()
        for origin in ["human", "scheduled"] {
            var s = young(); s.user("Go", after: 0.01, ["turnOrigin": origin]); s.say("result: the door is blue"); h.chat("a", s, status: "busy")
            equal(h.one().opens.now, false); equal(h.one().opens.at, nil)
        }
        // The result was told by the turn before; this one said nothing.
        var s = Script(at: Date() - 0.9); s.user("Go", after: 0.01, ["turnOrigin": "scheduled"]); s.say("result: the door is blue", end: true); s.end(); h.chat("a", s); equal(h.one().opens.now, true)
        s.user("Go", after: 0.01, ["turnOrigin": "scheduled"]); s.end(); h.chat("a", s); check(h.one().turn.endedAt != nil); equal(h.one().lastMessage?.text, "result: the door is blue"); equal(h.one().opens.now, false)
        // The user stopped it, whoever started it and whatever it said.
        for origin in ["human", "task_notification"] {
            var s = young(); s.user("Go", after: 0.01, ["turnOrigin": origin]); s.say("result: half of the door is blue"); s.record(["type": "user", "message": ["role": "user", "content": "[Request interrupted by user]"]]); h.chat("a", s)
            check(h.one().turn.endedAt != nil); equal(h.one().opens.now, false); check(h.one().opens.because.contains("stopped"))
        }
        // Unknown whether something still runs: the user's own opens and says so, an agent's does not.
        for (origin, now) in [("human", true), ("task_notification", false)] {
            var s = Script(at: Date() - 0.9); s.padding(far); s.user("Go", after: 0.01, ["turnOrigin": origin]); s.say("Fine.", end: true); h.chat("a", s)
            equal(h.one().state, .unknown); equal(h.one().opens.now, now); check(!now || h.one().opens.because.contains("perhaps"))
        }
        s = Script(at: Date() - 90); s.user("Go"); s.say("result: fine", end: true); s.end(); h.chat("a", s); equal(h.one().opens.now, true)
        h.write(".config/autopilot-app/config.json", #"{"idleAfterMinutes": 1}"#); equal(h.one().state, .idle); equal(h.one().opens.now, false)
    }),
    ("opens: a question, a permission and an error always", {
        let h = Home()
        var s = young(); s.user("Go", after: 0.01, ["turnOrigin": "scheduled"]); s.call("t1", "Bash", ["command": "ls"]); h.chat("a", s, status: "waiting", ["waitingFor": "permission prompt"])
        equal(h.one().opens.now, true); equal(h.one().opens.because, "it asks for permission"); equal(h.one().opens.at, h.one().since)
        h.chat("a", s, status: "waiting", ["waitingFor": "input needed"]); equal(h.one().opens.now, true)
        s.say("The limit is reached.", extra: ["isApiErrorMessage": true]); h.chat("a", s); equal(h.one().opens.because, "it stopped with an error")
    }),
    ("settings: wrong ones are said and the usual ones stay", {
        let h = Home(), config = ".config/autopilot-app/config.json"
        for (text, part) in [("{", "not valid"), ("", "not valid"), ("[]", "not valid"), (#"{"idleAfterMinutes": "many", "hideNamesStarting": 5}"#, "idleAfterMinutes, hideNamesStarting"), (#"{"paceMinHours": -1}"#, "paceMinHours"), (#"{"ideas": true}"#, "for ideas"), (#"{"ideas": {"clean": 1, "readyByItself": "yes", "model": "--help", "effort": "a b"}}"#, "ideas.clean, ideas.readyByItself, ideas.model, ideas.effort"), (#"{"ideas": {"model": "opus\n"}}"#, "ideas.model")] {
            h.write(config, text); let p = Hub(home: h.path).read().problems.filter { $0.source == "config" }; check(p.count == 1 && p[0].text.contains(part), "\(p)")
        }
        // An older version of this app had more of them.
        h.write(config, #"{"bigUpdate": {"minSentences": 4}, "hideNamesStarting": ["Sh"]}"#); h.chat("a", Script())
        let s = Hub(home: h.path).read(); equal(s.problems.filter { $0.source == "config" }, []); equal(s.chats, [])
    }),
    ("autopilot: what it works on, its countdown and its shares, as soon as it says so", {
        let h = Home(), now = Date().timeIntervalSince1970, file = ".claude/autopilot/state.json"
        h.write(".claude/autopilot/queue.md", "- [ ] Build a kite. It flies. @~/x\n- [ ] Paint it @~/x\n"); h.age(".claude/autopilot/queue.md", 60)
        func read() -> State { Hub(home: h.path).read() }
        let kite = read().ideas.items.first { $0.title == "Build a kite" }!.id
        // Without a state there is no problem either: autopilot was never used.
        equal(read().problems.filter { $0.source == "autopilot" }, []); equal(read().autopilot.enabled, false); equal(read().ideas.items.map(\.share), [nil, nil])
        var j: [String: Any] = ["enabled": true, "paused_until": now + 500, "session": ["item": "Build a kite. It flies. @~/x", "session_id": "s", "started": now - 60], "shares": ["Build a kite. It flies. @~/x": ["used_percent": 1.5, "limit_percent": 6], "Paint it @~/x": [:]],
                                "countdown": ["item": "Build a kite. It flies. @~/x", "seconds": 900, "starts_at": Int(now) + 600, "held": false]]
        h.write(file, json: j)
        let s = read(), a = s.autopilot
        equal(a.worksOn, "Build a kite"); equal(a.ideaId, kite); equal(a.chatId, "s"); check(a.startedAt != nil && a.pausedUntil != nil)
        equal(a.countdown?.title, "Build a kite"); equal(a.countdown?.ideaId, kite); equal(a.countdown?.held, false); equal(a.countdown?.startsAt, Date(timeIntervalSince1970: Double(Int(now) + 600))); equal(a.countdown?.seconds, 900); equal(a.countdown?.left, nil)
        // Held: the time it would have started says nothing any more, what is left does.
        j["countdown"] = ["item": "Paint it @~/x", "seconds": 900, "starts_at": Int(now) + 600, "held": true, "held_at": now, "left": 432.7]; h.write(file, json: j)
        equal(read().autopilot.countdown?.held, true); equal(read().autopilot.countdown?.startsAt, nil); equal(read().autopilot.countdown?.left, 432)
        equal(s.ideas.items.first { $0.id == kite }?.share?.usedPercent, 1.5); equal(s.ideas.items.first { $0.id == kite }?.share?.limitPercent, 6); equal(s.ideas.items.first { $0.id != kite }?.share, nil)
        // Off means that nothing is counted down; a pause that is over is none; an idea that is gone has no id.
        j["enabled"] = false; j["paused_until"] = now - 5; h.write(file, json: j); equal(read().autopilot.countdown, nil); equal(read().autopilot.pausedUntil, nil)
        h.write(".claude/autopilot/queue.md", "- [ ] Paint it @~/x\n"); equal(read().autopilot.ideaId, nil); equal(read().autopilot.worksOn, "Build a kite")
    }),
    ("autopilot: a start by hand that did not happen, and a countdown that nobody ends any more", {
        let h = Home(), now = Date().timeIntervalSince1970, file = ".claude/autopilot/state.json"
        h.write(".claude/autopilot/queue.md", "- [ ] Paint it @~/x\n"); h.age(".claude/autopilot/queue.md", 60)
        func read() -> Autopilot { Hub(home: h.path).read().autopilot }
        // `run` works while autopilot is off, too.
        for on in [true, false] {
            h.write(file, json: ["enabled": on, "not_started": ["item": "Paint it @~/x", "why": "the week is used up", "at": now - 5]])
            let n = read().notStarted; equal(n?.title, "Paint it"); check(n?.ideaId != nil && n?.ideaId == Hub(home: h.path).read().ideas.items[0].id); equal(n?.why, "the week is used up"); check(abs(n!.at.timeIntervalSince1970 - now + 5) < 0.01)
        }
        h.write(file, json: ["not_started": ["item": "Gone @~/x", "why": "w", "at": now]]); equal(read().notStarted?.ideaId, nil); equal(read().notStarted?.title, "Gone")
        h.write(file, json: ["not_started": ["item": NSNull(), "why": "nothing is ready", "at": now]]); equal(read().notStarted?.title, nil); equal(read().notStarted?.why, "nothing is ready")
        for none in [NSNull(), "x", ["why": "", "at": now], ["why": "w"], ["at": now]] as [Any] { h.write(file, json: ["not_started": none]); equal(read().notStarted, nil) }
        // (last look, start) from now in seconds.
        for (looked, start, held, isThere) in [(-1000.0, -500.0, false, false), (-1000, 500, false, true), (-800, -500, false, true), (-1000, -500, true, true), (-10, -5, false, true)] {
            h.write(file, json: ["enabled": true, "last_tick": now + looked, "countdown": ["item": "Paint it @~/x", "seconds": 300, "starts_at": now + start, "held": held, "left": 20]])
            equal(read().countdown != nil, isThere)
        }
    }),
    ("ideas: blocked, for a session of the user's own, and a text that is too long for an address", {
        let h = Home()
        h.write(".claude/autopilot/queue.md", "- [ ] a #blocked @~/x\n- [ ] #merge the branch @~/x\n- [ ] b. \(String(repeating: "word ", count: 3000)) @~/x\n")
        let all = Hub(home: h.path).read().ideas.items
        equal(all.map(\.title), ["B", "A"]); equal(all[1].state, .held); equal(all[1].because, "blocked"); check(all[0].openURL.count < 9000, "\(all[0].openURL.count)")
        // One sign can be made of thousands.
        for odd in ["a" + String(repeating: "\u{301}", count: 30_000), String(repeating: "👨‍👩‍👧‍👦", count: 8000)] {
            h.write(".claude/autopilot/queue.md", "- [ ] b. \(odd) @~/x\n")
            let url = Hub(home: h.path).read().ideas.items[0].openURL
            check(url.count < 19_000 && URLComponents(string: url)?.queryItems?[0].value?.hasSuffix("…") == true, "\(url.count)")
        }
    }),
]
