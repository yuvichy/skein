import AppKit
import Foundation
@testable import HubCore

// Whether the parts reach each other: hooks, inbox, the chat in front, the accounts and the links.

/// A home with an invented account and a program that takes its time to say how much of it is used.
private final class Till {
    let home = "/tmp/nh-till-" + String(UUID().uuidString.prefix(8)).lowercased()
    var program: String { home + "/claude" }
    init(slow seconds: Double) {
        let soon = ISO8601DateFormatter().string(from: Date() + 200_000)
        let week: [String: Any] = ["kind": "weekly_all", "group": "weekly", "percent": 37, "resets_at": soon, "scope": NSNull()]
        write(".claude.json", ["oauthAccount": ["accountUuid": "ann", "organizationUuid": "org-ann", "emailAddress": "ann@example.org", "planDisplayName": "Max"]])
        write("answer.json", ["type": "control_response", "response": ["subtype": "success", "request_id": "usage", "response": [
            "rate_limits_available": true, "rate_limits": ["five_hour": NSNull(), "seven_day": ["utilization": 37, "resets_at": soon], "limits": [week]]]]])
        let text = "#!/bin/sh\nread q\necho begins >> \"$HOME/asked\"\nsleep \(seconds)\ncat \"$HOME/answer.json\"; echo\necho ends >> \"$HOME/asked\"\ncat > /dev/null\n"
        try! text.write(toFile: program, atomically: true, encoding: .utf8)
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program)
    }
    deinit { try? FileManager.default.removeItem(atPath: home) }
    private func write(_ name: String, _ j: [String: Any]) {
        try! FileManager.default.createDirectory(atPath: home + "/.claude", withIntermediateDirectories: true)
        try! JSONSerialization.data(withJSONObject: j).write(to: URL(fileURLWithPath: home + "/" + name))
    }
    var asked: [String] { ((try? String(contentsOfFile: home + "/asked", encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }
}
private final class Latest: @unchecked Sendable {
    private let lock = NSLock()
    private var news: Watch.News?
    var value: Watch.News? { get { lock.withLock { news } } set { lock.withLock { news = newValue } } }
}

extension Yard {
    /// The chat ends its turn, as its transcript and its status tell it.
    func ends(_ id: String, _ words: String) {
        tell(id, "user", [["type": "text", "text": "Go"]])
        tell(id, "assistant", [["type": "text", "text": words]], ends: true)
        chat(id, "idle")
    }
    /// What the Claude app notes when the user turns to a chat.
    func focus(_ id: String, at: Int) { write("Library/Application Support/Claude/claude-code-sessions/x/y/local_\(id).json", ["sessionId": "local_" + id, "lastFocusedAt": at]) }
    /// What it writes into its log when it shows another chat.
    func shows(_ id: String) {
        let day = DateFormatter(); (day.locale, day.dateFormat) = (Locale(identifier: "en_US_POSIX"), "yyyy-MM-dd HH:mm:ss")
        let folder = home + "/Library/Logs/Claude", old = (try? String(contentsOfFile: folder + "/main.log", encoding: .utf8)) ?? ""
        try! FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try! (old + day.string(from: Date()) + " [info] [CCD] LocalSessions.setFocusedSession: sessionId=\(id)\n").write(toFile: folder + "/main.log", atomically: false, encoding: .utf8)
    }
    func replies(_ id: String) -> [Reply] { news?.state.inbox.replies.filter { $0.chatId == id } ?? [] }
    func waits(_ id: String) -> Bool { news.map { n in n.state.inbox.waiting.contains { w in n.state.inbox.replies.contains { $0.id == w && $0.chatId == id } } } ?? false }
}

@MainActor let connectTests: [Test] = [
    ("what the Stop hook says still runs reaches the core", {
        let y = Yard()
        y.chat("a", "busy")
        check(wait(5) { y.news?.state.chats.count == 1 })
        y.ends("a", "The first half is built.")
        var j = try JSONSerialization.jsonObject(with: Scenes.hook("a", "", [:], event: "Stop")) as! [String: Any]
        j["background_tasks"] = [["id": "x1", "type": "subagent", "status": "running"]]
        let h = y.hook("Stop", try JSONSerialization.data(withJSONObject: j))
        // The files know nothing of this agent.
        check(wait(5) { y.news?.state.chats.first?.running.agents == 1 }, "\(String(describing: y.news?.state.chats.first?.running))")
        // What it said is a line all the same, and one: the files tell it, too.
        same(y.news?.state.chats.first?.state, .working); check(y.waits("a")); same(y.replies("a").map(\.text), ["The first half is built."])
        h.end()
    }),
    ("what a turn brought counts for today a moment after its end, also when no file changes any more", {
        let y = Yard()
        y.chat("a", "busy")
        check(wait(5) { y.news?.state.chats.count == 1 })
        y.ends("a", "result: the door is blue")
        check(wait(8) { y.news?.state.today.chats.map(\.text) == ["the door is blue"] }, "\(y.news?.state.today.chats.map(\.text) ?? [])")
    }),
    ("what the chat in front says needs no other place, and what another one says does", {
        let y = Yard()
        // The first is a chat in the background, and the other one had the focus last, long ago.
        let away: [String: Any] = ["kind": "bg", "hostSessionId": NSNull(), "bridgeSessionId": "session_01Invented"]
        y.focus("b", at: 100); y.shows("session_01Invented")
        y.watch.front(Front.claude, getpid())
        y.chat("a", "busy", away); y.chat("b", "busy")
        check(wait(5) { y.news?.state.chats.count == 2 })
        for c in ["a", "b"] { y.ends(c, "Painted \(c)."); if c == "a" { y.chat("a", "idle", away) } }
        check(wait(5) { y.waits("b") && y.replies("a").count == 1 }, "\(y.replies("a")) \(y.replies("b"))")
        check(!y.waits("a") && y.replies("a")[0].isRead)
        // The user turns to the other one, and no hook says so.
        y.shows("local_b")
        check(wait(5) { !y.waits("b") && y.replies("b").first?.isRead == true })
        // Something else is in front: now the first one has to tell it.
        y.watch.front("com.example.paint", 1)
        y.chat("a", "busy", away); y.ends("a", "Painted once more."); y.chat("a", "idle", away)
        check(wait(5) { y.waits("a") })
    }),
    ("a Mac without any chat knows it at once, not only half a minute after the start", {
        let y = Yard()
        check(wait(5) { y.news?.state.earlier != nil }); same(y.news?.state.earlier?.count, 0)
        guard let s = y.news?.state else { return }
        same(Feed(s, [:], Clock(now: Date())) { _ in false }.input.nothing, "Nothing yet. Your next chat shows up here.")
    }),
    ("a chat that goes on after it needed the user counts from the answer", {
        let y = Yard()
        y.tell("a", "user", [["type": "text", "text": "Go"]]); y.chat("a", "waiting"); y.watch.opened(true)
        check(wait(5) { y.news?.state.chats.first?.state == .needsYou && y.news?.acts["a"] != nil }); same(y.news?.acts["a"], [])
        usleep(300_000)
        let before = Date().timeIntervalSince1970
        y.chat("a", "busy")
        check(wait(5) { y.news?.state.chats.first?.state == .working && y.news?.acts["a"]?.isEmpty == false })
        let asks = y.news?.acts["a"]?.filter { $0.kind == .ask } ?? []
        // On the page: its time counts from then, and up to then its line is thin.
        if let s = y.news?.state, let acts = y.news?.acts { let c = Feed(s, acts, Clock(now: Date())) { _ in false }.input.chats.first; check((c?.since ?? 0) >= before - 0.1, "\(c?.since ?? 0)"); check(c?.rounds.last.map { $0.from >= before - 0.1 && $0.to == nil } ?? false, "\(c?.rounds ?? [])")
            // One that asks in the very moment in which its turn begins has not worked before that.
            let from = s.chats[0].turn.startedAt!.timeIntervalSince1970, at = Feed(s, ["a": [.init(kind: .ask, from: from, to: from + 1)]], Clock(now: Date())) { _ in false }.input.chats.first; same(at?.rounds, [.init(from: from + 1, to: nil)]) }
        same(asks.count, 1); check(asks.allSatisfy { $0.to.map { $0 >= before - 0.1 && $0 <= before + 6 } ?? false }, "\(asks)")
        // When it asked is known, too: so long it did not work.
        check(asks.allSatisfy { $0.from < $0.to! - 0.2 }, "\(asks)")
        y.ends("a", "Done."); check(wait(5) { y.news?.state.chats.first?.state == .done }); same(y.news?.acts["a"]?.filter { $0.kind == .ask }, asks)
    }),
    ("a second answer in the same turn leaves the first wait as it was", {
        let y = Yard()
        func asks() -> [PageInput.Act] { y.news?.acts["a"]?.filter { $0.kind == .ask } ?? [] }
        y.tell("a", "user", [["type": "text", "text": "Go"]]); y.chat("a", "busy"); y.watch.opened(true)
        check(wait(5) { y.news?.state.chats.first?.state == .working })
        var was: [PageInput.Act] = []
        for n in 1 ... 3 {
            y.chat("a", "waiting"); check(wait(5) { y.news?.state.chats.first?.state == .needsYou }); same(asks(), was)
            _ = wait(1.1) { false }
            y.chat("a", "busy"); check(wait(5) { y.news?.state.chats.first?.state == .working && asks().count == n }, "\(asks())")
            same(Array(asks().prefix(was.count)), was); was = asks()
            _ = wait(0.3) { false }
        }
        // The line is thin at every one of them, and the time counts from the last answer.
        guard let s = y.news?.state, let acts = y.news?.acts, let c = Feed(s, acts, Clock(now: Date())) { _ in false }.input.chats.first else { return check(false, "no chat") }
        same(c.since, was.last?.to); same(c.rounds.count, 4)
        for a in was { check(!c.rounds.contains { r in r.from < a.to! - 0.01 && r.to ?? .infinity > a.from + 0.01 }, "\(a) in \(c.rounds)") }
    }),
    ("what the user let go is read, and only that", {
        let y = Yard()
        for c in ["a", "b"] { y.chat(c, "busy") }
        check(wait(5) { y.news?.state.chats.count == 2 })
        for c in ["a", "b"] { y.ends(c, "Painted \(c).") }
        check(wait(5) { y.waits("a") && y.waits("b") })
        y.watch.dismiss([y.replies("a")[0].id])
        check(wait(2) { !y.waits("a") && y.replies("a").first?.isRead == true })
        check(y.waits("b") && y.replies("b")[0].isRead == false)
    }),
    ("what went back into the notch by itself is no line again after a new start, and still unread", {
        let y = Yard(listens: false), long = "Painted. " + String(repeating: "Both coats are dry by now. ", count: 30)
        /// The app from its start, as far as it needs no window.
        @MainActor func start() -> (m: Model, watch: Watch, end: () -> Void) {
            let m = Model(place: Place(Render.macBook), material: .blend, clock: { Clock(now: Date()) }), from = CACurrentMediaTime()
            nonisolated(unsafe) var isFirst = true
            let w = Watch(home: y.home, socket: y.home + "/other.sock", writes: true) { e in
                guard case let .news(n) = e else { return }
                DispatchQueue.main.async { m.take(n); if isFirst { m.startsFresh(); isFirst = false }; m.refresh(at: CACurrentMediaTime() - from); m.changed?() }
            }
            w.serve(m) { CACurrentMediaTime() - from }
            m.changed = { [weak m] in if let m, let next = m.next { DispatchQueue.main.asyncAfter(deadline: .now() + max(0, next - (CACurrentMediaTime() - from)) + 0.001) { m.send(.time, at: CACurrentMediaTime() - from) } } }
            w.start(); turn(5) { m.state != nil }
            return (m, w, { w.stop(); m.changed = nil })
        }
        @MainActor func list(_ m: Model) -> [String] { (m.state?.inbox.replies ?? []).filter { $0.chatId == "a" }.map { "\($0.line) \(m.isNew($0))" } }
        try FileManager.default.createDirectory(atPath: y.home + "/.config/autopilot-app", withIntermediateDirectories: true)
        try #"{"messages": {"staySeconds": 0.4}}"#.write(toFile: y.home + "/.config/autopilot-app/config.json", atomically: true, encoding: .utf8)
        y.chat("a", "busy")
        var app = start()
        y.ends("a", long)
        check(turn(6) { app.m.machine.stack.count == 1 }, "no line"); check(turn(3) { app.m.machine.stack.isEmpty }, "it stays")
        turn(1.5); same(app.m.machine.stack.count, 0); same(list(app.m), ["Painted. Both coats are dry by now. true"]); app.end()
        app = start(); turn(2)
        same(app.m.machine.stack.count, 0)
        // A timer wakes the chat, and it finds nothing: a line as well, which goes by itself, and the chat is as unread as before.
        y.tell("a", "user", [["type": "text", "text": "tick"]], ["promptSource": "system", "origin": ["kind": "x"], "turnOrigin": "scheduled"]); y.tell("a", "assistant", [["type": "text", "text": "All quiet."]], ends: true)
        // Only the log tells of it: the chat's own file says "idle" all the time. Then one whose file is written as well.
        check(turn(6) { app.m.arrived.map(\.text) == ["All quiet."] }, "no line for the timer"); check(turn(3) { app.m.machine.stack.isEmpty }, "it stays"); turn(1.5); same(list(app.m), ["All quiet. true"]); same(app.m.machine.stack.count, 0)
        check(app.m.shows?.inbox.replies.first { $0.chatId == "a" }.map { app.m.isNew($0) } == true, "it is read")
        y.tell("a", "user", [["type": "text", "text": "tick"]], ["promptSource": "system", "origin": ["kind": "x"], "turnOrigin": "scheduled"]); y.tell("a", "assistant", [["type": "text", "text": "Still quiet."]], ends: true)
        y.chat("a", "idle"); check(turn(6) { app.m.arrived.map(\.text) == ["Still quiet."] }, "no line for the second timer"); check(turn(3) { app.m.machine.stack.isEmpty }, "it stays"); turn(1.5); same(list(app.m), ["Still quiet. true"]); same(app.m.machine.stack.count, 0)
        // Seen on the page: read, also after the next start.
        app.m.send(.shortcut, at: 1000); app.m.send(.key(.escape), at: 1001); check(app.m.machine.sheet == nil)
        turn(1.5); app.end(); app = start(); turn(1)
        check(app.m.shows?.inbox.replies.first { $0.chatId == "a" }.map { app.m.isNew($0) } == false && app.m.machine.stack.isEmpty); app.end()
    }),
    ("a chat that asks in its last words comes by itself, and shows what it asks", {
        let bg: [String: Any] = ["kind": "bg", "jobId": "j1", "entrypoint": "cli", "hostSessionId": NSNull()]
        let ask: [String: Any] = ["state": "running", "tempo": "idle", "needsAsk": ["id": "q", "text": "Which blue?"], "inFlight": ["tasks": 0]]
        for (more, job, words) in [([:], nil, "Which blue should the door get?"), (bg, ask, "Which blue?")] as [([String: Any], [String: Any]?, String)] {
            let y = Yard()
            y.chat("a", "busy", more)
            if job != nil { y.write(".claude/jobs/j1/state.json", ["state": "working", "tempo": "active"]) }
            check(wait(5) { y.news?.state.chats.count == 1 })
            let m = Model(place: Place(Render.macBook), material: .blend, clock: { Clock(now: Date()) })
            m.take(y.news!); m.startsFresh(); m.refresh(at: 0)
            if let job { y.write(".claude/jobs/j1/state.json", job) }
            y.ends("a", "I looked at both.\n\nneeds input: Which blue should the door get?"); y.chat("a", "idle", more)
            check(wait(5) { y.news?.state.chats.first?.state == .needsYou && y.waits("a") })
            usleep(1_200_000)
            m.take(y.news!); m.refresh(at: 5); m.run(to: 6)
            // Nothing here can answer or open one in the background, so that one is a line like those that finished.
            if job != nil { same(m.machine.sheet, .line); same(m.arrived.map(\.chat), ["a"]); check(m.arrived[0].waits); same(y.news?.state.chats[0].needs?.text, words); continue }
            same(m.machine.asked, "c:a"); check(m.words.map { text($0.page) }?.contains { $0.contains(words) } == true, "\(m.words.map { text($0.page) } ?? [])")
        }
    }),
    ("nothing hidden in a foreign text reaches the page, and beside Allow it is shown", {
        let bad = ["\u{202E}", "\u{2066}", "\u{200F}", "\u{200B}", "\u{FEFF}", "\u{1B}", "\u{0}", "\u{E0041}", "\u{2028}", "\t"], odd = "ab" + bad.joined() + "cd"
        func isBad(_ s: String) -> Bool { bad.contains { s.unicodeScalars.contains($0.unicodeScalars.first!) } }
        same(Signs.still(odd).utf16.count, odd.utf16.count); same(Signs.still("Grüße, 日本 \u{1F469}\u{200D}\u{1F33E}\ne\u{301}"), "Grüße, 日本 \u{1F469}\u{200D}\u{1F33E}\ne\u{301}")
        near(Type.width("ab\u{202E}\u{200B}cd", .text), Type.width("abcd", .text), 0.01)
        for r in [Passage(name: odd, text: "**\(odd)** and `\(odd)`", width: 412), Passage(name: odd, text: odd, spans: [], width: 412)] { check(!isBad(r.words) && !isBad(r.spoken) && !isBad(r.closed), r.words.debugDescription) }
        let input = ["command": "ls " + odd, "description": odd]
        let ask = Scenes.ask("orrery", "mcp__\(odd)__\(odd)", input, folder: "/work/" + odd), run = Scenes.ask("orrery", "Bash", input, folder: "/work/" + odd)
        for a in [ask, run] {
            var c = Scenes.chat(Scenes.permission, asks: a)
            (c.name, c.folder) = (odd, "/work/" + odd); c.needs?.folder = "/work/" + odd
            var done = Scenes.short
            (done.name, done.lastMessage) = (odd, Message(text: odd, preview: odd, at: done.since, cut: false))
            for v in [View(), View(open: "c:orrery"), View(own: ["c:orrery"])] {
                let page = words(Scenes.state(chats: [c, done]), v, asks: [a])
                for s in text(page) { for face in [Face.text, .name, .code] { for l in Type.set(s, face, width: 300).lines { check(!isBad(l.text), "\(l.text.unicodeScalars.map { String($0.value, radix: 16) })") } } }
                if v.own != nil { check(text(page).contains { $0.contains("/work/ab<U+202E>") }, "\(text(page))") }
            }
        }
    }),
    ("hooks that went away make room again, and a full door says so", {
        let y = Yard()
        y.chat("a", "waiting")
        func hold(_ n: Int, _ message: String) -> [Int32] {
            (0 ..< n).compactMap { _ in
                let f = socket(AF_UNIX, SOCK_STREAM, 0)
                var a = sockaddr_un(); a.sun_family = sa_family_t(AF_UNIX)
                withUnsafeMutableBytes(of: &a.sun_path) { $0.copyBytes(from: Array(y.socket.utf8)) }
                let ok = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(f, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
                guard ok == 0 else { close(f); return nil }
                _ = message.withCString { send(f, $0, strlen($0), 0) }
                usleep(2000)
                return f
            }
        }
        func full() -> Bool { y.news?.state.problems.contains { $0.source == "hooks" } == true }
        let ask = String(decoding: Scenes.hook("a", "Bash", ["command": "make a"]), as: UTF8.self) + "\n"
        // Killed one after the other, as many as there are places and more.
        for _ in 0 ..< 3 { hold(90, ask).forEach { close($0) }; usleep(100_000) }
        let h = y.ask("a", "make b")
        check(y.isOpen(["make b"], within: 3)); check(!full())
        h.end()
        let all = hold(Door.mostLines + 5, ask)
        check(wait(3) { full() })
        all.forEach { close($0) }
        check(wait(3) { !full() })
    }),
    ("a link that leads nowhere is followed by the other one", {
        NSApplication.shared.setActivationPolicy(.prohibited)
        guard Place.choose(NSScreen.screens.map { ScreenFacts($0) }) != nil else { print("skipped, no screen: \(current)"); return }
        let y = Yard(listens: false), app = App(home: y.home, isReal: false)
        y.chat("a", "waiting")
        nonisolated(unsafe) var opened: [String] = [], worked: [Bool] = [], there: String?
        app.open = { url, done in opened.append(url.absoluteString); let ok = worked.isEmpty ? true : worked.removeFirst(); DispatchQueue.main.async { done(ok) } }
        app.focused = { there }
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        turn(5) { app.model?.state?.chats.first?.openURL != nil }
        guard let m = app.model, let c = m.state?.chats.first, let one = c.openURL, let two = c.otherURL else { check(false, "no chat with two links"); return }
        // The system says no.
        worked = [false, true]; m.go?(one); turn(0.3)
        same(opened, [one, two])
        // The app took it, and still shows another chat.
        (opened, there) = ([], "local_other"); m.go?(one); turn(Design.Time.arrives - 0.3)
        same(opened, [one]); turn(0.8); same(opened, [one, two])
        // It is there; and where nobody can say which one is, one link is enough.
        for t in [c.hostSessionId, nil] { (opened, there) = ([], t); m.go?(one); turn(Design.Time.arrives + 0.3); same(opened, [one]) }
        // A page opens once; anything else, and a file that no chat showed, nowhere.
        opened = []; m.go?("https://example.com/a"); turn(0.2); same(opened, ["https://example.com/a"])
        var pointed: [URL] = []; app.reveal = { pointed.append($0) }
        for bad in ["http://example.com", "file:///etc/hosts", "file:///System/Applications/Calculator.app", "ssh://example.com", "x-apple.systempreferences:", "", "/etc/hosts"] { opened = []; m.go?(bad); turn(0.05); check(opened.isEmpty, bad) }
        check(pointed.isEmpty)
        app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    }),
    ("a file that a chat showed opens as in Finder, and what could run is only pointed out", {
        let folder = NSTemporaryDirectory() + "hub-lead-" + UUID().uuidString, files = FileManager.default
        try files.createDirectory(atPath: folder + "/plans", withIntermediateDirectories: true); defer { try? files.removeItem(atPath: folder) }
        try files.createDirectory(atPath: folder + "/Game.app/Contents", withIntermediateDirectories: true)
        try files.createDirectory(atPath: folder + "/Plug.workflow", withIntermediateDirectories: true)
        let fine = ["a b.png", "page.html", "notes.md", "plan.pdf", "table.csv", "film.mp4", "facts.json", "letter.docx"]
        let runs = ["go.command", "go.sh", "go.py", "go.js", "go.tool", "go.terminal", "go.webloc", "go.inetloc", "go.fileloc", "go.url", "go.scpt", "go.jar", "go.pkg", "go.dmg", "go.zip", "go.plist", "go.mobileconfig", "go.HTML.command", "noending", "odd.zzz"]
        for f in fine + runs { files.createFile(atPath: folder + "/" + f, contents: Data("x".utf8)) }
        // A picture by its name only.
        try files.createSymbolicLink(atPath: folder + "/link.png", withDestinationPath: folder + "/go.command")
        let real = URL(fileURLWithPath: folder).resolvingSymlinksInPath().path
        @MainActor func lead(_ f: String, isShown: Bool = true) -> String {
            let url = URL(fileURLWithPath: folder + "/" + f)
            switch Lead.of(url.absoluteString, shown: isShown ? [url.path] : []) {
            case let .open(u)?: return "open " + u.path.replacingOccurrences(of: real + "/", with: "")
            case let .reveal(u)?: return "reveal " + u.path.replacingOccurrences(of: real + "/", with: "")
            case nil: return "nowhere"
            }
        }
        for f in fine + ["plans"] { same(lead(f), "open " + f); same(lead(f, isShown: false), "nowhere") }
        for f in runs + ["Game.app", "Plug.workflow"] { same(lead(f), "reveal " + f) }
        same(lead("link.png"), "reveal go.command"); same(lead("gone.png"), "nowhere")
        same(Lead.of("file://server/a.png", shown: ["/a.png"]), nil); same(Lead.of("https://", shown: []), nil)
        // What a chat showed that is over may be opened with the same care, from its row on the page.
        var s = Scenes.state(chats: [Scenes.working]); s.earlier = Scenes.past(2)
        func shows(_ all: [String]) { s.earlier![1].results = all.enumerated().map { Outcome(at: Scenes.clock.now - 9000 + 60 * Double($0.offset), kind: .files, name: $0.element, paths: [folder + "/" + $0.element]) } }
        func gone() -> Set<String> { var all = Sights(); return all.gone(s, now: Date()) }
        @MainActor func ways() -> [String: String] {
            let f = Feed(s, [:], Scenes.clock, gone: gone()) { _ in false }
            return Dictionary(uniqueKeysWithValues: f.input.chats.first { $0.id == "past1" }!.results.map { r in
                guard let key = r.key, let stop = f.stops[key] else { return (r.name, "nothing") }
                guard case let .open(to) = stop.act else { return (r.name, "?") }
                switch Lead.of(to, shown: Lead.shown(s)) { case .open?: return (r.name, "opens"); case .reveal?: return (r.name, "is pointed out"); case nil: return (r.name, "leads nowhere") }
            })
        }
        shows(["page.html", "go.sh"]); same(ways(), ["page.html": "opens", "go.sh": "is pointed out"])
        // One that is not there any more has a mark that does not answer the pointer; what no chat showed stays shut.
        shows(["page.html", "gone.png"]); same(ways(), ["page.html": "opens", "gone.png": "nothing"])
        same(Lead.of(URL(fileURLWithPath: folder + "/plan.pdf").absoluteString, shown: Lead.shown(s)), nil)
        // Of several the first that is there.
        s.earlier![1].results = [Outcome(at: Scenes.clock.now - 9000, kind: .files, name: "Both", paths: [folder + "/gone.png", folder + "/plan.pdf"])]; same(ways(), ["Both": "opens"])
        // The page learns from the core's own thread that a file went away, only while it is open.
        same(gone(), [folder + "/gone.png"])
    }),
    ("hundreds of files that were shown: each is looked at once, however often the chats are read, and again after half a minute", {
        var s = Scenes.state(chats: [Scenes.working]), looks: [String: Int] = [:], missing: Set<String> = ["/work/7.png"], all = Sights(); s.earlier = Scenes.past(2)
        func shows(_ n: Int) { s.earlier![1].results = (0 ..< n).map { Outcome(at: Scenes.clock.now - 9000 + Double($0), kind: .files, name: "\($0)", paths: ["/work/\($0).png"]) } }
        all.isGone = { looks[$0, default: 0] += 1; return missing.contains($0) }
        shows(400); let t = Date()
        for i in 0 ..< 10 { same(all.gone(s, now: t + Double(i)), ["/work/7.png"]) }
        same(looks.count, 400); check(looks.values.allSatisfy { $0 == 1 }, "\(looks.values.max() ?? 0) looks")
        // A new one is looked at when it comes, and the others are not.
        missing.insert("/work/400.png"); missing.insert("/work/3.png"); shows(401); same(all.gone(s, now: t + 11), ["/work/7.png", "/work/400.png"]); same(looks.values.reduce(0, +), 401)
        // One that went away since is found after half a minute, or at once when it is asked for.
        same(all.gone(s, now: t + 29), ["/work/7.png", "/work/400.png"]); same(all.gone(s, now: t + 30), missing); same(looks.values.reduce(0, +), 802)
        missing = []; all.forget(); same(all.gone(s, now: t + 31), [])
        // A clock that was set back does not keep an old answer for hours.
        missing = ["/work/1.png"]; same(all.gone(s, now: t - 5000), missing)
    }),
    ("a click on a file that was deleted since opens nothing, and its mark goes out", {
        NSApplication.shared.setActivationPolicy(.prohibited)
        guard Place.choose(NSScreen.screens.map { ScreenFacts($0) }) != nil else { print("skipped, no screen: \(current)"); return }
        let y = Yard(listens: false), app = App(home: y.home, isReal: false), file = y.home + "/plan.pdf", path = URL(fileURLWithPath: file).path
        var opened: [String] = [], pointed: [URL] = []; app.open = { url, done in opened.append(url.path); done(true) }; app.reveal = { pointed.append($0) }
        y.chat("a", "busy"); y.tell("a", "user", [["type": "text", "text": "Go"]]); FileManager.default.createFile(atPath: file, contents: Data("x".utf8))
        y.tell("a", "assistant", [["type": "tool_use", "id": "t1", "name": "SendUserFile", "input": ["files": [file], "caption": "The plan"]]]); y.result("a", of: "t1")
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification)); turn(5) { app.model?.state?.chats.count == 1 }
        guard let m = app.model else { check(false, "no state"); return }
        m.canShow = true; m.send(.shortcut, at: CACurrentMediaTime())
        @MainActor func leads() -> Bool { m.words?.layout.page?.input.chats.contains { $0.results.contains { $0.key != nil } } == true }
        check(turn(6) { leads() }, "no mark for the file")
        let to = URL(fileURLWithPath: file).absoluteString
        m.go?(to); check(turn(2) { opened.count == 1 }, "\(opened)")
        if !m.machine.isOpen { m.send(.shortcut, at: CACurrentMediaTime()) }; turn(1); check(leads())
        // While the page is open and the chat works on, nobody looks again so soon.
        try FileManager.default.removeItem(atPath: file); opened = []; y.call("a", "make", as: "t2"); turn(2.5); check(app.news?.gone.isEmpty == true, "it was looked at too often")
        m.go?(to); check(turn(3) { app.news?.gone == [path] }, "\(app.news?.gone ?? [])"); check(opened.isEmpty && pointed.isEmpty, "\(opened)")
        if !m.machine.isOpen { m.send(.shortcut, at: CACurrentMediaTime()); turn(1) }; check(turn(3) { !leads() }, "the mark still leads there")
        app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    }),
    ("the whole app hangs up on a ping within five seconds, and says that a notice is shown only if it is", {
        NSApplication.shared.setActivationPolicy(.prohibited)
        guard Place.choose(NSScreen.screens.map { ScreenFacts($0) }) != nil else { print("skipped, no screen: \(current)"); return }
        let y = Yard(listens: false), app = App(home: y.home, isReal: false)
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        turn(5) { app.model?.state != nil }
        guard let m = app.model else { check(false, "no state"); return }
        let ping = y.hook("PermissionRequest", Data(#"{"kind":"ping"}"#.utf8))
        // The main thread does something else here.
        usleep(400_000); check(ping.process.isRunning)
        let from = Date(); turn(5) { !ping.process.isRunning }
        same(ping.end(within: 0.1)?.out, ""); check(Date().timeIntervalSince(from) < 5)
        // Nobody can see a locked screen, and what does not stand in the sheet is not shown.
        for (canShow, code) in [(false, 1), (true, 0)] {
            m.canShow = canShow
            let h = y.show("Backup", "It is done.")
            turn(3) { !h.process.isRunning }
            same(h.end(within: 0.1)?.code, Int32(code)); same(m.machine.sheet == .line, canShow)
        }
        app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    }),
    ("the core reads what every chat does only while a page is open", {
        NSApplication.shared.setActivationPolicy(.prohibited)
        guard Place.choose(NSScreen.screens.map { ScreenFacts($0) }) != nil else { print("skipped, no screen: \(current)"); return }
        let y = Yard(listens: false), app = App(home: y.home, isReal: false)
        y.chat("a", "busy"); y.call("a", "make a", as: "t1")
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        turn(5) { app.model?.state?.chats.count == 1 }
        guard let m = app.model else { check(false, "no state"); return }
        m.canShow = true
        @MainActor func works() -> Bool { m.isFull && m.state?.chats.first?.work != nil }
        turn(2.5); check(!works())
        m.send(.shortcut, at: CACurrentMediaTime())
        same(m.machine.sheet, .hub); turn(3) { works() }; check(works())
        m.send(.clickElsewhere, at: CACurrentMediaTime())
        turn(3) { !m.machine.isOpen }
        turn(Design.Time.looks + 0.5); y.result("a", of: "t1"); turn(4) { !works() }; check(!works())
        // A line under the strip is no page.
        m.add(.init(id: UUID(), title: "Backup", text: "Done."), at: CACurrentMediaTime())
        same(m.machine.sheet, .line); y.call("a", "make b", as: "t2"); turn(2.5); check(!works())
        app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    }),
    ("words that were not sent are there again after a restart, those for a request are not, and what was sent is gone", {
        let y = Yard(listens: false), path = y.home + "/.local/state/autopilot-app/unsent.json", files = FileManager.default
        y.chat("a", "idle")
        @MainActor func start() -> App {
            let app = App(home: y.home, isReal: false); app.unsent = Unsent(home: y.home)
            app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification)); turn(5) { app.model != nil }
            return app
        }
        @MainActor func end(_ app: App) { app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification)) }
        let reply = Field.reply("a", address: nil).draft, no = Field.no(UUID()).draft
        var app = start(); same(app.model?.machine.drafts, [:]); check(!files.fileExists(atPath: path))
        // A second later they are safe, whatever ends the app.
        app.model?.restore([reply: "Paint it blue", no: "Not now", "idea": "A bell", "about i1": "  "]); app.model?.touched(at: CACurrentMediaTime())
        check(turn(3) { files.fileExists(atPath: path) }, "not written"); same(try files.attributesOfItem(atPath: path)[.posixPermissions] as? Int, 0o600)
        same(Unsent(home: y.home).words, [reply: "Paint it blue", "idea": "A bell"])
        end(app); app = start(); same(app.model?.machine.drafts, [reply: "Paint it blue", "idea": "A bell"])
        // What is gone from the field is gone from the file.
        let left = Unsent(home: y.home); check(left.keep(["idea": "A bell"])); same(Unsent(home: y.home).words, ["idea": "A bell"]); check(left.keep([:])); same(Unsent(home: y.home).words, [:])
        // A broken file holds nothing and is in nobody's way.
        end(app); try "{".write(toFile: path, atomically: false, encoding: .utf8); same(Unsent(home: y.home).words, [:]); check(Unsent(home: y.home).keep(["idea": "Two"])); same(Unsent(home: y.home).words, ["idea": "Two"])
    }),
    ("the accounts are asked on a thread of their own, one at a time, and nobody waits for it", {
        let t = Till(slow: 3), got = Latest()
        let w = Watch(home: t.home, socket: t.home + "/ask.sock", writes: true, accounts: .standIn(t.program)) { if case let .news(n) = $0 { got.value = n } }
        defer { w.stop() }
        w.start()
        // Shut, and nothing works: nobody is asked.
        turn(Watch.everyBusy + 1); same(t.asked, [])
        w.opened(true)
        check(wait(Watch.everyBusy + 2) { t.asked == ["begins"] }, "\(t.asked)")
        // Meanwhile the state is read as ever, and waking up starts no second thread.
        let from = Date(), done = DispatchSemaphore(value: 0)
        w.stop(); w.start(); w.reply(to: "nobody", "") { _ in done.signal() }
        done.wait(); check(Date().timeIntervalSince(from) < 1, "\(Date().timeIntervalSince(from))"); same(t.asked, ["begins"])
        check(wait(15) { got.value?.state.runsOutFirst != nil }, "\(t.asked) \(String(describing: got.value?.state.accounts))")
        same(got.value.flatMap { Words.limit($0.state)?.used }, 37)
        turn(Watch.everyBusy + 1); same(t.asked, ["begins", "ends"]); same(w.keepers, 1)
        // One that only looks asks nobody.
        let o = Till(slow: 0), only = Watch(home: o.home, socket: o.home + "/ask.sock", accounts: .standIn(o.program)) { _ in }
        only.start(); only.opened(true); turn(1.5); only.stop(); same(only.keepers, 0); same(o.asked, [])
    }),
    ("beside the notch stands the limit that runs out first, of any account", {
        var s = Scenes.state(chats: [Scenes.working])
        same(Words.limit(s)?.used, s.usage.week?.usedPercent)
        func limit(_ id: String, _ used: Double?) -> Limit { Limit(id: id, name: id, scope: nil, length: nil, state: used == nil ? .startsAnew : .known, usedPercent: used, resetsAt: nil, seenAt: Scenes.clock.now, pace: nil, recentPace: nil) }
        func account(_ id: String, _ all: [Limit]?) -> Account { Account(id: id, tool: "codex", name: id, plan: nil, address: nil, signedIn: true, places: [], usedAt: nil, state: .known, limits: all) }
        s.accounts = [account("one", [limit("week", 20)]), account("two", [limit("week", 30), limit("5h", 82.4)])]
        s.runsOutFirst = .init(account: "two", limit: "5h", at: nil)
        same(Words.strip(s, toast: nil, own: nil, clock: Scenes.clock, doing: Doing()).figure, "5h 82%")
        // The main page calls it the same, also with several accounts.
        @MainActor func top() -> String? { Lines.strip(Feed(s, [:], Scenes.clock) { _ in false }.input).figure }
        same(top(), "5h 82%")
        for (name, says) in [("Weekly", "Week 82%"), ("Opus", "Opus 82%"), ("Monthly", "Monthly 82%")] {
            (s.accounts, s.runsOutFirst) = ([account("one", [limit("week", 20)]), account("Work", [limit(name, 82.4)])], .init(account: "Work", limit: name, at: nil))
            same(Words.strip(s, clock: Scenes.clock).figure, says); same(top(), says)
            // With one account and with several these words stand at one place, whole, whether the page is open or not.
            for n in [2, 1] {
                if n == 1 { s.accounts.removeFirst() }
                let place = Place(Render.macBook), stage = Stage(place: place, material: .blend), p = Feed(s, [:], Scenes.clock) { _ in false }.input; var rows = Rows(); rows.look(p, spreads: true) { _ in 1 }
                @MainActor func week() -> [String] { stage.stripRuns.filter { $0.0.text.hasSuffix("%") }.map { "\($0.0.text) \($0.1.x + $0.0.x)" } }
                stage.show(Scene(strip: Words.strip(s, clock: Scenes.clock), sheet: nil, bar: nil), at: 1, jump: true); stage.tick(1); let shut = week(); check(shut.count == 1 && shut[0].hasPrefix(says + " "), "\(shut)")
                stage.show(Scene(strip: Words.strip(s, clock: Scenes.clock, page: p), sheet: Layout(p, rows: rows, [:], bar: nil, at: place), bar: nil), at: 2); for i in 0 ... 30 { stage.tick(2 + Double(i) / 30); same(week(), shut) }
                same(top(), says)
            }
        }
        // However long its name is, it stays beside the camera.
        s.accounts = [account("Work", [limit("The very long name of a limit", 82.4)])]; s.runsOutFirst = .init(account: "Work", limit: "The very long name of a limit", at: nil)
        let long = Words.strip(s, clock: Scenes.clock).figure!, place = Place(Render.macBook)
        check(long.hasSuffix(" 82%") && Type.width(long, .page) <= place.black.upperBound - Design.Strip.toEnd - place.camera.upperBound - Design.Strip.toCamera, long)
        // Not known is nothing, and never 0%.
        (s.accounts, s.runsOutFirst, s.usage) = ([account("one", nil), account("two", [limit("5h", nil)])], nil, Usage())
        same(Words.strip(s, toast: nil, own: nil, clock: Scenes.clock, doing: Doing()).figure, nil)
    }),
    ("page: the glass and what an agent brought reach what is drawn", {
        // How much is seen through the window: the rows that are dimmed on it follow the same choice.
        HubPanel.staysHidden = true
        let stage = Stage(place: Place(Render.macBook), material: .blend), w = StagePanel(stage, glass: GlassPane(.middle, isOpaque: false))
        for sight in [Sight.clear, .deep, .middle] { w.see(sight); same(stage.panel.sight, sight); same(w.glass.sight, sight) }
        // An agent that is back says in its row what it brought.
        var c = Scenes.drawing
        guard let i = c.work?.things.firstIndex(where: { $0.kind == .agent && $0.parent == c.id }) else { check(false, "no agent"); return }
        c.work!.things[i].ended = Ended(at: Scenes.ago(1), how: .finished, proof: .note); c.work!.things[i].step = nil; c.work!.things[i].brought = "The northern sky is drawn"
        let kids = Feed(Scenes.state(chats: [c]), [:], Scenes.clock) { _ in false }.input.chats.first { $0.id == c.id }?.kids ?? []
        same(kids.first { $0.id == c.work!.things[i].id }?.brought, "The northern sky is drawn"); same(kids.filter { $0.brought != nil }.count, 1)
    }),
    ("the licences of what others wrote are in the app", {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let here = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("Notch hub.app/Contents/Resources/THIRD-PARTY.md")
        let its = try Data(contentsOf: here)
        same(its, try Data(contentsOf: root.appendingPathComponent("THIRD-PARTY.md"))); check(its.count > 1000)
    }),
]
