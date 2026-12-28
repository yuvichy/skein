import Foundation

/// Reads the whole state. Keep one and ask again: it remembers how far it read each transcript.
/// It never writes; `QueueWriter` does. Only with `putsBack` it lets that put back, once, what another program
/// took out of the list of ideas, and remembers which replies were read. One thread at a time.
public final class Hub {
    public let home: String
    public let putsBack: Bool
    /// The requests for permission whose hooks wait. The interface puts them in and takes them out.
    public var asked: Set<Asked> = [] { didSet { lastStamps = [] } }
    /// Those of them that the last two times `read` found over, such as answered in the chat, which does not end the hook.
    /// Nothing shows them any more: end their hooks without a word and take them out.
    /// Also those of background chats, at once.
    public var closed: Set<Asked> { asked.intersection(chats.closed.union(chats.unheard)).union(asked.filter { others.contains($0.chatId) }) }
    /// Sessions of autopilot, of tools and of tests: nobody watches them, and nobody would answer them here.
    private var others: Set<String> = []
    /// The turn of a chat ended, as its Stop hook tells it.
    public func stopped(_ s: Stopped) { chats.stopped[s.chatId] = s; lastStamps = [] }
    let chats: ChatReader
    private let agents: AgentReader
    /// Whether somebody looks: only then a chat has its `work`. How far back that goes, in seconds.
    public var isOpen = false, reach: TimeInterval = 1800
    /// How old the day and the accounts may get while files change: reading them costs ten times the rest. An account that changed, a turn that
    /// ended or somebody who looks does not wait for it.
    static let resting = 60.0
    private let days: DayReader
    private let accounts: AccountReader
    private var known: [String: AccountReader.Found] = [:], knownAt = Date.distantPast, knownOf: [String?] = []
    private let mail: Mail
    private let history: HistoryReader
    /// `read` waits until the earlier chats are there, for a program that asks only once. Without it they come with a later one.
    public var waitsForEarlier = false
    /// The chat that the user has before the eyes, if any: what it says there needs no other place.
    public var inFront: String? { didSet { if inFront != oldValue { lastStamps = [] } } }
    /// So long a wait that no hook told of has to stand before it counts, and so far apart are the two looks that close a request. 0: at once, for a
    /// program that looks only once.
    public var settles: Double { get { chats.settles } set { chats.settles = newValue } }
    /// When the next one of them counts: `read` should be called again then.
    public var settlesAt: Date? { chats.settlesAt }
    /// The user has seen these replies, by their ids.
    public func dismiss(_ replies: [String]) { mail.dismiss(replies); lastStamps = [] }
    /// These were told, and nobody was seen to look: they do not wait any more, and stay unread until the user saw them or their chat.
    public func unseen(_ replies: [String]) { mail.unseen(replies); lastStamps = [] }
    /// These are shown again, as the user came back, or are never to be: no second time.
    public func returned(_ replies: [String]) { mail.returned(replies); lastStamps = [] }
    private var lastStamps: [Stamp?] = []
    private var lastDay: (Date, String, Day)?, lastEnds: [String: Date]?, hasEnded = false
    private var lastQueue: (stamp: Stamp, queue: Queue, size: Int)?
    private var lastJournal: (Stamp?, Result<[Journal.Entry], QueueWriter.Refusal>)?
    private var lastIdeas: (from: String, AutopilotReader.Word, [Idea])?

    public init(home: String, putsBack: Bool = false) {
        (self.home, self.putsBack) = (home, putsBack)
        chats = ChatReader(home: home)
        agents = AgentReader(home: home, writes: putsBack)
        days = DayReader(home: home)
        accounts = AccountReader(home: home, book: AccountBook(home: home))
        mail = Mail(home: home, writes: putsBack)
        chats.back = mail.back
        history = HistoryReader(home: home, writes: putsBack)
    }

    /// The whole last message of a chat, however long, as of the last `read`: the state has only the beginning of a very long one.
    public func lastMessage(of chat: String) -> String? { chats.last(chat).map(Self.plain) }

    /// Every step of an agent, or of the chat itself, as of now; nil if there is no such one.
    public func steps(chat: String, of agent: String? = nil) -> [WorkStep]? { agents.steps(chat: chat, of: agent) }

    /// Markdown without its signs, line by line.
    public static func plain(_ markdown: String) -> String { Text.plainLines(markdown).joined(separator: "\n") }

    /// One line that says what a reply is about, of whole words.
    public static func opening(_ markdown: String, _ limit: Int = 110) -> String { Text.opening(markdown, limit) }

    /// `day`: "2026-12-25", or nil for today.
    public func read(day: String? = nil, now: Date = Date()) -> State {
        var problems: [Problem] = []
        let (config, wrong) = Config.load(home)
        if let wrong { problems.append(wrong) }
        let (pilot, memory, noState) = AutopilotReader.read(home: home, now: now)
        var autopilot = pilot
        if let noState { problems.append(noState) }

        let today = Times.local(now)
        var queue = queue(now, &problems)
        // A list that is gone lacks everything.
        var entries = journal(&problems), check = Journal.check(entries, queue ?? Queue([]), now)
        if putsBack, !check.due.isEmpty || !check.settled.isEmpty {
            do {
                var w = QueueWriter(home: home)
                w.now = { now }
                if try w.putBack() > 0 {
                    queue = self.queue(now, &problems)
                    entries = journal(&problems)
                    check = Journal.check(entries, queue ?? Queue([]), now)
                }
            } catch { problems.append(Problem(source: "ideas", text: "\(error)")) }
        }
        let missing = check.missing.map { e in
            let words = e.words.map(QueueWriter.said)
            return Missing(n: e.n, at: Times.local(e.time, "%Y-%m-%d %H:%M"), title: e.text.isEmpty ? QueueWriter.shortTitle(words ?? "") : Queue.title(of: e.text).0, words: words, again: check.again.contains(e.n))
        }
        if !missing.isEmpty { problems.append(Problem(source: "ideas", text: missing.count == 1 ? "something you said is missing in the list" : "\(missing.count) things you said are missing in the list")) }
        let wanted = day ?? today
        // Looking through all projects costs the most and changes the least.
        let isDayOld = lastDay.map { $0.1 != wanted || now.timeIntervalSince($0.0) >= (isOpen ? 10 : Self.resting) || now < $0.0 } ?? true || hasEnded
        hasEnded = false
        // Each of the two uses its own part of what is remembered.
        nonisolated(unsafe) let me = self, past = memory
        let list = queue
        nonisolated(unsafe) var live: [Chat] = [], unread: [Problem] = []
        DispatchQueue.concurrentPerform(iterations: isDayOld ? 2 : 1) { i in
            if i == 1 { me.lastDay = (now, wanted, me.days.read(wanted, config, autopilot: past, queue: list)); return }
            live = me.chats.read(config, asked: me.asked, now: now, problems: &unread)
        }
        problems += unread
        // What such a turn brought is read the next time, so that nobody waits for it now.
        let ends = Dictionary(live.compactMap { c in c.turn.endedAt.map { (c.id, $0) } }, uniquingKeysWith: { a, _ in a })
        hasEnded = lastEnds.map { was in ends.contains { was[$0.key] != $0.value } } ?? false
        lastEnds = (lastEnds ?? [:]).merging(ends) { $1 }
        let paths = live.map { chats.path($0.id) }
        if paths != knownOf || now.timeIntervalSince(knownAt) >= Self.resting || now < knownAt { (known, knownAt, knownOf) = (accounts.look(config, live: paths.compactMap { $0 }, now: now), now, paths) }
        for (i, path) in paths.enumerated() { live[i].account = (path.flatMap(accounts.owner(of:)) ?? live[i].hostSessionId.flatMap(accounts.owner(inApp:)))?.id }
        let who = known.values.sorted { ($0.isSignedIn ? 0 : 1, $0.who.tool.rawValue, $0.who.id) < ($1.isSignedIn ? 0 : 1, $1.who.tool.rawValue, $1.who.id) }.map { Account($0, config, now: now) }
        // The one place that says which chats are the user's: page, inbox, earlier chats and every count follow from it.
        let never = DayReader.sessions(of: memory).union(live.filter { $0.name?.hasPrefix("autopilot-") == true || Paths.isScratch($0.folder ?? "") }.map(\.id))
        let inbox = mail.read(live, never: never, config, inFront: inFront, now: now, problems: &problems) { chats.reading($0) }
        live.removeAll { never.contains($0.id) }
        others = never.union(chats.hidden)
        let logs = live.compactMap { c in chats.path(c.id).flatMap { p in chats.process(c.pid).map { (c.id, (path: p, born: $0.started)) } } }
        agents.read(&live, logs: Dictionary(uniqueKeysWithValues: logs), isOpen: isOpen, reach: reach, now: now)
        let from = "\(queue?.revision ?? "") \(today)", word = AutopilotReader.word(memory, list: lastQueue?.stamp.modified, now: now)
        if lastIdeas?.from != from || lastIdeas?.1 != word { lastIdeas = (from, word, queue?.ideas(today: today, home: home, word: word) ?? []) }
        let items = lastIdeas!.2
        // Autopilot has a reason for each idea that cannot start, except the one at work. If not, it has not looked again after a start.
        let isSilent = word.next == nil && items.contains { $0.state == .ready && $0.because == nil && $0.id != autopilot.ideaId }
        // Only an idea that is in the list can be pointed at.
        if !items.contains(where: { $0.id == autopilot.ideaId }) { autopilot.ideaId = nil }
        if !items.contains(where: { $0.id == autopilot.countdown?.ideaId }) { autopilot.countdown?.ideaId = nil }
        if !items.contains(where: { $0.id == autopilot.notStarted?.ideaId }) { autopilot.notStarted?.ideaId = nil }
        var finished = lastDay!.2
        let links = Dictionary(live.compactMap { c in c.openURL.map { (c.id, $0) } }, uniquingKeysWith: { a, _ in a })
        for i in finished.chats.indices { finished.chats[i].openURL = finished.chats[i].chatId.flatMap { links[$0] } }
        problems += health(now)
        // An idea keeps its place on the screen when its words, of which its id is made, become others.
        var renamed: [String: String] = [:]
        if var q = queue {
            q.renamed = Journal.renamed(entries)
            for old in q.renamed.keys { if let id = q.idea(old)?.id, id != old { renamed[old] = id } }
        }
        // Another day is asked for its results alone.
        let earlier = day == nil ? history.read(HistoryReader.Ask(live: Set(live.map(\.id)), never: never, config: config, now: now), waits: waitsForEarlier) : nil
        return State(generatedAt: now, chats: live, inbox: inbox, earlier: earlier, usage: Usage(who), accounts: who, runsOutFirst: State.First(who, now: now), ideas: IdeaList(revision: queue?.revision, items: items, nextUnknown: word.unknown ?? (isSilent ? AutopilotReader.notSaid : nil), missing: missing, renamed: renamed), today: finished, autopilot: autopilot, problems: problems)
    }

    /// The list as it is, or for a few seconds as it was, while it looks as if somebody is writing it.
    private func queue(_ now: Date, _ problems: inout [Problem]) -> Queue? {
        let path = Queue.path(home)
        guard let s = Stamp(path) else { lastQueue = nil; return nil }
        if let old = lastQueue, old.stamp == s { return note(old.queue, &problems) }
        guard s.size < 50_000_000, let b = Files.bytes(path, 0, s.size) else {
            problems.append(Problem(source: "ideas", text: "queue.md cannot be read"))
            return nil
        }
        if let old = lastQueue, QueueWriter.oddity(b, last: old.size) != nil, now.timeIntervalSince(s.modified) < 3 { return old.queue }
        lastQueue = (s, Queue(b), b.count)
        return note(lastQueue!.queue, &problems)
    }

    private func note(_ q: Queue, _ problems: inout [Problem]) -> Queue {
        if q.endsInComment { problems.append(Problem(source: "ideas", text: "queue.md ends inside a comment, so ideas may be hidden")) }
        return q
    }

    private func journal(_ problems: inout [Problem]) -> [Journal.Entry] {
        let path = Journal.path(besides: QueueWriter.target(Queue.path(home))), s = Stamp(path)
        if s == nil || lastJournal?.0 != s { lastJournal = (s, Result { () throws(QueueWriter.Refusal) in try Journal.read(path) }) }
        switch lastJournal!.1 {
        case let .success(entries): return entries
        case let .failure(why): problems.append(Problem(source: "ideas", text: "\(why)")); return []
        }
    }

    /// A request was found over once: only a second look, whether a file changes or not, makes it sure.
    public var isInDoubt: Bool { !chats.doubted.isEmpty }
    /// `read` should be called again soon, although nothing else changes.
    public var isUnfinished: Bool { isInDoubt || hasEnded || history.hasNews }

    /// What another day brought, without reading a single chat anew.
    public func day(_ day: String, now: Date = Date()) -> Day {
        DayReader(home: home).read(day, Config.load(home).0, autopilot: AutopilotReader.read(home: home, now: now).1, queue: Stamp(Queue.path(home)).flatMap { s in s.size < 50_000_000 ? Files.bytes(Queue.path(home), 0, s.size) : nil }.map { Queue($0) })
    }

    /// The logs of these chats grew. Reads only the new end of each, and says whether one of them asks, begins or ends with it: then `read` is due at once.
    public func glimpse(_ chats: Set<String>) -> Bool { self.chats.glimpse(chats, asked: Set(asked.map(\.chatId))) }

    /// At the last `hasChanged` the files themselves were not as at the call before, whatever else it had to say.
    public private(set) var isTouched = false

    /// Whether a file changed since the last call, or a chat is gone. Costs a few dozen `stat` calls.
    public func hasChanged() -> Bool {
        let c = home + "/.claude/"
        let one = ["status/status.json", "autopilot/state.json", "autopilot/queue.md", "autopilot/queue-journal.jsonl"].map { Stamp(c + $0) }
        let stamps = one + [Stamp(Config.path(home))] + chats.stamps() + agents.stamps(isOpen: isOpen)
        // What else is looked at can change with what is known of the chats. Their own files come first.
        let own = one.count + 1 + chats.files
        isTouched = !lastStamps.isEmpty && stamps != lastStamps && (stamps.count == lastStamps.count || stamps.prefix(own) != lastStamps.prefix(own))
        defer { lastStamps = stamps }
        // What was found over once is looked at again, whether a file changes or not.
        if accounts.hasChanged(Config.load(home).0) { knownAt = .distantPast; return true }
        return history.hasNews || stamps != lastStamps || isInDoubt || settlesAt.map { $0 <= Date() } ?? false || chats.hasLost
    }

    /// What was seen of a limit since it began, oldest first, as of the last `read`: for its curve.
    public func curve(account: String, limit: String) -> [(at: Date, used: Double)] {
        guard let readings = known[account]?.withResets, let s = readings.reversed().lazy.compactMap({ r in r.limits.first { $0.id == limit } }).first else { return [] }
        return Account.points(readings, s)
    }

    /// What claude-status found broken, if it looked lately.
    private func health(_ now: Date) -> [Problem] {
        guard let s = Files.object(home + "/.claude/status/status.json"), let at = s.time("generated_at"),
              now.timeIntervalSince(at) < s.number("stale_after_s") ?? 900 else { return [] }
        return (s["signals"] as? [JSON] ?? []).filter { $0.string("state") == "red" }
            .map { Problem(source: $0.string("id") ?? "status", text: $0.string("summary") ?? "broken") }
    }
}
