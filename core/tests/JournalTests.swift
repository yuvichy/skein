import Foundation
import HubCore

private let file = ".claude/autopilot/queue.md", journal = ".claude/autopilot/queue-journal.jsonl", copies = ".claude/autopilot/queue-backups"
private let sample = "# Queue\n\n## Next\n- [ ] Paint the door @~/shop\n  A note from Claude.\n- [ ] Repair the bell @~/shop\n\n## Later\n- [ ] Sort the shelf #hold\n"

private func queue(_ text: String = sample) -> Home { let h = Home(); h.write(file, text); h.age(file, 60); return h }
private func ideas(_ h: Home) -> [Idea] { Hub(home: h.path).read().ideas.items }
private func id(_ h: Home, _ title: String) -> String { ideas(h).first { $0.title.hasPrefix(title) }?.id ?? "no idea \(title)" }
private func words(_ h: Home) -> [String] { ideas(h).flatMap(\.words).map(\.text) }
private func rights(_ h: Home, _ name: String) -> Int? { try? FileManager.default.attributesOfItem(atPath: h.path + "/" + name)[.posixPermissions] as? Int }
/// The app looks, so many seconds from now.
@discardableResult
private func look(_ h: Home, _ seconds: Double = 40) -> State { Hub(home: h.path, putsBack: true).read(now: Date() + seconds) }
private func row(_ n: Any, _ kind: String, _ seconds: Double, _ more: [String: Any]) -> String {
    String(decoding: try! JSONSerialization.data(withJSONObject: ["n": n, "do": kind, "at": Script.iso(Date() + seconds)].merging(more) { $1 }, options: [.withoutEscapingSlashes]), as: UTF8.self) + "\n"
}
private func thrown(_ body: () throws -> Void) -> QueueWriter.Refusal? { do { try body(); return nil } catch { return error as? QueueWriter.Refusal } }
private func says(_ r: QueueWriter.Refusal?, _ part: String, line: Int = #line) { check(r.map { "\($0)".contains(part) } ?? false, "\(String(describing: r))", line: line) }

let journalTests: [Test] = [
    ("journal: what the user says is on disk before the list changes", {
        let h = queue(), target = id(h, "Paint")
        var w = QueueWriter(home: h.path)
        w.beforeSwap = { check(h.read(journal)?.contains("blue like the sea") == true, "not in the journal yet"); check(!h.read(file)!.contains("blue like the sea")) }
        try w.say("blue like the sea", about: target)
        w.beforeSwap = {}
        let made = try w.add("Build a kite. It flies.", folder: "~/shop")
        try w.mark(made, as: .held); try w.move(made, to: .first)
        let rows = h.read(journal)!.split(separator: "\n").map { try! JSONSerialization.jsonObject(with: Data($0.utf8)) as! [String: Any] }
        equal(rows.map { $0["do"] as? String }, ["say", "add", "mark", "move"]); equal(rows.map { $0["n"] as? Int }, [1, 2, 3, 4])
        equal(rows[1]["line"] as? String, "- [ ] Build a kite #rough #hold @~/shop"); equal(rows[2]["was"] as? String, rows[1]["line"] as? String)
        equal(rights(h, journal), 0o600); equal(rights(h, copies), 0o700)
        let new = Home(); _ = try QueueWriter(home: new.path).add("x"); equal(rights(new, file), 0o600)
    }),
    ("journal: what an older list took away comes back once, as it was said; then the user decides", {
        let h = queue(), w = QueueWriter(home: h.path)
        try w.say("blue like the sea\nand twice", about: id(h, "Paint")); try w.say("ring it", about: id(h, "Repair"))
        let made = try w.add("Build a kite. It flies.", folder: "~/shop"), good = h.read(file)
        h.write(file, sample)
        // Somebody who only looks changes nothing. Whoever moves something in two steps has not lost it: a moment of rest first.
        _ = Hub(home: h.path).read(now: Date() + 40); equal(h.read(file), sample)
        equal(look(h, 20).ideas.missing, []); equal(h.read(file), sample)
        let back = look(h, 40)
        equal(h.read(file), good); equal(back.ideas.missing, []); equal(back.ideas.items.first { $0.id == made }?.state, .rough)
        // Gone again: no fight. It is a problem at the end of the ten minutes.
        h.write(file, sample)
        for s in [80.0, 500] { let s = look(h, s); equal(s.ideas.missing, []); equal(s.problems.filter { $0.source == "ideas" }, []); equal(h.read(file), sample) }
        for _ in 0..<2 {
            let s = look(h, 700)
            equal(s.ideas.missing.map(\.words), ["blue like the sea\nand twice", "ring it", "Build a kite. It flies."]); equal(s.ideas.missing.map(\.title), ["Paint the door", "Repair the bell", "Build a kite"])
            equal(s.ideas.missing.map(\.again), [true, true, true]); check(s.problems.contains { $0.source == "ideas" }); equal(h.read(file), sample)
        }
        // Once more, or not. What the user wants back is watched again.
        h.past(journal, 700)
        try w.putBack(again: 1); equal(words(h), ["blue like the sea\nand twice"]); equal(try w.putBack(again: 1), 0)
        try w.letGo(2); try w.letGo(3); equal(look(h).ideas.missing, []); equal(words(h), ["blue like the sea\nand twice"])
        h.write(file, sample); equal(look(h, 700).ideas.missing.map(\.n), [1])
        equal(thrown { try w.letGo(99) }, .notFound)
    }),
    ("journal: what was there ten minutes later is settled, whatever becomes of it", {
        let door = "- [ ] Paint the door @~/shop\n"
        let later: [(String, (String) -> String)] = [
            ("cleaned away", { _ in sample.replacingOccurrences(of: door + "  A note from Claude.\n", with: "") }), ("an older list", { _ in sample }), ("ticked", { $0.replacingOccurrences(of: door, with: "- [x] Paint the door @~/shop 2026-03-01\n").replacingOccurrences(of: "blue", with: "") }),
            ("reworded", { $0.replacingOccurrences(of: "Paint the door", with: "Paint both doors").replacingOccurrences(of: ": blue", with: ": BLUE") }), ("split", { $0.replacingOccurrences(of: door, with: "- [ ] Sand the door @~/shop\n- [ ] Oil the door @~/shop\n").replacingOccurrences(of: ": blue", with: " he wants it blue") }), ("nothing left", { _ in "- [ ] x @~/x\n" }),
        ]
        for (name, change) in later {
            let h = queue(), w = QueueWriter(home: h.path)
            try w.say("blue", about: id(h, "Paint")); try w.mark(id(h, "Repair"), as: .rough); _ = try w.add("Build a kite")
            look(h, 590); check(!h.read(journal)!.contains("settled"), "too early")
            look(h, 610); check(h.read(journal)!.contains("settled"), "nobody noted it")
            let new = change(h.read(file)!); h.write(file, new)
            for s in [640.0, 5000, 90_000] { let s = look(h, s); equal(s.ideas.missing, []); equal(s.problems.filter { $0.source == "ideas" }, []); check(h.read(file) == new, name) }
        }
    }),
    ("journal: only a new ticked copy explains that the words are gone", {
        let open = "- [ ] Water the plants @~/shop\n", old = "- [x] Water the plants @~/shop 2026-03-01\n", new = "- [x] DONE 2026-03-08, merged into dev. Water the plants @~/shop\n"
        for (after, isBack) in [(open + old, true), (new + old, false), (old + open.replacingOccurrences(of: "[ ]", with: "[x]"), false), (open + "- [x] Water the plants of the neighbour @~/shop\n", true)] {
            let h = queue(open + old)
            try QueueWriter(home: h.path).say("with the can", about: id(h, "Water")); h.write(file, after)
            look(h); equal(words(h), isBack ? ["with the can"] : []); equal(look(h, 700).ideas.missing, [])
        }
        // Its idea is gone and nothing explains it: the words do not become an idea by themselves, but they can.
        let h = queue(open + "- [ ] b @~/x\n"), w = QueueWriter(home: h.path)
        try w.say("with the can", about: id(h, "Water")); h.write(file, "- [ ] b @~/x\n"); look(h); equal(h.read(file), "- [ ] b @~/x\n")
        equal(look(h, 700).ideas.missing.map { [$0.title, $0.words] }, [["Water the plants", "with the can"]])
        h.past(journal, 700); equal(try w.putBack(again: 1), 1); equal(ideas(h).last.map { "\($0.title) \($0.state) \($0.folder ?? "")" }, "Water the plants rough ~/shop")
    }),
    ("journal: words said again stand there once, whichever copy went", {
        // Said in the same minute, or in two.
        for earlier in [0.0, 120] {
            func twice(_ h: Home, between: () -> Void = {}) throws -> [Substring] {
                var w = QueueWriter(home: h.path); w.now = { Date() - earlier }
                try w.add("a kite for the park"); between(); w.now = { Date() }; try w.add("a kite for the park"); return h.read(file)!.split(separator: "\n", omittingEmptySubsequences: false)
            }
            // Taken out on purpose before it was said again; or one of the two is deleted, the second or the first; or both.
            for (out, want) in [(0, 1), (1, 1), (2, 1), (3, 1)] {
                let h = queue(); var lines = try twice(h) { if out == 0 { h.write(file, sample) } }
                equal(lines.count, out == 0 ? 14 : 16); if out > 0 { lines.removeSubrange(out == 1 ? 13..<15 : out == 2 ? 11..<13 : 11..<15) }
                let left = lines.joined(separator: "\n"); h.write(file, left)
                for s in [40.0, 100, 590, 700, 800] { look(h, s); equal(words(h).count, want); if out < 3 { equal(h.read(file), left) } }
                equal(look(h, 800).ideas.missing, [])
            }
        }
        // The same word about two ideas is said twice.
        let h = queue(), w = QueueWriter(home: h.path); try w.say("yes", about: id(h, "Paint")); try w.say("yes", about: id(h, "Repair"))
        h.write(file, sample); look(h); equal(words(h), ["yes", "yes"])
    }),
    ("journal: after the clock was set back what is lost still comes back; a date of another day is none", {
        for (ahead, comes) in [(300.0, true), (3000, true), (90_000, false)] {
            let h = queue(); var w = QueueWriter(home: h.path); w.now = { Date() + ahead }
            try w.say("blue", about: id(h, "Paint")); look(h, 0); h.write(file, sample); h.age(file, 60); look(h, 0); equal(words(h), comes ? ["blue"] : [])
        }
    }),
    ("journal: a lost mark is repeated only if it keeps autopilot away, and the last one counts", {
        for (marks, want) in [([Idea.Status.rough], Idea.Status.rough), ([.held], .held), ([.rough, .ready], .ready), ([.rough, .ready, .held], .held)] {
            let h = queue(), w = QueueWriter(home: h.path)
            for m in marks { try w.mark(id(h, "Paint"), as: m) }
            h.write(file, sample); look(h)
            equal(ideas(h).first { $0.title == "Paint the door" }?.state, want); equal(look(h, 700).ideas.missing, [])
        }
        // To start one, the user has to say so again.
        let h = queue(), w = QueueWriter(home: h.path)
        try w.mark(id(h, "Sort"), as: .ready, folder: "~/shop"); h.write(file, sample); look(h); equal(h.read(file), sample)
        let m = look(h, 700).ideas.missing; equal(m.map(\.title), ["Sort the shelf"]); equal(m.map(\.words), [nil])
        h.past(journal, 700); equal(run(["back", "1", "--home", h.path]).1, "1\n"); check(h.read(file)!.contains("- [ ] Sort the shelf @~/shop\n"))
    }),
    ("journal: a put-back that fails keeps its chance, and refused is refused", {
        let h = queue(), folder = h.path + "/.claude/autopilot"
        try QueueWriter(home: h.path).say("blue", about: id(h, "Paint")); h.write(file, sample)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        check(look(h).problems.contains { $0.source == "ideas" && $0.text.contains("cannot write") }); equal(h.read(file), sample)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
        look(h, 50); equal(words(h), ["blue"])
        // The mark was noted, but the list was gone at the last moment. The app said no, so it stays no.
        for state in [Idea.Status.held, .rough] {
            let k = queue(), target = id(k, "Paint"), path = k.path + "/" + file
            var w = QueueWriter(home: k.path)
            w.beforeSwap = { unlink(path) }
            check(thrown { try w.mark(target, as: state) } != nil); check(k.read(journal)!.contains("\"mark\""))
            k.write(file, sample); look(k); equal(k.read(file), sample); equal(look(k, 700).ideas.missing, [])
        }
    }),
    ("journal: while the list is odd or gone nothing is put back, and nothing is lost", {
        for odd in [Data(), Data([0xFF, 0x0A]), nil] {
            let h = queue(), path = h.path + "/" + file
            try QueueWriter(home: h.path).say("blue", about: id(h, "Paint"))
            if let odd { h.write(file, odd) } else { unlink(path) }
            let s = look(h); check(s.problems.contains { $0.source == "ideas" }); equal(FileManager.default.contents(atPath: path), odd)
            h.write(file, sample); look(h, 60); equal(words(h), ["blue"])
        }
        // Seen a moment ago and emptied now: for a moment it stays as it was seen.
        let h = queue(), hub = Hub(home: h.path); equal(hub.read().ideas.items.count, 3)
        h.write(file, ""); equal(hub.read().ideas.items.count, 3); h.age(file, 60); equal(hub.read().ideas.items.count, 0)
    }),
    ("journal: rows that are none, broken or absurd, do nothing and hold up nobody", {
        let words = ["> 2026-03-01 12:00: evil"], line = "- [ ] Paint the door @~/shop"
        let absurd = ["[]\n", "{\"do\":\"dance\",\"n\":7}\n", "\u{0}\n", "{\"do\":\"say\"}\n", row(Int.max, "say", -60, ["words": words, "line": line]), row(-1, "say", -60, ["words": words, "line": line]), row(1e300, "say", -60, ["words": words, "line": line]),
                      row(11, "say", -60, ["words": ["- [ ] evil @~/shop"], "line": line]), row(12, "say", -60, ["words": ["> a\n- [ ] evil @~/shop"], "line": line]), row(13, "say", -60, ["words": ["> a <!-- evil"], "line": line]), row(14, "say", -60, ["words": [], "line": line]),
                      row(15, "add", -60, ["words": words, "line": "- [ ] evil @~/shop"]), row(16, "add", -60, ["words": words, "line": "- [ ] a #rough #hold\n- [ ] evil @~/shop"]), row(17, "add", -60, ["words": words, "line": "- [x] evil #rough #hold"]), row(18, "add", -60, ["words": words, "line": "evil"]), row(19, "add", -60, ["words": words]),
                      row(20, "mark", -60, ["was": "- [ ] Sort the shelf #hold", "line": "- [ ] Sort the shelf @~/shop", "to": "held"]), row(21, "mark", -60, ["was": line, "line": "- [ ] evil #hold", "to": "held"]), row(22, "mark", -60, ["to": "held"]),
                      "{\"n\":23,\"do\":\"say\",\"at\":\"yesterday\",\"words\":[\"> evil\"]}\n"]
        for bad in absurd + [absurd.joined()] {
            let h = queue()
            h.write(journal, bad + row(40, "say", -60, ["words": ["> 2026-03-01 12:00: blue"], "line": line]) + bad)
            let s = look(h, 0); equal(h.read(file), sample.replacingOccurrences(of: "A note from Claude.\n", with: "A note from Claude.\n  > 2026-03-01 12:00: blue\n")); equal(s.ideas.missing, []); equal(look(h, 700).ideas.missing, [])
        }
        // A sound one that cannot go in is no reason for the others to wait.
        let h = queue(), lost = row(1, "say", -60, ["words": words, "line": "- [ ] An idea that is gone"]), long = row(2, "say", -60, ["words": ["> 2026-03-01 12:00: blue"], "line": line])
        h.write(journal, lost + long); look(h, 0); equal(ideas(h).flatMap(\.words).map(\.text), ["blue"])
        // After half a line a new one begins.
        h.write(journal, h.read(journal)! + "{\"do\":\"say\",\"n\":2,\"wor"); let rows = h.read(journal)!.split(separator: "\n").count
        try QueueWriter(home: h.path).say("red", about: id(h, "Paint")); equal(h.read(journal)!.split(separator: "\n").count, rows + 1); check(h.read(journal)!.hasSuffix("\n"))
        // Written with a clock that was wrong: nothing is put back for a day, but it is said.
        let k = queue(); k.write(journal, row(1, "say", 90_000, ["words": words, "line": line])); equal(look(k).ideas.missing.count, 1); equal(k.read(file), sample)
    }),
    ("journal: if it is no plain file of the user, nothing is added", {
        for kind in ["folder", "pipe", "link", "null"] {
            let h = queue(), path = h.path + "/" + journal
            switch kind {
            case "folder": try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
            case "pipe": mkfifo(path, 0o600)
            case "link": h.write("elsewhere", ""); try FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: h.path + "/elsewhere")
            default: try FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: "/dev/null")
            }
            let w = QueueWriter(home: h.path)
            for r in [thrown { try w.say("blue", about: id(h, "Paint")) }, thrown { try w.move(id(h, "Repair"), to: .first) }, thrown { _ = try w.add("x") }] { says(r, "cannot write"); if case .kept? = r { check(false, "\(kind): it is not kept") } }
            equal(h.read(file), sample); equal(run(["add", "x", "--home", h.path]).0, 3); check(Hub(home: h.path).read().problems.contains { $0.text.contains("journal") }, kind); equal(h.read("elsewhere") ?? "", "")
        }
    }),
    ("journal: one of many megabytes costs nothing", {
        let h = queue(), line = "- [ ] Paint the door @~/shop"
        let old = (1...1000).map { row($0, "say", -90_000, ["words": ["> 2026-03-01 12:00: old \($0)"], "line": line]) + row($0 + 1000, "settled", -90_000, ["of": [$0]]) }.joined()
        h.write(journal, String(repeating: old, count: 60_000_000 / old.utf8.count))
        func took(_ body: () throws -> Void) rethrows -> Double { let t = Date(); try body(); return Date().timeIntervalSince(t) }
        let read = took { _ = Hub(home: h.path).read() }, write = try took { try QueueWriter(home: h.path).say("blue", about: id(h, "Paint")) }
        check(read < 0.2, "reading took \(read) s"); check(write < 1, "writing took \(write) s")
        h.write(file, sample); look(h); equal(words(h), ["blue"])
        // Of the last ten minutes nothing is left out, however much that is.
        let k = queue(); k.write(journal, row(1, "say", -60, ["words": ["> 2026-03-01 12:00: blue"], "line": line]) + (2...4000).map { row($0, "move", -50, ["to": "first"]) }.joined()); look(k, 0); equal(words(k), ["blue"])
    }),
    ("odd lists: empty, no text, cut short: nothing is written from them, and nothing said is lost", {
        let cut = String(sample.prefix(60))
        for (odd, why) in [(Data(), "it is empty"), (Data("- [ ] a @~/x\n".utf8) + Data([0xFF, 0x0A]) + Data(sample.utf8), "line 2 is not valid text")] {
            let h = queue(), w = QueueWriter(home: h.path), target = id(h, "Repair")
            try w.move(id(h, "Paint"), to: .last)
            h.write(file, odd)
            says(thrown { try w.move(target, to: .first) }, why)
            let r = thrown { _ = try w.add("Build a kite") }
            says(r, "your words are kept"); says(r, why)
            says(thrown { try w.say("ring it", about: target) }, "your words are kept")
            equal(FileManager.default.contents(atPath: h.path + "/" + file), odd)
            h.write(file, sample)
            look(h); equal(words(h).sorted(), ["Build a kite", "ring it"])
        }
        // Somebody writes it in two parts: it waits for the second.
        let h = queue(), w = QueueWriter(home: h.path), target = id(h, "Repair")
        try w.say("one", about: target)
        let whole = h.read(file)!
        h.write(file, cut)
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.4) { h.write(file, whole) }
        try w.say("two", about: target)
        equal(words(h), ["one", "two"]); check(h.read(file)!.contains("Sort the shelf"))
        // Short, but at rest: it was cleaned up.
        h.write(file, "- [ ] Repair the bell @~/shop\n")
        try w.say("three", about: id(h, "Repair")); check(words(h).contains("three"))
        // Empty, and that for ten minutes: it was emptied on purpose.
        h.write(file, ""); h.age(file, 590); says(thrown { _ = try w.add("a kite") }, "it is empty"); h.age(file, 610); _ = try w.add("a boat"); equal(ideas(h).map(\.title), ["A boat"])
    }),
    ("meanwhile: what another program wrote is merged, whatever it was", {
        let harmless = "- [ ] from a session @~/x\n"
        let changes: [(String, @Sendable (String) -> String)] = [
            ("adds at the end", { $0 + harmless }), ("adds in the middle", { $0.replacingOccurrences(of: "\n## Later\n", with: "\n## Later\n" + harmless) }), ("adds at the front", { harmless + $0 }),
            ("ticks", { $0.replacingOccurrences(of: "- [ ] Sort the shelf #hold", with: "- [x] Sort the shelf 2026-03-01") }), ("takes out", { $0.replacingOccurrences(of: "- [ ] Sort the shelf #hold\n", with: "") }),
        ]
        for moment in ["before", "after"] { for (name, change) in changes {
            let h = queue(), path = h.path + "/" + file, target = id(h, "Paint")
            // The other program has the file open, so what it writes lands in the file that was swapped out.
            let f = FileHandle(forUpdatingAtPath: path)!, new = change(sample)
            var w = QueueWriter(home: h.path)
            let write: @Sendable () -> Void = { try! f.truncate(atOffset: 0); try! f.write(contentsOf: Data(new.utf8)) }
            if moment == "before" { w.beforeSwap = write } else { w.afterSwap = write }
            try w.say("blue", about: target)
            let now = h.read(file)!, body = now.components(separatedBy: "\n").filter { !$0.contains(": blue") }.joined(separator: "\n")
            equal(body, new); equal(words(h), ["blue"]); check(!h.files(".claude/autopilot").contains { $0.contains(".new-") || $0.contains(".part-") }, name)
        } }
    }),
    ("after a kill: what was left over is looked after, and only that is thrown away which is nowhere missing", {
        let h = queue(), w = QueueWriter(home: h.path), stamp = "2026-03-01-120000-000001-99", other = "- [ ] from a session @~/x\n"
        // Killed after the swap: the file that was swapped out has another program's line.
        h.write(copies + "/\(stamp).md", sample); h.write(file + ".new-\(stamp)", sample + other)
        // Killed while writing.
        h.write(file + ".part-2026-03-01-120000-000002-99", "- [ ] ha")
        // Killed before the swap: the change is in the journal and not in the list.
        h.write(journal, row(1, "say", -60, ["line": "- [ ] Paint the door @~/shop", "words": ["> 2026-03-01 12:00: blue"]]))
        try w.move(id(h, "Repair"), to: .first)
        check(h.read(file)!.contains(other), h.read(file)!); equal(h.files(".claude/autopilot").filter { $0.hasPrefix("queue.md.") }, ["queue.md.lock"])
        look(h); equal(words(h), ["blue"])
        equal(Set(h.files(copies).compactMap { rights(h, copies + "/" + $0) }), [0o600])
        // It comes first: the next change can be about just that line.
        let k = queue()
        k.write(copies + "/\(stamp).md", sample); k.write(file + ".new-\(stamp)", sample + other)
        try QueueWriter(home: k.path).say("yes", about: ideas(queue(other))[0].id); equal(words(k), ["yes"])
    }),
    ("marking: only real tags change, no other byte of the list", {
        for (item, state, want) in [("Explain \"#rough\" and #from to me @~/x #from:2020-01-01", Idea.Status.rough, "Explain \"#rough\" and #from to me #rough #hold @~/x #from:2020-01-01"),
                                    ("Say  two   spaces\tand a tab @~/x", .held, "Say  two   spaces\tand a tab #hold @~/x"), ("#hold Paint it @~/x", .ready, "Paint it @~/x"), ("Paint it #rough #hold @~/x #from:2020-01-01", .ready, "Paint it @~/x #from:2020-01-01"),
                                    ("Paint it @~/x, twice", .held, "Paint it @~/x, twice #hold"), ("Paint it #hold #rough @~/x", .ready, "Paint it #rough @~/x"), ("Paint it #rough #hold", .held, "Paint it #hold"), ("Paint it #blocked @~/x", .ready, "Paint it @~/x")] {
            let around = "# Queue\r\n\u{A0} odd \r\n", after = "  a note about #hold\u{301} and <!-- this -->\r\n* [X] old #hold\u{0B}last", h = queue(around + "- [ ] \(item)\r\n" + after)
            let r = thrown { try QueueWriter(home: h.path).mark(ideas(h)[0].id, as: state) }
            check(r == nil, "\(item): \(String(describing: r))"); equal(h.read(file), around + "- [ ] \(want)\r\n" + after)
        }
        // The id stays, whatever the spaces.
        let d = queue("- [ ] Paint  it \t now\n"), before = ideas(d)[0].id
        try QueueWriter(home: d.path).mark(before, as: .ready, folder: "~/x"); equal(ideas(d)[0].id, before); equal(ideas(d)[0].state, .ready)
        // A tag inside the sentence holds it: said, not removed.
        let h = queue("- [ ] Explain #hold to me @~/x\n")
        says(thrown { try QueueWriter(home: h.path).mark(ideas(h)[0].id, as: .ready) }, "its own words"); equal(h.read(file), "- [ ] Explain #hold to me @~/x\n")
    }),
    ("marking: with another folder", {
        let h = queue("- [ ] Paint it #hold @~/x\n- [ ] Sand it\n- [ ] Go to @~/x and look\n"), w = QueueWriter(home: h.path)
        try w.mark(id(h, "Paint"), as: .held, folder: "~/shop"); try w.mark(id(h, "Paint"), as: .ready, folder: "~/shop"); try w.mark(id(h, "Sand"), as: .ready, folder: "~/shop")
        equal(h.read(file), "- [ ] Paint it @~/shop\n- [ ] Sand it @~/shop\n- [ ] Go to @~/x and look\n")
        try w.mark(id(h, "Paint"), as: .ready, folder: "~/my shop"); check(h.read(file)!.hasPrefix("- [ ] Paint it @\"~/my shop\"\n"), h.read(file)!)
        says(thrown { try w.mark(id(h, "Go"), as: .ready, folder: "~/shop") }, "another folder")
        check(run(["mark", id(h, "Sand"), "ready", "--folder", "~/x", "--home", h.path]).0 == 0); check(h.read(file)!.contains("- [ ] Sand it @~/x\n"))
    }),
    ("adding: no title becomes a tag, and nothing long is cut", {
        let h = queue(), w = QueueWriter(home: h.path)
        for title in ["##merge the two", "###hold on", "#merge x", "a ##needs-user b", "@@/etc x", "#\u{200B}merge", "x\u{301}#blocked"] {
            let made = try w.add("words", title: title)
            let i = ideas(h).first { $0.id == made }
            check(i?.state == .rough && i?.folder == nil && i?.because == nil, "\(title): \(String(describing: i))")
        }
        let long = (0..<1500).map { "word\($0)" }.joined(separator: " "), made = try w.add("x", title: "Long", text: long)
        equal(ideas(h).first { $0.id == made }?.text, long)
        says(thrown { _ = try w.add("x", text: String(repeating: "a ", count: 60_000)) }, "too long")
    }),
    ("reading: a comment sign with an accent, and headings that are none", {
        let h = queue("<!--\u{301}\n- [ ] hidden @~/x\n--\u{301}>\n- [ ] hidden too @~/x\n-->\n- [ ] seen @~/x\n")
        equal(ideas(h).map(\.title), ["Seen"])
        // "## Ideas" in a comment, or not at the front, is no section.
        let k = queue("<!--\n## Ideas\n-->\n  ## Ideas\n- [ ] a @~/x\n"), made = try QueueWriter(home: k.path).add("Kite")
        equal(ideas(k).first { $0.id == made }?.state, .rough); check(k.read(file)!.hasSuffix("- [ ] a @~/x\n\n## Ideas\n- [ ] Kite #rough #hold\n  > " + k.read(file)!.suffix(23)), k.read(file)!)
        // Old line ends.
        let r = queue("- [ ] a @~/x\n## Done\r"); _ = try QueueWriter(home: r.path).add("Kite"); check(r.read(file)!.hasPrefix("- [ ] a @~/x\n## Done\r## Ideas\n- [ ] Kite"), r.read(file)!.debugDescription)
        // A line about the section is not a note of the new idea.
        let l = queue("## Ideas\nNew ones go here.\n\n## Done\n"), first = try QueueWriter(home: l.path).add("Kite")
        equal(ideas(l).first { $0.id == first }?.notes, []); check(l.read(file)!.hasPrefix("## Ideas\nNew ones go here.\n- [ ] Kite"), l.read(file)!)
    }),
    ("moving: an indented idea stays on its own, and a note after a comment goes with it", {
        let h = queue("- [ ] a @~/x\n\n## Two\n  - [ ] b @~/x\n    > 2026-01-01 10:00: mine\n- [ ] c @~/x\n  <!-- not\n  shown -->\n  a note on c\n- [ ] d @~/x\n"), w = QueueWriter(home: h.path)
        try w.move(id(h, "B"), to: .after(id(h, "A")))
        equal(ideas(h).map(\.partOf), [nil, nil, nil, nil]); equal(ideas(h)[1].words.map(\.text), ["mine"])
        try w.move(id(h, "C"), to: .last)
        check(h.read(file)!.hasSuffix("- [ ] c @~/x\n  <!-- not\n  shown -->\n  a note on c\n"), h.read(file)!)
    }),
    ("safety: only so many copies are kept, and nobody else's is removed", {
        let h = queue(), w = QueueWriter(home: h.path)
        for i in 0..<230 { h.write(copies + String(format: "/2026-01-01-000000-%06d-1.md", i), "x") }
        h.write(copies + "/mine.md", "x")
        try w.say("blue", about: id(h, "Paint"))
        let left = h.files(copies)
        equal(left.count, 201); check(left.contains("mine.md") && !left.contains("2026-01-01-000000-000000-1.md") && left.contains("2026-01-01-000000-000229-1.md"))
        equal(h.read(copies + "/" + left.filter { !$0.hasPrefix("2026-01-01") && $0 != "mine.md" }[0]), sample)
    }),
]
