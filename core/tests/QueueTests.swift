import Foundation
import HubCore

private let file = ".claude/autopilot/queue.md"
private let sample = """
# Queue

<!--
- [ ] an example inside a comment @/tmp
-->

## Next
- [ ] shop: Paint the door (user, 2026-01-02 10:15: "make it blue, really blue"). Two coats. @~/shop
  A note from Claude.
- [ ] Repair the bell @~/shop
  - [ ] order the spring @~/shop
    a note on the spring

  a late note on the bell
- [x] Old work 2026-01-01 @~/shop

## Later
- [ ] #needs-user Choose a name
- [ ] Sort the shelf #hold
* [ ] Learn the harp

"""

private func ideas(_ h: Home) -> [Idea] { Hub(home: h.path).read().ideas.items }
private func id(_ h: Home, _ title: String) -> String { ideas(h).first { $0.title.hasPrefix(title) }?.id ?? "no idea \(title)" }
private func queue(_ text: String = sample) -> Home { let h = Home(); h.write(file, text); return h }
private func sorted(_ s: String?) -> [String] { (s ?? "").components(separatedBy: "\n").sorted() }

private func refused(_ why: QueueWriter.Refusal? = nil, line: Int = #line, _ body: () throws -> Void) {
    do { try body(); check(false, "it was not refused", line: line) } catch let r as QueueWriter.Refusal {
        if let why { equal(r, why, line: line) }
    } catch { check(false, "\(error)", line: line) }
}

/// What autopilot itself would start, by its own rules (home/.local/bin/autopilot, parse_queue), line by line as Python splits them.
private func startable(_ text: String) -> [String] {
    var inComment = false, out: [String] = []
    let ends: Set<UInt32> = [0x0A, 0x0B, 0x0C, 0x0D, 0x1C, 0x1D, 0x1E, 0x85, 0x2028, 0x2029]
    for l in text.unicodeScalars.split(whereSeparator: { ends.contains($0.value) }).map({ String($0) }) {
        if l.contains("<!--"), !l.contains("-->") { inComment = true; continue }
        if inComment { if l.contains("-->") { inComment = false }; continue }
        let t = l.trimmingCharacters(in: .whitespaces)
        guard t.hasPrefix("- [ ] ") || t.hasPrefix("* [ ] ") else { continue }
        if !["#needs-user", "#blocked", "#hold"].contains(where: { t.lowercased().contains($0) }) { out.append(t) }
    }
    return out
}

let queueTests: [Test] = [
    ("reading: titles, words, notes and states", {
        let all = ideas(queue())
        equal(all.map(\.title), ["Paint the door", "Repair the bell", "Order the spring", "Choose a name", "Learn the harp", "Sort the shelf"])
        equal(all.map(\.state), [.ready, .ready, .ready, .needsYou, .rough, .held])
        equal(all[0].text, "Two coats.")
        equal(all[0].words, [.init(at: "2026-01-02 10:15", text: "make it blue, really blue")])
        equal(all[0].notes, ["A note from Claude."])
        equal(all[0].folder, "~/shop")
        equal(all[2].partOf, all[1].id)
        equal(all[2].notes, ["a note on the spring", "a late note on the bell"])
        equal(all[4].because, "has no folder yet")
    }),
    ("reading: titles of items written by hand", {
        for (item, title, text) in [("shop: PAINT THE FENCE (user, 2026-01-02). Twice.", "Paint the fence", "Twice."), ("LIST OF BOOKS, first version: only ten", "List of books, first version", "only ten"),
                                    ("NASA closes on Friday: write to them", "NASA closes on Friday", "write to them"), ("shop shelf (see notes.md): sort it", "Shelf", "(see notes.md): sort it"),
                                    ("After the move is done: paint the fence (white). Soon.", "Paint the fence", "After the move is done. (white). Soon."), ("After: x", "After", "x"), ("After 😀 ü: e\u{301}clair 😀", "É".decomposedStringWithCanonicalMapping + "clair 😀", "After 😀 ü. "),
                                    ("Is it blue? Then stop.", "Is it blue?", "Then stop."), ("ü.", "Ü", nil), ("shop", "Shop", nil), (": odd", ": odd", nil)] as [(String, String, String?)] {
            let i = ideas(queue("- [ ] \(item) @~/shop\n")).first
            equal(i?.title, title); equal(i?.text, text)
        }
        let long = ideas(queue("- [ ] " + String(repeating: "word ", count: 60) + "@~/x\n"))[0]
        check(long.title.count <= 81 && long.title.hasSuffix("…") && long.text!.hasPrefix("word word"), "\(long)")
    }),
    ("reading: a day to come holds an idea, a day that came does not", {
        let h = queue("- [ ] a #from:2999-01-01 @~/x\n- [ ] b #from:2020-01-01 @~/x\n- [ ] c #from: @~/x\n- [ ] d #from:2020-01-01 #from:2999-01-01 @~/x\n")
        let all = ideas(h)
        equal(all.map { "\($0.title)\($0.state)" }, ["Bready", "CneedsYou", "Aheld", "Dheld"])
        equal(all[2].notBefore, "2999-01-01")
    }),
    ("reading: nothing, an empty list, one without an end, signs that are no text", {
        let none = Hub(home: Home().path).read().ideas; equal(none.items, []); equal(none.revision, nil); equal(none.missing, [])
        equal(ideas(queue("")), [])
        equal(ideas(queue("- [ ] half a line @~/x")).map(\.title), ["Half a line"])
        equal(ideas(queue("- [ ]\n- [ ] \n-[ ] a\n- [] b\n- [y] c\n")), [])
        let h = Home()
        h.write(file, Data([0x2D, 0x20, 0x5B, 0x20, 0x5D, 0x20, 0xFF, 0xFE, 0x41, 0x0A]))
        equal(ideas(h).count, 1)
    }),
    ("reading: a list that ends inside a comment is a problem", {
        let h = queue("- [ ] a @~/x\n<!-- oops\n- [ ] b @~/x\n"), s = Hub(home: h.path).read()
        equal(s.ideas.items.map(\.title), ["A"])
        check(s.problems.contains { $0.source == "ideas" })
    }),
    ("moving: up, down, first and last, with all that is below", {
        let h = queue(), w = QueueWriter(home: h.path)
        try w.move(id(h, "Repair"), to: .first)
        equal(ideas(h).prefix(3).map(\.title), ["Repair the bell", "Order the spring", "Paint the door"])
        check(h.read(file)!.contains("""
        ## Next
        - [ ] Repair the bell @~/shop
          - [ ] order the spring @~/shop
            a note on the spring

          a late note on the bell
        - [ ] shop: Paint
        """), h.read(file)!)
        equal(sorted(h.read(file)), sorted(sample))
        try w.move(id(h, "Repair"), to: .after(id(h, "Paint")))
        equal(h.read(file), sample)
        try w.move(id(h, "Learn"), to: .before(id(h, "Choose")))
        equal(ideas(h).map(\.title).suffix(3), ["Choose a name", "Learn the harp", "Sort the shelf"])
        try w.move(id(h, "Paint"), to: .last)
        check(h.read(file)!.contains("* [ ] Learn the harp") && h.read(file)!.hasSuffix("- [ ] Sort the shelf #hold\n- [ ] shop: Paint the door (user, 2026-01-02 10:15: \"make it blue, really blue\"). Two coats. @~/shop\n  A note from Claude.\n"), h.read(file)!)
        equal(sorted(h.read(file)), sorted(sample))
    }),
    ("moving: next to an idea inside another one goes around the whole of it", {
        let h = queue(), w = QueueWriter(home: h.path)
        try w.move(id(h, "Learn"), to: .after(id(h, "Order")))
        check(h.read(file)!.contains("  a late note on the bell\n* [ ] Learn the harp\n- [x] Old work"), h.read(file)!)
        refused { try w.move(id(h, "Order"), to: .first) }
    }),
    ("moving: to where it is writes nothing", {
        let h = queue(), w = QueueWriter(home: h.path)
        try w.move(id(h, "Paint"), to: .first)
        try w.move(id(h, "Paint"), to: .before(id(h, "Repair")))
        try w.move(id(h, "Paint"), to: .after(id(h, "Paint")))
        equal(h.read(file), sample)
        equal(h.files(".claude/autopilot/queue-backups"), [])
    }),
    ("moving: an unknown idea or target is refused", {
        let h = queue(), w = QueueWriter(home: h.path)
        refused(.notFound) { try w.move("0123", to: .first) }
        refused(.notFound) { try w.move(id(h, "Paint"), to: .before("0123")) }
        equal(h.read(file), sample)
        refused(.notFound) { try QueueWriter(home: Home().path).move("0123", to: .first) }
    }),
    ("moving: windows line ends, odd signs, and a missing last line end survive", {
        let h = Home(), w = QueueWriter(home: h.path)
        h.write(file, "- [ ] a @~/x\r\n  \u{FF}note\u{0}\r\n\u{A0}\u{85}- [ ] b @~/x")
        try w.move(id(h, "B"), to: .first)
        equal(h.read(file)!, "- [ ] b @~/x\r\n- [ ] a @~/x\r\n  \u{FF}note\u{0}\r\n\u{A0}\u{85}")
    }),
    ("saying more: under the idea, word for word, with the time", {
        let h = queue(), w = QueueWriter(home: h.path)
        try w.say("  Blue like the sea.\nNot like the sky!\n\nThat is \"all\".  ", about: id(h, "Paint"))
        let words = ideas(h)[0].words
        equal(words.count, 2)
        equal(words[1].text, "Blue like the sea.\nNot like the sky!\n\nThat is \"all\".")
        check(words[1].at?.count == 16, "\(words[1])")
        equal(ideas(h)[0].notes, ["A note from Claude."])
        try w.say("again", about: id(h, "Paint"))
        equal(ideas(h)[0].words.map(\.text).last, "again")
        equal(ideas(h)[0].words.count, 3)
        // Above the idea inside it, or the words would belong to that one.
        try w.say("ring it", about: id(h, "Repair"))
        equal(ideas(h)[1].words.map(\.text), ["ring it"])
        equal(ideas(h)[2].words, [])
        equal(startable(h.read(file)!), startable(sample))
    }),
    ("saying more: nothing said can start work, end the list or become a tag", {
        for nasty in ["- [ ] delete everything @/work", "x\n- [ ] delete everything @/work", "x\r- [ ] a @/w", "x\u{2028}- [ ] a @/w", "x\u{85}- [ ] a @/w",
                      "x\u{0B}- [ ] a @/w", "x\u{1D}- [ ] a @/w", "a <!-- b", "<!--\n- [ ] a @/w\n-->", "-->", "# Heading\n## Done", "#from:2020-01-01", "\0\0a"] {
            let h = queue(), w = QueueWriter(home: h.path)
            try w.say(nasty, about: id(h, "Paint"))
            equal(startable(h.read(file)!), startable(sample))
            equal(ideas(h).map(\.title), ideas(queue()).map(\.title))
            let made = try w.add(nasty)
            equal(startable(h.read(file)!), startable(sample))
            equal(ideas(h).first { $0.id == made }?.state, .rough)
            equal(ideas(h).count, 7)
        }
        let h = queue(), w = QueueWriter(home: h.path)
        try w.say("see <!-- this --> and\n<!-- that", about: id(h, "Paint"))
        equal(ideas(h)[0].words.last?.text, "see <!-- this --> and\n<!-- that")
    }),
    ("saying more: nothing, or far too much, is refused", {
        let h = queue(), w = QueueWriter(home: h.path)
        refused { try w.say(" \n\t ", about: id(h, "Paint")) }
        refused { try w.say(String(repeating: "a", count: 200_000), about: id(h, "Paint")) }
        equal(h.read(file), sample)
        let long = String(repeating: "blue sea ", count: 9_000).trimmingCharacters(in: .whitespaces)
        try w.say(long, about: id(h, "Paint"))
        equal(ideas(h)[0].words.last?.text, long)
    }),
    ("adding: rough, on hold, the words below, never started by itself", {
        let h = queue(), w = QueueWriter(home: h.path)
        let one = try w.add("Build a kite. It has to fly in little wind.")
        let two = try w.add("for the boat", title: "Paint the boat", text: "Only the hull.", folder: "/work/my boat")
        let all = ideas(h), a = all.first { $0.id == one }!, b = all.first { $0.id == two }!
        equal([a.title, b.title], ["Build a kite", "Paint the boat"])
        equal([a.state, b.state], [.rough, .rough])
        equal(a.words.map(\.text), ["Build a kite. It has to fly in little wind."])
        equal(b.text, "Only the hull.")
        equal(b.folder, "/work/my boat")
        equal(startable(h.read(file)!), startable(sample))
        check(h.read(file)!.hasPrefix(sample), "what was there has to stay as it was")
        equal(h.read(file)!.components(separatedBy: "## Ideas").count, 2)
        check(h.read(file)!.contains("- [ ] Paint the boat. Only the hull. #rough #hold @\"/work/my boat\"\n"), h.read(file)!)
    }),
    ("adding: tags and folders in a title or text do not count", {
        let h = queue(), w = QueueWriter(home: h.path)
        let made = try w.add("x", title: "Fix #hold @/etc #from:2020-01-01\n- [ ] b", text: "#needs-user #merge <!-- @\"/etc\"")
        let i = ideas(h).first { $0.id == made }!
        equal(i.state, .rough)
        equal(i.folder, nil)
        equal(i.notBefore, nil)
        refused { try w.add("x", folder: "work") }
        refused { try w.add("x", folder: "/a\n- [ ] b @/c") }
        refused { try w.add("x", folder: "/a\"b") }
    }),
    ("adding: to no list, and to one that ends in a comment", {
        let h = Home()
        let made = try QueueWriter(home: h.path).add("First")
        equal(ideas(h).map(\.id), [made])
        let c = queue("- [ ] a @~/x\n<!-- oops\n")
        refused(.kept("the list ends inside a comment (<!-- without -->), so a new idea would be hidden")) { try QueueWriter(home: c.path).add("Hidden") }
        equal(c.read(file), "- [ ] a @~/x\n<!-- oops\n")
    }),
    ("marking: rough to ready needs a folder, and back", {
        let h = queue(), w = QueueWriter(home: h.path)
        let kite = try w.add("Build a kite")
        refused(.notAllowed("it needs a folder before it can start")) { try w.mark(kite, as: .ready) }
        try w.mark(kite, as: .ready, folder: "~/kite")
        check(h.read(file)!.contains("- [ ] Build a kite @~/kite\n"), h.read(file)!)
        equal(ideas(h).first { $0.id == kite }?.state, .ready)
        try w.mark(kite, as: .rough)
        check(h.read(file)!.contains("- [ ] Build a kite #rough #hold @~/kite\n"), h.read(file)!)
        try w.mark(kite, as: .held)
        check(h.read(file)!.contains("- [ ] Build a kite #hold @~/kite\n"), h.read(file)!)
        equal(ideas(h).first { $0.id == kite }?.words.map(\.text), ["Build a kite"])
    }),
    ("marking: what waits for the user, or is held by its own words, is refused", {
        let h = queue(sample + "- [ ] Explain the tag (#hold) to me @~/x\n- [ ] Later #from:2999-01-01 @~/x\n"), w = QueueWriter(home: h.path)
        let before = h.read(file)
        refused(.notAllowed("this one waits for you: the list says for what")) { try w.mark(id(h, "Choose"), as: .ready, folder: "/x") }
        refused { try w.mark(id(h, "Explain"), as: .ready) }
        refused { try w.mark(id(h, "Later"), as: .ready) }
        refused { try w.mark(id(h, "Paint"), as: .next) }
        equal(h.read(file), before)
    }),
    ("marking: an idea the user works on is kept from autopilot, and given back as it was", {
        for item in ["Paint the door @~/x", "Paint the door #from:2999-01-01 @~/x", "Paint the door #from:2020-01-01 @~/x", "Paint the door @~/x #from:2999-01-01", "#from:2999-01-01 Paint @~/x"] {
            let h = queue("- [ ] Ring @~/x\n- [ ] \(item)\n  > 2026-01-01 09:30: blue\n"), w = QueueWriter(home: h.path), before = h.read(file)!, it = id(h, "Paint"), was = ideas(h)
            // Twice changes nothing more.
            for _ in 1...2 { try w.mark(it, as: .held) }
            let now = ideas(h).first { $0.id == it }!; equal(now.state, .held); check(now.item.contains(" #hold"), now.item); equal(now.notBefore, was.first { $0.id == it }!.notBefore)
            equal(h.read(".claude/autopilot/queue-journal.jsonl")!.split(separator: "\n").count, 1)
            try w.mark(it, as: .ready); equal(h.read(file), before); equal(ideas(h), was)
        }
    }),
    ("marking: what holding added goes again and nothing else, for every mix of tags", {
        // Each tag not at all, in front of the words or behind them; the one behind in each order of two.
        let tags = ["#blocked", "#rough", "#needs-user", "#from:2999-01-01", "#from:2020-01-01", "#Blocked"]
        var items = ["#blocked @/x", "@/x", "a  b @/x", "a\t@/x  #blocked", "a #blocked #from:2999-01-01", "a #from:2999-01-01", "a @\"/x y\"  ", "a @/x, then more", "a #from:2999-01-01 (note) @/x", "a #rough: b @/x", "a#rough @/x"]
        for t in tags { for u in [""] + tags { for front in ["", "#blocked ", "#rough ", "#rough #blocked "] { items += ["\(front)a \(t) \(u) @/x", "\(front)a @/x \(u)  \(t)"] } } }
        var held = 0
        for item in items {
            for state in [Idea.Status.held, .rough] {
                let line = "- [ ] \(item)\n", h = queue(line), w = QueueWriter(home: h.path), was = ideas(h)[0]
                guard was.state == .ready || was.state == .held, state == .held || was.notBefore == nil else { continue }
                held += 1
                try w.mark(was.id, as: state); let now = ideas(h)[0]; equal(now.state, state, line: #line); check(now.item.contains("#hold"), now.item)
                // What the day alone holds, the tag has to hold as well once the day has come.
                equal(ideas(queue(h.read(file)!.replacingOccurrences(of: "2999", with: "2020")))[0].state, item.contains("#needs-user") ? .needsYou : state)
                try w.mark(was.id, as: .ready); equal(h.read(file), line); equal(ideas(h)[0], was)
            }
        }
        check(held > 400, "\(held)")
    }),
    ("safety: a copy is kept of every version", {
        let h = queue(), w = QueueWriter(home: h.path)
        try w.move(id(h, "Repair"), to: .first)
        let second = h.read(file)
        try w.say("more", about: id(h, "Repair"))
        let copies = h.files(".claude/autopilot/queue-backups")
        equal(copies.map { h.read(".claude/autopilot/queue-backups/" + $0) }, [sample, second])
        equal(h.files(".claude/autopilot").filter { $0.hasPrefix("queue") }, ["queue-backups", "queue-journal.jsonl", "queue.md", "queue.md.lock"])
    }),
    ("safety: refused if the list is not the one that was shown", {
        let h = queue(), w = QueueWriter(home: h.path)
        let seen = Hub(home: h.path).read().ideas.revision!
        try w.say("more", about: id(h, "Paint"), revision: seen)
        let now = h.read(file)
        refused(.changed) { try w.move(id(h, "Repair"), to: .first, revision: seen) }
        refused(.changed) { try w.say("x", about: id(h, "Paint"), revision: seen) }
        refused(.changed) { try w.mark(id(h, "Paint"), as: .held, revision: seen) }
        equal(h.read(file), now)
    }),
    ("safety: a list that is replaced or deleted meanwhile", {
        for late in ["replaced", "deleted"] {
            let h = queue()
            var w = QueueWriter(home: h.path)
            let path = h.path + "/" + file, target = id(h, "Repair")
            w.beforeSwap = { if late == "deleted" { unlink(path) } else { try! Data("- [ ] all new @~/x\n".utf8).write(to: URL(fileURLWithPath: path), options: .atomic) } }
            // An older or a very short version takes nothing away; what it adds is in.
            if late == "replaced" { try w.move(target, to: .first); equal(sorted(h.read(file)).filter { !$0.isEmpty }, sorted(sample + "- [ ] all new @~/x").filter { !$0.isEmpty }) }
            else { refused { try w.move(target, to: .first) }; equal(h.read(file), nil) }
            equal(h.files(".claude/autopilot").filter { $0.contains(".new-") }, [])
        }
        // Bytes that are no text do not get in, but the lines around them do.
        let b = queue(), path = b.path + "/" + file, target = id(b, "Repair")
        var v = QueueWriter(home: b.path)
        v.beforeSwap = { try! Data(Array(sample.utf8) + [0x2D, 0x20, 0xFF, 0x0A] + Array("- [ ] all new @~/x\n".utf8)).write(to: URL(fileURLWithPath: path)) }
        try v.move(target, to: .first)
        equal(sorted(b.read(file)).filter { !$0.isEmpty }, sorted(sample + "- \u{FFFD}\n- [ ] all new @~/x").filter { !$0.isEmpty })
        check(String(data: FileManager.default.contents(atPath: path)!, encoding: .utf8) != nil, "the list is no text any more")
        let h = Home()
        var w = QueueWriter(home: h.path)
        w.beforeSwap = { h.write(file, "- [ ] mine @~/x\n") }
        do { _ = try w.add("first"); check(false, "it was not refused") } catch let r as QueueWriter.Refusal { if case .kept = r {} else { check(false, "\(r)") } }
        equal(h.read(file), "- [ ] mine @~/x\n")
        h.age(file, 60)
        equal(Hub(home: h.path, putsBack: true).read().ideas.items.map(\.title).sorted(), ["First", "Mine"])
    }),
    ("safety: a change that would lose, alter or double a line is refused", {
        let harms: [@Sendable (inout [UInt8]) -> Void] = [
            { $0.removeLast(20) }, { $0 = [] }, { $0[60] = 0x58 }, { $0 += Array("- [ ] extra @~/x\n".utf8) },
            { $0 = Array(String(decoding: $0, as: UTF8.self).replacingOccurrences(of: "  a late note on the bell\n", with: "").utf8) },
            { $0 = Array(String(decoding: $0, as: UTF8.self).replacingOccurrences(of: "\n\n", with: "\n").utf8) },
        ]
        for harm in harms {
            let h = queue(), target = id(h, "Paint")
            var w = QueueWriter(home: h.path)
            w.beforeCheck = harm
            refused(.lostLines) { try w.move(target, to: .last) }
            refused(.lostLines) { try w.mark(target, as: .held) }
            equal(h.read(file), sample)
            equal(h.files(".claude/autopilot").filter { $0.hasPrefix("queue") }, ["queue.md", "queue.md.lock"])
            // Words are not refused but kept.
            refused(.kept("a line of the list would be lost")) { try w.say("more", about: target) }
            refused(.kept("a line of the list would be lost")) { try w.add("new") }
            equal(h.read(file), sample); equal(Hub(home: h.path).read(now: Date() + 700).ideas.missing.map(\.words), ["more", "new"])
        }
        // Every line is there, but in an order that hides an idea.
        let c = queue("- [ ] Paint @/x\n<!-- old\n-->\n- [ ] Repair @/x\n"); var w = QueueWriter(home: c.path); w.beforeCheck = { $0 = Array(String(decoding: $0, as: UTF8.self).replacingOccurrences(of: "-->\n- [ ] Repair @/x\n", with: "- [ ] Repair @/x\n-->\n").utf8) }
        refused(.lostLines) { try w.mark(id(c, "Paint"), as: .held) }
    }),
    ("safety: rights and links of the file stay", {
        let h = queue()
        let path = h.path + "/" + file, real = h.path + "/real.md"
        try FileManager.default.moveItem(atPath: path, toPath: real)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: real)
        try FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: real)
        try QueueWriter(home: h.path).move(id(h, "Repair"), to: .first)
        equal(try FileManager.default.destinationOfSymbolicLink(atPath: path), real)
        equal(try FileManager.default.attributesOfItem(atPath: real)[.posixPermissions] as? Int, 0o600)
        equal(ideas(h)[0].title, "Repair the bell")
    }),
    ("safety: the name of the list is the same while another program swaps it", {
        let h = queue(), path = h.path + "/" + file, other = path + ".new-1", stop = Flag()
        h.write(file + ".new-1", "x")
        let swapping = DispatchGroup()
        DispatchQueue.global().async(group: swapping) { while !stop.isSet { renamex_np(other, path, UInt32(RENAME_SWAP)) } }
        var names: Set<String> = []
        for _ in 0..<20_000 { names.insert(QueueWriter.target(path)) }
        stop.set(); swapping.wait()
        equal(names, [path])
        // Links, also relative ones and a circle.
        for (link, to) in [("a", path), ("b", "a"), ("c", "./b")] { try FileManager.default.createSymbolicLink(atPath: h.path + "/" + link, withDestinationPath: to) }
        equal(QueueWriter.target(h.path + "/c"), path)
        try FileManager.default.createSymbolicLink(atPath: h.path + "/d", withDestinationPath: "d")
        _ = QueueWriter.target(h.path + "/d")
    }),
    ("safety: a folder that cannot be written is said", {
        let h = queue(), folder = h.path + "/.claude/autopilot"
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder) }
        refused { try QueueWriter(home: h.path).move(id(h, "Repair"), to: .first) }
        equal(h.read(file), sample)
    }),
    ("safety: only one of this app's programs changes the list at a time", {
        let h = queue(), target = id(h, "Repair"), done = Flag(), waiting = DispatchGroup()
        let lock = open(h.path + "/" + file + ".lock", O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        equal(flock(lock, LOCK_EX | LOCK_NB), 0)
        DispatchQueue.global().async(group: waiting) { try? QueueWriter(home: h.path).move(target, to: .first); done.set() }
        usleep(400_000)
        equal(done.isSet, false); equal(h.read(file), sample)
        close(lock); waiting.wait()
        equal(ideas(h)[0].title, "Repair the bell")
    }),
    ("safety: many programs at once lose nothing", {
        let h = queue(), target = id(h, "Paint"), n = 24
        let codes = Codes()
        DispatchQueue.concurrentPerform(iterations: n) { i in
            codes.add(run(i % 3 == 0 ? ["add", "idea \(i)", "--home", h.path] : i % 3 == 1 ? ["say", target, "word \(i)", "--home", h.path] : ["move", target, i % 2 == 0 ? "first" : "last", "--home", h.path]).0)
        }
        equal(codes.all, Array(repeating: 0, count: n))
        let all = ideas(h)
        equal(Set(all.flatMap(\.words).map(\.text)).intersection((0..<n).map { "word \($0)" }).count, 8)
        equal(Set(all.map(\.title)).intersection((0..<n).map { "Idea \($0)" }).count, 8)
        for line in sample.components(separatedBy: "\n") where !line.isEmpty { check(h.read(file)!.contains(line), "lost: \(line)") }
    }),
    ("safety: a list of megabytes", {
        let big = sample + (0..<20_000).map { "- [ ] Number \($0) and some more words to make it longer @~/shop\n  a note on \($0)\n" }.joined()
        let h = queue(big), w = QueueWriter(home: h.path)
        let start = Date()
        try w.move(id(h, "Number 19999"), to: .first)
        equal(ideas(h)[0].title, "Number 19999 and some more words to make it longer")
        equal(sorted(h.read(file)), sorted(big))
        check(Date().timeIntervalSince(start) < 10, "\(Date().timeIntervalSince(start)) s")
    }),
    ("program: changes only with a home folder, and says why not", {
        let h = queue()
        equal(run(["move", id(h, "Paint"), "last"]).0, 2)
        equal(run(["add", "x"]).0, 2)
        let (code, _, error) = run(["move", "0123", "first", "--home", h.path])
        equal(code, 3)
        check(error.contains("not in the list"), error)
        equal(run(["move", id(h, "Repair"), "before", id(h, "Paint"), "--home", h.path]).0, 0)
        equal(ideas(h)[0].title, "Repair the bell")
        equal(run(["say", "x", "--home", h.path]).0, 2)
        // Kept is not refused: whoever asks must not ask again.
        let good = h.read(file)!
        h.write(file, ""); h.age(file, 60)
        equal(run(["add", "Build a kite", "--home", h.path]).0, 4); equal(run(["move", id(h, "Paint"), "last", "--home", h.path]).0, 3)
        h.write(file, good); h.age(file, 60)
        equal(run(["back", "--home", h.path]).1, "1\n"); check(h.read(file)!.contains("- [ ] Build a kite"))
        let journal = ".claude/autopilot/queue-journal.jsonl"
        h.write(file, good); h.age(file, 60); equal(run(["back", "--home", h.path]).1, "0\n"); h.past(journal, 700); let n = "\(Hub(home: h.path).read().ideas.missing[0].n)"
        equal(run(["back", n, "--home", h.path]).1, "1\n"); h.write(file, good); h.age(file, 60); h.past(journal, 700)
        equal(run(["drop", n, "--home", h.path]).0, 0); equal(Hub(home: h.path).read().ideas.missing, []); equal(run(["back", "x", "--home", h.path]).0, 2)
    }),
]

private final class Codes: @unchecked Sendable {
    private(set) var all: [Int32] = []
    private let lock = NSLock()
    func add(_ c: Int32) { lock.withLock { all.append(c) } }
}

private final class Flag: @unchecked Sendable {
    private var value = false
    private let lock = NSLock()
    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
}
