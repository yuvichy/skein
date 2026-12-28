import Darwin
import Foundation

/// Changes to queue.md. Autopilot's sessions write to the same file without a lock, some by emptying it
/// first or by saving an older version, so each change
/// 1. holds this app's own lock and never writes from a list that looks as if somebody is writing it,
/// 2. goes into the journal first, so that the user's words cannot get lost (Journal.swift, `putBack`),
/// 3. saves a copy and checks that every other line is still there,
/// 4. swaps the new file in and looks at what it swapped out: what somebody else did meanwhile is merged.
public struct QueueWriter: Sendable {
    public enum Refusal: Error, Equatable, CustomStringConvertible {
        case notFound, changed, busy, lostLines, notAllowed(String), cannotWrite(String), notNow(String)
        /// Not in the list yet, but safe in the journal: it goes in by itself, so it must not be asked for again.
        case kept(String)
        public var description: String {
            switch self {
            case .notFound: "this idea is not in the list any more"
            case .changed: "the list changed meanwhile; nothing was written"
            case .busy: "the list is being changed by another window; nothing was written"
            case .lostLines: "a line would have been lost; nothing was written"
            case let .notAllowed(why): why
            case let .cannotWrite(why): "cannot write the list: \(why)"
            case let .notNow(why): "the list cannot be changed now: \(why); nothing was written"
            case let .kept(why): "your words are kept and go into the list as soon as that works; now \(why)"
            }
        }
    }

    public enum Place: Equatable { case first, last, before(String), after(String) }

    let home: String
    /// For tests: another time; to damage the new text before it is checked; and to write to the file at the worst moments.
    public var now: @Sendable () -> Date = { Date() }
    public var beforeCheck: @Sendable (inout [UInt8]) -> Void = { _ in }
    public var beforeSwap: @Sendable () -> Void = {}
    public var afterSwap: @Sendable () -> Void = {}
    static let backupsKept = 200
    /// So long it waits for another program that seems to be writing the list.
    static let patience = 2.5
    /// So long nobody wrote the list before something is put back: a session that moves an idea in two steps has not lost it.
    static let rest = 30.0
    static let limit = 100_000

    public init(home: String) { self.home = home }

    // MARK: the changes

    /// Moves an idea with everything below it.
    public func move(_ id: String, to place: Place, revision: String? = nil) throws {
        try change(revision) { q in
            let item = try find(id, q)
            guard item.parent == nil else { throw Refusal.notAllowed("this idea is part of another one and moves with it") }
            let open = q.items.filter { $0.isOpen && $0.parent == nil && $0.id != id }
            /// An idea inside another one stands for the whole of it.
            func top(_ other: String) throws -> Queue.Item {
                var o = try find(other, q)
                while let p = o.parent { o = q.items[p] }
                return o
            }
            let target: Int
            switch place {
            case .first: target = open.map(\.line).min() ?? item.line
            case .last: target = open.map(\.block.upperBound).max() ?? item.line
            case let .before(other): target = try top(other).line
            case let .after(other): target = try top(other).block.upperBound
            }
            guard !item.block.contains(target), target != item.block.upperBound else { return nil }
            func moved(_ block: [ArraySlice<UInt8>]) -> [ArraySlice<UInt8>] {
                var lines = q.lines
                if target > item.line { lines.insert(contentsOf: block, at: target); lines.removeSubrange(item.block) }
                else { lines.removeSubrange(item.block); lines.insert(contentsOf: block, at: target) }
                return lines
            }
            let entry = Journal.Entry(kind: .move, id: id, to: "\(place)")
            let block = Array(q.lines[item.block]), left = block.map { Self.outdented($0, item.indent) }
            if keepsParts(q, moved(block)) { return Edit(lines: moved(block), entry: entry) }
            // An indented one would become part of the idea above it.
            guard left != block, keepsParts(q, moved(left)) else { throw Refusal.notAllowed("there it would become part of another idea, or another one part of it") }
            return Edit(lines: moved(left), entry: entry, added: left, gone: block)
        }
    }

    private static func outdented(_ line: ArraySlice<UInt8>, _ n: Int) -> ArraySlice<UInt8> {
        line.dropFirst(min(n, line.prefix { $0 == 32 || $0 == 9 }.count))
    }

    /// No idea became part of another one, or stopped being one.
    private func keepsParts(_ q: Queue, _ lines: [ArraySlice<UInt8>]) -> Bool {
        func parts(_ q: Queue) -> [String] { q.items.map { i in Queue.key(i.text) + " in " + (i.parent.map { Queue.key(q.items[$0].text) } ?? "") }.sorted() }
        return parts(q) == parts(Queue(joined(lines, like: q)))
    }

    /// Puts the user's words under an idea, exactly as said, with the time.
    public func say(_ words: String, about id: String, revision: String? = nil) throws {
        let new = wordLines(try checked(words))
        var entry = Journal.Entry(kind: .say, id: id, words: new)
        try change(revision, keep: entry) { q in
            let item = try find(id, q)
            entry.line = "- [ ] " + item.text
            return put(new, under: item, q, entry)
        }
    }

    /// Adds an idea that never starts by itself: #hold keeps autopilot from it, #rough says that it is new.
    /// Returns its id.
    @discardableResult
    public func add(_ words: String, title: String? = nil, text: String? = nil, folder: String? = nil) throws -> String {
        let words = try checked(words)
        let its = tame(title ?? "")
        let line = "- [ ] " + sentence(its.isEmpty ? Self.firstTitle(words) : its, text ?? "") + " #rough #hold" + (try folder.map(tag) ?? "")
        if line.utf8.count > Self.limit { throw Refusal.notAllowed("that is too long for the list (over \(Self.limit) bytes)") }
        let entry = Journal.Entry(kind: .add, id: Queue([UInt8](line.utf8)).items.first?.id, line: line, words: wordLines(words))
        var id = ""
        try change(nil, keep: entry) { q in
            var edit = try new(line, entry.words!, q, entry)
            let check = edit.check!
            edit.check = { after in
                guard let made = try check(after) else { return nil }
                id = made.id
                return made
            }
            return edit
        }
        return id
    }

    /// Another title and text for an idea with words of the user below it. These, its tags, its folder and all else stay.
    /// Its id is made of title and text: returns the new one, which `IdeaList.renamed` tells as well.
    @discardableResult
    public func reword(_ id: String, title: String, text: String, revision: String? = nil) throws -> String {
        // As a title it has to end where the text begins.
        var its = Queue.ends.reduce(Self.brackets.replace(in: tame(title), with: " $1")) { $0.replacingOccurrences(of: $1, with: " ") }.trimmingCharacters(in: CharacterSet(charactersIn: " .:;,"))
        its = Text.cut(its, 80)
        guard !its.isEmpty else { throw Refusal.notAllowed("it needs a title") }
        var made = id
        try change(revision) { q in
            let item = try find(id, q), new = Queue.reworded(item.text, sentence(its, text))
            made = item.id
            guard !q.words(of: item).isEmpty else { throw Refusal.notAllowed("no words of yours stand below it, so its text is all there is") }
            guard !isAtWork(item.text) else { throw Refusal.notAllowed("autopilot works on it") }
            guard new.utf8.count < Self.limit else { throw Refusal.notAllowed("that is too long for the list (over \(Self.limit) bytes)") }
            guard Queue.means(item.text, new) else { throw Refusal.notAllowed("a tag or a folder in the middle of its text would be lost") }
            if new == item.text { return nil }
            return try replaced(item, new, q, .init(kind: .reword, id: item.id)) { after in
                guard let i = after.items.first(where: { $0.line == item.line }), i.text == new else { return nil }
                made = i.id
                return i
            }
        }
        return made
    }

    private static let brackets = Pattern(#" \(([^()]*)\)"#)

    /// What autopilot works on must stay in the list as it is, or it takes it for gone.
    private func isAtWork(_ item: String) -> Bool { AutopilotReader.read(home: home, now: now()).0.ideaId == Queue.key(item) }

    /// The list with another text for one item. Only the item itself is replaced, so whatever stands around it stays.
    private func replaced(_ item: Queue.Item, _ text: String, _ q: Queue, _ entry: Journal.Entry, _ check: @escaping (Queue) throws -> Queue.Item?) throws -> Edit {
        let raw = q.texts[item.line], body = Queue.body(q.lines[item.line])
        guard let r = raw.range(of: item.text, options: [.literal, .backwards]) else { throw Refusal.lostLines }
        let line = String(raw[..<r.lowerBound]) + text + String(raw[r.upperBound...])
        var lines = q.lines, entry = entry
        lines[item.line] = [UInt8](line.utf8) + q.lines[item.line].dropFirst(body.count)
        (entry.line, entry.was) = (Queue.strip(line), Queue.strip(raw))
        return Edit(lines: lines, entry: entry, added: [lines[item.line]], gone: [q.lines[item.line]], check: check)
    }

    /// Dragged to another group: ready lets autopilot start it, rough and held keep it from starting. To keep it away while
    /// the user works on a ready one, too: `held`, and `ready` gives it back.
    public func mark(_ id: String, as state: Idea.Status, folder: String? = nil, revision: String? = nil) throws {
        guard [.ready, .rough, .held].contains(state) else { throw Refusal.notAllowed("an idea can become ready, rough or held") }
        let place = try folder.map(tag)
        try change(revision) { q in
            let item = try find(id, q)
            let today = Times.local(now()), old = Queue.state(item.text, today: today).0, its = Queue.folder(item.text)
            // One that waits for its day or is blocked is held as well, but the user holds it with a tag of its own.
            let isTagged = Queue.has(item.text.lowercased(), "#hold")
            if old == state, state != .held || isTagged, folder == nil || folder == its { return nil }
            guard old != .needsYou else { throw Refusal.notAllowed("this one waits for you: the list says for what") }
            let text = Queue.retagged(item.text, as: state, folder: folder == its ? nil : place)
            return try replaced(item, text, q, .init(kind: .mark, id: item.id, to: state.rawValue)) { after in
                guard let i = after.items.first(where: { $0.line == item.line }) else { return nil }
                if let folder, Queue.folder(i.text) != folder { throw Refusal.notAllowed("its own words name another folder: \(Queue.folder(i.text) ?? "none")") }
                let (now, why) = Queue.state(i.text, today: today)
                // Given back, it can still wait for its day or be blocked, as before.
                if now == state || state == .ready && now == .held && isTagged && !Queue.has(i.text.lowercased(), "#hold") { return i }
                if state == .ready, Queue.folder(i.text) == nil { throw Refusal.notAllowed("it needs a folder before it can start") }
                // The tags may also stand in the middle of a sentence.
                throw Refusal.notAllowed("its own words keep it from that: \(why ?? "a tag in the text")")
            }
        }
    }

    // MARK: putting back

    /// Puts back what was just said and is missing now, once and as it was said, and notes what is settled (Journal.swift).
    /// Call it whenever the list was read. `again`: the user wants this entry back. Returns how many went in.
    @discardableResult
    public func putBack(again: Int? = nil) throws -> Int {
        try locked { path in
            let journal = Journal.path(besides: path), entries = try Journal.read(journal)
            if entries.isEmpty { return 0 }
            try tidy(path)
            guard let before = try current(path, entries), let stamp = Stamp(path) else { throw Refusal.notNow("there is no list") }
            var start = Queue(before)
            start.renamed = Journal.renamed(entries)
            let check = Journal.check(entries, start, now())
            func note(_ kind: Journal.Entry.Kind, _ of: [Int]) throws { if !of.isEmpty { try Journal.append(.init(kind: kind, of: of), to: journal, now: now()) } }
            try note(.settled, check.settled.map(\.n))
            let isAtRest = abs(now().timeIntervalSince(stamp.modified)) > Self.rest
            let todo = again.map { n in (check.missing + check.due).filter { $0.n == n } } ?? (isAtRest ? check.due : [])
            var q = start, after = before, done: [Int] = []
            for e in todo {
                // One that cannot go in leaves the others alone.
                do {
                    after = try verified(back(e, q, isAsked: again != nil), q).0
                    (q, done) = (Queue(after), done + [e.n])
                    q.renamed = start.renamed
                } catch { if again != nil { throw error } }
            }
            if done.isEmpty { return 0 }
            // Noted afterwards: what did not get in has its chance left.
            try install(after, over: before, path)
            try note(.back, done)
            return done.count
        }
    }

    /// The user does not want it back.
    public func letGo(_ n: Int) throws {
        try locked { path in
            let journal = Journal.path(besides: path)
            guard try Journal.read(journal).contains(where: { $0.n == n }) else { throw Refusal.notFound }
            try Journal.append(.init(kind: .settled, of: [n]), to: journal, now: now())
        }
    }

    private func back(_ e: Journal.Entry, _ q: Queue, isAsked: Bool) throws -> Edit {
        if e.kind == .mark || e.kind == .reword {
            guard let n = q.texts.firstIndex(where: { Queue.strip($0) == e.was }), e.kind == .mark || !q.items.contains(where: { $0.line == n && isAtWork($0.text) }) else { throw Refusal.notFound }
            var lines = q.lines
            lines[n] = lines[n].prefix { $0 == 32 || $0 == 9 } + [UInt8](e.line!.utf8) + ending(q)
            return Edit(lines: lines, entry: e, added: [lines[n]], gone: [q.lines[n]])
        }
        let key = Queue.key(e.text)
        if let item = q.items.first(where: { $0.isOpen && ($0.id == e.id || Queue.key($0.text) == key) }) ?? e.id.flatMap(q.idea) { return put(e.words!, under: item, q, e) }
        if e.kind == .add { return try new(e.line!, e.words!, q, e) }
        // Its idea is gone. Only the user can want a new one for the words, and that must not start.
        guard isAsked else { throw Refusal.notFound }
        let words = Queue.withoutTags(e.text), title = words.isEmpty ? tame(Self.shortTitle(Self.said(e.words!))) : words
        return try new("- [ ] " + (title.isEmpty ? "New idea" : title) + " #rough #hold" + (try Queue.folder(e.text).map(tag) ?? ""), e.words!, q, e)
    }

    /// The user's words without the sign and the time in front of them.
    static func said(_ lines: [String]) -> String {
        lines.enumerated().map { n, l in
            let w = Queue.shown(String(l.drop { $0 == ">" || $0 == " " }))
            return n == 0 && w.count > 18 && w.dropFirst(16).hasPrefix(": ") ? String(w.dropFirst(18)) : w
        }.joined(separator: "\n")
    }

    // MARK: lines

    static let section = "## Ideas"

    private func find(_ id: String, _ q: Queue) throws -> Queue.Item {
        guard let i = q.idea(id) else { throw Refusal.notFound }
        return i
    }

    private func checked(_ words: String) throws -> String {
        let w = words.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\0", with: "")
        if w.isEmpty { throw Refusal.notAllowed("there are no words to add") }
        if w.utf8.count > Self.limit { throw Refusal.notAllowed("that is too long for the list (over \(Self.limit) bytes)") }
        return w
    }

    /// The user's words below an idea, above the ideas inside it, or they would belong to those.
    private func put(_ words: [String], under item: Queue.Item, _ q: Queue, _ entry: Journal.Entry) -> Edit {
        let new = words.map { made(String(repeating: " ", count: item.indent + 2) + $0, q) }
        var lines = q.lines
        lines.insert(contentsOf: new, at: item.own.upperBound)
        return Edit(lines: lines, entry: entry, added: new)
    }

    /// A new idea with the other new ones; the first one opens a section of its own at the end.
    private func new(_ line: String, _ words: [String], _ q: Queue, _ entry: Journal.Entry) throws -> Edit {
        if q.endsInComment { throw Refusal.notNow("the list ends inside a comment (<!-- without -->), so a new idea would be hidden") }
        let new = [made(line, q)] + words.map { made("  " + $0, q) }
        var lines = q.lines, added = new, at = lines.count
        if let head = q.headings.last(where: { Queue.strip(q.texts[$0]) == Self.section }) {
            let end = q.headings.first { $0 > head } ?? q.lines.count
            // Below what the section says about itself, too.
            at = max(q.items.filter { $0.line > head && $0.line < end }.map(\.block.upperBound).max() ?? 0,
                     (head..<end).last { !Queue.strip(q.texts[$0]).isEmpty }! + 1)
        } else {
            // (After a line that ends with a lone "\r" the empty line would be no line of its own.)
            added = (q.texts.last.map { Queue.strip($0).isEmpty } == false && q.lines.last?.last != 13 ? [made("", q)] : []) + [made(Self.section, q)] + new
        }
        lines.insert(contentsOf: added, at: at)
        let first = at + added.count - new.count, folder = Queue.folder(line)
        return Edit(lines: lines, entry: entry, added: added) { after in
            guard let made = after.items.first(where: { $0.line == first }), made.isOpen, made.parent == nil, Queue.isNew(made.text),
                  Queue.folder(made.text) == folder else { return nil }
            return made
        }
    }

    /// Every sign that ends a line for autopilot (Python's splitlines) does so here: a spoken
    /// "- [ ] ..." on a line of its own would otherwise become work.
    private static func split(_ s: String) -> [String] {
        s.replacingOccurrences(of: "\r\n", with: "\n").unicodeScalars
            .split(omittingEmptySubsequences: false) { [0x0A, 0x0B, 0x0C, 0x0D, 0x1C, 0x1D, 0x1E, 0x85, 0x2028, 0x2029].contains($0.value) }
            .map { String(String.UnicodeScalarView($0)) }
    }

    private func wordLines(_ words: String) -> [String] {
        Self.split(words).enumerated().map { n, line in
            Queue.strip("> " + (n == 0 ? Times.local(now(), "%Y-%m-%d %H:%M") + ": " : "") + Queue.stored(line))
        }
    }

    /// The way this list ends its lines.
    private func ending(_ q: Queue) -> [UInt8] { q.lines.first?.suffix(2).elementsEqual([13, 10]) == true ? [13, 10] : [10] }
    private func made(_ line: String, _ q: Queue) -> ArraySlice<UInt8> { ([UInt8](line.utf8) + ending(q))[...] }

    /// One text from lines; one that had no end because it was the last gets one.
    private func joined(_ lines: [ArraySlice<UInt8>], like q: Queue) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(lines.reduce(4096) { $0 + $1.count })
        for (n, l) in lines.enumerated() {
            out += l
            if n < lines.count - 1, Queue.body(l).count == l.count { out += ending(q) }
        }
        return out
    }

    private static let tagSigns = Pattern(#"#+(?=needs-user|blocked|hold|rough|from|merge)"#, ignoreCase: true)
    private static let folderSign = Pattern("(^|\(Queue.space))@+(?=\"?[~/])")

    /// One line in which nothing is a tag, a folder or a comment.
    private static func tame(_ s: String) -> String {
        let t = split(s).joined(separator: " ").split(separator: " ").joined(separator: " ")
        return Queue.stored(folderSign.replace(in: tagSigns.replace(in: t, with: ""), with: "$1"))
    }
    private func tame(_ s: String) -> String { Self.tame(s) }

    private func tag(_ folder: String) throws -> String {
        guard folder.hasPrefix("/") || folder.hasPrefix("~/"), Self.split(folder).count == 1, !Queue.has(folder, "\""), !Queue.has(folder, "<!--"),
              !Queue.has(folder, "-->"), Queue.strip(folder) == folder else { throw Refusal.notAllowed("the folder has to be a full path") }
        return folder.unicodeScalars.contains(where: Queue.isSpace) ? " @\"\(folder)\"" : " @\(folder)"
    }

    /// A title and a text on one line, the way both are found in it again.
    private func sentence(_ title: String, _ text: String) -> String {
        let text = tame(text)
        return text.isEmpty ? title : title + (title.last.map { ".?!".contains($0) } ?? false ? " " : ". ") + text
    }

    /// What `add` calls an idea of which only the words are known.
    static func firstTitle(_ words: String) -> String {
        let title = tame(shortTitle(words))
        return title.isEmpty ? "New idea" : title
    }

    static func shortTitle(_ words: String) -> String {
        let first = split(words).first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
        let title = Text.sentence(first).trimmingCharacters(in: CharacterSet(charactersIn: " .-*"))
        return title.count <= 60 ? title : Text.cut(title, 56)
    }

    // MARK: the safe write

    struct Edit {
        var lines: [ArraySlice<UInt8>]
        var entry: Journal.Entry
        /// The only lines that may be new, and the only ones that may be missing.
        var added: [ArraySlice<UInt8>] = []
        var gone: [ArraySlice<UInt8>] = []
        /// The item this was about, as it is afterwards; nil if something is wrong.
        var check: ((Queue) throws -> Queue.Item?)?
    }

    private func locked<T>(_ body: (String) throws -> T) throws -> T {
        let path = Self.target(Queue.path(home))
        try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        let lock = open(path + ".lock", O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard lock >= 0 else { throw failure() }
        defer { close(lock) }
        let deadline = Date() + 10
        while flock(lock, LOCK_EX | LOCK_NB) != 0 {
            if Date() > deadline { throw Refusal.busy }
            usleep(10_000)
        }
        return try body(path)
    }

    /// `make` returns nil if there is nothing to do. `keep`: words, which go into the journal even if the list cannot be written now.
    private func change(_ revision: String?, keep: Journal.Entry? = nil, _ make: (Queue) throws -> Edit?) throws {
        try locked { path in
            let journal = Journal.path(besides: path)
            var keep = keep, noted: Int?
            do {
                try tidy(path)
                let entries = try Journal.read(journal), before = try current(path, entries)
                var queue = Queue(before ?? [])
                queue.renamed = Journal.renamed(entries)
                if let revision, revision != queue.revision { throw Refusal.changed }
                guard var edit = try make(queue) else { return }
                if keep != nil { keep = edit.entry }
                let (after, item) = try verified(edit, queue), isNamed = edit.entry.kind == .reword
                if isNamed { edit.entry.to = item?.id }
                (edit.entry.size, edit.entry.ticked) = (after.count, edit.entry.words == nil && !isNamed ? nil : Journal.ticked(edit.entry.text, queue))
                noted = try Journal.append(edit.entry, to: journal, now: now())
                try install(after, over: before, path)
            } catch let r as Refusal {
                guard let keep else {
                    // Refused is refused: it must not go in later.
                    if let noted { _ = try? Journal.append(.init(kind: .settled, of: [noted]), to: journal, now: now()) }
                    throw r
                }
                let why: String
                switch r {
                case let .notNow(w), let .cannotWrite(w): why = w
                case .lostLines: why = "a line of the list would be lost"
                default: throw r
                }
                if noted == nil { try Journal.append(keep, to: journal, now: now()) }
                throw Refusal.kept(why)
            }
        }
    }

    /// The new text, checked on what will be in the file and not on what the change meant to do.
    private func verified(_ edit: Edit, _ q: Queue) throws -> ([UInt8], Queue.Item?) {
        var after = joined(edit.lines, like: q)
        beforeCheck(&after)
        let result = Queue(after)
        var left: [ArraySlice<UInt8>: Int] = [:]
        for l in q.lines + edit.added { left[Queue.body(l), default: 0] += 1 }
        for l in result.lines + edit.gone { left[Queue.body(l), default: 0] -= 1 }
        // Other words make another id.
        guard left.values.allSatisfy({ $0 == 0 }), Set(q.items.map(\.id)).subtracting(result.items.map(\.id)).count <= (edit.entry.kind == .reword ? 1 : 0) else { throw Refusal.lostLines }
        guard let check = edit.check else { return (after, nil) }
        guard let item = try check(result) else { throw Refusal.lostLines }
        return (after, item)
    }

    /// Why a list with this content must not be the base of a change: somebody may just be writing it.
    static func oddity(_ b: [UInt8], last: Int) -> String? {
        if b.isEmpty { return empty }
        if String(validating: b, as: UTF8.self) == nil {
            let n = Queue.split(b).firstIndex { String(validating: $0, as: UTF8.self) == nil } ?? 0
            return "its line \(n + 1) is not valid text (UTF-8)"
        }
        return b.count < last / 2 ? short : nil
    }
    private static let short = "it is much shorter than before", empty = "it is empty"

    /// The list as it is, once nobody seems to be writing it; nil if there is none. `>` empties a file before it fills it.
    private func current(_ path: String, _ entries: [Journal.Entry]) throws -> [UInt8]? {
        let last = entries.last { $0.size != nil }?.size ?? 0, start = Date()
        while true {
            let why: String, rest: Double
            if let stamp = Stamp(path) {
                guard let b = Self.content(path) else { throw Refusal.cannotWrite(access(path, R_OK) == 0 ? "it is too large" : "it cannot be read") }
                guard let odd = Self.oddity(b, last: last) else { return b }
                (why, rest) = (odd, now().timeIntervalSince(stamp.modified))
                // Shorter but whole and at rest: somebody cleaned it up. Empty for ten minutes: that was on purpose too.
                if odd == Self.short && rest > 1 || odd == Self.empty && rest > Journal.watched { return b }
            } else {
                if access(path, F_OK) == 0 { throw Refusal.cannotWrite("it is no file") }
                (why, rest) = ("it is gone", 0)
                if last == 0 || Date().timeIntervalSince(start) > 1 { return nil }
            }
            if rest > Self.patience || Date().timeIntervalSince(start) > Self.patience { throw Refusal.notNow(why) }
            usleep(30_000)
        }
    }

    /// Puts `new` in the place of `old`, which is what the list was when `new` was made.
    private func install(_ new: [UInt8], over old: [UInt8]?, _ path: String, _ depth: Int = 0) throws {
        let t = Date(), name = Times.local(t, "%Y-%m-%d-%H%M%S") + String(format: "-%06d-%d", Int(t.timeIntervalSince1970 * 1e6) % 1_000_000, getpid())
        let ready = path + ".new-" + name, part = path + ".part-" + name
        if let old { try backup(old, path, name) }
        try write(new, part, mode: old == nil ? 0o600 : Self.mode(path))
        // Whole when it has this name, so that `tidy` can trust one that is left over.
        guard rename(part, ready) == 0 else { let f = failure(); unlink(part); throw f }
        beforeSwap()
        guard renamex_np(ready, path, UInt32(old == nil ? RENAME_EXCL : RENAME_SWAP)) == 0 else {
            let f = old == nil && errno == EEXIST ? Refusal.notNow("somebody else just made one") : failure()
            unlink(ready)
            throw f
        }
        afterSwap()
        try tidy(path, depth)
    }

    /// Looks after each `.new-` file. After a swap it is the list as it was: if somebody wrote to it meanwhile, what
    /// they did is merged into the list. After a kill it can also be a change that never got in; the same is right then.
    private func tidy(_ path: String, _ depth: Int = 0) throws {
        let folder = (path as NSString).deletingLastPathComponent, list = (path as NSString).lastPathComponent
        for name in Files.names(in: folder).sorted() where name.hasPrefix(list + ".part-") || name.hasPrefix(list + ".new-") {
            let file = folder + "/" + name
            guard name.hasPrefix(list + ".new-") else { unlink(file); continue }
            let copy = folder + "/queue-backups/\(name.dropFirst(list.count + 5)).md"
            if let base = Self.content(copy) {
                guard let theirs = finished(file, base) else { continue }
                if theirs != base {
                    guard depth < 20, let now = try? current(path, []) else { continue }
                    // Bytes that are no text become signs that stand for them: the list has to stay readable.
                    let merged = Self.merge(base, [UInt8](String(decoding: theirs, as: UTF8.self).utf8), into: now)
                    if merged != now { try install(merged, over: now, path, depth + 1) }
                }
            }
            // The old file itself becomes the copy: what a program that still has it open writes later is there.
            if rename(file, copy) == 0 { chmod(copy, 0o600) }
        }
    }

    /// The content of a file that was swapped out, once nobody seems to be writing it; nil to look again later.
    private func finished(_ file: String, _ base: [UInt8]) -> [UInt8]? {
        var last = Self.content(file)
        if last == base { return last }
        for _ in 0..<40 {
            guard let s = Stamp(file) else { return nil }
            let age = Date().timeIntervalSince(s.modified)
            // Emptied by `>`, and filled when that program ends, which can take long.
            if s.size == 0, age > 3 { return age > 86_400 ? base : nil }
            usleep(50_000)
            let now = Self.content(file)
            if now == last, let now, Self.oddity(now, last: base.count) == nil || !now.isEmpty && age > 1 { return now }
            last = now
        }
        return nil
    }

    /// What `theirs` changed in `base`, done to `mine` as well: lines they added go below the same line as there,
    /// lines they took out go. Nothing is taken out if theirs is much shorter: that may be half a file.
    static func merge(_ base: [UInt8], _ theirs: [UInt8], into mine: [UInt8]) -> [UInt8] {
        func isBlank(_ l: ArraySlice<UInt8>) -> Bool { l.allSatisfy { $0 == 32 || $0 == 9 } }
        func count(_ lines: [ArraySlice<UInt8>]) -> [ArraySlice<UInt8>: Int] { lines.reduce(into: [:]) { $0[$1, default: 0] += 1 } }
        let b = count(Queue.split(base).map(Queue.body)), theirLines = Queue.split(theirs), t = theirLines.map(Queue.body), new = count(t)
        var out = Queue.split(mine), have = count(out.map(Queue.body))
        if theirs.count >= base.count / 2 {
            for (l, n) in b where !isBlank(l) {
                for _ in 0..<max(0, min(n - (new[l] ?? 0), (have[l] ?? 0) - (new[l] ?? 0))) {
                    out.remove(at: out.firstIndex { Queue.body($0) == l }!)
                    have[l]! -= 1
                }
            }
        }
        var seen: [ArraySlice<UInt8>: Int] = [:], last = (line: -1, at: -1)
        for (n, l) in t.enumerated() where !isBlank(l) {
            seen[l, default: 0] += 1
            guard seen[l]! > b[l] ?? 0, have[l] ?? 0 < new[l]! else { continue }
            var at = last.line >= 0 && t[(last.line + 1)..<n].allSatisfy(isBlank) ? last.at + 1 : -1
            if at < 0 {
                for above in t[..<n].reversed() where !isBlank(above) {
                    let places = out.indices.filter { Queue.body(out[$0]) == above }
                    if let p = places.min(by: { abs($0 - n) < abs($1 - n) }) { at = p + 1; break }
                }
            }
            if at < 0 { at = n == 0 ? 0 : out.count }
            out.insert(theirLines[n], at: at)
            have[l, default: 0] += 1
            last = (n, at)
        }
        return QueueWriter(home: "").joined(out, like: Queue(mine))
    }

    /// A link stays a link: the file it names is replaced. Read from the link alone: `resolvingSymlinksInPath` and
    /// `realpath` ask for the present name of the file, which is the temporary one while another program swaps it.
    public static func target(_ path: String) -> String {
        var path = path
        for _ in 0..<16 {
            // A C buffer, written out: with `&array` of UInt8 Swift 6.0.3 passes a wrong address here, and it crashes.
            let to = withUnsafeTemporaryAllocation(of: CChar.self, capacity: Int(PATH_MAX)) { b -> String? in
                let n = readlink(path, b.baseAddress!, b.count)
                return n > 0 ? String(decoding: UnsafeRawBufferPointer(rebasing: UnsafeRawBufferPointer(b)[..<n]), as: UTF8.self) : nil
            }
            guard let to else { break }
            path = to.hasPrefix("/") ? to : (path as NSString).deletingLastPathComponent + "/" + to
        }
        return path
    }

    private static func content(_ path: String) -> [UInt8]? {
        guard let s = Stamp(path), s.size < 50_000_000 else { return nil }
        return Files.bytes(path, 0, s.size)
    }

    private static func mode(_ path: String) -> mode_t {
        var s = stat()
        return stat(path, &s) == 0 ? s.st_mode & 0o777 : 0o600
    }

    private func write(_ bytes: [UInt8], _ path: String, mode: mode_t) throws {
        let fd = open(path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, mode)
        guard fd >= 0 else { throw failure() }
        defer { close(fd) }
        fchmod(fd, mode)
        var done = 0
        while done < bytes.count {
            let n = bytes.withUnsafeBytes { Darwin.write(fd, $0.baseAddress! + done, bytes.count - done) }
            if n <= 0 { let f = failure(); unlink(path); throw f }
            done += n
        }
        guard fsync(fd) == 0 else { let f = failure(); unlink(path); throw f }
    }

    private func backup(_ bytes: [UInt8], _ list: String, _ name: String) throws {
        let dir = (list as NSString).deletingLastPathComponent + "/queue-backups"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try write(bytes, dir + "/" + name + ".md", mode: 0o600)
        // Only this app's own copies, and only the oldest. One from the future was made with a wrong clock.
        let mine = Files.names(in: dir).filter { $0.range(of: #"^\d{4}-\d\d-\d\d-\d{6}-\d{6}-\d+\.md$"#, options: .regularExpression) != nil }
        for old in mine.sorted(by: { ($0 <= name + ".md" ? 1 : 0, $0) < ($1 <= name + ".md" ? 1 : 0, $1) }).dropLast(Self.backupsKept) { unlink(dir + "/" + old) }
    }

    private func failure() -> Refusal { .cannotWrite(String(cString: strerror(errno))) }
}
