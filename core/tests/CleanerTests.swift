import Foundation
import HubCore

// Other words for an idea, and who writes them. Nothing here asks Claude: a script stands in for it, notes what it was
// given, and answers what the test wrote.
private let file = ".claude/autopilot/queue.md", journal = ".claude/autopilot/queue-journal.jsonl", state = ".claude/autopilot/state.json", memory = ".local/state/autopilot-app/ideas.json"
private let config = ".config/autopilot-app/config.json"

private func ideas(_ h: Home) -> [Idea] { Hub(home: h.path).read().ideas.items }
private func thrown(_ body: () throws -> Void) -> QueueWriter.Refusal? { do { try body(); return nil } catch { return error as? QueueWriter.Refusal } }

/// A home with ideas, the stand-in, and a clock.
private final class Desk {
    let h = Home(), cleaner: Cleaner, start = Date()
    var seconds = 0.0
    init() {
        h.write("claude", "#!/bin/sh\nplace=$(pwd -P)\ncd \"$(dirname \"$0\")\"\necho x >> calls\nprintf '%s\\n' \"$@\" > args\necho \"$place\" > place; env > env\ncat > in\n[ -f first ] && . ./first\ncat answer\n")
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: h.path + "/claude")
        cleaner = Cleaner(home: h.path, claude: h.path + "/claude")
        answer("White kite", "I want a white kite.", true, "/work/kite")
        h.write(file, "# Queue\n- [ ] Ring the bell @/work/bell\n- [x] Old 2026-01-01 @/work/kite\n")
    }
    var writer: QueueWriter { QueueWriter(home: h.path) }
    var calls: Int { h.read("calls")?.split(separator: "\n").count ?? 0 }
    var idea: Idea { ideas(h).first { !$0.words.isEmpty }! }
    func answer(_ title: Any, _ text: Any, _ ready: Any, _ folder: Any?) {
        h.write("answer", json: ["type": "result", "is_error": false, "result": "", "structured_output": ["title": title, "text": text, "ready": ready, "folder": folder ?? NSNull()]])
    }
    /// So much later.
    func step(_ s: Double) { seconds += s; cleaner.step(now: start + seconds) }
    /// Said, seen, and twenty seconds of rest.
    func cleaned() { step(0); step(21) }
}

let cleanerTests: [Test] = [
    ("reword: title and text are others, all else stays", {
        let h = Home(), below = "  > 2026-01-01 09:30: a kite\n  a note\n  > blue\n  - [ ] Part #hold\n"
        for (item, want) in [("Old. Text #rough #hold @/x", "New one. It flies. #rough #hold @/x"), ("#hold Old: text @\"/x y\" #from:2999-01-01", "#hold New one. It flies. @\"/x y\" #from:2999-01-01"), ("Old", "New one. It flies."), ("#blocked @/x", "New one. It flies. #blocked @/x")] {
            h.write(file, "# Queue\r\n* [ ] \(item)  \r\n\(below)- [ ] Other\n")
            let was = ideas(h).first { $0.words.count == 2 }!, id = try QueueWriter(home: h.path).reword(was.id, title: "New one", text: "It\nflies.")
            equal(h.read(file), "# Queue\r\n* [ ] \(want)  \r\n\(below)- [ ] Other\n")
            let s = Hub(home: h.path).read(), now = s.ideas.items.first { $0.id == id }!
            equal([now.title, now.text, now.folder, now.notBefore], ["New one", "It flies.", was.folder, was.notBefore]); equal(now.words, was.words); equal(now.notes, was.notes); equal(now.state, was.state)
            // An opened idea stays open: the state says what its id became.
            equal(s.ideas.renamed[was.id], id); check(id != was.id); equal(h.files(".claude/autopilot/queue-backups").isEmpty, false)
        }
        // In one step more, and back: the present id counts, and one that is there needs no other.
        h.write(file, "- [ ] A #hold\n  > x\n"); unlink(h.path + "/" + journal)
        let w = QueueWriter(home: h.path), a = ideas(h)[0].id, b = try w.reword(a, title: "B", text: ""), c = try w.reword(b, title: "C", text: "")
        equal(Hub(home: h.path).read().ideas.renamed, [a: c, b: c]); equal(h.read(file), "- [ ] C #hold\n  > x\n")
        // Whoever still has the old id reaches the idea.
        try w.say("more", about: a); equal(ideas(h)[0].words.map(\.text), ["x", "more"])
        equal(try w.reword(a, title: "A", text: ""), a); equal(Hub(home: h.path).read().ideas.renamed, [b: a, c: a]); equal(try w.reword(a, title: "A", text: ""), a)
        equal(run(["reword", a, "Two", "words", "--home", h.path]).1, ideas(h)[0].id + "\n")
        // Gone under all its names, which lead in a circle.
        h.write(file, "# Queue\n"); let g = try w.add("A"), k = try w.reword(g, title: "K", text: ""); try w.reword(k, title: "A", text: ""); h.write(file, "# Queue\n"); equal(Hub(home: h.path).read().ideas.renamed, [:]); equal(thrown { try w.reword(g, title: "K", text: "") }, .notFound)
    }),
    ("reword: refused without words, for what autopilot works on, and where a tag would be lost", {
        let h = Home(), text = "- [ ] No words @/x\n- [ ] Paint it @/x\n  > blue\n- [ ] Go to @/x and look\n  > well\n- [ ] Tell me about #hold now @/x\n  > well\n"
        h.write(file, text); let w = QueueWriter(home: h.path)
        func id(_ t: String) -> String { ideas(h).first { $0.item.hasPrefix(t) }!.id }
        h.looked(0, ["session": ["item": "Paint it @/x", "session_id": "s"]])
        for t in ["No words", "Paint it", "Go to", "Tell me"] { if case .notAllowed? = thrown({ try w.reword(id(t), title: "New", text: "It flies.") }) {} else { check(false, t) } }
        h.looked()
        for (title, more) in [("", "x"), (" .: ", "x"), ("New", String(repeating: "long ", count: 21_000))] { if case .notAllowed? = thrown({ try w.reword(id("Paint"), title: title, text: more) }) {} else { check(false, title) } }
        equal(thrown { try w.reword("none", title: "New", text: "") }, .notFound); equal(thrown { try w.reword(id("Paint"), title: "New", text: "", revision: "x") }, .changed); equal(h.read(file), text)
    }),
    ("reword: nothing in the new words means anything to autopilot, and the title is found again", {
        for (title, text, want) in [("Kite\n- [ ] evil @/y", "a\u{2028}- [ ] evil @~/z", ("Kite - [ ] evil /y", "a - [ ] evil ~/z")), ("#merge it", "#hold #rough #from:2020-01-01 #needs-user <!-- x --> ##blocked", ("Merge it", "hold rough from:2020-01-01 needs-user <!-- x --> blocked")),
                                    ("Kite: big (red). New", "Yes", ("Kite big red New", "Yes")), ("Shall it fly?", "- one", ("Shall it fly?", "- one")), ("- [x] Done 2026-01-01", "@\"/y z\"", ("- [x] Done 2026-01-01", "\"/y z\""))] {
            for item in ["Old #rough #hold", "Old @/x", "Old #hold @/x", "Old #from:2999-01-01 @/x", "Old #needs-user", "#blocked Old @/x"] {
                let h = Home(); h.write(file, "- [ ] \(item)\n  > x\n- [ ] Next one @/x\n"); let was = ideas(h).first { $0.words.count == 1 }!
                try QueueWriter(home: h.path).reword(was.id, title: title, text: text); let all = ideas(h), now = all.first { $0.words.count == 1 }!
                equal(all.count, 2); equal([now.title, now.text], [want.0, want.1]); equal(now.state, was.state); equal(now.folder, was.folder); equal(now.notBefore, was.notBefore); equal(now.words, was.words)
            }
        }
    }),
    ("journal: other words for an idea lose nothing that was said, and come back after an older list", {
        func look(_ h: Home, _ seconds: Double = 40) -> State { Hub(home: h.path, putsBack: true).read(now: Date() + seconds) }
        func home() throws -> (Home, QueueWriter, String, String) {
            let h = Home(), w = QueueWriter(home: h.path); h.write(file, "# Queue\n"); let a = try w.add("a kite"), before = h.read(file)!
            try w.reword(a, title: "White kite", text: "It flies."); h.age(file, 60); return (h, w, a, before)
        }
        // An older list has the old title: the new one comes back, once, and nobody is asked about it.
        var (h, w, a, before) = try home(); let good = h.read(file)!
        h.write(file, before); _ = look(h); equal(h.read(file), good); h.write(file, before); _ = look(h, 80); equal(h.read(file), before); equal(look(h, 700).ideas.missing, []); equal(h.read(file), before)
        // Its words were lost, but not the idea: they go back under it and make no second one. The same for what was said before and after.
        (h, w, a, before) = try home(); try w.say("red", about: a); h.write(file, "# Queue\n\n## Ideas\n- [ ] White kite. It flies. #rough #hold\n")
        _ = look(h); equal(ideas(h).map(\.title), ["White kite"]); equal(ideas(h)[0].words.map(\.text), ["a kite", "red"])
        // Done under its new name: that explains it.
        (h, w, a, before) = try home(); let done = "# Queue\n- [x] White kite. It flies. DONE 2026-12-25\n"; h.write(file, done); _ = look(h); equal(h.read(file), done); equal(look(h, 700).ideas.missing, [])
        // Not while autopilot works on it, and nothing that would start more than before.
        (h, w, a, before) = try home(); h.write(file, before); h.looked(0, ["session": ["item": ideas(h)[0].item]]); _ = look(h); equal(h.read(file), before)
        for line in ["- [ ] evil @/x", "- [ ] evil #rough #hold @/x", "- [x] evil #rough #hold", "evil"] {
            h = Home(); h.write(file, before); h.write(journal, String(decoding: try JSONSerialization.data(withJSONObject: ["n": 1, "do": "reword", "at": Script.iso(Date()), "id": "x", "to": "y", "was": "- [ ] a kite #rough #hold", "line": line], options: .withoutEscapingSlashes), as: UTF8.self) + "\n")
            _ = look(h); equal(h.read(file), before)
        }
    }),
    ("cleaner: twenty seconds after the last word, from all words, once", {
        let d = Desk(), id = try d.writer.add("um a kite\nyou know, a \"red\" one")
        d.step(0); d.step(19); equal(d.calls, 0)
        // Still talking.
        try d.writer.say("no, white", about: id); d.step(3); d.step(19); equal(d.calls, 0)
        d.step(2); equal(d.calls, 1)
        let i = d.idea; equal(i.title, "White kite"); equal(i.text, "I want a white kite."); equal(i.words.map(\.text), ["um a kite\nyou know, a \"red\" one", "no, white"]); equal(i.state, .rough); equal(i.folder, "/work/kite")
        let t = i.words.map { $0.at! }; equal(d.h.read("in"), "Folders: /work/bell, /work/kite\nWords, oldest first:\n\(t[0]): um a kite\nyou know, a \"red\" one\n\(t[1]): no, white\n")
        // None of the words are where others can see them: not in the arguments, nor in what is remembered.
        let args = d.h.read("args")!; for part in ["--model\nopus\n", "--effort\nlow\n", "--tools\n\n", "--setting-sources\n\n", "--no-session-persistence\n", "--output-format\njson\n"] { check(args.contains(part), part) }
        for word in ["um a", "a kite", "white", "\"red\""] { check(!args.contains(word), word); check(!d.h.read(memory)!.lowercased().contains(word), word) }
        equal((try FileManager.default.attributesOfItem(atPath: d.h.path + "/" + memory))[.posixPermissions] as? Int, 0o600); equal(d.h.read("place"), d.h.real + "/.local/state/autopilot-app\n")
        check(!d.h.read("env")!.contains("\nCLAUDE") && !d.h.read("env")!.contains("\nANTHROPIC"), "it runs as a part of this chat")
        // The same words are not cleaned again, also not by a new start of the app; more words are.
        for _ in 0..<3 { d.step(30) }; let again = Cleaner(home: d.h.path, claude: d.h.path + "/claude"); again.step(); again.step(now: Date() + 30); equal(d.calls, 1)
        d.answer("Paper kite", "It folds.", false, nil); try d.writer.say("and it folds", about: d.idea.id); d.cleaned(); equal(d.calls, 2); equal(d.idea.title, "Paper kite"); equal(d.idea.words.count, 3); equal(d.idea.folder, "/work/kite")
        equal(d.cleaner.problem, nil)
    }),
    ("cleaner: what somebody else wrote is left alone", {
        let d = Desk(); d.h.write(file, "- [ ] By hand. With care @/x\n  > 2026-01-01 09:30: yes, and soon\n- [ ] No words @/x\n- [x] um a kite #rough #hold\n  > 2026-01-01 09:30: um a kite\n- [ ] #merge x\n  > #merge x\n")
        let text = d.h.read(file); d.cleaned(); d.step(700); equal(d.calls, 0); equal(d.h.read(file), text)
        // A title of the user's own, given with the words or later.
        let e = Desk(); try e.writer.add("um a kite", title: "My kite"); e.cleaned(); equal(e.calls, 0)
        let f = Desk(); try f.writer.add("um a kite"); f.cleaned(); equal(f.calls, 1); f.h.write(file, f.h.read(file)!.replacingOccurrences(of: "White kite", with: "My white kite")); try f.writer.say("soon", about: f.idea.id); f.cleaned(); equal(f.calls, 1); equal(f.idea.title, "My white kite")
        // An older list comes back, with a title from before: still this app's.
        let z = Desk(); try z.writer.add("um a kite"); z.cleaned(); let older = z.h.read(file)!; z.answer("Paper kite", "", false, nil); try z.writer.say("paper", about: z.idea.id); z.cleaned(); equal(z.idea.title, "Paper kite")
        z.h.write(file, older); try z.writer.say("or cloth", about: z.idea.id); z.answer("Cloth kite", "", false, nil); z.cleaned(); equal(z.idea.title, "Cloth kite")
        // What autopilot works on waits.
        let g = Desk(); try g.writer.add("um a kite"); g.h.looked(0, ["session": ["item": g.idea.item]]); g.cleaned(); equal(g.calls, 0); g.h.looked(); g.step(1); equal(g.calls, 1)
        // Switched off.
        let o = Desk(); try o.writer.add("um a kite"); o.h.write(config, #"{"ideas": {"clean": false}}"#); o.cleaned(); equal(o.calls, 0)
        o.h.write(config, #"{"ideas": {"model": "haiku", "effort": "medium"}}"#); o.cleaned(); check(o.h.read("args")!.contains("--model\nhaiku\n--effort\nmedium\n"))
        // Every way to say something is recognized as the app's own.
        for odd in ["- [ ] x", "#hold it", "a. b", "??", "  \n\nlate", "<!-- a -->", String(repeating: "very ", count: 60), "2026-01-01 09:30: x", "> quote", "@/x y", "a  b\t c", "\u{1F469}\u{200D}\u{1F469}"] {
            let p = Desk(); try p.writer.add(odd); p.cleaned(); equal(p.calls, 1); if p.calls != 1 { check(false, odd) }
            // As they were said, not as the list has to write them.
            check(p.h.read("in")!.contains(odd.trimmingCharacters(in: .whitespacesAndNewlines)), odd)
        }
    }),
    ("cleaner: ready by itself ten minutes after the last word, if Claude says so and a folder is known", {
        for (ready, folder, by, want) in [(true, "/work/kite", true, Idea.Status.ready), (false, "/work/kite", true, .rough), (true, nil, true, .rough), (true, "/evil", true, .rough), (true, "/work/kite", false, .rough)] as [(Bool, String?, Bool, Idea.Status)] {
            let d = Desk(); d.h.write(config, json: ["ideas": ["readyByItself": by]]); d.answer("Kite", "", ready, folder); try d.writer.add("um a kite")
            d.cleaned(); d.step(570); equal(d.idea.state, .rough); d.step(10); equal(d.idea.state, want); equal(d.idea.folder, folder == "/work/kite" ? folder : nil); equal(d.calls, 1)
            // The folder can come later, from the user.
            if ready, by, folder == nil { try d.writer.mark(d.idea.id, as: .rough, folder: "/work/bell"); d.step(5); equal(d.idea.state, .ready) }
        }
        // Still talking: not yet.
        let d = Desk(); try d.writer.add("um a kite"); d.cleaned(); d.step(500); try d.writer.say("white", about: d.idea.id); d.step(1); d.step(100); equal(d.calls, 2); d.step(490); equal(d.idea.state, .rough); d.step(10); equal(d.idea.state, .ready)
        // New words that open a question: back. Then ready again.
        d.answer("Kite", "Which red?", false, nil); try d.writer.say("or red, which one", about: d.idea.id); d.step(1); equal(d.idea.state, .ready); d.step(21); equal(d.idea.state, .rough); check(d.idea.item.contains("#rough #hold"), d.idea.item)
        d.answer("Kite", "Red.", true, "/work/bell"); try d.writer.say("red", about: d.idea.id); d.cleaned(); d.step(600); equal(d.idea.state, .ready); equal(d.idea.folder, "/work/bell")
        // What the user makes of it counts, until they say more: rough stays rough, ready stays ready.
        try d.writer.mark(d.idea.id, as: .rough); for _ in 0..<3 { d.step(700) }; equal(d.idea.state, .rough); equal(d.calls, 4)
        let u = Desk(); u.answer("Kite", "Which red?", false, nil); try u.writer.add("um a kite"); try u.writer.mark(u.idea.id, as: .ready, folder: "/work/bell"); u.cleaned(); u.step(700); equal(u.idea.title, "Kite"); equal(u.idea.state, .ready)
        u.answer("Kite", "Red.", true, "/work/kite"); try u.writer.say("red", about: u.idea.id); u.cleaned(); equal(u.idea.folder, "/work/bell"); equal(u.idea.state, .ready)
        u.answer("Kite", "Which red?", false, nil); try u.writer.say("hm which", about: u.idea.id); u.cleaned(); equal(u.idea.state, .rough)
        // Called ready anew, after the last word: that counts, whatever Claude thinks of these words.
        try u.writer.mark(u.idea.id, as: .ready); u.step(5); try u.writer.mark(u.idea.id, as: .rough); u.step(5); try u.writer.say("hm", about: u.idea.id); try u.writer.mark(u.idea.id, as: .ready); u.cleaned(); equal(u.idea.state, .ready); equal(u.calls, 4)
        // Claude's word is about the words it saw. While it cannot be asked about new ones, nothing becomes ready.
        let q = Desk(); try q.writer.add("um a kite"); q.cleaned(); q.h.write("first", "exit 1\n"); try q.writer.say("wait", about: q.idea.id); for _ in 0..<4 { q.step(400) }; equal(q.idea.state, .rough); check(q.calls > 1)
        // Put on hold while it would have become ready, and given to the new ones again.
        let v = Desk(); try v.writer.add("um a kite"); v.cleaned(); try v.writer.mark(v.idea.id, as: .held); v.step(600); equal(v.idea.state, .held); try v.writer.mark(v.idea.id, as: .rough); v.step(600); equal(v.idea.state, .rough)
    }),
    ("cleaner: held, blocked, dated or for the user stays as it is, with cleaner words", {
        for tags in ["#hold", "#hold @/work/bell", "#rough #hold #blocked @/work/bell", "#blocked @/work/bell", "#rough #hold #from:2999-01-01 @/work/bell", "#from:2020-01-01 @/work/bell", "#rough #hold #needs-user @/work/bell"] {
            for ready in [true, false] {
                let d = Desk(); d.h.write(file, "- [ ] um a kite \(tags)\n  > 2026-01-01 09:30: um a kite\n- [ ] x @/work/kite\n"); d.answer("Kite", "", ready, "/work/kite"); let was = d.idea
                d.cleaned(); d.step(700); equal(d.calls, 1); equal(d.h.read(file), "- [ ] Kite \(tags)\n  > 2026-01-01 09:30: um a kite\n- [ ] x @/work/kite\n"); equal(d.idea.state, was.state)
                try d.writer.say("more", about: d.idea.id); d.cleaned(); d.step(700); equal(d.calls, 2); equal(d.idea.state, was.state); equal(d.idea.folder, was.folder)
            }
        }
    }),
    ("cleaner: new words while Claude thinks make its answer worthless", {
        let d = Desk(); try d.writer.add("um a kite"); d.h.write("first", "[ -f once ] || { touch once; printf '  > 2026-01-01 09:31: no, white\\n' >> .claude/autopilot/queue.md; }\n")
        d.cleaned(); equal(d.calls, 1); equal(d.idea.title, "Um a kite"); equal(d.cleaner.problem, nil); d.step(1); d.step(19); equal(d.calls, 1); d.step(2); equal(d.calls, 2); equal(d.idea.title, "White kite"); check(d.h.read("in")!.contains("no, white"))
        // The idea is gone meanwhile, or autopilot has begun with it.
        let g = Desk(); try g.writer.add("um a kite"); g.h.write("first", "echo '# Queue' > .claude/autopilot/queue.md\n"); g.cleaned(); equal(g.h.read(file), "# Queue\n")
        let a = Desk(); try a.writer.add("um a kite"); a.h.write("session.json", json: ["session": ["item": a.idea.item]]); a.h.write("first", "cp session.json .claude/autopilot/state.json\n"); a.cleaned(); equal(a.calls, 1); equal(a.idea.title, "Um a kite"); a.h.looked(); a.h.write("first", ""); a.step(1); equal(a.idea.title, "White kite")
        // Something else in the list changes: that is no reason.
        let e = Desk(); try e.writer.add("um a kite"); e.h.write("first", "echo '- [ ] More @/x' >> .claude/autopilot/queue.md\n"); e.cleaned(); equal(e.idea.title, "White kite"); check(e.h.read(file)!.contains("- [ ] More @/x\n"))
    }),
    ("cleaner: if Claude cannot be asked, nothing changes, and it tries again after growing pauses", {
        let good = #"{"is_error": false, "structured_output": {"title": "Kite", "text": "", "ready": true, "folder": null}}"#
        for (first, answer) in [("exit 1\n", good), ("trap 'exit 3' EXIT\n", good), ("", ""), ("", "Not logged in"), ("", #"{"is_error": true, "result": "limit"}"#), ("", good.replacingOccurrences(of: "false,", with: "true,")), ("", #"{"is_error": false, "result": "{}"}"#),
                                ("", good.replacingOccurrences(of: "\"Kite\"", with: "5")), ("", good.replacingOccurrences(of: "\"Kite\"", with: "\"\"")), ("", good.replacingOccurrences(of: "true", with: "\"yes\"")), ("cat answer; kill -9 $$\n", good)] {
            let d = Desk(); try d.writer.add("um a secret kite"); let text = d.h.read(file); d.h.write("first", first); d.h.write("answer", answer)
            d.cleaned(); equal(d.calls, 1); equal(d.h.read(file), text); check(d.cleaner.problem != nil && !d.cleaner.problem!.text.contains("kite"), "\(String(describing: d.cleaner.problem))")
        }
        let d = Desk(); try d.writer.add("um a kite"); d.h.write("first", "exit 1\n"); d.cleaned()
        // Every half a minute for a day.
        var at: [Double] = [], n = d.calls
        for _ in 0..<2880 { d.step(30); if d.calls != n { n = d.calls; at.append(d.seconds - 21) } }
        equal(at.prefix(4).map { $0.rounded() }, [60, 180, 420, 900]); check(n >= 24 && n <= 31, "\(n) calls in a day")
        d.h.write("first", ""); d.step(3601); equal(d.idea.title, "White kite"); equal(d.cleaner.problem, nil)
        // The pauses begin anew.
        d.h.write("first", "exit 1\n"); try d.writer.say("white", about: d.idea.id); d.cleaned(); n = d.calls; d.step(61); equal(d.calls, n + 1)
        // One that never works holds up no other.
        let o = Desk(); try o.writer.add("a poison"); try o.writer.add("um a kite"); o.h.write("first", "grep -q poison in && exit 1\n"); o.cleaned(); o.step(61); equal(o.calls, 2); check(ideas(o.h).contains { $0.title == "White kite" })
        // There is no such program.
        let p = Desk(); try p.writer.add("um a kite"); let none = Cleaner(home: p.h.path, claude: p.h.path + "/none"); none.step(); none.step(now: Date() + 21); check(none.problem?.text.contains("not found") == true); equal(p.idea.title, "Um a kite")
    }),
    ("cleaner: a program that hangs, floods or does not listen ends, with all it started", {
        // As much as a list may hold, to a program that does not read it, or closes its end.
        for first in ["exec 0<&-\n", "sleep 0.2\n"] {
            let d = Desk(); d.h.write("claude", d.h.read("claude")!.replacingOccurrences(of: "cat > in\n", with: "")); try d.writer.add("um " + String(repeating: "a kite ", count: 14_000)); d.h.write("first", first); d.cleaned(); equal(d.idea.title, "White kite")
        }
        let f = Desk(); try f.writer.add("um a kite"); f.h.write("first", "yes\n"); let t = Date(); f.cleaned(); check(f.cleaner.problem != nil); check(Date().timeIntervalSince(t) < 10)
        // What it leaves behind holds the pipe open: that is no reason to wait, and it is ended too.
        let b = Desk(); try b.writer.add("um a kite"); b.h.write("first", "sleep 300 &\necho $! > child\n"); let u = Date(); b.cleaned(); equal(b.idea.title, "White kite"); check(Date().timeIntervalSince(u) < 5); usleep(100_000); equal(kill(pid_t(b.h.read("child")!.dropLast())!, 0), -1)
    }),
    ("cleaner: a program that says nothing has a minute", {
        let d = Desk(); equal(d.cleaner.patience, 60); d.cleaner.patience = 2; try d.writer.add("um " + String(repeating: "a kite ", count: 14_000)); d.h.write("claude", d.h.read("claude")!.replacingOccurrences(of: "cat > in\n", with: ""))
        // It does not even take the words.
         d.h.write("first", "sleep 300 &\necho $! > child; wait\n"); let t = Date(); d.cleaned(); let took = Date().timeIntervalSince(t)
        check(took > 1.9 && took < 5, "\(took) s"); equal(d.cleaner.problem?.text.contains("in time"), true); check(d.idea.title.hasPrefix("Um a kite a kite")); usleep(100_000); equal(kill(pid_t(d.h.read("child")!.dropLast())!, 0), -1)
    }),
]
