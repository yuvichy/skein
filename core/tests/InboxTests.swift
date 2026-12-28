import Foundation
import HubCore

private let file = ".local/state/autopilot-app/inbox.json", agent = "a0123456789abcdef"

/// A home whose app has run since before its chats said anything.
private final class Box {
    let h = Home()
    private(set) var hub: Hub
    init(_ comes: Comes? = nil) { if let comes { h.write(".config/autopilot-app/config.json", json: ["comes": comes.rawValue]) }; hub = Hub(home: h.path, putsBack: true); _ = hub.read(now: Date() - 1000) }
    /// The app starts anew.
    func again() { hub = Hub(home: h.path, putsBack: true) }
    func read() -> Inbox { hub.read().inbox }
    func waiting() -> [String] { let i = read(); return i.waiting.map { id in i.replies.first { $0.id == id }?.text ?? "?" } }
    func dismiss() { hub.dismiss(read().waiting) }
    /// Written anew each time, as a longer file with the same beginning is what a chat leaves.
    func chat(_ id: String, _ s: Script, status: String = "idle", _ more: [String: Any] = [:]) { h.chat(id, s, status: status, ["name": id.uppercased()].merging(more) { $1 }) }
}
/// Its clock begins in the past, and each turn takes a few seconds.
private func turn(_ words: String, ago seconds: Double = 300, _ more: [String: Any] = [:]) -> Script {
    var s = Script(at: Date() - seconds); s.user("Go", more); s.say(words, end: true); s.end(); return s
}
private func young() -> Script { Script(at: Date() - 0.95) }

private func styled(_ md: String) -> [String] {
    let s = Styled(md), all = s.text as NSString
    return [s.text] + s.spans.map { "\($0.kind.rawValue): " + all.substring(with: NSRange(location: $0.start, length: $0.length)) + ($0.url.map { " (\($0))" } ?? "") }
}

let inboxTests: [Test] = [
    ("reply: text and marks as in the pop-up before", {
        for (md, want) in [
            ("All **done**, _really_ *so*, with `a **b** _c_`.", ["All done, really so, with a **b** _c_.", "bold: done", "italic: really", "italic: so", "code: a **b** _c_"]),
            ("**Two `coats` on**", ["Two coats on", "bold: Two ", "code: coats", "bold:  on"]), ("## The door ##", ["The door ##", "bold: The door ##"]),
            // Dashes, numbers and what stands below them.
            ("* a\n+ b\n  - c\n    - d\n3) e\n10. f\n- [ ] g\n- [x] h", ["- a\n- b\n  - c\n    - d\n3) e\n10. f\n[ ] g\n[x] h"]),
            ("> It *rings*", ["▎ It rings", "dim: ▎ ", "italic: It ", "italic: rings"]),
            ("| a | **b** |\n|---|:-:|\n| 1 | |\n| 2 | 3 |", ["a  b\n1\n2  3", "bold: b"]),
            // Code keeps its signs and its spaces; a rule and a second blank line go.
            ("Run:\n\n```sh\nmake\n  ls *.o\n```\n\n\n---\nThen `it`.\n\n", ["Run:\n\n  make\n    ls *.o\n\nThen it.", "code:   make", "code:     ls *.o", "code: it"]),
            // Links that a click opens are of the web or for a letter; those to files are words.
            ("See [the `x` page](https://example.org/a_(b)) and https://example.org/c, or [me](mailto:a@example.org).", ["See the x page and https://example.org/c, or me.", "link: the x page (https://example.org/a_(b))", "link: https://example.org/c (https://example.org/c)", "link: me (mailto:a@example.org)"]),
            ("[Door.swift](core/Door.swift:12) and [x](javascript:alert(1)) and [y](file:///etc)", ["Door.swift and x and y"]), ("**https://example.org/**", ["https://example.org/", "link: https://example.org/ (https://example.org/)"]),
            // Signs that are not around words.
            ("Edit __init__ in build/**/tmp, my_own_name, 2**3 and 4**5, *.o", ["Edit __init__ in build/**/tmp, my_own_name, 2**3 and 4**5, *.o"]),
            // Places are counted as Cocoa does.
            ("😀 ä **e\u{301}** `x`", ["😀 ä e\u{301} x", "bold: e\u{301}", "code: x"]), ("a\r\nb", ["a\nb"]), ("", [""]), (" \n\n", [""]),
        ] as [(String, [String])] { equal(styled(md), want) }
        let long = Styled("**" + String(repeating: "long ", count: 10_000) + "**"); check(long.cut && long.text.hasSuffix("…") && long.text.count <= 20_001); equal(Styled("short").cut, false)
        for s in long.spans { check(s.start + s.length <= long.text.utf16.count) }
        for part in ["**a ", "*a ", "`a ``b ", "`", "_a ", "__a b", "> ", "- ", "| a ", "[a](", "[[a", "http://a", "*", "a**b "] {
            let t = Date(); _ = Styled(String(repeating: part, count: 3_000_000 / part.count)); let took = Date().timeIntervalSince(t); check(took < 4, "\(part): \(took) s")
        }
    }),
    ("reply: one line says what it is about", {
        for (md, want) in [
            ("The **door** is blue now. It took two coats.", "The door is blue now."), ("## The door\n\nIt is blue, and it is dry by now. More below.", "It is blue, and it is dry by now."),
            // A word alone says too little.
            ("Done. The door is blue. The frame is not.", "Done. The door is blue."), ("Done.\n\nThe door is blue, two coats.", "Done. The door is blue, two coats."), ("Done.", "Done."), ("Yes, version 2.1 of e.g. Safari does. Good.", "Yes, version 2.1 of e.g. Safari does."),
            // What only announces takes along what it announces, whole.
            ("Three things are new:\n\n- The door is blue. It was red.\n- The bell rings\n- " + String(repeating: "long ", count: 40), "Three things are new: The door is blue; The bell rings…"), ("Two are left:\n1. door\n2. bell\n", "Two are left: door; bell"),
            ("In short:\n\nThe door is blue. Good.", "In short: The door is blue."), ("This is how:\n```\nmake door\nls\n```", "This is how: make door…"), ("What is where:\n\n| What | Where |\n|---|---|\n| Door | front |\n| Bell | side |", "What is where: Door, front; Bell, side"),
            ("The plan:\n\n- The door gets two coats of blue, which dry until noon, and then " + String(repeating: "long ", count: 40), "The plan: The door gets two coats of blue, which dry until noon…"), ("What the bell and the door and the frame of the shop still need until they are done:\n- " + String(repeating: "long ", count: 40), "What the bell and the door and the frame of the shop still need until they are done…"), ("Two run:\n- door;\n- bell;", "Two run: door; bell"),
            // It begins with a list, a table, code, a link, a headline.
            ("- The door is blue.\n- The bell rings.", "The door is blue."), ("1. door\n2. bell", "door; bell"), ("| What | Where |\n|---|---|\n| Door | front |", "Door, front"), ("| What | Where |\n|---|---|\n| Door | front |\n\nBoth are painted by now.", "Both are painted by now."),
            ("```\nmake\n```\nThis paints the door again.", "This paints the door again."), ("```\nmake door\n```", "make door"), ("[The page](https://example.org/x)", "The page"), ("https://www.example.org/a/b?c=d\n\nThe page is there for all.", "The page is there for all."), ("https://www.example.org/a/b?c=d", "example.org"),
            ("See https://www.example.org/a/b?c=d for the colours of all the doors.", "See example.org for the colours of all the doors."), ("# Only this", "Only this"), ("**The door**\n\nIt is blue, and it is dry by now.", "It is blue, and it is dry by now."), ("---\n", ""), ("", ""),
            // The line for somebody who is not there is what counts.
            ("Much was done here, and more will be.\n\n**result:** the door is blue. It dries.", "the door is blue."), ("needs input: which blue?", "which blue?"),
            // Lines that were broken by hand are one.
            ("The door\nis blue now, and\nthe bell rings.", "The door is blue now, and the bell rings."), ("He said \"it is blue.\" Then he went.", "He said \"it is blue.\""), ("Is it dry (since noon)? Yes.", "Is it dry (since noon)?"),
        ] as [(String, String)] { equal(Hub.opening(md), want) }
        // Too long: at the end of a thought, else between two words.
        let long = Hub.opening("The door is blue and the frame is white and the bell rings again, which nobody had expected after all that had happened to it in the long winter.")
        equal(long, "The door is blue and the frame is white and the bell rings again…")
        equal(Hub.opening("The door is blue and dry (after two coats, " + String(repeating: "and then more ", count: 20) + ")", 60), "The door is blue and dry…")
        for n in 20...140 { let words = String(repeating: "blue doors ", count: 30), s = Hub.opening(words, n); check(s.count <= n + 1 && s.hasSuffix("…") && (words + " ").hasPrefix(s.dropLast() + " "), s) }
        equal(Hub.opening(String(repeating: "x", count: 300), 50), String(repeating: "x", count: 50) + "…")
    }),
    ("inbox: what a chat said at the end of its turn waits until it is dismissed", {
        // The clock was a day ahead while the app ran, and was set right.
        for restarts in [true, false] {
            let c = Box(); _ = c.hub.read(now: Date() + 86_400); c.chat("a", turn("Early.", ago: 60)); _ = c.hub.read(now: Date() + 86_400); c.dismiss()
            if restarts { c.again() }
            _ = c.read(); Thread.sleep(forTimeInterval: 0.01)
            var t = Script(at: Date()); t.user("Go", after: 0.001); t.say("The bell rings.", end: true); t.end(); Thread.sleep(forTimeInterval: 0.02); c.chat("b", t); equal(c.waiting(), ["The bell rings."])
        }
        let b = Box(); var s = turn("The **door** is blue.\n\n- two coats"); b.chat("a", s)
        let i = b.read(), r = i.replies[0]
        equal(i.replies.count, 1); equal(i.waiting, [r.id]); equal(i.more, 0); equal([r.chatId, r.name, r.line, r.text], ["a", "A", "The door is blue.", "The door is blue.\n\n- two coats"]); equal(r.spans.map(\.kind), [.bold]); equal(r.kind, .tells); equal(r.isRead, false)
        check(abs(r.at.timeIntervalSinceNow + 298) < 2, "\(r.at)"); equal(b.read(), i)
        // An update leads nowhere, also in the Claude app.
        b.chat("a", s, ["entrypoint": "claude-desktop", "hostSessionId": "local_1"]); equal(b.read().replies[0].openURL, nil)
        b.dismiss(); equal(b.waiting(), []); equal(b.read().replies.map(\.isRead), [true])
        // The middle of a turn is none, nor what the user stopped.
        s.user("On"); s.say("I look."); s.call("t1", "Bash", ["command": "ls"]); b.chat("a", s, status: "busy"); equal(b.read().replies.map(\.line), ["The door is blue."])
        s.record(["type": "user", "message": ["role": "user", "content": "[Request interrupted by user]"]]); s.end(); b.chat("a", s); equal(b.read().replies.map(\.line), ["The door is blue."])
        // A turn that a hook sent on is one reply, and what comes to it is unread.
        s.user("On"); s.say("The bell rings.", end: true); b.chat("a", s); equal(b.waiting(), ["The bell rings."]); b.dismiss()
        s.record(["type": "user", "isMeta": true, "message": ["role": "user", "content": "Stop hook feedback: check it"]]); s.say("Checked.", end: true); s.end(); b.chat("a", s); equal(b.waiting(), ["The bell rings.\n\nChecked."]); equal(b.read().replies.count, 1)
    }),
    ("inbox: a restart loses nothing and brings nothing back", {
        for comes in [Comes.finished, .everything] {
        // Of two words that one chat said meanwhile both wait, or only the newest.
        let last = comes == .finished ? ["Three.", "result: four"] : ["result: four"]
        let b = Box(comes); b.chat("a", turn("One.", ago: 300)); b.chat("b", turn("Two.", ago: 200)); equal(b.waiting(), ["One.", "Two."]); b.hub.dismiss([b.read().waiting[0]])
        b.again(); equal(b.waiting(), ["Two."]); equal(b.read().replies.map(\.isRead), [false, true]); equal(b.read(), b.read())
        // The chat is gone, the reply is not.
        b.chat("b", turn("Two.", ago: 200), ["pid": 999_999]); b.again(); equal(b.waiting(), ["Two."]); b.dismiss(); b.again(); equal(b.waiting(), [])
        // Said while the app was not there, behind much else.
        var s = turn("Three.", ago: 100); s.padding(3_000_000); s.user("tick", source: "system", kind: "x", ["turnOrigin": "scheduled"]); s.say("result: four", end: true); s.end(); b.chat("c", s); b.again(); equal(b.waiting(), last)
        let path = b.h.path + "/" + file; equal(try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int, 0o600); equal(b.h.files(".local/state/autopilot-app").filter { !$0.hasPrefix("history") }, ["inbox.json"])
        // Written only when something is new.
        let before = try FileManager.default.attributesOfItem(atPath: path)[.systemFileNumber] as? Int; _ = b.read(); equal(try FileManager.default.attributesOfItem(atPath: path)[.systemFileNumber] as? Int, before)
        // One that only looks sees the same and writes nothing.
        let text = b.h.read(file); let only = Hub(home: b.h.path); equal(only.read().inbox.waiting.count, last.count); only.dismiss(only.read().inbox.waiting); equal(only.read().inbox.waiting, []); equal(b.h.read(file), text); equal(b.waiting(), last)
        // A clock that went ahead for a moment does not swallow what comes after it.
        let k = Box(comes); k.chat("a", turn("Ahead.", ago: -5000)); equal(k.waiting(), ["Ahead."]); k.dismiss(); k.chat("b", turn("Next.", ago: -100)); k.again(); equal(k.waiting(), ["Next."])
        // A broken file counts as none.
        for broken in ["", "{", "[]", #"{"seen": "x"}"#] { b.h.write(file, broken); b.again(); equal(b.waiting(), []); equal(b.read().replies.count, 2) }
        }
    }),
    ("inbox: a chat that began and ended while the app was not there is caught up on", {
        // The first time nothing old comes.
        for comes in [Comes.finished, .everything] {
        let new = Home(); new.transcript("old", turn("Old.", ago: 3000)); new.chat("a", turn("One.", ago: 900))
        let first = Hub(home: new.path, putsBack: true); equal(first.read().inbox.replies.map(\.line), ["One."]); equal(first.read().inbox.waiting, [])
        let b = Box(comes); b.h.transcript("old", turn("Old.", ago: 3000)); b.chat("a", turn("One.", ago: 900)); equal(b.waiting(), ["One."]); b.dismiss()
        // Then the app is gone, and chats come and go. Those here may not be told, or say nothing new.
        var s = turn("The door is blue.", ago: 300, ["entrypoint": "cli"]); s.record(["type": "custom-title", "customTitle": "Door"]); b.h.transcript("door", s)
        var on = turn("Which blue?", ago: 280); on.user("Sea"); on.say("Sea it is.", end: true); on.end(); b.h.transcript("on", on)
        var seen = turn("Read there.", ago: 260); seen.user("Thanks"); b.h.transcript("seen", seen)
        var timer = Script(at: Date() - 240); timer.user("tick", source: "system", kind: "x", ["turnOrigin": "scheduled"]); timer.say("All quiet.", end: true); timer.end(); b.h.transcript("timer", timer)
        var work = Script(at: Date() - 220); work.user("Go"); work.start(agent: agent); work.say("One looks.", end: true); work.end(agents: 1); work.note(agent); work.note(agent, as: "user"); work.say("All is dry.", end: true); work.end(); b.h.transcript("work", work)
        var script = turn("Script.", ago: 200); script.record(["type": "system", "subtype": "x", "entrypoint": "sdk-cli"]); b.h.transcript("sdk", script); b.h.transcript("known", turn("Its own.", ago: 200))
        var pilot = turn("Its own.", ago: 200); pilot.record(["type": "custom-title", "customTitle": "autopilot-door"]); b.h.transcript("pilot", pilot)
        b.h.write(".claude/autopilot/state.json", json: ["history": [["session_id": "known"]]]); b.h.write(".claude/projects/-private-tmp-x/tmp.jsonl", turn("A try.", ago: 200).text)
        b.h.write(".claude/projects/-work-shop/broken.jsonl", "{\n\n[]\n"); b.h.write(".claude/projects/-work-shop/empty.jsonl", "")
        let words = ["The door is blue.", "Sea it is."] + (comes == .everything ? ["All quiet."] : []) + ["All is dry."]
        // One that only looks sees the same.
        equal(Hub(home: b.h.path).read().inbox.waiting.count, words.count)
        b.again(); equal(b.waiting(), words); equal(b.read().replies.first { $0.chatId == "door" }.map { [$0.name, $0.openURL] }, ["Door", nil]); check(!b.read().replies.contains { ["Old.", "Its own.", "Script.", "A try."].contains($0.text) })
        // Once: neither the next look nor the next start brings them again, dismissed or not.
        equal(b.waiting(), words); b.again(); equal(b.waiting(), words); b.dismiss(); b.again(); equal(b.waiting(), [])
        // A copy under another id has the same messages, and only what is new in it counts.
        s.clock = Date() - 50; s.user("On"); s.say("The bell rings.", end: true); s.end(); b.h.transcript("copy", s); b.again(); equal(b.waiting(), ["The bell rings."])
        }
    }),
    ("inbox: what stands there when the app comes for the first time is no news, but an open question is", {
        let h = Home(); h.chat("a", turn("The door is blue.")); h.chat("b", turn("Which?")); var q = young(); q.user("Go", after: 0.01); q.call("t1", "AskUserQuestion", ["questions": [["question": "Which blue?", "options": [["label": "Sea"]]]]]); h.chat("c", q, status: "waiting")
        let i = Hub(home: h.path, putsBack: true).read().inbox; equal(i.replies.map(\.kind), [.question, .tells, .tells]); equal(i.replies.map(\.isRead), [false, true, true]); equal(i.waiting, [i.replies[0].id])
    }),
    ("inbox: at most five at once, the oldest first, and what needs the user among them", {
        let b = Box(); for n in 1...7 { b.chat("c\(n)", turn("Reply \(n).", ago: Double(400 - 20 * n))) }
        equal(b.waiting(), (1...5).map { "Reply \($0)." }); equal(b.read().more, 2); equal(b.read().replies.map(\.line), (1...7).reversed().map { "Reply \($0)." })
        // Only what was shown is read; what came meanwhile is not.
        let shown = b.read().waiting; b.chat("c8", turn("Reply 8.", ago: 20)); b.hub.dismiss(shown); equal(b.hub.hasChanged(), true); equal(b.waiting(), ["Reply 6.", "Reply 7.", "Reply 8."]); equal(b.read().more, 0)
        for n in 9...12 { b.chat("c\(n)", turn("Reply \(n).", ago: Double(19 - n))) }
        var q = young(); q.user("Go", after: 0.01); q.say("The two blues are here."); q.call("t1", "AskUserQuestion", ["questions": [["question": "Which blue?", "options": [["label": "Sea"]]]]]); b.chat("q", q, status: "waiting")
        equal(b.waiting(), ["Reply 6.", "Reply 7.", "Reply 8.", "Reply 9.", "The two blues are here."]); equal(b.read().more, 3)
    }),
    ("inbox: the user's next message in the chat, or the chat in front, reads it", {
        let b = Box(); var s = turn("One."); b.chat("a", s); b.chat("b", turn("Two.", ago: 299)); equal(b.waiting().count, 2)
        s.user("Thanks, on"); b.chat("a", s, status: "busy"); equal(b.waiting(), ["Two."]); equal(b.read().replies.first { $0.chatId == "a" }?.isRead, true)
        b.hub.inFront = "b"; equal(b.hub.hasChanged(), true); equal(b.waiting(), []); b.hub.inFront = nil; equal(b.waiting(), [])
        // Sent while it still wrote: that was no answer to it.
        var t = Script(at: Date() - 100); t.user("Go"); t.record(["type": "attachment", "attachment": ["type": "queued_command", "prompt": "And the bell?", "commandMode": "prompt", "origin": ["kind": "human"]]]); t.say("Both.", end: true); t.end(); b.chat("c", t); equal(b.waiting(), ["Both."])
        // Another chat or a timer is not the user.
        t.user("From next door", source: "system", kind: "peer"); b.chat("c", t, status: "busy"); equal(b.waiting(), ["Both."])
    }),
    ("inbox: a question, a permission, an error and a limit need the user, as long as they stand", {
        let b = Box(), app: [String: Any] = ["entrypoint": "claude-desktop", "hostSessionId": "local_1"]
        var s = Script(at: Date() - 5); s.user("Go"); s.say("Both blues are here."); s.call("t1", "AskUserQuestion", ["questions": [["question": "Which blue?", "options": [["label": "Sea"]]]]])
        b.chat("a", s, status: "waiting", app); var r = b.read().replies[0]
        equal(r.kind, .question); equal(r.line, "Which blue?"); equal(r.text, "Both blues are here."); equal(r.openURL, "claude://claude.ai/epitaxy/local_1"); equal(b.waiting().count, 1)
        // Dismissed without an answer it stays read, also after a restart and when the hook comes a moment later.
        b.dismiss(); b.again(); equal(b.waiting(), []); equal(b.read().replies.map(\.isRead), [true])
        s.result("t1"); s.say("Sea it is.", end: true); s.end(); b.chat("a", s, app); equal(b.read().replies.map(\.kind), [.tells]); equal(b.waiting(), ["Sea it is."]); b.dismiss()
        s = young(); s.user("Go", after: 0.01); s.call("t2", "Bash", ["command": "rm x", "description": "Tidy"]); let since = Int(Date().timeIntervalSince1970 * 1000); b.chat("a", s, status: "waiting", app.merging(["waitingFor": "permission prompt", "statusUpdatedAt": since]) { $1 })
        r = b.read().replies[0]; equal(r.kind, .permission); equal(r.line, "asks for permission"); equal(b.read().waiting, [r.id])
        // The hook says a moment later what it is for: still one, and if it was dismissed meanwhile, no news.
        func ask(_ command: String, _ later: Double) -> Asked { Asked(hook: try! JSONSerialization.data(withJSONObject: ["session_id": "a", "tool_name": "Bash", "tool_input": ["command": command, "description": "Tidy"]]), at: Date(timeIntervalSince1970: Double(since) / 1000 + later))! }
        b.dismiss(); let one = ask("rm x", 0.3); b.hub.asked = [one]; equal(b.waiting().count, 0); equal(b.read().replies[0].line, "Tidy: rm x")
        // The next one is.
        b.hub.asked = [ask("rm y", 1)]; equal(b.read().waiting.count, 1); b.hub.asked = []
        s.result("t2"); b.chat("a", s, status: "busy", app); equal(b.waiting(), [])
        // A limit says until when; gone on, by itself or by the user, it needs nobody.
        for (error, kind) in [("rate_limit", Reply.Kind.limit), ("server_error", .error)] {
            var t = turn("Fine.", ago: 100); b.chat(error, t); b.dismiss(); t.user("On")
            t.say("It stopped.", extra: ["isApiErrorMessage": true, "error": error, "quotaLimits": kind == .limit ? ["resetsAt": 1_800_000_000] : NSNull()]); b.chat(error, t)
            r = b.read().replies.first { $0.chatId == error }!; equal(r.kind, kind); equal(r.until, kind == .limit ? Date(timeIntervalSince1970: 1_800_000_000) : nil); equal(b.waiting(), ["It stopped."])
            t.call("t1", "Bash", ["command": "ls"]); b.chat(error, t, status: "busy"); equal(b.waiting(), [])
        }
        // A background chat that waits for words asks with its last message, once.
        b.chat("j", turn("Sea or sky?", ago: 50), ["kind": "bg", "jobId": "j"]); b.h.job("j", ["state": "blocked", "needs": "pick a blue"]); r = b.read().replies.first { $0.chatId == "j" }!
        equal(r.kind, .question); equal(r.line, "pick a blue"); equal(b.waiting(), ["Sea or sky?"]); equal(b.read().replies.count { $0.chatId == "j" }, 1)
        b.chat("k", turn("needs input: which door?", ago: 40)); equal(b.read().replies.first { $0.chatId == "k" }?.kind, .question)
        // A question mark alone makes no question: being called for nothing is worse.
        b.chat("l", turn("It is blue. Shall I go on?", ago: 30)); equal(b.read().replies.first { $0.chatId == "l" }?.kind, .tells)
    }),
    ("inbox: everything a chat says at the end of a turn waits at once, also short, begun by agents, and while others still work", {
        // A chat that is woken by its agents all the time, and always has some at work.
        func rounds(_ comes: Comes?) -> [[String]] {
            // All of it in the seconds around the start of this program, as only agents of the running process count.
            let b = Box(comes); var s = Script(at: Date() - 4.5); s.pace = 0.05
            s.user("Go", after: 0.01); for n in 0 ... 5 { s.start(agent: "a\(n)111111111111111") }
            s.say("Six look.", end: true); s.end(agents: 6); b.chat("a", s)
            var out = [b.waiting()]; b.hub.unseen(b.read().waiting)
            for n in 0 ... 4 {
                s.note("a\(n)111111111111111", as: "user"); s.say("I look at it."); b.chat("a", s, status: "busy"); equal(b.waiting(), [])
                s.say("Part \(n) is in.", end: true); s.end(agents: 5 - n); b.chat("a", s); out.append(b.waiting()); b.hub.unseen(b.read().waiting)
            }
            equal(b.read().replies.count, 1); return out
        }
        equal(rounds(nil), [["Six look."]] + (0 ... 4).map { ["Part \($0) is in."] }); equal(rounds(.everything), rounds(nil)); equal(rounds(.finished), Array(repeating: [], count: 6))
        // A timer, another chat, and two chats at once.
        let b = Box(); for id in ["a", "b"] { b.chat(id, turn("First.")) }; b.hub.unseen(b.read().waiting)
        for id in ["a", "b"] { var s = turn("First."); s.user("tick", source: "system", kind: "x", ["turnOrigin": "scheduled"]); s.say("All quiet in \(id).", end: true); s.end(); b.chat(id, s) }
        equal(b.waiting().sorted(), ["All quiet in a.", "All quiet in b."])
        // A wrong value is told, and is the usual one.
        b.h.write(".config/autopilot-app/config.json", json: ["comes": "some"]); equal(b.waiting().count, 2); check(b.hub.read().problems.contains { $0.source == "config" && $0.text.contains("comes") })
    }),
    ("inbox: of each chat one word waits, the newest, and it stands for those before it that nobody saw", {
        let b = Box(); var s = turn("One.", ago: 400); b.chat("a", s); let old = b.read().waiting
        func more(_ w: String) { s.user("tick", source: "system", kind: "x", ["turnOrigin": "scheduled"]); s.say(w, end: true); s.end(); b.chat("a", s) }
        more("Two."); more("Three."); equal(b.waiting(), ["Three."]); equal(b.read().replies.map(\.isRead), [false])
        // Whoever dismisses the line of the word before has not dismissed this one.
        b.hub.dismiss(old); equal(b.waiting(), ["Three."]); b.again(); equal(b.waiting(), ["Three."]); b.dismiss(); equal(b.waiting(), []); equal(b.read().replies.map(\.isRead), [true])
        // Several turns between two looks: the last one.
        for w in ["Four.", "Five."] { s.user("tick", source: "system", kind: "x", ["turnOrigin": "scheduled"]); s.say(w, end: true); s.end() }; b.chat("a", s); equal(b.waiting(), ["Five."])
        // It may come once more after an absence, whatever was before.
        b.hub.unseen(b.read().waiting); equal(b.read().replies.map(\.returns), [true]); b.hub.returned(b.read().replies.map(\.id)); equal(b.waiting(), ["Five."]); b.hub.unseen(b.read().waiting); equal(b.read().replies.map(\.returns), [false])
        more("Six."); equal(b.read().replies.map(\.returns), [true])
        // More than five chats: five wait, and the others are counted.
        for n in 0 ..< 7 { b.chat("c\(n)", turn("Said by \(n).", ago: 300 - Double(n))) }; equal(b.read().waiting.count, 5); equal(b.read().more, 3)
    }),
    ("inbox: what the old rule held back is no burst of old lines when everything comes: unread, and no line", {
        for restarts in [true, false] {
            // As the version before left it: seven chats whose last word waits for their agents, and one that is worth a line. Claude's messages have ids
            // of their own; two with the same one in the same millisecond would count as one chat that continues another.
            let b = Box(.finished); var all: [Script] = []
            for n in 0 ..< 7 { var s = Script(at: Date() - 4.5); s.pace = 0.05; s.user("Go", after: 0.01); s.start(agent: agent); s.say("Look \(n).", end: true, id: "look\(n)"); s.end(agents: 1); b.chat("c\(n)", s); all.append(s) }
            b.chat("d", turn("The door is blue.")); equal(b.waiting(), ["The door is blue."]); equal(b.read().replies.count { !$0.isRead }, 8)
            var old = try JSONSerialization.jsonObject(with: Data(b.h.read(file)!.utf8)) as! [String: Any]
            if restarts { check(old.removeValue(forKey: "comes") != nil); b.h.write(file, String(decoding: try JSONSerialization.data(withJSONObject: old), as: UTF8.self)); b.again() }
            b.h.write(".config/autopilot-app/config.json", json: [:])
            for _ in 0 ..< 2 { equal(b.waiting(), ["The door is blue."]); equal(b.read().more, 0); equal(b.read().replies.count { !$0.isRead && $0.isTold && !$0.returns }, 7); b.again() }
            // What one of them says next is a line.
            all[3].note(agent, as: "user"); all[3].say("It is in.", end: true); all[3].end(); b.chat("c3", all[3]); equal(b.waiting().sorted(), ["It is in.", "The door is blue."])
        }
    }),
    ("inbox: a word that equals the last one tells nothing, unless the user wrote in between", {
        for goes in [true, false] {
            let b = Box(); var s = turn("All quiet.", ago: 400); b.chat("a", s); equal(b.waiting(), ["All quiet."]); if goes { b.hub.unseen(b.read().waiting) } else { b.dismiss() }
            for _ in 0 ..< 3 { s.user("tick", source: "system", kind: "x", ["turnOrigin": "scheduled"]); s.say("All quiet.", end: true); s.end(); b.chat("a", s); equal(b.waiting(), []); equal(b.read().replies.map(\.isRead), [!goes]) }
            b.again(); equal(b.waiting(), [])
            s.user("Again"); s.say("All quiet.", end: true); s.end(); b.chat("a", s); equal(b.waiting(), ["All quiet."])
            // Said once more in the moment in which the user lets go of its line: that line is gone all the same.
            let old = b.read().waiting
            for _ in 0 ..< 2 { s.user("tick", source: "system", kind: "x", ["turnOrigin": "scheduled"]); s.say("All quiet.", end: true); s.end(); b.chat("a", s); _ = b.read() }
            check(b.read().waiting != old); if goes { b.hub.unseen(old) } else { b.hub.dismiss(old) }
            equal(b.waiting(), []); equal(b.read().replies.map(\.isRead), [!goes])
        }
    }),
    ("inbox: words in the middle of a turn are none, also where its thinking says first that it is over, nor while a hook may send it on", {
        for comes in [Comes.everything, .finished] {
            let b = Box(comes); var s = young(); s.user("Go", after: 0.01); s.say("I look at the door first."); b.chat("a", s, status: "busy"); equal(b.waiting(), [])
            s.messages += 1
            s.record(["type": "assistant", "message": ["id": "m\(s.messages)", "role": "assistant", "model": "claude", "stop_reason": "end_turn", "content": [["type": "thinking", "thinking": "x"]]]], after: 0.01)
            b.chat("a", s, status: "busy"); equal(b.waiting(), [])
            s.record(["type": "assistant", "message": ["id": "m\(s.messages)", "role": "assistant", "model": "claude", "stop_reason": "end_turn", "content": [["type": "text", "text": "The door is blue."]]]], after: 0.01)
            // The hooks still run.
            b.chat("a", s, status: "busy"); equal(b.waiting(), [])
            s.end(); b.chat("a", s); equal(b.waiting(), ["The door is blue."])
        }
    }),
    ("inbox: a word that the Stop hook told first comes once", {
        let b = Box(); var s = Script(at: Date() - 3); let busy = s.clock; s.user("Go", after: 0.01); s.say("The door is blue.", end: true); b.h.chat("a", s, status: "busy", ["name": "A", "statusUpdatedAt": Int(busy.timeIntervalSince1970 * 1000)]); equal(b.waiting(), [])
        b.hub.stopped(Stopped(hook: try! JSONSerialization.data(withJSONObject: ["session_id": "a", "hook_event_name": "Stop", "last_assistant_message": "The door is blue.", "background_tasks": [["id": "x1", "type": "subagent", "status": "running"]], "session_crons": []]))!)
        equal(b.waiting(), ["The door is blue."]); b.hub.unseen(b.read().waiting); equal(b.waiting(), [])
        // The log and the chat's own file say it a moment later.
        s.end(); b.chat("a", s); equal(b.waiting(), []); equal(b.read().replies.count, 1)
    }),
    ("inbox: only what is finished: while agents work an answer waits with them; a small one gives way to what comes next", {
        for (words, kept) in [("Three look at the door.", false), ("The door:\n\n" + String(repeating: "A long part of an answer to the user. ", count: 12), true)] {
            let b = Box(.finished); var s = young(); s.user("Go", after: 0.01); s.start(agent: agent); s.say(words, end: true); s.end(agents: 1); b.chat("a", s)
            equal(b.waiting(), []); equal(b.read().replies.map(\.isRead), [false])
            s.note(agent); s.note(agent, as: "user"); s.say("All is blue.", end: true); s.end(); b.chat("a", s); equal(b.waiting().last, "All is blue."); equal(b.read().waiting.count, kept ? 2 : 1); equal(b.read().replies.count, kept ? 2 : 1)
        }
        // What agents say in between is in nobody's way: only the last word waits.
        let b = Box(.finished); var s = young(); s.user("Go", after: 0.01); s.start(agent: agent); s.start(agent: "a1111111111111111"); s.say("Two look.", end: true); s.end(agents: 2)
        s.note(agent, as: "user"); s.say("One is back. " + String(repeating: "It says much. ", count: 40), end: true); s.end(agents: 1); b.chat("a", s); equal(b.waiting(), [])
        s.note("a1111111111111111", as: "user"); s.say("Both are back.", end: true); s.end(); b.chat("a", s); equal(b.waiting(), ["Both are back."])
        // A timer that says nothing for the user is no news, and does not take the place of an answer.
        s = turn("First.", ago: 100); s.user("tick", source: "system", kind: "x", ["turnOrigin": "scheduled"]); s.say("All quiet.", end: true); s.end(); b.chat("b", s); equal(b.waiting(), ["First.", "Both are back."])
        b.dismiss(); equal(b.waiting(), []); equal(b.read().replies.first { $0.chatId == "b" }.map { [$0.line, "\($0.isRead)"] }, ["All quiet.", "true"])
    }),
    ("inbox: what was told and not seen stays unread behind whatever its chat says next, as one, until the user saw the chat", {
        let long = "The door is blue. " + String(repeating: "It has two coats by now. ", count: 20)
        func tick(_ s: inout Script, _ words: String) { s.user("tick", source: "system", kind: "x", ["turnOrigin": "scheduled"]); s.say(words, end: true); s.end() }
        /// What the list has of the chat.
        func list(_ b: Box, _ id: String = "a") -> [String] { b.read().replies.filter { $0.chatId == id }.map { "\($0.line) \($0.isRead ? "read" : $0.isTold ? "told" : "waits")" } }
        func bytes(_ b: Box) -> Int { b.h.read(file)?.utf8.count ?? 0 }
        func first() -> (Box, Script) { let b = Box(.finished), s = turn(long); b.chat("a", s); b.hub.unseen(b.read().waiting); return (b, s) }
        var (b, s) = first()
        equal(b.hub.hasChanged(), true); equal(b.waiting(), []); equal(list(b), ["The door is blue. told"]); b.again(); equal(b.waiting(), []); equal(list(b), ["The door is blue. told"])
        // A timer that found nothing is no news, but it is not the end of what nobody saw. Also when it says the same each time.
        for words in ["All quiet.", "All quiet.", "Still quiet.", "All quiet."] { tick(&s, words); b.chat("a", s); equal(b.waiting(), []); equal(list(b), ["\(words) told"]); b.again(); equal(list(b), ["\(words) told"]) }
        // In the middle of the next turn, too, and after an error that is over.
        s.user("tick", source: "system", kind: "x", ["turnOrigin": "scheduled"]); s.say("I look."); b.chat("a", s, status: "busy"); equal(list(b), ["All quiet. told"])
        s.say("It stopped.", extra: ["isApiErrorMessage": true, "error": "server_error"]); b.chat("a", s); equal(b.waiting(), ["It stopped."])
        s.user("tick", source: "system", kind: "x", ["turnOrigin": "scheduled"]); s.say("I look."); b.chat("a", s, status: "busy"); equal(b.waiting(), []); equal(list(b).count, 1); check(list(b)[0].hasSuffix("told"), list(b)[0])
        s.say("Quiet again.", end: true); s.end(); b.chat("a", s); equal(b.waiting(), []); equal(list(b), ["Quiet again. told"])
        // Seen on the page: read, and what comes to it is no reason to begin again.
        b.hub.dismiss(b.read().replies.map(\.id)); equal(list(b), ["Quiet again. read"]); tick(&s, "All quiet."); b.chat("a", s); equal(list(b), ["All quiet. read"]); b.again(); equal(list(b), ["All quiet. read"])
        // The user writes there, or has it in front.
        (b, s) = first(); tick(&s, "All quiet."); b.chat("a", s); equal(list(b), ["All quiet. told"]); s.user("Thanks"); b.chat("a", s, status: "busy"); equal(list(b), ["All quiet. read"])
        (b, s) = first(); tick(&s, "All quiet."); b.chat("a", s); equal(list(b), ["All quiet. told"]); b.hub.inFront = "a"; _ = b.read(); b.hub.inFront = nil; equal(list(b), ["All quiet. read"])
        // The next real news waits as ever, and stands there alone. Dismissed, the chat is read.
        (b, s) = first(); tick(&s, "result: the bell rings"); b.chat("a", s); equal(b.waiting(), ["result: the bell rings"]); equal(list(b), ["the bell rings waits"]); b.dismiss(); equal(list(b), ["the bell rings read"]); b.again(); equal(list(b), ["the bell rings read"])
        // The chat ends: still there, a week long.
        (b, s) = first(); tick(&s, "All quiet."); b.chat("a", s); _ = b.read(); b.chat("a", s, ["pid": 999_999]); equal(list(b), ["All quiet. told"]); b.again(); equal(list(b), ["All quiet. told"]); equal(b.waiting(), [])
        // It says more in the same reply: that is news.
        (b, s) = first(); s.record(["type": "user", "isMeta": true, "message": ["role": "user", "content": "Stop hook feedback: check it"]]); s.say("Checked.", end: true); s.end(); b.chat("a", s); equal(b.read().waiting.count, 1)
        // A chat that goes on for days: one when its lines went, and never more than five that wait; one if everything comes.
        for (comes, goes) in [(Comes.finished, true), (.finished, false), (.everything, true), (.everything, false)] {
            b = Box(comes); s = turn(long, ago: 900); b.chat("a", s); _ = b.read(); var size = 0
            for n in 1 ... 40 { tick(&s, "result: part \(n) of the frame is painted"); b.chat("a", s); let i = b.read(); if goes { b.hub.unseen(i.waiting) }; if n == 10 { _ = b.read(); size = bytes(b) } }
            equal(list(b).count, goes || comes == .everything ? 1 : 5); equal(list(b).first, "part 40 of the frame is painted " + (goes ? "told" : "waits")); check(bytes(b) < size + 200, "\(bytes(b)) after \(size)")
            b.hub.dismiss(b.read().replies.map(\.id)); equal(list(b), ["part 40 of the frame is painted read"])
        }
    }),
    ("inbox: what went by itself comes back once, also over a new start, and a word that stands for others as long as one of them did not", {
        func tick(_ s: inout Script, _ words: String) { s.user("tick", source: "system", kind: "x", ["turnOrigin": "scheduled"]); s.say(words, end: true); s.end() }
        func list(_ b: Box) -> [String] { b.read().replies.map { "\($0.line) \($0.isRead ? "read" : $0.isTold ? "told" : "waits")\($0.returns ? ", returns" : "")" } }
        func first() -> (Box, Script) { let b = Box(.finished), s = turn("The door is blue. " + String(repeating: "It has two coats by now. ", count: 20)); b.chat("a", s); b.hub.unseen(b.read().waiting); return (b, s) }
        var (b, s) = first()
        equal(list(b), ["The door is blue. told, returns"]); b.again(); equal(list(b), ["The door is blue. told, returns"])
        // It stands there again, and goes again.
        b.hub.returned(b.read().replies.map(\.id)); equal(list(b), ["The door is blue. waits"]); equal(b.read().waiting.count, 1)
        b.hub.unseen(b.read().waiting); equal(list(b), ["The door is blue. told"]); b.again(); equal(list(b), ["The door is blue. told"])
        // The app ends while it stands there: that was the second time.
        (b, s) = first(); b.hub.returned(b.read().replies.map(\.id)); b.again(); equal(list(b), ["The door is blue. told"])
        // A timer that found nothing stands for it, and does not bring it back. Real news is something else.
        tick(&s, "All quiet."); b.chat("a", s); equal(list(b), ["All quiet. told"]); tick(&s, "All quiet."); b.chat("a", s); equal(list(b), ["All quiet. told"])
        tick(&s, "result: the bell rings"); b.chat("a", s); equal(list(b), ["the bell rings waits, returns"])
        // Nobody has seen the first one again yet, so what stands for it comes back, once.
        (b, s) = first(); tick(&s, "All quiet."); b.chat("a", s); equal(list(b), ["All quiet. told, returns"]); tick(&s, "All quiet."); b.chat("a", s); equal(list(b), ["All quiet. told, returns"])
        b.hub.returned(b.read().replies.map(\.id)); equal(list(b), ["All quiet. told"]); tick(&s, "Still quiet."); b.chat("a", s); equal(list(b), ["Still quiet. told"])
        // Read is read.
        (b, s) = first(); b.dismiss(); b.hub.dismiss(b.read().replies.map(\.id)); equal(list(b), ["The door is blue. read"]); b.hub.returned(b.read().replies.map(\.id)); equal(list(b), ["The door is blue. read"])
    }),
    ("inbox: never autopilot, a script, a folder for the moment, an agent, or the same twice", {
        let b = Box(), s = turn("The door is blue.")
        b.chat("sdk", s, ["entrypoint": "sdk-cli"]); b.chat("pilot", s, ["name": "autopilot-door"]); b.chat("known", s); b.chat("now", s)
        b.h.write(".claude/autopilot/state.json", json: ["history": [["session_id": "known"]], "session": ["session_id": "now", "item": "x"]])
        for (n, cwd) in ["/private/tmp", "/private/tmp/x", "/tmp/x", "/private/var/folders/ab/T/tmp.x", "/var/folders/ab"].enumerated() { b.chat("t\(n)", s, ["cwd": cwd]) }
        var side = turn("Mine."); side.record(["type": "assistant", "isSidechain": true, "message": ["id": "x", "stop_reason": "end_turn", "content": [["type": "text", "text": "an agent's"]]]]); b.chat("mine", side, ["cwd": "/private/tmpx"])
        equal(b.read().replies.map(\.text), ["Mine."]); b.dismiss()
        // Nor do they stand among the chats, where they would be counted.
        equal(b.hub.read().chats.map(\.id), ["mine"])
        // What they ask is let go at once, or their hooks would wait for an answer that cannot come.
        func ask(_ chat: String) -> Asked { Asked(hook: try! JSONSerialization.data(withJSONObject: ["session_id": chat, "tool_name": "Bash", "tool_input": ["command": "make"]]), at: Date())! }
        b.hub.asked = [ask("now"), ask("pilot"), ask("sdk"), ask("t1"), ask("mine")]; _ = b.hub.read(); equal(b.hub.closed.map(\.chatId).sorted(), ["now", "pilot", "sdk", "t1"]); b.hub.asked = []
        // Continued under another id: the same messages stand in two files, and one of them was read.
        var two = side; b.chat("copy", side); equal(b.waiting(), []); two.user("On"); two.say("New.", end: true); two.end(); b.chat("copy", two); equal(b.waiting(), ["New."]); b.dismiss()
        // The same words again are one reply, the new one; those of another chat are another.
        two.user("Again"); two.say("New.", end: true); two.end(); b.chat("copy", two); equal(b.waiting(), ["New."]); equal(b.read().replies.count { $0.text == "New." }, 1)
        var other = Script(at: Date() - 10); other.messages = 50; other.user("Go"); other.say("New.", end: true); other.end(); b.chat("other", other); equal(b.waiting(), ["New.", "New."])
        // Its own chat turned out to be autopilot's.
        b.h.write(".claude/autopilot/state.json", json: ["history": [["session_id": "known"], ["session_id": "now"]], "session": ["session_id": "copy", "item": "x"]]); equal(b.read().replies.map(\.chatId).sorted(), ["mine", "other"])
    }),
    ("large: a new reply in a long chat costs only itself, and the list stays small", {
        let b = Box(); var s = Script(at: Date() - 900); for n in 1...300 { s.user("Go"); s.say("Reply \(n). " + String(repeating: "word ", count: 200), end: true); s.end() }
        b.chat("a", s); _ = b.read(); b.dismiss(); b.hub.inFront = "a"; _ = b.read(); b.hub.inFront = nil; equal(b.read().replies.count, 1); let size = b.h.read(file)!.utf8.count; check(size < 5000, "\(size)")
        let path = b.h.path + "/.claude/projects/-work-shop/a.jsonl", old = s.text.utf8.count; s.user("Go"); s.say("One more.", end: true); s.end()
        let f = FileHandle(forWritingAtPath: path)!; f.seekToEndOfFile(); f.write(Data(s.text.utf8.dropFirst(old))); try f.close()
        let t = Date(); equal(b.waiting(), ["One more."]); let took = Date().timeIntervalSince(t); check(took < 0.1, "\(took) s")
    }),
]
