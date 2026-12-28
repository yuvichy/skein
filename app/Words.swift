import Foundation
import HubCore

// From the state to words: what stands in the strip and in the sheet, and what Return does there. No place for
// anything about position or colour; Layout.swift does that.

/// What time it is, and where. Pictures and tests have their own.
struct Clock {
    var now: Date
    var zone: TimeZone = .current
}

/// What Return, or holding it, does on a row.
enum Act: Equatable {
    /// Opens a chat or an idea in place, or folds it again.
    case fold(String)
    /// Shows more lines of a list, for as long as the sheet is open.
    case show(String)
    /// An address that the Claude app opens.
    case open(String)
    /// Spreads this chat out on the main page. A held Return leads to it.
    case spread(String)
    /// Shows all that this chat said last, in the notch.
    case read(String)
    /// Answers the request with this number, for good.
    case answer(UUID, Answer)
    /// What is picked so far, while the request asks for more.
    case pick(UUID, Picks)
    /// Words to a finished chat: through its hook, or with nobody there on the clipboard while the chat opens.
    case reply(String, String), carry(String, to: String)
    /// The user has seen this chat or notice.
    case seen(String)
    /// Shows all of what came.
    case whole
    /// The question of this chat takes the middle, or leaves it unanswered.
    case ask(String), later
    /// Something about an idea is to be different in the list.
    case change(Change)
    /// Opens a new chat about this idea, and keeps it for the user.
    case work(String)
    /// Autopilot is to do something; and to start this idea now.
    case order(Order), start(String)
    case nothing

    var request: UUID? { switch self { case let .answer(id, _), let .pick(id, _): id; default: nil } }
}

/// A form while it is filled in: which of its questions is open, the row that was chosen in each, what is ticked, and which were open once.
struct Picks: Equatable { var at = 0, rows: [Int: Int] = [:], ticked: [Int: Set<Int>] = [:], seen: Set<Int> = [0] }

/// Where words can be written, and what becomes of them.
enum Field: Equatable {
    case no(UUID)
    /// The words answer the question at this place. `with`: what is ticked beside them, `others`: the other answers, nil if one is missing, and then
    /// `next` is where it goes on.
    case own(UUID, at: Int, with: [String], others: [String?], next: Picks)
    /// `address`: no hook of the chat waits for words, so the chat has to be opened with them.
    case reply(String, address: String?)
    /// A new idea, and more words about this one.
    case idea, about(String)

    /// The words are kept under this. A new request never finds the words that were meant for another.
    var draft: String {
        switch self {
        case let .no(id): "no \(id)"
        case let .own(id, at, _, _, _): "own \(id) \(at)"
        case let .reply(chat, _): "reply \(chat)"
        case .idea: "idea"
        case let .about(idea): "about \(idea)"
        }
    }
    func act(_ words: String) -> Act {
        switch self {
        case let .no(id): .answer(id, .deny(words))
        case let .own(id, at, with, others, next): Self.next(id, (with + [words]).filter { !$0.isEmpty }.joined(separator: ", "), at: at, others, next)
        case let .reply(chat, address): address.map { .carry(words, to: $0) } ?? .reply(chat, words)
        case .idea: .change(.add(words))
        case let .about(idea): .change(.say(words, about: idea))
        }
    }
    /// All questions of a request go back together.
    static func next(_ id: UUID, _ said: String, at: Int, _ others: [String?], _ next: Picks) -> Act {
        var all = others
        all[at] = said
        let known = all.compactMap { $0 }
        return known.count == all.count ? .answer(id, .answers(known)) : .pick(id, next)
    }
    /// What is ticked is an answer without them.
    var isEnough: Bool { if case let .own(_, _, with, _, _) = self { !with.isEmpty } else { false } }
    /// It works without words, too: a no needs no reason.
    var isOptional: Bool { if case .no = self { true } else { false } }
}

/// A place where the bar can stand.
struct Stop: Equatable {
    var key: String
    /// The chat, idea or line it belongs to.
    var item: String
    /// What Return does, in words.
    var says: String
    var act: Act
    var hold: Act?
    var field: Field?
    /// The question before and after this one, with what is chosen here.
    var back: Act? = nil, on: Act? = nil
    /// Space ticks it.
    var tick: Act?
    /// The bar comes here first.
    var isLead = false
    /// Only the pointer or writing gets there; the arrows pass by.
    var isAside = false

    /// Cannot be taken back.
    var isGrave: Bool {
        if case let .answer(_, a) = act { return a.isGrave }
        if case .no? = field { return true }
        return false
    }
    /// It answers a request, or leads to the next of its questions.
    var answers: Bool { act.request != nil || field != nil }
    /// The same row, whatever it says about Return right now.
    func isSame(as other: Stop?) -> Bool { var a = self; a.says = other?.says ?? ""; return a == other }
    /// The line with the name of something.
    var isName: Bool { key.hasSuffix(":t") }
}

struct Row: Equatable {
    var label: String
    var note: String?
    /// What it means. `code`: the rule that will stay, before it.
    var text: String? = nil, code: String? = nil
    /// What is written so far; nil if this row is no field.
    var draft: String?
    var isUsed = false, isTicked = false
    var stop: Stop
}

enum Part: Equatable {
    /// The name of a chat or an idea with its state.
    case name(String, note: String?, needs: Bool = false, spins: Bool = false, quiet: Bool = false, Stop?)
    /// What is asked of the user. It leads the picture or stands in line.
    case ask(String, leads: Bool)
    /// Nothing is asked.
    case calm(String)
    case text(String, Ink, most: Int, key: String, apart: Bool = false, listed: Bool = false)
    case command(String, most: Int)
    case rows([Row], stepsBack: Bool)
    /// One field that belongs to nothing above it.
    case write(Row)
    case heading(String)
    case meter(Double)
    case line(String, note: String?, Ink, strong: Bool = false, noteInk: Ink = .second, key: String, Stop?)
    /// The small line under the rows of a sheet that opened by itself.
    case hint(String)
}

/// Things that belong together, and how far they stand from what is above.
struct Item: Equatable {
    var key: String
    var isApart: Bool
    var parts: [Part]
}

struct Page: Equatable {
    var left: [Item]
    var right: [Item]
    /// A sheet that opened by itself: one narrow column.
    var isOwn = false
    /// What came, under the notch; or what is asked, in the middle.
    var stack: Stack? = nil, question: Query? = nil

    var rows: [Row] {
        (left + right).flatMap(\.parts).flatMap { p -> [Row] in switch p { case let .rows(r, _): r; case let .write(r): [r]; default: [] } } + (stack?.items.compactMap(\.field) ?? []) + (question.map { $0.rows.indices.contains($0.at) ? $0.rows[$0.at] : [] } ?? [])
    }
}

struct StripWords: Equatable {
    /// Cut if it is long; the words after it never are.
    var title = ""
    var words: String
    /// The white line in the margin.
    var needs = false
    /// The week's usage, nil if it is not known; or the time of a countdown.
    var figure: String?
    /// What stands behind the time.
    var after = ""
    /// How much of a countdown is left, as a part of the whole.
    var ruler: Double?
    /// Nothing is at work and nothing is asked: it is quieter.
    var isQuiet = false

    /// What is written behind the name.
    var rest: String { title.isEmpty || words.isEmpty || words.hasPrefix(",") ? words : " " + words }
}

/// What the sheet shows beside the state itself.
struct View: Equatable {
    /// The one chat or idea that is unfolded.
    var open: String?
    var shown: Set<String> = []
    /// The chats in the order they had when the sheet opened, so that nothing jumps under the eye.
    var order: [String] = []
    var todayIsLeft = true
    /// The chat whose question stands in the middle, or what came; nil: the whole hub.
    var own: [String]?
    /// Those are what came, one line each or whole.
    var stack: Size?
    enum Size { case line, whole }
    /// Which of them is whole.
    var reply: String?
    /// The sheet of the countdown.
    var isClock = false
    /// Return was held long enough and only has to be let go. The keys are here. Some of the command was not seen yet.
    var isArmed = false, hasKeys = false, isUnread = false
    /// The chosen answer is in sight.
    var seesBar = true
    /// What became of the way to Claude, for a moment.
    var toast: String?
    var picks: [UUID: Picks] = [:]
    var drafts: [String: String] = [:]
    /// The row whose field is in use.
    var typing: String?
}

/// What a chat said at the end of a turn, or what somebody told the user, as it was when it came. The chat may be further by now.
struct Arrived: Equatable {
    var key: String
    /// nil: a notice.
    var chat: String?
    var name: String
    var text: String
    var isCut = false
    var at: Date
    /// Where `text` looks different. A reply comes from the core with them; nil: the signs of Markdown are still in it.
    var spans: [Span]?
    /// The ids of the replies that are seen when this goes.
    var replies: [String] = []
    /// It needs the user, but can only be answered in Claude. It goes by itself when that is over.
    var waits = false
}

/// What the app adds to the core's state: the requests that can be answered, who hears a reply, and what was just said.
struct Desktop: Equatable {
    struct Told: Equatable {
        /// "Allowed once: make", as it stands under the chat's name, and the row it comes from.
        var text: String, key: String
        /// It did not arrive.
        var isLost = false
        /// The words that did not arrive.
        var words: String?
    }
    var asks: [String: Ask] = [:]
    var replies: Set<String> = []
    var notices: [Desk.Notice] = []
    var arrived: [Arrived] = []
    /// The chats of which an agent asks for something, and not the chat itself.
    var agents: Set<String> = []
    /// Whether only the Claude app can answer it: Claude Code throws away what a hook says for these.
    func isElsewhere(_ c: Chat) -> Bool { c.runsIn == .background || agents.contains(c.id) && c.needs?.request == nil }
    var told: [String: Told] = [:]
    /// What did not arrive has the place of the question, unless that is another one by now and the words stand under what came.
    func lost(_ c: Chat) -> Told? { told[c.id].flatMap { $0.isLost && !($0.key.hasPrefix("a:") && c.state == .needsYou) ? $0 : nil } }
    /// The ideas that are with the user, and whether autopilot could have started them before; those whose words are safe but not
    /// in the list yet.
    var withUser: [String: Bool] = [:], kept: Set<String> = []
    /// What became of the last change, under the thing it was about.
    var note: Note?
    struct Note: Equatable { var item: String, text: String }
    /// What was asked of autopilot at which item and is not done yet, and what became of the last of it.
    var asked: [String: Asking] = [:], pilot: Note?
    struct Asking: Equatable { var order: Order, isLate = false }
    var limits = Limits()
    /// What else has "Allow" lit first (`Once`), as the user set it.
    var allowOnceFirst: [String] = []
}

/// What the strip says of autopilot beyond its state.
struct Doing: Equatable {
    /// The title of an idea that the user has just told it to start.
    var starting: String?
    /// The one that it has just started, or has not although the user asked.
    var began: String?, failed: String?
    /// The first seconds of a countdown that nobody has touched.
    var offers = false
}

@MainActor struct Words {
    var state: HubState
    var yesterday: [Finished]?
    var clock: Clock
    var place: Place
    var desk = Desktop()

    static let nothing = "Nothing needs you."

    // MARK: strip (section 7)

    /// `isBelow`: its words stand under the notch already. `own`: the chat whose question
    /// stands in the middle. `page`: the open one, whose agents are counted.
    static func strip(_ s: HubState, toast: String? = nil, own: String? = nil, clock: Clock? = nil, doing: Doing = Doing(), page: PageInput? = nil, isBelow: (Chat) -> Bool = { _ in false }) -> StripWords {
        let clock = clock ?? Clock(now: s.generatedAt), now = clock.now
        // A question is the only thing there until it is answered.
        if own != nil { return StripWords(words: "") }
        let figure = limit(s).map { Self.figure($0.name, $0.used) }
        if let toast { return StripWords(words: toast, figure: figure) }
        if let t = doing.starting { return StripWords(title: t, words: "starting", figure: figure) }
        if let c = s.autopilot.countdown {
            let left = left(c, now), title = title(c, s)
            return StripWords(title: title, words: c.held ? "on hold" : left > 0 ? "starts in" : "starting", figure: minutes(left), after: c.held ? "left" : doing.offers ? "hover to hold" : "",
                              ruler: c.seconds.map { $0 > 0 ? min(1, Double(left) / Double($0)) : 0 } ?? 0)
        }
        if let t = doing.began { return StripWords(title: t, words: "started", figure: figure) }
        if let t = doing.failed { return StripWords(title: t, words: "did not start", figure: figure) }
        // The same count as on the main page.
        return strip(needs: s.chats.filter { $0.state == .needsYou && !isBelow($0) }.map { (name($0), wants($0.needs?.kind)) }, working: s.chats.filter { $0.state == .working }.map { c in (name(c), page?.chats.first { $0.id == c.id }.map { Lines.agents($0) } ?? c.agentsAtWork ?? 0) },
                     done: Feed.done(s, clock), figure: figure, else: s.autopilot.enabled ? "Autopilot on" : nil)
    }
    /// Who needs the user, else who is at work, else what was done.
    static func strip(needs: [(name: String, wants: String)], working: [(name: String, agents: Int)], done: Int, figure: String?, else says: String? = nil) -> StripWords {
        if needs.count == 1 { return StripWords(title: needs[0].name, words: needs[0].wants, needs: true, figure: figure) }
        if needs.count > 1 { return StripWords(words: "\(needs.count) need you", needs: true, figure: figure) }
        let n = working.reduce(0) { $0 + $1.agents }, agents = n == 0 ? "" : ", \(n) agent" + (n == 1 ? "" : "s")
        if working.count == 1 { return StripWords(title: working[0].name, words: agents, figure: figure) }
        if working.count > 1 { return StripWords(words: "\(working.count) chats" + agents, figure: figure) }
        return StripWords(words: says ?? (done > 0 ? "\(done) done today" : ""), figure: figure, isQuiet: true)
    }

    /// Behind its name.
    static func wants(_ kind: Need.Kind?) -> String {
        switch kind {
        case .question: "asks you"
        case .permission: "needs your OK"
        case .plan: "has a plan"
        case .error: "stopped"
        case .other, nil: "needs you"
        }
    }

    static func figure(_ limit: String, _ used: Double) -> String { Phrase.fit(limit, Design.Strip.limit) + " \(Int(used.rounded()))%" }
    /// Of the limit that runs out first, whatever account it is of.
    static func limit(_ s: HubState) -> (name: String, used: Double)? {
        if let f = s.runsOutFirst, let l = s.accounts.first(where: { $0.id == f.account })?.limits?.first(where: { $0.id == f.limit }), let used = l.usedPercent { return (called(l), used) }
        return s.usage.week?.usedPercent.map { ("Week", $0) }
    }
    /// The one line of the main page about what is broken, the worst first. Never a path, a name of a tool or how it came about; that is in the state.
    static func broken(_ s: HubState) -> String? {
        /// The figure before such a unit.
        func figure(_ text: String, _ unit: String) -> Double? {
            let words = text.split(separator: " ")
            return words.firstIndex { $0.hasPrefix(unit) }.flatMap { $0 > 0 ? Double(words[$0 - 1]) : nil }
        }
        let logs = s.problems.count { $0.source == "chats" }
        /// How bad it is, and what the user reads.
        func says(_ p: Problem) -> (Int, String)? {
            switch p.source {
            case "login": (0, "Claude is logged out")
            case "disk": (1, "Disk nearly full" + (figure(p.text, "GiB").map { String(format: ", %.1f GB free", $0 * 1.073741824) } ?? ""))
            case "hooks": (2, "Too many questions wait at once")
            case "chats": (3, logs == 1 ? "A chat's log cannot be read" : "The logs of \(logs) chats cannot be read")
            case "inbox": (4, "What you have read cannot be saved")
            case "config": (5, "The settings have a mistake")
            // Without a cleaner version the own words stand there: nothing is broken.
            case "ideas": p.text.hasPrefix("no cleaner") ? nil : (6, p.text.hasSuffix("missing in the list") ? "Some of your ideas are missing" : "The ideas cannot be read in full")
            case "backup": (7, figure(p.text, "day").map { "The newest backup is \(Int($0)) days old" } ?? "The backup has a problem")
            case "memory": (8, "This Mac is short of memory")
            case "heat": (9, "This Mac is too hot and slows down")
            case "autopilot": s.autopilot.enabled ? (10, "Autopilot has stopped") : nil
            // A limit has its place at the top, macOS itself speaks of the battery, a busy Mac is not broken, and that this app does not answer is no longer so.
            case "usage", "power", "load", "sessions", "queue", "notch": nil
            default: p.source.hasPrefix("ci:") ? (11, "The tests of \(p.source.dropFirst(3).split(separator: "@")[0].split(separator: "/").last ?? "a project") fail") : (12, "Your setup needs a look")
            }
        }
        let found: [(Int, String)] = s.problems.compactMap { says($0) }.sorted { ($0.0, $0.1) < ($1.0, $1.1) }
        var all: [String] = []
        for (_, t) in found where !all.contains(t) { all.append(t) }
        return all.first.map { all.count == 1 ? $0 : "\($0), and \(all.count - 1) more" }
    }
    /// By its own name: an account has the limits it has.
    static func called(_ l: Limit) -> String { l.name == "Weekly" ? "Week" : l.name }

    /// The seconds that autopilot's own clock still has. It never counts on past its end.
    static func left(_ c: HubCore.Autopilot.Countdown, _ now: Date) -> Int {
        max(0, c.held ? c.left ?? 0 : c.startsAt.map { Int($0.timeIntervalSince(now).rounded(.up)) } ?? 0)
    }
    /// "1:48"
    static func minutes(_ s: Int) -> String { "\(s / 60):" + (s % 60 < 10 ? "0" : "") + "\(s % 60)" }
    static func title(_ c: HubCore.Autopilot.Countdown, _ s: HubState) -> String { s.ideas.items.first { $0.id == c.ideaId }.map { title($0) } ?? plain(c.title).joined(separator: " ") }

    static func name(_ c: Chat) -> String {
        c.name ?? c.folder.map { ($0 as NSString).lastPathComponent } ?? "A chat"
    }

    // MARK: sheet (sections 5 and 6)

    /// Who needs the user stands first, the longest wait on top; then what works or has finished, in the order it was
    /// started; then what rests.
    static func order(_ chats: [Chat]) -> [String] {
        let needs = chats.filter { $0.state == .needsYou }.sorted { ($0.since ?? .distantFuture, $0.id) < ($1.since ?? .distantFuture, $1.id) }
        let idle = chats.filter { $0.state == .idle }
        return (needs + chats.filter { $0.state != .needsYou && $0.state != .idle } + idle).map(\.id)
    }

    func page(_ v: View) -> Page {
        if let size = v.stack { return page(came: (v.own ?? []).compactMap { k in desk.arrived.first { $0.key == k } }, size, v) }
        if let own = v.own { return page(own: own, v) }
        if v.isClock, let c = state.autopilot.countdown { return page(c) }
        let today = today(v), top = desk.notices.map(notice) + problems + missing(v, below: !desk.notices.isEmpty || !problems.isEmpty)
        return Page(left: top + chats(state.chats, v, below: !top.isEmpty) + (speaksOfPilot ? [autopilot] : []) + (v.todayIsLeft ? [today] : []),
                    right: [usage] + ideas(v) + (v.todayIsLeft ? [] : [today]))
    }

    private var problems: [Item] {
        // Missing words have a line of their own, with what can be done.
        let all = state.problems.filter { $0.source != "autopilot" || state.autopilot.enabled }.filter { state.ideas.missing.isEmpty || $0.source != "ideas" || !$0.text.hasSuffix("missing in the list") }
        guard !all.isEmpty else { return [] }
        return [Item(key: "problems", isApart: !desk.notices.isEmpty, parts: all.prefix(4).enumerated().map { i, p in
            .name(big(p.source) + ": " + p.text, note: "problem", nil)
        })]
    }

    /// Words of the user that another program took out of the list. They are safe, and the user decides. One after the other.
    private func missing(_ v: View, below: Bool) -> [Item] {
        guard let m = state.ideas.missing.first else { return [] }
        let item = "m:\(m.n)", isOpen = v.open == item, n = state.ideas.missing.count, what = plain(m.title).joined(separator: " ")
        var parts: [Part] = [.name(n == 1 ? "Something you said is missing in the list" : "\(n) things you said are missing in the list", note: "problem", Stop(key: item + ":t", item: item, says: isOpen ? "Return folds it" : "Return shows it", act: .fold(item)))]
        if isOpen {
            parts.append(.text(m.words == nil ? "What you changed at “\(what)” is as it was before." : m.again ? "It was put back once and is gone again, at “\(what)”:" : "Something else took it out, at “\(what)”:", .second, most: 2, key: "p"))
            if let w = m.words { parts.append(.text("“\(w)”", .ink, most: Design.unfoldedLines, key: "w")) }
            parts.append(.rows([Row(label: "Put it back", stop: Stop(key: item + ":r0", item: item, says: "Return", act: .change(.putBack(m.n)))),
                                Row(label: "Let it go", note: m.words == nil ? nil : "the words are gone then", stop: Stop(key: item + ":r1", item: item, says: "Return", act: .change(.letGo(m.n))))], stepsBack: false))
        }
        return [Item(key: item, isApart: below, parts: parts + told(item))]
    }

    /// The quiet line about the last change.
    private func told(_ item: String) -> [Part] {
        [desk.note, desk.pilot].compactMap { $0 }.filter { $0.item == item }.enumerated().map { n, x in .text(x.text, .second, most: 3, key: n == 0 ? "told" : "told\(n)") }
    }

    /// What the user hears when the list did not take a change. None of it is said twice.
    nonisolated static func refused(_ c: Change, _ r: QueueWriter.Refusal) -> String {
        if case .kept = r { return "Your words are safe. They go into the list as soon as it can be written." }
        let why = "\(r)".replacingOccurrences(of: "; nothing was written", with: "")
        return switch c {
        case .move: r == .changed ? "The list changed meanwhile, so it went back to its place." : "It went back to its place: \(why)."
        case .add, .say: "Not in the list yet: \(why). Your words are still in the field."
        case .take: "It is in Claude, but not on hold in the list: \(why)."
        case .giveBack: "It is still with you: \(why)."
        case .putBack, .letGo: "That did not work: \(why)."
        }
    }

    /// What autopilot or claude-status said. It stays until the user takes it away.
    private func notice(_ n: Desk.Notice) -> Item {
        let item = "n:" + n.id.uuidString, isFirst = n == desk.notices.first
        return Item(key: item, isApart: !isFirst, parts: [.name(n.title, note: nil, Stop(key: item + ":t", item: item, says: "Return takes it away", act: .seen(item)))]
            + (n.text.isEmpty ? [] : [.text(n.text, .second, most: 3, key: "p")]))
    }

    // MARK: autopilot

    /// Its reasons are made for its own log. Those that are known are said in plain words here, the others as they are.
    nonisolated static func why(_ s: String) -> String {
        let known = [("had its share", "it had its share of the week"), ("ran today", "another copy of it ran today, so it waits for tomorrow"), ("sessions changed nothing", "two starts of it changed nothing"),
                     ("needs a repo", "its folder is no project that Claude knows"), ("has no repository", "it is not open any more, or its folder is no project that Claude knows"),
                     ("git activity", "somebody worked in its folder a moment ago"), ("still there", "a chat that worked on it is still open"), ("is there", "a chat is open in its folder"), ("cannot tell where", "it is not clear who works in its folder"),
                     ("usage limit", "the usage is at its limit"), ("sessions in 24 h", "it has started as many as one day allows"), ("no connection", "there is no connection to Claude"), ("not logged in", "Claude is not logged in"),
                     ("at work:", "autopilot is at work on something else"), ("weekly usage", "nobody knows how much of the week is used"), ("no such open item", "the list has it in other words by now"), ("session list", "nobody knows which chats are open")]
        if let k = known.first(where: { s.contains($0.0) }) { return k.1 }
        return s.count > 160 ? s.prefix(160) + "…" : s
    }

    nonisolated static func refused(_ o: Order, _ why: String) -> String {
        let why = Self.why(why)
        return switch o {
        case .on: "It did not turn on: \(why)."
        case .run: "It did not start: \(why)."
        default: "That did not work: \(why)."
        }
    }

    /// While something is on its way.
    private func doing(_ a: Desktop.Asking) -> String {
        let what = switch a.order { case .on: "turning on"; case .off: "turning off"; case .pause: "pausing"; case .resume: "going on"; case .stop: "stopping"; case .run: "starting"; case .hold, .go: "" }
        return what + (a.isLate ? ", it takes longer than usual" : "")
    }

    /// A row that asks autopilot for something. Until that is done it says so, and Return does nothing there.
    private func order(_ key: String, _ item: String, _ label: String, note: String?, says: String, _ act: Act, as order: (Order) -> Bool) -> Row {
        if let a = desk.asked[item], order(a.order) { return Row(label: label, note: doing(a), stop: Stop(key: item + ":" + key, item: item, says: "", act: .nothing)) }
        // One thing after the other.
        let isBusy = desk.asked[item] != nil
        return Row(label: label, note: note, stop: Stop(key: item + ":" + key, item: item, says: isBusy ? "" : says, act: isBusy ? .nothing : act))
    }
    private func isRun(_ o: Order) -> Bool { if case .run = o { true } else { false } }

    private func start(_ i: Idea, isLong: Bool) -> Row {
        var note = "alone" + (desk.limits.share.map { $0 > 0 ? ", up to \($0)% of the week" : "" } ?? "")
        if isLong, let used = state.usage.week?.usedPercent {
            let end = (state.usage.pace ?? state.usage.recentPace)?.usedUpAt
            note += ". \(Int(used.rounded()))% is used" + (end.map { ", out \(on($0))" } ?? "")
        }
        return order("r1", "i:" + i.id, "Start now", note: note, says: "Return starts it", .start(i.id), as: isRun)
    }

    /// The user can step in. The time stands in the strip above.
    private func page(_ c: HubCore.Autopilot.Countdown) -> Page {
        var parts: [Part] = [.ask("Work on it together, or let it start alone?", leads: true)], rows: [Row] = []
        let idea = state.ideas.items.first { $0.id == c.ideaId }
        if let i = idea {
            let words = i.text ?? i.words.map(\.text).joined(separator: " ")
            let text = plain(words).filter { !$0.isEmpty }.joined(separator: " ")
            parts.append(.text(text.isEmpty ? Self.title(i) : text, .second, most: 3, key: "p"))
            rows = [Row(label: "Work on it with me", note: "in a new Claude chat, with this text", stop: Stop(key: "i:\(i.id):r0", item: "i:" + i.id, says: "Return", act: .work(i.id), isLead: true)), start(i, isLong: true)]
        } else { parts.append(.text(plain(c.title).joined(separator: " "), .second, most: 3, key: "p")) }
        rows.append(order("r2", "auto", "Not now", note: "autopilot asks again at \(time(clock.now + Double(Order.hours) * 3600))", says: "Return", .order(.pause)) { $0 == .pause })
        parts += [.rows(rows, stepsBack: false)] + (idea.map { told("i:" + $0.id) } ?? []) + told("auto")
        parts.append(.hint("The clock stands while this is open and goes on when you leave."))
        return Page(left: [Item(key: "clock", isApart: false, parts: parts)], right: [], isOwn: true)
    }

    // MARK: the middle, and what came

    /// The one question in the middle, with everything that answers it.
    private func page(own: [String], _ v: View) -> Page {
        let c = state.chats.first { own.contains("c:" + $0.id) }
        return Page(left: [], right: [], isOwn: true, question: c.map { asked($0, v) } ?? Query(id: own[0], isDone: true, isHere: desk.told[String(own[0].dropFirst(2))] != nil))
    }

    private func asked(_ c: Chat, _ v: View) -> Query {
        let item = "c:" + c.id
        var q = Query(id: item, name: Self.name(c))
        /// `to`: what a held Enter does there.
        func row(_ key: String, _ label: String, to does: String, _ act: Act, _ text: String? = nil, isLead: Bool = false) -> Row { Row(label: label, text: text, stop: Stop(key: item + ":" + key, item: item, says: "Hold Enter to " + does, act: act, isLead: isLead)) }
        let isLost = desk.lost(c) != nil
        guard isLost || c.state == .needsYou, let need = c.needs ?? (isLost ? Need(kind: .other, text: "") : nil) else { (q.isDone, q.isHere) = (true, desk.told[c.id] != nil); return q }
        // Nothing else is said beside the notch meanwhile.
        q.hint = v.toast ?? (v.isUnread ? "Down for the rest" : !v.seesBar && v.hasKeys ? "Enter shows the chosen answer" : nil)
        (q.isArmed, q.hasKeys) = (v.isArmed, v.hasKeys)
        q.meta = c.since.map { d in let a = Self.age(clock.now.timeIntervalSince(d)); return "asked " + (a == "now" ? "just now" : a) } ?? ""
        if let told = desk.lost(c) {
            // The answer went out and nobody was there any more.
            q.id += " lost"
            q.lines = [.init(text: "It was answered in Claude first, or the chat has ended.")]
            q.heads = [.init(text: told.text)]
            q.rows = [[c.openURL.map { a in row("r0", "Open Claude", to: "open Claude", told.words.map { .carry($0, to: a) } ?? .open(a), told.words == nil ? nil : "With your words on the clipboard", isLead: true) },
                       row("r1", "Got it", to: "dismiss", .seen(item), isLead: c.openURL == nil)].compactMap { $0 }]
            return q
        }
        q.id = need.request ?? item
        var rows: [Row] = [], more = ""
        let ask = need.request.flatMap { desk.asks[$0] }, what = question(c, need, v)
        switch need.kind {
        case .permission:
            (q.place, q.isPath) = ((need.folder ?? c.folder).map { Signs.visible(short($0)) } ?? "", true)
            let reason = need.input?["description"].map(Signs.clean) ?? "", command = need.command.map(Signs.visible)
            if command != nil || !reason.isEmpty { q.lines.append(.init(text: reason.isEmpty ? what : big(reason))) }
            if need.leavesSandbox == true { q.lines.append(.init(text: "It asks to run outside the sandbox.", ink: .ink)) }
            q.heads = [Query.Head(text: command ?? what, isCode: command != nil)]
            if let ask, case let .run(command) = ask.can {
                let isOnce = ask.once.holds(desk.allowOnceFirst)
                // Mostly it has the bar first, so what it covers is read before: all of it, or it is not offered.
                if let names = command.rules?.map({ "Bash(\($0))" }).joined(separator: " and "), Type.width(names, .pageCode) < Design.Plates.rule {
                    var always = row("r1", "Always allow", to: "always allow", .answer(ask.id, .always), "in this project", isLead: !isOnce)
                    always.code = names
                    rows.append(always)
                }
                rows.append(row("r0", "Allow", to: "allow", .answer(ask.id, .allow), "This once", isLead: isOnce || rows.isEmpty))
                var no = field(.no(ask.id), "Deny", item, v, sends: "")
                (no.stop.act, no.stop.key, no.stop.says, no.text) = (.answer(ask.id, .deny("")), item + ":r2", "Hold Enter to deny", "With or without a reason")
                no.isUsed = v.typing == no.stop.key
                rows.append(no)
            }
            more = need.command == nil ? "Read it there, allow or deny" : "Allow or deny it there"
        case .question where !need.questions.isEmpty:
            guard let ask, case let .choose(all) = ask.can, all.count == need.questions.count else {
                q.heads = [.init(text: need.questions[0].text)]
                more = need.questions.count > 1 ? "\(need.questions.count) questions" : need.questions[0].options.count > 1 ? "\(need.questions[0].options.count) answers to choose from" : ""
                break
            }
            choose(all, ask.id, item, v, &q)
            rows = q.rows[q.at]
        default:
            q.heads = [.init(text: what)]
            let text = need.kind == .plan || need.kind == .error ? need.text : c.lastMessage?.preview
            if let text = text.map({ plain($0).filter { !$0.isEmpty }.joined(separator: " ") }), !text.isEmpty, !text.contains(what), text != what { q.lines.append(.init(text: text, most: 8)) }
            // It asked in its message and ended its turn.
            if need.kind != .plan, need.kind != .error, desk.replies.contains(c.id), var reply = reply(c, v) { (reply.stop.isLead, reply.stop.says) = (true, "Hold Enter to send it"); rows = [reply] }
        }
        let later = row("r9", "Later", to: "put it off", .later, rows.isEmpty && c.openURL == nil ? place(c) : nil, isLead: rows.isEmpty && c.openURL == nil), link = c.openURL.map { row("r8", "Open Claude", to: "open Claude", .open($0), more.isEmpty ? nil : more, isLead: rows.isEmpty) }
        // What cannot be answered here says where it can. Else these two are only for the pointer.
        if rows.isEmpty { q.rows = [[link, later].compactMap { $0 }]; return q }
        if q.rows.isEmpty { q.rows = [rows] }
        func aside(_ s: Stop) -> Stop { var s = s; s.isAside = true; return s }
        (q.later, q.link) = (aside(later.stop), link.map { aside($0.stop) })
        return q
    }

    /// The questions of a form with their answers. One is open; held and let go it goes on to the next that was not seen yet, and after the last one all
    /// answers go back together.
    private func choose(_ all: [Ask.Choice], _ id: UUID, _ item: String, _ v: View, _ q: inout Query) {
        let picks = v.picks[id] ?? Picks(), n = min(picks.at, all.count - 1)
        func own(_ k: Int) -> String { (v.drafts["own \(id) \(k)"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        func first(_ k: Int) -> Int { all[k].options.firstIndex(where: \.isRecommended) ?? 0 }
        func ticked(_ k: Int, _ name: (Ask.Choice.Option) -> String = { $0.label }) -> [String] { (picks.ticked[k] ?? []).sorted().compactMap { all[k].options.indices.contains($0) ? name(all[k].options[$0]) : nil } }
        /// What this question is answered with, if this row is chosen; nil: nothing yet. `name`: as it goes back, or as it is shown.
        func said(_ k: Int, _ row: Int, _ name: (Ask.Choice.Option) -> String = { $0.label }) -> String? {
            let words = own(k)
            if all[k].isSeveral { let t = ticked(k, name) + (words.isEmpty ? [] : [words]); return t.isEmpty ? nil : t.joined(separator: ", ") }
            return row < all[k].options.count ? name(all[k].options[row]) : words.isEmpty ? nil : words
        }
        let known = all.indices.map { k in picks.seen.contains(k) ? said(k, picks.rows[k] ?? first(k)) : nil }
        let open = (1 ..< max(2, all.count)).map { (n + $0) % all.count }.first { $0 != n && known[$0] == nil }
        func go(to k: Int, from row: Int) -> Picks { var p = picks; (p.at, p.rows[n]) = (k, row); p.seen.insert(k); return p }
        q.at = n
        if all.count > 1 { q.place = "\(n + 1) of \(all.count)" }
        for (k, c) in all.enumerated() {
            let isSeen = picks.seen.contains(k)
            q.heads.append(.init(text: c.text, said: isSeen ? said(k, picks.rows[k] ?? first(k), { $0.shown }) : nil, isSeen: isSeen, isSeveral: c.isSeveral,
                                 stop: k == n ? nil : Stop(key: "\(item):h\(k)", item: item, says: "", act: .pick(id, go(to: k, from: picks.rows[n] ?? first(n))), isAside: true)))
            let others = known.enumerated().map { $0.offset == k ? nil : $0.element }
            var rows: [Row] = []
            for i in 0 ... c.options.count {
                let key = "\(item):q\(k):" + (i < c.options.count ? "r\(i)" : "f")
                let act = i == c.options.count ? .nothing : said(k, i).map { Field.next(id, $0, at: k, others, go(to: open ?? k, from: i)) } ?? .nothing
                var tick: Act?
                if c.isSeveral, i < c.options.count { var p = picks; p.ticked[k] = (p.ticked[k] ?? []).symmetricDifference([i]); p.rows[k] = i; tick = .pick(id, p) }
                var stop = Stop(key: key, item: item, says: (tick == nil ? "" : "Space ticks it") + (act == .nothing ? "" : tick == nil ? "Hold Enter to answer" : ", hold Enter to answer"), act: act, back: k > 0 ? .pick(id, go(to: k - 1, from: i)) : nil, on: k < all.count - 1 ? .pick(id, go(to: k + 1, from: i)) : nil, tick: tick, isLead: i == (picks.rows[k] ?? first(k)))
                if i < c.options.count {
                    let o = c.options[i]
                    rows.append(Row(label: o.shown, note: o.isRecommended ? "Recommended" : nil, text: o.text, isTicked: picks.ticked[k]?.contains(i) == true, stop: stop))
                } else {
                    stop.says = (c.isSeveral ? said(k, 0) == nil : own(k).isEmpty) ? "Say it or type it" : "Hold Enter to answer"
                    stop.field = .own(id, at: k, with: c.isSeveral ? ticked(k) : [], others: others, next: go(to: open ?? k, from: i))
                    rows.append(Row(label: "Say something else", draft: v.drafts[stop.field!.draft] ?? "", isUsed: v.typing == key, isTicked: c.isSeveral && !own(k).isEmpty, stop: stop))
                }
            }
            q.rows.append(rows)
        }
        guard all[n].isSeveral, !v.isArmed, v.toast == nil, v.hasKeys else { return }
        // For the pointer: a click on an answer only ticks it.
        if let act = said(n, 0).map({ Field.next(id, $0, at: n, known.enumerated().map { $0.offset == n ? nil : $0.element }, go(to: open ?? n, from: picks.rows[n] ?? first(n))) }) { q.send = Stop(key: item + ":send", item: item, says: "", act: act, isAside: true) }
    }

    /// "9h ago". A bare time would mean: at work for so long.
    static func age(_ s: Double) -> String { s < 60 ? "now" : (s < 3600 ? "\(Int(s / 60))m" : s < 86400 ? "\(Int(s / 3600))h" : "\(Int(s / 86400))d") + " ago" }

    /// What came, under the notch: whose it is and its first sentence, and one of them whole. It leads nowhere by itself, and only the one gesture takes it away.
    private func page(came all: [Arrived], _ size: View.Size, _ v: View) -> Page {
        let open = size == .whole ? v.reply : nil
        let items = all.enumerated().map { i, a -> Stack.Item in
            var out = Stack.Item(key: a.key, name: a.name, text: a.text, spans: a.spans, ends: a.chat == nil || a.waits ? "" : "finished", isCut: a.isCut, needs: a.waits, time: Self.age(clock.now.timeIntervalSince(a.at)))
            func way(_ act: Act) -> Stop { Stop(key: a.key + ":o", item: a.key, says: "Opens the chat in Claude", act: act, isAside: true) }
            guard let c = state.chats.first(where: { $0.id == a.chat }) else { out.link = state.earlier?.first { $0.id == a.chat }?.openURL.map { way(.open($0)) }; return out }
            out.link = c.openURL.map { way(.open($0)) }
            if a.waits {
                guard let need = c.needs else { return out }
                out.text = "Answer in Claude. " + question(c, need, v)
                if let command = need.command.map(Signs.visible) {
                    // Whatever the command holds, it stays inside its block.
                    out.text += "\n\n```\n" + command.split(separator: "\n", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces).hasPrefix("```") ? "\u{2060}" + $0 : $0 }.joined(separator: "\n") + "\n```"
                }
                if c.openURL == nil { out.text += "\n\n" + place(c) }
                return out
            }
            guard a.key == open else { return out }
            // Words go to the chat as it is now, so only under its last end, and only while it still stands there. Those that found nobody stay where they were written.
            let told = desk.told[c.id].flatMap { $0.isLost && $0.key.hasPrefix("a:") && $0.key != a.key ? nil : $0 }
            if told?.key != a.key, all[(i + 1)...].contains(where: { $0.chat == a.chat }) { return out }
            if let told {
                out.told = told.text
                if told.isLost, let words = told.words, let address = c.openURL { out.link = way(.carry(words, to: address)) }
            } else if c.opens.at == a.at || c.lastMessage?.at == a.at, c.state != .working { out.field = reply(c, v, in: a.key) }
            return out
        }
        return Page(left: [], right: [], isOwn: true, stack: Stack(items: items, open: open, isArmed: v.isArmed))
    }

    static func firstSentence(_ lines: [String]) -> String? {
        guard var line = lines.first(where: { !$0.isEmpty }) else { return nil }
        for sign in ["- ", "* ", "+ "] where line.hasPrefix(sign) { line.removeFirst(2) }
        var out: String?
        line.enumerateSubstrings(in: line.startIndex..., options: .bySentences) { s, _, _, stop in (out, stop) = (s?.trimmingCharacters(in: .whitespaces), true) }
        return out ?? line
    }

    /// What the user can do with a chat that has finished.
    private func answers(_ c: Chat, _ v: View) -> [Row] {
        let item = "c:" + c.id, link = c.openURL.map(Act.open)
        var out = [Row(label: "Got it", stop: Stop(key: item + ":r0", item: item, says: hold("Return closes it", link), act: .seen(item), hold: link, isLead: true))]
        if let reply = reply(c, v) { out.append(reply) }
        return out
    }

    /// Words for a chat that ended its turn. Its hook wakes it up with them, but Claude Code tells the chat that they are "NOT USER INPUT"
    /// and answer no question, so a yes from here is refused (tried, app/live.py). If the chat asked something, the words go on the
    /// clipboard and the chat opens: pasted there they are the user's own.
    private func reply(_ c: Chat, _ v: View, in item: String? = nil) -> Row? {
        let hears = desk.replies.contains(c.id), way = !hears || c.endsAsking ? c.openURL : nil
        guard hears || way != nil else { return nil }
        let sends = way != nil ? "Return copies it and opens the chat" : c.endsAsking ? "Return sends it, it may not count as a yes" : "Return sends it"
        let short = way != nil ? "Enter copies it and opens Claude" : c.endsAsking ? "Enter sends it, maybe not as a yes" : "Enter sends it"
        var row = field(.reply(c.id, address: way), "Say something back", item ?? "c:" + c.id, v, sends: item == nil ? sends : short)
        row.stop.isAside = item != nil
        return row
    }

    private func hold(_ says: String, _ link: Act?) -> String { link == nil ? says : says + ", hold opens the chat" }

    private func field(_ f: Field, _ label: String, _ item: String, _ v: View, sends: String, back: Act? = nil) -> Row {
        let key = item + ":f", isUsed = v.typing == key
        return Row(label: label, draft: v.drafts[f.draft] ?? "", isUsed: isUsed, stop: Stop(key: key, item: item, says: isUsed ? sends : "Return, then say or type it", act: .nothing, field: f, back: back))
    }

    /// The answer went out and nobody was there any more.
    private func lost(_ c: Chat, leads: Bool) -> [Part] {
        let item = "c:" + c.id, told = desk.told[c.id]
        var rows: [Row] = []
        if let a = c.openURL {
            let words = told?.words
            rows.append(Row(label: "Open the chat", note: words == nil ? nil : "with your words on the clipboard", stop: Stop(key: item + ":r0", item: item, says: "Hold Return", act: words.map { .carry($0, to: a) } ?? .open(a), isLead: true)))
        }
        rows.append(Row(label: "Got it", stop: Stop(key: item + ":r1", item: item, says: "Return closes it", act: .seen(item), isLead: rows.isEmpty)))
        return [.ask(told?.text ?? "", leads: leads), .text("It was answered in Claude first, or the chat has ended.", .second, most: 1, key: "p"), .rows(rows, stepsBack: !leads)]
    }

    // MARK: chats

    private func chats(_ chats: [Chat], _ v: View, below: Bool) -> [Item] {
        let known = Dictionary(chats.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let all = v.order.compactMap { known[$0] } + chats.filter { !v.order.contains($0.id) }
        let lead = all.filter { $0.state == .needsYou }.min { ($0.since ?? .distantFuture) < ($1.since ?? .distantFuture) }
        var out: [Item] = [], wasShort = false
        if lead == nil {
            out.append(Item(key: "calm", isApart: below, parts: [.calm(Self.nothing)] + (all.isEmpty ? [.text("No chat is open.", .second, most: 1, key: "calm:t")] : [])))
        }
        for (i, c) in all.enumerated() {
            let isShort = c.state != .needsYou && v.open != "c:" + c.id && (c.state == .idle || all.count > Design.chats && i >= Design.chatsInFull)
            out.append(Item(key: "c:" + c.id, isApart: !(out.isEmpty && !below) && !(isShort && wasShort), parts: parts(c, v, leads: c.id == lead?.id, isShort: isShort)))
            wasShort = isShort
        }
        return out
    }

    private func parts(_ c: Chat, _ v: View, leads: Bool, isShort: Bool) -> [Part] {
        let item = "c:" + c.id, isOpen = v.open == item
        let link = c.openURL.map(Act.open)
        let last = c.lastMessage
        if desk.lost(c) != nil { return [.name(Self.name(c), note: stateWords(c), nil)] + lost(c, leads: leads) }
        if let need = c.needs, c.state == .needsYou { return self.need(c, need, v, leads: leads) }

        // Autopilot's own chat has a number for a name.
        let pilot = state.autopilot, isPilots = c.id == pilot.chatId
        let told = desk.told[c.id], step = told?.text ?? (c.state == .working ? c.step?.text : nil)
        let lines = c.state == .done ? 2 : 1
        let whole = last.map { plain($0.text) } ?? []
        let shown = isShort ? 0 : lines, width = place.left.width
        let hidesMore = last.map { shown == 0 || whole.filter { !$0.isEmpty }.count > shown || Type.set($0.preview, .text, width: width, most: shown, cut: .word).more > 0 || $0.preview.hasSuffix("…") } ?? false
        let hasMore = hidesMore || c.state == .done && (link != nil || desk.replies.contains(c.id))
        let act: (Act, String)? = isOpen ? (.fold(item), hold("Return folds it", link))
            : hasMore || isPilots ? (.fold(item), hold(hidesMore ? "Return shows all of it" : "Return opens it", link))
            : link.map { ($0, "Return opens the chat") }
        let stop = act.map { Stop(key: item + ":t", item: item, says: $0.1, act: $0.0, hold: link) }
        let name = isPilots ? pilot.worksOn.map { plain($0).joined(separator: " ") } : nil, words = !isPilots ? stateWords(c) : pilot.enabled ? "autopilot, " + stateWords(c) : "started by you, runs alone"
        var out: [Part] = [.name(name ?? Self.name(c), note: words, spins: c.state == .working, stop)] + self.told(item)
        if isShort { return out }
        if let step { out.append(.text(big(step), .ink, most: 1, key: told?.key ?? "s")) }
        if isOpen {
            out += paragraphs(whole, step == nil ? .ink : .second)
            if last?.cut == true { out.append(.text("The rest stands in the chat.", .second, most: 1, key: "rest", apart: true)) }
            if isPilots { out.append(.rows(steer(c, link), stepsBack: false)) }
            else if c.state == .done || c.state == .idle { out.append(.rows(answers(c, v), stepsBack: false)) }
            else if let link { out.append(.rows([Row(label: "Open in Claude", stop: Stop(key: item + ":r0", item: item, says: "Return opens the chat", act: link, hold: link))], stepsBack: false)) }
        } else if told == nil, let last, last.preview != step { out.append(.text(last.preview, .second, most: lines, key: "p")) }
        return out
    }

    /// What can be done with autopilot's own chat. A pause lets it finish what it does; only Stop ends that, and what it did stays.
    private func steer(_ c: Chat, _ link: Act?) -> [Row] {
        let item = "c:" + c.id, isOn = state.autopilot.enabled, isPaused = state.autopilot.pausedUntil != nil
        var out: [Row] = []
        if isOn {
            out.append(isPaused ? order("r0", item, "Resume", note: "after this it goes on with the next idea", says: "Return", .order(.resume)) { $0 == .resume || $0 == .pause }
                : order("r0", item, "Pause", note: "it finishes this, then starts nothing for \(Self.count(Order.hours, "hour"))", says: "Return", .order(.pause)) { $0 == .resume || $0 == .pause })
        }
        out.append(order("r1", item, "Stop", note: isOn ? "and turn autopilot off, what it did stays" : "what it did stays", says: "Return stops it", .order(isOn ? .off : .stop)) { $0 == .off || $0 == .stop })
        if let link { out.append(Row(label: "Open in Claude", stop: Stop(key: item + ":r2", item: item, says: "Return opens the chat", act: link, hold: link))) }
        return out
    }

    // MARK: a chat that needs the user

    /// What it asks, in a few words.
    private func question(_ c: Chat, _ need: Need, _ v: View) -> String {
        switch need.kind {
        case .permission:
            // Often the state knows only which tool it is. Then nothing says "this" about what cannot be seen.
            let what = ["Bash": ("Run this command?", "run a command"), "Edit": ("Edit this file?", "edit a file"), "Write": ("Write this file?", "write a file"), "NotebookEdit": ("Edit this notebook?", "edit a notebook"),
                        "WebFetch": ("Read this address?", "read a web page"), "Skill": ("Use this skill?", "use a skill")]
            let tool = need.tool.map { (what[$0], Signs.visible(Self.toolName($0))) }
            return tool.map { t in need.command == nil ? "It wants to \(t.0?.1 ?? "use \(t.1)")." : t.0?.0 ?? "Allow \(t.1)?" } ?? "It asks for your permission."
        case .question where !need.questions.isEmpty:
            guard let ask = need.request.flatMap({ desk.asks[$0] }), case let .choose(all) = ask.can, all.count == need.questions.count else { return need.questions[0].text }
            return all[min(v.picks[ask.id]?.at ?? 0, all.count - 1)].text
        case .plan: return "Go ahead with this plan?"
        case .error: return "It stopped with an error."
        case .question, .other: return need.text.map(big) ?? "It waits for your answer."
        }
    }

    /// Among the other chats: what it asks, and the way to the answer, which stands in the middle.
    private func need(_ c: Chat, _ need: Need, _ v: View, leads: Bool) -> [Part] {
        let item = "c:" + c.id, link = c.openURL.map(Act.open)
        var out: [Part] = [.name(Self.name(c), note: stateWords(c) + (questionOf(c, v).map { ", " + $0 } ?? ""), needs: true, nil), .ask(question(c, need, v), leads: leads)]
        if let command = need.command.map(Signs.visible) { out.append(.command(command, most: Design.commandLines)) }
        else if let last = c.lastMessage { out.append(.text(last.preview, .second, most: 1, key: "p")) }
        // In a chat without a window, and for one of its agents, nothing from here counts; and some things cannot be answered here.
        let canAnswer = need.request.flatMap { desk.asks[$0] }.map { $0.can != .nothing } ?? desk.replies.contains(c.id)
        let isElsewhere = desk.isElsewhere(c) || !canAnswer, act = isElsewhere ? link : .ask(item)
        guard let act else { return out + [.text(place(c), .third, most: 1, key: "where")] }
        return out + [.rows([Row(label: isElsewhere ? "Answer in Claude" : "Answer", stop: Stop(key: item + ":r0", item: item, says: isElsewhere ? "Return opens the chat" : hold("Return shows it", link), act: act, hold: link, isLead: leads))], stepsBack: !leads)]
    }
    private func place(_ c: Chat) -> String { c.runsIn == .terminal ? "It is open outside the Claude app." : c.runsIn == .background ? "It runs in the background and has no window." : "It waits in the Claude app." }

    /// "question 1 of 2"
    private func questionOf(_ c: Chat, _ v: View) -> String? {
        guard c.state == .needsYou, let ask = c.needs?.request.flatMap({ desk.asks[$0] }), case let .choose(all) = ask.can, all.count > 1 else { return nil }
        return "question \(min(v.picks[ask.id]?.at ?? 0, all.count - 1) + 1) of \(all.count)"
    }

    /// mcp__garden__plant_tree: "plant tree from garden"
    private static func toolName(_ t: String) -> String {
        let p = t.components(separatedBy: "__").map { $0.replacingOccurrences(of: "_", with: " ") }
        return p.count >= 3 && p[0] == "mcp" ? "\(p.dropFirst(2).joined(separator: " ")) from \(p[1])" : t
    }

    /// Paragraphs with a little room between them, lines of a list without.
    private func paragraphs(_ lines: [String], _ ink: Ink, most: Int = Design.unfoldedLines) -> [Part] {
        var out: [Part] = [], isApart = false
        for l in lines {
            if l.isEmpty { isApart = !out.isEmpty; continue }
            // A list needs no signs: its lines stand in a little.
            let isListed = l.hasPrefix("- ") || l.hasPrefix("* ") || l.hasPrefix("+ ")
            out.append(.text(isListed ? String(l.dropFirst(2)) : l, ink, most: most, key: out.isEmpty ? "p" : "p\(out.count)", apart: isApart, listed: isListed))
            isApart = false
        }
        return out
    }

    func stateWords(_ c: Chat) -> String {
        let long = c.since.map { Self.long(clock.now.timeIntervalSince($0)) }
        switch c.state {
        case .needsYou:
            switch c.needs?.kind {
            case .permission: return "needs you, permission"
            case .error: return "needs you, stopped \(ago(c.since))"
            default: return "needs you" + (long.map { ", waiting \($0)" } ?? "")
            }
        case .working:
            let r = c.running
            let all = [(c.agentsAtWork ?? r.agents, "agent"), (r.workflows, "workflow"), (r.shells, "shell"), (r.monitors, "monitor")]
            return (["working" + (long.map { " \($0)" } ?? "")] + all.compactMap { n, what in n.flatMap { $0 > 0 ? Self.count($0, what) : nil } }).joined(separator: ", ")
        case .done: return "finished \(ago(c.since))" + (c.turn.seconds.map { ", after \($0 < 60 ? Self.count($0, "second") : Self.long(Double($0)))" } ?? "")
        case .idle: return c.since == nil ? "idle" : "idle since \(day(c.since!))"
        case .unknown: return "perhaps still at work"
        }
    }

    /// While it is off nothing speaks of it, but for what the user has just asked of it.
    private var speaksOfPilot: Bool { state.autopilot.enabled || desk.asked["auto"] != nil || desk.pilot?.item == "auto" }

    private var autopilot: Item {
        let a = state.autopilot, asks = desk.asked["auto"], isPaused = a.enabled && a.pausedUntil != nil
        let stops = ["waiting-reset": "it waits until there is usage again", "offline": "it waits for a connection to Claude", "logged-out": "it cannot start, Claude is not logged in", "capped": "it has started enough for one day",
                     "backoff": "a start failed, it tries again later", "error": "it cannot start anything now", "unknown": "it cannot start anything now"]
        let isGoing = asks?.order == .resume
        var note = "it takes the next ready idea"
        if let asks, !isGoing { note = doing(asks) }
        else if !a.enabled { note = "it starts nothing by itself" }
        else if let what = a.worksOn { note = "it works on " + plain(what).joined(separator: " ") }
        else if let until = a.pausedUntil { note = "it asks again at " + at(until) }
        else if a.countdown == nil, let why = stops[a.status ?? ""] { note = why }
        else if let share = desk.limits.share, share > 0 { note = "up to \(share)% of the week for each idea" }
        // Only this line turns it on, and only by the user's Return.
        let next = state.ideas.items.first { $0.state == .next }.map(Self.title)
        var then = ""
        if let next, let time = desk.limits.countdown { then = ", \(next) starts " + (time > 0 ? "in " + Self.minutes(time) : "at once") }
        let says = asks != nil ? "" : !a.enabled ? "Return turns it on" + then : a.worksOn == nil ? "Return turns it off" : "Return turns it off and stops what it does"
        var parts: [Part] = [.heading("Autopilot"), .line(a.enabled ? "It is on" : "It is off", note: note, .ink, strong: true, key: "auto",
                                                          Stop(key: "auto", item: "auto", says: says, act: asks != nil ? .nothing : .order(a.enabled ? .off : .on)))]
        if isPaused { parts.append(.line("Go on now", note: isGoing ? doing(asks!) : nil, .second, noteInk: .third, key: "auto:go", Stop(key: "auto:go", item: "auto", says: asks != nil ? "" : "Return lets it go on", act: asks != nil ? .nothing : .order(.resume)))) }
        return Item(key: "auto", isApart: false, parts: parts + told("auto"))
    }

    private var usage: Item {
        var out: [Part] = []
        if let week = state.usage.week, let used = week.usedPercent {
            let gone = Int(used.rounded()), reset = "the reset on \(weekday(week.resetsAt, short: true)) \(time(week.resetsAt))"
            var heading = "\(gone)% of the week is used", text = "\(gone)% of this week’s usage is gone. "
            // Over the whole week so far; early in the week only the last hours tell.
            let isRecent = state.usage.pace == nil
            if used >= 100 { (heading, text) = ("The week’s usage is gone", "It comes back with \(reset).") }
            else if let pace = state.usage.pace ?? state.usage.recentPace {
                let at = isRecent ? "At the pace of the last hours" : "At this pace"
                if let end = pace.usedUpAt {
                    heading = "Usage runs out \(on(end))"
                    text += "\(at) it ends \(before(week.resetsAt, end)) before \(reset)."
                } else { (heading, text) = ("Usage lasts for the week", text + "\(at) it lasts until \(reset).") }
            } else { text += "It starts again with \(reset)." }
            if let five = state.usage.fiveHours, let n = five.usedPercent { text += " The five hours stand at \(Int(n.rounded()))% until \(time(five.resetsAt))." }
            out = [.heading(heading), .meter(min(1, max(0, used / 100))), .text(text, .second, most: 4, key: "u:t")]
        } else { out = [.heading("Usage is not known"), .text("No number since the last reset.", .second, most: 2, key: "u:t")] }
        return Item(key: "usage", isApart: false, parts: out)
    }

    private func ideas(_ v: View) -> [Item] {
        let all = state.ideas.items, first = all.first { $0.state == .next || $0.state == .ready }?.id
        var out: [Item] = [], wasShort = true, full = 0
        let most = Design.ideasInFull + Design.ideasShort, isLong = all.count > most + 1 && !v.shown.contains("m:ideas")
        for (n, i) in (isLong ? Array(all.prefix(most)) : all).enumerated() {
            let isReady = i.state == .next || i.state == .ready, isOpen = v.open == "i:" + i.id
            let isShort = !isOpen && (!isReady || full >= Design.ideasInFull)
            if isReady { full += 1 }
            out.append(Item(key: "i:" + i.id, isApart: n > 0 && !(isShort && wasShort), parts: parts(i, isOpen: isOpen, isShort: isShort, isFirst: i.id == first, v)))
            wasShort = isShort
        }
        // What was said about something that is not on the sheet stands on top.
        let isElsewhere = desk.note.map { n in n.item.hasPrefix("i:") && !out.contains { $0.key == n.item } } ?? false
        let head: [Part] = [.heading("Ideas")] + (isElsewhere ? told(desk.note!.item) : []) + (all.isEmpty ? [.text("No idea in the list.", .second, most: 1, key: "ideas:t")] : [])
        out.insert(Item(key: "ideas", isApart: false, parts: head), at: 0)
        if isLong { out.append(Item(key: "m:ideas", isApart: !wasShort, parts: [fold("More ideas", "m:ideas", all.count - most)])) }
        out.append(Item(key: "new", isApart: true, parts: [.write(field(.idea, "Say a new idea", "new", v, sends: "Return adds it"))] + told("new")))
        return out
    }

    private func parts(_ i: Idea, isOpen: Bool, isShort: Bool, isFirst: Bool, _ v: View) -> [Part] {
        let item = "i:" + i.id, isReady = i.state == .next || i.state == .ready, isWithUser = desk.withUser[i.id] != nil
        let days = Set(i.words.compactMap { $0.at?.prefix(10) }).count
        let said = days > 1 ? ", said on \(days) days" : i.words.count == 1 ? ", said once" : ""
        let a = state.autopilot, because = a.enabled ? i.because.map(Self.why) : nil
        let note = if desk.kept.contains(i.id) { "kept, not in the list yet" } else if isWithUser { "with you in Claude" } else if let asks = desk.asked[item] { doing(asks) }
        else if a.ideaId == i.id { "autopilot works on it" } else if let c = a.countdown, c.ideaId == i.id { "next, starts \(Self.minutes(Self.left(c, clock.now))) after you leave" } else { switch i.state {
        case .next where a.enabled && a.pausedUntil != nil: "next, not before \(at(a.pausedUntil!))"
        case .next, .ready: isFirst && because == nil ? (state.autopilot.enabled ? "next" : "ready") + said : "ready" + (because.map { ", but \($0)" } ?? "")
        case .rough: "rough"
        case .needsYou: "waits for you"
        case .held: i.because.map(dated) ?? "on hold"
        } }
        // Until there is a cleaner version, the words as they were said are the text.
        let words = i.words.map(\.text), text = i.text.map { plain($0) } ?? words.joined(separator: "\n").components(separatedBy: "\n")
        var out: [Part] = [.name(Self.title(i), note: note, quiet: !isReady && !isOpen, Stop(key: item + ":t", item: item, says: isOpen ? "Return folds it" : "Return opens it", act: .fold(item)))] + told(item)
        // Why the start that the user asked for did not happen. After a day nobody asks any more.
        if a.enabled, let n = a.notStarted, n.ideaId == i.id, desk.asked[item] == nil, desk.pilot?.item != item, clock.now.timeIntervalSince(n.at) < 86400 { out.append(.text("It did not start: \(Self.why(n.why)).", .second, most: 3, key: "not")) }
        if isOpen {
            out += text.allSatisfy(\.isEmpty) ? [.text("Only a title so far. Say what you mean by it.", .second, most: 2, key: "p")] : paragraphs(text, .ink)
            if i.text != nil { for (n, w) in words.enumerated().suffix(3) { out.append(.text("“\(w)”", .third, most: Design.unfoldedLines, key: "w\(n)", apart: n == max(0, words.count - 3))) } }
            out.append(.rows(rows(i, isWithUser: isWithUser, v), stepsBack: false))
        } else if !isShort, i.text != nil { out.append(.text(text.filter { !$0.isEmpty }.joined(separator: " "), .second, most: isFirst ? 3 : 1, key: "p")) }
        return out
    }

    /// What can be done with an idea. One that is not clear yet wants words first.
    private func rows(_ i: Idea, isWithUser: Bool, _ v: View) -> [Row] {
        let item = "i:" + i.id
        let back = Row(label: "Give it back", note: state.autopilot.enabled && desk.withUser[i.id] ?? (i.folder != nil) ? "autopilot may start it again" : "it waits in the list again", stop: Stop(key: item + ":r2", item: item, says: "Return", act: .change(.giveBack(i.id))))
        if isWithUser { return [back] }
        let work = Row(label: "Work on it with me", note: "in a new Claude chat, with this text", stop: Stop(key: item + ":r0", item: item, says: "Return", act: .work(i.id)))
        let more = field(.about(i.id), "Say more about it", item, v, sends: "Return adds it")
        // What it works on now is neither taken away from it nor started again.
        if state.autopilot.ideaId == i.id { return [more] }
        switch i.state {
        case .next, .ready: return state.autopilot.enabled ? [work, start(i, isLong: false), more] : [work, more]
        case .rough: return [more, work]
        case .needsYou: return [work, more]
        case .held: return [work] + (i.because == "on hold" ? [back] : []) + [more]
        }
    }

    /// Without a cleaner version the list has only the beginning of the user's words as a title, so they themselves stand there.
    nonisolated static func title(_ i: Idea) -> String {
        let title = plain(i.title).joined(separator: " ")
        guard i.text == nil, let said = i.words.first?.text.split(separator: "\n").first.map({ plain(String($0)).joined(separator: " ") }) else { return title }
        // In the title the list keeps nothing that would be a tag or a folder for autopilot.
        func bare(_ s: String) -> String { s.lowercased().filter { !"#@… ".contains($0) } }
        return !bare(title).isEmpty && bare(said).hasPrefix(bare(title)) ? said.prefix(1).uppercased() + said.dropFirst() : title
    }

    /// A line that stands for more of its kind.
    private func fold(_ label: String, _ key: String, _ n: Int) -> Part {
        .line(label, note: "\(n) more", .second, noteInk: .third, key: key, Stop(key: key, item: key, says: "Return unfolds it", act: .show(key)))
    }

    private func today(_ v: View) -> Item {
        var out: [Part] = [.heading("Today")]
        func lines(_ all: [Finished], _ key: String, _ note: String? = nil) -> [Part] {
            all.enumerated().map { n, f in
                let stop = f.openURL.map { Stop(key: "d:\(key)\(n)", item: "d:\(key)\(n)", says: "Return opens that chat", act: .open($0)) }
                return .line(big(f.text.map { plain($0).joined(separator: " ") } ?? f.title), note: note, .second, key: "d:\(key)\(n)", stop)
            }
        }
        let done = lines(state.today.chats, "c") + lines(state.today.ticked, "t")
        let most = Design.todayInFull
        let isLong = done.count > most + 1 && !v.shown.contains("d:more")
        out += isLong ? Array(done.prefix(most)) + [fold("Earlier today", "d:more", done.count - most)] : done
        out += !state.autopilot.enabled ? lines(state.today.autopilot, "a") : state.today.autopilot.isEmpty ? [.line("Nothing by autopilot yet", note: nil, .third, key: "d:none", nil)] : lines(state.today.autopilot, "a", "by autopilot")
        if let yesterday, !yesterday.isEmpty {
            if v.shown.contains("d:yesterday") {
                out.append(.text("Yesterday", .third, most: 1, key: "d:yesterday", apart: true))
                out += lines(yesterday, "y")
            } else { out.append(fold("Yesterday", "d:yesterday", yesterday.count)) }
        }
        return Item(key: "today", isApart: false, parts: out)
    }

    // MARK: small words

    private func big(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }

    private func short(_ path: String) -> String {
        let home = NSHomeDirectory()
        return path == home || path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    static func count(_ n: Int, _ what: String) -> String { "\(n) \(what)\(n == 1 ? "" : "s")" }

    /// "2 min", "9 hours", "3 days"
    static func long(_ seconds: Double) -> String {
        let min = Int(max(0, seconds) / 60)
        if min < 1 { return "under 1 min" }
        if min < 60 { return "\(min) min" }
        return min < 48 * 60 ? count(min / 60, "hour") : count(min / 1440, "day")
    }

    private func ago(_ d: Date?) -> String {
        guard let d else { return "some time ago" }
        let s = clock.now.timeIntervalSince(d)
        return s < 60 ? "just now" : Self.long(s) + " ago"
    }

    /// "three days", "five hours": how long before the reset the week's usage ends. Days as in a calendar, so that they fit the
    /// weekdays beside them.
    private func before(_ reset: Date, _ end: Date) -> String {
        let days = daysFromNow(reset) - daysFromNow(end), hours = max(1, Int((reset.timeIntervalSince(end) / 3600).rounded()))
        let isDays = hours >= 36, n = isDays ? days : hours
        let names = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]
        return (n <= 12 ? names[max(n, 1) - 1] : "\(n)") + (isDays ? " day" : " hour") + (n == 1 ? "" : "s")
    }

    private func format(_ f: String, _ d: Date) -> String {
        let x = DateFormatter()
        (x.locale, x.timeZone, x.dateFormat) = (Locale(identifier: "en_US_POSIX"), clock.zone, f)
        return x.string(from: d)
    }
    private func weekday(_ d: Date, short: Bool = false) -> String { format(short ? "EEE" : "EEEE", d) }
    private func time(_ d: Date) -> String { format(format("mm", d) == "00" ? "h a" : "h:mm a", d) }
    private func daysFromNow(_ d: Date) -> Int {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = clock.zone
        return c.dateComponents([.day], from: c.startOfDay(for: clock.now), to: c.startOfDay(for: d)).day ?? 0
    }
    /// "today", "tomorrow", "on Sunday"
    private func on(_ d: Date) -> String {
        let n = daysFromNow(d)
        return n <= 0 ? "today" : n == 1 ? "tomorrow" : n < 7 ? "on \(weekday(d))" : "on \(format("MMM d", d))"
    }
    /// "9 AM", "yesterday", "Tuesday", "Dec 3"
    private func day(_ d: Date) -> String {
        let n = -daysFromNow(d)
        return n <= 0 ? time(d) : n == 1 ? "yesterday" : n < 7 ? weekday(d) : format("MMM d", d)
    }
    private func at(_ d: Date) -> String { daysFromNow(d) == 0 ? time(d) : "\(weekday(d, short: true)) \(time(d))" }

    /// "waits for 2026-12-28" as "waits for Dec 28"
    private func dated(_ s: String) -> String {
        guard let r = s.range(of: #"\d{4}-\d\d-\d\d"#, options: .regularExpression) else { return s }
        let x = DateFormatter()
        (x.locale, x.timeZone, x.dateFormat) = (Locale(identifier: "en_US_POSIX"), clock.zone, "yyyy-MM-dd")
        return x.date(from: String(s[r])).map { s.replacingCharacters(in: r, with: format("MMM d", $0)) } ?? s
    }
}
