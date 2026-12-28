import AppKit
import HubCore

/// State, machine and stage together: what comes in changes the machine, the machine and the state make the page, and the
/// stage goes there. It knows no window, so tests and pictures use the very same thing as the app.
@MainActor final class Model {
    let stage: Stage
    private(set) var place: Place
    private(set) var machine = Machine()
    private(set) var scene: Scene?
    /// Something the picture is made of was told and is not in it yet. Else an event that changes nothing in the machine makes nothing anew.
    private var isStale = true
    var state: HubState? { didSet { (made, isStale) = (nil, true) } }
    var yesterday: [Finished]? { didSet { isStale = true } }
    /// The requests that are open, and who hears a reply.
    var asks: [Ask] = [] { didSet { isStale = true } }
    var replies: Set<String> = [] { didSet { isStale = true } }
    /// The chats of which an agent asks for something.
    var agents: Set<String> = [] { didSet { isStale = true } }
    /// The ideas that the user has taken into a chat, by their ids, and whether they were ready before.
    var withUser: [String: Bool] = [:] { didSet { isStale = true } }
    private(set) var notices: [Desk.Notice] = [] { didSet { isStale = true } }

    /// The app does these. It says with `.went` what became of an address, and with `sent` what became of an answer.
    var go: ((String) -> Void)?, copy: ((String) -> Void)?
    /// A link in a reply was clicked: a page of the web, or a letter.
    var visit: ((String) -> Void)?
    var answer: ((UUID, Answer) -> Void)?, reply: ((String, String) -> Void)?
    /// Changes the list of ideas, whose ids stand in it, and says what became of it. The state that comes with it is told first.
    var write: ((Change, _ revision: String?, _ done: @escaping @MainActor @Sendable (Written, Double) -> Void) -> Void)?
    /// Asks autopilot for something, and says what became of it. Its new state is told first.
    var order: ((Order, _ done: @escaping @MainActor @Sendable (Refused, Double) -> Void) -> Void)?
    /// Nobody has touched this Mac for some minutes.
    var isAway: () -> Bool = { false }
    /// Somebody has touched it just now. In a line of its own: swiftc gave it the value of the one before when both stood in one.
    var isHere: () -> Bool = { true }
    /// For how long nobody has touched it, and after how long nobody is there; 0: that is never asked.
    var untouched: () -> Double = { 0 }
    var awayAfter = Settings.awayAfter { didSet { isStale = true } }
    /// It is locked or sleeps.
    var isShut = false { didSet { isStale = true } }
    var limits = Limits() { didSet { isStale = true } }
    /// What else has "Allow" lit first, as the user set it.
    var allowOnceFirst: [String] = [] { didSet { isStale = true } }
    /// Which words of a chat are a line. The core decides; here it is about whether a newer one takes the line of the older one.
    var comes = Comes.everything { didSet { isStale = true } }
    /// As the user set it: whether anything comes by itself.
    var notifies = true { didSet { isStale = true } }
    private var didNotify = true
    /// So many seconds a finished message stays; 0: until it is taken away.
    var stays: Double { get { machine.stays } set { (machine.stays, isStale) = (newValue, true) } }
    /// What came while a film or a game had the screen: whose it was, how it began, and whether it needed the user.
    private var missed: [(name: String, text: String, reply: String?)] = []
    var home = "/nowhere"
    /// A notice can be seen now.
    var shown: ((UUID) -> Void)?
    /// The user has seen these replies, by their ids in the inbox.
    var dismiss: (([String]) -> Void)?
    /// Puts a Return into the app in front.
    var handOn: (() -> Void)?
    /// Their lines went by themselves: nobody was seen to look.
    var unseen: (([String]) -> Void)?
    /// These are shown for the second time, or are never to be.
    var returned: (([String]) -> Void)?
    /// Whether the user looks at this chat in its own app.
    var isInFront: (Chat) -> Bool = { _ in false }
    /// Whether a sheet that opens by itself could be seen at all.
    var canShow = true { didSet { isStale = true } }
    /// The newest state may still wait for a movement to end. What became of an answer or a change is heard only after it.
    var catchUp: (() -> Void)?
    /// Something changed that has to move, or a time to wait for.
    var changed: (() -> Void)?

    private let clock: () -> Clock
    private var view = View()
    /// The sheet that `view` belongs to; and while a question is in the middle, the one behind it with its place in the text.
    private var showing: Machine.Sheet?, kept: (view: View, left: CGFloat, right: CGFloat)?, isBack = false
    private(set) var words: (page: Page, layout: Layout)?
    private var herald = Herald()
    /// Replies that the user let go, until the state says so, too; and what came while notifications were off.
    private var gone: Set<String> = [], muted: Set<String> = []
    /// What stands in the machine's stack, and the number of the last one.
    private(set) var arrived: [Arrived] = []
    private var count = 0
    /// What was just answered here. The chat's own files say so a moment later.
    private struct Said {
        var told: Desktop.Told, at: Double, wall: Date, request: String?, opens: Date?
        /// Only for as long as the keys are held for it. The chat as it was, as its words are kept also when it is gone.
        var isBrief = false, chat: Chat? = nil
    }
    private var said: [String: Said] = [:]
    /// Those who wait to hear that their notice can be seen, and which one shows it.
    private var unheard: [UUID: UUID] = [:]
    /// Those that were on the screen once.
    private var toldNotices: Set<UUID> = []
    private var lookAgain: Double?
    private var ideas = Ideas(), pilot = Pilot(), hand = ClockHand()
    /// When the next second of a countdown begins.
    private var tickAt: Double?
    /// The link that the button went down on.
    private var link: String?
    /// Fills in the main page (Feed.swift). Without it the hub is the old sheet with two columns.
    var feed: ((HubState, [String: [PageInput.Act]], Clock, _ gone: Set<String>, _ isNew: (Reply) -> Bool) -> Feed)?
    /// The steps of all chats and agents, for the beads on their lines.
    var acts: [String: [PageInput.Act]] = [:] { didSet { (made, isStale) = (nil, true) } }
    var lost: Set<String> = [] { didSet { (made, isStale) = (nil, true) } }
    /// What runs was read with this state. Else it is what was known of it when somebody looked last.
    var isFull = true { didSet { if isFull != oldValue { (made, isStale) = (nil, true) } } }
    private var rows = Rows(), pageAt: Double?
    /// What the user spread out, as long as the page is open, and what lies in a bundle.
    private var swarm = Swarm()
    /// What the main page is made of, kept as long as nothing in it has changed: the pointer and the keys only set another bar on it. `at`: when it was read
    /// from the state; `gone`: what the user had let go by then; `plain`: without a bar, and `canMove`: whether its rows could change their places.
    private struct Made { var feed: Feed, at: Double, gone: Set<String>, plain: Layout? = nil, canMove = false }
    private var made: Made?
    private func page(_ state: HubState, _ clock: Clock, at now: Double) -> Layout? {
        guard machine.sheet == .hub, let feed else { return nil }
        // A page that the pointer has just left is about to go: what came up there now nobody would see.
        let canMove = !machine.isInside && !machine.isLeaving
        if let m = made, said.isEmpty, m.gone == gone, now - m.at < Design.Time.keeps {
            if let plain = m.plain, m.canMove == canMove, let pageAt, now < pageAt { return plain }
            made!.feed.input.now = clock.now.timeIntervalSince1970
        } else { made = Made(feed: feed(state, acts, clock, lost, isNew), at: now, gone: gone) }
        let was = (rows, swarm), its = swarm.look(made!.feed.input, mayMove: canMove, isFull: isFull)
        rows.look(its, mayMove: canMove, isFull: isFull, spreads: true, picks: swarm.picked) { Lines.said($0, its, isWide: its.isWide) }
        // Only the time went on.
        if made!.plain != nil, (rows, swarm) == was, made!.canMove == canMove { made!.plain!.page!.input.now = its.now; return made!.plain }
        made!.feed.leads(to: rows.spread)
        (made!.plain, made!.canMove) = (Layout(its, rows: rows, made!.feed.stops, bar: nil, at: place), canMove)
        return made!.plain
    }
    /// The state as the sheet shows it.
    private(set) var shows: HubState?

    init(place: Place, material: Material, clock: @escaping () -> Clock) {
        (self.place, self.clock) = (place, clock)
        stage = Stage(place: place, material: material)
    }

    /// A question that stood there before the app began is no news, unless nobody has seen it yet.
    func startsFresh() {
        let unseen = Set(unread.filter { $0.kind != .tells }.map(\.chatId))
        herald.know((state?.chats ?? []).filter { !unseen.contains($0.id) })
    }

    /// The replies that nobody has seen, the newest first; and those of them whose turn it is, the oldest first.
    private var unread: [Reply] { (state?.inbox.replies ?? []).filter { isNew($0) } }
    /// Whether the user has not seen it yet. The core knows, and `gone` is what it hears in a moment.
    func isNew(_ r: Reply) -> Bool { !r.isRead && !gone.contains(r.id) }
    private var waiting: [Reply] { let all = unread; return (state?.inbox.waiting ?? []).compactMap { id in passed.contains(id) ? nil : all.first { $0.id == id } } }
    /// Replies whose line went back into the notch by itself, until the core has heard of it: never a second line. They stay unread.
    private var passed: Set<String> = []
    /// What the user has had before the eyes on the page, when it closes. Without a page (tests, old pictures) that is all of it.
    private var onPage: [Reply] {
        let its = machine.isPage ? words.map { Set($0.layout.spots.map(\.stop.key)) } : nil
        return (waiting + unread.filter { $0.isTold || passed.contains($0.id) }).filter { r in its?.contains("s:" + r.chatId) ?? true && !arrived.contains { $0.replies.contains(r.id) } }
    }
    /// These are told no more, and nobody has seen them for sure.
    private func pass(_ replies: some Collection<String>) { if !replies.isEmpty { passed.formUnion(replies); unseen?(Array(replies)) } }
    private func letGo(_ replies: some Sequence<String>) {
        let new = replies.filter { gone.insert($0).inserted }
        if !new.isEmpty { dismiss?(new) }
    }

    /// When something happens without an event.
    var next: Double? { next(machine.next) }
    private func next(_ its: Double?) -> Double? { isShut ? [its, pilot.next(after: lastLook), hand.next.flatMap { $0 > lastLook ? $0 : nil }].compactMap { $0 }.min() : [its, lookAgain, tickAt, pageAt, presentAt, pilot.next(after: lastLook), hand.next.flatMap { $0 > lastLook ? $0 : nil }].compactMap { $0 }.min() }
    private var lastLook = 0.0

    // MARK: whoever comes back

    /// Nobody is there: since then nobody has touched this Mac, or it was locked or asleep. `openAt`: since when it is not any more.
    private struct Absence: Equatable { var from: Double, wasShut = false, openAt: Double? = nil }
    private var absence: Absence?
    var isAbsent: Bool { absence != nil }
    /// The user is back, and what waits was not shown again yet, as a film or the hub is there. Then: since when it is, by both clocks.
    private var isDue = false
    private(set) var backAt: Double?
    private var backSince: Date?
    /// When to look for them again. Without anything to show nobody looks.
    private(set) var presentAt: Double?
    /// These were shown for the second time, or are never to be. The core hears it a moment later.
    private var hadReturn: Set<String> = []
    private func returns(_ r: Reply) -> Bool { r.returns && isNew(r) && !hadReturn.contains(r.id) }

    /// The user touched the Mac while nobody was there.
    func restore(_ words: [String: String]) { machine.restore(words); isStale = true }
    func touched(at now: Double) { if presentAt != nil { presentAt = now }; refresh(at: now); changed?() }

    /// Looks whether the user went, or came back: at the first touch after that.
    private func look(for now: Double) {
        presentAt = nil
        guard awayAfter > 0 else { (absence, isDue) = (nil, false); return }
        if isShut { absence = Absence(from: absence?.from ?? now, wasShut: true); return }
        let idle = untouched()
        if absence?.wasShut != true {
            guard !arrived.isEmpty || state?.inbox.replies.contains { returns($0) } == true else { absence = nil; return }
            if absence == nil, idle >= awayAfter { absence = Absence(from: now - idle) }
        } else if absence?.openAt == nil { absence?.openAt = now }
        guard let a = absence else { presentAt = now + max(0.05, awayAfter - idle); return }
        let opens = a.openAt.map { $0 + Design.Time.opens } ?? now
        // The same touch looks a little different each time. Whoever unlocks it touches it just before it is open.
        guard now >= opens, idle < awayAfter, now - idle > max(a.from + 0.05, (a.openAt ?? 0) - Design.Time.here) else { presentAt = now < opens ? opens : now + Design.Time.again; return }
        (absence, isDue, presentAt) = (nil, true, now + max(0.05, awayAfter - idle))
    }

    /// What nobody has seen stands there once more: of each chat its newest word, as many as there is room for, and the others in one line with what came
    /// during a film. `skips`: nobody watches this chat, the user looks at it, or its agents still work. Puts what gets a line of its own in front of `told`.
    private func bringBack(_ told: inout [Reply], skips: (Reply) -> Bool, at now: Double) {
        if isDue { (isDue, backAt, backSince) = (false, now, clock().now); machine.back(at: now) }
        // Right after waking up the core may not have read all of it yet.
        guard let since = backSince, let backAt, now <= backAt + Design.Time.late else { return }
        var chats: Set<String> = []
        // The newest come first. A question of the chat is newer than all it told, and stands somewhere else.
        let all = unread, its = all.filter { chats.insert($0.chatId).inserted && returns($0) && $0.at <= since && $0.kind == .tells && !skips($0) }
        guard !its.isEmpty else { return }
        let mine = Set(its.map(\.chatId)), inOne = Set(missed.compactMap(\.reply))
        // The user has their hands on these, or they have words that are nowhere else.
        let stays = arrived.filter { a in machine.base == .whole || a.chat.map { !mine.contains($0) || hasUnsent($0) } ?? true || a.waits }, held = Set(stays.flatMap(\.replies))
        let new = its.filter { !held.contains($0.id) && !inOne.contains($0.id) }, room = max(0, Design.waits - stays.count)
        guard room > 0 || new.isEmpty else { return }
        let own = new.prefix(new.count > room || !missed.isEmpty ? max(0, room - 1) : room), stand = Set(arrived.flatMap(\.replies))
        missed = new.dropFirst(own.count).reversed().map { ($0.name ?? "A chat", $0.line, $0.id) } + missed
        let over = arrived.filter { a in !stays.contains(a) && !own.contains { a.replies.contains($0.id) } }.map(\.key)
        machine.gone(over)
        arrived.removeAll { over.contains($0.key) }
        told = own.filter { !stand.contains($0.id) }.reversed() + told.filter { !mine.contains($0.chatId) }
        // Its newest word stands for the others of the chat.
        let ids = all.filter { mine.contains($0.chatId) }.map(\.id)
        passed.subtract(ids)
        never(ids)
        pass(Set(ids).subtracting(its.map(\.id)).subtracting(held))
    }
    /// Words to this chat are nowhere else: they did not reach it, or were never sent.
    private func hasUnsent(_ chat: String) -> Bool { said[chat]?.told.isLost == true || !(machine.drafts[Field.reply(chat, address: nil).draft] ?? "").allSatisfy(\.isWhitespace) }
    /// The core has to hear this before it hears that their line went.
    private func never(_ ids: some Collection<String>) { if !ids.isEmpty { hadReturn.formUnion(ids); returned?(Array(ids)) } }

    /// Whether Return is really down, and nothing else. The app asks the keyboard; pictures and tests hold it as they say.
    var held: () -> Machine.Held = { .alone }

    /// What a chat is called, also one that is over or only known from what it said.
    private func chatName(_ id: String, _ s: HubState) -> String? {
        if let c = s.chats.first(where: { $0.id == id }) { return Words.name(c) }
        if let e = s.earlier?.first(where: { $0.id == id }) { return e.name }
        return s.inbox.replies.first { $0.chatId == id }?.name
    }

    func send(_ e: Machine.Event, at now: Double) {
        var was = machine
        if machine.holdFrom != nil, e != .release {
            let was = machine.isArmed
            _ = machine.handle(.look(held()), at: now)
            // Nothing else happened, so nothing is set anew.
            if e == .time, machine.holdFrom != nil, machine.isArmed == was, next(machine.due) ?? .infinity > now { changed?(); return }
        }
        // Nothing else happened than that it was time to look for the user, and they are where they were.
        if e == .time, let at = presentAt, at <= now, !isDue {
            look(for: now)
            if !isDue, next.map({ $0 > now }) ?? true { changed?(); return }
            isStale = true
        }
        // A link leads out and changes nothing here.
        if case let .press(key) = e { link = key.flatMap(stage.arrival.url) }
        if case let .click(key?) = e, let url = stage.arrival.url(key) { if machine.sheet == .whole, now >= machine.deadUntil, url == link { visit?(url) }; return }
        machine.sight = Dictionary(uniqueKeysWithValues: Side.allCases.compactMap { s in stage.sight(s).map { (s, $0) } })
        (machine.isAtTop, machine.isAtEnd) = stage.arrival.ends
        (was.sight, was.isAtTop, was.isAtEnd) = (machine.sight, machine.isAtTop, machine.isAtEnd)
        if machine.asked != nil { (machine.hasRead, machine.seesBar) = (stage.asking.moving.hasRead, stage.asking.moving.seesBar) }
        let before = machine.base, row = machine.bar
        // The chat about an idea was opened, or it was not and the idea stays where it is.
        if case let .went(worked) = e, let idea = ideas.opening { ideas.opening = nil; if worked { change(.take(idea), at: now) } }
        // The words are with the user now, and they are on their way to the chat.
        if e == .went(true), let item = machine.asked, said[String(item.dropFirst(2))]?.told.isLost == true { said[String(item.dropFirst(2))] = nil }
        let isLate = next.map { $0 <= now } ?? false
        let effects = machine.handle(e, at: now)
        // Nothing that is to be seen changed: the pointer only moved on, as it does a hundred times a second, or somebody clicked elsewhere. Only the way out
        // to a chat (`went`) counts outside of the machine, too.
        if effects.isEmpty, !isStale, !isLate, e != .went(true), e != .went(false), machine.lifted != nil || ideas.carry == nil, machine.looks(like: was) { if machine != was { changed?() }; return }
        if before == .hub, machine.base != .hub { letGo(onPage.map(\.id)); if ideas.wasTold { ideas.note = nil }; pilot.forget() }
        // One of them was read whole, and the user did not come back to the page.
        if !hadOnPage.isEmpty, !machine.isReading { if machine.base != .hub { letGo(hadOnPage) }; hadOnPage = [] }
        if !machine.isOpen { words = nil }
        for e in effects { note(e, row: row, at: now) }
        if machine.lifted == nil, let c = ideas.carry { (ideas.carry, ideas.moved) = (nil, "i:" + c.key) }
        refresh(at: now)
        var isHandedOn = false
        for e in effects {
            switch e {
            case let .go(address): go?(address)
            case let .copy(words): copy?(words)
            case let .answer(id, a): answer?(id, a)
            case let .reply(chat, words): reply?(chat, words)
            case let .scrollToEnd(side, isTop): stage.scrollToEnd(side, isTop: isTop)
            case let .scroll(side, isUp): stage.scroll(side, isUp: isUp); read(at: now)
            case let .work(key): work(on: key)
            case .showBar: stage.asking.scrollToBar(); read(at: now)
            case .handOn: isHandedOn = true
            case .seen, .later, .change, .shift, .drop, .order, .start, .spread, .read: break
            }
        }
        changed?()
        // Only now nobody catches it any more.
        if isHandedOn { handOn?() }
    }

    /// Wheel and fingers.
    func scroll(_ side: Side, by d: CGFloat, at now: Double) {
        // The text field in use stays where it is.
        if machine.asked != nil, machine.typing != nil { return }
        stage.scroll(side, by: d); if read(at: now) { changed?() }
    }
    /// All of a command was seen, so it can be answered now; or it is a new one.
    @discardableResult private func read(at now: Double) -> Bool {
        guard machine.asked != nil, stage.asking.question?.isDone == false, (machine.hasRead, machine.seesBar) != (stage.asking.moving.hasRead, stage.asking.moving.seesBar) else { return false }
        (machine.hasRead, machine.seesBar) = (stage.asking.moving.hasRead, stage.asking.moving.seesBar)
        refresh(at: now)
        return true
    }

    /// Remembers what the user did, before the page is made anew.
    private func note(_ e: Machine.Effect, row: String?, at now: Double) {
        switch e {
        case let .seen(item):
            if let a = arrived.first(where: { $0.key == item }), let chat = a.chat {
                if said[chat]?.told.isLost == true { said[chat] = nil }
                letGo(a.waits ? unread.filter { $0.chatId == chat && $0.kind != .tells }.map(\.id) : a.replies)
                return
            }
            if let a = arrived.first(where: { $0.key == item }) { letGo(a.replies) }
            // Seen in the hub, so it does not wait any more either.
            machine.gone(arrived.filter { $0.key == item || $0.chat.map { "c:" + $0 } == item }.map(\.key))
            if item.hasPrefix("n:") { notices.removeAll { "n:" + $0.id.uuidString == item } }
            let id = String(item.dropFirst(2))
            if said[id]?.told.isLost == true {
                said[id] = nil
                // What the chat asks by now had to wait for this.
                if state?.chats.first(where: { $0.id == id })?.state == .needsYou { _ = machine.handle(.news([item]), at: now) }
            }
            if item.hasPrefix("c:") { letGo(unread.filter { $0.chatId == id }.map(\.id)) }
        case let .later(item): letGo(unread.filter { "c:" + $0.chatId == item && $0.kind != .tells }.map(\.id))
        case let .answer(id, a):
            guard let ask = asks.first(where: { $0.id == id }) else { return }
            var command = ""
            // For always it is the rule that holds from now on, not this one command.
            if case let .run(c) = ask.can { command = ": " + (a == .always ? (c.rules ?? []).joined(separator: " and ") : c.shown.split(separator: "\n").first.map(String.init) ?? "") }
            let text = switch a {
            case .allow: "Allowed once" + command
            case .always: "Always allowed here" + command
            case let .deny(words): words.isEmpty ? "Denied" + command : "Denied: " + words
            case let .answers(all): all.joined(separator: ", ").replacingOccurrences(of: " (Recommended)", with: "")
            }
            tell(ask.chat, text, row, request: id.uuidString, at: now)
        case let .reply(chat, words): tell(chat, "You said: " + words, row, request: nil, at: now)
        case let .change(c): change(c, at: now)
        case let .order(o, item): ask(o, for: item, at: now)
        case let .spread(id): swarm.take(id); made = nil
        case let .read(chat): read(chat, at: now)
        case let .start(key): if let item = shows?.ideas.items.first(where: { $0.id == key })?.item, !item.isEmpty { ask(.run(item), for: "i:" + key, at: now) }
        case let .shift(item, by): shift(String(item.dropFirst(2)), by: by, at: now)
        case .drop: if let c = ideas.carry, let to = c.to, c.isAway { change(.move(c.key, to), at: now) }
        default: break
        }
    }

    private func tell(_ chat: String, _ text: String, _ row: String?, request: String?, at now: Double) {
        // Words that found nobody are there again when he writes to this chat the next time.
        if let old = said[chat]?.told, old.isLost, let words = old.words { machine.keep(words, in: Field.reply(chat, address: nil).draft) }
        let key = row.flatMap { r in r.hasPrefix("c:\(chat):") ? String(r.dropFirst(chat.count + 3)) : nil } ?? "s"
        said[chat] = Said(told: .init(text: text.replacingOccurrences(of: "\n", with: " "), key: key), at: now, wall: clock().now, request: request, opens: state?.chats.first { $0.id == chat }?.opens.at)
    }

    /// What became of an answer or of words to a chat.
    func sent(_ chat: String, request: UUID?, words: String?, ok: Bool, at now: Double) {
        if ok { machine.sent(request?.uuidString ?? "reply " + chat) }
        else if said[chat] != nil {
            for a in arrived where a.chat == chat { machine.stay(a.key) }
            // The question is gone from the middle already, and has to be there again to say so.
            if request != nil { _ = machine.handle(.news(["c:" + chat]), at: now) }
            said[chat]!.told = .init(text: words == nil ? "Your answer did not reach the chat." : "Your words did not reach the chat.", key: "s", isLost: true, words: words)
        }
        refresh(at: now)
        changed?()
    }

    // MARK: autopilot

    /// Also for the settings page, the only place that can turn it on: `.on` for "auto".
    func ask(_ o: Order, for item: String, at now: Double) {
        guard pilot.ask(o, for: item, at: now, clock().now) else { return }
        order?(o) { [weak self] why, now in
            guard let self else { return }
            self.pilot.told(item, why)
            if why != nil { self.machine.stay() }
            self.refresh(at: now)
            self.changed?()
        }
    }

    /// Whoever looks at strip or sheet holds the clock, but not a sheet that opened by itself: it may stand there all night.
    private func keepClock(at now: Double) {
        let looks = machine.isInside || machine.base == .hub || machine.base == .clock
        guard let o = hand.order(runs: state?.autopilot.countdown != nil, looks: looks, isAway: isAway(), at: now) else { return }
        order?(o) { [weak self] _, now in
            guard let self else { return }
            // Nobody asked for it with a key. If it came too late, the countdown is over, and the state says so.
            self.hand.done()
            self.refresh(at: now)
            self.changed?()
        }
    }

    // MARK: ideas

    private func change(_ c: Change, at now: Double) {
        let wasReady: Bool? = if case let .giveBack(i) = c { ideas.withUser[i] ?? (shows?.ideas.items.first { $0.id == i }?.folder != nil) } else { nil }
        ideas.add(c, revision: state?.ideas.revision, wasReady: wasReady ?? false, at: clock())
        push(at: now)
    }

    /// One change after the other: the next one has to know what the last one made of the list.
    private func push(at now: Double) {
        guard let (n, c, revision) = ideas.next(revision: state?.ideas.revision) else { return }
        guard let c else { written(n, .failure(.notNow("this idea is not in it yet")), at: now); return }
        write?(c, revision) { [weak self] r, now in self?.written(n, r, at: now) }
    }

    private func written(_ n: Int, _ r: Written, at now: Double) {
        if let (words, draft) = ideas.written(n, r) { machine.keep(words, in: draft) }
        push(at: now)
        refresh(at: now)
        changed?()
    }

    /// Opens a chat about it. The idea goes to the user once the Claude app has taken the address.
    private func work(on key: String) {
        guard let idea = shows?.ideas.items.first(where: { $0.id == key }) else { return }
        ideas.opening = key
        go?(Brief.address(idea, home: home))
    }

    /// Up or down by one place among those of its kind.
    private func shift(_ key: String, by: Int, at now: Double) {
        guard let group = shows?.ideas.group(key).map(\.id), let i = group.firstIndex(of: key), group.indices.contains(i + by) else { return }
        ideas.moved = "i:" + key
        change(.move(key, by < 0 ? .before(group[i + by]) : .after(group[i + by])), at: now)
    }

    /// The pointer carries an idea to here. The others make room as soon as it has passed their middle.
    func carry(to p: CGPoint, at now: Double) {
        guard let item = machine.lifted, let blocks = words?.layout.right.blocks, let me = blocks.first(where: { $0.key == item }) else { return }
        let key = String(item.dropFirst(2)), top = place.band + Design.look(stage.material).gap + Design.Sheet.top
        // At an end of a long column it goes on by itself.
        if let sight = stage.sight(.right), let view = scene?.sheet?.view {
            let from = stage.scrolled(.right), edge = Design.Space.view
            if p.y - top < edge, sight.lowerBound > 0 { stage.scroll(.right, by: -edge / 2) } else if p.y - top > view - edge, from < words!.layout.right.reach { stage.scroll(.right, by: edge / 2) }
        }
        let y = p.y - top + stage.scrolled(.right)
        var c = ideas.carry ?? Ideas.Carry(key: key, from: y - me.frame.minY, to: nil)
        let group = (shows?.ideas.group(key) ?? []).compactMap { i in blocks.first { $0.key == "i:" + i.id } }
        guard let i = group.firstIndex(where: { $0.key == item }) else { return }
        var j = i
        for (n, b) in group.enumerated() { if n < i, y < b.frame.midY { j = min(j, n) } else if n > i, y > b.frame.midY { j = max(j, n) } }
        c.y = min(max(y - c.from, group[0].frame.minY), max(group[0].frame.minY, group.last!.frame.maxY - me.frame.height))
        if j != i { c.to = j < i ? .before(String(group[j].key.dropFirst(2))) : .after(String(group[j].key.dropFirst(2))) }
        ideas.carry = c
        refresh(at: now)
        changed?()
    }

    // MARK: notices

    func add(_ n: Desk.Notice, at now: Double) {
        // The same thing twice is one.
        if let old = notices.first(where: { $0.title == n.title && $0.text == n.text }) { unheard[n.id] = old.id } else { notices.append(n); unheard[n.id] = n.id }
        refresh(at: now)
        hear()
        changed?()
    }

    /// A film or a game has the screen, or has it no more.
    /// Something stands there that a film would cover, or waits for one to end.
    var isWaitedFor: Bool { machine.isOpen || machine.isQuiet && (isDue || !missed.isEmpty || state?.chats.contains { $0.state == .needsYou } == true) }
    func hush(_ on: Bool, at now: Double) { if on != machine.isQuiet { send(.quiet(on), at: now) } }

    /// Nobody could see it in time, and somebody else tells the user now.
    func drop(_ id: UUID, at now: Double) {
        guard let shows = unheard.removeValue(forKey: id), shows == id else { return }
        notices.removeAll { $0.id == id }
        refresh(at: now)
        changed?()
    }

    /// Says so for each notice that really stands in the sheet, uncovered, right now.
    func hear() {
        guard !unheard.isEmpty, canShow, let sheet = scene?.sheet, sheet.question == nil else { return }
        if sheet.stack != nil {
            for (id, shows) in unheard where stage.arrival.shows("n:" + shows.uuidString) { unheard[id] = nil; shown?(id) }
            return
        }
        guard let sight = stage.sight(.left) else { return }
        let height = stage.moment.sheet.height - Design.Sheet.top
        for (id, shows) in unheard {
            guard let b = sheet.left.blocks.first(where: { $0.key == "n:" + shows.uuidString }), sight.contains(b.frame.minY + 1), b.frame.maxY - stage.scrolled(.left) <= height else { continue }
            unheard[id] = nil
            shown?(id)
        }
    }

    // MARK: what is to be seen

    private func opened() {
        guard state != nil, let state = shows else { return }
        view = machine.sheet == .hub ? hub(state) : View(order: Words.order(state.chats))
    }
    private func hub(_ state: HubState) -> View {
        var view = View(order: Words.order(state.chats))
        // Today goes where it brings the two ends closer, and stays there while the sheet is open.
        view.todayIsLeft = true
        let page = writer(state).page(view), today = Page(left: page.left.suffix(1), right: [])
        let all = Layout(page, bar: nil, at: place), h = Layout(today, bar: nil, at: place).left.height
        let l = all.left.height - h, r = all.right.height
        view.todayIsLeft = abs(l + h - r) < abs(l - r - h)
        return view
    }
    /// The page that opens behind a question when none is open. Made once: nobody reads it, it is only what the question stands on.
    private var backdrop: Layout?
    private func behindIt(_ s: HubState) -> Layout? {
        if machine.asked == nil || machine.base == .hub { backdrop = nil }
        else if backdrop == nil, let its = feed?(s, acts, clock(), lost, isNew) {
            var rows = Rows(), swarm = swarm
            let p = swarm.look(its.input, mayMove: true)
            rows.look(p, spreads: true, picks: swarm.picked) { Lines.said($0, p, isWide: p.isWide) }
            backdrop = Layout(p, rows: rows, its.stops, bar: nil, at: place)
        } else if backdrop == nil { backdrop = Layout(writer(s).page(hub(s)), bar: nil, at: place, gap: Design.look(stage.material).gap) }
        return backdrop
    }

    private func writer(_ s: HubState) -> Words {
        Words(state: s, yesterday: yesterday, clock: clock(), place: place, desk: Desktop(asks: Dictionary(uniqueKeysWithValues: asks.map { ($0.id.uuidString, $0) }), replies: replies, notices: notices, arrived: arrived, agents: agents, told: said.mapValues(\.told),
                                                                                                withUser: ideas.withUser, kept: ideas.kept, note: ideas.note,
                                                                                                asked: pilot.asked.mapValues { .init(order: $0.order, isLate: lastLook - $0.at >= Pilot.late) }, pilot: pilot.note, limits: limits, allowOnceFirst: allowOnceFirst))
    }

    /// The state as it will be in a moment: a chat that just got its answer works again, and the list has what was said.
    private func ahead(_ s: HubState, at now: Double) -> HubState {
        var s = ideas.show(s, withUser: withUser)
        for (id, x) in said {
            guard let i = s.chats.firstIndex(where: { $0.id == id }) else {
                guard x.told.isLost, var c = x.chat else { said[id] = nil; continue }
                (c.state, c.needs, c.step, c.opens.now) = (.done, nil, nil, false)
                s.chats.append(c)
                continue
            }
            let c = s.chats[i], isAnother = c.needs?.request != nil && c.needs?.request != x.request
            // Words that found nobody stay until the user has seen that, whatever the chat asks next.
            if x.told.isLost { if isAnother, x.told.words == nil, !x.isBrief { said[id] = nil } else { said[id]!.chat = c }; continue }
            let isOwn = machine.asked == "c:" + id || machine.sheet == .whole && arrived.contains { $0.chat == id }, isBehind = c.state == .needsYou || c.state == .done && c.opens.at == x.opens
            // If the files still say the same after this time, they are right.
            if isAnother || !isOwn && now - x.at > (isBehind ? 5 : Design.Time.answeredPermission) { said[id] = nil; continue }
            guard isBehind else { continue }
            (s.chats[i].state, s.chats[i].needs, s.chats[i].step, s.chats[i].since) = (.working, nil, nil, x.wall)
            s.chats[i].opens.now = false
        }
        return s
    }

    /// Whether this chat still waits for the user.
    private func asks(_ item: String, _ s: HubState) -> Bool {
        let id = String(item.dropFirst(2))
        guard let c = s.chats.first(where: { $0.id == id }) else { return false }
        return said[id]?.told.isLost == true || c.state == .needsYou
    }

    /// Puts together what is to be seen now. Called again for every event and every new state.
    func refresh(at now: Double) {
        guard let now_ = state else { return }
        (lastLook, isStale) = (now, false)
        if machine.lost == nil { said = said.filter { !$0.value.isBrief } }
        let before = shows, hadLost = machine.lost?.item
        // Rows do not move under a held Return: what came meanwhile is shown when it is up.
        let holds = machine.holdFrom != nil && machine.sheet == .hub && machine.isPage
        let state = holds ? shows ?? ahead(now_, at: now) : ahead(now_, at: now)
        shows = state
        machine.gone(elsewhere: arrived.filter { a in a.waits && state.chats.first { $0.id == a.chat }?.state != .needsYou }.map(\.key), at: now)
        follow(at: now)
        arrived.removeAll { !machine.stack.contains($0.key) }
        machine.keep { self.asks($0, state) }
        pilot.look(state, at: now)
        let count = state.autopilot.countdown, time_ = clock(), time = time_.now
        let offers = count.map { c in !c.held && hand.isUntouched && canShow && c.seconds.map { $0 - Words.left(c, time) < Design.Time.offers } ?? false } ?? false
        (machine.hasClock, machine.offersClock) = (count != nil, offers)
        if count == nil { machine.endClock(at: now) }
        tickAt = count.flatMap { c in c.held || Words.left(c, time) == 0 ? nil : c.startsAt.map { let s = $0.timeIntervalSince(time); return now + max(0.02, s - (s.rounded(.up) - 1)) + 0.005 } }
        look(for: now)
        news(state, at: now)
        // Words that reached nobody, and those that he did not send yet, wherever the sheet went meanwhile.
        let keeps = Set(arrived.filter { a in a.chat.map(hasUnsent) == true }.map(\.key))
        let over = machine.pass(isHere: canShow && isHere(), keeps: keeps, at: now), its = arrived.filter { over.contains($0.key) }.flatMap(\.replies)
        arrived.removeAll { over.contains($0.key) }
        pass(its)
        turn()
        var sheet: Layout?
        if machine.isOpen {
            (view.open, view.shown, view.own, view.picks, view.drafts, view.typing) = (machine.open, machine.shown, machine.asked.map { [$0] } ?? (machine.showsStack ? machine.stack : nil), machine.picks, machine.drafts, machine.typing)
            view.stack = machine.sheet == .line ? .line : machine.sheet == .whole ? .whole : nil
            view.reply = machine.reply
            (view.isClock, view.isArmed, view.hasKeys, view.isUnread) = (machine.sheet == .clock, machine.isArmed, machine.hasKeys, machine.isUnread)
            (view.toast, view.seesBar) = (machine.toast, machine.seesBar)
            // Chats that come while the sheet is open stand below the others.
            view.order += state.chats.map(\.id).filter { !view.order.contains($0) }
            // The countdown is gone, and its sheet goes in a moment: it stays as it was until then.
            let its = self.page(state, time_, at: now), gap = Design.look(stage.material).gap
            // The main page has words of its own, and nobody reads these beside it.
            let page = its != nil ? Page(left: [], right: []) : view.isClock && count == nil && words != nil ? words!.page : writer(state).page(view)
            let plain = its ?? (words?.page == page && words?.layout.page == nil ? words!.layout : Layout(page, bar: nil, at: place, gap: gap))
            words = (page, plain)
            machine.isPage = its != nil
            if canShow, machine.sheet == .hub { let desk = Desktop(agents: agents); herald.know(state.chats.filter { c in c.state == .needsYou && desk.isElsewhere(c) && (its == nil || rows.chats.contains { $0.id == c.id }) }) }
            let was = machine
            // "Open" stands only in the row that is lit, and is known before: else a click on it would come to nothing.
            let asides = its == nil ? [] : made!.feed.stops.values.filter(\.isAside).sorted { $0.key < $1.key }.map { Spot(stop: $0, side: .left, bar: .zero, item: 0 ... 0) }
            machine.page(plain.spots + asides, asks: machine.asked.map { asks($0, state) } ?? true, at: now)
            // The keys may have left a field, or an answered sheet has no rows any more, or the question made room.
            if machine.typing != was.typing || machine.sheet != was.sheet || machine.lost?.item != hadLost { lose(hadLost, before, at: now); refresh(at: now); return }
            let bar = machine.showsBar ? machine.bar : nil
            sheet = its?.pointed(bar, made!.feed.stops) ?? Layout(page, bar: bar, at: place, gap: gap)
        }
        if sheet?.page == nil {
                (rows, pageAt, made) = (Rows(), nil, nil)
                // A click holds until the page is shut; what covers it for a moment does not shut it.
                if machine.base != .hub, !machine.isReading { swarm = Swarm() }
            }
        let own = machine.asked.map { String($0.dropFirst(2)) }
        let starting = pilot.asked.first { if case .run = $0.value.order { true } else { false } }.flatMap { a in state.ideas.items.first { "i:" + $0.id == a.key }.map(Words.title) }
        let doing = Doing(starting: starting, began: pilot.news.flatMap { $0.didStart ? $0.title : nil }, failed: pilot.news.flatMap { $0.didStart ? nil : $0.title }, offers: offers)
        // Beside the notch a film goes up to the edge, too.
        let strip = machine.isQuiet && !machine.isOpen ? StripWords(words: "") : Words.strip(state, toast: sheet?.page == nil ? machine.toast : nil, own: own, clock: time_, doing: doing, page: sheet?.page?.input, isBelow: { c in self.arrived.contains { $0.chat == c.id } })
        let new = Scene(strip: strip, sheet: sheet, bar: machine.showsBar ? machine.bar : nil, isDead: machine.showsDead, holdFrom: machine.holdFrom, isArmed: machine.isArmed, leadsTo: machine.leadsTo.flatMap { item in chatName(String(item.dropFirst(2)), state) },
                        lift: ideas.carry.map { .init(block: "i:" + $0.key, y: $0.y) }, behind: behindIt(state), carries: ideas.moved)
        ideas.moved = nil
        if machine.sheet == .hub, ideas.note != nil { ideas.wasTold = true }
        if machine.isOpen, machine.asked == nil, pilot.note != nil { pilot.wasTold = true }
        if new != scene { scene = new; stage.show(new, at: now); if read(at: now) { return } }
        if isBack, let k = kept {
            (kept, isBack) = (nil, false)
            stage.scroll(.left, by: k.left - stage.scrolled(.left)); stage.scroll(.right, by: k.right - stage.scrolled(.right))
        }
        if new.sheet?.page != nil { pageAt = stage.panel.next }
        keepClock(at: now)
    }

    /// What the user wrote to is gone. That is said in its place, and their words are kept.
    private func lose(_ had: String?, _ before: HubState?, at now: Double) {
        guard let l = machine.lost, l.item != had else { return }
        let words = l.words.isEmpty ? nil : l.words
        if l.item.hasPrefix("i:") || l.item == "new" {
            if let words { machine.keep(words, in: Field.idea.draft); ideas.note = .init(item: "new", text: "Nothing can be added to that idea now. Your words are here.") }
            return
        }
        let line = arrived.first { $0.key == l.item }
        guard let id = line?.chat ?? (l.item.hasPrefix("c:") ? String(l.item.dropFirst(2)) : nil) else { return }
        let text = line != nil ? words == nil ? "The chat went on or has ended." : "Not sent: the chat went on or has ended." : words == nil ? "Your answer is not needed any more." : "Your words did not reach the chat."
        said[id] = Said(told: .init(text: text, key: line == nil ? "s" : l.item, isLost: true, words: words), at: now, wall: clock().now, request: nil, opens: nil, isBrief: words == nil,
                        chat: (state?.chats ?? []).first { $0.id == id } ?? before?.chats.first { $0.id == id })
    }

    /// What the inbox says of the lines that stand there: read somewhere else, or the same words once more.
    /// Chats that said more while the user has their hands on their line.
    private var busy: Set<String> = []
    /// Whether this word may be a line at all now.
    private func canTell(_ r: Reply) -> Bool {
        canShow && notifies && !machine.isQuiet && !passed.contains(r.id) && !muted.contains(r.id) && state?.chats.first { $0.id == r.chatId }.map(isInFront) != true
    }
    private func line(_ r: Reply, key: String = "") -> Arrived {
        Arrived(key: key, chat: r.chatId, name: state?.chats.first { $0.id == r.chatId }.map(Words.name) ?? r.name ?? "A chat", text: r.text, isCut: r.cut, at: r.at, spans: r.spans, replies: [r.id])
    }
    private func follow(at now: Double) {
        let replies = state?.inbox.replies ?? []
        gone.formIntersection(replies.filter { !$0.isRead }.map(\.id))
        passed.formIntersection(state?.inbox.waiting ?? [])
        hadReturn.formIntersection(replies.filter(\.returns).map(\.id))
        busy = []
        for i in arrived.indices where arrived[i].chat != nil && !arrived[i].waits {
            if comes == .everything, let new = replies.first(where: { $0.chatId == arrived[i].chat && $0.kind == .tells }), isNew(new), !new.isTold, !arrived[i].replies.contains(new.id), canTell(new) {
                if new.text == arrived[i].text { (arrived[i].replies, arrived[i].at) = ([new.id], new.at); continue }
                // Nothing changes under the eyes of whoever reads it, writes to it or lets it go just now: the newer word comes afterwards.
                if machine.holdFrom != nil || machine.sheet == .whole && machine.reply == arrived[i].key || said[new.chatId]?.told.isLost == true { busy.insert(new.chatId); continue }
                arrived[i] = line(new, key: arrived[i].key)
                machine.again(arrived[i].key)
                continue
            }
            let its = replies.filter { arrived[i].replies.contains($0.id) }
            if let again = waiting.first(where: { $0.chatId == arrived[i].chat && $0.text == arrived[i].text }), its.isEmpty { arrived[i].replies = [again.id] }
            // With words that found nobody it stays until the user takes it away.
            else if !Machine.isRead(arrived[i].key), its.allSatisfy(\.isRead), said[arrived[i].chat!]?.told.key != arrived[i].key { machine.gone(elsewhere: [arrived[i].key], at: now) }
        }
    }

    /// Opens the sheet by itself for what needs the user, and puts the rest under the strip.
    private func news(_ state: HubState, at now: Double) {
        lookAgain = nil
        if notifies != didNotify { didNotify = notifies; if !notifies { _ = machine.handle(.silent, at: now) } }
        guard canShow else { return }
        let time = clock().now, isHeard = notifies && !machine.isQuiet
        // Behind a lock it waited, and until he touches the Mac it goes on doing so: then all of it comes in one movement.
        let isHeld = isHeard && absence?.wasShut == true
        let isHub = machine.base == .hub, isClock = machine.base == .clock, desk = Desktop(agents: agents)
        /// It takes the middle; everything else is a line, and in the hub it stands there already.
        func isAsked(_ c: Chat) -> Bool { c.state == .needsYou && !desk.isElsewhere(c) }
        // Only who had a row on the page was seen there (`refresh`); the others come when it is shut.
        // Who needs the user during a film comes after it like anybody who needs them then: none of them is told before.
        let chats = herald.news(state.chats, takes: { !(notifies && machine.isQuiet) && (isAsked($0) || !isHub && !isClock && !isHeld) }) { c in
            c.id == state.autopilot.chatId || Desk.isScratch(c.folder ?? "") || isInFront(c)
        }
        // What a chat told. Whether it is worth a line said the core; here it is only about when.
        let known = Set(arrived.flatMap(\.replies) + missed.compactMap(\.reply))
        // A question is no line. One that was just answered is still in the inbox for a moment.
        var told = waiting.filter { r in !known.contains(r.id) && (r.kind == .tells || !state.chats.contains { $0.id == r.chatId }) }
        func isSilent(_ r: Reply) -> Bool { r.chatId == state.autopilot.chatId || state.chats.first { $0.id == r.chatId }.map { Desk.isScratch($0.folder ?? "") || isInFront($0) } ?? false }
        let silent = told.filter { isSilent($0) }
        letGo(silent.map(\.id))
        // One that ended its turn while agents of it still work comes when they are done. A server or a watcher may never end.
        func isEarly(_ r: Reply) -> Bool { comes == .finished && state.chats.first { $0.id == r.chatId }.map { c in c.state == .working && c.opens.now && (c.agentsAtWork ?? c.running.agents ?? 0) + (c.running.workflows ?? 0) > 0 } ?? false }
        told.removeAll { silent.contains($0) || isEarly($0) }
        if isHeld { told = [] }
        let fresh = isHeld ? [] : notices.map(\.id).filter { !toldNotices.contains($0) }
        if !isClock { toldNotices.formUnion(fresh) }
        let new = Words.order(state.chats).compactMap { id in state.chats.first { $0.id == id && chats.contains(id) } }
        // Whoever sent it does not have to tell it in some other way.
        if !isHeard { for (id, n) in unheard where fresh.contains(n) { unheard[id] = nil; shown?(id) } }
        // What came while nothing was to come stays quiet afterwards, and unread: nobody has seen it. A line that stood there already is none of that.
        if !notifies { missed = []; muted = Set(unread.filter { !$0.isTold }.map(\.id)).subtracting(passed).subtracting(arrived.flatMap(\.replies)) } else if !muted.isEmpty { never(muted); pass(muted); told.removeAll { muted.contains($0.id) }; muted = [] }
        if notifies, machine.isQuiet, !isHub {
            missed += told.map { ($0.name ?? "A chat", $0.line, $0.id) }
            missed += notices.filter { fresh.contains($0.id) }.map { ($0.title, Words.firstSentence(plain($0.text)) ?? "", nil) }
        }
        if !notifies { isDue = false }
        guard isHeard else { return }
        // A newer word of the chat stands for the one before it, which the list does not have any more.
        let listed = Set(state.inbox.replies.map(\.id))
        missed.removeAll { $0.reply.map { gone.contains($0) || comes == .everything && !listed.contains($0) } ?? false }
        if !isHub, !isClock, absence == nil { bringBack(&told, skips: { isSilent($0) || busy.contains($0.chatId) || !$0.isTold && isEarly($0) }, at: now) }
        if !missed.isEmpty, !isHub, !isClock {
            came(Arrived(key: "", name: "Meanwhile", text: "\(missed.count) came.\n\n" + missed.map { "- " + $0.name + ($0.text.isEmpty ? "" : ": " + $0.text) }.joined(separator: "\n"), at: time, replies: missed.compactMap(\.reply)), at: now)
            missed = []
        }
        if !isHub, !isClock {
            // One that nobody can open or answer from here goes by itself, like one that finished; the chat still counts.
            for c in new where !isAsked(c) { came(Arrived(key: c.openURL == nil ? "" : "b:" + c.id, chat: c.id, name: Words.name(c), text: "Answer in Claude", at: c.opens.at ?? time, waits: true), at: now) }
            // Those for whom there is no room come when it is there.
            told.removeAll { busy.contains($0.chatId) }
            for r in told.prefix(max(0, Design.waits - machine.stack.count)) { came(line(r), at: now) }
            for n in notices where fresh.contains(n.id) { came(Arrived(key: "n:" + n.id.uuidString, name: n.title, text: n.text, at: time), at: now) }
        }
        let needs = new.filter { isAsked($0) }.map { "c:" + $0.id }
        if !needs.isEmpty { _ = machine.handle(.news(needs), at: now) }
    }
    private var hadOnPage: [String] = []
    /// Where the pointer is, in the window; and where it was when a reply was opened.
    var pointer: () -> CGPoint = { .zero }
    private var from = CGPoint.zero
    /// The pointer moved, or a key goes down, while a reply that was opened from the page is read: whether it lies on it, with the strip above. The reply is smaller
    /// than the page, so a pointer that rests where it clicked has not left; one that moved from there has.
    func reads(_ p: CGPoint, at now: Double) {
        guard machine.isReading, let f = stage.arrival.frame else { return }
        if (f.minX ... f.maxX).contains(p.x), p.y <= f.maxY { if !machine.isInside { send(.enterSheet, at: now) } }
        else if !machine.isAway, machine.isInside || hypot(p.x - from.x, p.y - from.y) >= Design.Arrive.slack { send(.leave, at: now) }
    }
    /// All that this chat said last, from the page. Whoever opens it has seen it.
    private func read(_ chat: String, at now: Double) {
        guard let shows, let t = Feed.told(shows, isNew: isNew).first(where: { $0.chat == chat }) else { return }
        let key = Machine.read(chat)
        from = pointer()
        hadOnPage = onPage.map(\.id)
        arrived.removeAll { $0.key == key }
        arrived.append(Arrived(key: key, chat: chat, name: t.name, text: t.text, isCut: t.isCut, at: t.at, spans: t.spans))
        _ = machine.handle(.opens(key), at: now)
        letGo(unread.filter { $0.chatId == chat && $0.kind == .tells }.map(\.id))
    }
    private func came(_ a: Arrived, at now: Double) {
        // The same words of the same chat twice are one.
        guard !arrived.contains(where: { $0.chat == a.chat && $0.text == a.text && $0.name == a.name }) else { return }
        var a = a
        if a.key.isEmpty { count += 1; a.key = "a:\(count)" }
        arrived.append(a)
        _ = machine.handle(.arrived([a.key]), at: now)
        arrived.removeAll { !machine.stack.contains($0.key) }
    }

    /// Another sheet has a view of its own. What lies behind a question keeps its own, and is there again as it was.
    private func turn() {
        guard machine.sheet != showing else { return }
        let was = showing
        showing = machine.sheet
        if machine.asked != nil {
            if kept == nil, machine.base != nil, machine.base == was { kept = (view, stage.scrolled(.left), stage.scrolled(.right)) }
        } else if let k = kept {
            if machine.sheet == .hub || machine.sheet == .whole { (view, isBack) = (k.view, true); return }
            kept = nil
        }
        if machine.isOpen { opened() }
    }
    /// All of it in words, also while the main page stands there.
    var content: Page? { words == nil ? nil : shows.map { writer($0).page(view) } }
    /// What lies behind the question in the middle. It goes on there, and only cannot be reached.
    var behind: Page? { machine.asked == nil ? nil : kept.flatMap { k in shows.map { writer($0).page(k.view) } } }

    func change(place: Place? = nil, material: Material? = nil, at now: Double) {
        if let place { self.place = place }
        _ = machine.handle(.look(.other), at: now)
        (words, backdrop, made) = (nil, nil, nil)
        stage.change(place: place, material: material)
        scene = nil
        refresh(at: now)
        changed?()
    }

    /// The field in use: which draft it is, its words, and what stands there while it is empty.
    var field: (key: String, words: String, label: String)? {
        guard let typing = machine.typing, let page = words?.page else { return nil }
        guard let r = page.rows.first(where: { $0.stop.key == typing }), let f = r.stop.field else { return nil }
        return (typing + " " + f.draft, machine.drafts[f.draft] ?? "", r.label)
    }

    /// The row under a point of the window; of two, the smaller one, which lies in the other.
    func row(at p: CGPoint) -> String? {
        guard let sheet = scene?.sheet else { return nil }
        if sheet.stack != nil { return stage.arrival.stop(at: p) }
        if sheet.question != nil { return stage.asking.stop(at: p) }
        let y = p.y - place.band - Design.look(stage.material).gap - Design.Sheet.top
        return sheet.spots.filter { s in s.bar.offsetBy(dx: sheet[s.side].x, dy: -stage.scrolled(s.side)).insetBy(dx: 0, dy: -2).contains(CGPoint(x: p.x, y: y)) }.min { $0.bar.width * $0.bar.height < $1.bar.width * $1.bar.height }?.stop.key
    }

    // MARK: for tests and pictures

    /// Lets time pass as the screen would, in steps of 1/120 s.
    func run(to end: Double) {
        var t = lastRun
        while t < end {
            t = min(end, t + 1 / 120)
            if let next, next <= t { send(.time, at: t) }
            stage.tick(t)
            hear()
        }
        lastRun = t
    }
    private(set) var lastRun = 0.0

    func unfold(_ item: String, at now: Double) {
        setBar(item + ":t")
        send(.key(.press), at: now)
        send(.release, at: now)
        run(to: now + 1)
    }

    func setBar(_ key: String) {
        // As the pointer would.
        send(.move(key), at: lastRun)
        send(.move(key), at: lastRun)
    }
}
