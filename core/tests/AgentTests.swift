import Foundation
import HubCore

/// Agents, runs and commands as Claude Code leaves them on the disk, with invented words.
private let start = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 1).rounded(.down))
private let base = ".claude/projects/-work-shop/a", inside = base + "/subagents/"

private extension Script {
    /// The three copies in which a call can stand in the log.
    mutating func copies(_ id: String, _ name: String, _ input: [String: Any]) {
        call(id, name, input)
        let line = text.split(separator: "\n").last!
        var j = try! JSONSerialization.jsonObject(with: Data(line.utf8)) as! [String: Any]
        j["timestamp"] = nil
        let copy = String(decoding: try! JSONSerialization.data(withJSONObject: j, options: .sortedKeys), as: UTF8.self) + "\n"
        text += copy + copy
    }
    mutating func fails(_ id: String) {
        record(["type": "user", "message": ["role": "user", "content": [["type": "tool_result", "tool_use_id": id, "content": "no", "is_error": true]]], "toolUseResult": "Error: no"])
    }
    /// Several calls in one answer: one record for each, with the same message id.
    mutating func together(_ ids: [String]) {
        messages += 1
        for id in ids {
            record(["type": "assistant", "message": ["id": "m\(messages)", "role": "assistant", "model": "claude", "stop_reason": "tool_use",
                                                     "content": [["type": "tool_use", "id": id, "name": "Read", "input": ["file_path": "/work/\(id).txt"]]]]], after: 0)
        }
    }
    mutating func answer(tokens: Int, model: String = "claude", version: String? = nil) {
        messages += 1
        record((version.map { ["version": $0] } ?? [:]).merging(["type": "assistant", "message": ["id": "m\(messages)", "role": "assistant", "model": model, "stop_reason": "tool_use", "content": [["type": "thinking", "thinking": "x"]],
                                                 "usage": ["input_tokens": 2, "cache_read_input_tokens": tokens - 12, "cache_creation_input_tokens": 10, "output_tokens": 999]]]) { $1 })
    }
    /// The chat gets summarized, `after` so many seconds of silence.
    mutating func packed(at tokens: Any?, trigger: String = "auto", after: Double = 1) {
        record(["type": "system", "subtype": "compact_boundary", "compactMetadata": ["trigger": trigger, "postTokens": 50_000].merging(tokens.map { ["preTokens": $0] } ?? [:]) { $1 }], after: after)
    }
    /// An answer, a summary at `size`, and the first answer after it.
    mutating func full(_ size: Int, model: String = "stone-1", then: Int = 90_000) {
        answer(tokens: size - 500, model: model); packed(at: size); answer(tokens: then, model: model)
    }
}

private extension Home {
    func agent(_ id: String, _ s: Script, _ meta: [String: Any] = [:], run: String? = nil) {
        let folder = inside + (run.map { "workflows/\($0)/" } ?? "")
        write(folder + "agent-\(id).jsonl", s.text)
        write(folder + "agent-\(id).meta.json", json: ["agentType": "general-purpose", "description": "Paint " + id, "spawnDepth": 1].merging(meta) { $1 })
    }
    func journal(_ run: String, _ records: [[String: Any]], half: String = "") {
        write(inside + "workflows/\(run)/journal.jsonl", records.map { String(decoding: try! JSONSerialization.data(withJSONObject: $0, options: .sortedKeys), as: UTF8.self) + "\n" }.joined() + half)
    }
    func script(_ run: String) {
        write(base + "/workflows/scripts/paint-all-\(run).js", "export const meta = { name: 'paint-all', phases: [\n{ title: 'Sand', detail: 'title: none' }, { title: \"Paint\" },\n{title: `Dry`}] }\nphase('Sand')")
    }
}
private func began(_ id: String, _ phase: String, _ label: String? = nil) -> [String: Any] { ["type": "started", "key": "v2:" + id, "agentId": id, "phase": phase, "label": label ?? "do:" + id] }
private func over(_ id: String) -> [String: Any] { ["type": "result", "key": "v2:" + id, "agentId": id, "result": "private words"] }

private func opened(_ h: Home) -> Hub { let hub = Hub(home: h.path); hub.isOpen = true; return hub }
private func work(_ h: Home, line: Int = #line) -> Work {
    let w = opened(h).read().chats.first?.work
    check(w != nil, "no work", line: line)
    return w!
}
private func stepsOf(_ h: Home, _ id: String, chat: String = "a") -> [WorkStep]? { let hub = opened(h); _ = hub.read(); return hub.steps(chat: chat, of: id) }
private func young(_ before: Double = 0) -> Script { Script(at: start - before) }
private func at(_ s: Double) -> Date { start + s }

let agentTests: [Test] = [
    ("agents: shut, only their number is told", {
        let h = Home()
        var s = young(); s.user("Go"); s.start(agent: "a1"); s.start(agent: "a2")
        h.chat("a", s, status: "busy")
        var one = young(); one.user("Paint"); one.call("t1", "Read", ["file_path": "/work/door.txt"])
        h.agent("a1", one); h.agent("a2", one, ["finished": true])
        h.agent("b1", one, run: "wf_1"); h.agent("b2", one, run: "wf_1"); h.journal("wf_1", [began("b1", "Sand"), began("b2", "Sand"), over("b2")])
        let c = Hub(home: h.path).read().chats[0]
        equal(c.work, nil); equal(c.agentsAtWork, 2)
        let open = opened(h).read().chats[0]
        equal(open.agentsAtWork, 2); equal(open.work?.things.filter { $0.kind == .agent && $0.ended == nil }.map(\.id).sorted(), ["a1", "b1"])
        // A chat that never started one has none; without a log nothing is known.
        let k = Home(); k.chat("a", young()); equal(Hub(home: k.path).read().chats[0].agentsAtWork, 0)
        let n = Home(); n.chat("a", nil); equal(Hub(home: n.path).read().chats[0].agentsAtWork, nil); equal(opened(n).read().chats[0].work, nil)
    }),
    ("agents: name, parent, start, present step and its age", {
        let h = Home()
        var s = young(); s.user("Go"); s.start(agent: "a1"); h.chat("a", s, status: "busy")
        var one = young(); one.user("Paint", after: 2); one.call("t1", "Bash", ["command": "secret", "description": "Mix the blue"]); one.result("t1")
        one.call("t2", "Read", ["file_path": "/work/door.txt"])
        h.agent("a1", one)
        h.agent("a2", one, ["parentAgentId": "a1", "spawnDepth": 2, "description": NSNull()]); h.agent("a3", one, ["spawnDepth": 3])
        let t = work(h).things
        equal(t.map(\.id), ["a1", "a2", "a3"]); equal(t.map(\.kind), [.agent, .agent, .agent])
        equal(t.map(\.name), ["Paint a1", nil, "Paint a3"])
        // Started by the chat, by an agent, by nobody knows whom.
        equal(t.map(\.parent), ["a", "a1", nil])
        equal(t[0].startedAt, at(2)); equal(t[0].ended, nil)
        equal(t[0].step?.text, "Reading door.txt"); equal(t[0].step?.since, at(5))
        // Between two calls: what it said last.
        one.result("t2"); one.say("Now the second **coat**."); h.agent("a1", one)
        equal(work(h).things[0].step?.text, "Now the second coat."); equal(work(h).things[0].step?.since, at(6))
    }),
    ("agents: a call stands three times in the log and counts once", {
        let h = Home(); h.chat("a", young(), status: "busy")
        var one = young(); one.user("Paint"); one.copies("t1", "Bash", ["description": "Mix"]); one.fails("t1"); one.copies("t2", "Edit", ["file_path": "/work/x.txt"]); one.result("t2")
        one.call("t3", "Agent", ["description": "Ask"])
        h.agent("a1", one)
        let steps = stepsOf(h, "a1")
        equal(steps?.map(\.text), ["Mix", "Editing x.txt", "Ask"]); equal(steps?.map(\.kind), [.run, .write, .start])
        equal(steps?.map(\.failed), [true, false, false]); equal(steps?.map(\.seconds), [1, 1, nil]); equal(steps?.first?.at, at(2))
        equal(stepsOf(h, "nobody"), nil); equal(stepsOf(h, "a1", chat: "b"), nil)
    }),
    ("agents: ended only on proof", {
        let h = Home()
        var one = young(); one.user("Paint"); one.say("All is painted.", end: true)
        var s = young(); s.user("Go")
        for id in ["a1", "a2", "a3", "a4", "a5"] { h.agent(id, one); s.start(agent: id) }
        h.agent("a2", one, ["finished": true]); h.agent("a3", one, ["stoppedByUser": true])
        s.clock = at(20); s.note("a4", "killed")
        // It waits for its own work, which is no end; after a report handed over it is one.
        let wait = "<task-notification>\n<task-id>a5</task-id>\n<status>completed</status>\n<summary>Agent is waiting on its own background work</summary>\n</task-notification>"
        s.record(["type": "queue-operation", "operation": "enqueue", "content": wait])
        h.chat("a", s, status: "busy")
        var t = work(h).things
        equal(t.map { $0.ended?.how }, [nil, .finished, .stopped, .stopped, nil]); equal(t.map { $0.ended?.proof }, [nil, .mark, .mark, .note, nil])
        equal(t[1].ended?.at, at(2)); equal(t[3].ended?.at, at(21)); equal(t[1].step, nil)
        s.record(["type": "queue-operation", "operation": "enqueue", "content": wait.replacingOccurrences(of: "</summary>", with: "</summary><result>Its report was delivered to you</result>")])
        h.chat("a", s, status: "busy")
        t = work(h).things
        equal(t[4].ended?.how, .finished)
    }),
    ("agents: one the chat waited for, or that a skill started, ends with its result", {
        let h = Home()
        var one = young(); one.user("Paint"); one.say("Done.", end: true)
        var s = young(); s.user("Go"); s.clock = at(20)
        for (id, r) in [("a1", ["status": "completed"]), ("a2", ["status": "forked", "success": true]), ("a3", ["status": "forked", "success": false]), ("a4", ["status": "dreaming"])] as [(String, [String: Any])] {
            h.agent(id, one); s.call("t" + id, "Agent", [:]); s.result("t" + id, r.merging(["agentId": id]) { $1 })
        }
        h.chat("a", s, status: "busy")
        equal(work(h).things.map { $0.ended?.how }, [.finished, .finished, .failed, nil]); equal(work(h).things[0].ended?.proof, .note)
    }),
    ("agents: one that is sent on works again, whatever old notes say", {
        let h = Home()
        var one = young(); one.user("Paint"); one.say("Done.", end: true)
        var s = young(); s.user("Go"); s.start(agent: "a1"); s.note("a1")
        h.agent("a1", one, ["finished": true]); h.chat("a", s, status: "busy")
        let hub = opened(h)
        equal(hub.read().chats[0].work?.things[0].ended?.how, .finished)
        s.call("m", "SendMessage", ["to": "a1"]); s.result("m", ["success": true, "resumedAgentId": "a1", "revivedAgentId": "a1"]); s.note("a1", as: "user")
        h.agent("a1", one); h.chat("a", s, status: "busy")
        equal(hub.read().chats[0].work?.things[0].ended, nil); equal(hub.read().chats[0].agentsAtWork, 1)
    }),
    ("agents: what an earlier process of the chat started is gone", {
        let h = Home(); h.chat("a", young(), status: "idle")
        // The chat's process is this program: what it left must be older than that, also on a slow Mac, where it runs for minutes before it comes here.
        let ago = max(398, Date().timeIntervalSince(myBirth) + 60).rounded(.up)
        var one = young(ago + 2); one.user("Paint"); one.call("t1", "Read", ["file_path": "/x"])
        h.agent("a1", one); h.age(inside + "agent-a1.jsonl", ago)
        let t = work(h).things
        equal(t.map { $0.ended?.how }, [.gone]); equal(t[0].ended?.proof, .restart); equal(t[0].ended?.at, at(-ago))
        equal(Hub(home: h.path).read().chats[0].agentsAtWork, 0)
    }),
    ("runs: the queue by phase, and only the journal ends an agent", {
        let h = Home()
        var s = young(); s.user("Go"); s.call("w", "Workflow", ["script": "x"])
        s.result("w", ["status": "async_launched", "taskId": "wtask", "runId": "wf_1", "workflowName": "paint-all"]); h.chat("a", s, status: "busy")
        // The first line of every agent carries the start of the whole run.
        var one = young(100); one.user("Paint"); one.clock = at(5); one.record(["type": "attachment", "attachment": ["type": "environment"]]); one.call("t1", "Bash", ["description": "Sand it"])
        for id in ["b1", "b2", "b3"] { h.agent(id, one, ["agentType": "workflow-subagent", "inWorkflowRun": true], run: "wf_1") }
        // b2 was tried twice; the last line is still being written.
        h.journal("wf_1", [["type": "launched"], began("b1", "Sand"), began("b2", "Sand"), began("b2", "Sand"), over("b2"), began("b3", "Paint", "paint:door")], half: #"{"type":"result","agentId":"b1""#)
        h.script("wf_1")
        let t = work(h).things, run = t.first { $0.kind == .run }, b = t.filter { $0.kind == .agent }
        equal(run?.name, "paint-all"); equal(run?.parent, "a"); equal(run?.startedAt, at(3)); equal(run?.ended, nil)
        equal(run?.queue?.map(\.name), ["Sand", "Paint", "Dry"]); equal(run?.queue?.map(\.done), [1, 0, 0]); equal(run?.queue?.map(\.running), [1, 1, 0])
        // Nothing on the disk tells how many still wait.
        equal(run?.queue?.map(\.waiting), [nil, nil, nil]); equal(run?.failed, 0)
        equal(b.map(\.id), ["b1", "b2", "b3"]); equal(b.map(\.name), ["do:b1", "do:b2", "paint:door"]); equal(b.map(\.phase), ["Sand", "Sand", "Paint"]); equal(b.map(\.parent), ["wf_1", "wf_1", "wf_1"])
        equal(b.map(\.startedAt), [at(6), at(6), at(6)]); equal(b.map { $0.ended?.proof }, [nil, .journal, nil])
    }),
    ("runs: over by their record, by a note, and not by an old record", {
        let h = Home()
        var s = young(); s.user("Go")
        for n in ["1", "2", "3"] { s.call("w" + n, "Workflow", [:]); s.result("w" + n, ["status": "async_launched", "taskId": "wt" + n, "runId": "wf_" + n]) }
        var one = young(); one.user("Paint"); one.say("x")
        for n in ["1", "2", "3"] { h.agent("b" + n, one, run: "wf_" + n); h.journal("wf_" + n, [began("b" + n, "Sand")]) }
        s.note("wt2", "failed"); h.chat("a", s, status: "busy")
        let begun = Int(start.timeIntervalSince1970 * 1000)
        for n in ["1", "3"] { h.write(base + "/workflows/wf_\(n).json", json: ["runId": "wf_" + n, "status": "killed", "startTime": begun, "durationMs": 9000, "workflowName": "old"]) }
        // This one was started again after its record.
        h.age(base + "/workflows/wf_3.json", 300)
        let t = work(h).things, runs = t.filter { $0.kind == .run }
        equal(runs.map { $0.ended?.how }, [.stopped, .failed, nil]); equal(runs.map { $0.ended?.proof }, [.record, .note, nil]); equal(runs[0].ended?.at, at(9))
        equal(t.filter { $0.kind == .agent }.map { $0.ended?.proof }, [.run, .run, nil]); equal(runs[0].queue?.first?.waiting, 0)
        equal(opened(h).read().chats[0].agentsAtWork, 1)
    }),
    ("failing: three finished steps in a row, and one that works ends it", {
        let h = Home(); h.chat("a", young(), status: "busy")
        var one = young(); one.user("Paint")
        func failing(_ s: Script, line: Int = #line) -> Int? { h.agent("a1", s); return work(h, line: line).things[0].failing }
        for n in 1...2 { one.call("t\(n)", "Read", ["file_path": "/x"]); one.fails("t\(n)") }
        equal(failing(one), nil)
        one.call("t3", "Read", ["file_path": "/x"]); equal(failing(one), nil)
        one.fails("t3"); equal(failing(one), 3)
        // A step that still runs changes nothing.
        one.call("t4", "Read", ["file_path": "/x"]); equal(failing(one), 3)
        one.fails("t4"); equal(failing(one), 4)
        var good = one; good.call("t5", "Read", ["file_path": "/x"]); good.result("t5"); equal(failing(good), nil)
        good.call("t6", "Read", ["file_path": "/x"]); good.fails("t6"); equal(failing(good), nil)
        // The single failures stay in the steps.
        equal(stepsOf(h, "a1")?.filter(\.failed).count, 5)
        // What ended fails no more.
        h.agent("a1", one, ["finished": true]); equal(work(h).things[0].failing, nil)
    }),
    ("back: an agent that came back by itself says what it brought, and only that one", {
        let h = Home(); h.chat("a", young(), status: "busy")
        var one = young(); one.user("Paint"); one.say("The door is dry again.")
        func brought() -> String? { work(h).things[0].brought }
        h.agent("a1", one); equal(brought(), nil)
        h.agent("a1", one, ["finished": true]); equal(brought(), "The door is dry again.")
        h.agent("a1", one, ["stoppedByUser": true]); equal(brought(), nil)
    }),
    ("failing: what one answer started is one step", {
        let h = Home(); h.chat("a", young(), status: "busy")
        let ten = (0..<10).map { "p\($0)" }
        func failing(_ s: Script) -> Int? { h.agent("a1", s); return work(h).things[0].failing }
        var one = young(); one.user("Paint"); one.together(ten); ten.forEach { one.fails($0) }
        equal(failing(one), nil)
        one.together(["q1", "q2"]); one.fails("q1"); one.fails("q2"); equal(failing(one), nil)
        // Not finished as long as one of them runs; one that works is enough.
        one.together(["r1", "r2"]); one.fails("r1"); equal(failing(one), nil)
        var good = one; good.result("r2"); equal(failing(good), nil)
        one.fails("r2"); equal(failing(one), 3)
    }),
    ("failing: the chat itself, while its turn goes on", {
        let h = Home()
        var s = young(); s.user("Go")
        for n in 1...3 { s.call("t\(n)", "Bash", ["description": "Try"]); s.fails("t\(n)") }
        h.chat("a", s, status: "busy"); equal(work(h).failing, 3)
        s.say("It does not work.", end: true); s.end(); h.chat("a", s, status: "idle"); equal(work(h).failing, nil)
    }),
    ("failing: a run only by agents that ended so or fail now", {
        let h = Home(); h.chat("a", young(), status: "busy")
        var fine = young(); fine.user("x"); fine.call("o", "Read", ["file_path": "/x"]); fine.fails("o"); fine.call("p", "Read", ["file_path": "/x"])
        var bad = young(); bad.user("x"); bad.say("x"); for n in 1...3 { bad.call("t\(n)", "Read", ["file_path": "/x"]); bad.fails("t\(n)") }
        h.agent("b1", fine, run: "wf_1"); h.agent("b2", fine, run: "wf_1"); h.agent("b3", fine, run: "wf_1")
        h.journal("wf_1", [began("b1", "Sand"), began("b2", "Sand"), over("b2"), began("b3", "Sand")])
        func failed() -> Int? { work(h).things.first { $0.kind == .run }?.failed }
        equal(failed(), 0)
        h.agent("b1", bad, run: "wf_1"); equal(failed(), 1)
        h.journal("wf_1", [began("b1", "Sand"), began("b2", "Sand"), over("b2"), began("b3", "Sand"), ["type": "failed", "agentId": "b3"]])
        equal(failed(), 2); equal(work(h).things.first { $0.id == "b3" }?.ended?.how, .failed)
        // Tried again and well: no failure is left.
        h.journal("wf_1", [began("b1", "Sand"), over("b1"), ["type": "failed", "agentId": "b3"], began("b3", "Sand"), over("b3")]); equal(failed(), 0)
    }),
    ("commands: name, who started them, and their end", {
        let h = Home()
        var s = young(); s.user("Go")
        for n in ["1", "2", "3"] { s.call("c" + n, "Bash", ["command": "serve", "description": "Serve \(n)"]); s.result("c" + n, ["stdout": "", "backgroundTaskId": "b" + n]) }
        s.note("b1", "failed"); s.call("k", "TaskStop", ["task_id": "b2"]); s.result("k", ["message": "ok", "task_id": "b2", "task_type": "local_bash", "command": "serve"])
        h.chat("a", s, status: "busy")
        var one = young(); one.user("x"); one.call("c4", "Bash", ["command": "watch it"]); one.result("c4", ["stdout": "", "backgroundTaskId": "b4"]); h.agent("a1", one)
        let c = work(h).things.filter { $0.kind == .command }
        equal(c.map(\.id).sorted(), ["b1", "b2", "b3", "b4"]); let by = Dictionary(uniqueKeysWithValues: c.map { ($0.id, $0) })
        equal(by["b1"]?.name, "Serve 1"); equal(by["b1"]?.startedAt, at(2)); equal(by["b1"]?.ended?.how, .failed); equal(by["b2"]?.ended?.how, .stopped)
        equal(by["b3"]?.ended, nil); equal(by["b3"]?.parent, "a"); equal(by["b4"]?.parent, "a1"); equal(by["b4"]?.name, "watch it")
    }),
    ("memory: tokens of the last answer, nil once it was packed together", {
        let h = Home()
        func context(_ s: Script) -> Int? { h.chat("a", s, status: "busy"); return work(h).context }
        var s = young(); s.user("Go"); equal(context(s), nil)
        s.answer(tokens: 191_000); s.answer(tokens: 12, model: "<synthetic>"); equal(context(s), 191_000)
        s.record(["type": "system", "subtype": "compact_boundary"]); equal(context(s), nil)
        s.answer(tokens: 40_000); equal(context(s), 40_000)
    }),
    ("full: a chat is summarized where it was the last time", {
        let h = Home()
        func whole(_ s: Script) -> Int? { h.chat("a", s, status: "busy"); return work(h).whole }
        var s = young(); s.user("Go"); s.answer(tokens: 90_000, model: "stone-1"); equal(whole(s), nil)
        s.full(500_000); equal(whole(s), 500_000); s.full(520_000); equal(whole(s), 520_000)
        // Between a summary and the next answer it is known as well.
        s.packed(at: 510_000); equal(whole(s), 510_000); s.answer(tokens: 60_000, model: "stone-1"); equal(whole(s), 510_000)
        // By hand it can be summarized at any size.
        s.packed(at: 480_000, trigger: "manual"); s.answer(tokens: 60_000, model: "stone-1"); equal(whole(s), 510_000)
        // With another model it is another size.
        s.answer(tokens: 60_000, model: "stone-2"); equal(whole(s), nil)
        var m = young(); m.user("Go"); m.answer(tokens: 90_000, model: "stone-1"); m.packed(at: 90_000, trigger: "manual"); m.answer(tokens: 60_000, model: "stone-1")
        let k = Home(); k.chat("a", m, status: "busy"); equal(work(k).whole, nil)
    }),
    ("full: broken numbers teach nothing", {
        for bad: Any? in [0, -5, "370000", nil, true, 1e30, [370_000], 370_000_000] {
            let h = Home(); var s = young(); s.user("Go"); s.answer(tokens: 90_000, model: "stone-1"); s.packed(at: bad)
            h.chat("a", s, status: "busy"); equal(work(h).whole, nil); s.answer(tokens: 60_000, model: "stone-1")
            h.chat("a", s, status: "busy"); equal(work(h).whole, nil); equal(work(h).context, 60_000)
        }
        let h = Home(); var s = young(); s.user("Go"); s.answer(tokens: 90_000, model: "stone-1")
        s.record(["type": "system", "subtype": "compact_boundary", "compactMetadata": "auto"]); s.record(["type": "system", "subtype": "compact_boundary", "compactMetadata": ["preTokens": 400_000]])
        s.answer(tokens: 60_000, model: "stone-1"); h.chat("a", s, status: "busy"); equal(work(h).whole, nil)
        // Nobody knows which model it was.
        let k = Home(); var t = young(); t.user("Go"); t.packed(at: 400_000); t.answer(tokens: 60_000, model: "stone-1"); k.chat("a", t, status: "busy"); equal(work(k).whole, nil)
    }),
    ("full: other chats and agents teach the size of their model", {
        let h = Home()
        var a = young(5000), b = young(4000), c = young(3000), d = young(3000); a.user("Go"); a.full(500_000); b.user("Go"); b.full(530_000)
        c.user("Go"); c.answer(tokens: 70_000, model: "stone-1"); d.user("Go"); d.answer(tokens: 70_000, model: "stone-2")
        for (id, s) in [("a", a), ("b", b), ("c", c), ("d", d)] { h.chat(id, s, status: "busy") }
        func whole() -> [String: Int] { Dictionary(uniqueKeysWithValues: opened(h).read().chats.compactMap { c in c.work?.whole.map { (c.id, $0) } }) }
        equal(whole(), ["a": 500_000, "b": 530_000, "c": 530_000])
        var one = young(100); one.user("Paint"); one.full(700_000, model: "stone-2"); h.agent("a1", one)
        equal(whole(), ["a": 500_000, "b": 530_000, "c": 530_000, "d": 700_000])
    }),
    ("full: what holds more than was learned is not over full", {
        let h = Home()
        func whole(_ s: Script) -> Int? { h.chat("a", s, status: "busy"); return work(h).whole }
        var s = young(); s.user("Go"); s.full(900_000); s.full(500_000); s.full(500_000)
        // The size is never the same to the token: a little more is full.
        s.answer(tokens: 520_000, model: "stone-1"); equal(whole(s), 520_000)
        s.answer(tokens: 600_000, model: "stone-1"); equal(whole(s), 600_000)
        s.answer(tokens: 601_000, model: "stone-1"); equal(whole(s), 900_000)
        s.answer(tokens: 1_200_000, model: "stone-1"); equal(whole(s), nil)
    }),
    ("full: what holds more than the newest size has the next one that is known, before the largest", {
        let h = Home(), f = "claude-fable-5-2", v = "2.1.340"
        var usual = young(9000), small = young(3000); usual.user("Go"); small.user("Go")
        for i in 1...6 { usual.answer(tokens: 360_000, model: f, version: v); usual.packed(at: 365_000 + i * 1000) }
        for i in 7...8 { small.answer(tokens: 160_000, model: f, version: v); small.packed(at: 160_000 + i * 1000) }
        h.chat("a", usual, status: "busy"); h.chat("b", small, status: "busy")
        func whole(_ tokens: Int, _ model: String = f) -> Int? {
            var c = young(); c.user("Go"); c.answer(tokens: tokens, model: model, version: v); h.chat("c", c, status: "busy")
            return opened(h).read().chats.first { $0.id == "c" }?.work?.whole
        }
        equal(whole(150_000), 168_000); equal(whole(230_000), 366_000); equal(whole(360_000), 366_000); equal(whole(410_000), 410_000); equal(whole(460_000), 967_000)
        // Only the small one was seen: the documentation still knows the usual one.
        let k = Home(); var one = young(3000); one.user("Go"); for _ in 0..<2 { one.answer(tokens: 160_000, model: f, version: v); one.packed(at: 167_000) }
        one.answer(tokens: 230_000, model: f, version: v); k.chat("a", one, status: "busy"); equal(work(k).whole, 367_000)
    }),
    ("full: a summary after a long rest, and one that stands alone far below, teach nothing", {
        let h = Home(), o = "claude-opus-5-6", v = "2.1.357"
        func whole(_ s: Script) -> Int? { h.chat("a", s, status: "busy"); return work(h).whole }
        var s = young(20_000); s.user("Go"); s.full(500_000)
        s.answer(tokens: 230_000, model: "stone-1"); s.packed(at: 231_000, after: 1800); s.answer(tokens: 60_000, model: "stone-1"); equal(whole(s), 500_000)
        s.answer(tokens: 460_000, model: "stone-1"); s.packed(at: 461_000, after: 1700); s.answer(tokens: 60_000, model: "stone-1"); equal(whole(s), 461_000)
        // Whatever the reason was: a second one there makes it true.
        s.full(240_000); equal(whole(s), 461_000); s.full(250_000); equal(whole(s), 250_000)
        // So does the documentation: another chat with the large size does not hide the small one.
        let k = Home(); var big = young(9000), small = young(3000); big.user("Go"); small.user("Go")
        for _ in 0..<10 { big.answer(tokens: 960_000, model: o, version: v); big.packed(at: 967_000) }
        small.answer(tokens: 360_000, model: o, version: v); small.packed(at: 370_000); small.answer(tokens: 90_000, model: o, version: v)
        k.chat("a", big, status: "busy"); k.chat("b", small, status: "busy")
        equal(opened(k).read().chats.first { $0.id == "b" }?.work?.whole, 370_000)
    }),
    ("full: before the first summary the documentation says it, for the models it names", {
        func whole(_ model: String, _ version: String?, _ tokens: Int = 90_000) -> Int? {
            let h = Home(); var s = young(); s.user("Go"); s.answer(tokens: tokens, model: model, version: version); h.chat("a", s, status: "busy"); return work(h).whole
        }
        for m in ["claude-opus-5-6", "claude-opus-4-7", "claude-opus-4-7-20260401", "claude-sonnet-5", "claude-sonnet-5-5", "claude-haiku-5-5", "claude-fable-5-2"] {
            equal(whole(m, "2.1.334"), 367_000); equal(whole(m, "2.2.0"), 367_000); equal(whole(m, "2.1.333"), 967_000); equal(whole(m, "2.0.400"), 967_000)
        }
        for m in ["claude-opus-4-6", "claude-opus-4-20250514", "claude-sonnet-4-5-20250929", "claude-haiku-5", "claude-3-5-sonnet-20241022", "claude", "gpt-5", "my-claude-opus-5-6"] { equal(whole(m, "2.1.357"), nil) }
        for v in [nil, "", "new", "2.1", "2.1.x"] { equal(whole("claude-opus-5-6", v), nil) }
        // Resumed with more than fits into the usual window, it has the large one until it is summarized.
        equal(whole("claude-opus-5-6", "2.1.357", 390_000), 390_000); equal(whole("claude-opus-5-6", "2.1.357", 410_000), 410_000); equal(whole("claude-opus-5-6", "2.1.357", 440_000), 440_000); equal(whole("claude-opus-5-6", "2.1.357", 450_000), 967_000); equal(whole("claude-opus-5-6", "2.1.357", 1_500_000), nil)
    }),
    ("full: kept over a restart for 14 days, and only as numbers", {
        let h = Home(), kept = ".local/state/autopilot-app/memory.json"
        func look(_ days: Double = 0) -> Int? { let hub = Hub(home: h.path, putsBack: true); hub.isOpen = true; return hub.read(now: Date() + days * 86400).chats.first?.work?.whole }
        var a = young(); a.user("Secret"); a.full(500_000); h.chat("a", a, status: "busy")
        equal(opened(h).read().chats.first?.work?.whole, 500_000); equal(h.read(kept), nil)
        equal(look(), 500_000)
        let j = h.read(kept)!; check(j.contains("stone-1") && j.contains("500000")); for word in ["ecret", "shop", h.path] { check(!j.contains(word), word) }
        equal((try FileManager.default.attributesOfItem(atPath: h.path + "/" + kept)[.posixPermissions]) as? Int, 0o600)
        // Its log is gone; another chat of the same model begins.
        var b = young(); b.user("Go"); b.answer(tokens: 60_000, model: "stone-1"); h.chat("a", b, status: "busy")
        equal(look(), 500_000); equal(look(13.9), 500_000); equal(h.read(kept), j)
        // Nothing new is not written again.
        func written() throws -> Int? { try FileManager.default.attributesOfItem(atPath: h.path + "/" + kept)[.systemFileNumber] as? Int }
        let before = try written(); equal(look(), 500_000); equal(try written(), before)
        equal(look(14.1), nil); check(h.read(kept)?.contains("stone-1") != true)
        // Broken, from the future, or by somebody else: no crash and no false size.
        for bad in ["", "{", "[]", #"{"stone-1":1}"#, #"{"stone-1":[{"size":1e300,"at":1}]}"#, j.replacingOccurrences(of: "500000", with: "-7"), j.replacingOccurrences(of: "500000", with: "0"), j.replacingOccurrences(of: "\"at\":", with: "\"at\":9")] { h.write(kept, bad); equal(look(), nil) }
        h.write(kept, j); equal(look(), 500_000)
        // The clock was set back: they wait until their time comes again, beside what is learned meanwhile.
        equal(look(-1), nil); equal(h.read(kept), j)
        equal(look(), 500_000)
        // Its own size counts for as long as its log is there.
        let k = Home(); var old = young(20 * 86400); old.user("Go"); old.full(500_000); k.chat("a", old, status: "busy"); equal(work(k).whole, 500_000)
        // The same summary in the log of a chat that goes on under another id is one, and only the last ten are kept.
        var m = young(1000); m.user("Go"); for i in 0..<14 { m.full(500_000 + i) }
        let l = Home(); l.chat("a", m, status: "busy"); l.chat("b", m, status: "busy"); _ = Hub(home: l.path, putsBack: true).read()
        let n = l.read(kept)!; equal(n.components(separatedBy: "\"size\"").count - 1, 10); check(n.contains("500013") && n.contains("500004") && !n.contains("500003"))
    }),
    ("rhythm: writing and waiting, joined where short, with room between rounds", {
        let h = Home()
        var s = Script(at: start - 200); s.user("Go", after: 0)
        s.clock += 9; s.call("t1", "Bash", ["description": "a"]); s.clock += 29; s.result("t1")          // writes 10, waits 30
        s.clock += 4; s.call("t2", "Read", ["file_path": "/x"]); s.result("t2"); s.clock += 3; s.say("Done.", end: true); s.end()  // 1 s of waiting is no stretch
        s.user("More", after: 50); s.clock += 4; s.say("On it."); h.chat("a", s, status: "busy")
        let w = work(h)
        equal(w.stretches.map(\.kind), [.writing, .waiting, .writing, .writing])
        equal(w.stretches.map(\.from), [at(-200), at(-190), at(-160), at(-100)]); equal(w.stretches.map(\.to), [at(-190), at(-160), at(-150), nil])
        equal(w.rounds.map(\.from), [at(-200), at(-100)]); equal(w.rounds.map(\.to), [at(-150), nil])
        // Only what the clock of the page shows; the rounds are all there.
        let hub = opened(h); hub.reach = 120
        equal(hub.read().chats[0].work?.stretches.count, 1); equal(hub.read().chats[0].work?.rounds.count, 2)
    }),
    ("commits: only those that really happened", {
        let h = Home()
        var s = young(); s.user("Go"); var n = 0
        func commit(_ command: String, _ out: String = "", fails: Bool = false) {
            n += 1; s.call("g\(n)", "Bash", ["command": command])
            if fails { s.fails("g\(n)") } else { s.result("g\(n)", ["stdout": out, "stderr": ""]) }
        }
        commit("git add -A && git -c user.name=x commit -qm 'Blue door'")
        commit("cd /work; git commit -q -m \"$(cat <<'EOF'\nGreen; door\n\nmore && more\nEOF\n)\" && git push -q")
        commit("git commit -m 'Red door'; ls", "[dev 1a2b3c4] Red door\n 1 file changed")
        commit("git commit -qm 'White door'; git log --oneline -1", "9f8e7d6 (HEAD -> dev) White door")
        commit("set -e\ngit commit -qm 'Grey door'\ngit status")
        let good = n
        // None of these prove one.
        commit("git commit -qm 'No'", fails: true); commit("git commit -qm 'Maybe'; git log --oneline -1", "9f8e7d6 White door")
        commit("echo 'git commit -m x'"); commit("git commit --dry-run"); commit("git commit -qm x || true"); commit("git commit -qm x | tail -1"); commit("git log --grep commit")
        commit("if test -f x; then git commit -qm x; fi"); commit("git init -q t && git commit -qm 'a trial'"); commit("git commit --amend --no-edit"); commit("a || git commit -qm x"); commit("git commit -qm x &")
        commit(""); commit("git"); commit("git commit -m 'open")
        h.chat("a", s, status: "busy")
        let c = work(h).commits
        equal(c.count, good); equal(c.map(\.text), ["Blue door", "Green; door", "Red door", "White door", "Grey door"]); equal(c.first?.at, at(3))
        var one = young(); one.user("x"); one.call("g", "Bash", ["command": "git commit -qF note.txt"]); one.result("g", ["stdout": ""]); h.agent("a1", one)
        equal(work(h).things[0].commits.map(\.text), [nil]); equal(work(h).commits.count, good)
    }),
    ("results: files and pages that were shown", {
        let h = Home()
        var s = young(); s.user("Go"); var n = 0
        func use(_ name: String, _ input: [String: Any], _ result: Any = ["ok": true], content: String = "ok", fails: Bool = false, after: Double = 100) {
            n += 1; s.clock += after; s.call("s\(n)", name, input)
            if fails { s.fails("s\(n)") } else { s.result("s\(n)", result, content: content) }
        }
        func sent(_ files: [String]) -> [String: Any] { ["attachments": files.map { ["path": $0, "size": 3] }, "caption": "c"] }
        let two = ["/work/a.png", "/work/b.png"], link = "https://claude.ai/code/artifact/0a-1b"
        use("SendUserFile", ["files": two, "caption": "The **door** in blue. And more."], sent(two))
        // The same once more within a minute is one, later it is another.
        use("SendUserFile", ["files": two, "caption": "Again"], sent(two), after: 5); use("SendUserFile", ["files": two, "caption": "Later"], sent(two))
        use("SendUserFile", ["files": ["/work/film.mp4"]], sent(["/work/film.mp4"]))
        use("mcp__claude-artifacts__publish_files", ["title": "All doors", "files": [["as": "index.html", "path": "/x"]]], [["type": "text", "text": "x"]], content: "Published: \(link)")
        use("Artifact", ["file_path": "/work/page.html", "title": "One door"], ["url": link], content: "{\"url\":\"\(link)\"}"); use("mcp__x__publish_version", ["content": "<p>", "title": "New"], "x", content: "live at \(link).")
        let good = 6
        // Their false friends.
        use("SendUserFile", ["files": two, "caption": "No"], fails: true); use("mcp__claude-artifacts__read_artifact", ["slug": "x"], "x", content: link); use("mcp__claude-artifacts__publish_files", ["title": "No"], "x", content: "conflict, nothing published")
        use("Artifact", ["action": "read", "url": link], "x", content: link); use("Bash", ["command": "echo SendUserFile"], ["stdout": link]); use("Read", ["file_path": "/work/a.png"])
        s.clock += 100; s.call("open", "SendUserFile", ["files": two])
        // In a made-up home the clock may run ahead: nothing here depends on now.
        h.chat("a", s, status: "busy")
        let r = work(h).results
        equal(r.count, good); equal(r.map(\.kind), [.files, .files, .files, .page, .page, .page])
        equal(r.map(\.name), ["The door in blue.", "Later", "film.mp4", "All doors", "One door", "New"]); equal(r[0].paths, two); equal(r[3].paths, []); equal(r.map(\.link), [nil, nil, nil, link, link, link]); equal(r[0].at, at(103))
    }),
    ("results: work that went in, by the command and its result", {
        let h = Home()
        var s = young(), n = 0; s.user("Go")
        func does(_ command: String, _ out: String = "", _ words: String? = "Send it", err: String = "", fails: Bool = false, branch: String = "lane/x", after: Double = 100) {
            n += 1; s.clock += after
            var input: [String: Any] = ["command": command]; input["description"] = words
            s.record(["type": "assistant", "gitBranch": branch, "message": ["id": "g\(n)", "stop_reason": "tool_use", "content": [["type": "tool_use", "id": "g\(n)", "name": "Bash", "input": input]]]])
            if fails { s.record(["type": "user", "message": ["content": [["type": "tool_result", "tool_use_id": "g\(n)", "content": out + err, "is_error": true]]], "toolUseResult": "Error: " + out + err]) }
            else { s.result("g\(n)", ["stdout": out, "stderr": err], content: out + err) }
        }
        let pr = "https://github.com/some/shop/pull/7"
        does("git push -q origin dev")
        does("cd /work && git commit -qm 'Blue door' && git push origin lane/x:main 2>&1", "", nil)
        does("git push; ls", "", err: "To github.com:some/shop.git\n   1a2b3c4..5d6e7f8  HEAD -> dev\n")
        does("git push -q", branch: "master")
        does("git switch dev && git merge --no-ff lane/x -m 'x'")
        does("git merge lane/x; ls", "Updating 1a2b3c4..5d6e7f8\nFast-forward\n", branch: "main")
        does("gh pr create --title T --body B", pr + "\n"); does("gh pr merge 7 --squash")
        // Merged and sent in one go, and sent once more: one thing.
        does("cd /work/shop && git checkout -q dev && git merge -q lane/y && git push -q origin dev"); does("cd /work/shop; git push origin dev", after: 5)
        does("cd /work/bell && git push -q origin dev", after: 5)
        h.chat("a", s, status: "busy")
        let r = work(h).results
        equal(r.map(\.kind), [.push, .push, .push, .push, .merge, .merge, .request, .accepted, .merge, .push])
        equal(r.map(\.branch), ["dev", "main", "dev", "master", "dev", "main", nil, nil, "dev", "dev"]); equal(r[0].name, "Send it"); equal(r[1].name, "Blue door"); equal(r[6].link, pr); equal(r[0].link, nil)
        // Even a quiet push says when it fails, so where its errors would be seen its silence proves it.
        s = young(); s.user("Go"); does("git commit -qm 'Red door'; git push -q origin dev 2>&1; git log --oneline -3", "1a2b3c4 Red door\n"); h.chat("a", s, status: "busy")
        equal(work(h).results.map(\.branch), ["dev"])
        // Their false friends: the same words, and nothing went in.
        s = young(); s.user("Go")
        does("git push origin lane/x"); does("git push -u origin HEAD"); does("git push --dry-run origin dev", err: "   1a2b3c4..5d6e7f8  dev -> dev\n"); does("git push -n origin dev"); does("git push origin --delete main"); does("git push origin :main"); does("git push --tags origin")
        does("git push origin dev", err: " ! [rejected]        dev -> dev (fetch first)\nerror: failed to push", fails: true); does("git push origin dev || true", err: " ! [rejected]        dev -> dev (fetch first)\n"); does("git push origin dev | tail -1", " ! [remote rejected] dev -> dev (hook)")
        does("git push origin dev", err: "Everything up-to-date\n"); does("git push origin \"$B\""); does("echo git push origin dev"); does("git log --grep 'git push origin dev'"); does("git push origin dev &"); does("git push origin main-old"); does("git push origin dev:lane/z")
        does("git merge lane/x"); does("cd /elsewhere && git merge lane/x", branch: "dev"); does("git -C /elsewhere merge lane/x", branch: "dev"); does("git merge --abort", branch: "dev"); does("git merge --no-commit lane/x", branch: "dev"); does("git merge --squash lane/x", branch: "dev")
        does("git merge lane/x", "Already up to date.\n", branch: "dev"); does("git merge lane/x", "CONFLICT (content): Merge conflict in a\n", fails: true, branch: "dev"); does("git merge-base dev main", branch: "dev"); does("git checkout -b dev-two && git merge lane/x")
        does("gh pr create --title T", "a pull request already exists: " + pr, fails: true); does("gh pr create --dry-run", pr); does("gh pr create --title T", "Warning: nothing"); does("gh pr view 7", pr); does("gh pr merge 7 --auto"); does("gh pr merge 7", fails: true); does("gh pr list")
        does("git push -q origin dev; ls", err: "fatal: unable to access\n"); does("git push -q origin dev; ls", err: "error: failed to push some refs\n"); does("git push -q origin dev 2>/dev/null; ls"); does("git push -q origin dev &>/tmp/x; ls")
        does("make | tail -1 && git push -q origin dev; ls"); does("test -f x || exit 0; git push -q origin dev; ls"); does("if test -f x\nthen\ngit push -q origin dev\nfi"); does("git push -q origin dev | cat; ls"); does("git merge -q lane/x; ls", "merge: lane/x - not something we can merge", branch: "dev")
        does("git init -q x && git push origin main"); does("git commit -qm 'only this'")
        h.chat("a", s, status: "busy")
        equal(work(h).results, []); equal(work(h).commits.count, 1)
        // What an agent sends stands with the agent.
        var one = young(); one.user("x"); one.call("g", "Bash", ["command": "git push origin dev", "description": "Out"]); one.result("g", ["stdout": ""]); h.agent("a1", one)
        equal(work(h).things[0].results.map(\.name), ["Out"]); equal(work(h).results, [])
    }),
    ("agents: a time in a log is the one the system reads", {
        for text in ["1970-01-01T00:00:00.000Z", "2000-02-29T23:59:59.500Z", "2100-02-28T12:00:00.000Z", "2100-03-01T00:00:00.000Z"] + (0..<400).map({ Script.iso(Date(timeIntervalSince1970: 1_700_000_000 + Double($0) * 1_000_003)) }) {
            let h = Home(); var s = Script(); s.user("x"); s.text = s.text.replacingOccurrences(of: Script.iso(s.clock), with: text); h.chat("a", s)
            let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            equal(h.one().userMessage?.at.map { ($0.timeIntervalSince1970 * 1000).rounded() }, f.date(from: text).map { ($0.timeIntervalSince1970 * 1000).rounded() })
        }
    }),
    ("agents: files that grow, end in half a line, shrink or go back in time", {
        let h = Home(); h.chat("a", young(), status: "busy")
        var one = young(); one.user("Paint"); one.call("t1", "Bash", ["description": "First"]); one.result("t1"); one.call("t2", "Bash", ["description": "Second"])
        let whole = one.text, hub = opened(h)
        func texts() -> [String]? { _ = hub.read(); return hub.steps(chat: "a", of: "a1")?.map(\.text) }
        var cut = one; cut.text = String(whole.dropLast(40)); h.agent("a1", cut); equal(texts(), ["First"])
        h.agent("a1", one); equal(texts(), ["First", "Second"])
        // Shorter, and longer again in the same file with other content.
        var other = young(); other.user("x"); other.call("t9", "Bash", ["description": "Other"]); h.agent("a1", other); equal(texts(), ["Other"])
        let file = FileHandle(forWritingAtPath: h.path + "/" + inside + "agent-a1.jsonl")!
        try! file.truncate(atOffset: 0); try! file.write(contentsOf: Data((String(repeating: " ", count: 7) + "\n" + whole).utf8)); try! file.close(); equal(texts(), ["First", "Second"])
        // It grows in place, by pieces that are no whole lines.
        let lines = Data(other.text.utf8), piece = lines.count / 7 + 1
        h.write(inside + "agent-a1.jsonl", ""); equal(texts(), [])
        for n in 0...6 {
            let file = FileHandle(forWritingAtPath: h.path + "/" + inside + "agent-a1.jsonl")!
            try! file.seekToEnd(); try! file.write(contentsOf: lines[(n * piece)..<min(lines.count, (n + 1) * piece)]); try! file.close()
            equal(texts(), n == 6 ? ["Other"] : [])
        }
        // The clock was put back in the middle of a step.
        var back = young(); back.user("x"); back.call("t1", "Bash", ["description": "First"]); back.clock = at(-60); back.result("t1"); back.call("t2", "Bash", ["description": "Second"]); h.agent("a1", back)
        let steps = { _ = hub.read(); return hub.steps(chat: "a", of: "a1")! }()
        equal(steps.map(\.seconds), [0, nil])
        let line = work(h).things[0].stretches.flatMap { [$0.from, $0.to ?? .distantFuture] }; check(line.count > 1 && line == line.sorted(), "they overlap: \(line)")
        h.write(inside + "agent-a1.jsonl", ""); equal(texts(), []); equal(work(h).things.map(\.startedAt), [nil])
        h.write(inside + "agent-a1.jsonl", "[]\n{}\n7\n{\"type\":\"assistant\",\"timestamp\":\"x\"}\n{\"type\":\"user\",\"timestamp\":\"\(Script.iso(start))\",\"message\":4}\n"); h.write(inside + "agent-a1.meta.json", "{"); equal(texts(), []); equal(work(h).things.map(\.name), [nil])
    }),
    ("agents: a large result is read without its content", {
        let h = Home(); h.chat("a", young(), status: "busy")
        let big = String(repeating: "\"is_error\":true, \"timestamp\":\"2020-01-01T00:00:00Z\" \"backgroundTaskId\":\"x\" ", count: 1000)
        var one = young(); one.user("x"); one.call("t1", "Read", ["file_path": "/x"]); one.result("t1", ["type": "text", "file": big], content: big)
        one.call("t2", "Bash", ["description": "y"]); one.result("t2", ["stdout": big, "backgroundTaskId": "b7"], content: big)
        one.call("t3", "Bash", ["description": "z"])
        one.record(["type": "user", "message": ["role": "user", "content": [["type": "tool_result", "tool_use_id": "t3", "content": big, "is_error": true]]], "toolUseResult": big])
        h.agent("a1", one)
        let steps = stepsOf(h, "a1")
        equal(steps?.map(\.failed), [false, false, true]); equal(steps?.map(\.seconds), [1, 1, 1]); equal(work(h).things.filter { $0.kind == .command }.map(\.id), ["b7"])
    }),
    ("agents: 60 at once and 2,000 old ones", {
        let h = Home(); h.chat("a", young(), status: "busy")
        var one = young(); one.user("x"); one.call("t1", "Read", ["file_path": "/x"])
        var old = young(90_000); old.user("x"); old.say("y", end: true)
        for n in 0..<2000 { h.agent("old\(n)", old, ["finished": true]); h.age(inside + "agent-old\(n).jsonl", 90_000) }
        for n in 0..<60 { h.agent("new\(n)", one) }
        let hub = opened(h), w = hub.read().chats[0]
        equal(w.work?.things.count, 60); equal(w.agentsAtWork, 60)
        let begin = Date(); for _ in 0..<10 { _ = hub.read() }
        check(Date().timeIntervalSince(begin) < 1, "ten rounds with nothing new took \(Date().timeIntervalSince(begin)) s")
    }),
    ("agents: a change of a file is noticed", {
        let h = Home(); h.chat("a", young(), status: "busy")
        var one = young(); one.user("x"); h.agent("a1", one); h.agent("b1", one, run: "wf_1"); h.journal("wf_1", [began("b1", "Sand")])
        for open in [true, false] {
            let hub = Hub(home: h.path); hub.isOpen = open
            func settled() { _ = hub.read(); _ = hub.hasChanged(); check(!hub.hasChanged(), "nothing changed") }
            settled(); h.agent("a2", one); check(hub.hasChanged(), "a new agent")
            settled(); h.agent("a1", one, ["finished": true]); check(hub.hasChanged(), "an end")
            settled(); h.journal("wf_1", [began("b1", "Sand"), over("b1")]); check(hub.hasChanged(), "a result")
            // While shut nobody sees the steps.
            settled(); one.say("more"); h.write(inside + "agent-a2.jsonl", one.text); equal(hub.hasChanged(), open)
            h.agent("a1", one); h.journal("wf_1", [began("b1", "Sand")]); try! FileManager.default.removeItem(atPath: h.path + "/" + inside + "agent-a2.jsonl"); try! FileManager.default.removeItem(atPath: h.path + "/" + inside + "agent-a2.meta.json")
        }
    }),
    ("agents: a link does not lead out of the home folder, and hub --json shows them", {
        let h = Home(), k = Home(); h.chat("a", young(), status: "busy")
        var one = young(); one.user("x"); one.say("y"); h.agent("a1", one); k.write("secret.jsonl", one.text)
        try! FileManager.default.createSymbolicLink(atPath: h.path + "/" + inside + "agent-a9.jsonl", withDestinationPath: k.path + "/secret.jsonl")
        equal(work(h).things.map(\.id), ["a1"])
        let (code, out, _) = run(["--json", "--home", h.path])
        let chat = ((try! JSONSerialization.jsonObject(with: Data(out.utf8)) as! [String: Any])["chats"] as! [[String: Any]])[0], w = chat["work"] as? [String: Any]
        equal(code, 0); equal((w?["things"] as? [[String: Any]])?.count, 1); equal(chat["agentsAtWork"] as? Int, 1); check(w?["context"] is NSNull, "unknown has to be there as null")
    }),
]
