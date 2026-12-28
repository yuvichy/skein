import Foundation
import HubCore

private let kept = ".local/state/autopilot-app/history.json", noon = Times.noon
private enum Times {
    /// Midday of a day in the middle of a week, month and year, local time.
    static let noon = Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: 17, hour: 12))!
}

/// A chat that is over: `worked` in its one turn, which ended `ago` before midday.
private func over(_ words: String = "It is blue.", ago: Double, worked: Double? = 5, ask: String = "Paint the door", _ more: [String: Any] = [:]) -> Script {
    var s = Script(at: noon - ago - 12)
    s.user(ask, after: 1, ["uuid": UUID().uuidString, "cwd": "/work/shop"].merging(more) { $1 }); s.say(words, end: true)
    s.clock = noon - ago
    if let worked { s.end(milliseconds: Int(worked * 1000)) }
    return s
}

private extension Hub {
    func earlier(_ now: Date = noon) -> [Earlier] { waitsForEarlier = true; return read(now: now).earlier ?? [] }
}
private func names(_ h: Home, _ now: Date = noon) -> [String] { Hub(home: h.path).earlier(now).map(\.id) }

let historyTests: [Test] = [
    ("history: a Mac without Claude, one with an empty folder of it, and damaged logs: no chat is made up, and nothing stops", {
        let h = Home()
        for folder in [nil, ".claude/projects", ".codex/sessions"] as [String?] {
            if let folder { try! FileManager.default.createDirectory(atPath: h.path + "/" + folder, withIntermediateDirectories: true) }
            let hub = Hub(home: h.path); hub.waitsForEarlier = true
            let s = hub.read(); equal(s.chats, []); equal(s.earlier, []); equal(s.inbox.replies, []); equal(s.problems, [])
        }
        let whole = over(ago: 600).text
        h.write(".claude/projects/-a/noise.jsonl", Data((0 ..< 4000).map { UInt8(truncatingIfNeeded: $0 &* 193) })); h.write(".claude/projects/-a/empty.jsonl", "")
        h.write(".claude/projects/-a/half.jsonl", String(whole.prefix(whole.count * 2 / 3))); h.write(".claude/projects/-a/whole.jsonl", "[1,2\nnull\n{\"type\":\n" + whole)
        for f in h.files(".claude/projects/-a") { h.age(".claude/projects/-a/" + f, Date().timeIntervalSince(noon) + 600) }
        let hub = Hub(home: h.path), all = hub.earlier()
        check(all.contains { $0.id == "whole" && $0.reply?.text == "It is blue." }, "\(all.map(\.id))"); check(!all.contains { ["noise", "empty"].contains($0.id) }, "\(all.map(\.id))")
    }),
    ("history: one function makes the words for a time", {
        for (s, want) in [(-500, "just now"), (0, "just now"), (59, "just now"), (60, "1m ago"), (3599, "59m ago"), (3600, "1h ago"), (11.9 * 3600, "11h ago"), (12.5 * 3600, "yesterday"), (30 * 3600, "yesterday"), (36.5 * 3600, "Monday"), (6 * 86_400, "Thursday"), (7 * 86_400, "Jun 10"), (15 * 86_400, "Jun 2"), (300 * 86_400, "Aug 21, 2025")] as [(Double, String)] { equal(Earlier.ago(noon - s, now: noon), want) }
        for s in [1e12, -1e12, 1e300] { _ = Earlier.ago(noon - s, now: noon) }
        // Late at night an hour ago is not yesterday, and late in the evening the morning is not either.
        equal(Earlier.ago(noon - 13 * 3600, now: noon - 11 * 3600), "2h ago"); equal(Earlier.ago(noon - 11 * 3600, now: noon + 11 * 3600), "22h ago")
        // The words never come back once they have changed, also when the clocks are changed: else the order would jump.
        for now in [noon, noon + 150 * 86_400, noon - 80 * 86_400] {
            var seen: [String] = []
            for i in 0..<3000 { let w = Earlier.ago(now - Double(i) * 1800, now: now); if w != seen.last { check(!seen.contains(w), w); seen.append(w) } }
        }
    }),
    ("history: the newest first, and of those with the same time the one that worked longer", {
        let h = Home()
        h.transcript("a", over(ago: 7300, worked: 10)); h.transcript("b", over(ago: 7900, worked: 900)); h.transcript("c", over(ago: 3700, worked: 1)); h.transcript("d", over(ago: 90_000, worked: 5000))
        // It was stopped, so nothing tells how long it worked: it keeps its place by date.
        var s = over(ago: 7600, worked: nil); s.text = s.text.replacingOccurrences(of: "end_turn", with: "tool_use"); h.transcript("e", s)
        equal(names(h), ["c", "b", "e", "a", "d"])
        let all = Hub(home: h.path).earlier(); equal(all.map(\.seconds), [1, 900, nil, 10, 5000]); equal(all.map { Earlier.ago($0.at, now: noon) }, ["1h ago", "2h ago", "2h ago", "2h ago", "yesterday"])
        // As time passes, others become equal.
        equal(names(h, noon + 3000), ["c", "a", "e", "b", "d"])
        equal(Earlier.order(all.reversed(), now: noon + 3 * 86_400).map(\.id), ["b", "a", "e", "c", "d"])
        equal(Earlier.order([], now: noon), [])
    }),
    ("history: what a row says", {
        let h = Home()
        var s = Script(at: noon - 9000)
        s.record(["type": "ai-title", "aiTitle": "Door"]); s.user("Paint the door. Take the blue.", ["uuid": "u1", "cwd": "/work/shop"]); s.say("Fine."); s.call("c", "Bash", ["command": "git commit -qm Blue"]); s.result("c"); s.say("The **door** is blue.\n\n- two coats", end: true); s.end(milliseconds: 4000)
        s.user("And the bell?", after: 60); s.say("It rings.", end: true); s.end(milliseconds: 2000)
        h.transcript("a", s)
        let e = Hub(home: h.path).earlier()[0]
        equal([e.id, e.name, e.folder, e.tool, e.about, e.reply?.text, e.reply?.line, e.reply?.chatId], ["a", "Door", "/work/shop", "claude", "And the bell?", "It rings.", "It rings.", "a"]); equal(e.reply?.isRead, true)
        check(abs(e.at.timeIntervalSince(s.clock)) < 0.01); equal(e.seconds, 6); equal(e.commits.map(\.text), ["Blue"]); equal([e.openURL, e.otherURL], [nil, nil])
        equal(e.rounds.map { Int($0.to!.timeIntervalSince($0.from)) }, [4, 1])
        // The same marks as in the inbox. Hidden signs stay, so that the places are true: the page leaves them out where it draws.
        h.transcript("a", over("The **do\u{202E}or** is blue.", ago: 100)); let r = Hub(home: h.path).earlier()[0].reply!; equal(r.text, "The do\u{202E}or is blue."); equal(r.spans.map(\.length), [5])
        // claude.ai knew it: the last id in its log that is one.
        var known = over("The door is blue.", ago: 90); for id in ["session_01First", "session_01Second", ""] { known.record(["type": "bridge-session", "sessionId": "a", "bridgeSessionId": id, "lastSequenceNum": 1]) }
        h.transcript("a", known); let there = Hub(home: h.path).earlier()[0]; equal([there.openURL, there.otherURL], ["claude://code/session_01Second", nil])
        // The app has it, or the user wants such links.
        h.write("Library/Application Support/Claude/claude-code-sessions/x/y/local_1-a.json", json: ["cliSessionId": "a"]); h.write("Library/Application Support/Claude/claude-code-sessions/x/y/local_2.json", "{broken")
        let links: [String] = Links.chat(hostSessionId: "local_1-a"); let l = Hub(home: h.path).earlier()[0]; equal([l.openURL, l.otherURL], links)
        // Without a name it has its first words.
        equal(l.name, "Paint the door")
    }),
    ("history: only chats that the user had", {
        let h = Home()
        func put(_ id: String, _ s: Script, _ change: (String, String)? = nil, folder: String = "-work-shop") { var s = s; if let change { s.text = s.text.replacingOccurrences(of: change.0, with: change.1) }; h.transcript(id, s, folder: folder) }
        put("mine", over(ago: 100)); put("app", over(ago: 200, worked: nil), ("\"cli\"", "\"claude-desktop\""))
        for e in ["sdk-cli", "sdk-py"] { put(e, over(ago: 50), ("\"cli\"", "\"\(e)\"")) }
        // Logs of agents: beside the chat, where old versions put them, and below it.
        put("agent-a1", over(ago: 50)); put("side", over(ago: 50, ["isSidechain": true])); h.write(".claude/projects/-work-shop/mine/subagents/agent-a2.jsonl", over(ago: 50).text)
        var pilot = Script(at: noon - 60); pilot.record(["type": "custom-title", "customTitle": "autopilot-door"]); pilot.text += over(ago: 40).text; put("pilot", pilot)
        put("run", over(ago: 50)); h.write(".claude/autopilot/state.json", json: ["enabled": false, "history": [["session_id": "run"]]])
        // Nobody wrote anything, or only a timer, an agent or Claude Code did.
        var timer = Script(at: noon - 70); timer.user("Look again", source: "system", kind: "scheduled", ["uuid": "t"]); timer.say("Nothing new.", end: true); timer.end(); put("timer", timer)
        var none = Script(at: noon - 70); none.say("Hello.", end: true); put("none", none); put("meta", over(ago: 50, ["isMeta": true]))
        // Old versions did not say who wrote.
        put("old", over(ago: 300), ("\"promptSource\":\"typed\",", "")); h.write(".claude/projects/-work-shop/old.jsonl", h.read(".claude/projects/-work-shop/old.jsonl")!.replacingOccurrences(of: "\"origin\":{\"kind\":\"human\"},", with: ""))
        put("moment", over(ago: 50), folder: "-private-tmp-x"); put("moment2", over(ago: 50, ["cwd": "/private/tmp/x"]))
        equal(names(h), ["mine", "app", "old"])
        h.write(".config/autopilot-app/config.json", json: ["hideNamesStarting": ["Paint"]]); equal(names(h), [])
    }),
    ("history: a chat that a program started is the user's once they wrote in it", {
        let h = Home(), bg: [String: Any] = ["sessionKind": "bg"]
        func launched(_ named: Bool, _ again: Bool, _ filler: Int = 0, more: [String: Any] = bg) -> Script {
            var s = Script(at: noon - 900); if named { s.record(["type": "custom-title", "customTitle": "probe"].merging(more) { $1 }) }
            s.user("Say ok", more.merging(["uuid": UUID().uuidString]) { $1 }); s.say("ok", end: true); s.end()
            if again { s.user("And now?"); s.say("Now, too.", end: true); s.end() }
            if filler > 0 { s.padding(filler); s.note("a0123456789abcdef", as: "user"); s.say("The agent is back.", end: true); s.end(); s.record(["type": "last-prompt", "lastPrompt": "Say ok"]) }
            return s
        }
        h.transcript("probe", launched(true, false)); h.transcript("answered", launched(true, true)); h.transcript("mine", launched(false, false)); h.transcript("named", launched(true, false, more: [:]))
        // What the user wrote is far from the end.
        h.transcript("long", launched(true, false, 700_000)); h.transcript("long2", launched(true, true, 700_000))
        equal(names(h).sorted(), ["answered", "long2", "mine", "named"])
    }),
    ("history: folders in which programs try things", {
        let h = Home(), r = h.real
        h.write("shop/.git/HEAD", "x"); h.write("shop/build/lane/.git", "gitdir: x"); h.write("shop/build/live/chat/.git/HEAD", "x"); h.write("build/kite/.git/HEAD", "x")
        let of = ["shop": true, "shop/door": true, "shop/build": false, "shop/build/try": false, "shop/build/live/chat": false, "shop/build/lane": true, "shop/build/lane/door": true, "shop/build/lane/build/x": false,
                  "shop/.claude/worktrees/gone": true, "build/kite": true, "build/none": true, "shop/builders": true]
        for (i, f) in of.keys.enumerated() { h.transcript("c\(i)", over(ago: Double(100 + i), ["cwd": r + "/" + f])) }
        // (The home of the tests is a folder for the moment itself.)
        check(r.hasPrefix("/private/")); equal(names(h), [])
        for (i, f) in of.keys.enumerated() { h.transcript("c\(i)", over(ago: Double(100 + i), ["cwd": "/System/Volumes/Data" + r + "/" + f])) }
        equal(Set(Hub(home: h.path).earlier().map { String($0.folder!.dropFirst(21 + r.count)) }), Set(of.filter(\.value).keys))
    }),
    ("history: the same conversation once, and not while it is open", {
        let h = Home(); var s = over("First.", ago: 5000, ["uuid": "same"]); h.transcript("a", s)
        s.user("More", after: 60); s.say("Second.", end: true); s.end(); h.transcript("b", s); h.transcript("c", over(ago: 9000))
        let hub = Hub(home: h.path); equal(hub.earlier().map(\.id), ["b", "c"])
        // Went on once more under another id, and that one is open.
        h.chat("d", s, status: "idle"); equal(hub.earlier().map(\.id), ["c"])
        h.chat("c", nil); equal(hub.earlier().map(\.id), []); equal(hub.earlier().count, 0)
        for f in h.files(".claude/sessions") { h.write(".claude/sessions/" + f, "{}") }
        equal(Hub(home: h.path).earlier().map(\.id), ["d", "c"])
    }),
    ("history: about twenty, the newest by what was said and not by the date of the file", {
        let h = Home()
        for i in 0..<30 { h.transcript("n\(i)", over(ago: Double(i) * 86_400 + 100)) }
        // Copied back from somewhere, or touched by a program.
        h.write(".claude/projects/-work-shop/old.jsonl", over(ago: 300 * 86_400).text); h.write(".claude/projects/-work-shop/mid.jsonl", over(ago: 2.5 * 86_400).text)
        try! FileManager.default.setAttributes([.modificationDate: noon + 900 * 86_400], ofItemAtPath: h.path + "/.claude/projects/-work-shop/old.jsonl")
        equal(names(h), ["n0", "n1", "n2", "mid"] + (3..<19).map { "n\($0)" })
        // More of them than there are rows: the search goes on behind them.
        for i in 0..<25 { h.transcript("t\(i)", over(ago: Double(400 + i) * 86_400)); try! FileManager.default.setAttributes([.modificationDate: noon + 86_400], ofItemAtPath: h.path + "/.claude/projects/-work-shop/t\(i).jsonl") }
        equal(names(h).prefix(5), ["n0", "n1", "n2", "mid", "n3"])
    }),
    ("history: broken, empty, cut off, from the future, or nothing at all", {
        let h = Home(); equal(Hub(home: h.path).earlier(), []); equal(Hub(home: h.path + "/nowhere").earlier(), [])
        let p = ".claude/projects/-work-shop/"; h.write(p + "empty.jsonl", ""); h.write(p + "broken.jsonl", "{broken\n\u{0}\n[]\n{}\nnull\n"); h.write(p + "bytes.jsonl", Data((0..<5000).map { UInt8($0 % 251) }))
        h.write(p + "folder.jsonl/x", "x"); symlink("/etc/hosts", h.path + "/" + p + "link.jsonl")
        let whole = over(ago: 500).text; h.write(p + "half.jsonl", String(whole.dropLast(40))); h.write(p + "torn.jsonl", String(over("Half.", ago: 400).text.dropFirst(30))); h.transcript("ahead", over(ago: -90_000)); h.transcript("soon", over(ago: -60))
        for t in ["\"durationMs\":-7", "\"durationMs\":1e300", "\"durationMs\":\"x\""] { h.write(p + "odd\(t.count).jsonl", over(ago: 600).text.replacingOccurrences(of: "\"durationMs\":5000", with: t)) }
        let hub = Hub(home: h.path), all = hub.earlier(); equal(all.map(\.id).filter { !$0.hasPrefix("odd") }, ["soon", "half"]); equal(Earlier.ago(all[0].at, now: noon), "just now"); check(all.allSatisfy { $0.seconds ?? 0 >= 0 })
        // What was from the future is there when its time has come.
        equal(hub.earlier(noon + 100_000).first?.id, "ahead"); equal(hub.earlier(noon).first?.id, "soon")
    }),
    ("history: only the new end of a log is counted, and only numbers are kept", {
        let h = Home(), p = ".claude/projects/-work-shop/a.jsonl"
        var s = over("Secret words.", ago: 8000, worked: 100); s.user("Second secret"); s.say("Yes.", end: true); s.end(milliseconds: 20_000); h.transcript("a", s)
        func hub() -> Hub { Hub(home: h.path, putsBack: true) }
        equal(hub().earlier()[0].seconds, 120)
        let j = h.read(kept)!; check(j.contains("\"a\"")); for word in ["ecret", "Paint", "Yes", "shop", h.path] { check(!j.contains(word), word) }
        equal((try FileManager.default.attributesOfItem(atPath: h.path + "/" + kept)[.posixPermissions]) as? Int, 0o600)
        // What stands before the last turn is not read again: a false number there stays, a new turn is added to it.
        h.write(kept, j.replacingOccurrences(of: "\"given\":100", with: "\"given\":1000")); check(h.read(kept) != j)
        equal(hub().earlier()[0].seconds, 120)
        s.user("Third"); s.say("Yes, too.", end: true); s.end(milliseconds: 3000)
        let f = FileHandle(forWritingAtPath: h.path + "/" + p)!; f.seekToEndOfFile(); f.write(Data(s.text.utf8.dropFirst(h.read(p)!.utf8.count))); try f.close()
        let e = hub().earlier()[0]; equal(e.seconds, 1023); equal(e.rounds.count, 3); equal(e.reply?.text, "Yes, too.")
        // Written anew under the same name, all of it counts.
        s.text = s.text.replacingOccurrences(of: "Secret words", with: "Other words, more of them"); s.user("Fourth"); s.say("Ok.", end: true); s.end(milliseconds: 1000); h.write(p, s.text); equal(hub().earlier()[0].seconds, 124)
        // The file of the app is broken, or there is nothing left to know about.
        for bad in ["", "{", "[]", #"{"a":{"inode":1}}"#] { h.write(kept, bad); equal(hub().earlier()[0].seconds, 124) }
        for bad in ["[1]", "[]", "[1,1e300]"] { h.write(kept, h.read(kept)!.replacingOccurrences(of: "\"rounds\":[[", with: "\"rounds\":[\(bad),[")); check(h.read(kept)!.contains(bad)); equal(hub().earlier()[0].rounds.count, 4) }
        try FileManager.default.removeItem(atPath: h.path + "/" + p); equal(hub().earlier(), []); equal(h.read(kept), "{}")
        // Without the right to write it writes nothing.
        let q = Home(); q.transcript("a", s); equal(Hub(home: q.path).earlier().count, 1); equal(q.files(".local"), [])
    }),
    ("history: how long a chat worked", {
        // Waiting for the user is not in the number that the log gives, but it is on the line.
        let h = Home(); var s = Script(at: noon - 9000)
        s.user("Go", ["uuid": "u"]); s.clock += 800; s.say("Done.", end: true); s.end(milliseconds: 186_000)
        // A second word of the same turn, one that was stopped, and one that Claude Code did not end.
        s.clock += 10; s.say("One more thing.", end: true); s.end(milliseconds: 4000); s.user("Go on", after: 100); s.clock += 500; s.user("[Request interrupted by user]", source: "system"); s.user("Again", after: 100); s.call("c", "Bash", ["command": "ls"])
        h.transcript("a", s); let e = Hub(home: h.path).earlier()[0]; equal(e.seconds, 190); equal(e.rounds.map { Int($0.to!.timeIntervalSince($0.from).rounded()) }, [801, 4, 501])
        // The Claude app gives no such number: from the first words to the end.
        var t = Script(at: noon - 500); t.user("Go", ["uuid": "v"]); t.clock += 29; t.say("Done.", end: true); t.user("Go", after: 50); t.clock += 9; t.say("Done.", end: true); h.transcript("b", t); equal(Hub(home: h.path).earlier()[0].seconds, 40)
        // How long one took that the user stopped is not known, nor one without a number in a log that has them.
        t.user("Go", after: 50); t.clock += 300; t.user("[Request interrupted by user]", source: "system"); h.transcript("b", t); equal(Hub(home: h.path).earlier()[0].seconds, 40)
        t.user("Go"); t.say("Done.", end: true); t.end(milliseconds: 7000); h.transcript("b", t); equal(Hub(home: h.path).earlier()[0].seconds, 7)
        // A clock that was put back in the middle of a turn.
        var u = Script(at: noon - 300); u.user("Go", ["uuid": "w"]); u.clock -= 7200; u.say("Done.", end: true); u.user("Go"); u.clock += 7250; u.say("Done.", end: true); h.transcript("c", u); let c = Hub(home: h.path).earlier().first { $0.id == "c" }!
        equal(c.seconds, 7251); check(c.rounds.allSatisfy { $0.from <= $0.to! })
        // Many turns: the last forty of them for the line, all of them in the number.
        var m = Script(at: noon - 5000); for i in 0..<60 { m.user("Go", ["uuid": "m\(i)"]); m.say("Done.", end: true); m.end(milliseconds: 1000) }; h.transcript("m", m); let d = Hub(home: h.path).earlier().first { $0.id == "m" }!; equal(d.rounds.count, 40); equal(d.seconds, 60)
    }),
    ("history: nobody waits for it, and it does not look again while nothing changed", {
        let h = Home(); h.transcript("a", over(ago: 100)); let hub = Hub(home: h.path); _ = hub.hasChanged()
        // The first answer comes without it, and then there is news.
        var e = hub.read(now: noon).earlier; let t = Date(); while e == nil, Date().timeIntervalSince(t) < 5 { if hub.hasChanged() { e = hub.read(now: noon).earlier }; usleep(2000) }
        equal(e?.map(\.id), ["a"]); usleep(100_000); _ = hub.read(now: noon); equal(hub.hasChanged(), false)
        // A new one is seen within a minute, or at once when a chat closed, or the clock was put back.
        h.transcript("b", over(ago: 50)); equal(hub.earlier(noon + 50).map(\.id), ["a"]); equal(hub.earlier(noon + 61).map(\.id), ["b", "a"])
        h.transcript("c", over(ago: 20)); equal(hub.earlier(noon + 30).map(\.id), ["c", "b", "a"])
        // One that went on is read again.
        h.transcript("a", over("And red.", ago: 10)); equal(hub.earlier(noon + 100).first?.reply?.text, "And red.")
        // Another day needs none of it.
        equal(hub.read(day: "2026-06-16", now: noon + 500).earlier, nil)
    }),
]
