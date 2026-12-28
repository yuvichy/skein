import Foundation
import HubCore

// What comes next only autopilot itself says, in its state.json. These tests give the app that file, and run the
// real program, which is off and has a stand-in for `claude` that can start nothing, in a scratch home beside it.
private let enginePath = ProcessInfo.processInfo.environment["AUTOPILOT_ENGINE"] ?? NSHomeDirectory() + "/.local/bin/autopilot"
private let list = ".claude/autopilot/queue.md", state = ".claude/autopilot/state.json"

private extension Home {
    /// Git repositories where Claude is trusted, and a complete config.
    func engine(_ folders: [String]) {
        for f in folders { run(["init", "-q", path + "/" + f], "/usr/bin/git"); age(f + "/.git/HEAD", 3600); age(f + "/.git", 3600) }
        write(".claude.json", json: ["projects": Dictionary(uniqueKeysWithValues: folders.map { (real + "/" + $0, ["hasTrustDialogAccepted": true]) })])
        write(".claude/autopilot/config.json", json: ["owners": [String: Any](), "pause_whenever_you_use_claude": false, "max_usage_percent": 85, "max_launches_per_day": 20, "countdown_seconds": 300,
                                                       "week_percent_per_item": 6, "model": "opus", "effort": "high", "guards": "~/.claude/autopilot/guards", "git_hooks": "~/.config/git/hooks"])
        write("claude", "#!/bin/sh\ncase \"$1\" in auth) echo '{\"loggedIn\": true}' ;; agents) echo '[]' ;; *) echo started >> \"$HOME/started\"; exit 1 ;; esac\n")
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path + "/claude")
        try! FileManager.default.createDirectory(atPath: path + "/.claude/projects", withIntermediateDirectories: true)
        write(state, json: ["enabled": false])
    }

    func python(_ arguments: [String]) -> String {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/python3"); p.arguments = arguments
        // With AUTOPILOT_HOME and no AUTOPILOT_BIN_DIR it shows no notification and keeps no Mac awake.
        p.environment = ["HOME": real, "PATH": "/usr/bin:/bin", "AUTOPILOT_HOME": real + "/.claude/autopilot", "AUTOPILOT_CLAUDE_BIN": real + "/claude", "AUTOPILOT_NET": "1",
                         "AUTOPILOT_NO_KICKSTART": "1", "PYTHONDONTWRITEBYTECODE": "1"]
        (p.standardOutput, p.standardError) = (out, out)
        try! p.run()
        let o = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: o, as: UTF8.self)
    }

    /// How autopilot itself takes lists apart.
    func asked(_ lists: [String]) -> [[String: [String]]] {
        write("lists.json", json: lists)
        write(list, "")
        write("ask.py", """
        import importlib.machinery, importlib.util, json, sys
        loader = importlib.machinery.SourceFileLoader("engine", sys.argv[1])
        e = importlib.util.module_from_spec(importlib.util.spec_from_loader("engine", loader)); loader.exec_module(e)
        out = []
        for text in json.load(open(sys.argv[2])):
            open(e.QUEUE, "w", newline="").write(text)
            open_, skipped, wrong = e.parse_queue()
            out.append({"folder": [w for w in open_ if e.tagged_path(w)], "none": [w for w in open_ if not e.tagged_path(w)], "skipped": skipped})
        print(json.dumps(out))
        """)
        let answers = python(["-I", path + "/ask.py", enginePath, path + "/lists.json"])
        guard let its = (try? JSONSerialization.jsonObject(with: Data(answers.utf8))) as? [[String: [String]]] else { check(false, String(answers.suffix(500))); return [] }
        return its
    }

    func states() -> [String] { Hub(home: path).read().ideas.items.map { "\($0.title) \($0.state)" + ($0.because.map { ": " + $0 } ?? "") } }
    func unknown() -> String? { Hub(home: path).read().ideas.nextUnknown }
}

private struct Dice { var n: UInt64; mutating func next(_ k: Int) -> Int { n = n &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Int((n >> 33) % UInt64(k)) } }

private let without: [Test] = [("without autopilot", { print("not compared with autopilot: it is not on this Mac") })]
let engineTests = wordTests + (FileManager.default.fileExists(atPath: enginePath) ? programTests : without)

private let wordTests: [Test] = [
    ("next: only what autopilot says, and why the others wait", {
        let h = Home(), text = "- [ ] one. It flies. @~/x\n- [ ] two @~/x\n- [ ] three @~/x\n"
        h.write(list, text); h.age(list, 60)
        h.looked(next: "two @~/x", waits: ["one. It flies. @~/x": "Shop works there"])
        equal(h.states(), ["Two next", "One ready: Shop works there", "Three ready"]); equal(h.unknown(), nil)
        // The words that `autopilot run "ITEM"` needs.
        equal(Hub(home: h.path).read().ideas.items.map(\.item), ["two @~/x", "one. It flies. @~/x", "three @~/x"])
        // Nothing can start: known, and none is next.
        h.looked(waits: ["one. It flies. @~/x": "a", "two @~/x": "its share is used up", "three @~/x": "b"]); equal(h.states(), ["One ready: a", "Two ready: its share is used up", "Three ready: b"]); equal(h.unknown(), nil)
        // The one at work has no reason and is not next.
        h.looked(waits: ["two @~/x": "a", "three @~/x": "b"], 0, ["session": ["item": "one. It flies. @~/x"]]); equal(h.states()[0], "One ready"); equal(h.unknown(), nil); check(Hub(home: h.path).read().autopilot.ideaId != nil)
        // It cannot see: that is not "nothing to do".
        h.looked(0, ["problem": "config.json: missing"]); check(h.unknown()?.contains("cannot see what comes next: config.json: missing") == true, "\(String(describing: h.unknown()))")
        h.looked(next: "two @~/x", 0, ["problem": ""]); equal(h.unknown(), nil)
        // Another one without a reason: it has just started one, and did not look again yet.
        h.looked(waits: ["two @~/x": "its share is used up"]); equal(h.states(), ["One ready", "Two ready: its share is used up", "Three ready"]); check(h.unknown()?.contains("not said yet") == true)
        h.write(list, "- [ ] one #hold @~/x\n- [ ] two #rough #hold\n- [ ] three #needs-user\n"); h.age(list, 60); h.looked(); equal(h.unknown(), nil)
        // What an item used is kept until the week is over, also if it is done or gone.
        h.looked(next: "one @~/x", 0, ["shares": ["gone @~/x": ["used_percent": 7, "limit_percent": 6]]]); equal(Hub(home: h.path).read().problems, [])
        // Two items with the same words, one that is gone, and one that is held by now.
        h.write(list, "- [ ] two @~/x\n- [ ] two @~/x\n"); h.age(list, 60); h.looked(next: "two @~/x"); equal(h.states(), ["Two next", "Two ready"])
        for item in ["- [ ] four @~/x\n", "- [ ] two #hold @~/x\n", "- [ ] #merge two @~/x\n", "- [ ] two\n"] { h.write(list, item); h.age(list, 60); h.looked(next: String(item.dropFirst(6).dropLast())); check(item.contains("four") || !h.states().contains { $0.contains("next") }, item) }
    }),
    ("next: if the list is newer than autopilot's last look, or that is long ago, nobody knows", {
        let h = Home(), more: [String: Any] = ["shares": ["one @~/x": ["used_percent": 2, "limit_percent": 6]]]
        h.write(list, "- [ ] one @~/x\n- [ ] two @~/x\n")
        func nothing(_ why: String, line: Int = #line) {
            equal(h.states(), ["One ready", "Two ready"], line: line); check(h.unknown()?.contains(why) == true, "\(String(describing: h.unknown()))", line: line)
        }
        h.age(list, 60); h.looked(next: "two @~/x", waits: ["one @~/x": "x"], 90, more); nothing("the list changed")
        // How much an idea has used stays true.
        equal(Hub(home: h.path).read().ideas.items[0].share?.usedPercent, 2)
        h.age(list, 5000); h.looked(next: "two @~/x", 1000); nothing("looked at the list last at"); h.looked(next: "two @~/x", 600); equal(h.unknown(), nil)
        // Autopilot before it said so, and one that never ran.
        h.write(state, json: ["enabled": false, "last_tick": Date().timeIntervalSince1970]); nothing("not said yet"); h.write(state, "{"); nothing("not said yet")
        unlink(h.path + "/" + state); nothing("not said yet")
        // It goes old while somebody looks on.
        let hub = Hub(home: h.path); h.looked(next: "two @~/x"); equal(hub.read().ideas.items[0].state, .next); equal(hub.read(now: Date() + 1000).ideas.items[0].state, .ready)
    }),
]

private let programTests: [Test] = [
    ("next: the word of the real program is understood", {
        let h = Home()
        h.engine(["shop", "kite"])
        h.write(list, "- [ ] one @~/shopp\n- [ ] two #hold @~/kite\n- [ ] three  words @~/kite\n- [ ] four @~/shop\n"); h.age(list, 60)
        let out = h.python(["-I", enginePath, "tick"])
        guard h.read(state)!.contains("\"problem\"") else { return print("not compared with autopilot: the one on this Mac does not say yet what comes next") }
        equal(h.unknown(), nil)
        let all = h.states(); equal(all.count, 4); equal(all.first, "Three words next"); equal(Hub(home: h.path).read().ideas.items[0].item, "three  words @~/kite"); check(all.count == 4 && all[1].hasPrefix("One ready: needs a repo") && all[2] == "Four ready" && all[3] == "Two held: on hold", "\(all) \(out)")
        // It cannot see.
        for (path, broken, why) in [(".claude/autopilot/config.json", "{", "config.json"), ("claude", "#!/bin/sh\nexit 1\n", "session list")] {
            let whole = h.read(path)!; h.write(path, broken); _ = h.python(["-I", enginePath, "tick"]); check(h.unknown()?.contains(why) == true, "\(String(describing: h.unknown()))"); check(!h.states().contains { $0.contains("next") }); h.write(path, whole)
        }
        equal(h.files("").contains("started"), false)
    }),
    ("next: a thousand lists by chance are read the way autopilot reads them", {
        let h = Home()
        let words = ["w1", "w2", "w3", "w4 (user, 2026-01-02: \"x\")", "w5", "ü", "e\u{301}", "#merge w6", "##merge w7", "w8 #merge x"]
        let tags = ["", "", "", "", "", "", "", "", "", "", "", "", "", "", " #hold", " #rough", " ##hold", " #Hold\u{301}", " #from:2999-01-01", " #from:2020-01-01", " #from:2020-1-1", " #from", " #fromage", " #FROM:2020-01-01x", " #from:2999-01-011", " #needs-user", "#blocked", " x#hold", " #ho ld", " #from:٢٠٢٠-٠١-٠١"]
        let folders = ["", " @~/shop", " @~/shop", " @~/shop", " @~/kite", " @~/none", " @\"~/my shop\"", " @~/shop @~/none", " x@~/shop", " @\"~/shop", " @~/shop\u{301}", "\u{A0}@~/shop", " @\u{301}~/shop", " @/", "\t@~/shop/.git", " @~/shop."]
        let starts = ["- [ ] ", "- [ ] ", "- [ ] ", "* [ ] ", "  - [ ] ", "- [x] ", "- [X] ", "-  [ ] ", "- [ ]", "\u{A0}- [ ] ", "\u{FEFF}- [ ] ", "- [ ]\u{301} ", "+ [ ] ", "\t* [ ]  "]
        let others = ["", "## Ideas", " # x", "<!--", "-->", "<!-- x -->", "--> <!--", "<!--\u{301}", "--\u{301}>", "  a note", "  > words"], ends = ["\n", "\n", "\n", "\r\n", "\r", "\u{2028}", "\u{0B}", "\u{85}", "\u{1C}", "\u{1F}", "\n\r"]
        var d = Dice(n: 20_261_225), lists: [String] = []
        for _ in 0..<1000 {
            lists.append((0..<(1 + d.next(6))).map { _ in (d.next(4) == 0 ? others[d.next(others.count)] : starts[d.next(starts.count)] + words[d.next(words.count)] + tags[d.next(tags.count)] + folders[d.next(folders.count)] + tags[d.next(tags.count)]) + ends[d.next(ends.count)] }.joined())
        }
        let its = h.asked(lists)
        equal(its.count, lists.count)
        var open = 0
        for (text, a) in zip(lists, its) {
            h.write(list, text)
            let all = Hub(home: h.path).read().ideas.items
            // An item whose day is still to come is on neither list of autopilot.
            func items(_ of: (Idea) -> Bool) -> [String] { all.filter { $0.notBefore == nil && of($0) }.map(\.item).sorted() }
            equal(items { $0.state == .ready }, a["folder"]!.sorted()); equal(items { $0.because == "has no folder yet" }, a["none"]!.filter { !$0.isEmpty }.sorted())
            equal(items { $0.state != .ready && $0.because != "has no folder yet" }, a["skipped"]!.sorted())
            open += a["folder"]!.count
        }
        check(open > 200, "only \(open) items could start")
    }),
    ("next: whatever the new words of an idea are, autopilot takes it for the same", {
        let h = Home(), pieces = ["kite", " ", "\n", "\u{2028}", "\r", "- [ ] ", "* [x] ", "#hold", "#rough", "#needs-user", "#blocked", "#from:2020-01-01", "#from:2999-01-01", "#merge ", "##", "@", "@~/shop", "@/", "@\"~/my shop\"", "\"", "<!--", "-->", ". ", ": ", " (", ") ", "\u{301}", "\u{A0}", "# ", "> ", "DONE 2026-01-01", "\u{0}"]
        let items = ["w @~/shop", "w #rough #hold @~/kite", "w #hold", "w", "#blocked w @~/shop #from:2020-01-01", "w #from:2999-01-01 @~/shop", "w #needs-user"]
        var d = Dice(n: 5), before: [String] = [], after: [String] = []
        while after.count < 400 {
            let text = "- [ ] \(items[d.next(items.count)])\n  > said\n- [ ] other @~/shop\n"; h.write(list, text)
            // Without it a list that is much shorter than the last one is no reason to wait.
            unlink(h.path + "/.claude/autopilot/queue-journal.jsonl")
            func some() -> String { (0..<(1 + d.next(6))).map { _ in pieces[d.next(pieces.count)] }.joined() }
            do { try QueueWriter(home: h.path).reword(Hub(home: h.path).read().ideas.items.first { !$0.words.isEmpty }!.id, title: some(), text: some()) } catch QueueWriter.Refusal.notAllowed(let why) { equal(why, "it needs a title"); continue }
            before.append(text); after.append(h.read(list)!)
        }
        for (n, (a, b)) in zip(h.asked(before), h.asked(after)).enumerated() {
            for kind in ["folder", "none", "skipped"] { equal(a[kind]!.count, b[kind]!.count) }
            equal(a["folder"]!.map { $0.components(separatedBy: " @").last }, b["folder"]!.map { $0.components(separatedBy: " @").last }); check(after[n].contains("  > said\n"))
        }
    }),
]
