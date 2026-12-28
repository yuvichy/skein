import Foundation

// The chats that are over, so that the page is never empty: from the logs of Claude Code alone, read on a
// thread of their own. Codex is left out: all that is known of its logs are runs of programs. Delete with the notch app.

/// A chat of the user that is not open any more.
public struct Earlier: Encodable, Equatable, Sendable {
    public var id: String
    public var name: String
    /// Where it began.
    @OrNull public var folder: String?
    /// "claude".
    public var tool = "claude"
    /// When it last did or was told something.
    public var at: Date
    /// What the user asked for last, in one line.
    @OrNull public var about: String?
    /// What it said last, as the inbox has it, and read.
    @OrNull public var reply: Reply?
    /// Its last turns, at most 40; empty until they are counted.
    public var rounds: [Round] = []
    /// How long all its turns took together; nil until they are counted, or if none has an end.
    @OrNull public var seconds: Int?
    /// Of the last 2 MB of its log.
    public var commits: [Commit]
    public var results: [Outcome]
    /// If the Claude app has it, or claude.ai knew it; else only with `resumeLinks`.
    @OrNull public var openURL: String?
    @OrNull public var otherURL: String?

    /// How long ago that was, as the page shows it. What has the same words here is equally recent for `order`, too.
    public static func ago(_ at: Date, now: Date) -> String {
        // (A time to come is now, and `time_t` ends somewhere.)
        let at = now - max(0, min(now.timeIntervalSince(at), 1e10)), s = Int(now.timeIntervalSince(at))
        if s < 3600 { return s < 60 ? "just now" : "\(s / 60)m ago" }
        func midnight(_ d: Date) -> Date { Times.bounds(of: Times.local(d))?.0 ?? d }
        let days = Int((midnight(now).timeIntervalSince(midnight(at)) / 86_400).rounded())
        if s < 12 * 3600 || days < 1 { return "\(s / 3600)h ago" }
        if days < 7 { return days == 1 ? "yesterday" : Times.local(at, "%A") }
        return Times.local(at, Times.local(at, "%Y") == Times.local(now, "%Y") ? "%b %e" : "%b %e, %Y").replacingOccurrences(of: "  ", with: " ")
    }

    /// The newest first. Of those with the same words for their time the one that worked longer; one that is not counted yet keeps
    /// its place by date. Ask again when time has passed.
    public static func order(_ all: [Earlier], now: Date) -> [Earlier] {
        var out = all.sorted { ($0.at, $0.id) > ($1.at, $1.id) }
        for places in Dictionary(grouping: out.indices.filter { out[$0].seconds != nil }, by: { ago(out[$0].at, now: now) }).values {
            // (`sorted` keeps the order of equal ones.)
            for (i, chat) in zip(places, places.map { out[$0] }.sorted { $0.seconds! > $1.seconds! }) { out[i] = chat }
        }
        return out
    }
}

final class HistoryReader: @unchecked Sendable {
    /// What a look depends on besides the files.
    struct Ask: Equatable { var live: Set<String>, never: Set<String>, config: Config, now: Date }

    /// What is known of a log. Without `chat` it is none of the user's.
    private struct Known { var stamp: Stamp, key: String?, chat: Earlier? }
    /// The turns of a log. This is all that is kept on the disk: numbers.
    struct Count: Codable, Equatable {
        struct Part: Codable, Equatable {
            /// As the log says it, without the time in which a turn waited for the user; of a log that never says it, from the first
            /// words of each turn to its end.
            var given: Double?, measured: Double?
            var seconds: Double? { given ?? measured }
            var rounds: [[Double]] = []
            /// How often the user wrote.
            var words = 0
            var isSound: Bool { rounds.allSatisfy { $0.count == 2 && $0.allSatisfy { abs($0) < 1e11 } } }
            mutating func add(_ from: Date, _ to: Date) { rounds = rounds.suffix(39) + [[min(from, to).timeIntervalSince1970, to.timeIntervalSince1970]] }
        }
        var inode: UInt64 = 0, size: Int64 = 0, date = 0.0
        /// Where the last turn begins, a sum over the bytes before that place, and the turns up to there. The last one can go on.
        var place: Int64 = 0, mark: UInt64 = 0, before = Part()
        var all = Part()
        func fits(_ s: Stamp) -> Bool { inode == s.inode && size == s.size && date == s.modified.timeIntervalSince1970 }
    }

    static let most = 20, every = 60.0
    private let home: String, path: String, writes: Bool
    private let queue = DispatchQueue(label: "hub.history", qos: .utility), lock = NSLock()
    // Only with `lock`.
    private var found: [Earlier]?, last: Ask?, version = 0, taken = 0, isBusy = false, isLate = false
    // Only on `queue`.
    private var known: [String: Known] = [:], counts: [String: Count], saved: [String: Count], hosts: [String: (stamp: Stamp, chat: String?)] = [:]

    init(home: String, writes: Bool) {
        (self.home, path, self.writes) = (home, home + "/.local/state/autopilot-app/history.json", writes)
        let kept = Stamp(path).flatMap { [path] s in s.size < 10_000_000 ? Files.bytes(path, 0, s.size) : nil }.flatMap { try? JSONDecoder().decode([String: Count].self, from: Data($0)) } ?? [:]
        (counts, saved) = (kept.filter { $1.before.isSound && $1.all.isSound }, kept)
    }

    /// The last ones; nil before the first look is over. Looks again, but not here, once a minute or when a chat came or went.
    /// `waits`: until that is done, for a program that asks only once.
    func read(_ ask: Ask, waits: Bool) -> [Earlier]? {
        lock.withLock {
            if let l = last, l.live == ask.live, l.never == ask.never, l.config == ask.config, ask.now >= l.now, ask.now.timeIntervalSince(l.now) < Self.every { return }
            if isBusy { isLate = true; return }
            (last, isBusy, isLate) = (ask, true, false)
            queue.async { [self] in autoreleasepool { look(ask) }; lock.withLock { isBusy = false } }
        }
        if waits { queue.sync {} }
        let all = lock.withLock { taken = version; return found }
        return all.map { Earlier.order($0.filter { !ask.live.contains($0.id) }, now: ask.now) }
    }

    /// Whether there is more than the last `read` got.
    var hasNews: Bool { lock.withLock { version != taken || isLate && !isBusy } }

    private func show(_ all: [Earlier]) {
        // That there is none is no news.
        lock.withLock { if found ?? [] != all { version += 1 }; found = all }
    }

    // MARK: a look

    private static func id(_ path: String) -> String { String((path as NSString).lastPathComponent.dropLast(6)) }

    private func look(_ ask: Ask) {
        // (Old versions of Claude Code put the logs of agents beside those of the chats.)
        let files = DayReader.transcripts(home, since: .distantPast, but: ask.never).filter { !Self.id($0.0).hasPrefix("agent-") }.sorted { ($0.1.modified, $0.0) > ($1.1.modified, $1.0) }
        let there = Dictionary(files.map { ($0.0, $0.1) }, uniquingKeysWith: { a, _ in a })
        known = known.filter { there[$0.key] != nil }
        let live = files.filter { ask.live.contains(Self.id($0.0)) }, closed = files.filter { !ask.live.contains(Self.id($0.0)) }
        // An open chat can go on with an earlier one under another id.
        let keys = Set(live.compactMap { f in known[f.0]?.key ?? Head(f.0, f.1.size).key })
        var rows: [(path: String, chat: Earlier)] = [], next = 0
        // The newest files, until none that is left can be newer than the last one that is shown.
        while next < closed.count, rows.count < Self.most || closed[next].1.modified > rows[Self.most - 1].chat.at {
            let some = closed[next..<min(next + 8, closed.count)].filter { known[$0.0]?.stamp != $0.1 }
            next += 8
            let read = Judged(some.map { ($0.0, $0.1, counts[Self.id($0.0)]) })
            DispatchQueue.concurrentPerform(iterations: some.count) { read.judge($0) }
            for (f, r) in zip(some, read.all) { known[f.0] = r!.0; if let c = r!.1 { counts[Self.id(f.0)] = c } }
            rows = self.rows(ask, keys)
        }
        let apps = inApp()
        func finish() -> [Earlier] {
            rows.map { path, r in
                var r = r
                if let c = counts[r.id], c.fits(there[path]!) {
                    r.rounds = c.all.rounds.map { Round(from: Date(timeIntervalSince1970: $0[0]), to: Date(timeIntervalSince1970: $0[1])) }
                    r.seconds = c.all.seconds.map { Int(max(0, min($0, 1e9))) }
                }
                let links = apps[r.id].map(Links.chat(hostSessionId:)) ?? []
                (r.openURL, r.otherURL) = (links.first ?? r.openURL ?? (ask.config.resumeLinks ? Links.resume(r.id) : nil), links.last)
                return r
            }
        }
        show(finish())
        for (path, r) in rows where counts[r.id]?.fits(there[path]!) != true { counts[r.id] = Self.count(path, there[path]!, counts[r.id]) }
        let ids = Set(files.map { Self.id($0.0) })
        counts = counts.filter { ids.contains($0.key) }
        if writes, counts != saved, let data = try? JSONEncoder().encode(counts), Files.keep(data, at: path) { saved = counts }
        show(finish())
    }

    /// The newest of what is known by now, each conversation once.
    private func rows(_ ask: Ask, _ live: Set<String>) -> [(path: String, chat: Earlier)] {
        var keys = live
        return Array(known.compactMap { path, k in k.chat.map { (k.key, path, $0) } }
            // The clock was ahead when it was written, or is behind now. Nobody can say when that was.
            .filter { !ask.live.contains($2.id) && $2.at < ask.now + 300 && !ask.config.hides($2.name) }
            .sorted { ($0.2.at, $0.2.id) > ($1.2.at, $1.2.id) }.filter { key, _, _ in key.map { keys.insert($0).inserted } ?? true }.map { ($0.1, $0.2) }.prefix(Self.most))
    }

    /// By chat, the id under which the Claude app has it.
    private func inApp() -> [String: String] {
        let root = home + "/Library/Application Support/Claude/claude-code-sessions"
        var out: [String: String] = [:]
        for folder in Files.names(in: root).flatMap({ user in Files.names(in: root + "/" + user).map { "\(root)/\(user)/\($0)" } }) {
            for name in Files.names(in: folder) where name.hasPrefix("local_") && name.hasSuffix(".json") {
                let path = folder + "/" + name
                guard let s = Stamp(path) else { continue }
                if hosts[path]?.stamp != s { hosts[path] = (s, Files.object(path)?.string("cliSessionId")) }
                if let chat = hosts[path]!.chat { out[chat] = String(name.dropLast(5)) }
            }
        }
        return out
    }

    // MARK: one log

    /// Several logs at once, each in its own place.
    private final class Judged: @unchecked Sendable {
        private let files: [(String, Stamp, Count?)], lock = NSLock()
        private(set) var all: [(Known, Count?)?]
        init(_ files: [(String, Stamp, Count?)]) { (self.files, all) = (files, Array(repeating: nil, count: files.count)) }
        func judge(_ i: Int) {
            let r = autoreleasepool { HistoryReader.judge(files[i].0, files[i].1, files[i].2) }
            lock.withLock { all[i] = r }
        }
    }

    /// Whether a log is of a chat that the user had, and what it says at its end. If only the whole of it tells that, its count, too.
    private static func judge(_ path: String, _ stamp: Stamp, _ old: Count?) -> (Known, Count?) {
        let head = Head(path, stamp.size)
        var out = Known(stamp: stamp, key: head.key, chat: nil), count: Count?
        guard head.key != nil, head.entrypoint?.hasPrefix("sdk") != true, !isThrownAway(head.folder ?? "") else { return (out, nil) }
        let t = Transcript(path)
        t.update(since: .distantFuture)
        let r = t.reading
        guard DayReader.isWatched(r, Config()), let at = [r.turnStart, r.turnEnd, r.last?.at, r.human?.at].compactMap({ $0 }).max() else { return (out, nil) }
        // How often did the user write? A chat in the background that got its name before its first words was started by a program,
        // which hands them over like typed ones: it is the user's only once they wrote again.
        let needed = head.isLaunched ? 2 : 1, isKnown = !head.isLaunched && (head.isPerson || r.human != nil)
        if !isKnown {
            count = old.flatMap { $0.fits(stamp) ? $0 : nil } ?? Self.count(path, stamp, old)
            guard let count, count.all.words >= needed else { return (out, count) }
        }
        let id = id(path), log = Log(path, isAgent: false, from: max(0, stamp.size - 2 << 20))
        log.update()
        let asked = r.human?.text ?? r.lastPrompt ?? head.words, name = r.title ?? head.title ?? DayReader.title(of: r, words: head.words)
        var reply: Reply?
        if let last = r.last {
            let whole = r.replies.last.flatMap { $0.at >= last.at ?? .distantPast ? $0 : nil }, s = Styled(whole?.words ?? last.text)
            reply = Reply(id: whole?.id ?? "\(id)-last", chatId: id, name: name, at: last.at ?? at, kind: last.kind, line: Text.opening(whole?.words ?? last.text), text: s.text, spans: s.spans, cut: s.cut, isRead: true, until: last.until, openURL: nil, otherURL: nil)
        }
        out.chat = Earlier(id: id, name: name, folder: head.folder, at: at, about: asked.map { Text.opening($0) }.flatMap { $0.isEmpty ? nil : $0 }, reply: reply, commits: log.commits, results: log.results)
        out.chat!.openURL = r.bridge.flatMap(Links.chat(bridgeSessionId:))
        return (out, count)
    }

    private static let places: Set<String> = ["build", ".build", "dist", "out", "tmp", "temp", "target", "node_modules", "DerivedData"]
    /// A folder in which a program tries things: one for the moment, or one in a repository where only things stand that were made
    /// there, whether that is a new repository or not. A worktree in such a place is one to work in; its `.git` is a file.
    private static func isThrownAway(_ folder: String) -> Bool {
        if Paths.isScratch(folder) { return true }
        var p = folder as NSString, isIn = false
        while p.length > 1, p.isAbsolutePath {
            let git = p.appendingPathComponent(".git")
            if Stamp.isFile(git) { return isIn }
            if isIn, Stamp.folder(git) != nil { return true }
            isIn = isIn || places.contains(p.lastPathComponent)
            p = p.deletingLastPathComponent as NSString
        }
        return false
    }

    /// The beginning of a log, up to the first words that were said to the chat.
    private struct Head {
        /// Those words: a chat that goes on under another id has them again.
        var key: String?
        var entrypoint: String?, folder: String?, title: String?, words: String?
        var isPerson = false, isLaunched = false

        init(_ path: String, _ size: Int64) {
            for window: Int64 in [64 << 10, 1 << 20, 8 << 20] {
                var isBackground = false, isNamed = false
                _ = Transcript.lines(Files.bytes(path, 0, min(size, window)) ?? [], skipFirst: false) { line in
                    guard key == nil, line.count > 2, let r = (try? JSONSerialization.jsonObject(with: Data(line))) as? JSON, r.bool("isSidechain") != true else { return }
                    entrypoint = entrypoint ?? r.string("entrypoint")
                    folder = folder ?? r.string("cwd")
                    if r.string("sessionKind") == "bg" { isBackground = true }
                    if let t = r.string("customTitle") { (title, isNamed) = (t, true) }
                    guard r.string("type") == "user", r.bool("isMeta") != true, let text = Reading.text(of: (r["message"] as? JSON)?["content"]) else { return }
                    key = r.string("uuid") ?? r.string("timestamp")
                    // Old versions do not say who wrote.
                    isPerson = Reading.isHuman(r) || r["promptSource"] == nil && r["origin"] == nil && !text.hasPrefix("<")
                    if isPerson { words = Reading.clean(text) }
                    isLaunched = isBackground && isNamed
                }
                if key != nil || size <= window { return }
            }
        }
    }

    // MARK: the turns

    /// Counts the turns of a whole log, or only what came after the last time. Few lines matter for that, so the others are not parsed.
    static func count(_ path: String, _ stamp: Stamp, _ old: Count?) -> Count {
        var c = Count()
        if let old, old.inode == stamp.inode, old.place > 0, old.place <= stamp.size, sum(path, old.place) == old.mark { (c.place, c.mark, c.before) = (old.place, old.mark, old.before) }
        (c.inode, c.size, c.date, c.all) = (stamp.inode, stamp.size, stamp.modified.timeIntervalSince1970, c.before)
        var tail = Tail(path, from: c.place), at = c.place, r = Reading(), isCounted = false
        /// A turn whose length the log does not give, as in the Claude app, or because the user stopped it.
        func close(_ old: Reading) {
            guard !isCounted, let start = old.turnStart, let end = old.turnEnd else { return }
            c.all.add(start, end)
            if !old.interrupted { c.all.measured = (c.all.measured ?? 0) + max(0, end.timeIntervalSince(start)) }
        }
        tail.read(restart: {}) { line in
            defer { at += Int64(line.count) + 1 }
            guard at < stamp.size, matters(line) else { return }
            let old = r
            r.feed(line)
            if r.turnStart != old.turnStart {
                close(old)
                (isCounted, c.place, c.before) = (false, at, c.all)
            }
            if let h = r.human?.at, h != old.human?.at { c.all.words += 1 }
            if Transcript.has(line, "turn_duration"), let j = (try? JSONSerialization.jsonObject(with: Data(line))) as? JSON, j.string("subtype") == "turn_duration", let ms = j.number("durationMs"), let end = j.isoTime("timestamp") {
                let took = min(max(0, ms / 1000), 1e7)
                c.all.add(isCounted ? end - took : r.turnStart ?? end - took, end)
                c.all.given = (c.all.given ?? 0) + took
                isCounted = true
            }
        }
        close(r)
        c.mark = sum(path, c.place)
        return c
    }

    /// Lines that begin or end a turn.
    private static func matters(_ line: UnsafeRawBufferPointer) -> Bool {
        func has(_ mark: StaticString) -> Bool { Transcript.has(line, mark) }
        return has("\"stop_reason\":\"end_turn\"") || has("turn_duration") || has("stop_hook_summary") || has("\"isApiErrorMessage\":true")
            || (has("\"type\":\"user\"") || has("queued_command")) && !has("\"tool_use_id\"")
    }

    /// Of the bytes before a place, to see that they are still the same (FNV-1a).
    private static func sum(_ path: String, _ place: Int64) -> UInt64 {
        (Files.bytes(path, max(0, place - 256), place) ?? []).reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
    }
}
