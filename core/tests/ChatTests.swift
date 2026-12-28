import Foundation
import HubCore

/// Writes transcripts the way Claude Code does, with invented words.
struct Script {
    var text = ""
    var clock: Date
    var messages = 0
    /// Less than 1: everything follows faster.
    var pace = 1.0
    init(at: Date = Date() - 600) { clock = at }

    static func iso(_ d: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: d)
    }
    mutating func record(_ r: [String: Any], after seconds: Double = 1) {
        clock += seconds * pace
        var r = r
        r["timestamp"] = Self.iso(clock)
        r["entrypoint"] = r["entrypoint"] ?? "cli"
        text += String(decoding: try! JSONSerialization.data(withJSONObject: r, options: [.withoutEscapingSlashes, .sortedKeys]), as: UTF8.self) + "\n"
    }
    mutating func user(_ t: Any, source: String = "typed", kind: String = "human", after s: Double = 1, _ more: [String: Any] = [:]) {
        record(["type": "user", "promptSource": source, "origin": ["kind": kind], "message": ["role": "user", "content": t]].merging(more) { $1 }, after: s)
    }
    mutating func say(_ t: String, end: Bool = false, id: String? = nil, extra: [String: Any] = [:]) {
        messages += 1
        record(["type": "assistant", "message": ["id": id ?? "m\(messages)", "role": "assistant", "model": "claude", "stop_reason": end ? "end_turn" : "tool_use",
                                                 "content": [["type": "text", "text": t]]]].merging(extra) { $1 })
    }
    mutating func call(_ id: String, _ name: String, _ input: [String: Any]) {
        messages += 1
        record(["type": "assistant", "message": ["id": "m\(messages)", "role": "assistant", "model": "claude", "stop_reason": "tool_use",
                                                 "content": [["type": "tool_use", "id": id, "name": name, "input": input]]]])
    }
    mutating func result(_ id: String, _ result: Any = ["stdout": "ok"], content: String = "ok") {
        record(["type": "user", "message": ["role": "user", "content": [["type": "tool_result", "tool_use_id": id, "content": content]]], "toolUseResult": result])
    }
    mutating func start(agent id: String) { call("t" + id, "Agent", ["description": "look"]); result("t" + id, ["status": "async_launched", "isAsync": true, "agentId": id]) }
    mutating func start(shell id: String) { call("t" + id, "Bash", ["command": "serve"]); result("t" + id, ["stdout": "", "backgroundTaskId": id]) }
    mutating func note(_ id: String, _ status: String = "completed", summary: String = "s", result: String = "ok", as type: String = "queue-operation") {
        let t = "<task-notification>\n<task-id>\(id)</task-id>\n<status>\(status)</status>\n<summary>\(summary)</summary>\n<result>\(result)</result>\n</task-notification>"
        if type == "user" { user(t, source: "system", kind: "task-notification") } else { record(["type": "queue-operation", "operation": "enqueue", "content": t]) }
    }
    mutating func end(agents: Int = 0, workflows: Int = 0, milliseconds: Int = 5000) {
        record(["type": "system", "subtype": "turn_duration", "durationMs": milliseconds, "pendingBackgroundAgentCount": agents, "pendingWorkflowCount": workflows], after: 0)
    }
    /// Bookkeeping between the records, which is most of a real file.
    mutating func padding(_ bytes: Int) {
        let line = #"{"type":"api-request-blob","message":{"content":""# + String(repeating: "x", count: 50_000) + "\"}}\n"
        for _ in 0..<max(1, bytes / line.utf8.count) { text += line }
    }
}

let me = Int(getpid())
/// When this program began.
let myBirth: Date = {
    var info = proc_bsdinfo()
    proc_pidinfo(getpid(), PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size))
    return Date(timeIntervalSince1970: Double(info.pbi_start_tvsec))
}()
/// The way Claude Code writes the start of a process.
let myStart: String = {
    var info = proc_bsdinfo(), t = tm()
    proc_pidinfo(getpid(), PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size))
    var start = time_t(info.pbi_start_tvsec)
    gmtime_r(&start, &t)
    var b = [CChar](repeating: 0, count: 64)
    strftime(&b, 64, "%a %b %d %H:%M:%S %Y", &t)
    return b.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
}()

extension Home {
    /// A chat that lives in this test program itself.
    func chat(_ id: String = "chat-1", _ script: Script?, status: String? = "idle", _ more: [String: Any] = [:]) {
        var j: [String: Any] = ["pid": me, "procStart": myStart, "sessionId": id, "cwd": "/work/shop", "kind": "interactive", "entrypoint": "cli", "name": "Shop",
                                "startedAt": Int(Date().timeIntervalSince1970 * 1000) - 900_000, "statusUpdatedAt": Int(Date().timeIntervalSince1970 * 1000) - 60_000, "updatedAt": 1]
        if let status { j["status"] = status }
        write(".claude/sessions/\(abs(id.hashValue % 1_000_000_000_000)).json", json: j.merging(more) { $1 })
        if let script { write(".claude/projects/-work-shop/\(id).jsonl", script.text) }
    }
    func job(_ id: String, _ j: [String: Any]) { write(".claude/jobs/\(id)/state.json", json: j) }
    func one(at now: Date = Date(), line: Int = #line) -> Chat {
        let c = Hub(home: path).read(now: now).chats
        check(c.count == 1, "\(c.count) chats", line: line)
        return c.first ?? Hub(home: "/nowhere").read().chats[0]
    }
}

private let a = "a0123456789abcdef"
/// The tests run inside a process that is younger than the invented chats, so times are after its start.
private func young() -> Script { Script(at: Date() - 1) }

/// What Claude Code gives the hook.
private func ask(_ tool: String, _ input: [String: Any], _ seconds: Double = 0, chat: String = "a", _ more: [String: Any] = [:]) -> Asked? {
    let j: [String: Any] = ["session_id": chat, "hook_event_name": "PermissionRequest", "cwd": "/work/side", "tool_name": tool, "tool_input": input]
    return Asked(hook: try! JSONSerialization.data(withJSONObject: j.merging(more) { $1 }), at: Date() - seconds)
}
private func ask(_ tool: String, _ input: [String: Any], _ seconds: Double = 0, chat: String = "a") -> Asked { ask(tool, input, seconds, chat: chat, [:])! }

let chatTests: [Test] = [
    ("chats: name, folder, place and state", {
        let h = Home()
        var s = Script()
        s.user("Paint the door, please"); s.say("I look at the door."); s.say("The door is blue now.", end: true); s.end()
        h.chat("a", s)
        h.chat("b", s, ["entrypoint": "claude-desktop", "hostSessionId": "local_12-ab", "startedAt": 1_700_000_000_000])
        h.chat("c", s, status: "busy", ["kind": "bg", "jobId": "c", "startedAt": 1_700_000_001_000])
        h.chat("d", s, ["entrypoint": "claude-vscode", "startedAt": 1_700_000_002_000])
        let c = Hub(home: h.path).read().chats
        equal(c.map(\.id), ["b", "c", "d", "a"])
        equal(c.map(\.runsIn), [.claudeApp, .background, nil, .terminal])
        equal(c.map(\.state), [.done, .working, .done, .done])
        equal(c.map(\.openURL), ["claude://claude.ai/epitaxy/local_12-ab", nil, nil, nil])
        equal(c.map(\.otherURL), ["claude://code/continue?session=local_12-ab", nil, nil, nil])
        equal(c[3].name, "Shop"); equal(c[3].folder, "/work/shop"); equal(c[3].pid, me)
        equal(c[3].lastMessage?.text, "The door is blue now."); equal(c[3].userMessage?.text, "Paint the door, please")
        equal(c[3].turn.seconds, 5); equal(c[3].since, c[3].turn.endedAt)
        check(c[1].turn.startedAt != nil && c[1].turn.endedAt == nil, "a running turn has a start and no end")
        equal(c[1].since, c[1].turn.startedAt)
    }),
    ("chats: only living ones, never a script's, never a hidden one", {
        let h = Home(), s = Script()
        h.chat("dead", s, ["pid": 999_999])
        // A file without a start that can be read says nothing about the process that has its number now.
        for (n, start) in (["Thu Jan  1 10:00:00 2026", "", "soon", 5, NSNull()] as [Any]).enumerated() { h.chat("other-\(n)", s, ["procStart": start]) }
        h.chat("script", s, ["entrypoint": "sdk-cli"])
        // Only what the user's own settings name.
        h.write(".config/autopilot-app/config.json", #"{"hideNamesStarting": ["canary-"]}"#)
        h.chat("canary", s, ["name": "canary-1"])
        for odd in ["..", "../x", "a/b", "."] { h.chat(odd, nil) }
        h.chat("zero", s, ["pid": 0]); h.chat("minus", s, ["pid": -5]); h.chat("text", s, ["pid": "x"]); h.chat("huge", s, ["pid": 1e30])
        equal(Hub(home: h.path).read().chats, [])
        h.chat("mine", s)
        equal(Hub(home: h.path).read().chats.map(\.id), ["mine"])
        unlink(h.path + "/.config/autopilot-app/config.json")
        equal(Set(Hub(home: h.path).read().chats.map(\.id)), ["mine", "canary"])
    }),
    ("chats: the key files beside them are never read", {
        let h = Home()
        h.chat("a", Script())
        // If one were read, it would show up as a chat.
        for (n, name) in ["74722.0123abcd.key", "74722.json.key", "key.json", "1.2.json"].enumerated() {
            h.write(".claude/sessions/" + name, json: ["pid": me, "sessionId": "key-\(n)", "status": "idle"])
        }
        let s = Hub(home: h.path).read()
        equal(s.chats.map(\.id), ["a"]); equal(s.problems.filter { $0.source == "chats" }, [])
    }),
    ("chats: what is not known is null", {
        let h = Home()
        h.chat("a", nil, status: nil, ["name": NSNull(), "cwd": NSNull(), "entrypoint": NSNull(), "statusUpdatedAt": NSNull()])
        let c = h.one()
        equal([c.state == .unknown, c.since == nil, c.lastMessage == nil, c.userMessage == nil, c.running.agents == nil, c.running.shells == nil], Array(repeating: true, count: 6))
        let json = (try! JSONSerialization.jsonObject(with: Hub(home: h.path).read().json()) as! [String: Any])["chats"] as! [[String: Any]]
        for k in ["name", "folder", "runsIn", "since", "step", "lastMessage", "userMessage", "needs", "openURL", "hostSessionId", "jobId", "tty"] {
            check(json[0][k] is NSNull, "\(k) has to be there as null, it is \(String(describing: json[0][k]))")
        }
        h.chat("a", Script(), status: "dreaming")
        equal(h.one().state, .unknown)
    }),
    ("chats: a log that cannot be opened, or holds something else, is a problem as long as that is so", {
        let h = Home(), hub = Hub(home: h.path)
        var words = Script(); words.user("Hello"); words.say("Good morning.", end: true); words.end(); h.chat("a", words)
        func says() -> Int { hub.read().problems.count { $0.source == "chats" } }
        equal(says(), 0)
        guard let log = h.files(".claude/projects").map({ h.path + "/.claude/projects/" + $0 + "/a.jsonl" }).first(where: FileManager.default.fileExists) else { check(false, "no log"); return }
        let whole = try Data(contentsOf: URL(fileURLWithPath: log))
        // One that begins now and has nothing yet is no problem.
        try Data().write(to: URL(fileURLWithPath: log)); equal(says(), 0)
        try Data("not a record\n".utf8).write(to: URL(fileURLWithPath: log)); equal(says(), 1); equal(hub.read().chats.count, 1)
        try whole.write(to: URL(fileURLWithPath: log)); equal(says(), 0)
        let other = Hub(home: h.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: log)
        equal(other.read().problems.count { $0.source == "chats" }, 1)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: log)
        equal(other.read().problems.count { $0.source == "chats" }, 0); equal(other.read().chats.first?.lastMessage?.text, "Good morning.")
    }),
    ("chats: broken, empty and half-written files", {
        let h = Home()
        h.write(".claude/sessions/5.json", "{\"pid\": 1")
        h.write(".claude/sessions/6.json", "")
        h.write(".claude/sessions/7.json", "[]")
        let s = Hub(home: h.path).read()
        equal(s.chats, []); equal(s.problems.filter { $0.source == "chats" }.count, 3)
        // Known a moment ago, half-written now.
        let k = Home()
        k.chat("a", Script())
        let hub = Hub(home: k.path)
        equal(hub.read().chats.count, 1)
        k.write(".claude/sessions/" + k.files(".claude/sessions")[0], "{\"pid\"")
        equal(hub.read().chats.count, 1)
        var t = Script()
        t.user("Go"); t.text += "{broken\n\n\u{0}\n[1]\n\"x\"\n{\"type\":\"user\"}\n{\"type\":\"assistant\",\"message\":{\"content\":7}}\n"; t.say("Fine.", end: true)
        t.text += #"{"type":"assistant","message":{"id":"z","content":[{"type":"text","text":"half"#
        let b = Home(); b.chat("a", t)
        equal(b.one().lastMessage?.text, "Fine.")
        let e = Home(); e.chat("a", Script())
        equal(e.one().state, .idle); equal(e.one().running.agents, 0)
    }),
    ("chats: one that moved to another folder is followed there", {
        let old = ".claude/projects/-work-shop/a.jsonl", new = ".claude/projects/-work-side/a.jsonl"
        for (isGone, place) in [(true, new), (false, new), (true, ".claude/projects/-other/a.jsonl")] {
            let h = Home(), hub = Hub(home: h.path)
            func last() -> String? { hub.read().chats.first?.lastMessage?.text }
            var s = Script(); s.user("Go"); s.say("Here.", end: true); h.chat("a", s); h.age(old, 60); equal(last(), "Here.")
            // The session says so first; what was known holds until the file is there.
            h.chat("a", nil, ["cwd": "/work/side"]); if isGone { unlink(h.path + "/" + old) }; equal(last(), "Here.")
            _ = hub.hasChanged(); s.say("There.", end: true); h.write(place, s.text); if place == new { equal(hub.hasChanged(), true) }; equal(last(), "There.")
            s.say("Still there.", end: true); h.write(place, s.text); equal(last(), "Still there.")
        }
        // Back in the first folder: the file that is written counts, not the one that has the name.
        let h = Home(); var s = Script(); s.user("Go"); s.say("Old.", end: true); h.chat("a", s); h.age(old, 60); s.say("New.", end: true); h.write(new, s.text); equal(h.one().lastMessage?.text, "New.")
    }),
    ("chats: the last message is joined, and errors are marked", {
        let h = Home()
        var s = Script()
        s.user("Go"); s.say("**One.**", id: "m"); s.say("Two with `code` and a [link](https://example.org/x).", end: true, id: "m"); s.end()
        h.chat("a", s)
        equal(h.one().lastMessage?.text, "**One.**\n\nTwo with `code` and a [link](https://example.org/x).")
        equal(h.one().lastMessage?.preview, "One. Two with code and a link.")
        s.user("On"); s.say("The limit is reached.", extra: ["isApiErrorMessage": true]); h.chat("a", s)
        equal(h.one().state, .needsYou); equal(h.one().needs?.kind, .error); equal(h.one().lastMessage?.isError, true)
        // Whatever of it still runs, nobody goes on.
        var t = young(); t.user("Go", after: 0.01); t.start(shell: "b1"); t.say("The limit is reached.", extra: ["isApiErrorMessage": true]); h.chat("a", t); equal(h.one().running.shells, 1); equal(h.one().state, .needsYou); equal(h.one().needs?.kind, .error)
        s.user("On again"); s.say(String(repeating: "long ", count: 10_000), end: true); h.chat("a", s)
        equal(h.one().state, .done); equal(h.one().lastMessage?.cut, true); check(h.one().lastMessage!.preview.count <= 281)
    }),
    ("chats: the user's words are only the user's", {
        let h = Home()
        var s = Script()
        s.user("<system-reminder>\nnot mine\n</system-reminder>\nMy words")
        s.user("from another chat", source: "system", kind: "peer")
        s.note("a0123456789abcdef", as: "user")
        s.record(["type": "user", "isMeta": true, "message": ["role": "user", "content": "meta"]])
        s.record(["type": "user", "isCompactSummary": true, "message": ["role": "user", "content": "This session is being continued"]])
        h.chat("a", s)
        equal(h.one().userMessage?.text, "My words")
        s.record(["type": "attachment", "attachment": ["type": "queued_command", "prompt": "Sent meanwhile", "commandMode": "prompt", "origin": ["kind": "human"]]])
        h.chat("a", s)
        equal(h.one().userMessage?.text, "Sent meanwhile")
        s.user("<command-name>/plan</command-name>\n<command-args>the door</command-args>"); h.chat("a", s)
        equal(h.one().userMessage?.text, "/plan the door")
        s.user([["type": "text", "text": "With a picture"], ["type": "image"]]); h.chat("a", s)
        equal(h.one().userMessage?.text, "With a picture")
    }),
    ("chats: an interrupted turn is over but not done", {
        let h = Home()
        var s = Script()
        s.user("Go"); s.say("I start."); s.call("t1", "Bash", ["command": "x"]); s.record(["type": "user", "message": ["role": "user", "content": [["type": "text", "text": "[Request interrupted by user for tool use]"]]]])
        h.chat("a", s)
        equal(h.one().state, .idle); equal(h.one().userMessage?.text, "Go"); check(h.one().turn.endedAt != nil)
    }),
    ("agents and shells: started, ended, sent on again", {
        let h = Home(), a = "a0123456789abcdef", b = "afedcba9876543210"
        var s = young()
        s.user("Go", after: 0.01); s.start(agent: a); s.start(agent: b); s.start(shell: "b12345678")
        h.chat("a", s, status: "busy")
        equal(h.one().running, h.running(2, 0, 1))
        s.say("They work.", end: true); s.end(agents: 2)
        h.chat("a", s)
        equal(h.one().state, .working); check(h.one().since != nil)
        s.note(a); s.note("b12345678", "failed"); h.chat("a", s)
        equal(h.one().running, h.running(1, 0, 0))
        // Progress is no end; the same note comes a second time when Claude reads it.
        s.record(["type": "queue-operation", "operation": "enqueue", "content": "<task-notification>\n<task-id>\(b)</task-id>\n<event>x</event></task-notification>"])
        s.call("t9", "SendMessage", ["to": a]); s.result("t9", ["success": true, "resumedAgentId": a]); s.note(a, as: "user"); h.chat("a", s)
        equal(h.one().running, h.running(2, 0, 0))
        s.note(a, "killed"); s.call("t8", "TaskStop", ["task_id": b]); s.result("t8", ["task_id": b, "task_type": "local_agent", "message": "stopped"])
        s.say("Both are finished, and nothing is left.", end: true); s.end(); h.chat("a", s)
        equal(h.one().running, h.running(0, 0, 0)); equal(h.one().state, .done)
    }),
    ("agents: Claude's own count at the end of a turn wins", {
        let h = Home()
        var s = young()
        s.user("Go", after: 0.01); s.start(agent: "a0123456789abcdef"); s.end(agents: 3, workflows: 1); h.chat("a", s)
        equal(h.one().running, h.running(3, 1, 0))
        s.note("a1111111111111111"); h.chat("a", s)
        equal(h.one().running, h.running(2, 1, 0))
        s.end(); h.chat("a", s)
        equal(h.one().running, h.running(0, 0, 0))
    }),
    ("agents: one that waits for its own work has not ended, whatever its note and Claude's count say", {
        // 963 ends of turns on a real Mac: Claude's count leaves such agents out, and 191 of 209 came back within the hour.
        let h = Home(), interim = "Agent \"x\" is waiting on its own background work"
        var s = Script(at: Date() - 0.9)
        s.user("Go", after: 0.01); s.start(agent: a); s.say("It works.", end: true); s.end(agents: 1); s.clock = Date() - 0.5
        s.note(a, summary: interim); s.note(a, summary: interim, as: "user"); s.say("It waits.", end: true); s.end(); h.chat("a", s)
        equal(h.one().running, h.running(1, 0, 0)); equal(h.one().state, .working)
        // Its own file says that it is finished, or was stopped: at once, and also if the Stop hook still counts it.
        let meta = ".claude/projects/-work-shop/a/subagents/agent-\(a).meta.json"
        for word in ["finished", "stoppedByUser"] {
            h.write(meta, json: ["spawnDepth": 1, word: true]); equal(h.one().running.agents, 0); equal(h.one().state, .done); equal(h.one().opens.now, true)
            let hub = Hub(home: h.path)
            hub.stopped(Stopped(hook: try JSONSerialization.data(withJSONObject: ["session_id": "a", "background_tasks": [["id": a, "type": "subagent"]]]))!); equal(hub.read().chats[0].running.agents, 0)
        }
        h.write(meta, json: ["spawnDepth": 1]); equal(h.one().running.agents, 1)
        // Not for ever.
        let t = h.one(at: Date() + 3700); equal(t.running.agents, 0); equal(t.state, .done)
        // Its end is one, also in the words of the note before, if its report came.
        for (summary, result) in [("Agent \"x\" finished", "ok"), (interim, "The report was delivered to you.")] {
            var u = s; u.note(a, summary: summary, result: result); h.chat("a", u); equal(h.one().running, h.running(0, 0, 0)); equal(h.one().state, .done)
            // The note from before is read late.
            u.note(a, summary: interim, as: "user"); h.chat("a", u); equal(h.one().running.agents, 0)
        }
        // Stopped, or sent on and then finished.
        var u = s; u.call("t8", "TaskStop", ["task_id": a]); u.result("t8", ["task_id": a, "task_type": "local_agent"]); h.chat("a", u); equal(h.one().running.agents, 0)
        u = s; u.result("t9", ["success": true, "resumedAgentId": a]); h.chat("a", u); equal(h.one().running.agents, 1); u.note(a); h.chat("a", u); equal(h.one().running.agents, 0)
        // It started before the part that is read.
        u = Script(at: Date() - 0.9); u.user("Go", after: 0.01); u.end(agents: 1); u.note(a, summary: interim); h.chat("a", u); equal(h.one().running.agents, 1); u.note(a); h.chat("a", u); equal(h.one().running.agents, 0)
    }),
    ("agents: those of a process before this one are gone", {
        let h = Home()
        var s = Script(at: Date() - 90_000)
        s.user("Go"); s.start(agent: "a0123456789abcdef"); s.start(shell: "b12345678"); s.end(agents: 4); h.chat("a", s)
        equal(h.one().running, h.running(0, 0, 0)); equal(h.one().state, .idle)
    }),
    ("agents: one that Claude waits for counts too", {
        let h = Home()
        var s = young()
        s.user("Go", after: 0.01); s.call("t1", "Agent", ["description": "Compare two blues"]); h.chat("a", s, status: "busy")
        equal(h.one().running.agents, 1); equal(h.one().step?.text, "Compare two blues")
    }),
    ("shells: one from before the part that is read is seen as a process", {
        let h = Home()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh"); p.arguments = ["-c", "sleep 20; true"]
        try p.run()
        defer { p.terminate() }
        Thread.sleep(forTimeInterval: 1.1)
        var s = Script(at: Date() - 0.5)
        s.padding(52_000_000); s.user("Go", after: 0.01); s.say("Fine.", end: true); s.end(); h.chat("a", s)
        guard String(cString: getpwuid(getuid()).pointee.pw_shell).hasSuffix("zsh") else { return }
        equal(h.one().running.shells, 1); equal(h.one().state, .working)
    }),
    ("step: the task, then the summary, then the call, then the last words", {
        let h = Home()
        var s = young()
        s.user("Go", after: 0.01); s.say("I look for the brush first."); h.chat("a", s, status: "busy", ["kind": "bg", "jobId": "j"])
        equal(h.one().step, Step.of("I look for the brush first.", .message))
        for (name, input, text) in [("Bash", ["command": "ls -l\npwd", "description": "List the brushes"], "List the brushes"), ("Bash", ["command": "ls -l\npwd"], "ls -l"),
                                    ("Read", ["file_path": "/work/shop/door.txt"], "Reading door.txt"), ("Edit", ["file_path": "/a/b.c"], "Editing b.c"), ("Read", [:], "Reading a file"),
                                    ("WebFetch", ["url": "https://example.org/a?b"], "Reading example.org"), ("mcp__paint__mix_two", [:], "paint: mix_two"), ("New", [:], "New")] as [(String, [String: String], String)] {
            var t = s
            t.call("t1", name, input); h.chat("a", t, status: "busy", ["kind": "bg", "jobId": "j"])
            equal(h.one().step, Step.of(text, .tool, tool: text))
        }
        s.call("t1", "Bash", ["command": "ls", "description": "List the brushes"]); h.chat("a", s, status: "busy", ["kind": "bg", "jobId": "j"])
        h.job("j", ["state": "working", "detail": "painting the door", "updatedAt": Script.iso(Date() + 5)])
        equal(h.one().step, Step.of("painting the door", .summary, tool: "List the brushes"))
        h.job("j", ["state": "working", "detail": "old news", "updatedAt": Script.iso(Date() - 5000)])
        equal(h.one().step?.source, .tool)
        h.write(".claude/tasks/a/1.json", json: ["subject": "Paint", "status": "completed"])
        h.write(".claude/tasks/a/2.json", json: ["subject": "Paint the frame", "activeForm": "Painting the frame", "status": "in_progress"])
        equal(h.one().step, Step.of("Painting the frame", .task, tool: "List the brushes"))
        s.result("t1"); s.say("Done.", end: true); s.end(); h.chat("a", s); h.job("j", ["state": "done"])
        equal(h.one().step, nil)
        // Only moved into the background, it waits for its first words and does nothing.
        let n = Home(); var u = young(); u.record(["type": "system", "subtype": "started"])
        for (detail, works) in [("idle \u{2014} send a prompt to start", false), ("Idle", false), ("painting the door", true)] {
            n.job("j", ["state": "working", "detail": detail, "updatedAt": Script.iso(Date() + 5)]); n.chat("a", u, status: "idle", ["kind": "bg", "jobId": "j"])
            equal(n.one().state == .working, works); equal(n.one().step == nil, !works)
        }
    }),
    ("needs you: a wait that only the files tell of counts when it has stood for a moment without a break", {
        let h = Home(), hub = Hub(home: h.path), t = Date(); hub.settles = 0.4
        var s = Script(at: t - 3); s.user("Go", after: 0.01)
        func state(_ status: String, _ at: Double, _ id: String = "a") -> Chat.Status? { h.chat(id, s, status: status); return hub.read(now: t + at).chats.first { $0.id == id }?.state }
        equal(state("busy", 0), .working)
        equal(state("waiting", 0.1), .working); equal(hub.settlesAt, t + 0.5); equal(state("waiting", 0.49), .working); equal(state("waiting", 0.51), .needsYou); equal(hub.settlesAt, nil); equal(state("waiting", 9), .needsYou)
        // A break begins it anew.
        equal(state("busy", 10), .working); equal(state("waiting", 10.1), .working); equal(state("busy", 10.4), .working); equal(state("waiting", 10.6), .working); equal(state("waiting", 10.9), .working); equal(state("waiting", 11.1), .needsYou)
        // A clock that was set back does not make it wait for longer.
        equal(state("busy", 12), .working); equal(state("waiting", 12.1), .working); equal(state("waiting", 5), .working); equal(state("waiting", 5.5), .needsYou)
        // A question in the log is one as well; and its answer, a moment later, is the end of it.
        equal(state("busy", 13), .working); s.call("q1", "AskUserQuestion", ["questions": [["question": "Blue or red?", "options": []]]])
        equal(state("busy", 13.1), .working); equal(hub.read(now: t + 13.6).chats.first?.needs?.kind, .question)
        // A hook told of it: at once, also while the chat's own file still says that it works.
        let i = Home(), told = Hub(home: i.path), which = ["questions": [["question": "Blue or red?", "options": []]]]; told.settles = 0.4
        var b = Script(at: t - 3); b.user("Go", after: 0.01); i.chat("a", b, status: "busy"); told.asked = [ask("AskUserQuestion", which)]; equal(told.read(now: t).chats[0].state, .working)
        b.call("q1", "AskUserQuestion", which); i.chat("a", b, status: "busy"); equal(told.read(now: t + 0.1).chats[0].state, .needsYou); equal(told.settlesAt, nil)
        // What stands there at the first look has stood long enough, and a program that looks once waits for nothing.
        let new = Hub(home: h.path); new.settles = 0.4; equal(new.read(now: t + 14).chats.first?.state, .needsYou); equal(Hub(home: h.path).read(now: t + 14).chats.first?.state, .needsYou)
    }),
    ("needs you: a request is over only when two looks a moment apart found it so", {
        let h = Home(), hub = Hub(home: h.path), t = Date(), waits = ["waitingFor": "permission prompt"]; hub.settles = 0.4
        var s = young(); s.user("Go", after: 0.01); s.call("t1", "Bash", ["command": "ls"]); let one = ask("Bash", ["command": "ls"]); hub.asked = [one]
        func open(_ status: String, _ at: Double) -> Bool { h.chat("a", s, status: status, waits); return hub.read(now: t + at).chats[0].needs?.request == one.id.uuidString }
        check(open("waiting", 0))
        // Many files change in one instant, and this one is just being written.
        for at in [1, 1.1, 1.2, 1.35] { check(!open("busy", at)); equal(hub.closed, []); equal(hub.isInDoubt, true) }
        check(open("waiting", 1.38)); equal(hub.isInDoubt, false)
        check(!open("busy", 2)); equal(hub.closed, []); check(!open("busy", 2.41)); equal(hub.closed, [one]); check(!open("waiting", 2.5)); equal(hub.closed, [one])
    }),
    ("state: a glimpse at a log that grew says only whether its chat asks, begins or ends", {
        let h = Home(), hub = Hub(home: h.path)
        var s = Script(at: Date() - 60); s.user("Go", after: 0.01); s.call("t1", "Bash", ["command": "ls"]); h.chat("a", s, status: "busy"); equal(hub.read().chats[0].state, .working)
        /// Only the log is written.
        func grows(_ status: String = "busy", _ f: (inout Script) -> Void) -> Bool { f(&s); h.chat("a", s, status: status); return hub.glimpse(["a", "agent-x"]) }
        check(!hub.glimpse(["a"])); check(!hub.glimpse(["nobody"]))
        check(!grows { $0.result("t1") }); check(!grows { $0.say("I look on.") }); check(!grows { $0.call("t2", "Read", ["file_path": "/x"]) })
        check(grows { $0.call("q1", "AskUserQuestion", ["questions": [["question": "Which blue?", "options": []]]]) }, "asks"); check(!hub.glimpse(["a"])); equal(hub.read().chats[0].state, .needsYou)
        check(grows { $0.result("q1") }, "is answered"); equal(hub.read().chats[0].state, .working)
        check(grows { $0.say("Blue it is.", end: true) }, "ends"); h.chat("a", s, status: "idle"); equal(hub.read().chats[0].state, .done)
        check(grows("idle") { $0.user("More") }, "begins"); h.chat("a", s, status: "busy"); _ = hub.read()
        // While a hook of it waits, the result of any call may be the answer.
        s.call("t3", "Bash", ["command": "make"]); h.chat("a", s, status: "waiting"); hub.asked = [ask("Bash", ["command": "make"])]; _ = hub.read(); check(grows("waiting") { $0.result("t3") }, "answered in Claude")
        // One whose log was not there yet.
        h.chat("b", nil, status: "busy"); _ = hub.read(); check(hub.glimpse(["b"])); h.chat("b", young(), status: "busy"); _ = hub.read(); check(!hub.glimpse(["b"]))
    }),
    ("needs you: a permission; for what, no file says", {
        let h = Home()
        var s = young(); s.user("Go", after: 0.01); s.call("t1", "Bash", ["command": "git push origin dev"])
        for why in ["permission prompt", "sandbox request", "worker request"] {
            h.chat("a", s, status: "waiting", ["waitingFor": why, "statusUpdatedAt": Int(Date().timeIntervalSince1970 * 1000)])
            equal(h.one().state, .needsYou); equal(h.one().needs, Need(kind: .permission, text: "asks for permission"))
        }
        h.chat("a", s, status: "waiting"); equal(h.one().needs?.kind, .other)
    }),
    ("needs you: what the hook asks, word for word", {
        let h = Home(), hub = Hub(home: h.path)
        var s = young(); s.user("Go", after: 0.01); s.call("t1", "Bash", ["command": "ls"]); s.call("t2", "Write", ["file_path": "/other"]); h.chat("a", s, status: "waiting", ["waitingFor": "permission prompt"])
        _ = hub.read(); _ = hub.hasChanged()
        let one = ask("Bash", ["command": "rm x", "description": "Tidy", "dangerouslyDisableSandbox": true, "timeout": 5000], 3000)
        hub.asked.insert(one); equal(hub.hasChanged(), true)
        let c = hub.read().chats[0], n = c.needs
        equal(c.state, .needsYou); equal(n?.kind, .permission); equal([n?.tool, n?.command, n?.folder, n?.request], ["Bash", "rm x", "/work/side", one.id.uuidString]); equal(n?.from, .hook); equal(n?.leavesSandbox, true)
        equal(n?.input, ["command": "rm x", "description": "Tidy", "dangerouslyDisableSandbox": "true", "timeout": "5000"]); equal(c.opens.now, true); equal(c.opens.at, one.at)
        // The interface took it out: nothing of it is left.
        hub.asked.remove(one); equal(hub.hasChanged(), true); equal(hub.read().chats[0].needs, Need(kind: .permission, text: "asks for permission"))
        // A tool of a server, with all that it gets. A second request waits behind the older one, also if it is the same.
        let second = ask("mcp__post__send", ["to": ["b", "a"], "text": "Hello \"you\"/", "more": ["n": 1.5, "x": NSNull()]], 1), first = ask("Write", ["file_path": "/x", "content": "a\nb"], 2), same = ask("mcp__post__send", ["to": "b"], 1), other = ask("Bash", ["command": "no"], 9, chat: "b")
        hub.asked = [second, first, same, other]
        equal(hub.read().chats[0].needs?.command, "/x"); equal(hub.read().chats[0].needs?.input?["content"], "a\nb"); equal(hub.read().chats[0].needs?.leavesSandbox, false)
        // Its chat is not there, or not shown.
        equal(hub.closed, [other])
        hub.asked.remove(first); hub.asked.remove(same)
        equal(hub.read().chats[0].needs?.tool, "mcp__post__send"); equal(hub.read().chats[0].needs?.command, nil); equal(hub.read().chats[0].needs?.input, ["to": #"["b","a"]"#, "text": "Hello \"you\"/", "more": #"{"n":1.5,"x":null}"#])
        // Claude's questions come the same way.
        hub.asked = [ask("AskUserQuestion", ["questions": [["question": "Which blue?", "options": [["label": "Sea"]]]]])]; equal(hub.read().chats[0].needs?.kind, .question); equal(hub.read().chats[0].needs?.questions.first?.options.first?.label, "Sea"); check(hub.read().chats[0].needs?.request != nil)
        for none in ["", "[]", "{}", #"{"session_id": "a"}"#, #"{"tool_name": "Bash", "session_id": 5}"#] { check(Asked(hook: Data(none.utf8)) == nil, none) }
    }),
    ("needs you: a hook that still waits is no open request once the chat goes on or has the result", {
        let h = Home(), hub = Hub(home: h.path), waits = ["waitingFor": "permission prompt"]
        // Over at one look alone it is not shown, but not closed either (the next test).
        func shown(line: Int = #line) -> String? { let c = (hub.read(), hub.read()).1.chats; check(c.count == 1, line: line); return c[0].needs?.request }
        // It ran before with the same words and has a result: that is not this one's.
        var s = Script(at: Date() - 4); s.user("Go", after: 0.01); s.call("t0", "Bash", ["command": "ls", "timeout": 5]); s.result("t0"); s.clock = Date() - 0.1; s.call("t1", "Bash", ["timeout": 5, "command": "ls"])
        let one = ask("Bash", ["command": "ls", "timeout": 5])
        // The hook can be faster than the chat's own file.
        h.chat("a", s, status: "busy"); hub.asked = [one]; for _ in 1...3 { equal(shown(), nil); equal(hub.closed, []) }
        h.chat("a", s, status: "waiting", waits); equal(shown(), one.id.uuidString); equal(hub.closed, [])
        // Yes in the chat, and the command runs. Later the chat waits for something else.
        h.chat("a", s, status: "busy"); equal(shown(), nil); equal(hub.closed, [one]); equal(hub.read().chats[0].state, .working)
        h.chat("a", s, status: "waiting", waits); equal(shown(), nil); equal(hub.closed, [one])
        hub.asked = []; _ = hub.read(); equal(hub.closed, [])
        // The chat goes on waiting after the yes, for one of its agents.
        let mine = ask("Bash", ["command": "make"], 3); s.call("t2", "Bash", ["command": "make"]); h.chat("a", s, status: "waiting", waits)
        hub.asked = [mine]; equal(shown(), mine.id.uuidString); equal(hub.closed, [])
        s.clock = Date(); s.result("t2"); h.chat("a", s, status: "waiting", waits); equal(shown(), nil); equal(hub.closed, [mine]); equal(hub.read().chats[0].needs, Need(kind: .permission, text: "asks for permission"))
        // The chat is killed: nobody ends its hook.
        let last = ask("Bash", ["command": "x"]); hub.asked = [last]; equal(shown(), last.id.uuidString); h.chat("a", s, ["pid": 999_999]); _ = hub.read(); equal(hub.read().chats, []); equal(hub.closed, [last])
    }),
    ("needs you: the request of an agent is none for the notch, so its hook is held up by nobody", {
        // Claude Code shows its own question only after the hook of an agent has ended (anthropics/claude-code #82150).
        for id in ["a1", "agent-a1", 5, ["x"]] as [Any] { check(ask("Bash", ["command": "ls"], 0, ["agent_id": id]) == nil, "\(id)") }
        for id in [NSNull(), ""] as [Any] { check(ask("Bash", ["command": "ls"], 0, ["agent_id": id]) != nil, "\(id)") }
    }),
    ("needs you: a background chat says what it wants, and its hook goes at once", {
        // Claude Code throws an answer to it away (#88698), so there is nothing to answer here.
        let h = Home(), hub = Hub(home: h.path), more: [String: Any] = ["kind": "bg", "jobId": "j", "waitingFor": "permission prompt"]
        var s = young(); s.user("Go", after: 0.01); s.call("t1", "Bash", ["command": "ls"]); h.chat("a", s, status: "busy", more)
        for one in [ask("Bash", ["command": "ls"]), ask("AskUserQuestion", ["questions": [["question": "Which blue?", "options": [["label": "Sea"]]]]])] {
            // The hook can be faster than the chat's own file. Nobody has to hold it any longer than one look.
            h.chat("a", s, status: "busy", more); hub.asked = [one]; _ = hub.read(); equal(hub.closed, [one]); hub.asked = []
            h.chat("a", s, status: "waiting", more)
            for _ in 1...3 { let n = hub.read().chats[0].needs; equal(n?.command ?? n?.questions.first?.text, one.need.command ?? "Which blue?"); equal(n?.request, nil); equal(hub.closed, []) }
            h.chat("a", s, status: "busy", more); equal(hub.read().chats[0].needs, nil); h.chat("a", s, status: "waiting", more); equal(hub.read().chats[0].needs, Need(kind: .permission, text: "asks for permission"))
        }
        // One that is never seen to wait is forgotten.
        hub.asked = [ask("Bash", ["command": "ls"], 60)]; h.chat("a", s, status: "busy", more); _ = hub.read(); hub.asked = []; h.chat("a", s, status: "waiting", more); equal(hub.read().chats[0].needs?.command, nil)
    }),
    ("needs you: one look without its chat closes no request, nor does the same call of another", {
        let h = Home(), hub = Hub(home: h.path), waits = ["waitingFor": "permission prompt"]
        // The earlier chats are found in the background, and on a busy Mac that would be news in the middle of this.
        hub.waitsForEarlier = true
        func shown() -> String? { hub.read().chats.first?.needs?.request }
        var s = young(); s.user("Go", after: 0.01); s.call("t1", "Bash", ["command": "ls"]); h.chat("a", s, status: "waiting", waits)
        let one = ask("Bash", ["command": "ls"]); hub.asked = [one]; equal(shown(), one.id.uuidString); _ = hub.hasChanged()
        // Its file is replaced at that moment.
        let session = ".claude/sessions/" + h.files(".claude/sessions")[0], text = h.read(session)!
        for _ in 1...3 { unlink(h.path + "/" + session); equal(shown(), nil); equal(hub.closed, []); h.write(session, text); equal(shown(), one.id.uuidString); equal(hub.closed, []) }
        // What was found over once is worth a second look, though no file changes.
        _ = hub.hasChanged(); unlink(h.path + "/" + session); _ = hub.read(); _ = hub.hasChanged(); equal(hub.hasChanged(), true); _ = hub.read(); equal(hub.closed, [one]); equal(hub.hasChanged(), false)
        // It ran before, and this time its hook is faster than the chat's file. Another tool with the same words is another call.
        s.clock = Date() - 3; s.call("o1", "Bash", ["command": "sort"]); s.clock = Date() - 2.5; s.result("o1"); s.clock = Date() - 1; s.call("o2", "Zsh", ["command": "sort"]); s.clock = Date(); s.result("o2")
        let sort = ask("Bash", ["command": "sort"], 0.5); hub.asked = [sort]; h.chat("a", s, status: "waiting", waits); for _ in 1...3 { equal(shown(), sort.id.uuidString) }
        // Two such calls run and one of them asks: the result of the other is not its answer.
        let make = ask("Bash", ["command": "make"], 2); hub.asked = [make]
        s.call("t2", "Bash", ["command": "make"]); s.call("t3", "Bash", ["command": "make"]); h.chat("a", s, status: "waiting", waits); equal(shown(), make.id.uuidString)
        s.clock = Date(); s.result("t2"); h.chat("a", s, status: "waiting", waits); for _ in 1...3 { equal(shown(), make.id.uuidString) }
        // The other asks as well: the older one had its answer.
        let too = ask("Bash", ["command": "make"], 1); hub.asked.insert(too); for _ in 1...2 { equal(shown(), too.id.uuidString) }; equal(hub.closed, [make])
        hub.asked = [too]; s.result("t3"); h.chat("a", s, status: "waiting", waits); for _ in 1...2 { equal(shown(), nil) }; equal(hub.closed, [too])
    }),
    ("large: an answered request is found over behind a result of many megabytes", {
        let h = Home(), hub = Hub(home: h.path)
        var s = Script(at: Date() - 3); s.user("Go", after: 0.01); s.call("t1", "Bash", ["command": "cat big"]); s.call("t2", "Bash", ["command": "rm x"])
        let one = ask("Bash", ["command": "cat big"], 2), two = ask("Bash", ["command": "rm x"], 0.5); hub.asked = [one, two]
        h.chat("a", s, status: "waiting", ["waitingFor": "permission prompt"]); equal(hub.read().chats[0].needs?.request, one.id.uuidString)
        s.clock = Date() - 1; s.result("t1", String(repeating: "z", count: 18_000_000)); h.chat("a", s, status: "waiting", ["waitingFor": "permission prompt"])
        for _ in 1...2 { equal(hub.read().chats[0].needs?.request, two.id.uuidString) }; equal(hub.closed, [one])
        // The call stands before the big result, its own result after it, with others between.
        s.clock = Date() - 3; s.call("t3", "Read", ["file_path": "/a"]); s.clock = Date() - 3; s.result("t3")
        s.clock = Date(); s.result("t2"); h.chat("a", s, status: "waiting", ["waitingFor": "permission prompt"]); _ = hub.read(); _ = hub.read(); equal(hub.closed, [one, two])
        // One such call waits before much text, the other is done after it.
        let k = Home(), other = Hub(home: k.path), it = ask("Bash", ["command": "make"], 2); other.asked = [it]
        var u = Script(at: Date() - 5); u.user("Go", after: 0.01); u.call("t1", "Bash", ["command": "make"]); u.padding(5_000_000); u.clock = Date() - 2; u.call("t2", "Bash", ["command": "make"]); u.result("t2")
        k.chat("a", u, status: "waiting", ["waitingFor": "permission prompt"]); for _ in 1...3 { equal(other.read().chats[0].needs?.request, it.id.uuidString) }
    }),
    ("chats: the whole last message as plain text, and a link for a chat of the Terminal, if wanted", {
        let h = Home(), id = "0b1c2d3e-0000-4000-8000-000000000001"
        var s = Script(); s.user("Go"); s.say("# Doors\n\n**Two** coats, see [this](https://example.org).\n" + String(repeating: "long ", count: 10_000) + "end", end: true); s.end(); h.chat(id, s)
        let hub = Hub(home: h.path); equal(hub.lastMessage(of: id), nil); equal(hub.read().chats[0].lastMessage?.cut, true)
        let whole = hub.lastMessage(of: id) ?? ""; check(whole.hasPrefix("Doors\n\nTwo coats, see this.\nlong ") && whole.hasSuffix(" end"), "\(whole.prefix(40))"); equal(hub.lastMessage(of: "b"), nil)
        // Nobody tried this link yet, so it is off.
        equal(h.one().openURL, nil)
        h.write(".config/autopilot-app/config.json", #"{"resumeLinks": true}"#); equal(h.one().openURL, "claude://resume?session=" + id)
        h.chat(id, s, ["kind": "bg", "jobId": "j"]); equal(h.one().openURL, nil); h.chat(id, s, ["entrypoint": "claude-desktop", "hostSessionId": "local_1"]); equal(h.one().openURL, "claude://claude.ai/epitaxy/local_1")
        h.write(".config/autopilot-app/config.json", #"{"resumeLinks": "yes"}"#); check(Hub(home: h.path).read().problems.contains { $0.text.contains("resumeLinks") })
        for odd in ["", "x", id + "&a=b", "../" + id] { equal(Links.resume(odd), nil) }
    }),
    ("chats: also one in the background or of the Terminal has an address, by the id that claude.ai has for it, and nobody prints that", {
        let h = Home(); var s = Script(); s.user("Go"); s.say("Done.", end: true); s.end(); let id = "session_01Invented", job: [String: Any] = ["kind": "bg", "jobId": "j"]
        for more in [[:], job] { h.chat("a", s, more.merging(["bridgeSessionId": id]) { $1 }); equal([h.one().openURL, h.one().otherURL], ["claude://code/" + id, nil]) }
        for odd in ["", "session_1", "session_01Invented/../x"] { h.chat("a", s, job.merging(["bridgeSessionId": odd]) { $1 }); equal(h.one().openURL, nil) }
        // The app's own id comes first.
        h.chat("a", s, ["entrypoint": "claude-desktop", "hostSessionId": "local_1", "bridgeSessionId": id]); equal([h.one().openURL, h.one().otherURL], Links.chat(hostSessionId: "local_1").map { $0 })
        h.chat("a", s, job.merging(["bridgeSessionId": id]) { $1 }); let state = Hub(home: h.path).read(), text = String(decoding: state.json(addresses: true), as: UTF8.self)
        check(!text.contains("Invented") && text.contains("claude://code/session_…") && state.chats[0].openURL?.hasSuffix(id) == true)
    }),
    ("plain text: signs around words go, signs of code stay", {
        for (md, want) in [
            // Code is code.
            ("Run `rm -rf build/**/tmp` and edit `__init__.py`.", "Run rm -rf build/**/tmp and edit __init__.py."), ("`**a**` is **`b`** and *`c*d`*", "**a** is b and c*d"), ("``a`b`` and `[x](y)`", "a`b and [x](y)"),
            ("See [`main`](https://example.org/a_(b)) or [the `x*` file](y)", "See [main](https://example.org/a_(b)) or the x* file"), ("one ` alone", "one ` alone"),
            // Without the ticks, too.
            ("In build/**/tmp and src/**/*.swift", "In build/**/tmp and src/**/*.swift"), ("__init__ and __main__ of my__own__thing", "__init__ and __main__ of my__own__thing"), ("2**3 and 4**5", "2**3 and 4**5"), ("*.o and *.a, a * b * c, f(*x, *y)", "*.o and *.a, a * b * c, f(*x, *y)"), ("a_b __x", "a_b __x"),
            ("2**a and b**", "2**a and b**"), ("f(**a, b**2)", "f(**a, b**2)"), ("x ** y** z", "x ** y** z"), ("*.o,*.a", "*.o,*.a"), ("f(*x, *, y)", "f(*x, *, y)"),
            // Words.
            ("**Two** coats, __two words__, *one* and ***both***.", "Two coats, two words, one and both."), ("**Note:** a *b* c", "Note: a b c"), ("(**a *b* c**)", "(a b c)"), ("- **/tmp/x** is new", "- /tmp/x is new"), ("**a", "**a"),
            ("## Doors ##", "Doors ##"), ("> > # Quote", "Quote"), ("#5 is done", "#5 is done"), ("#", ""), ("```\n#if **x**\n```\n#hold", "#if **x**\n#hold"),
        ] { equal(Hub.plain(md), want) }
        // Text without an end of what it begins, in megabytes.
        for part in ["**a ", "*a ", "`a ``b ", "`", "``a", "__a b", "> ", "#", "# ", "[a](", "*", "a**b ", "``a`b"] {
            let t = Date(); _ = Hub.plain(String(repeating: part, count: 3_000_000 / part.count)); let took = Date().timeIntervalSince(t); check(took < 8, "\(part): \(took) s")
        }
    }),
    ("needs you: a question with its answers, a plan, a background chat that waits", {
        let h = Home()
        var s = young()
        s.user("Go", after: 0.01)
        var q = s
        q.call("t1", "AskUserQuestion", ["questions": [["question": "Which blue?", "header": "Colour", "multiSelect": false, "options": [["label": "Sea", "description": "dark"], ["label": "Sky"]]], ["question": "Two coats?", "options": []]]])
        h.chat("a", q, status: "busy")
        let n = h.one().needs!
        equal(h.one().state, .needsYou); equal(n.kind, .question); equal(n.text, "Which blue?"); equal(n.questions.count, 2)
        equal(n.questions[0].options.map(\.label), ["Sea", "Sky"]); equal(n.questions[0].options.map(\.description), ["dark", nil])
        q.result("t1", ["answers": ["Which blue?": "Sea"]]); h.chat("a", q, status: "busy")
        equal(h.one().state, .working)
        s.call("t2", "ExitPlanMode", ["plan": "First sand, then paint."]); h.chat("a", s, status: "waiting", ["waitingFor": "dialog open"])
        equal(h.one().needs?.kind, .plan); equal(h.one().needs?.text, "First sand, then paint.")
        var b = young()
        b.user("Go", after: 0.01); b.say("Sea or sky?", end: true); b.end(); h.chat("a", b, ["kind": "bg", "jobId": "j"])
        h.job("j", ["state": "blocked", "needs": "pick a blue", "detail": "waits"])
        equal(h.one().state, .needsYou); equal(h.one().needs?.text, "pick a blue");
        h.job("j", ["state": "failed", "detail": "no brush"]); equal(h.one().needs?.kind, .error)
        h.job("j", ["state": "done"]); equal(h.one().state, .done)
    }),
    ("reading: no link in the transcripts leads out of the home folder", {
        let outside = Home()
        var s = Script(at: Date() - 9); s.user("Go"); s.say("result: a secret", end: true); s.end(); outside.write("real.jsonl", s.text); outside.write("folder/a.jsonl", s.text)
        for kind in ["file", "folder", "none"] {
            let h = Home(), projects = h.path + "/.claude/projects"
            h.chat("a", nil); h.write(".claude/projects/-work-shop/x.txt", "")
            switch kind {
            case "file": try FileManager.default.createSymbolicLink(atPath: projects + "/-work-shop/a.jsonl", withDestinationPath: outside.path + "/real.jsonl")
            case "folder": try FileManager.default.createSymbolicLink(atPath: projects + "/-other", withDestinationPath: outside.path + "/folder")
            // Inside, a link is as good as the file.
            default: h.write("elsewhere.jsonl", s.text); try FileManager.default.createSymbolicLink(atPath: projects + "/-work-shop/a.jsonl", withDestinationPath: h.path + "/elsewhere.jsonl")
            }
            equal(h.one().lastMessage?.text, kind == "none" ? "result: a secret" : nil)
            equal(Hub(home: h.path).read(now: Date() - 1).today.chats.map(\.text), kind == "none" ? ["a secret"] : [])
        }
    }),
    ("reading: a pipe or a folder where a file belongs holds nothing up", {
        for isPipe in [true, false] {
            let h = Home(); h.chat("b", Script(), ["kind": "bg", "jobId": "j"]); h.write(".claude/tasks/b/2.json", "{}")
            for name in ["sessions/5.json", "projects/-work-shop/b.jsonl", "projects/-work-shop/c.jsonl", "jobs/j/state.json", "jobs/j/timeline.jsonl", "tasks/b/1.json", "autopilot/queue.md", "autopilot/queue.md.lock", "autopilot/queue-journal.jsonl", "autopilot/state.json", "state/usage/reset.json", "status/status.json", "../.config/autopilot-app/config.json"] {
                let path = h.path + "/.claude/" + name
                try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true); unlink(path)
                if isPipe { equal(mkfifo(path, 0o600), 0) } else { try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true) }
            }
            let t = Date(); equal(run(["--json", "--home", h.path]).0, 0); check(Date().timeIntervalSince(t) < 2, "\(Date().timeIntervalSince(t)) s"); equal(h.one().lastMessage, nil)
        }
    }),
    ("large: only the end of a transcript is read", {
        let h = Home()
        var s = Script(at: Date() - 90_000)
        s.record(["type": "custom-title", "customTitle": "From the start of the file"]); s.user("The first words"); s.padding(120_000_000)
        s.clock = Date() - 0.9
        s.user("Go", after: 0.01); s.start(agent: "a0123456789abcdef"); s.say("It works.", end: true); s.end(agents: 1, milliseconds: 7000)
        h.chat("a", s, ["name": NSNull()])
        let t = Date(), c = h.one(), took = Date().timeIntervalSince(t)
        equal(c.name, nil)
        equal(c.lastMessage?.text, "It works."); equal(c.userMessage?.text, "Go"); equal(c.running.agents, 1); equal(c.turn.seconds, 7)
        check(took < 1, "it took \(took) s")
    }),
    ("large: a big picture ends its call, a big text with a shell starts one", {
        let h = Home()
        var s = young()
        s.user("Go", after: 0.01); s.call("t1", "Read", ["file_path": "/a.png"]); s.result("t1", ["type": "image", "file": String(repeating: "A", count: 900_000)])
        h.chat("a", s, status: "busy")
        equal(h.one().step, nil)
        s.call("t2", "Bash", ["command": "serve"]); s.result("t2", ["stdout": String(repeating: "say \"tool_use_id\" ", count: 9000), "backgroundTaskId": "b1"]); h.chat("a", s, status: "busy")
        equal(h.one().running.shells, 1)
    }),
    ("following: growing piece by piece gives the same as reading at once", {
        var s = young()
        s.user("Go ä€😀", after: 0.01); s.start(agent: "a0123456789abcdef"); s.start(shell: "b1"); s.say("Ein Ding. Zwei Dinge. Drei 😀.", id: "m"); s.end(agents: 1)
        s.note("a0123456789abcdef"); s.note("a0123456789abcdef", as: "user"); s.call("t5", "Read", ["file_path": "/ü"]); s.result("t5"); s.say("Fertig.", end: true); s.end()
        let all = Data(s.text.utf8), h = Home(), path = ".claude/projects/-work-shop/a.jsonl"
        h.chat("a", s); h.write(path, Data())
        let hub = Hub(home: h.path)
        var random = SystemRandomNumberGenerator(), at = 0
        while at < all.count {
            at = min(all.count, at + Int.random(in: 1...700, using: &random))
            let f = FileHandle(forWritingAtPath: h.path + "/" + path)!
            f.seekToEndOfFile(); f.write(all[f.offsetInFile..<UInt64(at)]); f.closeFile()
            _ = hub.read()
        }
        let now = Date()
        equal(hub.read(now: now).chats, Hub(home: h.path).read(now: now).chats)
        // Written anew and shorter: read from the start again.
        var t = Script(); t.user("New"); t.say("Other.", end: true); h.chat("a", t)
        equal(hub.read().chats[0].lastMessage?.text, "Other.")
    }),
]

extension Home {
    func running(_ agents: Int, _ workflows: Int, _ shells: Int) -> Running {
        var r = one().running
        (r.agents, r.workflows, r.shells, r.monitors) = (agents, workflows, shells, 0)
        return r
    }
}

extension Step {
    static func of(_ text: String, _ source: Source, tool: String? = nil) -> Step { Step(text: text, source: source, tool: tool) }
}
