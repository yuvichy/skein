import Foundation
@testable import HubCore

private func scratch() -> String {
    let p = NSTemporaryDirectory() + "hub-ui-test-\(UUID().uuidString)"
    try! FileManager.default.createDirectory(atPath: p + "/.config/autopilot-app", withIntermediateDirectories: true)
    return p
}
private final class Box: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [Watch.News] = []
    func add(_ n: Watch.News) { lock.withLock { all.append(n) } }
    var news: [Watch.News] { lock.withLock { all } }
}
@MainActor let watchTests: [Test] = [
    ("one app at a time", {
        let path = NSTemporaryDirectory() + "hub-ui-test-\(UUID().uuidString).lock"
        defer { try? FileManager.default.removeItem(atPath: path) }
        let first = OnlyOne(path)
        check(first != nil && OnlyOne(path) == nil)
        first?.release()
        let next = OnlyOne(path)
        check(next != nil)
        next?.release()
    }),
    ("the material is a setting, and nonsense is the design's pick", {
        let home = scratch(), file = home + "/.config/autopilot-app/config.json"
        defer { try? FileManager.default.removeItem(atPath: home) }
        same(Settings(home: home).material, .blend)
        for (text, material) in [(#"{"look": {"material": "glass"}}"#, Material.glass), (#"{"look": {"material": "light"}, "week": 80}"#, .light), (#"{"look": {"material": "wood"}}"#, .blend), (#"{"look": 3}"#, .blend), ("no json", .blend)] {
            try text.write(toFile: file, atomically: true, encoding: .utf8)
            same(Settings(home: home).material, material)
        }
    }),
    ("news comes when a file changed, and writes nothing", {
        let home = scratch()
        defer { try? FileManager.default.removeItem(atPath: home) }
        func files() -> [String] { (FileManager.default.enumerator(atPath: home)?.allObjects as? [String] ?? []).sorted() }
        let before = files(), box = Box()
        let w = Watch(home: home) { if case let .news(n) = $0 { box.add(n) } }
        w.start()
        defer { w.stop() }
        // The second look knows the earlier chats.
        check(wait(5) { box.news.last?.state.earlier != nil })
        same(files(), before)
        try #"{"look": {"material": "light"}}"#.write(toFile: home + "/.config/autopilot-app/config.json", atomically: true, encoding: .utf8)
        check(wait(5) { box.news.last?.settings.material == .light }, "the new setting did not arrive")
        let n = box.news.count
        // Written again with the same content: it reads, but there is no news.
        try #"{"look": {"material": "light"}}"#.write(toFile: home + "/.config/autopilot-app/config.json", atomically: true, encoding: .utf8)
        usleep(2_300_000)
        same(box.news.count, n)
    }),
    ("the chat before the eyes: without the log of the Claude app the one that got the focus last, in a terminal the one below it", {
        let home = "/tmp/nh-front-\(getpid())", folder = home + "/Library/Application Support/Claude/claude-code-sessions/x/y"
        defer { try? FileManager.default.removeItem(atPath: home) }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        func write(_ id: String, _ text: String) throws { try text.write(toFile: folder + "/" + id + ".json", atomically: true, encoding: .utf8) }
        var c = Scenes.short
        (c.runsIn, c.hostSessionId, c.lastMessage, c.turn.endedAt, c.needs) = (.claudeApp, "local_a", nil, nil, nil)
        let claude = (id: Optional(Front.claude), pid: getpid()), log = ClaudeLog(home: home)
        func has(_ c: Chat, _ app: (id: String?, pid: pid_t)) -> Bool { Front.which([c], app: app, home: home, log: log) != nil }
        check(!has(c, claude), "nothing is known")
        try write("local_a", #"{"sessionId":"local_a","lastFocusedAt":200,"title":"a"}"#)
        try write("local_b", #"{"sessionId":"local_b", "lastFocusedAt": 100}"#)
        try write("local_c", #"{"sessionId":"local_c"}"#)
        try write("other", #"{"lastFocusedAt":900}"#)
        check(has(c, claude))
        check(!has(c, ("com.apple.finder", 1)), "another app is in front")
        try write("local_b", #"{"sessionId":"local_b","lastFocusedAt":300}"#)
        check(!has(c, claude), "another chat has the focus")
        c.hostSessionId = nil
        check(!has(c, claude))
        // A terminal: the chat's process was started by the app in front.
        let p = Process()
        (p.executableURL, p.arguments) = (URL(fileURLWithPath: "/bin/sleep"), ["20"])
        try p.run()
        defer { p.terminate() }
        check(Front.isBelow(p.processIdentifier, getpid()) && Front.isBelow(p.processIdentifier, getppid()) && Front.isBelow(getpid(), getpid()))
        check(!Front.isBelow(getpid(), p.processIdentifier) && !Front.isBelow(999_999, getpid()))
        (c.runsIn, c.tty, c.pid) = (.terminal, "ttys-none", Int(p.processIdentifier))
        check(!has(c, ("com.apple.Terminal", getpid())), "it stands in no window")
    }),
    ("the chat before the eyes is the one that the Claude app wrote into its log last, also a chat in the background, and one that got the focus long ago is not", {
        let home = "/tmp/nh-log-\(getpid())", folder = home + "/Library/Logs/Claude", file = folder + "/main.log"
        defer { try? FileManager.default.removeItem(atPath: home) }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let chats = home + "/Library/Application Support/Claude/claude-code-sessions/x/y"
        try FileManager.default.createDirectory(atPath: chats, withIntermediateDirectories: true)
        let day = DateFormatter(); (day.locale, day.dateFormat) = (Locale(identifier: "en_US_POSIX"), "yyyy-MM-dd HH:mm:ss")
        func line(_ id: String, _ at: Date = Date()) -> String { day.string(from: at) + " [info] [CCD] LocalSessions.setFocusedSession: sessionId=" + id + "\n" }
        func add(_ t: String) { let f = FileHandle(forWritingAtPath: file)!; f.seekToEndOfFile(); f.write(Data(t.utf8)); try! f.close() }
        /// Put away, and begun anew.
        func anew(_ t: String) throws { try? FileManager.default.removeItem(atPath: folder + "/main1.log"); try? FileManager.default.moveItem(atPath: file, toPath: folder + "/main1.log"); try t.write(toFile: file, atomically: false, encoding: .utf8) }
        var app = Scenes.short, back = Scenes.working
        (app.id, app.runsIn, app.hostSessionId, app.lastMessage) = ("app", .claudeApp, "local_1a", nil); app.turn.endedAt = Date(timeIntervalSinceNow: -60)
        (back.id, back.runsIn, back.hostSessionId, back.openURL, back.otherURL) = ("back", .background, nil, "claude://code/session_01Invented", nil)
        let claude = (id: Optional(Front.claude), pid: getpid()); var log = ClaudeLog(home: home, first: 2000)
        func front(_ a: (id: String?, pid: pid_t)? = nil) -> String? { Front.which([app, back], app: a ?? claude, home: home, log: log)?.id }

        // No log: the last focus, and only for what was said before it.
        func focus(_ at: Date) throws { try #"{"sessionId":"local_1a","lastFocusedAt":\#(Int(at.timeIntervalSince1970 * 1000))}"#.write(toFile: chats + "/local_1a.json", atomically: true, encoding: .utf8) }
        try focus(Date(timeIntervalSinceNow: -3600)); same(front(), nil); try focus(Date()); same(front(), "app")
        // A log in which no chat was shown yet says nothing either.
        try anew(day.string(from: Date()) + " [info] something else\n"); same(front(), "app")
        // First none, then the next one: the last line holds, and the app chat with the newest focus is not in front.
        add(line("null")); same(front(), nil); add(line("null") + line("session_01Invented")); same(front(), "back")
        add(line("local_1a")); same(front(), "app"); add(line("local_cli_1a")); same(front(), nil); add(line("session_01Invented")); same(front(), "back")
        // Other lines, also one that only quotes such a line, one of some length, and half a line until its end is there.
        add("a message about" + line("local_1a") + String(repeating: "x", count: 3_000_000) + "\n"); same(front(), "back")
        let l = line("local_1a"); add(String(l.prefix(70))); same(front(), "back"); add(String(l.dropFirst(70).dropLast())); same(front(), "back"); add("\n"); same(front(), "app")
        // Put away: what was known holds until the new file says something.
        try anew(""); same(front(), "app"); add("nothing of it\n"); same(front(), "app"); add(line("session_01Invented")); same(front(), "back")
        // Another switch right before that, and nobody looked in between.
        add(line("null")); try anew("nothing of it\n"); same(front(), nil); add(line("session_01Invented")); try anew(line("local_1a")); same(front(), "app")
        // The new one can be longer than the old one was.
        try anew(String(repeating: "much else\n", count: 400_000) + line("local_1a")); same(front(), "app")
        // For a moment there is no file.
        try FileManager.default.removeItem(atPath: file); same(front(), "app"); try anew(line("null")); same(front(), nil)
        // Whoever starts later reads only the end of it.
        try anew(line("session_01Invented") + String(repeating: "much else\n", count: 100)); log = ClaudeLog(home: home, first: 2000); same(front(), "back")
        try anew(line("session_01Invented") + String(repeating: "much else\n", count: 1000)); log = ClaudeLog(home: home, first: 2000); same(front(), "app")
        // Written before this start of the app: an older version did that.
        try anew(line("session_01Invented", Date(timeIntervalSinceNow: -864_000))); log = ClaudeLog(home: home); same(front(), "app")
        // Claude is not in front.
        add(line("session_01Invented")); same(front(), "back"); same(front(("com.apple.finder", getpid())), nil)
    }),
]
