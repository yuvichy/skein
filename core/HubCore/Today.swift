import Foundation

/// What was finished on a day. Three sources: what each chat told that day as a result (for a background chat the short
/// lines Claude Code itself kept) and the end of its last turn, autopilot's own history, and the queue.
final class DayReader {
    let home: String
    private var known: [String: Known] = [:]
    init(home: String) { self.home = home }

    /// What was found in a transcript for a day, and how far it was searched for results.
    private struct Known: Sendable { var stamp: Stamp, day: String, found: [Finished] = [], upTo: Int64 = 0, results: [Told] = [] }
    /// `message`: the beginning of the message it stands in.
    private struct Told: Sendable { var at: Date, text: String, message: String }

    private static let scratch = ["-private-tmp", "-tmp", "-private-var-folders", "-var-folders"]

    func read(_ day: String, _ config: Config, autopilot state: JSON, queue: Queue?) -> Day {
        guard let (start, end) = Times.bounds(of: day) else { return Day(date: day, chats: [], autopilot: [], ticked: []) }
        let its = Self.sessions(of: state)

        let files = Self.transcripts(home, since: start, but: its)
        let paths = Set(files.map(\.0))
        known = known.filter { paths.contains($0.key) }
        let work = files.filter { f in known[f.0].map { $0.stamp != f.1 || $0.day != day } ?? true }
        let before = work.map { f in known[f.0].flatMap { $0.day == day && $0.stamp.inode == f.1.inode && $0.upTo <= f.1.size ? $0 : nil } }
        let found = Results(work.count)
        DispatchQueue.concurrentPerform(iterations: work.count) { [home] i in
            found.set(i, Self.finished(work[i].0, work[i].1, day, home, start, end, config, before[i]))
        }
        for (i, f) in work.enumerated() { known[f.0] = found.all[i] }

        // A chat that was continued under another id has the same messages again.
        var seen: Set<String> = []
        let latest = { (a: Finished, b: Finished) in (a.at ?? .distantPast, b.title) > (b.at ?? .distantPast, a.title) }
        let chats = files.flatMap { known[$0.0]!.found }.sorted(by: latest).filter { seen.insert("\($0.at!) \($0.text!)").inserted }
        let own = (state["history"] as? [JSON] ?? []).compactMap { h -> Finished? in
            guard let ended = h.time("ended"), ended >= start, ended < end, h.bool("progress") == true || h.bool("ticked") == true else { return nil }
            let id = h.string("session_id")
            let line = id.flatMap { Self.lines(home, $0, start, end).last?.text }
            return Finished(title: h.string("item").map { Queue.title(of: $0).0 } ?? h.string("name") ?? "A task", text: line, at: ended, chatId: id)
        }
        return Day(date: day, chats: chats, autopilot: own.sorted(by: latest), ticked: queue.map { Self.ticked($0, day, own) } ?? [])
    }

    /// The chats autopilot started, as far as it remembers.
    static func sessions(of state: JSON) -> Set<String> {
        Set(((state["history"] as? [JSON] ?? []) + [state["session"] as? JSON].compactMap { $0 }).compactMap { $0.string("session_id") })
    }

    /// The transcripts that were written since, but for some chats and those in folders for the moment.
    static func transcripts(_ home: String, since start: Date, but never: Set<String>) -> [(String, Stamp)] {
        var files: [(String, Stamp)] = []
        let root = home + "/.claude/projects/"
        for project in Files.names(in: root) where !scratch.contains(where: { project.hasPrefix($0) }) {
            for name in Files.names(in: root + project) where name.hasSuffix(".jsonl") && !never.contains(String(name.dropLast(6))) {
                let path = root + project + "/" + name
                if let s = Stamp(path), s.modified >= start, Paths.isInside(home, path) { files.append((path, s)) }
            }
        }
        return files
    }

    /// Whether what stands in a transcript is for the user: no script's, not autopilot's, and not hidden.
    static func isWatched(_ r: Reading, _ config: Config) -> Bool {
        r.entrypoint?.hasPrefix("sdk") != true && r.title?.hasPrefix("autopilot-") != true && !config.hides(r.title)
    }

    static func title(of r: Reading, words: String? = nil) -> String { r.title ?? Text.cut((r.human?.text ?? r.lastPrompt ?? words).map { Text.preview($0) } ?? "A chat", 60) }

    /// Filled by several threads, each its own place.
    private final class Results: @unchecked Sendable {
        private(set) var all: [Known?]
        private let lock = NSLock()
        init(_ n: Int) { all = Array(repeating: nil, count: n) }
        func set(_ i: Int, _ f: Known) { lock.withLock { all[i] = f } }
    }

    private static func finished(_ path: String, _ stamp: Stamp, _ day: String, _ home: String, _ start: Date, _ end: Date, _ config: Config, _ before: Known?) -> Known {
        var known = before ?? Known(stamp: stamp, day: day)
        (known.stamp, known.found) = (stamp, [])
        let id = String((path as NSString).lastPathComponent.dropLast(6))
        // Later days are behind the place where this one ends.
        let stop = stamp.modified < end ? stamp.size : place(of: end, in: path, stamp.size)
        var reading = Reading()
        for window in Transcript.windows.dropLast() {
            let from = max(0, stop - window)
            guard let bytes = Files.bytes(path, from, stop) else { return known }
            reading = Reading()
            reading.until = end
            _ = Transcript.lines(bytes, skipFirst: from > 0) { reading.feed($0) }
            if from == 0 || reading.lastGood != nil || (reading.firstTime ?? .distantFuture) < start { break }
        }
        guard isWatched(reading, config) else { return known }
        let title = title(of: reading)
        // Every `result:` line of the day, whatever came after it, and only what was not searched before.
        if known.upTo == 0 { known.upTo = max(0, place(of: start, in: path, stop) - 131_072) }
        known.upTo += results(path, known.upTo, stop) { if $0.at >= start, $0.at < end { known.results.append($0) } }
        // Claude Code sums up a message a moment later in its own words. That is the same result.
        let short = lines(home, id, start, end)
        var told = short + known.results.filter { r in !short.contains { $0.message.contains(r.message) } }
        // What it did after the last result it told.
        if let last = reading.lastGood, let at = last.at, at >= start, at > told.map(\.at).max() ?? .distantPast {
            told.append(Told(at: at, text: told.isEmpty ? Text.preview(last.text) : Text.firstSentence(last.text), message: ""))
        }
        var seen: Set<String> = []
        known.found = told.sorted { $0.at < $1.at }.filter { seen.insert($0.text).inserted }.map { Finished(title: title, text: $0.text, at: $0.at, chatId: id) }
        return known
    }

    /// Finds the `result:` lines Claude wrote, and returns how many bytes were searched, piece by piece: a day can
    /// be hundreds of megabytes. Only records with that word are parsed. A last line without its end is left for later.
    private static func results(_ path: String, _ from: Int64, _ to: Int64, _ each: (Told) -> Void) -> Int64 {
        var at = from, piece: Int64 = 4 << 20
        while at < to, let bytes = Files.bytes(path, at, min(to, at + piece)), !bytes.isEmpty {
            let done = Transcript.lines(bytes, skipFirst: false) { line in
                guard Transcript.has(line, "esult:"),
                      let r = (try? JSONSerialization.jsonObject(with: Data(line))) as? JSON, r.string("type") == "assistant",
                      r.bool("isSidechain") != true, let time = r.isoTime("timestamp"), let m = r["message"] as? JSON else { return }
                for b in m["content"] as? [JSON] ?? [] where b.string("type") == "text" {
                    let text = b.string("text") ?? ""
                    for m in Text.marked(text) where m.mark == "result" { each(Told(at: time, text: m.text, message: String(text.prefix(200)).trimmingCharacters(in: .whitespacesAndNewlines))) }
                }
            }
            at += Int64(done)
            if done > 0 { piece = 4 << 20 } else if at + piece >= to { break } else { piece *= 4 }
        }
        return at - from
    }

    /// The short result lines of a background chat. One without `text` only repeats the user's prompt.
    private static func lines(_ home: String, _ id: String, _ start: Date, _ end: Date) -> [Told] {
        let path = home + "/.claude/jobs/\(id.prefix(8))/timeline.jsonl"
        guard let s = Stamp(path), let bytes = Files.bytes(path, max(0, s.size - 8_000_000), s.size) else { return [] }
        var out: [Told] = []
        _ = Transcript.lines(bytes, skipFirst: s.size > 8_000_000) { line in
            guard String(decoding: line.prefix(200), as: UTF8.self).contains(#""state":"done""#),
                  let j = (try? JSONSerialization.jsonObject(with: Data(line))) as? JSON, let message = j.string("text"),
                  let at = j.isoTime("at"), at >= start, at < end, let detail = j.string("detail") else { return }
            out.append(Told(at: at, text: detail, message: message))
        }
        return out
    }

    /// Where in the file the first record from `time` on begins, to about 64 KB: a transcript grows in
    /// order, so halving finds it in a few reads even in hundreds of megabytes.
    static func place(of time: Date, in path: String, _ size: Int64) -> Int64 {
        var low: Int64 = 0, high = size
        while high - low > 65_536 {
            let middle = (low + high) / 2
            if let t = timestamp(after: middle, in: path, high), t < time { low = middle } else { high = middle }
        }
        return high
    }

    private static func timestamp(after offset: Int64, in path: String, _ end: Int64) -> Date? {
        var length: Int64 = 65_536
        while true {
            guard let bytes = Files.bytes(path, offset, min(end, offset + length)) else { return nil }
            var found: Date?
            _ = Transcript.lines(bytes, skipFirst: true) { line in
                guard found == nil, let r = Data(line).range(of: Data(#""timestamp":""#.utf8)) else { return }
                found = Times.iso(String(decoding: line[r.upperBound...].prefix { $0 != 34 }, as: UTF8.self))
            }
            if found != nil || offset + length >= end || length > 16_000_000 { return found }
            length *= 8
        }
    }

    // MARK: the queue

    private static let date = #"(\d{4}-\d\d-\d\d)(?!\d)"#, over = #"(?:done|merged|finished|closed|completed|landed)"#
    /// What only looks like the day it was finished: who asked for it and when, and from when on it may start.
    private static let others = Pattern(#"\(user\b[^)]*\)|\buser,? \#(date)( \d\d:\d\d)?|#from:\S*"#, ignoreCase: true)
    private static let finishes = [Pattern(#"\b\#(over)\b[,:]?\s*(?:on )?\(?\#(date)"#, ignoreCase: true), Pattern(#"\#(date)\)?[,:]?\s*(?:\d\d:\d\d[,:]?\s*)?\#(over)\b"#, ignoreCase: true)]
    private static let front = Pattern(#"^[(\[]?\#(date)"#), line = Pattern(#"^(?:[-*] )?[(\[]?\#(date)"#)
    private static let afterFolder = Pattern(#"(?:^|\s)@(?:"[^"]+"|\S+)[\s(,.;:-]*\#(date)"#)
    private static let tail = Pattern(#"(?<!\bby |\buntil |\bdue |\bsince |\bon |\bfrom |\bbefore |\bafter |\bof |\bfor )(?<![\w/.-])\#(date)(?![\w-])"#, ignoreCase: true)

    /// The day a ticked item was finished, as sessions write it; nil if it does not say. Other days in its words do not count.
    static func finishDay(_ text: String, notes: [String]) -> String? {
        let text = others.replace(in: text, with: " ")
        // The user's own words carry the day they were said.
        let notes = notes.filter { !$0.hasPrefix(">") }.map { others.replace(in: $0, with: " ") }
        func days(_ p: Pattern, _ s: String) -> [String] { p.all(in: s).compactMap { $0.first ?? nil } }
        for found in [([text] + notes).flatMap { s in finishes.flatMap { days($0, s) } }, days(front, text), days(afterFolder, text), notes.flatMap { days(line, $0) }] {
            if let day = found.max() { return day }
        }
        return days(tail, text).last
    }

    /// "DONE 2026-01-02, merged into dev. " in front of what it was about.
    private static let result = Pattern(#"^(?:\(?\d{4}-\d\d-\d\d\)?,? ?|DONE,? ?|MERGED,? ?)+(?:(?:by |\(|, |merged )[^:]*?(?::|\.) )?"#)
    static func withoutResult(_ text: String) -> String {
        guard let r = result.first(in: text), r.upperBound < text.endIndex else { return text }
        return String(text[r.upperBound...])
    }

    private static func ticked(_ q: Queue, _ day: String, _ own: [Finished]) -> [Finished] {
        q.items.compactMap { i in
            guard !i.isOpen, finishDay(i.text, notes: i.own.dropFirst().map { Queue.strip(q.texts[$0]) }) == day else { return nil }
            let title = Queue.title(of: withoutResult(i.text)).0
            return own.contains { $0.title == title } ? nil : Finished(title: title, text: nil, at: nil)
        }
    }
}
