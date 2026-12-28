import Foundation

/// What the chats said to the user: each reply that ended a turn, and each question that stands open.
public struct Inbox: Encodable, Equatable, Sendable {
    /// The ids of those that wait to be seen, at most five, the oldest first. Hand them to `Hub.dismiss` when the user let them go.
    public var waiting: [String] = []
    /// How many come after those.
    public var more = 0
    /// The last one of each chat and all that are unread, the newest first.
    public var replies: [Reply] = []
    public init(waiting: [String] = [], more: Int = 0, replies: [Reply] = []) { (self.waiting, self.more, self.replies) = (waiting, more, replies) }
}

public struct Reply: Encodable, Equatable, Sendable {
    /// All but `tells` need the user. `question`: also a plan. What exactly is asked is in the chat's `needs`.
    public enum Kind: String, Codable, Sendable { case tells, question, permission, error, limit }
    public var id: String
    public var chatId: String
    @OrNull public var name: String?
    public var at: Date
    public var kind: Kind
    /// One line that says what it is about; of a question, the question.
    public var line: String
    /// The whole of it, or what Claude said before it asked.
    public var text: String
    public var spans: [Span]
    public var cut: Bool
    public var isRead: Bool
    /// Unread, and nobody is told of it any more: its line went by itself, or it stands for an earlier word that nobody saw.
    public var isTold = false
    /// Unread and worth a line: it may be shown once more when the user comes back to the Mac. Never a second time (`Hub.returned`).
    public var returns = false
    /// When the limit ends that stopped it.
    @OrNull public var until: Date?
    /// Only of a chat that needs the user: an update leads nowhere.
    @OrNull public var openURL: String?
    @OrNull public var otherURL: String?
}

/// Keeps what the chats said until the user has seen it. Delete with the notch app.
final class Mail {
    /// One reply or open question, as it is remembered.
    private struct Kept: Codable, Equatable {
        var id: String, chat: String, name: String? = nil, at: Date, kind = Reply.Kind.tells
        /// Markdown, and the line if it is not made of that.
        var words: String, line: String? = nil
        /// A question that stands in the middle of a turn. It goes when it is answered.
        var isOpen = false, request: String? = nil
        /// The user started its turn.
        var isAnswer = false
        /// It was worth telling once, and is until it is read.
        var isDue = false, isRead = false
        var until: Date? = nil
        /// Its line went, and nobody was seen to look: it does not wait any more, and is still unread. Then: it stands for an earlier word of its chat that
        /// was not seen either, so it is unread, whatever it says itself. (Files from before have neither.)
        var isTold: Bool? = nil, isOwed: Bool? = nil
        /// It was shown again when the user came back, or never is to be. One that is not due stands for others, and this says it of them.
        var wasBack: Bool? = nil
        mutating func due() { isDue = true; if isTold != true { wasBack = nil } }
        /// Nobody has to be told of it. For the word that it stands for that is not enough.
        mutating func needsNoLine() { if isOwed == true { isTold = true } else { isRead = true } }
    }
    /// `seen`: when the last reply was said that is known. `comes`: the rule by which it was kept last (`Comes`). Files from before have none: it was `finished`.
    private struct Memory: Codable, Equatable {
        var seen: Date, items: [Kept], comes: String? = nil
        /// What another rule held back is no news under this one, however old it is: it stays unread, and no line comes for it.
        mutating func follow(_ rule: Comes) {
            guard comes != rule.rawValue else { return }
            if rule == .everything { for i in items.indices where !items[i].isOpen && !items[i].isRead && !items[i].isDue { (items[i].isDue, items[i].isTold, items[i].wasBack) = (true, true, true) } }
            comes = rule.rawValue
        }
    }

    private let home: String, path: String, writes: Bool
    private var memory: Memory?, saved: Memory?
    /// Replies until then are known, or were there before this app was.
    private var floor: Date?
    private var known: Set<String> = [], looks: [String: (Kept, Reply)] = [:]
    /// Under which id the same words stand now, by the one they had: whoever lets go of a line may still have the old one in the hand.
    private var moved: [String: String] = [:]
    static let most = 5, small = 300, day = 86_400.0

    /// How far back replies are looked for at first; nil if there is nothing to go on with.
    var back: Date? { saved.map { min($0.seen, Date()) } }

    init(home: String, writes: Bool) {
        (self.home, path, self.writes) = (home, home + "/.local/state/autopilot-app/inbox.json", writes)
        saved = Stamp(path).flatMap { s in s.size < 50_000_000 ? Files.bytes(path, 0, s.size) : nil }.flatMap { try? JSONDecoder().decode(Memory.self, from: Data($0)) }
        // What stood there for the second time when the app ended has had it.
        memory = saved.map { m in var m = m; for i in m.items.indices where m.items[i].wasBack == true && m.items[i].isDue && !m.items[i].isRead { m.items[i].isTold = true }; return m }
    }

    private func now(_ ids: [String]) -> Set<String> { Set(ids.map { var id = $0; while let n = moved[id] { id = n }; return id }) }

    func dismiss(_ ids: [String]) {
        guard var m = memory else { return }
        let ids = now(ids)
        for i in m.items.indices where ids.contains(m.items[i].id) { m.items[i].isRead = true }
        memory = m
        _ = save()
    }

    func unseen(_ ids: [String]) {
        guard var m = memory else { return }
        let ids = now(ids)
        for i in m.items.indices where ids.contains(m.items[i].id) && !m.items[i].isRead { m.items[i].isTold = true }
        memory = m
        _ = save()
    }

    /// They stand there again, so they wait as they did the first time, and never come back after that.
    func returned(_ ids: [String]) {
        guard var m = memory else { return }
        let ids = now(ids)
        for i in m.items.indices where ids.contains(m.items[i].id) && !m.items[i].isRead { m.items[i].wasBack = true; if m.items[i].isDue { m.items[i].isTold = nil } }
        memory = m
        _ = save()
    }

    /// `never`: chats that nobody watches.
    func read(_ all: [Chat], never: Set<String>, _ config: Config, inFront: String?, now: Date, problems: inout [Problem], _ reading: (String) -> Reading?) -> Inbox {
        let chats = all.filter { !never.contains($0.id) }
        var m = memory ?? Memory(seen: now, items: [])
        // The clock was ahead and was set right: a time to come is now, or nothing would be new until then.
        m.seen = min(m.seen, now)
        m.follow(config.comes)
        let floor = min(self.floor ?? m.seen, now), isFirst = self.floor == nil
        self.floor = floor
        var kept = Set(m.items.map(\.id))
        for c in chats { if let r = reading(c.id) { take(c.id, c.name, r, floor, now, &m, &kept, config.comes) } }
        // The first time ever, nothing old is news.
        if isFirst, saved != nil { catchUp(never.union(all.map(\.id)), config, floor, now, &m) }
        let live = Dictionary(chats.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), its = Dictionary(grouping: m.items, by: \.chat)
        // Always in the same order, or it would be written each time.
        m.items = m.items.filter { live[$0.chat] == nil } + chats.flatMap { settle(its[$0.id] ?? [], $0, reading($0.id), $0.id == inFront, config.comes, now) }
        m.items = Self.fold(m.items)
        // The chat is gone: what it said last stays for a day, what nobody saw for a week.
        m.items.removeAll { k in never.contains(k.chat) || live[k.chat] == nil && now.timeIntervalSince(k.at) > (k.isRead || k.isOpen ? Self.day : 7 * Self.day) }
        memory = m
        if !save() { problems.append(Problem(source: "inbox", text: "what you have read cannot be remembered")) }
        return shown(m.items, live)
    }

    /// Chats that ended while this app was not there, such as after a crash: only their transcripts are left. `others` are not looked at.
    private func catchUp(_ others: Set<String>, _ config: Config, _ floor: Date, _ now: Date, _ m: inout Memory) {
        let since = max(floor, now - 7 * Self.day)
        // The newest first: where a chat was continued under another id, that one tells what became of it.
        let left = DayReader.transcripts(home, since: since, but: others).sorted { $0.1.modified > $1.1.modified }.map { Transcript($0.0) }
        DispatchQueue.concurrentPerform(iterations: left.count) { left[$0].update(since: .distantFuture, back: since) }
        for t in left where DayReader.isWatched(t.reading, config) {
            let r = t.reading, id = String((t.path as NSString).lastPathComponent.dropLast(6))
            var kept = Set(m.items.map(\.id))
            take(id, DayReader.title(of: r), r, since, now, &m, &kept, config.comes, isGone: true)
            for i in m.items.indices where m.items[i].chat == id && !m.items[i].isRead && !m.items[i].isDue {
                let k = m.items[i], isLast = r.replies.last?.id == k.id, byAgent = r.replies.last?.starter == .agent
                let isNews = config.comes == .everything || !Text.marked(k.words).isEmpty || (k.isAnswer ? k.words.count >= Self.small || !isBetween(k, r) : isLast && byAgent)
                if isNews, r.human?.at ?? .distantPast <= k.at { m.items[i].due() } else if r.human?.at ?? .distantPast > k.at { m.items[i].isRead = true } else { m.items[i].needsNoLine() }
            }
            if config.comes == .everything { Self.newest(&m.items) { $0.chat == id } }
        }
    }

    /// One line for each chat: the newest word takes the place of those before it. Whoever did not see them finds them behind it (`fold`).
    private static func newest(_ all: inout [Kept], _ isIts: (Kept) -> Bool) {
        let its = all.indices.filter { !all[$0].isOpen && isIts(all[$0]) }.sorted { (all[$0].at, $0) < (all[$1].at, $1) }
        guard let last = its.last, all[last].isDue, !all[last].isRead else { return }
        for i in its.dropLast() where !all[i].isRead { all[i].isTold = true }
    }

    /// Takes in what a chat said since.
    private func take(_ chat: String, _ name: String?, _ r: Reading, _ floor: Date, _ now: Date, _ m: inout Memory, _ kept: inout Set<String>, _ comes: Comes, isGone: Bool = false) {
        for x in r.replies {
            if kept.contains(x.id), let i = m.items.firstIndex(where: { $0.id == x.id }) {
                // A hook sent it on, and it said more. (Another chat that continues this one has its words, too.)
                known.insert(x.id)
                if m.items[i].chat == chat, x.at > m.items[i].at { (m.items[i].words, m.items[i].at, m.items[i].kind, m.items[i].isRead, m.items[i].isTold, m.items[i].wasBack) = (x.words, x.at, x.kind, false, nil, nil); m.seen = max(m.seen, min(x.at, now)) }
                continue
            }
            let isNew = known.insert(x.id).inserted && x.at > floor
            // Of what was there before, only the last word.
            guard isNew || !isGone && x.id == r.replies.last?.id && !m.items.contains(where: { $0.chat == chat && !$0.isOpen }) else { continue }
            let words = x.words
            // The same once more tells nothing, unless the user wrote in between: then it is an answer.
            if comes == .everything, isNew, x.kind == .tells, let i = m.items.indices.filter({ m.items[$0].chat == chat && !m.items[$0].isOpen }).max(by: { m.items[$0].at < m.items[$1].at }),
               m.items[i].kind == .tells, m.items[i].words == words, r.human?.at ?? .distantPast <= m.items[i].at {
                kept.remove(m.items[i].id); kept.insert(x.id)
                moved[m.items[i].id] = x.id
                (m.items[i].id, m.items[i].at, m.items[i].name) = (x.id, x.at, name)
                m.seen = max(m.seen, min(x.at, now))
                continue
            }
            let isOwed = m.items.contains { $0.chat == chat && $0.words == words && !$0.isOpen && !$0.isRead && ($0.isTold ?? $0.isOwed ?? false) }
            let wasBack = isOwed && !m.items.contains { $0.chat == chat && $0.words == words && !$0.isOpen && !$0.isRead && $0.wasBack != true }
            m.items.removeAll { $0.chat == chat && $0.words == words && !$0.isOpen }
            kept.insert(x.id)
            m.items.append(Kept(id: x.id, chat: chat, name: name, at: x.at, kind: x.kind, words: words, isAnswer: x.starter == .user, isRead: !isNew && !isOwed, until: x.parts.last!.until, isOwed: isOwed ? true : nil, wasBack: wasBack ? true : nil))
            m.seen = max(m.seen, min(x.at, now))
        }
    }

    /// What a chat's state means for what it said. `all`: everything of this chat.
    private func settle(_ all: [Kept], _ c: Chat, _ r: Reading?, _ isInFront: Bool, _ comes: Comes, _ now: Date) -> [Kept] {
        var mine = all.filter { !$0.isOpen }.sorted { $0.at < $1.at }, asks = all.first(where: \.isOpen)
        let agents = (c.running.agents ?? 0) + (c.running.workflows ?? 0) > 0, last = mine.indices.last
        for i in mine.indices {
            mine[i].name = c.name ?? mine[i].name
            // The user went on in this chat, so they saw it.
            if let wrote = r?.human?.at, wrote > mine[i].at { mine[i].isRead = true }
        }
        if let n = c.needs, let i = last, c.turn.endedAt != nil, mine[i].at >= c.turn.startedAt ?? .distantPast {
            // It ended its turn and waits: that is its last reply.
            asks = nil
            let kind = n.kind != .error ? .question : mine[i].kind == .limit ? .limit : Reply.Kind.error
            if mine[i].kind == .tells, r?.human?.at ?? .distantPast < mine[i].at { (mine[i].isRead, mine[i].isTold, mine[i].wasBack) = (false, nil, nil) }
            (mine[i].kind, mine[i].line) = (kind, kind == .question ? n.text : nil)
        } else {
            if let n = c.needs { asks = open(n, c, r, asks) } else { asks = nil }
            // What it needed, it needs no more.
            for i in mine.indices { if [.error, .limit].contains(mine[i].kind) { mine[i].needsNoLine() } else { (mine[i].kind, mine[i].line) = (.tells, nil) } }
        }
        if comes == .everything {
            // The turn is over when Claude Code says so, or when the next one has begun: before that a hook may send it on, and it says more.
            for i in mine.indices where !mine[i].isRead && !mine[i].isDue && (i != last || c.turn.endedAt != nil || mine[i].at < c.turn.startedAt ?? .distantPast) { mine[i].due() }
            Self.newest(&mine) { _ in true }
        } else { for i in mine.indices where !mine[i].isRead && !mine[i].isDue {
            if c.opens.now, i == last { mine[i].due(); continue }
            guard i != last else { continue }
            // It said more since. Short words in between are no news then, nor what only agents or a timer brought about.
            let isSmall = mine[i].words.count < Self.small
            if !Text.marked(mine[i].words).isEmpty { mine[i].due() }
            else if !mine[i].isAnswer || isSmall && (agents || r.map { isBetween(mine[i], $0) } ?? false) { mine[i].needsNoLine() }
            else if !agents { mine[i].due() }
        } }
        if isInFront { for i in mine.indices { mine[i].isRead = true }; asks?.isRead = true }
        // Of those that were read, only the last word.
        return mine.enumerated().filter { !$1.isRead || $0 == last }.map(\.1) + [asks].compactMap { $0 }
    }

    /// Of each chat its last word stands for the earlier ones whose line went and that nobody saw, and for those over the most that wait: a chat that goes on
    /// by itself for days is one place in the list, not hundreds.
    private static func fold(_ all: [Kept]) -> [Kept] {
        var all = all, last: [String: Int] = [:], waits: [String: Int] = [:], goes = Set<Int>()
        for i in all.indices.filter({ !all[$0].isOpen }).sorted(by: { (all[$0].at, $0) > (all[$1].at, $1) }) {
            let chat = all[i].chat
            guard let l = last[chat] else { last[chat] = i; continue }
            guard !all[i].isRead else { continue }
            if all[i].isTold != true, waits[chat, default: 1] < most { waits[chat, default: 1] += 1; continue }
            goes.insert(i)
            if !all[l].isDue { all[l].wasBack = all[i].wasBack == true && (all[l].isOwed != true || all[l].wasBack == true) ? true : nil }
            if all[l].isRead { (all[l].isRead, all[l].isTold) = (false, true) }
            all[l].isOwed = true
        }
        return goes.isEmpty ? all : all.indices.filter { !goes.contains($0) }.map { all[$0] }
    }

    /// Whether an agent brought about what the chat said next.
    private func isBetween(_ k: Kept, _ r: Reading) -> Bool { r.replies.first { $0.at > k.at }?.starter == .agent }

    private func open(_ n: Need, _ c: Chat, _ r: Reading?, _ old: Kept?) -> Kept {
        let at = c.since ?? c.turn.startedAt ?? .distantPast, kind: Reply.Kind = n.kind == .permission ? .permission : n.kind == .error ? .error : .question
        let said = r?.last.flatMap { l in l.at ?? .distantPast >= c.turn.startedAt ?? .distantFuture ? l.text : nil }
        // The files tell first that something is asked, and the hook a moment later what: that is the same question.
        let isSame = old.map { o in o.kind == kind && (o.request == nil || n.request == nil ? abs(o.at.timeIntervalSince(at)) < 5 : o.request == n.request) } ?? false
        var k = isSame ? old! : Kept(id: "\(c.id)-asks-\(Int(at.timeIntervalSince1970 * 1000))", chat: c.id, at: at, words: "", isOpen: true, isDue: true)
        (k.name, k.kind, k.words, k.request) = (c.name, kind, said ?? n.text ?? "", n.request ?? k.request)
        let what = [n.input?["description"], n.command].compactMap { $0 }.joined(separator: ": ")
        k.line = kind == .permission && !what.isEmpty ? what : n.text
        return k
    }

    private func shown(_ all: [Kept], _ live: [String: Chat]) -> Inbox {
        // Nobody can answer a chat that is gone.
        let all = all.filter { !$0.isOpen || live[$0.chat] != nil }
        let due = all.filter { $0.isDue && !$0.isRead && $0.isTold != true }.sorted { ($0.kind == .tells ? 1 : 0, $0.at) < ($1.kind == .tells ? 1 : 0, $1.at) }
        let last = Dictionary(all.map { ($0.chat, $0) }, uniquingKeysWith: { $0.at > $1.at ? $0 : $1 })
        let list = all.filter { last[$0.chat] == $0 || !$0.isRead }.sorted { ($0.at, $0.id) > ($1.at, $1.id) }
        looks = looks.filter { id, _ in list.contains { $0.id == id } }
        return Inbox(waiting: due.prefix(Self.most).sorted { ($0.at, $0.id) < ($1.at, $1.id) }.map(\.id), more: max(0, due.count - Self.most), replies: list.map { look($0, live[$0.chat]) })
    }

    private func look(_ k: Kept, _ c: Chat?) -> Reply {
        var r: Reply
        if let old = looks[k.id], old.0 == k { r = old.1 } else {
            let s = Styled(k.words), isOver = k.isTold == true || k.isOwed == true && !k.isDue && !k.isAnswer
            r = Reply(id: k.id, chatId: k.chat, name: k.name, at: k.at, kind: k.kind, line: k.line.map { Text.opening($0) } ?? Text.opening(k.words), text: s.text, spans: s.spans, cut: s.cut,
                      // What is not worth telling is not worth a mark in the list either; an answer that waits for its agents is.
                      isRead: k.isRead || !k.isDue && !k.isAnswer && !isOver, isTold: !k.isRead && isOver, returns: !k.isRead && k.wasBack != true && (k.isDue || isOver), until: k.until, openURL: nil, otherURL: nil)
            looks[k.id] = (k, r)
        }
        if k.kind != .tells { (r.openURL, r.otherURL) = (c?.openURL, c?.otherURL) }
        return r
    }

    /// True if there was nothing to do.
    private func save() -> Bool {
        guard writes, let memory, memory != saved else { return true }
        guard let data = try? JSONEncoder().encode(memory), Files.keep(data, at: path) else { return false }
        saved = memory
        return true
    }
}
