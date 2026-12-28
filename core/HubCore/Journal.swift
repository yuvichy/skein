import Darwin
import Foundation

/// queue-journal.jsonl beside queue.md: every change the user makes, written and flushed to disk before it goes into
/// the list, one JSON object a line, never changed. Many programs write the list without a lock, and one that saves
/// an older version takes away what the user just said. So each entry is watched for ten minutes. Missing in that
/// time, it is put back once, as it was said. Still there at the end, it is settled, whatever becomes of it later.
/// Else the user decides. Other words for an idea (`reword`) are put back the same way, but nobody is asked about them.
struct Journal {
    static let watched = 600.0

    struct Entry: Codable, Equatable, Sendable {
        /// back: the entries `of` were put back into the list. settled: they are not watched any more.
        enum Kind: String, Codable, Sendable { case add, say, mark, move, reword, back, settled }
        var n = 0
        /// UTC, "2026-12-25T10:16:58Z".
        var at = ""
        var kind: Kind
        var id: String?
        /// The item as this change left it.
        var line: String?
        /// What it was before.
        var was: String?
        /// The lines with the user's words, as they stand in the list, without the space before them.
        var words: [String]?
        /// Where or what it became; for `reword` its new id.
        var to: String?
        var of: [Int]?
        /// How many ticked copies of its idea were in the list: only one more than that explains why its words are gone.
        var ticked: Int?
        /// The list in bytes after the change.
        var size: Int?

        enum CodingKeys: String, CodingKey { case n, at, kind = "do", id, line, was, words, to, of, ticked, size }

        var time: Date { Times.iso(at) ?? .distantPast }
        /// The item without its checkbox; "" if the list could not be read when it was said.
        var text: String { Self.item(line)?.text ?? "" }

        private static func item(_ line: String?) -> Queue.Item? {
            guard let line else { return nil }
            let q = Queue([UInt8](line.utf8))
            return q.lines.count == 1 ? q.items.first : nil
        }

        /// Whether this app can have written it. It may go into the list, so nothing else may come from here.
        var isSound: Bool {
            guard n > 0, n < 1 << 50, Times.iso(at) != nil else { return false }
            switch kind {
            case .add, .say:
                guard let words, !words.isEmpty, words.allSatisfy({ $0.utf8.first == 62 && Queue.stored($0) == $0 && Queue.split([UInt8]($0.utf8)).count == 1 }) else { return false }
                return kind == .say ? line == nil || Self.item(line) != nil : Self.item(line).map { $0.isOpen && Queue.isNew($0.text) } ?? false
            case .mark:
                guard let old = Self.item(was), let new = Self.item(line), Queue.key(old.text) == Queue.key(new.text) else { return false }
                return to == Idea.Status.ready.rawValue || Queue.has(new.text.lowercased(), "#hold")
            case .reword:
                guard id != nil, to != nil, let old = Self.item(was), let new = Self.item(line) else { return false }
                return new.isOpen && Queue.means(old.text, new.text)
            default: return true
            }
        }
    }

    static func path(besides list: String) -> String { (list as NSString).deletingLastPathComponent + "/queue-journal.jsonl" }

    private static func open(_ path: String, _ flags: Int32) throws(QueueWriter.Refusal) -> Int32 {
        if let fd = Files.open(path, flags | O_NOFOLLOW, mine: true) { return fd }
        throw .cannotWrite("the journal: " + (errno == EFTYPE || errno == ELOOP ? "it is no plain file of yours" : String(cString: strerror(errno))))
    }

    /// The latest entries, at least those of the last hour: what is older is settled or was shown long enough.
    static func read(_ path: String) throws(QueueWriter.Refusal) -> [Entry] {
        var s = stat()
        if lstat(path, &s) != 0, errno == ENOENT { return [] }
        let fd = try open(path, O_RDONLY)
        defer { close(fd) }
        return read(fd)
    }

    /// A row that is none, such as one cut off by a power failure, is passed over.
    private static func read(_ fd: Int32) -> [Entry] {
        let size = Int64(lseek(fd, 0, SEEK_END)), decoder = JSONDecoder()
        var window: Int64 = 256 << 10
        while true {
            let from = max(0, size - window)
            var out: [Entry] = [], seen: Set<Int> = []
            _ = Transcript.lines(Files.bytes(fd, from, size), skipFirst: from > 0) { line in
                if let e = try? decoder.decode(Entry.self, from: Data(line)), e.isSound, seen.insert(e.n).inserted { out.append(e) }
            }
            if from == 0 || window >= 16 << 20 || out.first.map({ Date().timeIntervalSince($0.time) > 3600 }) ?? false { return out }
            window *= 8
        }
    }

    /// On disk when this returns, with the number it got; if it throws, nothing was written. Only under the list's lock.
    @discardableResult
    static func append(_ entry: Entry, to path: String, now: Date) throws(QueueWriter.Refusal) -> Int {
        let fd = try open(path, O_RDWR | O_CREAT | O_APPEND)
        defer { close(fd) }
        fchmod(fd, 0o600)
        let size = lseek(fd, 0, SEEK_END)
        var last: UInt8 = 10, e = entry
        if size > 0 { pread(fd, &last, 1, size - 1) }
        (e.n, e.at) = ((read(fd).map(\.n).max() ?? 0) + 1, Times.utc(now))
        let j = JSONEncoder()
        j.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let body = try? j.encode(e) else { throw .cannotWrite("the entry is no JSON") }
        // After half a line a new one begins.
        let bytes = (last == 10 ? [] : [10]) + [UInt8](body) + [10]
        let n = bytes.withUnsafeBytes { Darwin.write(fd, $0.baseAddress!, $0.count) }
        guard n == bytes.count, fcntl(fd, F_FULLFSYNC) != -1 || fsync(fd) == 0 else {
            let why = String(cString: strerror(errno))
            ftruncate(fd, size)
            throw .cannotWrite(why)
        }
        return e.n
    }

    static func renamed(_ entries: [Entry]) -> [String: String] {
        entries.reduce(into: [:]) { if $1.kind == .reword, let old = $1.id { $0[old] = $1.to } }
    }

    // MARK: what the list does not show

    struct Check: Equatable {
        /// Missing in its ten minutes and not put back so far.
        var due: [Entry] = []
        /// There at the end of them.
        var settled: [Entry] = []
        /// Missing at the end of them.
        var missing: [Entry] = []
        /// The numbers of those that were put back before.
        var again: Set<Int> = []
    }

    static func check(_ entries: [Entry], _ q: Queue, _ now: Date) -> Check {
        let over = Set(entries.filter { $0.kind == .settled }.flatMap { $0.of ?? [] })
        let open = entries.filter { [.add, .say, .mark, .reword].contains($0.kind) && !over.contains($0.n) }
        var out = Check(), left: [String: Int] = [:], back: [Int: Date] = [:]
        if open.isEmpty { return out }
        for b in entries where b.kind == .back { for n in b.of ?? [] { back[n] = b.time } }
        out.again = Set(back.keys)
        for t in q.texts { left[Queue.strip(t), default: 0] += 1 }
        func areThere(_ words: [String]) -> Bool { words.allSatisfy { $0 == ">" || left[$0] ?? 0 > 0 } }
        // The same words, said about the same idea again, need to stand there once: the last time speaks for all of them.
        let same = Dictionary(grouping: entries.filter { $0.words != nil }) { [$0.text.isEmpty ? $0.id ?? "" : Queue.key($0.text), QueueWriter.said($0.words!)] }.values
        let times = Dictionary(uniqueKeysWithValues: same.map { ($0.last!.n, $0) })
        for (i, e) in open.enumerated() {
            let isThere: Bool
            if e.kind == .mark || e.kind == .reword {
                // Lost only if the old line is there again, letter for letter. The last mark of an idea counts.
                isThere = left[e.was!] ?? 0 <= 0 || left[e.line!] ?? 0 > 0 || open[(i + 1)...].contains { $0.kind == e.kind && $0.id == e.id }
            } else {
                let its = times[e.n]?.last { areThere($0.words!) }
                isThere = times[e.n] == nil || its != nil || isTicked(e, entries, q)
                for w in its?.words ?? [] { left[w]? -= 1 }
            }
            // Put back, it is watched anew. After a clock was set back it is watched longer; one from another day has a wrong date.
            let age = now.timeIntervalSince(max(e.time, back[e.n] ?? .distantPast))
            if age >= watched || age < -86_400 { if isThere || e.kind == .reword { out.settled.append(e) } else { out.missing.append(e) } }
            // To start an idea, the user has to say so again.
            else if !isThere, back[e.n] == nil, e.to != Idea.Status.ready.rawValue { out.due.append(e) }
        }
        return out
    }

    private static let done = Pattern(#"^[\s.,;:(\-]*(?:on )?(?:\d{4}-\d\d-\d\d|done\b|merged\b|finished\b|closed\b)"#, ignoreCase: true)

    /// Whether the idea of these words was ticked since they were said, under any of the names it had.
    private static func isTicked(_ e: Entry, _ entries: [Entry], _ q: Queue) -> Bool {
        var id = e.id, names = [e]
        for r in entries where r.kind == .reword && r.n > e.n && r.id == id { (id, names) = (r.to, names + [r]) }
        return names.contains { n in n.ticked.map { ticked(n.text, q) > $0 } ?? false }
    }

    /// How many ticked items there are of an idea. Strict, because one that counts as finished by mistake is lost without a word.
    static func ticked(_ text: String, _ q: Queue) -> Int {
        let mine = Queue.withoutTags(text)
        return mine.isEmpty ? 0 : q.items.count { i in
            guard !i.isOpen else { return false }
            let its = DayReader.withoutResult(Queue.withoutTags(i.text))
            guard its.hasPrefix(mine) else { return false }
            let rest = String(its.dropFirst(mine.count))
            return rest.isEmpty || done.matches(rest) || mine.count >= 30 && rest.first?.isLetter != true
        }
    }
}
