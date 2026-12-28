import Foundation
import HubCore

/// Reads the state in the background, again only when the system says that a file of it changed or a hook calls, and is the way to the hooks
/// that wait and to the list of ideas. Only with `writes` it changes anything.
final class Watch: @unchecked Sendable {
    struct News: Sendable, Equatable {
        var state: HubState, yesterday: [Finished], settings: Settings
        /// Requests that can be answered, and the chats that a word can be sent to.
        var asks: [Ask] = [], replies: Set<String> = []
        /// The chats of which an agent asks for something.
        var agents: Set<String> = []
        /// The ids of the ideas that the user has taken into a chat, and whether they were ready before.
        var withUser: [String: Bool] = [:]
        /// The steps of every chat and agent while somebody looks (`Feed.acts`).
        var acts: [String: [PageInput.Act]] = [:]
        /// Files that a chat showed and that are gone, while somebody looks (`Sights`).
        var gone: Set<String> = []
        /// Somebody looked, so what runs was read with it.
        var isFull = false
        /// It says of some chat what that runs.
        var knows: Bool { state.chats.contains { $0.work != nil } }
        /// The chat that the user has before the eyes.
        var inFront: String?
        /// Without what only the page shows: what each chat at work does just now, and its past.
        var closed: News {
            var n = self
            (n.acts, n.gone) = ([:], [])
            for i in n.state.chats.indices where n.state.chats[i].state == .working { (n.state.chats[i].step, n.state.chats[i].lastMessage, n.state.chats[i].userMessage, n.state.chats[i].work, n.state.chats[i].running.shells, n.state.chats[i].running.monitors) = (nil, nil, nil, nil, nil, nil) }
            return n
        }
        static func == (a: News, b: News) -> Bool { a.state.same(as: b.state) && a.yesterday == b.yesterday && a.settings == b.settings && a.asks == b.asks && a.replies == b.replies && a.agents == b.agents && a.withUser == b.withUser && a.acts == b.acts && a.gone == b.gone && a.isFull == b.isFull && a.inFront == b.inFront }
    }
    typealias Ears = @Sendable ([String], DispatchQueue, @escaping @Sendable ([String]) -> Void) -> Follow?
    enum Event: Sendable { case news(News), notice(Desk.Notice), tooLate(UUID), ping(Int) }

    let home: String
    private let every: Double, writes: Bool
    private let queue = DispatchQueue(label: "hub.watch", qos: .userInitiated)
    /// Another program may hold the list for seconds. Nobody who waits for an answer has to wait for that.
    private let pen = DispatchQueue(label: "hub.write", qos: .userInitiated)
    // Only used on `queue`.
    private let hub: Hub
    private var sights = Sights()
    private var desk: Desk!
    private var timer: DispatchSourceTimer?, rhythm = 0.0
    private var follow: Follow?, pace = Patience(), due: DispatchTime?, checkedAt = Date.distantPast
    /// The chats whose logs grew since the last glimpse at them.
    private var grown: Set<String> = []
    /// When the system told of a file last, and when it was asked to. It does not, as far as is known: then the clock looks each second until it does.
    private var heardAt = Date.distantPast, askedAt = Date.distantPast, isDeaf = false
    /// How the system is asked; a test can have it say nothing.
    var ears: Ears = { Follow($0, on: $1, tell: $2) }
    private let bells = (clean: Bell(), keep: Bell())
    private var last: News?, told: News?
    /// From when to when a chat needed the user, the newest last: all of them, as the past of its line stays as it was. The oldest go only when there are very many.
    private var answered: [String: [PageInput.Span]] = [:]
    private static let mostWaits = 100
    private var stuck = Stuck()
    /// Threads with a cleaner: one, however often the screens wake up. Two would write over each other's memory.
    private(set) var cleaners = 0
    private var wasFull = false
    private var lines: Set<Int> = []
    private var yesterday: (of: String, all: [Finished])?
    private var taken: Taken
    private let tell: @Sendable (Event) -> Void
    private let runner: Runner, cleaner: Helper, accounts: Helper
    /// The app in front, and whether somebody looks at the page.
    private var front: (id: String?, pid: pid_t)?
    private lazy var log = ClaudeLog(home: home)
    /// It is told when that log grows, and which chat it named last.
    private var growth: Growth?, shown: ClaudeLog.Shown?
    private let isOpen = Flag()
    /// Nobody can see the screens; and autopilot is on, which may take up tonight what was said last in the evening.
    private let isResting = Flag(), isPiloted = Flag()
    /// Threads that ask the tools for their numbers: one.
    private(set) var keepers = 0
    /// The chats at work of which was read what they run, and when that was read last without anybody looking.
    private var works: Set<String> = [], glanced: Set<String> = [], glancedAt = Date.distantPast
    /// How often at most that happens.
    static let everyGlance = 30.0

    /// What the system does not tell is found this late, or up to twice as late if something else was read meanwhile: it looks whether something changed. More often it only looks whether the hooks that ask
    /// are still there. And how old a state may get without a change: some of it depends on the time.
    static let every = 30.0, everyAsked = 0.4, longest = 60.0
    /// While the system tells nothing: how often the clock looks, and how often at most the system is asked anew. What it does not tell within
    /// `hears` seconds it does not tell at all.
    static let everyDeaf = 1.0, everyAnew = 5.0, hears = 0.5

    /// A wait that only the files tell of comes on the screen when it has stood for so long: one that is over in an instant
    /// never flashes. What a hook asks comes at once.
    static let settles = 0.4

    /// Who makes the cleaner version of what the user said about an idea.
    enum Helper: Sendable { case nobody, claude, standIn(String) }

    /// How often somebody looks whether a tool has to be asked for its numbers, or an idea needs a cleaner version: while the page is open or the
    /// list has just changed, and else.
    static let everyBusy = 5.0, everyIdle = 60.0

    /// `accounts`: who may be asked how much is used; a stand-in takes the place of both programs.
    /// `writes`: it may change the list of ideas, and puts back what another program took out of it.
    /// `autopilot`: its program. Without one nothing can be asked of it.
    /// `every`: tests let it look so seldom that only what is told to it can wake it.
    init(home: String, socket: String? = nil, every: Double = Watch.every, writes: Bool = false, autopilot: String? = nil, cleaner: Helper = .nobody, accounts: Helper = .nobody, tell: @escaping @Sendable (Event) -> Void) {
        (self.home, self.every, self.writes, self.cleaner, self.accounts, self.tell) = (home, every, writes, cleaner, accounts, tell)
        runner = Runner(program: autopilot, home: home)
        (hub, taken) = (Hub(home: home, putsBack: writes), Taken(home: home))
        hub.settles = Self.settles
        desk = Desk(socket: socket ?? Desk.socket(home: home), queue: queue) { [weak self] n in
            switch n {
            case .asks: self?.came(.news)
            case let .notice(n): tell(.notice(n))
            case let .tooLate(id): tell(.tooLate(id))
            case let .ping(line): tell(.ping(line))
            }
        }
    }

    /// Whether the hooks reach this app: false if another one has their address.
    func listen() -> Bool { queue.sync { desk.start() } }
    func hangUp() { queue.sync { desk.stop() } }

    func start() {
        queue.async { [self] in
            guard timer == nil else { return }
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.setEventHandler { [weak self] in self?.tick() }
            (timer, rhythm) = (t, 0)
            if isResting.value { isResting.value = false; bells.clean.ring(); bells.keep.ring() }
            hear()
            growth = Growth(of: ClaudeLog.path(home: home), on: queue) { [weak self] in
                // Most of its lines are about something else.
                guard let self, front?.id == Front.claude, case let new = log.look(), new != shown else { return }
                shown = new
                came(.front)
            }
            look()
            t.resume()
            clean()
            keep()
        }
    }

    /// Has the system tell of every change, from now on.
    private func hear() {
        askedAt = Date()
        let places = Sign.folders.map { (Follow.real(home + "/" + $0.0), $0.1) }
        follow = ears(places.map(\.0), queue) { [weak self] paths in
            guard let self else { return }
            (heardAt, isDeaf) = (Date(), false)
            if paths.contains(where: { $0.hasSuffix("/queue.md") }) { bells.clean.ring() }
            let signs = paths.map { ($0, Sign.of($0, in: places)) }
            for s in [Sign.front, .news, .log] where signs.contains(where: { $0.1 == s }) { came(s) }
            glimpse(at: signs.compactMap { $0.1 == .log ? Sign.chat($0.0) : nil })
        }
        if follow == nil { isDeaf = true }
    }
    /// A file changed, and since before `then` the system told of none. It may be a moment late, but not by much.
    private func suspect(since then: Date) {
        queue.asyncAfter(deadline: .now() + Self.hears) { [weak self] in
            guard let self, timer != nil, heardAt < then, askedAt < then else { return }
            let wasDeaf = isDeaf
            isDeaf = true
            if abs(Date().timeIntervalSince(askedAt)) >= Self.everyAnew { hear() }
            if !wasDeaf { look() }
        }
    }

    /// The numbers of the accounts come from the tools themselves, which can take most of a minute. So this has a thread of its own,
    /// one, and one question at a time.
    private func keep() {
        let programs: [String: String]?
        switch accounts {
        case .nobody: return
        case .claude: programs = nil
        case let .standIn(p): programs = ["claude": p, "codex": p]
        }
        guard writes, keepers == 0 else { return }
        keepers += 1
        Thread.detachNewThread { [weak self, home, isOpen, isResting, bell = bells.keep] in
            let keeper = AccountKeeper(home: home, programs: programs)
            while autoreleasepool(invoking: {
                guard self != nil else { return false }
                if !isResting.value { keeper.step(isOpen: isOpen.value) }
                return true
            }) { let s = isOpen.value ? Self.everyBusy : Self.everyIdle; bell.wait(soon: s, late: s) }
        }
    }

    /// The page is there to be looked at: only then the core reads what every chat and agent does.
    func opened(_ on: Bool) {
        isOpen.value = on
        if on { bells.keep.ring() }
        queue.async { [self] in
            guard hub.isOpen != on else { return }
            hub.isOpen = on
            if on { sights.forget(); look(always: true); return }
            // Once it has gone, the main thread lets go of what only the page showed.
            queue.asyncAfter(deadline: .now() + 1) { [weak self] in if let self, !hub.isOpen, timer != nil { told = nil; look(always: true) } }
        }
    }
    /// A click led nowhere: that file has gone since it was looked at last, and its mark goes out.
    func missed() { queue.async { [self] in sights.forget(); if timer != nil { look(always: true) } } }
    /// Another app came to the front.
    func front(_ id: String?, _ pid: pid_t) { queue.async { [self] in front = (id, pid); if timer != nil { look() } } }
    /// The user let go of these replies.
    func unseen(_ replies: [String]) { queue.async { [self] in hub.unseen(replies); look(always: true) } }
    func returned(_ replies: [String]) { queue.async { [self] in hub.returned(replies); look(always: true) } }
    func dismiss(_ replies: [String]) { queue.async { [self] in hub.dismiss(replies); look(always: true) } }

    /// The cleaner has a thread of its own, once, as it waits for Claude. It goes on while the screens sleep: what was said last
    /// in the evening can be ready for autopilot in the night.
    private func clean() {
        let program: String?
        switch cleaner {
        case .nobody: return
        case .claude: program = nil
        case let .standIn(p): program = p
        }
        guard writes, cleaners == 0 else { return }
        cleaners += 1
        Thread.detachNewThread { [weak self, home, isResting, isPiloted, bell = bells.clean] in
            let cleaner = Cleaner(home: home, claude: program)
            while autoreleasepool(invoking: {
                guard self != nil else { return false }
                if !isResting.value || isPiloted.value { cleaner.step() }
                self?.note(cleaner.problem)
                return true
            }) { bell.wait(soon: Self.everyBusy, late: Self.everyIdle) }
        }
    }
    private func note(_ p: Problem?) { queue.async { [self] in stuck.note(p, at: Date()) } }

    /// While the screens sleep nobody looks.
    func stop() { queue.async { [self] in timer?.cancel(); (timer, follow, growth) = (nil, nil, nil); isResting.value = true } }

    /// Something happened, says a hook or the system.
    private func came(_ s: Sign) {
        look(in: pace.wait(s, isOpen: hub.isOpen, now: Date()))
    }
    /// These logs grew. What each chat does just now can wait, but not that it asks, begins or ends.
    private func glimpse(at chats: [String]) {
        let isBooked = !grown.isEmpty
        grown.formUnion(chats)
        guard !isBooked, !grown.isEmpty else { return }
        queue.asyncAfter(deadline: .now() + pace.glimpse(now: Date()), qos: .userInitiated, flags: .enforceQoS) { [weak self] in
            guard let self else { return }
            defer { grown = [] }
            pace.glimpsedAt = Date()
            if timer != nil, hub.glimpse(grown) { look() }
        }
    }
    /// One look for everything that comes until then.
    private func look(in seconds: Double) {
        if seconds <= 0 { look(); return }
        let at = DispatchTime.now() + seconds
        if let due, due <= at { return }
        due = at
        // What nobody waits for makes way for the work of the user.
        queue.asyncAfter(deadline: at, qos: hub.isOpen || seconds < 2 ? .userInitiated : .utility, flags: .enforceQoS) { [weak self] in if let self, due == at { due = nil; if timer != nil { look() } } }
    }
    /// The clock. While a chat asks it comes often, and then mostly only sees that the hook still waits.
    private func tick() {
        desk.sweep()
        growth?.find()
        if follow == nil, abs(Date().timeIntervalSince(askedAt)) >= Self.everyAnew { hear() }
        if !isDeaf, desk.lines == lines, !hub.isInDoubt, desk.ofAgents.isEmpty, last?.agents.isEmpty ?? true, desk.isFull == wasFull, case let ago = Date().timeIntervalSince(checkedAt), ago >= 0, ago < every - 0.5 { return }
        look()
    }

    private func look(always: Bool = false) {
        desk.sweep()
        let isLooked = hub.isOpen
        defer { hub.isOpen = isLooked }
        let now = Date(), asked = Set(desk.asks.map(\.asked)), lastly = checkedAt
        checkedAt = now
        if hub.asked != asked { hub.asked = asked }
        for end in desk.takeEnds() { hub.stopped(end) }
        // Another tab of a terminal comes to the front without a word, so it is asked each time.
        hub.inFront = front.flatMap { f in Front.which(last?.state.chats ?? [], app: f, home: home, log: log)?.id }
        defer {
            // Asked for at every look, as only the soonest one is kept.
            if let at = hub.settlesAt { look(in: max(0.02, at.timeIntervalSinceNow + 0.005)) }
            if !isLooked, glanced != works { look(in: max(0.05, Self.everyGlance - abs(now.timeIntervalSince(glancedAt)))) }
            let new = !desk.asks.isEmpty ? min(every, Self.everyAsked) : isDeaf ? min(every, Self.everyDeaf) : !desk.ofAgents.isEmpty ? min(every, 2) : every
            if let timer, new != rhythm { rhythm = new; timer.schedule(deadline: .now() + new, repeating: new, leeway: .milliseconds(Int(new * 200))) }
        }
        // The first look does not know the earlier chats yet, and that there are none is no change.
        // What a chat runs is read once when it is first seen at work, so that no page begins without it.
        let glances = !isLooked && glanced != works && abs(now.timeIntervalSince(glancedAt)) >= Self.everyGlance
        let age = now.timeIntervalSince(pace.readAt)
        let hasChanged = hub.hasChanged()
        // (What an agent asks goes by the time. The clock comes every 2 s then, and up to 0.4 s late once and not the next time.)
        if hub.isTouched, heardAt < lastly { suspect(since: lastly) }
        guard hasChanged || always || glances || hub.isUnfinished || last.map { $0.state.earlier == nil } ?? false || desk.lines != lines || desk.ofAgents != last?.agents || desk.isFull != wasFull || !desk.ofAgents.isEmpty && age >= 1.5 || age >= Self.longest || age < 0 else { return }
        pace.readAt = now
        if glances { (hub.isOpen, glancedAt) = (true, now) }
        // Another look brings what this one could not wait for.
        defer { if hub.isUnfinished || last?.state.earlier == nil { look(in: hub.isInDoubt ? Self.everyAsked : 1) } }
        var state = hub.read(now: now)
        works = Set(state.chats.filter { [.working, .needsYou].contains($0.state) }.map(\.id))
        glanced = hub.isOpen ? works : glanced.intersection(works)
        if let p = stuck.shown(at: now) { state.problems.append(p) }
        wasFull = desk.isFull
        if wasFull { state.problems.append(Problem(source: "hooks", text: "\(Door.mostLines) chats wait for an answer, so new ones ask only in Claude")) }
        if yesterday?.of != state.today.date { yesterday = (state.today.date, before(now)) }
        let settings = Settings(home: home)
        desk.keep(state.chats, over: hub.closed, silent: state.autopilot.chatId, isMute: !settings.notifies)
        lines = desk.lines
        if writes { taken.follow(state.ideas) }
        var news = News(state: state, yesterday: yesterday?.all ?? [], settings: settings, asks: desk.asks, replies: Set(state.chats.filter { $0.listens && desk.hears($0.id) }.map(\.id)), agents: desk.ofAgents,
                        withUser: Dictionary(taken.all.map { ($0.id, $0.wasReady) }, uniquingKeysWith: { a, _ in a }))
        news.inFront = hub.inFront
        for c in state.chats where c.state == .working { if let was = last?.state.chats.first(where: { $0.id == c.id && $0.state == .needsYou }) {
            answered[c.id] = (answered[c.id] ?? []).suffix(Self.mostWaits - 1) + [.init(from: (was.since ?? now).timeIntervalSince1970, to: now.timeIntervalSince1970)]
        } }
        answered = answered.filter { a in state.chats.contains { $0.id == a.key } }
        news.acts = Feed.acts(hub, state, answered: answered)
        (news.isFull, news.gone) = (isLooked, isLooked ? sights.gone(state, now: now) : [])
        if news.state.chats.map(\.id) != last?.state.chats.map(\.id), front != nil { look(in: 0.05) }
        (last, isPiloted.value) = (news, news.state.autopilot.enabled)
        // With the page closed the main thread hears only of what can be seen then.
        if !glances, let told, isLooked ? news == told : news.closed == told.closed { return }
        told = news
        tell(.news(news))
    }

    /// What the day before brought. It does not change any more, so once a day is enough.
    private func before(_ now: Date) -> [Finished] {
        guard let day = Calendar.current.date(byAdding: .day, value: -1, to: now) else { return [] }
        let f = DateFormatter()
        (f.locale, f.dateFormat) = (Locale(identifier: "en_US_POSIX"), "yyyy-MM-dd")
        let d = hub.day(f.string(from: day), now: now)
        return d.chats + d.ticked + d.autopilot
    }

    // MARK: answers. Everything is looked at once more in the moment they go out; `done` says whether they got there.

    func answer(_ id: UUID, _ a: Answer, done: @escaping @Sendable (Bool) -> Void) {
        // The core closes a request only when two looks found it over. An answer waits for no second one: what the chat does not show
        // as asked right now is not answered.
        queue.async { [self] in look(always: true); done(last?.state.chats.contains { $0.needs?.request == id.uuidString } == true && desk.answer(id, a)); look() }
    }
    func reply(to chat: String, _ words: String, done: @escaping @Sendable (Bool) -> Void) {
        queue.async { [self] in look(always: true); done(last?.replies.contains(chat) == true && desk.reply(to: chat, words)); look() }
    }
    /// Called on the main thread: only that says that the app still runs.
    @MainActor func alive(_ line: Int) { queue.async { [self] in desk.alive(line) } }
    func shown(_ id: UUID) { queue.async { [self] in desk.shown(id) } }

    // MARK: ideas

    /// Changes the list. The state that comes with it is told before `done` says what became of it.
    func write(_ c: Change, revision: String?, done: @escaping @Sendable (Written) -> Void) {
        pen.async { [self] in
            let idea = c.idea.flatMap { id in queue.sync { last?.state.ideas.idea(id) } }
            let result = Result { () throws -> String? in
                guard writes else { throw QueueWriter.Refusal.notAllowed("this one only looks") }
                return try write(c, idea, revision)
            }.mapError { $0 as? QueueWriter.Refusal ?? .cannotWrite($0.localizedDescription) }
            queue.async { [self] in
                if case .success = result, let idea {
                    if case .take = c, idea.state != .needsYou { taken.add(idea) }
                    if case .giveBack = c { taken.remove(idea.id) }
                }
                look(always: true)
                done(result)
            }
        }
    }

    private func write(_ c: Change, _ idea: Idea?, _ revision: String?) throws -> String? {
        let list = QueueWriter(home: home)
        switch c {
        case let .add(words): return try list.add(words)
        case let .say(words, about: id): try list.say(words, about: id)
        case let .move(id, to): try list.move(id, to: { switch to { case let .before(o): .before(o); case let .after(o): .after(o) } }(), revision: revision)
        // One that waits for the user starts nowhere, so it needs no tag.
        case let .take(id): if idea?.state != .needsYou { try list.mark(id, as: .held) }
        case let .giveBack(id): try list.mark(id, as: idea.map { i in queue.sync { taken.wasReady(i) } } == true ? .ready : .rough)
        case let .putBack(n): if try list.putBack(again: n) == 0 { throw QueueWriter.Refusal.notFound }
        case let .letGo(n): try list.letGo(n)
        }
        return nil
    }

    /// Asks autopilot for something. Its new state is told before `done` says what became of it.
    func order(_ o: Order, done: @escaping @Sendable (Refused) -> Void) {
        runner.run(o) { [self] why in queue.async { [self] in look(always: true); done(why) } }
    }

    /// Takes what the user does with the model to hooks and list, and says what became of it. App and tests use the same way.
    @MainActor func serve(_ m: Model, now: @escaping @MainActor () -> Double) {
        m.answer = { [weak self, weak m] id, a in
            guard let chat = m?.asks.first(where: { $0.id == id })?.chat else { return }
            var words: String?
            if case let .deny(w) = a, !w.isEmpty { words = w }
            let said = words
            self?.answer(id, a) { ok in DispatchQueue.main.async { m?.catchUp?(); m?.sent(chat, request: id, words: said, ok: ok, at: now()) } }
        }
        m.reply = { [weak self, weak m] chat, words in self?.reply(to: chat, words) { ok in DispatchQueue.main.async { m?.catchUp?(); m?.sent(chat, request: nil, words: words, ok: ok, at: now()) } } }
        m.shown = { [weak self] in self?.shown($0) }
        m.dismiss = { [weak self] in self?.dismiss($0) }
        m.unseen = { [weak self] in self?.unseen($0) }
        m.returned = { [weak self] in self?.returned($0) }
        m.write = { [weak self, weak m] c, revision, done in self?.write(c, revision: revision) { r in DispatchQueue.main.async { m?.catchUp?(); done(r, now()) } } }
        m.order = { [weak self, weak m] o, done in self?.order(o) { why in DispatchQueue.main.async { m?.catchUp?(); done(why, now()) } } }
    }
}

extension Model {
    func take(_ n: Watch.News) {
        var n = n
        if !n.isFull { keep(&n) }
        (state, yesterday, asks, replies, agents, withUser, limits, allowOnceFirst, comes, notifies, stays, awayAfter, acts, lost) = (n.state, n.yesterday, n.asks, n.replies, n.agents, n.withUser, n.settings.limits, n.settings.allowOnceFirst, n.settings.comes, n.settings.notifies, n.settings.stays, n.settings.awayAfter, n.acts, n.gone)
        isFull = n.isFull
    }
    /// Nobody looked, so the core did not read what the chats run. Of those still at work it is what was known last, so that no page begins without it.
    private func keep(_ n: inout Watch.News) {
        for i in n.state.chats.indices where n.state.chats[i].work == nil && [.working, .needsYou].contains(n.state.chats[i].state) {
            let c = n.state.chats[i]
            guard let was = state?.chats.first(where: { $0.id == c.id }), var w = was.work else { continue }
            // Its turns are told by itself, and that no agent works any more, too.
            if was.turn.startedAt != c.turn.startedAt { w.rounds = [] }
            if c.agentsAtWork == 0 { w.things.removeAll { $0.kind != .command && $0.ended == nil } }
            n.state.chats[i].work = w
            n.acts.merge(acts.filter { $0.key == c.id || $0.key.hasPrefix(c.id + ".") }) { new, _ in new }
        }
    }
}

/// One thread says it, another one reads it.
private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var on = false
    var value: Bool { get { lock.withLock { on } } set { lock.withLock { on = newValue } } }
}

/// Claude could not be asked for a cleaner version. The words are safe and it tries again by itself, so for ten minutes, such as on a
/// train, nobody needs to know.
struct Stuck {
    private var since: Date?, what: Problem?
    mutating func note(_ p: Problem?, at: Date) { (since, what) = (p == nil ? nil : since ?? at, p) }
    func shown(at: Date) -> Problem? { since.map { at.timeIntervalSince($0) >= 600 } == true ? what : nil }
}

/// One app at a time, whoever starts it. The lock goes with the process, also when that is killed.
struct OnlyOne {
    private let file: Int32
    init?(_ path: String) {
        file = open(path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard file >= 0 else { return nil }
        guard flock(file, LOCK_EX | LOCK_NB) == 0 else { close(file); return nil }
    }
    func release() { close(file) }
}
