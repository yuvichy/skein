import Foundation

/// Lines on which nothing happens lie together in one dim bundle, and a click spreads them.
/// It makes one page out of another: a bundle in a chat is a run without phases, one of chats that rest a quiet chat of its own.
struct Swarm: Equatable {
    static let id = "~"
    static func of(_ chat: String) -> String { chat + "." + id }

    /// What the user spread with a click: a chat, or the chats that rest (`id`). And the chat whose bundle is spread.
    private(set) var picked: String?, spread: String?
    /// What lies in the bundle of each chat, and which chats lie in one.
    private var kids: [String: [String]] = [:], chats: [String] = []
    private var isDealt = false, isKnown = false

    /// A click on a chat or on a bundle: that one spreads, and a bundle that is spread folds again.
    mutating func take(_ id: String) {
        isDealt = false
        if id.hasSuffix("." + Self.id) { let chat = String(id.dropLast(Self.id.count + 1)); spread = spread == chat ? nil : chat } else { (picked, spread) = (id, nil) }
    }

    /// A command says nothing of itself. An agent lies still when for some minutes it neither began or ended a step nor wrote; with its next step it is out again, and stays out as long.
    static func isStill(_ k: PageInput.Kid, _ now: Double) -> Bool {
        guard k.time.to == nil, k.kind != .run else { return false }
        return k.kind == .command || now - ([k.time.from, k.step?.since] + [k.rhythm.writes.last.map { $0.to ?? now }] + k.acts.map { $0.to ?? $0.from }).compactMap { $0 }.max()! >= Design.Lines.still
    }
    /// `mayMove`: nobody points. Else only the first look and what the user spread deal anew.
    mutating func look(_ p: PageInput, mayMove: Bool, isFull: Bool = true) -> PageInput {
        if mayMove || !isDealt || isFull && !isKnown {
            (isDealt, isKnown) = (true, isKnown || isFull)
            kids = Dictionary(p.chats.map { c in (c.id, c.isDone ? [] : c.kids.filter { Self.isStill($0, p.now) }.map(\.id)) }, uniquingKeysWith: { a, _ in a })
            let rest = p.chats.filter { $0.isDone && $0.id != picked && $0.isFresh(p.now) }.map(\.id)
            chats = p.hasWork && rest.count > 1 ? rest : []
        }
        var out = p
        for (i, c) in p.chats.enumerated() {
            let its = c.kids.filter { kids[c.id]?.contains($0.id) == true }
            guard !its.isEmpty else { continue }
            // One alone keeps its row, below those at work.
            guard spread != c.id, its.count > 1 else { for j in c.kids.indices where its.contains(where: { $0.id == c.kids[j].id }) { out.chats[i].kids[j].still = its.count > 1 ? .one : .alone }; continue }
            let live = its.filter { $0.time.to == nil }, agents = live.count { $0.kind == .agent }
            guard !live.isEmpty else { continue }
            // What the newest of them waits for stands beside it, and at the right the longest time.
            let new = live.max { $0.time.from < $1.time.from }!
            var one = PageInput.Kid(id: Self.id, kind: .run, name: "\(live.count) waiting", time: .init(from: live.map(\.time.from).min()!, to: nil), step: .init(words: new.step?.words ?? new.name, since: nil))
            one.still = .bundle(agents: agents)
            one.agents = live.map { .init(id: $0.id, time: $0.time) }
            out.chats[i].kids = c.kids.filter { k in !its.contains { $0.id == k.id } } + [one]
        }
        // One that works again or needs the user has a row of its own at once, also under the pointer.
        let its = p.chats.filter { $0.isDone && chats.contains($0.id) }
        if picked != Self.id, let first = its.first, its.count > 1 {
            var one = PageInput.Chat(id: Self.id, name: "\(its.count) quiet", rounds: first.rounds.suffix(1), isDone: true, said: first.name, ago: first.ago)
            // One that waits for its first word has no line.
            one.kids = [.init(id: Self.id, kind: .run, name: "", time: .init(from: p.now, to: p.now), agents: its.compactMap { c in c.rounds.last.map { .init(id: c.id, time: $0) } })]
            out.chats = p.chats.firstIndex { $0.id == first.id }.map { i in Array(out.chats[..<i]) + [one] + out.chats[i...].filter { c in !its.contains { $0.id == c.id } } } ?? out.chats
        }
        return out
    }
}

extension PageInput.Chat {
    /// Beside work a chat that is over stands only for so long, and one that waits for its first word (it has a time, but never had a turn) as long as it is open.
    func isFresh(_ now: Double) -> Bool { rounds.last.map { ($0.to ?? -.infinity) > now - Design.Lines.fresh } ?? (ago != nil) }
}

extension PageInput {
    /// Whether anything is at work. One that waits for the user is not.
    var hasWork: Bool { chats.contains { !$0.isDone && !$0.waits } }
}
