import Darwin
import Foundation
@testable import HubCore

// The listening end with everything real but Claude: the hook lines of app/hooks/settings.json run in a shell, `nc` carries the
// words, and the chats are living processes with the files that Claude Code would write, in an invented home folder.

final class Yard: @unchecked Sendable {
    /// Short, because the name of a socket may only have 103 letters.
    let home = "/tmp/nh-" + String(UUID().uuidString.prefix(8)).lowercased()
    private var chats: [String: Process] = [:]
    private var hooks: [Hook] = []
    private(set) var watch: Watch!
    private let lock = NSLock()
    private var all: [Watch.Event] = []

    /// `listens`: with the listening end alone; else the whole app does it. `ears`: how the system is asked to tell of files.
    init(listens: Bool = true, every: Double = Watch.every, ears: Watch.Ears? = nil) {
        try! FileManager.default.createDirectory(atPath: home + "/.claude/sessions", withIntermediateDirectories: true)
        watch = Watch(home: home, every: every) { [weak self] e in self?.lock.withLock { self?.all.append(e) } }
        if let ears { watch.ears = ears }
        if listens { check(watch.listen()); watch.start() }
    }
    deinit {
        watch.hangUp()
        watch.stop()
        hooks.forEach { $0.end() }
        chats.values.forEach { $0.terminate() }
        try? FileManager.default.removeItem(atPath: home)
    }

    var socket: String { Desk.socket(home: home) }
    var news: Watch.News? { lock.withLock { all.reversed().compactMap { if case let .news(n) = $0 { n } else { nil } }.first } }
    /// Every state that the main thread heard of.
    var everything: [Watch.News] { lock.withLock { all.compactMap { if case let .news(n) = $0 { n } else { nil } } } }
    /// How often the main thread heard of a new state.
    var told: Int { lock.withLock { all.count { if case .news = $0 { true } else { false } } } }
    var notices: [Desk.Notice] { lock.withLock { all.compactMap { if case let .notice(n) = $0 { n } else { nil } } } }
    var pings: [Int] { lock.withLock { all.compactMap { if case let .ping(n) = $0 { n } else { nil } } } }
    var late: Int { lock.withLock { all.count { if case .tooLate = $0 { true } else { false } } } }

    /// A chat with this status. The first time its process begins.
    func chat(_ id: String, _ status: String, _ more: [String: Any] = [:]) {
        let p = chats[id] ?? start(id)
        write(".claude/sessions/\(p.processIdentifier).json", ["pid": Int(p.processIdentifier), "procStart": Self.start(p.processIdentifier), "sessionId": id, "cwd": "/work/garden", "kind": "interactive", "entrypoint": "claude-desktop",
              "hostSessionId": "local_" + id, "name": id, "status": status, "startedAt": 1, "statusUpdatedAt": Int(Date().timeIntervalSince1970 * 1000), "updatedAt": Int(Date().timeIntervalSince1970 * 1000)].merging(more) { $1 })
    }
    private func start(_ id: String) -> Process {
        let p = Process()
        (p.executableURL, p.arguments) = (URL(fileURLWithPath: "/bin/sleep"), ["300"])
        try! p.run()
        chats[id] = p
        return p
    }
    /// Its process is gone, and its file stays.
    func kill(_ id: String) { Darwin.kill(chats[id]!.processIdentifier, SIGKILL); chats[id]!.waitUntilExit() }
    /// The chat goes on in another process.
    func restart(_ id: String, _ status: String) {
        if let p = chats[id] { try? FileManager.default.removeItem(atPath: home + "/.claude/sessions/\(p.processIdentifier).json"); p.terminate(); p.waitUntilExit() }
        chats[id] = nil
        chat(id, status)
    }
    private static func start(_ pid: pid_t) -> String {
        var t = tm(), s = time_t(LiveProcess(pid)!.started.timeIntervalSince1970), b = [CChar](repeating: 0, count: 64)
        gmtime_r(&s, &t)
        strftime(&b, 64, "%a %b %d %H:%M:%S %Y", &t)
        return b.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
    }

    func write(_ name: String, _ j: [String: Any]) {
        let p = home + "/" + name
        try! FileManager.default.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try! JSONSerialization.data(withJSONObject: j).write(to: URL(fileURLWithPath: p), options: .atomic)
    }
    /// One more record in the transcript.
    func tell(_ id: String, _ role: String, _ content: [[String: Any]], _ more: [String: Any] = [:], ends: Bool = false) {
        let p = home + "/.claude/projects/-work-garden/\(id).jsonl", f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var m: [String: Any] = ["role": role, "content": content]
        if role == "assistant" { m.merge(["id": UUID().uuidString, "stop_reason": ends ? "end_turn" : "tool_use"]) { $1 } }
        let line = try! JSONSerialization.data(withJSONObject: ["type": role, "timestamp": f.string(from: Date()), "message": m].merging(more) { $1 }) + Data("\n".utf8)
        try! FileManager.default.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        if let h = FileHandle(forWritingAtPath: p) { h.seekToEndOfFile(); h.write(line); try! h.close() } else { try! line.write(to: URL(fileURLWithPath: p)) }
    }
    func call(_ id: String, _ command: String, as call: String) { tell(id, "assistant", [["type": "tool_use", "id": call, "name": "Bash", "input": ["command": command]]]) }
    func result(_ id: String, of call: String) { tell(id, "user", [["type": "tool_result", "tool_use_id": call, "content": "ok"]]) }

    /// Runs the line of the settings as Claude Code would.
    func hook(_ event: String, _ input: Data, _ more: [String: String] = [:]) -> Hook {
        let h = Hook(["/bin/sh", "-c", Self.lines[event]!], input, ["HOME": home, "PATH": "/usr/bin:/bin"].merging(more) { $1 })
        hooks.append(h)
        return h
    }
    func ask(_ id: String, _ command: String, _ more: [String: String] = [:], folder: String = "/work/garden") -> Hook { hook("PermissionRequest", Scenes.hook(id, "Bash", ["command": command], folder: folder), more) }
    func stop(_ id: String, folder: String = "/work/garden") -> Hook { hook("Stop", Scenes.hook(id, "", [:], folder: folder, event: "Stop")) }
    func show(_ title: String, _ text: String, as kind: String = "status") -> Hook {
        let h = Hook(["/bin/sh", Self.folder + "/show.sh", kind, title, text], Data(), ["HOME": home, "PATH": "/usr/bin:/bin"])
        hooks.append(h)
        return h
    }
    private static let folder = ((#filePath as NSString).deletingLastPathComponent as NSString).deletingLastPathComponent + "/hooks"
    private static let lines: [String: String] = {
        let j = (try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: folder + "/settings.json")))) as! [String: Any]
        return (j["hooks"] as! [String: [[String: Any]]]).mapValues { ($0[0]["hooks"] as! [[String: Any]])[0]["command"] as! String }
    }()

    /// The requests that the state shows, the oldest first.
    var open: [Ask] { news.map { n in n.asks.filter { a in n.state.chats.contains { $0.needs?.request == a.id.uuidString } } } ?? [] }
    /// Waits for the open requests to be these commands.
    func isOpen(_ commands: [String], within s: Double = 2) -> Bool { wait(s) { open.map(\.command) == commands } }
    func answer(_ id: UUID, _ a: Answer) -> Bool { said { watch.answer(id, a, done: $0) } }
    func reply(_ chat: String, _ words: String) -> Bool { said { watch.reply(to: chat, words, done: $0) } }
    private func said(_ f: (@escaping @Sendable (Bool) -> Void) -> Void) -> Bool {
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var ok = false
        f { ok = $0; done.signal() }
        done.wait()
        return ok
    }
}

final class Hook {
    let process = Process()
    private let out = Pipe(), err = Pipe()
    /// Reads along, or a long answer would fill the pipe and never end.
    private final class Heard: @unchecked Sendable { var out = Data(), err = Data(); let all = DispatchGroup() }
    private let heard = Heard()
    init(_ a: [String], _ input: Data, _ environment: [String: String]) {
        let into = Pipe()
        (process.executableURL, process.arguments, process.environment) = (URL(fileURLWithPath: a[0]), Array(a[1...]), environment)
        (process.standardInput, process.standardOutput, process.standardError) = (into, out, err)
        try! process.run()
        let (h, o, e) = (heard, out.fileHandleForReading, err.fileHandleForReading)
        DispatchQueue.global().async(group: h.all) { h.out = o.readDataToEndOfFile() }
        DispatchQueue.global().async(group: h.all) { h.err = e.readDataToEndOfFile() }
        try? into.fileHandleForWriting.write(contentsOf: input)
        try? into.fileHandleForWriting.close()
    }
    /// What it said and its exit code, or nil if it still runs then.
    func end(within s: Double) -> (code: Int32, out: String, err: String)? {
        guard wait(s, until: { !process.isRunning }) else { return nil }
        heard.all.wait()
        return (process.terminationStatus, String(decoding: heard.out, as: UTF8.self), String(decoding: heard.err, as: UTF8.self))
    }
    /// Ends the shell and its `nc`.
    func end() { for p in Self.below(process.processIdentifier) + [process.processIdentifier] { kill(p, SIGKILL) } }
    private static func below(_ pid: pid_t) -> [pid_t] {
        var all = [pid_t](repeating: 0, count: 64)
        return Array(all[0 ..< max(0, Int(proc_listchildpids(pid, &all, 64 * 4)))]).flatMap { [$0] + below($0) }
    }
}

private extension Ask { var command: String { if case let .run(c) = can { c.shown } else { "" } } }
func wait(_ most: Double, until ok: () -> Bool) -> Bool {
    let end = Date() + most
    while Date() < end { if ok() { return true }; usleep(10_000) }
    return ok()
}
private func said(_ h: Hook, within s: Double = 2, line: Int = #line) -> String {
    guard let e = h.end(within: s) else { check(false, "it still waits", line: line); return "" }
    check(e.code == 0 && e.err.isEmpty, "\(e)", line: line)
    return e.out
}

@MainActor let deskTests: [Test] = [
    ("with notifications off no chat waits for an answer from here, from the moment the file says so", {
        let y = Yard()
        y.chat("a", "waiting")
        let h = y.ask("a", "make a")
        check(wait(3) { y.news?.asks.count == 1 }); usleep(300_000)
        check(h.process.isRunning)
        try Settings.set(.notifies, false, home: y.home)
        same(h.end(within: 4)?.out, "")
        check(wait(2) { y.news?.settings.notifies == false && y.news?.asks.isEmpty == true })
        try Settings.set(.notifies, true, home: y.home)
        check(wait(4) { y.news?.settings.notifies == true })
        let again = y.ask("a", "make b")
        check(wait(3) { y.news?.asks.count == 1 }); usleep(300_000)
        check(again.process.isRunning)
    }),
    ("a request is answered once, and only the one that was meant", {
        let y = Yard()
        for c in ["a", "b"] { y.chat(c, "busy") }
        let one = y.ask("a", "make a")
        // The hook is faster than the chat's own file: not open yet, not closed either.
        check(!y.isOpen(["make a"], within: 0.6) && one.process.isRunning)
        check(!y.answer(y.news!.asks[0].id, .allow) && one.process.isRunning, "nobody has seen it yet")
        y.chat("a", "waiting")
        check(y.isOpen(["make a"]))
        y.chat("b", "waiting")
        let two = y.ask("b", "make b")
        check(y.isOpen(["make a", "make b"]))
        let ids = y.open.map(\.id)
        same(y.news!.state.chats.map(\.needs?.request).compactMap(\.self).sorted(), ids.map(\.uuidString).sorted())
        check(y.answer(ids[1], .deny("tup")))
        check(said(two).contains("They wrote: tup") && one.process.isRunning)
        // Once is once, also for the same answer, and an unknown number is nobody's.
        check(!y.answer(ids[1], .deny("tup")) && !y.answer(UUID(), .allow))
        // What does not fit the request says nothing, and it stays open.
        check(!y.answer(ids[0], .answers(["x"])) && !y.answer(ids[0], .always) && one.process.isRunning)
        check(y.answer(ids[0], .allow))
        same(said(one), #"{"hookSpecificOutput":{"decision":{"behavior":"allow"},"hookEventName":"PermissionRequest"}}"#)
        check(!y.answer(ids[0], .allow))
    }),
    ("answered in the chat: closed within two seconds, without a word", {
        let y = Yard()
        y.chat("a", "waiting")
        y.call("a", "make a", as: "t1")
        let h = y.ask("a", "make a")
        check(y.isOpen(["make a"]))
        // Yes in the chat; the command runs.
        y.chat("a", "busy")
        let from = Date()
        same(said(h), "")
        check(Date().timeIntervalSince(from) < 2 && y.isOpen([]))
        // The chat asks again and waits, but this call has its result: also closed.
        y.chat("a", "waiting")
        y.call("a", "make b", as: "t2")
        let next = y.ask("a", "make b")
        check(y.isOpen(["make b"]))
        y.result("a", of: "t2")
        same(said(next), "")
        check(y.isOpen([]))
    }),
    ("answered in the chat a moment before the Return in the notch: the Return does nothing", {
        let y = Yard()
        y.chat("a", "waiting")
        let h = y.ask("a", "make a")
        check(y.isOpen(["make a"]))
        let id = y.open[0].id
        y.chat("a", "busy")
        check(!y.answer(id, .allow))
        same(said(h), "")
    }),
    ("a hook that is gone takes its request with it", {
        let y = Yard()
        y.chat("a", "waiting")
        let h = y.ask("a", "make a")
        check(y.isOpen(["make a"]))
        let id = y.open[0].id
        h.end()
        // By itself, not only when somebody tries to answer it.
        check(y.isOpen([]) && !y.answer(id, .allow))
    }),
    ("chats that nobody watches stay silent, and none of them hangs", {
        let y = Yard()
        for c in ["a", "script", "pilot"] { y.chat(c, "waiting") }
        y.chat("script", "waiting", ["entrypoint": "sdk-cli"])
        y.write(".claude/autopilot/state.json", ["enabled": false, "last_tick": Date().timeIntervalSince1970, "session": ["session_id": "pilot"]])
        // These variables end the line before it says anything.
        for v in [["AUTOPILOT_SESSION": ""], ["AUTOPILOT_SESSION": "1"], ["CLAUDE_POPUP_OFF": "1"], ["CLAUDE_CODE_ENTRYPOINT": "sdk-cli"], ["CLAUDE_CODE_ENTRYPOINT": "claude-desktop", "CLAUDE_CODE_SESSION_ATTENDED": "0"]] { same(said(y.ask("a", "make a", v), within: 0.5), "") }
        for folder in ["/private/tmp/x", "/private/tmp", "/tmp/x", "/private/var/folders/ab/cd/T/x", "/var/folders/x", "/Users/x/T/tmp.AbC"] { same(said(y.ask("a", "make a", folder: folder), within: 0.5), "") }
        // A chat that the app hides and that gets this far all the same is let go at once.
        same(said(y.ask("script", "make a"), within: 0.5), "")
        same(said(y.ask("pilot", "make a"), within: 0.5), "")      // autopilot's own chat
        check(y.news?.asks.isEmpty ?? true)
        same(said(y.ask("unknown", "make a")), "")
        let h = y.ask("a", "make a", ["CLAUDE_POPUP_OFF": "", "CLAUDE_CODE_ENTRYPOINT": "claude-desktop", "CLAUDE_CODE_SESSION_ATTENDED": "1"])
        check(y.isOpen(["make a"]) && h.process.isRunning)
        check(!Desk.isScratch("/Users/x/tmp/a") && !Desk.isScratch("/work/private/tmp"))
    }),
    ("an agent of a chat, and a chat in the background, are not held up: Claude asks itself", {
        let y = Yard()
        y.chat("a", "waiting"); y.chat("b", "waiting", ["kind": "bg"])
        var j = try JSONSerialization.jsonObject(with: Scenes.hook("a", "Bash", ["command": "make a"])) as! [String: Any]
        j["agent_id"] = "x7"
        let from = Date()
        same(said(y.hook("PermissionRequest", try JSONSerialization.data(withJSONObject: j))), "")
        check(Date().timeIntervalSince(from) < 1, "\(Date().timeIntervalSince(from))")
        check(wait(2) { y.news?.agents == ["a"] && y.news?.asks.isEmpty == true })
        same(said(y.ask("b", "make b")), "")
        // The chat itself can ask at the same time.
        let own = y.ask("a", "make c")
        check(y.isOpen(["make c"]) && own.process.isRunning)
        y.chat("a", "busy")
        check(wait(8) { y.news?.agents == [] })
    }),
    ("a chat that has finished hears one reply", {
        let y = Yard()
        y.chat("a", "busy")
        y.tell("a", "assistant", [["type": "text", "text": "Done."]], ends: true)
        let old = y.stop("a")
        check(!wait(0.5) { y.news?.replies.contains("a") == true }, "it still works")
        check(!y.reply("a", "now") && old.process.isRunning)
        y.chat("a", "idle")
        check(wait(2) { y.news?.replies == ["a"] })
        // The next end of a turn leaves one more hook. Only the newest counts.
        let new = y.stop("a")
        same(old.end(within: 2)?.code, 0)
        check(new.process.isRunning && y.reply("a", "Both \"dates\"\nin my calendar, bitte schön"))
        let e = new.end(within: 2)
        check(e?.code == 2 && e?.out == "" && e?.err == "The user wrote this reply in their notch app: Both \"dates\"\nin my calendar, bitte schön\n", "\(String(describing: e))")
        check(!y.reply("a", "again"))
        check(wait(2) { y.news?.replies == [] })
        // The same chat in another process never asked for anything.
        let third = y.stop("a")
        check(wait(2) { y.news?.replies == ["a"] })
        y.restart("a", "idle")
        same(third.end(within: 3)?.code, 0)
        check(!y.reply("a", "hello"))
        // An app that dies while it writes: half a reply is none.
        let q = DispatchQueue(label: "half"), half = Yard(listens: false)
        nonisolated(unsafe) var line: Int?
        let door = Door(path: half.socket, queue: q) { @Sendable n, _ in line = n }
        check(q.sync { door.open() })
        for (words, code) in [("The user wrote this reply in their notch app: Delete nothing but", 0), ("The user wrote this reply in their notch app: Delete nothing but the copy\nend of rep", 0), ("Something else\nend of reply\n", 0), ("The user wrote this reply in their notch app: Yes\nend of reply\n", 2)] {
            let h = half.stop("a")
            check(wait(2) { q.sync { line != nil } })
            check(q.sync { door.say(line!, Data(words.utf8)) })
            q.sync { line = nil }
            let e = h.end(within: 2)
            check(e?.code == Int32(code) && e?.err == (code == 0 ? "" : "The user wrote this reply in their notch app: Yes\n"), "\(words): \(String(describing: e))")
        }
        // One that hangs holds up nobody who only tells something.
        let from = Date()
        same(half.show("a", "b").end(within: 4)?.code, 1)
        check(Date().timeIntervalSince(from) < 2.6, "\(Date().timeIntervalSince(from))")
        q.sync { door.close() }
        // Scripts end by themselves.
        y.chat("s", "idle", ["entrypoint": "sdk-cli"])
        same(y.stop("s").end(within: 2)?.code, 0)
    }),
    ("a request of several hundred KB comes through whole, with the app and without it", {
        let y = Yard(), long = String(repeating: "A line of the kite's plan, \"quoted\".\n", count: 9000)
        check(long.utf8.count > 300_000)
        y.chat("a", "waiting")
        // Nobody can see such a file here, so it is answered in Claude; the app says so, and the hook ends when it is.
        let file = y.hook("PermissionRequest", Scenes.hook("a", "Write", ["file_path": "/work/garden/plan.txt", "content": long], folder: "/work/garden"))
        check(wait(2) { y.open.count == 1 })
        check(y.open.first?.can == .nothing && file.process.isRunning)
        y.chat("a", "busy")
        same(said(file), "")
        // An explanation as long as that would have to be shown whole, so its question is for Claude, too.
        y.chat("a", "waiting")
        let shown = y.hook("PermissionRequest", Scenes.hook("a", "AskUserQuestion", ["questions": [["question": "Which?", "header": "Plan", "multiSelect": false, "options": [["label": "This", "description": long], ["label": "That", "description": "short"]]]]], folder: "/work/garden"))
        check(wait(2) { y.open.count == 1 })
        check(y.open.first?.can == .nothing && shown.process.isRunning)
        y.chat("a", "busy")
        same(said(shown), "")
        // A request as long as that is answered where the length is in what nobody has to see, and its answer carries all of it back.
        y.chat("a", "waiting")
        let ask = y.hook("PermissionRequest", Scenes.hook("a", "AskUserQuestion", ["metadata": ["source": long], "questions": [["question": "Which?", "header": "Plan", "multiSelect": false, "options": [["label": "This", "description": "all of it"], ["label": "That", "description": "short"]]]]], folder: "/work/garden"))
        check(wait(2) { y.open.count == 1 })
        guard let id = y.open.first?.id else { return check(false, "it did not come") }
        check(y.answer(id, .answers(["This"])))
        let out = said(ask), j = try JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: [String: Any]]
        let input = (j?["hookSpecificOutput"]?["decision"] as? [String: Any])?["updatedInput"] as? [String: Any]
        same(input?["answers"] as? [String: String], ["Which?": "This"])
        check(out.utf8.count > 300_000 && (input?["metadata"] as? [String: String])?["source"] == long)
        y.watch.hangUp()
        same(said(y.hook("PermissionRequest", Scenes.hook("a", "Write", ["file_path": "/x", "content": long], folder: "/work/garden")), within: 1), "")
    }),
    ("the app goes away, or is not there: every chat goes on as if there were no app", {
        let y = Yard()
        for c in ["a", "b"] { y.chat(c, "waiting") }
        let a = y.ask("a", "make a")
        check(y.isOpen(["make a"]))
        y.tell("b", "assistant", [["type": "text", "text": "Done."]], ends: true)
        y.chat("b", "idle")
        let b = y.stop("b")
        check(wait(2) { y.news?.replies == ["b"] })
        y.watch.hangUp()
        same(said(a), "")
        same(b.end(within: 1)?.code, 0)
        check(!FileManager.default.fileExists(atPath: y.socket))
        same(said(y.ask("a", "make a"), within: 0.5), "")
        same(y.stop("b").end(within: 0.5)?.code, 0)
        same(y.show("a", "b").end(within: 0.5)?.code, 1)
    }),
    ("show.sh hears whether it was shown, and the words arrive as they are", {
        let y = Yard()
        for (title, text) in [("Autopilot could not stop its session", "Look at \"pilot\" \\ in $HOME, `ls`, 100% 'so'"), ("Zwölf\tÄpfel", "eins\nzwei\r\n\ndrei 🌱"), ("%s %d \\n", "-n")] {
            let n = y.notices.count, h = y.show(title, text)
            check(wait(1) { y.notices.count == n + 1 })
            guard let got = y.notices.last else { return }
            // A tab is no sign for a title, the rest is there letter by letter.
            same(got.title, title.replacingOccurrences(of: "\t", with: ""))
            same(got.text, text.replacingOccurrences(of: "\r", with: ""))
            y.watch.shown(got.id)
            same(h.end(within: 0.5)?.code, 0)
        }
        // Shown by nobody: the caller has to know soon.
        let from = Date(), h = y.show("a", "b")
        same(h.end(within: 2)?.code, 1)
        check(Date().timeIntervalSince(from) < 1.3, "\(Date().timeIntervalSince(from))")
        same(y.late, 1)
        // Half a letter at the end, control signs, and nothing at all.
        let cut = y.show("a\u{1B}[31m", "schö")
        check(wait(1) { y.notices.last?.title == "a[31m" })
        y.watch.shown(y.notices.last!.id)
        same(cut.end(within: 1)?.code, 0)
        // Chats that began with the hooks from before are quiet and fine; nobody else gets a yes for nothing.
        let n = y.notices.count
        for (title, text) in [("", ""), ("only a title", ""), ("", "only words"), ("\u{1B}", "a")] { same(y.show(title, text).end(within: 1)?.code, 1) }
        for (kind, code) in [("update", 0), ("alert", 0), ("", 1), ("other", 1)] { same(y.show("a", "b", as: kind).end(within: 1)?.code, Int32(code)) }
        same(y.notices.count, n)
    }),
    ("the socket: only for the user, one app, and nonsense is hung up on", {
        let y = Yard()
        func mode(_ p: String) -> Int { (try? FileManager.default.attributesOfItem(atPath: p)[.posixPermissions] as? Int) ?? 0 }
        same(mode((y.socket as NSString).deletingLastPathComponent), 0o700)
        same(mode(y.socket), 0o600)
        let q = DispatchQueue(label: "second")
        let second = Door(path: y.socket, queue: q) { _, _ in }
        check(!q.sync { second.open() }, "two apps listen")
        // app/install.sh says nothing and hangs up, to see whether somebody is there.
        same(y.hook("PermissionRequest", Data()).end(within: 2)?.code, 0)
        // Broken, foreign and much too long.
        for d in [Data("no json".utf8), Data("{}".utf8), Data(#"{"a":"# .utf8), Data(count: 5 << 20)] { same(y.hook("PermissionRequest", d).end(within: 2)?.out, "") }
        // One that would be understood if it were read.
        same(y.hook("PermissionRequest", Data((#"{"kind":"status","title":"big","text":""# + String(repeating: "x", count: 5 << 20) + #""}"#).utf8)).end(within: 2)?.out, "")
        same(y.notices.map(\.title), [])
        same(y.show("still", "here").process.isRunning, true)
        check(wait(1) { y.notices.last?.title == "still" })
        // A socket that a killed app left behind is taken over; a file of somebody else is not.
        let left = y.home + "/left", f = socket(AF_UNIX, SOCK_STREAM, 0)
        try FileManager.default.createDirectory(atPath: left, withIntermediateDirectories: true)
        var a = sockaddr_un()
        a.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &a.sun_path) { $0.copyBytes(from: Array((left + "/ask.sock").utf8)) }
        same(withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(f, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }, 0)
        close(f)
        let heir = Door(path: left + "/ask.sock", queue: q) { _, _ in }
        check(q.sync { heir.open() })
        q.sync { heir.close() }
        try "mine".write(toFile: left + "/ask.sock", atomically: true, encoding: .utf8)
        check(!q.sync { heir.open() })
        same(try? String(contentsOfFile: left + "/ask.sock", encoding: .utf8), "mine")
        let far = Door(path: y.home + "/" + String(repeating: "x", count: 120) + "/a", queue: q) { _, _ in }
        check(!q.sync { far.open() })
    }),
]
