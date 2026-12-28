import Foundation

// The page of running work, as places: which row belongs to whom, what stands in it, and the course of every line at any moment.
// Pure: the same input at the same time gives the same page. Points from the panel's upper left corner.
//
// One clock: the last half hour is one time for all lines, so the same place is the same moment; the newest minute has the most
// room. What is older is folded to the left, where every chat keeps its earlier rounds end to end.

/// A grey of the page: white for names, and one cooler ink at different strengths for everything else.
struct Tone: Equatable {
    var isWhite = false, strength: Double
    static let one = Tone(isWhite: true, strength: 0.95), two = Tone(strength: 0.8), three = Tone(strength: 0.7)
    /// The name of who works: what is over beside it is told from it at a glance.
    static let works = Tone(isWhite: true, strength: 0.9)
    /// Beside the camera, as the words there.
    static let strip = Tone(strength: 0.74)
}

/// Words with a place of their own. Those of one `group` change together.
struct Word: Equatable {
    var key: String, group: String
    var text: String, face = Face.page, tone = Tone.two
    /// The left edge, or the right one if they end there.
    var x: Double, y: Double
    var isRight = false
    /// It stands at the right of these words, and not before they leave it room.
    var after: String?
    @MainActor var width: Double { Type.width(text, face) }
}

/// A line as it is at one moment.
struct Strand: Equatable {
    /// `pause`: between two rounds, and all that is older than the fold.
    enum Kind { case past, pause, chat, agent, command, thread, purple }
    var id: String, kind: Kind
    var way: Way
    /// How bright it is at rest, from which point of its way on.
    var levels: [Level]
    struct Level: Equatable { var from: Double, light: Double }
    var streams: [Stream] = []
    var dot: Dot?
    /// `isOpen`: a circle through which one sees. Filled is only the end of a chat's own line. `high`: so far apart are the first and the last of many threads that end in one.
    struct Dot: Equatable { var at: CGPoint, radius: Double, light = 1.0, isOpen = false, high = 0.0 }
    /// Only what is below this line's edge is drawn, so that nothing adds up where it leaves.
    var under: Double?
}

struct Picture: Equatable {
    var strands: [Strand] = []
    var rings: [Ring] = []
    var results: [Result] = []
    /// Something comes or goes right now, so its course is no straight line in time.
    var isBusy = false
    /// By the row they belong to: a chat, an agent, or all threads of a run.
    var beads: [String: [Beads]] = [:]
    struct Ring: Equatable { var id: String, at: CGPoint }
    /// `low`, `high`: from where to where its piece of the line goes.
    struct Result: Equatable { var id: String, chat: String, key: String?, name: String, x: Double, y: Double, low: Double, high: Double, isOld: Bool, isCommit = false }
}

/// Which row belongs to whom. Kept for as long as the page is open: no row ever moves, an agent keeps its own, and one that starts takes
/// the row of one that is back.
struct Rows: Equatable {
    struct Place: Equatable {
        var id: String, y: Double, lines: Int
        var rows: [Row] = []
        /// Without a row: they run close under the chat's line.
        var loose: [String] = []
        /// How far the lowest ink lies below the last words; and how high all of it is.
        var foot = 0.0
        var high: Double { L.row * Double(lines + rows.count) + foot }
        /// Where its row with this number stands, below the words of its first ones.
        func at(_ n: Int) -> Double { y + L.row * Double(lines + n) }
    }
    /// `more`: a row below the name of a run, for a phase or for what one of its agents does. `step`: for what the chat itself did last, by how many it did after that.
    enum Row: Equatable { case kid(String), more(String), rest, step(Int) }
    /// The chat that is spread out: a row for each agent, for phases and steps. All others have one row. nil: all are dealt alike.
    private(set) var spread: String?
    /// Whether the threads of a bundle end as one. Two looks, this one is in use.
    var joins = true
    private var wasSpread: String?, wasOpened: String?, now = 0.0
    private(set) var chats: [Place] = []
    /// The row that says how many chats have no line here.
    private(set) var fold: Double?
    private(set) var isPlanned = false
    /// Once what runs had been read since the page opened.
    private var isKnown = false
    /// When a kid or an agent was first seen while the page was open, and when it was first seen to be back.
    private(set) var came: [String: Double] = [:], went: [String: Double] = [:]
    /// The figure that came first keeps the place beside the minutes.
    enum Figure { case clock, failed }
    private(set) var seats: [String: Figure] = [:]
    /// The rows of a phase of a run, and its threads around them. Without a name: those of all agents.
    struct Block: Equatable {
        typealias L = Design.Lines
        /// `at`: its first row, counted from that of the run's name; `rows`: 0 if the run has only that one.
        var phase: String?, at: Int, rows: Int
        /// The threads of the first phase leave from the chat's line. Those of a later one leave from its first thread, which comes down from there and is the highest.
        var hasStem = false
        /// The agents that have a thread, from the lowest to the highest: each later one is above those that began before it, so that none crosses another.
        private(set) var threads: [String] = []
        /// Where they were when one came or left, and when that was: from there they close up.
        private(set) var old: [String: Double] = [:], moved = -Double.infinity

        /// So many fit beside `n` rows, and beside the row of the name with those of the first phase: these begin one row under the chat's line, as an agent does.
        static func most(_ n: Int, isFirst: Bool = false) -> Int { Int((L.row * Double(isFirst ? n - 1 : n) + (isFirst ? L.threads.low : -L.threads.clear)) / L.threads.apart) + 1 }
        var most: Int { isStill ? L.bundle.most : Self.most(hasStem ? rows : rows + 1, isFirst: !hasStem) }
        /// Threads on which nothing happens: they lie in the one row, closer where there are many of them.
        var isStill = false
        private var apart: Double { isStill ? Self.apart(threads.count) : L.threads.apart }
        static func apart(_ n: Int) -> Double { Double(n - 1) * L.threads.apart < L.row ? L.threads.apart : L.bundle.dense }
        /// Below the row of the name: the middle of its threads.
        var middle: Double {
            let last = at + max(1, rows) - 1, isOwn = hasStem || at == 0 || threads.count <= Self.most(rows)
            return max(L.row * Double((isOwn ? at : 0) + last) / 2, hasStem ? 0 : apart * Double(threads.count - 1) / 2)
        }
        /// These stay where they are whatever its threads do.
        var words: Double { L.row * Double(2 * at + max(1, rows) - 1) / 2 }
        /// Where a thread lies in the end, and on its way there.
        func y(_ id: String) -> Double { middle + apart * (Double(threads.count - 1) / 2 - Double(threads.firstIndex(of: id) ?? 0)) }
        func y(_ id: String, _ far: Double) -> Double { Pace.mix(old[id] ?? y(id), y(id), far) }

        /// Those at work, first the ones that have a thread already: what is back goes away, and the others close up when it is gone. The stem always, or the others would leave from nothing.
        mutating func take(_ k: PageInput.Kid, _ now: Double) {
            let all = k.agents.filter { (phase == nil || k.phase($0) == phase) && $0.time.from <= now }.sorted { ($0.time.from, $0.id) < ($1.time.from, $1.id) }
            let stem = hasStem ? all.first : nil
            var its = all.filter { $0.id != stem?.id && $0.time.to == nil }.sorted { a, b in
                let x = threads.contains(a.id), y = threads.contains(b.id)
                return x == y ? (a.time.from, a.id) < (b.time.from, b.id) : x
            }
            let hasStem = stem.map { !its.isEmpty || $0.time.to == nil } ?? false
            its = Array(its.prefix(most - (hasStem ? 1 : 0)))
            let chosen = Set(its.map(\.id)), new = all.filter { chosen.contains($0.id) }.map(\.id) + (hasStem ? [stem!.id] : [])
            guard new != threads else { return }
            let far = Pace.ease((now - moved) / L.threads.closes)
            old = threads.isEmpty ? [:] : Dictionary(uniqueKeysWithValues: threads.map { ($0, y($0, far)) })
            moved = threads.isEmpty ? -.infinity : now + (threads.contains { !new.contains($0) } ? L.out : 0)
            threads = new
        }
    }
    private(set) var blocks: [String: [Block]] = [:]

    typealias L = Design.Lines

    /// `said`: how many lines the words of a finished chat want.
    /// `mayMove`: nobody points at the page, so a chat that began or ended goes to its place, and who began at work gets a row. Else no row moves.
    /// `isFull`: what runs was read, and is not only what was known when somebody looked last. The first time all rows are dealt from nothing, also under a
    /// pointer: so the page is the same at every opening, however late that comes.
    mutating func look(_ p: PageInput, mayMove: Bool = false, isFull: Bool = true, spreads: Bool = false, picks: String? = nil, said: (PageInput.Chat) -> Int) {
        if isFull, !isKnown { (isKnown, isPlanned, chats, spread) = (true, false, [], nil) }
        if spreads { choose(p, picks, mayMove: mayMove) }
        let old = Set(came.keys)
        for c in p.chats {
            for k in c.kids {
                note(c.id + "." + k.id, k.time, p.now)
                for a in k.agents { note(c.id + "." + k.id + "." + a.id, a.time, p.now) }
            }
        }
        // A click on a bundle deals anew, too, or its lines had only the one row.
        let opened = p.chats.first { $0.kids.contains { $0.still == .one } }?.id
        // Only for this look: the same rows are the same a second later.
        now = p.now; defer { now = 0 }
        if opened != wasOpened { (wasOpened, wasSpread) = (opened, nil) }
        if !isPlanned || spread != wasSpread { plan(p, said) } else if mayMove, order(p) != planned || wanted(p) != dealt { plan(p, said) } else { keep(p, old) }
        for c in p.chats { for k in c.kids where k.kind == .run { thread(k, c.id + "." + k.id, p) } }
        for c in p.chats {
            seat(c.id, c.step, c.failed, p.now)
            for k in c.kids { seat(c.id + "." + k.id, k.step, k.failed, p.now) }
        }
    }

    private mutating func note(_ id: String, _ t: PageInput.Span, _ now: Double) {
        if came[id] == nil { came[id] = isPlanned ? now : -.infinity }
        if t.to == nil { went[id] = nil } else if went[id] == nil { went[id] = isPlanned && came[id] != now ? now : -.infinity }
    }

    private mutating func seat(_ id: String, _ s: PageInput.Step?, _ failed: Int?, _ now: Double) {
        let clock = Lines.clock(s, now) != nil, fails = Lines.fails(failed) != nil
        switch seats[id] {
        case .clock where clock, .failed where fails: break
        default: seats[id] = clock ? .clock : fails ? .failed : nil
        }
    }

    // MARK: rows

    /// `picked`: by the user, with a click. Else the most active one of those at work, and that stays as long as the page is open and it works. Without any at work the one that ended last.
    private mutating func choose(_ p: PageInput, _ picked: String?, mayMove: Bool) {
        let works = p.chats.contains { !$0.isDone }
        if let picked, picked == Swarm.id || p.chats.contains(where: { $0.id == picked }) { spread = picked; return }
        if let spread, p.chats.contains(where: { $0.id == spread && (!$0.isDone || !works || !mayMove) }) { return }
        spread = Self.mostActive(p)
    }
    /// Most agents at work, without those on which nothing happens, then most steps in the last five minutes; the first of those that are alike.
    static func mostActive(_ p: PageInput) -> String? {
        let out = p.chats.filter { !$0.isDone }, works = out.filter { !$0.waits }
        let all = (works.isEmpty ? out : works).enumerated().map { (id: $1.id, agents: Lines.agents($1, atWork: true), steps: $1.acts.count { ($0.to ?? p.now) > p.now - 300 }, at: -$0) }
        return all.max { ($0.agents, $0.steps, $0.at) < ($1.agents, $1.steps, $1.at) }?.id ?? p.chats.first?.id
    }
    /// Beside work a chat that is over stands only while it is fresh.
    private func shows(_ c: PageInput.Chat, _ p: PageInput) -> Bool {
        !c.isDone || spread == nil || c.id == spread || !p.hasWork || c.isFresh(p.now)
    }
    private func loose(_ c: PageInput.Chat) -> [String] { c.kids.filter { Self.isOut($0) && !Self.waits($0) }.prefix(L.loose).map(\.id) }

    static func isOut(_ k: PageInput.Kid) -> Bool { k.time.to == nil }
    /// A command that ended is a step like others.
    private static func isBack(_ k: PageInput.Kid) -> Bool { k.time.to != nil && k.kind != .command }
    /// Gets a row only after those at work.
    nonisolated static func waits(_ k: PageInput.Kid) -> Bool { k.kind == .command || k.isStill }

    /// Which chats need the user and which are at work, of both those that were there first, and behind them the quiet ones.
    private func order(_ p: PageInput) -> [String] {
        func its(_ isIn: (PageInput.Chat) -> Bool) -> [String] { let all = p.chats.filter(isIn).map(\.id), known = chats.map(\.id).filter(all.contains); return known + all.filter { !known.contains($0) } }
        return its { !$0.isDone && $0.waits } + its { !$0.isDone && !$0.waits } + [""] + p.chats.filter(\.isDone).map(\.id)
    }
    private var planned: [String] = []
    /// Of each chat at work that has something at work without a row of its own: what that is, and how many rows its runs want for their phases. When the page is full that is the same each time, and nothing is dealt anew.
    private func wanted(_ p: PageInput) -> [String: [String]] {
        var its: [String: [String]] = [:]
        for c in p.chats where !c.isDone && !seats(c) { its[c.id] = c.kids.filter { Self.isOut($0) && ($0.kind != .command || $0.isStill) }.map { "\($0.id) \($0.kind == .run ? Self.busy($0) : 0)" }.sorted() + ["\(steps(c)) steps"] }
        return its
    }
    private var dealt: [String: [String]] = [:]
    /// How many rows it wants for what it did itself.
    private func steps(_ c: PageInput.Chat) -> Int {
        guard c.id == spread || spread != nil && !c.isDone && !c.waits else { return 0 }
        guard let ended = c.isDone ? c.rounds.last?.to : now else { return 0 }
        // Each has an arc on the chat's line: one that is over has no more of them than there is room for since half an hour ago.
        let wide = L.width * (1 - L.fold), room = Int((wide - Lines.away(now - ended, wide) - L.Arc.ends) / L.Arc.least)
        return max(0, min(c.steps.count { $0.act.from > now - L.half }, room))
    }
    /// Whether all that is at work in this chat has its rows, and nothing else has one.
    private func seats(_ c: PageInput.Chat) -> Bool {
        guard let rows = chats.first(where: { $0.id == c.id })?.rows else { return true }
        return rows.count { if case .step = $0 { true } else { false } } >= steps(c) && rows.allSatisfy { row in if case let .kid(id) = row { c.kids.contains { $0.id == id && Self.isOut($0) } } else { true } }
            && c.kids.allSatisfy { k in !Self.isOut(k) || k.kind == .command && !k.isStill || rows.contains(.kid(k.id)) && (k.kind != .run || rows.count { $0 == .more(k.id) } >= Self.busy(k)) }
    }

    private mutating func plan(_ p: PageInput, _ said: (PageInput.Chat) -> Int) {
        guard !p.chats.isEmpty else { return }
        isPlanned = true
        planned = order(p)
        defer { dealt = wanted(p) }
        let lack = Set(p.chats.filter { !seats($0) }.map(\.id))
        var kept = Dictionary(chats.filter { !lack.contains($0.id) }.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), all = Dictionary(p.chats.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        if spread != wasSpread { (kept, wasSpread) = ([:], spread) }
        let room = L.bottom - L.top + L.row, most = Int((room + 2) / (L.row + 2)), out = planned.prefix { !$0.isEmpty }.compactMap { all[$0] }, isMore = out.count > most
        /// The rows that a chat wants below its own: for agents and runs, for phases at work, for what runs without being an agent, and for the phases that wait or are over.
        func wants(_ c: PageInput.Chat) -> [Int] {
            if c.isDone { return [0, 0, 0, 0] }
            let out = c.kids.filter(Self.isOut), runs = out.filter { $0.kind == .run }, commands = Set(out.filter(Self.waits).map(\.id))
            guard let old = kept[c.id] else { return [out.count - commands.count, runs.reduce(0) { $0 + Self.busy($1) }, commands.count, runs.reduce(0) { $0 + Self.below($1) - Self.busy($1) }] }
            let more = old.rows.count { if case .more = $0 { true } else { false } }, serves = old.rows.count { if case let .kid(id) = $0 { commands.contains(id) } else { false } }
            return [old.rows.count - more - serves, more, serves, 0]
        }
        var shown = isMore ? Array(out.prefix(most - 1)) : out
        if isMore, let c = out.first(where: { $0.id == spread }), !shown.contains(where: { $0.id == spread }) { shown[shown.count - 1] = c }
        // What is left goes to the quiet ones, a whole row for each.
        let mine = shown.reduce(0) { $0 + (kept[$1.id] == nil ? steps($1) : 0) }, used = shown.reduce(mine) { $0 + 1 + wants($1).reduce(0, +) }, rest = room + L.between - Double(used) * L.row - L.between * Double(shown.count)
        // The first of them comes before the last steps of a chat, which only tell what is over.
        let least = rest < L.row + L.between && rest + Double(mine) * L.row >= L.row + L.between ? 1 : 0
        if !isMore, rest > 0 || least > 0 {
            // The one that is spread out needs some for what it says and did, and is among them.
            let quiet = p.chats.filter { $0.isDone && shows($0, p) }, its = quiet.first { $0.id == spread }
            let own = its.map { L.row * Double(max(0, min(L.mostSaid, said($0)) - 1) + steps($0)) } ?? 0, n = max(its == nil ? least : 1, Int((rest - own) / (L.row + L.between)))
            shown += quiet.prefix(n)
            if let its, !shown.contains(where: { $0.id == its.id }) { shown[shown.count - 1] = its }
        }
        fold = nil
        let n = shown.count + (isMore ? 1 : 0)
        let small = n > 8 ? 2.0 : 6.0
        var left = Int((room - small * Double(n - 1)) / L.row) - n
        let words = shown.map { $0.isDone ? max(0, min($0.id == spread ? L.mostSaid : L.saidLines, said($0)) - 1) : 0 }, back = shown.map { c in c.isDone || kept[c.id] != nil ? 0 : c.kids.filter(Self.isBack).count }
        func want(_ n: Int) -> [Int] { shown.map { $0.isDone ? 0 : wants($0)[n] } }
        // If the rows of those that go on are too many now, all are dealt again, so that the right ones go.
        if (0 ..< 4).reduce(0, { $0 + want($1).reduce(0, +) }) > left { kept = [:] }
        func deal(_ want: [Int]) -> [Int] {
            var got = want.map { _ in 0 }
            while left > 0, let i = want.indices.filter({ got[$0] < want[$0] }).min(by: { got[$0] < got[$1] }) { got[i] += 1; left -= 1 }
            return got
        }
        /// All of the one that is spread out, then the others in turn.
        func first(_ want: [Int]) -> [Int] {
            let its = deal(shown.indices.map { shown[$0].id == spread ? want[$0] : 0 })
            return zip(its, deal(zip(want, its).map { $0 - $1 })).map { $0 + $1 }
        }
        // What comes last here goes first when the page is full: before anything of the others the one that is spread out has a row for each agent and each phase at work.
        let mineA = deal(shown.indices.map { shown[$0].id == spread ? want(0)[$0] : 0 }), mineB = deal(shown.indices.map { shown[$0].id == spread ? want(1)[$0] : 0 })
        let a = zip(mineA, deal(zip(want(0), mineA).map { $0 - $1 })).map { $0 + $1 }, busy = zip(mineB, deal(zip(want(1), mineB).map { $0 - $1 })).map { $0 + $1 }
        let serves = first(want(2)), b = deal(words), idle = first(want(3))
        // What each did itself, by turns: who has nothing below his name comes first. What an agent brought is the last of it all.
        let has = shown.indices.map { a[$0] + serves[$0] > 0 ? 1 : 0 }
        var own = shown.map { _ in 0 }
        let did = shown.map { kept[$0.id] != nil ? 0 : steps($0) }
        while left > 0, let i = did.indices.filter({ own[$0] < did[$0] }).min(by: { (own[$0] + has[$0], shown[$0].id == spread ? 0 : 1, $0) < (own[$1] + has[$1], shown[$1].id == spread ? 0 : 1, $1) }) { own[i] += 1; left -= 1 }
        let c = deal(back)
        var places: [Place] = []
        for (i, chat) in shown.enumerated() {
            var place = Place(id: chat.id, y: 0, lines: 1 + b[i])
            // A chat that goes on keeps its rows as they are.
            if !chat.isDone, var old = kept[chat.id] { old.lines = 1; places.append(old); continue }
            let own = (0 ..< own[i]).map(Row.step)
            if chat.isDone { place.rows = own; places.append(place); continue }
            let its = chat.kids.filter(Self.isOut).sorted(by: Self.newer), out = its.filter { !Self.waits($0) }
            if a[i] == 0, !out.isEmpty { place.loose = out.prefix(L.loose).map(\.id) } else if a[i] < out.count {
                // Runs first, then the newest; the others share a row, which stands where the newest of them would.
                let own = Set((out.filter { $0.kind == .run } + out.filter { $0.kind == .agent }).prefix(a[i] - 1).map(\.id))
                var hasRest = false
                for k in out { if own.contains(k.id) { place.rows.append(.kid(k.id)) } else if !hasRest { hasRest = true; place.rows.append(.rest) } }
            } else {
                let its = out + its.filter(Self.waits).prefix(serves[i]) + chat.kids.filter(Self.isBack).sorted { $0.time.to! > $1.time.to! }.prefix(c[i])
                var busy = busy[i], idle = idle[i]
                // Who is back stands below those at work.
                place.rows = its.sorted { Self.isOut($0) == Self.isOut($1) ? Self.newer($0, $1) : Self.isOut($0) }.flatMap { k -> [Row] in
                    guard k.kind == .run, Self.isOut(k) else { return [.kid(k.id)] }
                    let own = min(busy, Self.busy(k)), other = min(idle, Self.below(k) - Self.busy(k)), n = k.phases.isEmpty ? own : min(own + other, Self.shown(k, own + other).reduce(0) { $0 + $1.rows })
                    (busy, idle) = (busy - own, idle - other)
                    return [.kid(k.id)] + [Row](repeating: .more(k.id), count: n)
                }
            }
            // First what it did itself, then who works for it, and last what lies still.
            let still = place.rows.filter { row in chat.kids.contains { $0.isStill && .kid($0.id) == row } }
            place.rows = own + place.rows.filter { !still.contains($0) } + still
            places.append(place)
        }
        let lines = places.reduce(0) { $0 + $1.lines + $1.rows.count } + (n > shown.count ? 1 : 0)
        for (i, chat) in shown.enumerated() {
            for k in chat.kids where k.kind == .run {
                let id = chat.id + "." + k.id, m = places[i].rows.count { $0 == .more(k.id) }
                let new = Self.divide(k, m), old = blocks[id] ?? []
                // Dealt again with the same rows, its threads stay where they are.
                func shape(_ all: [Block]) -> [Block] { all.map { Block(phase: $0.phase, at: $0.at, rows: $0.rows, hasStem: $0.hasStem, isStill: $0.isStill) } }
                if old.isEmpty || (kept[chat.id] == nil ? shape(old) != shape(new) : old.reduce(0) { $0 + $1.rows } != m) { blocks[id] = new }
                thread(k, id, p)
            }
        }
        // From the lowest ink of one chat to the name of the next it is equally far, and threads can go lower than the last words.
        for (i, chat) in shown.enumerated() { places[i].foot = foot(chat, places[i]) }
        gap = n < 2 ? 9 : max(0, min(13, ((room - L.row * Double(lines) - places.dropLast(isMore ? 0 : 1).reduce(0) { $0 + $1.foot }) / Double(n - 1)).rounded(.down)))
        var y = L.top
        for i in places.indices { places[i].y = y; y += places[i].high + gap }
        if n > shown.count { fold = y }
        chats = places
    }
    /// How far its lowest ink lies below the baseline that words in its last row have, or above it: a phase with two rows has its words in their middle.
    private func foot(_ c: PageInput.Chat, _ place: Place) -> Double {
        var words = L.row * Double(place.lines - 1), low = place.loose.isEmpty ? -Double.infinity : L.under
        for (i, row) in place.rows.enumerated() {
            let y = L.row * Double(place.lines + i)
            switch row {
            case let .kid(id):
                words = max(words, y)
                let out = c.kids.first { $0.id == id }?.agents.count { $0.time.to == nil && $0.step != nil } ?? 0
                // A bundle in which nothing happens has all its room in its row.
                for b in blocks[c.id + "." + id] ?? [] where !b.isStill {
                    if b.rows > 0, b.phase != nil { words = max(words, y + b.words) } else { words = max(words, y + L.row * Double(min(b.rows, L.newest, out))) }
                    if let first = b.threads.first { low = max(low, y + b.y(first)) }
                }
            case .rest: (words, low) = (max(words, y), max(low, y + L.loft * Double(min(3, c.kids.count { Self.isOut($0) && !Self.waits($0) && !place.rows.contains(.kid($0.id)) }) - 1) / 2))
            case .step: words = max(words, y)
            case .more: break
            }
        }
        let base = Design.type(.page).baseline - L.up
        return (max(words + base, low + 0.5 + L.thread / 2) - base - L.row * Double(place.lines + place.rows.count - 1)).rounded()
    }
    /// Between any two chats, besides the row.
    private(set) var gap = 9.0
    /// The phases that have rows, and how many each wants: first those at work, then those that wait, then those that ended last. If there are only `room` rows, those that wait go first, then those that are over.
    private static func shown(_ k: PageInput.Kid, _ room: Int = .max) -> [(phase: PageInput.Phase, rows: Int)] {
        let rank = k.phases.map { isOut($0, k) ? 0 : isOver($0, k) ? 2 : 1 }
        var its = Array(k.phases.indices.sorted { (rank[$0], rank[$0] == 2 ? -$0 : $0) < (rank[$1], rank[$1] == 2 ? -$1 : $1) }.prefix(L.phases))
        while its.count > 1, min(L.rows, wide(k, its).reduce(0) { $0 + $1.rows }) > room, let i = its.lastIndex(where: { rank[$0] == 1 }) ?? its.lastIndex(where: { rank[$0] == 2 }) { its.remove(at: i) }
        return wide(k, Array(its.prefix(room)))
    }
    private static func wide(_ k: PageInput.Kid, _ its: [Int]) -> [(phase: PageInput.Phase, rows: Int)] {
        let its = its.sorted(), isAlone = k.phases.count(where: \.hasBegun) < 2
        return its.map { i in
            // The only phase at work will want a thread for all that it still has to do.
            // A later phase also has the thread from which the others leave, even if its agent is back.
            let p = k.phases[i], mine = k.agents.filter { k.phase($0) == p.name }, isBack = i != its[0] && mine.min { ($0.time.from, $0.id) < ($1.time.from, $1.id) }?.time.to != nil
            let out = mine.count { $0.time.to == nil } + (isBack ? 1 : 0), more = isAlone && p.hasBegun ? min(16, (p.all ?? 0) - p.done) : 0
            return (p, rows(max(out, more), isFirst: i == its[0]))
        }
    }
    private static func rows(_ threads: Int, isFirst: Bool) -> Int { (1 ..< L.rows).first { Block.most(isFirst ? $0 + 1 : $0, isFirst: isFirst) >= threads } ?? L.rows }
    /// How many rows a run wants below its name.
    private static func below(_ k: PageInput.Kid) -> Int {
        if k.isStill { return 0 }
        guard k.phases.isEmpty else { return min(L.rows, shown(k).reduce(0) { $0 + $1.rows }) }
        let out = k.agents.filter { $0.time.to == nil }, steps = min(L.newest, out.count { $0.step != nil })
        return Block.most(1, isFirst: true) >= out.count ? steps : max(steps, rows(out.count, isFirst: true))
    }
    /// Of these, what only its phases at work want.
    private static func busy(_ k: PageInput.Kid) -> Int {
        guard !k.phases.isEmpty else { return below(k) }
        return min(below(k), wide(k, Array(k.phases.indices.filter { isOut(k.phases[$0], k) }.prefix(L.phases))).reduce(0) { $0 + $1.rows })
    }
    private static func isOver(_ p: PageInput.Phase, _ k: PageInput.Kid) -> Bool { p.hasBegun && p.all.map { p.done >= $0 } ?? !isOut(p, k) }
    private static func isOut(_ p: PageInput.Phase, _ k: PageInput.Kid) -> Bool { k.agents.contains { k.phase($0) == p.name && $0.time.to == nil } }

    /// Shares `n` rows among the phases: one for each, and the others to those that lack the most.
    private static func divide(_ k: PageInput.Kid, _ n: Int) -> [Block] {
        guard n > 0, !k.phases.isEmpty else { return [Block(phase: nil, at: min(n, 1), rows: n, hasStem: k.isStill, isStill: k.isStill)] }
        let its = shown(k, n)
        var size = its.map { _ in 1 }
        for _ in its.count ..< max(its.count, n) { size[its.indices.max { its[$0].rows - size[$0] < its[$1].rows - size[$1] }!] += 1 }
        var at = 1
        return its.indices.map { i in defer { at += size[i] }; return Block(phase: its[i].phase.name, at: at, rows: size[i], hasStem: i > 0) }
    }
    private static func newer(_ a: PageInput.Kid, _ b: PageInput.Kid) -> Bool { a.time.from > b.time.from }

    private mutating func keep(_ p: PageInput, _ old: Set<String>) {
        for c in p.chats where shows(c, p) {
            guard let i = chats.firstIndex(where: { $0.id == c.id }) else {
                // One that comes while the page is open stands below the others if there is room.
                let y = (chats.last.map { $0.y + $0.high } ?? L.top) + gap
                // Without room it takes the row of the last quiet one, until nobody points here any more.
                if fold == nil, y > L.bottom, !c.isDone, let last = chats.indices.last, p.chats.first(where: { $0.id == chats[last].id })?.isDone == true {
                    chats[last] = Place(id: c.id, y: chats[last].y, lines: 1, loose: loose(c))
                } else if fold == nil, y <= L.bottom { chats.append(Place(id: c.id, y: y, lines: 1, loose: loose(c))) }
                continue
            }
            let rows = chats[i].rows
            for k in c.kids where Self.isOut(k) && !rows.contains(.kid(k.id)) && !chats[i].loose.contains(k.id) && !old.contains(c.id + "." + k.id) {
                // The row of the one that is back the longest, or of one that nobody knows any more.
                let free = chats[i].rows.indices.compactMap { r -> (Int, Double)? in
                    guard case let .kid(id) = chats[i].rows[r] else { return nil }
                    guard let its = c.kids.first(where: { $0.id == id }) else { return (r, -.infinity) }
                    return its.time.to.map { (r, $0) }
                }.min { $0.1 < $1.1 }
                if let free { chats[i].rows[free.0] = .kid(k.id) } else if !chats[i].rows.contains(.rest), chats[i].loose.count < L.loose { chats[i].loose.append(k.id) }
            }
        }
    }

    // MARK: threads

    private mutating func thread(_ k: PageInput.Kid, _ id: String, _ p: PageInput) {
        var all = blocks[id] ?? Self.divide(k, 0)
        // A phase that begins and has no row takes that of one that is over.
        for p in k.phases where Self.isOut(p, k) && !all.contains(where: { $0.phase == nil || $0.phase == p.name }) {
            if let i = all.indices.first(where: { i in k.phases.first { $0.name == all[i].phase }.map { Self.isOver($0, k) } ?? true }) { all[i] = Block(phase: p.name, at: all[i].at, rows: all[i].rows, hasStem: all[i].hasStem) }
        }
        for i in all.indices { all[i].take(k, p.now) }
        blocks[id] = all
    }
}

extension PageInput.Kid {
    /// Of an agent; one whose phase nobody knows counts to the first that has begun.
    func phase(_ a: PageInput.Thread) -> String? { phases.contains { $0.name == a.phase } ? a.phase : (phases.first(where: \.hasBegun) ?? phases.first)?.name }
}

@MainActor struct Lines {
    typealias L = Design.Lines
    let input: PageInput, rows: Rows
    /// Nothing stands at the left, so the window takes the whole width.
    let isWide: Bool
    private let bar: String?
    /// Pixels for a point.
    var scale = 2.0
    /// The clock of the lines: their width, where the fold is, and how wide the half hour is.
    let width: Double, foldAt: Double, wide: Double
    /// From the panel's corner to the page's.
    let origin: CGPoint
    /// The page's right edge, which is that of the minutes; where the words begin.
    var right: Double { L.words + (isWide ? L.wider : 0) }
    var wordsAt: Double { width + 12 }
    /// Where the bars of the memories end and the figures of the steps, on the whole page: before the minutes, and before the longer times of quiet chats if one of them has a bar.
    private(set) var edge = 0.0
    /// The times that have an upright line, with how long ago they are, and where on the page that is.
    static let times = [(0.0, "now"), (60, "1m"), (300, "5m"), (L.half, "30m")]
    var uprights: [Double] { rows.isPlanned ? Self.times.map { origin.x + width - away($0.0) } : [] }

    /// `bar`: what the pointer is on.
    init(_ input: PageInput, rows: Rows, isWide: Bool = false, bar: String? = nil) {
        (self.input, self.rows, self.isWide, self.bar) = (input, rows, isWide, bar)
        strip = Strip(words: Self.strip(input))
        width = L.width + (isWide ? L.wider : 0)
        wide = Self.wide(isWide)
        foldAt = width - wide
        origin = CGPoint(x: isWide ? Design.Panel.windowWide + 14 : Design.Panel.window + 14, y: Design.Panel.windowTop + 12)
        // All minutes and hours take the same room, so that the page stands still while they pass. Without rows yet it is about the lines of one chat.
        let there = Set(rows.chats.map(\.id)), quiet = input.chats.filter { Self.rests($0) && Self.share($0) != nil && (there.isEmpty || there.contains($0.id)) }.map(ago), wide = (quiet.isEmpty ? [] : quiet + ["00m ago"]).map { Double(Type.width($0, .page)) }.max() ?? 0
        edge = right - max(L.minutes + L.apart, wide.rounded(.up) + L.behind)
    }

    nonisolated private static func wide(_ isWide: Bool) -> Double { let w = L.width + (isWide ? L.wider : 0); return w - (w * L.fold).rounded() }
    /// How far left of now a moment of the last half hour stands, `s` seconds ago.
    nonisolated func away(_ s: Double) -> Double { Self.away(s, wide) }
    /// The last minute, the four before it and the 25 before these have the same width, without a bend in the speed: a smooth curve through the four times, over the logarithm of the time.
    nonisolated static func away(_ s: Double, _ wide: Double) -> Double {
        let u = log(1 + max(0, s) / 15), k = curve
        guard u < k.end else { return wide * (1 + (u - k.end) / k.end) }
        return wide * u * (k.a + (u - k.one) * (k.b + (u - k.five) * k.c))
    }
    nonisolated private static let curve: (one: Double, five: Double, end: Double, a: Double, b: Double, c: Double) = {
        let u = [60, 300, L.half].map { log(1 + $0 / 15) }, a = 1 / 3 / u[0], ab = 1 / 3 / (u[1] - u[0]), bc = 1 / 3 / (u[2] - u[1]), b = (ab - a) / u[1]
        return (u[0], u[1], u[2], a, b, ((bc - ab) / (u[2] - u[0]) - b) / u[2])
    }()
    // MARK: figures

    /// How long a step has been running, from a minute on.
    nonisolated static func clock(_ s: PageInput.Step?, _ now: Double) -> Double? { s?.since.map { now - $0 }.flatMap { $0 >= 60 && $0 < 360_000 ? $0 : nil } }
    static func watch(_ s: Double) -> String {
        let n = Int(s), two = { (x: Int) in (x < 10 ? "0" : "") + "\(x)" }
        return n >= 3600 ? "\(n / 3600):" + two(n / 60 % 60) + ":" + two(n % 60) : "\(n / 60):" + two(n % 60)
    }
    /// It keeps failing: once or twice is nothing to look at.
    nonisolated static func fails(_ n: Int?) -> String? { n.flatMap { $0 >= 3 ? "\($0) failed" : nil } }
    /// One system for every time: "now" for less than a minute, then minutes, then hours.
    static func age(_ s: Double) -> String { let n = Int(max(0, s)); return n < 60 ? "now" : n < 3600 ? "\(n / 60)m" : "\(n / 3600)h" }
    static func ago(_ s: Double) -> String { let s = age(s); return s == "now" ? s : s + " ago" }
    static func thousands(_ n: Int) -> String { n >= 999_500 ? { $0.hasSuffix(".0") ? String($0.dropLast(2)) : $0 }(String(format: "%.1f", Double(n) / 1e6)) + "M" : "\(Int((Double(n) / 1000).rounded()))k" }
    /// How much a chat holds in its memory, and what happens when that is full. `least`: what of it stands beside any name.
    static func held(_ c: PageInput.Chat, least: Bool = false) -> String? { c.memory.flatMap { m in c.whole.map { "\(thousands(m)) of \(thousands($0))" + (least ? "…" : ", then summarized") } } }
    /// How full that is. nil: not known, and then there is no bar.
    private static func share(_ c: PageInput.Chat) -> Double? { c.memory.flatMap { m in c.whole.flatMap { $0 > 0 ? min(1, max(0, Double(m) / Double($0))) : nil } } }
    nonisolated static func count(_ n: Int, _ what: String) -> String { "\(n) \(what)\(n == 1 ? "" : "s")" }

    /// How many agents of this chat are at work.
    /// `atWork`: without those that lie still.
    nonisolated static func agents(_ c: PageInput.Chat, atWork: Bool = false) -> Int {
        c.kids.filter { Rows.isOut($0) && !(atWork && $0.isStill) }.reduce(0) { n, k in
            if case let .bundle(agents) = k.still { return n + agents }
            return n + (k.kind == .command ? 0 : k.kind == .agent ? 1 : k.agents.filter { $0.time.to == nil }.count)
        }
    }

    /// The one line beside the camera, which stays when the page opens: its words, where they begin from above, and half of the camera's width.
    struct Strip: Equatable {
        var words: StripWords, y = Design.Panel.figures, camera = 92.5
        /// Of the black, as `Place.black` has it.
        var half: Double { camera + max(0, Design.Strip.width / 2 - camera).rounded(.up) }
    }
    var strip: Strip

    /// The same line from the page alone.
    static func strip(_ p: PageInput) -> StripWords {
        let its = p.chats.filter { !$0.isDone }
        return Words.strip(needs: its.filter(\.waits).map { ($0.name, Words.wants($0.command == nil ? .question : .permission)) }, working: its.filter { !$0.waits }.map { ($0.name, agents($0)) }, done: p.done ?? 0,
                           figure: p.limit?.used.map { Words.figure(p.limit!.name, $0) })
    }
    /// What the open page writes around it: at the far left, right behind the words, right behind the week.
    var beside: (done: String?, work: String, then: String?) {
        let its = input.chats.filter { !$0.isDone }, out = its.count { !$0.waits }, agents = its.reduce(0) { $0 + Self.agents($1) }, s = strip.words
        let done = input.done.flatMap { $0 > 0 && !s.words.contains("done today") ? "\($0) done today" : nil }
        let chats = out > 0 ? ", " + Self.count(out, "chat") : "", all = [chats + (agents > 0 ? ", " + Self.count(agents, "agent") : ""), chats]
        let room = strip.half - Design.Strip.toEnd - strip.camera - Design.Strip.toCamera - Type.width(s.rest, .pageName)
        return (done, s.needs && s.title.isEmpty ? all.first { Type.width($0, .page) <= room } ?? "" : "", s.figure?.hasSuffix("%") == true ? input.limit?.then.map { ", " + $0 } : nil)
    }

    // MARK: words

    /// How long ago a quiet chat ended or a waiting one asked.
    private func ago(_ c: PageInput.Chat) -> String { c.ago.map { $0 == "just now" ? "now" : $0 } ?? (c.rounds.last?.to ?? c.since ?? c.rounds.last?.from).map { Self.ago(input.now - $0) } ?? "" }
    private static func rests(_ c: PageInput.Chat) -> Bool { c.isDone || c.waits }

    /// On the right words end only where the next column begins, with the last one that fits.
    private static func fit(_ text: String, _ room: Double, _ face: Face = .page, orNothing: Bool = false) -> String { Phrase.fit(text, room, face, orNothing: orNothing) }

    /// So much of its row a name takes at most; less if there would be no room for any words.
    private static let nameShare = (0.72, 0.5)
    private func name(_ c: PageInput.Chat, _ room: Double) -> String {
        let text = c.isDone ? c.said : c.waits ? c.wants : c.step?.words, long = Self.fit(c.name, room * Self.nameShare.0, .pageName)
        guard let text, !text.isEmpty, Self.fit(text, room - Type.width(long, .pageName) - 6, orNothing: true).isEmpty else { return long }
        return Self.fit(c.name, room * Self.nameShare.1, .pageName)
    }
    /// How many lines the words of a finished chat want.
    static func said(_ c: PageInput.Chat, _ p: PageInput, isWide: Bool) -> Int {
        Lines(p, rows: Rows(), isWide: isWide).saidLines(c, 3).count
    }
    private func saidLines(_ c: PageInput.Chat, _ most: Int) -> [String] {
        let room = wordsEnd(c) - wordsAt, name = name(c, room)
        return c.said.map { Phrase.lines($0, room, lead: name.isEmpty ? 0 : Type.width(name, .pageName) + 6, most: most, isShaped: true) } ?? []
    }

    /// How full the memories are, one bar for each chat of which that is known. `x`, `y`: its left end, its middle.
    struct Gauge: Equatable { var id: String, x: Double, y: Double, share: Double }
    var gauges: [Gauge] {
        rows.chats.compactMap { place in input.chats.first { $0.id == place.id }.flatMap(Self.share).map { Gauge(id: place.id, x: origin.x + edge - L.gauge.long, y: origin.y + place.y + 0.5, share: $0) } }
    }
    /// Where the words of a row end: before what stands in it at the right. The figures of a chat's own step stand before its bar.
    func wordsEnd(_ c: PageInput.Chat? = nil) -> Double {
        guard let c else { return edge }
        return Self.share(c) != nil ? edge - L.gauge.long - L.apart : Self.rests(c) ? right - Type.width(ago(c), .page) - L.apart : edge
    }
    /// What a chat wants. Rather words that point on, "Your brother's…", than only that it needs the user.
    private static func asks(_ text: String, _ room: Double) -> String {
        let good = Self.fit(text, room, orNothing: true), any = good.isEmpty ? Self.fit(text, room) : good
        return !good.isEmpty || any.contains(" ") ? any : "needs you"
    }
    /// The white line beside a chat that needs the user.
    var marks: [(id: String, frame: CGRect)] {
        rows.chats.compactMap { place in input.chats.contains { $0.id == place.id && !$0.isDone && $0.waits } ? (place.id, CGRect(x: origin.x + width - L.mark.width / 2, y: origin.y + place.y + 0.5 - L.mark.height / 2, width: L.mark.width, height: L.mark.height)) : nil }
    }
    var words: [Word] {
        var out: [Word] = []
        let now = input.now, x = wordsAt, beside = beside, panel = Design.Panel.self
        func add(_ key: String, _ group: String, _ text: String, _ x: Double, _ y: Double, _ face: Face = .page, _ tone: Tone = .two, right: Bool = false) {
            guard !text.isEmpty else { return }
            out.append(Word(key: key, group: group, text: text, face: face, tone: tone, x: origin.x + x, y: origin.y + y - L.up, isRight: right))
        }
        let black = panel.width / 2 - strip.half + Design.Strip.toEnd, s = strip.words
        func top(_ key: String, _ text: String?, _ x: Double) { if let text, !text.isEmpty { out.append(Word(key: key, group: key, text: text, tone: key == "top.work" ? .one : .strip, x: x, y: strip.y)) } }
        top("top.done", beside.done, panel.side)
        top("top.work", beside.work, black + Type.width(s.rest, .pageName).rounded(.up))
        if let week = s.figure { top("top.then", beside.then, panel.width - black + Type.width(week, .page) - Type.inkEnd(week, .page)) }

        // The second column has one place on the whole page: after the longest name of an agent or a phase.
        let names = input.chats.flatMap(\.kids).flatMap { k in k.kind == .agent ? [k.name] : k.phases.map(\.name) }.map { Type.width(Self.fit($0, L.names.upperBound), .page) }.max() ?? 0
        let steps = (min(L.names.upperBound, max(L.names.lowerBound, names)) + L.beside).rounded(.up)

        /// The words of a step from `x` on, and its figures, for which the words are cut: on the whole page these end at one edge, that of the bars. The one that came first stands there.
        func step(_ id: String, _ text: (Double) -> String, _ s: PageInput.Step?, _ failed: String?, _ x: Double, _ y: Double, _ tone: Tone, _ edge: Double, _ far: Double = 0) {
            let clock = Self.clock(s, now).map(Self.watch)
            var figures: [(key: String, text: String, wide: Double)] = []
            for what in rows.seats[id] == .failed ? [Rows.Figure.clock, .failed] : [.failed, .clock] {
                if what == .clock, let text = clock { figures.append(("/clock", text, Type.width(text, .pageFigure))) }
                if what == .failed, let failed { figures.append(("/failed", failed, Type.width(failed, .pageFigure))) }
            }
            let end = figures.isEmpty ? max(edge, far) : edge
            // One that finds no room behind a long name stays away, first the one that came later.
            while !figures.isEmpty, figures.reduce(0, { $0 + Type.width($1.text, .pageFigure) + L.behind }) > end - x + L.behind { figures.removeFirst() }
            let room = end - x - figures.reduce(0) { $0 + $1.wide + L.behind }, words = room > 40 ? text(room) : ""
            // Also without words: they have a place, and what stands there keeps it for its three seconds.
            out.append(Word(key: id + "/step", group: id + "/step", text: words, tone: tone, x: origin.x + x, y: origin.y + y - L.up))
            for (i, f) in figures.enumerated() {
                let rest = figures.dropFirst(i + 1).reduce(0) { $0 + L.behind + Type.width($1.text, .pageFigure) }
                out.append(Word(key: id + f.key, group: id + "/figures", text: f.text, face: .pageFigure, tone: .two, x: origin.x + end - rest, y: origin.y + y - L.up, isRight: true, after: id + "/step"))
            }
        }

        for place in rows.chats {
            guard let c = input.chats.first(where: { $0.id == place.id }) else { continue }
            let y = place.y, end = wordsEnd(c), round = c.rounds.last
            if c.id == Swarm.id {
                add(c.id + "/name", c.id + "/name", c.name, x, y, .page, .two)
                add(c.id + "/step", c.id + "/step", Self.fit(c.said ?? "", right - Type.width(ago(c), .page) - L.beside - x - steps), x + steps, y, .page, .three)
                add(c.id + "/time", c.id + "/time", ago(c), right, y, .page, .three, right: true)
                continue
            }
            // A bare time is how long it has been working, since the last answer if there was one.
            let age = Self.age(now - max(round?.from ?? now, c.since ?? round?.from ?? now))
            if Self.rests(c) { add(c.id + "/time", c.id + "/time", ago(c), right, y, .page, c.isDone ? .three : .two, right: true) } else if round != nil { add(c.id + "/time", c.id + "/time", age, right, y, .page, .two, right: true) }
            let isHeld = self.bar == Feed.gauge(c.id) && Self.share(c) != nil, isOn = self.bar != nil && (c.results.contains { $0.key == self.bar } || isHeld)
            // Under the pointer: what a memory holds may come nearer to its bar, and a long name leaves room for the two figures.
            let most = isHeld ? end + L.apart - L.behind : end, tool = c.tool.map { Type.width($0, .page) + 6 } ?? 0, least = isHeld ? Type.width(Self.held(c, least: true) ?? "", .page) + tool + 7 : 0
            let name = isOn ? Self.fit(c.name, most - x - least, .pageName) : name(c, end - x)
            add(c.id + "/name", c.id + "/name", name, x, y, .pageName, .one)
            var at = name.isEmpty ? 0 : Type.width(name, .pageName) + 6
            if let tool = c.tool { add(c.id + "/tool", c.id + "/name", tool, x + at, y, .page, .three); at += Type.width(tool, .page) + 6 }
            if let on = self.bar, let r = c.results.first(where: { $0.key == on }) {
                // Under the pointer a result says what it is, in the place of the row's words.
                add(c.id + "/result", c.id + "/result", Self.fit(r.name, end - x - at), x + at, y)
            } else if isHeld {
                add(c.id + "/result", c.id + "/result", Self.fit(Self.held(c) ?? "", most - x - at), x + at, y)
            } else if c.isDone {
                for (i, l) in saidLines(c, place.lines).enumerated() { add(c.id + (i == 0 ? "/step" : "/said\(i)"), c.id + "/step", l, x + (i == 0 ? at : 0), y + 16 * Double(i)) }
            } else if c.waits {
                add(c.id + "/step", c.id + "/step", c.command.map { Phrase.exact($0, end - x - at) } ?? Self.asks(c.wants ?? "", end - x - at), x + at, y, .page, .one)
            } else {
                // Folded, it says how many agents it has where these would say what they do.
                let agents = rows.spread != nil && rows.spread != c.id && place.rows.allSatisfy({ if case .step = $0 { true } else { false } }) ? Self.agents(c) : 0
                step(c.id, { Self.fit(c.step?.words ?? "", $0, orNothing: true) }, c.step, Self.fails(c.failed) ?? (agents > 0 ? Self.count(agents, "agent") : nil), x + at, y, .two, end, Self.share(c) != nil ? end + L.apart - L.air : right - Type.width(age, .page) - L.air)
            }
            // What the chat did itself begins where the names do, and is dimmer: it is over.
            let did = c.steps
            for (n, row) in place.rows.enumerated() {
                guard case let .step(i) = row, did.indices.contains(i) else { continue }
                let (id, a) = did[i], y = place.at(n), failed = a.failed ? "failed" : ""
                // Its clock stands with the times, so that its words have room.
                let time = Self.watch(max(1, (a.to ?? now) - a.from)), all = right - Type.width(time, .pageFigure) - (a.failed ? L.beside : L.air)
                add(id + "/step", id + "/step", Self.fit(a.text ?? "", all - x - (a.failed ? Type.width(failed, .page) + L.behind : 0)), x, y, .page, .three)
                add(id + "/failed", id + "/failed", failed, all, y, .page, .three, right: true)
                add(id + "/time", id + "/time", time, right, y, .pageFigure, .three, right: true)
            }
            if c.isDone { continue }

            for (n, row) in place.rows.enumerated() {
                if case .step = row { continue }
                let row0 = y, y = y + L.row * Double(n + 1), end = wordsEnd()
                var id = c.id + ":\(n)"
                if case let .more(run) = row {
                    guard let k = c.kids.first(where: { $0.id == run }), let its = part(c, k, n, place) else { continue }
                    guard let p = its.phase else { add(id + "/name", id, its.agent?.step.map { Self.fit($0.words, end - x) } ?? "", x, y, .page, .three); continue }
                    let y = row0 + L.row * Double((place.rows.firstIndex(of: .kid(run)) ?? 0) + 1) + its.y
                    add(id + "/name", id, Self.fit(p.name, steps - L.beside), x, y, .page, .three)
                    add(id + "/step", id, Self.fit(Self.state(p, k), end - x - steps), x + steps, y, .page, .three)
                    continue
                }
                guard case let .kid(kid) = row else {
                    let its = rest(c, place), isAll = place.rows.count == 1
                    add(id + "/name", id, isAll ? Self.count(its.count, "agent") + " at work" : "and \(its.count) more", x, y, .page, .three)
                    continue
                }
                guard let k = c.kids.first(where: { $0.id == kid }) else { continue }
                // By who it is and not by the row: when another one gets the row, all of it changes at once.
                let key = c.id + "." + k.id, over = k.time.to
                id = c.id + ":." + k.id
                let time = over.map { Self.ago(now - $0) } ?? Self.age(now - k.time.from)
                // What an agent brought and since when come in the same moment.
                add(id + "/time", k.kind == .agent ? key + "/step" : id, time, right, y, .page, .three, right: true)
                // Without a figure the words go on to the time.
                let far = right - Type.width(time, .page) - L.air
                if over != nil, let brought = k.brought, !brought.isEmpty {
                    // It keeps its name, and beside it stands what it brought.
                    add(id + "/name", id, Self.fit(k.name, steps - L.beside), x, y)
                    let from = x + (k.name.isEmpty ? 0 : steps)
                    add(key + "/step", key + "/step", Self.fit(brought, right - Type.width(time, .page) - L.beside - from, orNothing: true), from, y, .page, .three)
                    continue
                }
                switch k.kind {
                case .command: add(id + "/name", id, Self.fit(k.name, far - x), x, y, .page, .three)
                case .run:
                    let failed = over == nil ? k.failed.flatMap { $0 > 0 ? "\($0) failed" : nil } : nil, all = k.isStill ? k.step?.words ?? "" : total(k, c.id + "." + k.id)
                    add(id + "/name", id, Self.fit(k.name, failed != nil || !all.isEmpty ? steps - L.beside : far - x), x, y, .page, k.isStill ? .three : .works)
                    step(id, { Self.fit(all, $0) }, nil, failed, x + (k.name.isEmpty ? 0 : steps), y, .three, end, far)
                case .agent:
                    add(id + "/name", id, Self.fit(k.name, steps - L.beside), x, y, .page, k.isStill ? .three : .works)
                    step(key, { Self.fit(k.step?.words ?? "", $0, orNothing: true) }, over == nil ? k.step : nil, over == nil ? Self.fails(k.failed) : nil, x + (k.name.isEmpty ? 0 : steps), y, .three, end, far)
                }
            }
        }
        if let y = rows.fold {
            let n = input.chats.filter { c in !c.isDone && !rows.chats.contains { $0.id == c.id } }.count
            if n > 0 { add("fold", "fold", "and \(Self.count(n, "more chat"))", x, y, .page, .three) }
        }
        for (x, t) in zip(uprights, Self.times) { out.append(Word(key: "tick" + t.1, group: "tick", text: t.1, face: .pageTick, tone: .three, x: x - Type.width(t.1, .pageTick) / 2, y: origin.y + L.ticks)) }
        if let text = input.nothing { out.append(Word(key: "nothing", group: "nothing", text: text, x: (panel.window + panel.width - panel.edge - Type.width(text, .page)) / 2, y: ((panel.windowTop + panel.height - panel.edge) / 2).rounded() - L.up)) }
        out.append(Word(key: "open", group: "open", text: "Open Claude", x: panel.width - panel.side, y: panel.open, isRight: true))
        return out
    }

    /// What stands in a row below the name of a run: a phase, with how far below the name, or what one of its newest agents does. A phase with several rows has its words in their middle.
    private func part(_ c: PageInput.Chat, _ k: PageInput.Kid, _ n: Int, _ place: Rows.Place) -> (phase: PageInput.Phase?, agent: PageInput.Thread?, y: Double)? {
        guard let first = place.rows.firstIndex(of: .kid(k.id)), let b = rows.blocks[c.id + "." + k.id]?.first(where: { $0.rows > 0 && n - first >= $0.at && n - first < $0.at + $0.rows }) else { return nil }
        let row = n - first - b.at
        if let phase = b.phase { return row > 0 ? nil : k.phases.first { $0.name == phase }.map { ($0, nil, b.words) } }
        let newest = k.agents.filter { $0.time.to == nil && $0.step != nil }.sorted { ($0.time.from, $0.id) > ($1.time.from, $1.id) }
        return (nil, row < L.newest && newest.indices.contains(row) ? newest[row] : nil, 0)
    }
    /// "10 of 32 done": a run whose page has no row for one of its phases at work counts all phases together beside its name.
    private func total(_ k: PageInput.Kid, _ id: String) -> String {
        let shown = Set((rows.blocks[id] ?? []).filter { $0.rows > 0 }.compactMap(\.phase)), out = k.agents.filter { $0.time.to == nil }, begun = k.phases.filter(\.hasBegun)
        guard !k.phases.isEmpty, shown.isEmpty || out.contains(where: { !shown.contains(k.phase($0) ?? "") }) else { return "" }
        return Self.state(begun.reduce(0) { $0 + $1.done }, begun.contains { $0.all == nil } ? nil : k.phases.reduce(0) { $0 + ($1.all ?? 0) }, out.count, hasBegun: !begun.isEmpty)
    }
    private static func state(_ p: PageInput.Phase, _ k: PageInput.Kid) -> String { state(p.done, p.all, k.agents.count { k.phase($0) == p.name && $0.time.to == nil }, hasBegun: p.hasBegun) }
    /// "7 of 16 done", "7 done, 9 at work" as long as nobody knows how many it will be, "waits".
    private static func state(_ done: Int, _ all: Int?, _ out: Int, hasBegun: Bool) -> String {
        guard hasBegun else { return "waits" }
        if let all { return "\(done) of \(all) done" }
        return [done > 0 || out == 0 ? "\(done) done" : nil, out > 0 ? "\(out) at work" : nil].compactMap { $0 }.joined(separator: ", ")
    }
    /// The words below the names of runs that say what an agent does right now. A phase and its count are a name and a figure.
    var atWork: Set<String> {
        var out: Set<String> = []
        for place in rows.chats {
            guard let c = input.chats.first(where: { $0.id == place.id }) else { continue }
            for (n, row) in place.rows.enumerated() {
                guard case let .more(run) = row, let k = c.kids.first(where: { $0.id == run }), let its = part(c, k, n, place) else { continue }
                if its.agent != nil { out.insert("\(c.id):\(n)/name") }
            }
        }
        return out
    }

    /// The agents that share the row for those that have none of their own. What runs without being an agent is just not there.
    private nonisolated func rest(_ c: PageInput.Chat, _ place: Rows.Place) -> [PageInput.Kid] {
        c.kids.filter { k in Rows.isOut(k) && !Rows.waits(k) && !place.rows.contains(.kid(k.id)) }
    }

    // MARK: lines

    func isOn(_ r: Picture.Result) -> Bool { r.key != nil && r.key == bar }

    /// The course of every line at the time `t`.
    /// Not on the main actor, with all it calls: a chat has hundreds of rounds, and in every closure Swift would ask anew where it runs, which took nine tenths of the time.
    nonisolated func picture(at t: Double) -> Picture {
        var p = Picture()
        for (i, place) in rows.chats.enumerated() {
            guard let c = input.chats.first(where: { $0.id == place.id }) else { continue }
            if c.id == Swarm.id { bundle(c, place, t, &p) } else { draw(c, place, 3 * i, t, &p) }
        }
        return p
    }

    private nonisolated func draw(_ c: PageInput.Chat, _ place: Rows.Place, _ lane: Int, _ t: Double, _ p: inout Picture) {
        // In the middle of a row of pixels, also where a point has only one.
        let y = origin.y + place.y + 0.5, x0 = origin.x, end = x0 + width, fold = t - L.half
        // Clocks that went backwards give rounds that end before they begin; those say nothing.
        // One that needs the user worked until it asked.
        let waits = c.waits && !c.isDone, until = waits ? min(t, c.since ?? c.rhythm.writes.last?.to ?? t) : t
        var rounds = c.rounds.map { ($0.from, min($0.to ?? until, t)) }.filter { $0.0 < $0.1 }.sorted { $0.0 < $1.0 }
        if !c.isDone, !c.waits, let l = c.rounds.last, l.to == nil, l.from >= t { rounds.append((t, t)) }
        let works = !c.isDone && !c.waits && !c.rounds.isEmpty
        // Left of the fold the time goes on, closer and closer: there ends what ended earlier.
        let ended = c.isDone ? rounds.last.flatMap { $0.1 < fold ? t - $0.1 : nil } : nil
        let foldAt = ended.map { self.foldAt - (self.foldAt - L.least) * min(1, pow(log($0 / L.half) / log(L.longest / L.half), 0.7)) } ?? self.foldAt
        // Left of the fold the hours of work stand close together, as long as there is room.
        let old = rounds.map { ($0.0, min($0.1, fold)) }.filter { $0.1 > $0.0 }, hours = old.reduce(0) { $0 + $1.1 - $1.0 }, scale = hours > 0 ? min(0.05, foldAt / hours) : 0
        func at(_ s: Double) -> Double {
            s >= fold ? end - away(t - s) : x0 + foldAt - scale * old.reduce(0) { $0 + max(0, $1.1 - max($1.0, s)) }
        }
        // One line from its beginning to its end: rounds of the last half hour, and before, between and behind them the same line, thinner.
        var pieces: [(Double, Double)] = []
        for (a, b) in rounds where b > fold {
            let from = at(max(a, fold)), to = min(at(b), waits ? end - L.mark.width / 2 : .infinity)
            // Of a round that ended just after the fold only a crumb would be left.
            if a < fold, b < t, to - from < 5 { continue }
            if let l = pieces.last, from - l.1 < 2.5 { pieces[pieces.count - 1].1 = max(l.1, to) } else { pieces.append((from, to)) }
        }
        // Also the shortest one has a line that is to be seen.
        let stop = c.isDone ? rounds.last.map { at($0.1) } ?? end : end, begins = max(x0, min(rounds.first.map { at($0.0) } ?? end, works ? end - 4 : stop - L.least))
        if c.isDone, let l = pieces.last { pieces[pieces.count - 1].0 = min(l.0, max(begins, stop - L.least)) }
        if works { let from = min(pieces.last?.0 ?? end, end - 4); if pieces.isEmpty { pieces.append((from, end)) } else { pieces[pieces.count - 1] = (from, end) } }
        // Every line goes back to the edge, thin before its chat began.
        var far = x0
        func pause(_ to: Double, _ n: Int) {
            if to - far > 0.1 { p.strands.append(Strand(id: c.id + "/-\(n)", kind: .pause, way: Way(parts: [.flat(from: far, to: to, y: y)]), levels: [.init(from: 0, light: L.pause.light)])) }
        }
        for (i, piece) in pieces.enumerated() {
            let n = pieces.count - i, isLast = n == 1
            pause(piece.0, n)
            far = max(far, piece.1)
            // A finished chat ends in a small dot where it stopped.
            guard !(works && isLast), piece.1 - piece.0 > 0.3 else { continue }
            p.strands.append(Strand(id: c.id + "/\(n)", kind: .past, way: Way(parts: [.flat(from: piece.0, to: max(piece.0, piece.1 - (isLast && c.isDone ? L.dots.agent - 0.4 : 0)), y: y)]), levels: [.init(from: 0, light: 0.46)]))
        }
        if c.isDone, !rounds.isEmpty {
            if pieces.isEmpty { pause(stop - L.dots.agent + 0.4, 0) }
            p.rings.append(.init(id: c.id, at: CGPoint(x: stop, y: y)))
        }
        // One that waits for the user pauses, up to the mark that stands in the place of its dot.
        if waits { pause(end - L.mark.width / 2, 0) }
        if !c.isDone, !waits {
            let from = works ? pieces.last!.0 : end - 4
            if !works { pause(from, 0) }
            let stream = Stream(id: c.id, lane: lane, writes: c.rhythm.writes, from: rounds.last?.0 ?? t, until: nil, length: end - from)
            p.strands.append(Strand(id: c.id, kind: .chat, way: Way(parts: [.flat(from: from, to: end - 1.6, y: y)]), levels: [.init(from: 0, light: 0.46)], streams: [stream], dot: .init(at: CGPoint(x: end, y: y), radius: L.dots.chat)))
        }
        /// The lower edge of this line at `x`: there a branch leaves it, without a hole and without lying over it.
        func edge(_ x: Double) -> Double { y + (pieces.contains { $0.0 + 0.6 <= x && x <= $0.1 } ? L.thick : L.pause.thick) / 2 }
        // Every round has its own, so that none stands in a pause.
        p.beads[c.id] = rounds.enumerated().filter { $0.element.1 > fold }.map { i, r in
            let isLast = i == rounds.count - 1, acts = c.waits ? c.acts.filter { $0.to != nil } : c.acts, its = rounds.count == 1 ? acts : acts.filter { $0.from >= r.0 - 1 && (isLast || $0.from <= r.1) }
            return Beads(acts: its, y: y, high: Design.Bead.chat, end: end, running: 2.2, clear: isLast ? 3.9 : 0.5, low: x0 + foldAt + 2, since: r.0, lead: 0.5, stopped: isLast && !c.isDone ? nil : r.1, avoids: c.results.map(\.at), commits: c.commits, forks: c.kids.map(\.time.from), wide: wide)
        }
        results(c, y, t, at, rounds.map(\.0), begins, stop, &p)
        // What it did itself is an arc: it leaves the line when it began and is back in it when it was over. They stand side by side as they followed each other, so none crosses another; a
        // short one is as wide as an arc has to be, and the ones before it make room.
        let did = c.steps
        var arcs: [(from: Double, to: Double)] = [], free = (c.isDone ? stop : end) - L.Arc.ends
        for (n, row) in place.rows.enumerated() {
            guard case let .step(i) = row, did.indices.contains(i), did[i].act.from > fold else { continue }
            let to = min(at(did[i].act.to ?? t), free), from = min(at(did[i].act.from), to - L.Arc.least)
            guard from >= x0 + foldAt else { break }
            free = from
            arcs.append((from, to))
            // Not one with its row: when that slides, the arc has to stay at the line.
            p.strands.append(Strand(id: c.id + did[i].id + "~\(n)", kind: .command, way: .strand(from - L.Arc.over, y, y + L.row * Double(place.lines + n), to + L.Arc.over, up: 1), levels: [.init(from: 0, light: L.Arc.light)], under: edge(from)))
        }
        guard !c.isDone else { return }
        /// What leaves the line for a lower row, or comes back from there, goes between two arcs and not through one, unless that is a long one.
        func aside(_ x: Double, back: Bool = false) -> (x: Double, isSteep: Bool) {
            // Where one that is steep falls, and how far a wider one comes.
            let way = back ? -1.0 : 1, falls = x + way * (L.Bend.least - L.Bend.turn), wide = x + way * (L.Bend.wide - L.Bend.turn + 1)
            let isSteep = arcs.contains { $0.from < max(falls, wide) && min(falls, wide) < $0.to }
            guard let a = arcs.first(where: { $0.from < falls && falls < $0.to }), a.to - a.from < L.Arc.least + 4 else { return (x, isSteep) }
            // Behind the newest there is no room before now.
            return ((back && a.to + x - falls <= end - 5 ? a.to : a.from) + x - falls, true)
        }

        let count = place.rows.count
        for (n, row) in place.rows.enumerated() {
            let ry = y + L.row * Double(n + 1)
            if case .rest = row {
                // The newest of them, as close as the threads of a run.
                let its = rest(c, place).sorted { $0.time.from < $1.time.from }.suffix(3)
                for (i, k) in its.enumerated() {
                    kid(k, c, ry + L.loft * (Double(its.count - 1) / 2 - Double(i)), y, at, t, lane + 2 * (i + 1), &p, edge, isLoose: true, isBundle: true)
                }
                circle(c.id + "/rest", .thread, ry, L.loft * Double(its.count - 1), its.last.map { Stream(id: c.id + "." + $0.id, lane: lane + 2, writes: $0.rhythm.writes, from: $0.time.from, until: nil, length: width) }, 1, &p)
                continue
            }
            guard case let .kid(id) = row, let k = c.kids.first(where: { $0.id == id }) else { continue }
            if k.kind == .run { run(k, c, ry, y, at, t, lane, &p, edge) } else { kid(k, c, ry, y, at, t, lane + 2 * (n + 1), &p, edge, aside: aside) }
        }
        for (i, id) in place.loose.enumerated() {
            guard let k = c.kids.first(where: { $0.id == id }), i < L.loose else { continue }
            kid(k, c, y + L.under, y, at, t, lane + 2 * (count + i + 1), &p, edge, isLoose: true)
        }
    }

    /// How far something is that began when it was first seen while the page was open: 1 for all that was there before.
    private nonisolated func change(_ since: Double?, _ t: Double, _ length: Double, _ p: inout Picture) -> Double {
        guard let since, since.isFinite else { return 1 }
        // The page is laid out ahead of time in short pieces, so the last of them has to see the end of it.
        if t > since - 0.25, t < since + length + 0.05 { p.isBusy = true }
        return Pace.ease((t - since) / length)
    }

    /// An agent or a command: a thin line of its own that leaves the chat's where it began, and closes into it when it is back.
    private nonisolated func kid(_ k: PageInput.Kid, _ c: PageInput.Chat, _ y: Double, _ y0: Double, _ at: (Double) -> Double, _ t: Double, _ lane: Int, _ p: inout Picture, _ edge: (Double) -> Double, isLoose: Bool = false, isBundle: Bool = false, aside: (Double, Bool) -> (x: Double, isSteep: Bool) = { x, _ in (x, false) }) {
        let id = c.id + "." + k.id, end = origin.x + width, round = isLoose ? L.dots.loose : L.dots.agent
        let up = k.time.to == nil ? nil : change(rows.went[id], t, 0.52, &p)
        let least = L.Arc.least + 2 * L.Arc.over, ended = k.time.to.map { aside(at(max($0, k.time.from)), true) }, to = ended.map { min($0.x, end - 5 * (up ?? 0)) } ?? end
        // One that is back is an arc, and what was out only for a moment is as wide as an arc has to be.
        let from = aside(min(at(min(k.time.from, t)), to - (ended == nil ? round + 0.1 + L.Bend.wide : least)), false), x = max(origin.x, from.x)
        guard k.time.to == nil || to - x >= least else { return }
        // The line touches the open circle at its end.
        let way = Way.strand(x, y0, y, k.time.to == nil ? end - round - 0.1 : to, bend: from.isSteep || ended?.isSteep == true ? L.Bend.least : L.Bend.wide, up: up), under = edge(x)
        if k.kind == .command { p.strands.append(Strand(id: id, kind: .command, way: way, levels: [.init(from: 0, light: L.pause.light)], dot: k.time.to == nil ? .init(at: CGPoint(x: end, y: y), radius: round, light: 0.62, isOpen: true) : nil, under: under)); return }
        var s = Strand(id: id, kind: isLoose ? .thread : .agent, way: way, levels: [.init(from: 0, light: 0.44)], under: under)
        s.streams = [Stream(id: id, lane: lane, writes: k.rhythm.writes, from: k.time.from, until: k.time.to, length: way.length)]
        let grown = change(rows.came[id], t, 0.5, &p)
        if (up ?? 0) < 1, !isBundle { s.dot = .init(at: CGPoint(x: k.time.to == nil ? end : to, y: Pace.mix(y, y0, up ?? 0)), radius: round, light: (1 - (up ?? 0)) * grown, isOpen: true) }
        s.levels[0].light *= grown
        p.strands.append(s)
        guard k.time.to == nil, !isLoose else { return }
        p.beads[id] = [Beads(acts: k.acts, y: y, high: Design.Bead.agent, end: end, running: 1.6, clear: 2.9, low: max(origin.x + foldAt + 2, way.parts[0].end.x + 2), since: k.time.from, lead: 15, wide: wide)]
    }
    /// The one open circle in which many threads end, as high as they lie apart. `stream`: whose light it breathes with.
    private nonisolated func circle(_ id: String, _ kind: Strand.Kind, _ y: Double, _ high: Double, _ stream: Stream?, _ light: Double, _ p: inout Picture) {
        let end = origin.x + width
        p.strands.append(Strand(id: id, kind: kind, way: Way(parts: [.flat(from: end - 1, to: end, y: y)]), levels: [.init(from: 0, light: 0)], streams: [stream].compactMap { $0 }, dot: .init(at: CGPoint(x: end, y: y), radius: L.dots.agent, light: light, isOpen: true, high: high)))
    }

    /// An ultracode run, in its purple: one fine thread for each agent, from when it began to when it was back, those of a phase around its row. All threads of a phase
    /// leave from one line: in the first phase that of the chat, in a later one its first thread. A phase that waits has none: a line that ends early would say that somebody was back.
    private nonisolated func run(_ k: PageInput.Kid, _ c: PageInput.Chat, _ y: Double, _ y0: Double, _ at: (Double) -> Double, _ t: Double, _ lane: Int, _ p: inout Picture, _ edge: (Double) -> Double) {
        let id = c.id + "." + k.id, end = origin.x + width, all = rows.blocks[id] ?? [], bend = k.isStill ? L.Bend.wide : L.Bend.run
        func rest(_ name: String, _ way: Way, _ kind: Strand.Kind = .thread, under: Double?) { p.strands.append(Strand(id: id + "/" + name, kind: kind, way: way, levels: [.init(from: 0, light: L.stem)], under: under)) }
        for (i, b) in all.enumerated() where !b.threads.isEmpty {
            let far = change(b.moved, t, L.threads.closes, &p), stem = b.hasStem ? b.threads.last : nil
            func place(_ a: String) -> Double { lies(y + b.y(a, far)) }
            let its = k.agents.enumerated().filter { b.threads.contains($0.element.id) }, from = its.first { $0.element.id == stem }?.element.time
            // Where the stem leaves the chat's line; what leaves from it has room for its bend, also in the first seconds.
            let stemAt = from.map { min(max(origin.x, at($0.from)), end - 2 * bend) } ?? 0, high = stem.map(place) ?? y0
            func begins(_ a: PageInput.Thread) -> Double { a.id == stem ? stemAt : max(stem == nil ? origin.x : stemAt + bend, at(a.time.from)) }
            // When its own agent is back the stem stays as far as the last thread that leaves it.
            if from?.to != nil, let last = its.filter({ $0.element.id != stem }).map({ begins($0.element) }).max() {
                rest("\(i)", .strand(stemAt, y0, high, max(min(last + 0.5, end), stemAt + bend), bend: bend), .purple, under: edge(stemAt))
            }
            let out = its.filter { $0.element.time.to == nil }, ends = end - L.dots.agent - 0.1
            // What is back has no line any more.
            for (n, a) in out {
                let x = begins(a), isStem = a.id == stem, key = id + "." + a.id, born = change(rows.came[key], t, 0.4, &p), light = 0.42 * born
                let ly = place(a.id)
                if k.isStill {
                    // Nothing happens in them: no purple, no light that runs, no beads.
                    let middle = y + b.middle
                    // The first of them stays where it is until the last one has left it.
                    let joins = min(max(isStem ? its.map { begins($0.element) }.max()! + 2 : x + bend + 2, end - L.bundle.joins), end - 4)
                    var way = Way.strand(x, isStem ? y0 : high, ly, rows.joins ? joins : ends, bend: bend)
                    if rows.joins { way.parts.append(Way.bend(joins, ly, ends, middle)) }
                    p.strands.append(Strand(id: key, kind: .command, way: way, levels: rows.joins ? Self.joined(way, b.threads.count, L.bundle.light * born) : [.init(from: 0, light: L.bundle.light * born)], under: isStem ? edge(x) : high + L.thread / 2))
                    continue
                }
                let way = Way.strand(x, isStem ? y0 : high, ly, ends, bend: bend)
                // Many go down side by side: there they are quieter than in their own row.
                var s = Strand(id: key, kind: .purple, way: way, levels: [.init(from: 0, light: light * 0.5), .init(from: max(0.1, way.parts[0].length - 9), light: light)], under: stem == nil || isStem ? edge(x) : high + L.thread / 2)
                s.streams = [Stream(id: key, lane: lane + 2 * (n + 1), writes: a.rhythm.writes, from: a.time.from, until: nil, length: way.length, dense: 1.3)]
                p.strands.append(s)
                let long = a.acts.filter { ($0.to ?? .infinity) - $0.from >= Design.Bead.long }
                p.beads[id, default: []].append(Beads(acts: long, isPurple: true, y: y + b.y(a.id), was: y + b.y(a.id, 0), moved: b.moved, high: Design.Bead.thread, end: end, running: 0.5, clear: 1.5, low: max(origin.x + foldAt + 2, x + bend + 2), since: a.time.from, lead: 10, wide: wide))
            }
            // All of a bundle end in one open circle, which breathes with the one that began last.
            if let last = out.last?.element {
                let ys = out.map { place($0.element.id) }, isOne = k.isStill && rows.joins, stream = Stream(id: id + "." + last.id, lane: lane + 2 * (out.last!.offset + 1), writes: last.rhythm.writes, from: last.time.from, until: nil, length: width, dense: 1.3)
                circle(id + "/o\(i)", k.isStill ? .command : .purple, isOne ? y + b.middle : (ys.min()! + ys.max()!) / 2, isOne ? 0 : ys.max()! - ys.min()!, k.isStill ? nil : stream, k.isStill ? L.bundle.dot : 1, &p)
            }
        }
        // Before its first agent is out, the run has a line in the row of its name.
        if all.allSatisfy(\.threads.isEmpty), k.time.to == nil { let x = max(origin.x, at(min(k.time.from, t))); rest("0", .strand(x, y0, y, end - L.dots.agent - 0.1, bend: bend), under: edge(x)); circle(id + "/o0", .purple, y, 0, nil, L.bundle.dot, &p) }
    }

    /// The chats that rest: their lines end as one when the last of them did.
    private nonisolated func bundle(_ c: PageInput.Chat, _ place: Rows.Place, _ t: Double, _ p: inout Picture) {
        let end = origin.x + width, its = (c.kids.first?.agents ?? []).prefix(L.bundle.most)
        func at(_ s: Double) -> Double {
            let ago = max(0, t - s)
            return ago <= L.half ? end - away(ago) : origin.x + foldAt - (foldAt - L.least) * min(1, pow(log(ago / L.half) / log(L.longest / L.half), 0.7))
        }
        let ends = its.map { at($0.time.to ?? t) }, last = ends.max() ?? end, middle = origin.y + place.y + 0.5
        for (i, a) in its.enumerated() {
            let ly = lies(middle + Rows.Block.apart(its.count) * (Double(i) - Double(its.count - 1) / 2)), to = last - L.bundle.joins / 2, from = max(origin.x, min(at(a.time.from), to - L.least))
            let way = Way(parts: [.flat(from: min(from, to), to: to, y: ly), Way.bend(to, ly, last, middle)])
            p.strands.append(Strand(id: "\(c.id)/\(a.id)", kind: .command, way: way, levels: Self.joined(way, its.count, L.bundle.light), dot: i > 0 ? nil : .init(at: CGPoint(x: last, y: middle), radius: L.dots.agent, light: L.bundle.light)))
        }
    }
    /// Threads that come together lie over each other: each gives way there, so that their one end is no brighter than one of them.
    private nonisolated static func joined(_ way: Way, _ n: Int, _ light: Double) -> [Strand.Level] {
        func share(_ n: Double) -> Double { 1 - pow(1 - light, 1 / max(1, n)) }
        let bend = way.parts.last!.length, end = way.length
        return [.init(from: 0, light: light), .init(from: end - bend * 0.62, light: share(Double(n) / 3)), .init(from: end - bend * 0.42, light: share(Double(n)))]
    }
    /// On a screen with one pixel for a point each has a row of pixels of its own, or neighbours run into each other.
    private nonisolated func lies(_ y: Double) -> Double { scale < 2 ? y.rounded(.down) + 0.5 : y }

    /// The results of a chat on its line. Only here it is decided where they stand and which are one; how one looks and lands is `ResultMark`.
    /// `rounds`: when each began; `begins`, `end`: where the line does, `end` in the middle of its dot or ring, from which the newest keeps its distance.
    private nonisolated func results(_ c: PageInput.Chat, _ y: Double, _ t: Double, _ at: (Double) -> Double, _ rounds: [Double], _ begins: Double, _ end: Double, _ p: inout Picture) {
        typealias R = Design.Result
        var last = end - 2.7 - R.clear - R.half, out: [Picture.Result] = [], seen: Set<Int> = []
        let all = c.results.map { (at: $0.at, id: $0.id, key: $0.key, name: $0.name, isCommit: false) } + c.commits.filter { $0 >= t - L.half }.map { (at: $0, id: "commit\($0)", key: nil, name: "", isCommit: true) }
        for r in all.filter({ $0.at <= t }).sorted(by: { ($0.at, $0.id) > ($1.at, $1.id) }) {
            let isOld = r.at < t - L.half, its = at(r.at), x = min(its, last)
            guard let round = rounds.lastIndex(where: { $0 <= r.at }), x > begins + (isOld ? 3 : 0) else { continue }
            // Left of the fold a round has one for all of its own, the newest.
            if isOld, seen.count == L.rounds || !seen.insert(round).inserted { continue }
            // Many commits close together are a string of beads, and what would only make it longer is in it.
            if r.isCommit, its - x > R.apart { continue }
            last = x - R.apart
            out.append(.init(id: c.id + "@" + r.id, chat: c.id, key: r.key, name: r.name, x: x, y: y, low: begins, high: end, isOld: isOld, isCommit: r.isCommit))
        }
        p.results += out.reversed()
    }
}
