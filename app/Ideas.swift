import Foundation
import HubCore

// Ideas between the sheet and the list: what the user wants to be different, how the list looks until that is written, and the
// text for a chat about one. The list itself is changed by the core alone (QueueWriter), called from Watch.swift.

/// What the user wants to be different in the list. The sheet names an idea by its key, the list by its id.
enum Change: Equatable, Sendable {
    /// The user's words, exactly as said.
    case add(String), say(String, about: String)
    case move(String, Place)
    /// It is with the user now, and back again.
    case take(String), giveBack(String)
    /// Words that are missing in the list: this entry of the journal goes in again, or nobody wants it.
    case putBack(Int), letGo(Int)

    enum Place: Equatable, Sendable { case before(String), after(String) }

    var idea: String? {
        switch self {
        case let .say(_, about: i), let .move(i, _), let .take(i), let .giveBack(i): i
        case .add, .putBack, .letGo: nil
        }
    }
    /// The words in it. They must never get lost.
    var words: String? { switch self { case let .add(w), let .say(w, _): w; default: nil } }

    /// The same for the list. nil if one of the ideas in it is not there yet.
    func named(_ id: (String) -> String?) -> Change? {
        switch self {
        case let .say(w, about: i): id(i).map { .say(w, about: $0) }
        case let .take(i): id(i).map { .take($0) }
        case let .giveBack(i): id(i).map { .giveBack($0) }
        case let .move(i, to): id(i).flatMap { i in
            switch to {
            case let .before(o): id(o).map { .move(i, .before($0)) }
            case let .after(o): id(o).map { .move(i, .after($0)) }
            }
        }
        case .add, .putBack, .letGo: self
        }
    }
}

/// What became of a change; a new idea has an id then.
typealias Written = Result<String?, QueueWriter.Refusal>

/// Gives each idea a name in the sheet that stays the same. Its id in the list is made of its text, so it is another one as soon
/// as a cleaner version is there, and a new idea has none at all at first.
struct Names: Equatable {
    private struct Known: Equatable { var key: String, id: String?, words: [String] }
    private var known: [Known] = []

    /// A new idea with these words, before the list has it.
    mutating func add(_ key: String, words: String) { known.append(Known(key: key, id: nil, words: [Self.one(words)])) }
    /// It will not get there.
    mutating func drop(_ key: String) { known.removeAll { $0.key == key && $0.id == nil } }
    mutating func give(_ id: String, to key: String) { if let i = known.firstIndex(where: { $0.key == key }), !known.contains(where: { $0.id == id }) { known[i].id = id } }

    func id(_ key: String) -> String? { known.first { $0.key == key }?.id }
    func key(_ id: String) -> String? { known.first { $0.id == id }?.key }

    /// The state with the sheet's names.
    mutating func name(_ s: HubState) -> HubState {
        var s = s
        let ids = Set(s.ideas.items.map(\.id))
        // The core tells of the texts that this app changed. For all others the first words of the user have to do.
        for i in known.indices { if let id = known[i].id, let new = s.ideas.renamed[id], !known.contains(where: { $0.id == new }) { known[i].id = new } }
        var next = known.filter { $0.id == nil }, free = known.filter { $0.id.map { !ids.contains($0) } ?? true }
        for i in s.ideas.items.indices {
            let idea = s.ideas.items[i], words = idea.words.map { Self.one($0.text) }
            var key = key(idea.id)
            if key == nil, let first = words.first, let old = free.firstIndex(where: { $0.words.first == first }) {
                key = free.remove(at: old).key
                next.removeAll { $0.key == key }
            }
            // A name that is in use already, such as that of an idea whose words were changed by hand.
            var new = key ?? idea.id
            while key == nil, next.contains(where: { $0.key == new }) || known.contains(where: { $0.key == new }) { new += "'" }
            next.append(Known(key: new, id: idea.id, words: words))
            s.ideas.items[i].id = new
        }
        // A list that cannot be read now does not make anybody forget.
        if s.ideas.revision != nil { known = next }
        for i in s.ideas.items.indices { s.ideas.items[i].partOf = s.ideas.items[i].partOf.flatMap(key) }
        s.autopilot.ideaId = s.autopilot.ideaId.flatMap(key)
        let counts = s.autopilot.countdown?.ideaId.flatMap(key), not = s.autopilot.notStarted?.ideaId.flatMap(key)
        s.autopilot.countdown?.ideaId = counts
        s.autopilot.notStarted?.ideaId = not
        return s
    }

    /// The list keeps words without the spaces at the ends of their lines.
    static func one(_ words: String) -> String { words.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
}

extension HubCore.IdeaList {
    /// Ideas that autopilot could start are one group, the others one for each state. Within its group an idea can be moved.
    func group(_ key: String) -> [Idea] {
        func isReady(_ i: Idea) -> Bool { i.state == .next || i.state == .ready }
        guard let one = items.first(where: { $0.id == key }), one.partOf == nil else { return [] }
        return items.filter { $0.partOf == nil && (isReady(one) ? isReady($0) : $0.state == one.state) }
    }

    /// The list as it will be with this change. `key`: the name of a new idea.
    /// `wasReady`: how an idea comes back from the user.
    mutating func apply(_ c: Change, key: String, at: String, wasReady: Bool = false) {
        switch c {
        case let .add(words):
            guard !items.contains(where: { $0.id == key }) else { return }
            let new = Idea.new(key, words, at: at)
            // Where the list has it: new ideas stand behind the other rough ones.
            items.insert(new, at: items.firstIndex { $0.state == .held } ?? items.count)
        case let .say(words, about: i):
            guard let n = items.firstIndex(where: { $0.id == i }), !Self.has(items[n], words) else { return }
            items[n].words.append(.init(at: at, text: words))
        case let .move(i, to):
            // Until autopilot has looked again, nobody knows which one is next.
            if let one = items.first(where: { $0.id == i }), one.state == .next || one.state == .ready { for n in items.indices where items[n].state == .next { items[n].state = .ready } }
            let moved = items.filter { $0.id == i || $0.partOf == i }
            var rest = items.filter { $0.id != i && $0.partOf != i }
            let target: Int? = switch to {
            case let .before(o): rest.firstIndex { $0.id == o }
            case let .after(o): rest.lastIndex { $0.id == o || $0.partOf == o }.map { $0 + 1 }
            }
            guard let target, !moved.isEmpty else { return }
            rest.insert(contentsOf: moved, at: target)
            items = rest
        case let .take(i): change(i) { if $0.state != .needsYou { $0.state = .held } }
        case let .giveBack(i): change(i) { $0.state = wasReady ? .ready : .rough }
        case let .putBack(n), let .letGo(n): missing.removeAll { $0.n == n }
        }
    }

    private mutating func change(_ key: String, _ f: (inout Idea) -> Void) {
        guard let n = items.firstIndex(where: { $0.id == key }) else { return }
        f(&items[n])
        items[n].because = nil
        let order = Idea.Status.allCases
        items = items.enumerated().sorted { (order.firstIndex(of: $0.element.state)!, $0.offset) < (order.firstIndex(of: $1.element.state)!, $1.offset) }.map(\.element)
    }

    /// Whether these words stand under the idea already.
    static func has(_ i: Idea, _ words: String) -> Bool { i.words.contains { Names.one($0.text) == Names.one(words) } }
}

/// The list as the sheet shows it: the core's, and on top of it everything that is still on its way there.
struct Ideas {
    private struct Sending {
        var n: Int, what: Change, key: String, at: String, wasReady: Bool
        /// Of the list that the user had before the eyes. Only a move depends on it.
        var revision: String?
        var isSent = false
        /// Safe, but not in the list yet.
        var isKept = false
    }
    /// An idea that hangs at the pointer: how far below its upper edge that took it, where that edge is, and where it would go.
    struct Carry { var key: String, from: Double, y = 0.0, to: Change.Place?, isAway = false }

    private var names = Names(), changes: [Sending] = [], count = 0
    var note: Desktop.Note?
    /// The note was on the sheet.
    var wasTold = false
    /// A chat about this idea is being opened.
    var opening: String?
    var carry: Carry?
    /// This item was just moved, and the bar goes with it.
    var moved: String?
    private(set) var withUser: [String: Bool] = [:]

    var kept: Set<String> { Set(changes.filter(\.isKept).compactMap { if case .add = $0.what { $0.key } else { nil } }) }

    mutating func add(_ c: Change, revision: String?, wasReady: Bool, at: Clock) {
        note = nil
        // Of several moves of one idea only the last one is written.
        if case let .move(i, _) = c { changes.removeAll { if !$0.isSent, case .move(i, _) = $0.what { true } else { false } } }
        count += 1
        let key = c.idea ?? "new \(count)"
        if case let .add(words) = c { names.add(key, words: words) }
        let f = DateFormatter()
        (f.locale, f.timeZone, f.dateFormat) = (Locale(identifier: "en_US_POSIX"), at.zone, "yyyy-MM-dd HH:mm")
        changes.append(Sending(n: count, what: c, key: key, at: f.string(from: at.now), wasReady: wasReady, revision: changes.contains { !$0.isKept } ? nil : revision))
    }

    /// What is to be written now, if nothing is on its way. No change: the list does not have that idea.
    mutating func next(revision: String?) -> (n: Int, Change?, revision: String?)? {
        guard !changes.contains(where: { $0.isSent && !$0.isKept }), let i = changes.firstIndex(where: { !$0.isSent }) else { return nil }
        changes[i].isSent = true
        let c = changes[i]
        return (c.n, c.what.named(names.id), c.revision ?? revision)
    }

    /// Returns the words that the list did not take, and the draft they came from.
    mutating func written(_ n: Int, _ r: Written) -> (String, String)? {
        guard let i = changes.firstIndex(where: { $0.n == n }) else { return nil }
        let c = changes[i]
        var item = switch c.what { case let .putBack(n), let .letGo(n): "m:\(n)"; default: "i:" + c.key }, back: (String, String)?
        switch r {
        case let .success(id):
            changes.remove(at: i)
            if let id { names.give(id, to: c.key) }
            return nil
        case .failure(.kept): changes[i].isKept = true
        case .failure:
            changes.remove(at: i)
            if case .add = c.what { item = "new"; names.drop(c.key) }
            back = switch c.what { case let .add(w): (w, Field.idea.draft); case let .say(w, about: i): (w, Field.about(i).draft); default: nil }
        }
        if case let .failure(why) = r { (note, wasTold) = (.init(item: item, text: Words.refused(c.what, why)), false) }
        return back
    }

    mutating func show(_ s: HubState, withUser ids: [String: Bool]) -> HubState {
        var s = names.name(s)
        withUser = [:]
        for (id, wasReady) in ids { if let k = names.key(id) { withUser[k] = wasReady } }
        changes.removeAll { c in
            guard c.isKept, let words = c.what.words else { return false }
            // What another program takes out again is told as missing.
            return s.ideas.items.contains { $0.id == c.key && IdeaList.has($0, words) } || s.ideas.missing.contains { $0.words.map(Names.one) == Names.one(words) }
        }
        for c in changes {
            if case let .take(i) = c.what, let idea = s.ideas.items.first(where: { $0.id == i }), idea.state != .needsYou { withUser[i] = withUser[i] ?? idea.comesBackReady }
            if case let .giveBack(i) = c.what { withUser[i] = nil }
            s.ideas.apply(c.what, key: c.key, at: c.at, wasReady: c.wasReady)
        }
        if var c = carry, let to = c.to {
            let before = s.ideas.items.map(\.id)
            s.ideas.apply(.move(c.key, to), key: c.key, at: "")
            c.isAway = s.ideas.items.map(\.id) != before
            carry = c
        }
        return s
    }
}

/// The ideas that the user has taken into a chat, and what they were before. Kept in a file, so that the sheet can say so after the
/// app was started again, and none comes back as ready that was not.
struct Taken: Equatable {
    struct One: Codable, Equatable { var id: String, wasReady: Bool, words: String }
    private(set) var all: [One] = []
    private let path: String

    init(home: String) {
        path = home + "/.local/state/autopilot-app/taken.json"
        all = FileManager.default.contents(atPath: path).flatMap { try? JSONDecoder().decode([One].self, from: $0) } ?? []
    }

    func has(_ id: String) -> Bool { all.contains { $0.id == id } }
    func wasReady(_ i: Idea) -> Bool { all.first { $0.id == i.id }?.wasReady ?? (i.folder != nil) }

    mutating func add(_ i: Idea) {
        all.removeAll { $0.id == i.id }
        all.append(One(id: i.id, wasReady: i.comesBackReady, words: Self.mark(i)))
        save()
    }
    mutating func remove(_ id: String) {
        guard has(id) else { return }
        all.removeAll { $0.id == id }
        save()
    }
    /// Follows an idea whose text became another, and forgets those that are not on hold any more or have left the list.
    mutating func follow(_ list: IdeaList) {
        guard !all.isEmpty, list.revision != nil else { return }
        let ids = Set(list.items.map(\.id))
        let new = all.compactMap { one -> One? in
            var one = one
            if !ids.contains(one.id), !one.words.isEmpty, let i = list.items.first(where: { Self.mark($0) == one.words }) { one.id = i.id }
            return list.items.contains { $0.id == one.id && $0.state == .held } ? one : nil
        }
        if new != all { all = new; save() }
    }

    private static func mark(_ i: Idea) -> String { i.words.first.map { ($0.at ?? "") + " " + Names.one($0.text) } ?? "" }
    private func save() {
        try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? JSONEncoder().encode(all).write(to: URL(fileURLWithPath: path), options: .atomic)
    }
}

/// The text for a new chat about an idea: its cleaner version, the user's own words, and which item of the list it is, so that
/// Claude can tick it there.
enum Brief {
    /// Longer ones may not open. Only the terminal's links have a documented limit, and it is this one:
    /// https://code.claude.com/docs/en/deep-links
    static let most = 5000

    static func text(_ i: Idea, most: Int = most) -> String {
        let title = plain(i.title).joined(separator: " "), text = i.text.map { plain($0).joined(separator: "\n") }
        let head = "Let us work on this idea together.\n\n" + title + (text.map { "\n\n" + $0 } ?? "")
        // An item is one line, and may be long: its beginning finds it.
        let name = i.item.isEmpty ? title : i.item.count > 160 ? i.item.prefix(160) + "…" : i.item
        let foot = "\n\nIn my list of ideas, ~/.claude/autopilot/queue.md, it is the open item \"\(name)\". It is on hold there while we work on it. Tick it there when it is done."
            // The cleaner version may still be on its way.
            + (i.words.isEmpty ? "" : " Should it be called something else by then: my own words stand below it and stay the same.")
        // The user's words, the last ones first, for as long as there is room.
        var said: [String] = [], room = most - head.count - foot.count - 120, left = i.words.count
        for w in i.words.reversed() {
            let line = "\"" + w.text + "\""
            guard line.count < room else { break }
            said.insert(line, at: 0)
            (room, left) = (room - line.count - 1, left - 1)
        }
        let cut = left == 0 ? "" : " (the list has \(left) older \(left == 1 ? "part" : "parts") of them that would not fit here)"
        let words = i.words.isEmpty ? "" : "\n\nMy own words" + cut + (said.isEmpty ? "." : ":\n" + said.joined(separator: "\n"))
        return head + words + foot
    }

    static func address(_ i: Idea, home: String) -> String {
        Links.newChat(text: text(i), folder: i.folder.map { $0 == "~" ? home : $0.hasPrefix("~/") ? home + $0.dropFirst() : $0 })
    }
}
