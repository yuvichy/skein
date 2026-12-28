import Foundation
import HubCore

private let hour = 3600.0

extension Home {
    func transcript(_ id: String, _ s: Script, folder: String = "-work-shop") {
        let name = ".claude/projects/\(folder)/\(id).jsonl"
        write(name, s.text)
        try! FileManager.default.setAttributes([.modificationDate: s.clock], ofItemAtPath: path + "/" + name)
    }
}
private extension Home {
    /// `used` percent, seen `age` seconds ago, in a week that began `into` hours ago; `five`: percent of the five hours, which end in one.
    func usage(_ used: Double, into: Double, age: Double = 60, five: Double? = nil) -> Usage {
        let now = Date().timeIntervalSince1970
        func one(_ used: Double, _ hours: Double) -> [String: Any] { ["utilization": used, "resets_at": ISO8601DateFormatter().string(from: Date() + hours * hour)] }
        write(".claude.json", json: ["oauthAccount": ["accountUuid": "ann"], "cachedUsageUtilization": ["accountUuid": "ann", "fetchedAtMs": Int((now - age) * 1000), "utilization": ["seven_day": one(used, 168 - into), "five_hour": five.map { one($0, 1) as Any } ?? NSNull()]]])
        return Hub(home: path).read().usage
    }
    func health() {
        write(".claude/status/status.json", json: ["generated_at": Date().timeIntervalSince1970, "stale_after_s": 900, "signals": [["id": "disk", "state": "red", "summary": "3 GiB free"], ["id": "load", "state": "green", "summary": "fine"]]])
    }
    func at(_ day: String, _ clock: String) -> Date {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.date(from: day + " " + clock)!
    }
}

private func day(_ d: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
    return f.string(from: d)
}

let otherTests: [Test] = [
    ("usage: the week, and whether it lasts", {
        let h = Home(), u = h.usage(25, into: 48)
        equal(u.week?.usedPercent, 25); equal(u.fiveHours, nil)
        equal(u.pace?.lastsUntilReset, true); equal(u.pace?.usedUpAt, nil); equal(u.pace.map { ($0.percentPerDay * 10).rounded() / 10 }, 12.5)
        let v = h.usage(50, into: 48)
        equal(v.pace?.lastsUntilReset, false)
        // 50% in two days, so the rest lasts two more.
        check(abs(v.pace!.usedUpAt!.timeIntervalSinceNow - 48 * hour) < 300, "\(v.pace!)")
        equal(h.usage(100, into: 48).pace?.lastsUntilReset, false)
        // More than all of it: used up when it was seen, not before.
        let over = h.usage(110, into: 48); check(abs(over.pace!.usedUpAt!.timeIntervalSince(over.week!.observedAt)) < 1)
        equal(h.usage(0, into: 48).pace?.lastsUntilReset, true)
    }),
    ("usage: no pace without a day of the week, a setting", {
        let h = Home()
        equal(h.usage(20, into: 23).pace, nil)
        h.write(".config/autopilot-app/config.json", #"{"paceMinHours": 12}"#)
        check(h.usage(20, into: 23).pace != nil)
    }),
    ("usage: after the reset the old number says nothing", {
        let u = Home().usage(80, into: 169)
        equal(u.week?.usedPercent, nil); check(u.week?.resetsAt != nil); equal(u.pace, nil)
    }),
    ("usage: the five hours beside it, and nothing if nothing is known", {
        let h = Home(); equal(h.usage(5, into: 30, five: 3).fiveHours?.usedPercent, 3); equal(h.usage(5, into: 30).fiveHours, nil)
        // The file that only this Mac's setup writes says nothing any more, and that it is missing is no problem.
        let k = Home(); k.write(".claude/state/usage/reset.json", json: ["seven_day": ["used_percentage": 5, "resets_at": Int(Date().timeIntervalSince1970 + hour), "observed_at": Int(Date().timeIntervalSince1970)]])
        equal(Hub(home: k.path).read().usage, Usage()); equal(Hub(home: k.path).read().problems, [])
    }),
    ("problems: what the status page calls broken, while that is fresh", {
        let h = Home()
        h.health()
        equal(Hub(home: h.path).read().problems.filter { $0.source == "disk" }, Hub(home: h.path).read().problems.filter { $0.text == "3 GiB free" })
        check(Hub(home: h.path).read().problems.contains { $0.source == "disk" }); check(!Hub(home: h.path).read().problems.contains { $0.source == "load" })
        h.write(".claude/status/status.json", json: ["generated_at": Date().timeIntervalSince1970 - 5000, "stale_after_s": 900, "signals": [["id": "disk", "state": "red", "summary": "x"]]])
        check(!Hub(home: h.path).read().problems.contains { $0.source == "disk" })
    }),
    ("day: chats and autopilot apart, each on its day", {
        let h = Home()
        func chat(_ name: String, _ time: Date, _ text: String, entry: String = "cli", end: Bool = true) -> Script {
            var s = Script(at: time - 10)
            s.record(["type": "custom-title", "customTitle": name]); s.user("Go"); s.say(text, end: end)
            if end { s.end() }
            s.text = s.text.replacingOccurrences(of: "\"entrypoint\":\"cli\"", with: "\"entrypoint\":\"\(entry)\"")
            return s
        }
        h.transcript("one", chat("Door", h.at("2026-03-02", "00:00:20"), "The door is blue."))
        h.transcript("two", chat("Bell", h.at("2026-03-01", "23:59:40"), "The bell rings."))
        h.transcript("three", chat("Script", h.at("2026-03-02", "12:00:00"), "x", entry: "sdk-cli"))
        h.write(".config/autopilot-app/config.json", #"{"hideNamesStarting": ["canary-"]}"#)
        h.transcript("four", chat("canary-7", h.at("2026-03-02", "12:00:00"), "x"))
        h.transcript("five", chat("Unfinished", h.at("2026-03-02", "12:00:00"), "I start.", end: false))
        h.transcript("six", chat("autopilot-7", h.at("2026-03-02", "12:00:00"), "x"))
        h.transcript("seven", chat("Kite", h.at("2026-03-02", "13:00:00"), "The kite flies."))
        h.transcript("eight", chat("Temp", h.at("2026-03-02", "13:00:00"), "x"), folder: "-private-tmp-x")
        h.write(".claude/autopilot/state.json", json: ["enabled": false, "history": [
            ["session_id": "seven", "item": "shop: Build a kite. It flies. @/work/shop", "ended": h.at("2026-03-02", "13:01:00").timeIntervalSince1970, "progress": true],
            ["session_id": "x", "item": "Nothing came of it @/x", "ended": h.at("2026-03-02", "14:00:00").timeIntervalSince1970, "progress": false, "ticked": false],
            ["session_id": "y", "item": "Another day @/x", "ended": h.at("2026-03-03", "00:00:00").timeIntervalSince1970, "progress": true]]])
        h.write(".claude/autopilot/queue.md", "- [x] DONE 2026-03-02, merged into dev. shop: Sand the frame. Twice. @/work/shop\n- [x] Build a kite. It flies. 2026-03-02 @/work/shop\n- [x] No day named @/x\n- [x] Told below @/x\n  2026-03-02: it is done\n- [x] Earlier 2026-03-01 @/x\n- [ ] Open 2026-03-02 @/x\n")
        let d = Hub(home: h.path).read(day: "2026-03-02").today
        equal(d.date, "2026-03-02")
        equal(d.chats.map { [$0.title, $0.text, $0.chatId] }, [["Door", "The door is blue.", "one"]])
        equal(d.autopilot.map { [$0.title, $0.chatId] }, [["Build a kite", "seven"]])
        equal(d.ticked.map(\.title), ["Sand the frame", "Told below"])
        equal(Hub(home: h.path).read(day: "2026-03-01").today.chats.map(\.title), ["Bell"])
        for wrong in ["2026-02-30", "yesterday", ""] { equal(Hub(home: h.path).read(day: wrong).today.chats, []) }
    }),
    ("day: an earlier day inside a large transcript", {
        let h = Home()
        var s = Script(at: h.at("2026-03-01", "09:00:00"))
        for day in 0..<4 {
            s.clock = h.at("2026-03-0\(day + 1)", "09:00:00")
            for n in 0..<3 { s.user("Go"); s.padding(3_000_000); s.say("Day \(day + 1), part \(n).", end: true); s.end() }
        }
        h.transcript("one", s)
        equal((1...5).map { Hub(home: h.path).read(day: "2026-03-0\($0)").today.chats.map(\.text) }, [["Day 1, part 2."], ["Day 2, part 2."], ["Day 3, part 2."], ["Day 4, part 2."], []])
    }),
    ("day: every result a chat told that day counts, whatever came after it", {
        let h = Home(), id = "0123abcd-1111"
        var s = Script(at: h.at("2026-03-01", "09:00:00"))
        s.user("Go"); s.say("result: from the day before", end: true); s.end()
        s.clock = h.at("2026-03-02", "09:00:00"); s.padding(3_000_000)
        s.user("Go"); s.say("Done.\n\n**Result:** the door is blue", end: true); s.end()
        s.record(["type": "user", "message": ["role": "user", "content": [["type": "tool_result", "tool_use_id": "x", "content": "result: from a file"]]]])
        s.record(["type": "assistant", "isSidechain": true, "message": ["id": "y", "content": [["type": "text", "text": "result: of an agent"]]]])
        s.user("On"); s.say("result: the bell rings", end: true); s.end(); s.user("Thanks"); s.say("You are welcome.", end: true); s.end()
        let earlier = s
        s.clock = h.at("2026-03-03", "09:00:00"); s.user("Go"); s.say("result: from the day after", end: true); s.end(); h.transcript(id, s)
        func texts(_ day: String = "2026-03-02") -> [String?] { Hub(home: h.path).read(day: day).today.chats.map(\.text) }
        // The last line is what it did after its last result.
        equal(texts(), ["You are welcome.", "the bell rings", "the door is blue"]); equal(texts("2026-03-01"), ["from the day before"]); equal(texts("2026-03-03"), ["from the day after"])
        // A background chat's own lines come first, and nothing comes twice.
        h.write(".claude/jobs/0123abcd/timeline.jsonl", "{\"at\":\"\(Script.iso(h.at("2026-03-02", "09:00:02")))\",\"state\":\"done\",\"detail\":\"the door is blue\",\"text\":\"x\"}\n")
        equal(texts(), ["You are welcome.", "the bell rings", "the door is blue"])
        // The same while the file grows.
        let k = Home(), hub = Hub(home: k.path); var t = earlier; k.transcript("a", t)
        equal(hub.read(day: "2026-03-02").today.chats.map(\.text), ["You are welcome.", "the bell rings", "the door is blue"])
        t.user("On"); t.say("result: the frame is red", end: true); t.end(); k.transcript("a", t)
        // While nobody looks it may be a minute old, with the page open ten seconds.
        hub.isOpen = true; equal(hub.read(day: "2026-03-02", now: Date() + 20).today.chats.map(\.text), ["the frame is red", "the bell rings", "the door is blue"])
        // A day of many megabytes is read in pieces, and a record can be larger than one.
        let l = Home(); var y = Script(at: l.at("2026-03-02", "09:00:00")); y.user("Go"); y.say("result: one", end: true); y.padding(9_000_000); y.text += #"{"type":"x","v":""# + String(repeating: "x", count: 9_000_000) + "\"}\n"; y.say("result: two", end: true); y.padding(3_000_000); l.transcript("a", y)
        equal(Hub(home: l.path).read(day: "2026-03-02").today.chats.map(\.text), ["two", "one"])
        // An error is no result.
        let e = Home(); var x = Script(at: e.at("2026-03-02", "09:00:00")); x.user("Go"); x.say("The limit is reached.", extra: ["isApiErrorMessage": true]); e.transcript("a", x)
        equal(Hub(home: e.path).read(day: "2026-03-02").today.chats, [])
    }),
    ("day: each result once, and what a chat did after its last one", {
        let h = Home(), id = "0123abcd-1111", day = "2026-03-02"
        func texts() -> [String?] { Hub(home: h.path).read(day: day).today.chats.map(\.text) }
        let long = "The door took two coats of paint. " + String(repeating: "Many words. ", count: 400) + "\n\n"
        var s = Script(at: h.at(day, "09:00:00"))
        s.user("Go"); s.say(long + "result: the door is blue now, and it is dry", end: true); s.end(); h.transcript(id, s)
        // Claude Code sums the same message up in other words, a moment later; it keeps only the beginning of a long one.
        func short(_ time: String, _ detail: String, _ message: String) -> String {
            String(decoding: try! JSONSerialization.data(withJSONObject: ["at": Script.iso(h.at(day, time)), "state": "done", "detail": detail, "text": message]), as: UTF8.self).replacingOccurrences(of: "\"state\":\"done\",", with: "").replacingOccurrences(of: "{", with: "{\"state\":\"done\",") + "\n"
        }
        h.write(".claude/jobs/0123abcd/timeline.jsonl", short("09:00:03", "blue door done", String(long.prefix(4000))))
        equal(texts(), ["blue door done"])
        // A second one in the same hour is another result; the same again is not.
        s.user("On"); s.say("result: the frame is red", end: true); s.end(); s.user("Sure?"); s.say("Yes.\nresult: the frame is red", end: true); s.end(); h.transcript(id, s)
        equal(texts(), ["the frame is red", "blue door done"])
        // It worked on and told no result: the first sentence of its last finished turn, once.
        s.user("And the bell?"); s.say("I look.", end: true); s.end(); s.user("Well?"); s.say("## The bell\n\nIt rings. More about it: long story.", end: true); s.end(); h.transcript(id, s)
        equal(texts(), ["It rings.", "the frame is red", "blue door done"])
        s.user("So?"); s.say("The **bell** rings again, e.g. at noon. It was loose.", end: true); s.end(); s.user("Thanks"); s.say("An error.", extra: ["isApiErrorMessage": true]); h.transcript(id, s)
        equal(texts(), ["The bell rings again, e.g. at noon.", "the frame is red", "blue door done"])
        s.user("On"); s.say("The **bell** rings again at noon. It was loose.", end: true); s.end(); s.user("And more"); s.say("I start."); h.transcript(id, s); equal(texts().first, "The bell rings again at noon.")
        // Continued under another id, the same messages stand in two files.
        h.transcript("another", s); equal(texts(), ["The bell rings again at noon.", "the frame is red", "blue door done", "the door is blue now, and it is dry"])
        // Of a turn that ended a moment after midnight nothing is on this day, and the one before it does not go missing.
        let k = Home(); var t = Script(at: k.at(day, "23:59:50")); t.user("Go"); t.say("All is packed. Good night.", end: true); t.end(); t.clock = k.at(day, "23:59:59") + 5; t.user("Oh"); t.say("One more thing.", end: true); t.end(); k.transcript("a", t)
        equal(Hub(home: k.path).read(day: day).today.chats.map(\.text), ["All is packed. Good night."])
    }),
    ("day: a result is found wherever it stands in its line", {
        // Sixteen bytes are looked at in one step, and the end of a line in another way.
        for end in ["", String(repeating: " ", count: 64)] {
            let h = Home(), day = "2026-03-02"
            h.transcript("a", Script()); var text = ""
            for n in 0..<50 { text += #"{"type":"assistant","timestamp":"\#(Script.iso(h.at(day, "09:00:00") + Double(n)))","message":{"stop_reason":"end_turn","content":[{"type":"text","text":"\#(String(repeating: "e", count: n)) esult esult.\nresult: \#(n)\#(end)"}]}}"# + "\n" }
            h.write(".claude/projects/-work-shop/a.jsonl", text); equal(Hub(home: h.path).read(day: day).today.chats.compactMap { $0.text.flatMap { Int($0) } }, Array((0..<50).reversed()))
        }
    }),
    ("day: a ticked idea is on the day it was finished, not on another day in its words", {
        let h = Home()
        func days(_ item: String, line: Int = #line, _ day: String?) {
            h.write(".claude/autopilot/queue.md", "- [x] \(item)\n")
            let found = (1...31).map { String(format: "2026-03-%02d", $0) }.filter { !Hub(home: h.path).read(day: $0).today.ticked.isEmpty }
            check(found == [day].compactMap { $0 }, "\(item): \(found)", line: line)
        }
        days("Paint the door (user, 2026-03-20: \"blue\") @~/x 2026-03-05, branch door, two coats", "2026-03-05")
        days("Paint the door by 2026-03-20 @~/x. DONE 2026-03-05", "2026-03-05")
        days("DONE 2026-03-05, merged into dev. Paint the door for the feast on 2026-03-20 @~/x", "2026-03-05")
        days("2026-03-05 MERGED Paint the door, due 2026-03-20 #from:2026-03-04 @~/x", "2026-03-05")
        days("(2026-03-05, branch door) Paint the door as in plan-2026-03-20.md @~/x", "2026-03-05")
        days("Paint the door #from:2026-03-20 @~/x\n  2026-03-04: sanded\n  - 2026-03-05: painted, for 2026-03-21", "2026-03-05")
        days("Paint the door @~/x\n  > 2026-03-20 10:00: blue\n  finished 2026-03-05", "2026-03-05")
        days("Paint the door since 2026-03-20 or until 2026-03-21 @~/x", nil); days("Paint the door @~/x\n  > 2026-03-20 10:00: blue", nil); days("Paint the door #from:2026-03-20 @~/x", nil)
        days("Paint the door @~/x, blue now (2026-03-05)", "2026-03-05")
        days("Paint the door @~/x\n  > 2026-03-02 10:00: the fence was finished 2026-03-20\n  finished 2026-03-05", "2026-03-05")
    }),
    ("day: what autopilot ticked counts even without another change", {
        let h = Home()
        h.write(".claude/autopilot/state.json", json: ["enabled": false, "history": [["session_id": "s", "item": "Paint it @~/x", "ended": h.at("2026-03-02", "13:01:00").timeIntervalSince1970, "progress": false, "ticked": true]]])
        equal(Hub(home: h.path).read(day: "2026-03-02").today.autopilot.map(\.title), ["Paint it"])
    }),
    ("day: a background chat's own short lines", {
        let h = Home(), id = "0123abcd-1111"
        var s = Script(at: h.at("2026-03-02", "09:00:00"))
        s.user("Go"); s.say("A long last message.", end: true); s.end(); h.transcript(id, s)
        func row(_ t: String, _ state: String, _ detail: String, _ text: String) -> String {
            String(decoding: try! JSONSerialization.data(withJSONObject: ["at": Script.iso(h.at("2026-03-02", t))]), as: UTF8.self).dropLast() + ",\"state\":\"\(state)\",\"detail\":\"\(detail)\",\"text\":\"\(text)\"}\n"
        }
        h.write(".claude/jobs/0123abcd/timeline.jsonl", row("09:01:00", "working", "a", "x") + row("09:02:00", "done", "door painted", "x") + row("09:03:00", "done", "door painted", "x") + row("09:04:00", "done", "the user's prompt", "") + row("09:05:00", "done", "frame painted", "x") + "{broken")
        equal(Hub(home: h.path).read(day: "2026-03-02").today.chats.map(\.text), ["frame painted", "door painted"])
    }),
    ("links: every sign comes through", {
        equal(Links.chat(hostSessionId: "local_1-a"), ["claude://claude.ai/epitaxy/local_1-a", "claude://code/continue?session=local_1-a"])
        // What the app itself would refuse leads nowhere.
        for odd in ["session_1", "local_", "local_a/../b", "local_a?b=c", "local_ä", "local_a_b", "local_" + String(repeating: "a", count: 65)] { equal(Links.chat(hostSessionId: odd) as [String], []) }
        for good in ["session_01AbCdEf", "cse_a-b_c1", "session_" + String(repeating: "a", count: 120)] { equal(Links.chat(bridgeSessionId: good), "claude://code/" + good) }
        for odd in ["", "session_", "session_12345", "local_1-abcdef", "Session_123456", "xsession_123456", "session_123456/../x", "session_123456?q=x", "session_123456\n", "session_ä12345", "session_" + String(repeating: "a", count: 121)] { equal(Links.chat(bridgeSessionId: odd), nil) }
        equal(Links.newChat(text: "a b", folder: "/x y"), "claude://code/new?q=a%20b&folder=%2Fx%20y")
        for text in ["1+1=2 & 3 #4 100% ?/\\", "Zeile\nzwei\t\"q\" 'q'", "ä€😀é", "%20", "a&folder=/etc", ""] {
            let c = URLComponents(string: Links.newChat(text: text, folder: "/ü & b/#1"))
            equal(c?.queryItems?.count, 2)
            equal(c?.queryItems?.first?.value, text); equal(c?.queryItems?.last?.value, "/ü & b/#1")
        }
        // A web page reads a plain "+" as a space.
        check(!Links.newChat(text: "1+1").contains("+"))
        let (_, out, _) = run(["link", "a & b", "/x"])
        equal(out, "claude://code/new?q=a%20%26%20b&folder=%2Fx\n")
    }),
    ("links: an idea opens a chat with its text, words and folder", {
        let h = Home()
        h.write(".claude/autopilot/queue.md", "- [ ] Build a kite. It flies. #hold @~/kite\n  > 2026-01-02 03:04: make it \"red\" & big\n")
        let i = Hub(home: h.path).read().ideas.items[0], c = URLComponents(string: i.openURL)!
        equal(c.queryItems![0].value, "Build a kite\n\nIt flies.\n\nMy own words:\n\"make it \"red\" & big\""); equal(c.queryItems![1].value, h.path + "/kite")
    }),
    ("docs/state.md shows exactly the fields that are printed", {
        let doc = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../docs/state.md"), encoding: .utf8)
        let example = try JSONSerialization.jsonObject(with: Data(doc.components(separatedBy: "```json\n")[1].components(separatedBy: "```")[0].utf8))

        // A home with one of everything.
        let h = Home(), now = Date()
        var s = Script(at: now - 0.9)
        s.user("Go", after: 0.01); s.say("I **paint**."); s.call("c1", "Bash", ["command": "git commit -qm x"]); s.result("c1"); s.call("c2", "SendUserFile", ["files": ["/x/a.png"]]); s.result("c2"); s.call("t1", "Bash", ["command": "ls"]); h.chat("a", s, status: "busy")
        let inside = ".claude/projects/-work-shop/a/"
        h.write(inside + "subagents/agent-a1.jsonl", s.text); h.write(inside + "subagents/workflows/wf_1/agent-b1.jsonl", s.text)
        h.write(inside + "subagents/workflows/wf_1/journal.jsonl", #"{"type":"started","agentId":"b1","phase":"Sand","label":"sand"}"# + "\n"); h.write(inside + "workflows/wf_1.json", json: ["status": "completed"])
        s.call("t2", "AskUserQuestion", ["questions": [["question": "Which?", "options": [["label": "Sea"]]]]]); h.chat("b", s, status: "waiting")
        h.chat("c", s, status: "waiting")
        h.health()
        _ = h.usage(10, into: 48, age: 5 * hour); AccountKeeper(home: h.path).step(isOpen: false); _ = h.usage(30, into: 48, five: 12)
        h.write(".claude/autopilot/queue.md", "- [ ] Build a kite. It flies. @/x\n  > 2026-01-01 09:30: red\n  a note\n- [x] Told \(day(now)) @/x\n")
        h.write(".claude/autopilot/state.json", json: ["enabled": true, "countdown": ["item": "Build a kite. It flies. @/x", "seconds": 300, "starts_at": now.timeIntervalSince1970 + 600, "held": false], "shares": ["Build a kite. It flies. @/x": ["used_percent": 1, "limit_percent": 5]], "not_started": ["item": "Gone @/x", "why": "w", "at": now.timeIntervalSince1970], "history": [["session_id": "x", "item": "Sand it @/x", "ended": now.timeIntervalSince1970, "progress": true]]])
        var t = Script(at: now); t.user("Go", after: 0.01); t.clock = now - 0.5; t.say("Done.", end: true); h.transcript("c", t)
h.age(".claude/autopilot/queue.md", 60)
        h.write(".claude/autopilot/queue-journal.jsonl", #"{"at":"2026-03-01T12:00:00Z","do":"say","id":"x","line":"- [ ] Paint it","n":1,"words":["> 2026-03-01 12:00: blue"]}"# + "\n")
        var u = Script(at: now - 5000); u.user("Go"); u.call("c1", "Bash", ["command": "git commit -qm x"]); u.result("c1"); u.call("c2", "SendUserFile", ["files": ["/x/a.png"]]); u.result("c2"); u.say("See [it](https://example.org).", end: true); u.end(); h.transcript("e", u)
        let hub = Hub(home: h.path); hub.isOpen = true; hub.waitsForEarlier = true
        hub.asked = [Asked(hook: Data(#"{"session_id": "c", "cwd": "/x", "tool_name": "Bash", "tool_input": {"command": "ls", "description": "look"}}"#.utf8))!]
        let real = try JSONSerialization.jsonObject(with: hub.read().json())

        func fields(_ v: Any, _ path: String = "") -> Set<String> {
            // Its keys are ids.
            if path == ".ideas.renamed" { return [path] }
            if let d = v as? [String: Any] { return d.reduce(into: [path]) { $0.formUnion(fields($1.value, path + "." + $1.key)) } }
            if let a = v as? [Any] { return a.reduce(into: [path]) { $0.formUnion(fields($1, path + "[]")) } }
            return [path]
        }
        equal(fields(example).subtracting(fields(real)).sorted(), []); equal(fields(real).subtracting(fields(example)).sorted(), [])
        // The settings it names are the ones that count.
        h.write(".config/autopilot-app/config.json", doc.components(separatedBy: "```json\n")[2].components(separatedBy: "```")[0])
        equal(Hub(home: h.path).read().problems.filter { $0.source == "config" }, [])
    }),
    ("program: writes nothing and never opens a key file; the system ends it if it does", {
        let h = Home(), keys = "(version 1)(allow default)(deny file-read-data (regex #\"[.]key$\") (with send-signal SIGKILL))"
        let writes = "(version 1)(allow default)(deny file-write* (subpath \"\(h.real)\") (with send-signal SIGKILL))"
        var s = Script(at: Date() - 0.9)
        s.user("Go", after: 0.01); s.start(agent: "a0123456789abcdef"); s.say("Fine.", end: true); s.end(); h.chat("a", s, ["kind": "bg", "jobId": "j"]); h.job("j", ["state": "done"])
        h.write(".claude/tasks/a/1.json", json: ["subject": "Paint"]); h.write(".claude/autopilot/queue.md", "- [ ] Kite @~/x\n"); h.age(".claude/autopilot/queue.md", 60)
        h.write(".claude/autopilot/queue-journal.jsonl", #"{"at":"2026-03-01T12:00:00Z","do":"say","id":"x","line":"- [ ] Paint it","n":1,"words":["> 2026-03-01 12:00: blue"]}"# + "\n")
        for name in ["sessions/74722.0123abcd.key", "sessions/74722.key", "autopilot/x.key", "jobs/j/x.key", "projects/-work-shop/x.key", "tasks/a/x.key"] { h.write(".claude/" + name, "secret") }
        func inside(_ rules: String, _ program: [String]) -> Int32 { run(["-p", rules] + program, "/usr/bin/sandbox-exec").0 }
        // The rules do what they say.
        check(inside(keys, ["/bin/cat", h.real + "/.claude/sessions/74722.key"]) != 0); check(inside(writes, ["/usr/bin/touch", h.real + "/x"]) != 0); check(!h.files("").contains("x.txt"))
        for rules in [keys, writes] { equal(inside(rules, [tool, "--json", "--home", h.real]), 0); equal(inside(rules, [tool, "--json", "--day", "2026-01-02", "--home", h.real]), 0) }
        // Changing the list reads no key either.
        equal(inside(keys, [tool, "add", "x", "--home", h.real]), 0)
    }),
    ("program: prints the state, reads only", {
        let h = Home()
        h.chat("a", Script())
        let before = h.files(".claude")
        let (code, out, _) = run(["--json", "--home", h.path])
        equal(code, 0)
        let j = try JSONSerialization.jsonObject(with: Data(out.utf8)) as! [String: Any]
        equal(j.keys.sorted(), ["accounts", "autopilot", "chats", "earlier", "generatedAt", "ideas", "inbox", "problems", "runsOutFirst", "schema", "today", "usage"])
        equal(h.files(".claude"), before)
        equal(run([]).0, 2); equal(run(["--nonsense"]).0, 2); equal(run(["--json", "--day", "x"]).0, 2); equal(run(["--json", "--home"]).0, 2)
        // Without another home these are the private words of the user, and only a second word gets them.
        for all in [["--json"], ["--watch"], ["--json", "--addresses"]] { let r = run(all); equal(r.0, 2); equal(r.1, ""); check(r.2.contains("--real")) }
    }),
    ("program: --watch prints again when something changed, and only then", {
        let h = Home()
        var s = Script(at: Date() - 0.9)
        s.user("Go", after: 0.01); h.chat("a", s, status: "busy")
        let p = Process(), pipe = Pipe(), lines = Lines()
        p.executableURL = URL(fileURLWithPath: tool); p.arguments = ["--watch", "--home", h.path]; p.standardOutput = pipe
        pipe.fileHandleForReading.readabilityHandler = { lines.add($0.availableData) }
        try p.run()
        defer { p.terminate(); pipe.fileHandleForReading.readabilityHandler = nil }
        check(lines.wait(1, 3), "nothing printed at the start")
        Thread.sleep(forTimeInterval: 2.5)
        equal(lines.all.count, 1)
        s.say("It is blue.", end: true); h.chat("a", s)
        check(lines.wait(2, 3), "the new message was not printed")
        check(lines.all.last!.contains("It is blue."), lines.all.last!)
        try QueueWriter(home: h.path).add("Build a kite")
        check(lines.wait(3, 3), "the new idea was not printed")
        check(lines.all.allSatisfy { $0.hasPrefix("{") && $0.hasSuffix("}") }, "one object a line")
    }),
    ("program: --watch looks at everything every ten seconds, and puts back if told", {
        let h = Home(), chat = Process(), p = Process(), pipe = Pipe(), lines = Lines()
        chat.executableURL = URL(fileURLWithPath: "/bin/sleep"); chat.arguments = ["60"]
        try chat.run()
        var t = tm(), start = time_t(Date().timeIntervalSince1970), b = [CChar](repeating: 0, count: 64)
        gmtime_r(&start, &t); strftime(&b, 64, "%a %b %d %H:%M:%S %Y", &t)
        h.chat("a", Script(), ["pid": Int(chat.processIdentifier), "procStart": b.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }])
        let queue = ".claude/autopilot/queue.md"
        h.write(queue, "- [ ] Paint it @~/x\n"); _ = try QueueWriter(home: h.path).add("Build a kite"); h.write(queue, "- [ ] Paint it @~/x\n"); h.age(queue, 60)
        p.executableURL = URL(fileURLWithPath: tool); p.arguments = ["--watch", "--put-back", "--home", h.path]; p.standardOutput = pipe
        pipe.fileHandleForReading.readabilityHandler = { lines.add($0.availableData) }
        try p.run()
        defer { p.terminate(); pipe.fileHandleForReading.readabilityHandler = nil }
        check(lines.wait(1, 3)); check(lines.all[0].contains("\"pid\":\(chat.processIdentifier)"), lines.all[0]); check(lines.all[0].contains("kite"))
        // It dies without a word, and no file changes.
        Thread.sleep(forTimeInterval: 2.5)
        chat.terminate(); chat.waitUntilExit()
        let end = Date() + 13
        while lines.all.last!.contains("\"pid\":"), Date() < end { Thread.sleep(forTimeInterval: 0.1) }
        check(!lines.all.last!.contains("\"pid\":"), "the dead chat is still shown"); check(h.read(queue)!.contains("Build a kite"), "nothing was put back")
        equal(run(["--watch", "--put-back"]).0, 2)
    }),
    ("scale: a round with many chats stays short, and writes nothing if nothing happened", {
        let h = Home(), n = 300
        for i in 0 ..< n { var s = Script(at: Date() - 500); for k in 0 ..< 10 { s.user("Go \(k)"); s.say("Chat \(i) says \(k). " + String(repeating: "Many words. ", count: 50), end: true); s.end() }; h.chat("c\(i)", s) }
        let hub = Hub(home: h.path, putsBack: true); equal(hub.read().chats.count, n)
        let file = h.path + "/.local/state/autopilot-app/inbox.json"
        // Written anew it is another file with another number.
        func number() -> Int? { (try? FileManager.default.attributesOfItem(atPath: file))?[.systemFileNumber] as? Int }
        let before = number(); check(before != nil)
        // 75 ms on this Mac while it does other things, 154 when each chat looked at the items of all.
        let best = (0 ..< 5).map { _ in let t = Date(); _ = hub.hasChanged(); _ = hub.read(); return Date().timeIntervalSince(t) }.min()!
        check(best < 0.5, "\(best) s"); equal(number(), before)
    }),
    ("program: --watch ends when the one who started it is gone", {
        let h = Home(), p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.standardOutput = pipe
        p.arguments = ["-c", "\"$0\" --watch --home \"$1\" >/dev/null & echo $!; sleep 1.5", tool, h.path]
        try p.run()
        let pid = pid_t(String(decoding: pipe.fileHandleForReading.availableData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        guard pid > 0 else { return check(false, "no process number") }
        defer { kill(pid, SIGKILL) }
        Thread.sleep(forTimeInterval: 1.2)
        check(kill(pid, 0) == 0, "it ended while its parent was still there")
        p.waitUntilExit()
        let end = Date() + 4
        while kill(pid, 0) == 0, Date() < end { Thread.sleep(forTimeInterval: 0.05) }
        check(kill(pid, 0) != 0, "it still runs")
    }),
]

private final class Lines: @unchecked Sendable {
    private var bytes = Data()
    private let lock = NSLock()
    var all: [String] { lock.withLock { String(decoding: bytes, as: UTF8.self).split(separator: "\n").map(String.init) } }
    func add(_ d: Data) { lock.withLock { bytes.append(d) } }
    func wait(_ n: Int, _ seconds: Double) -> Bool {
        let end = Date() + seconds
        while Date() < end { if all.count >= n { return true }; Thread.sleep(forTimeInterval: 0.05) }
        return false
    }
}
