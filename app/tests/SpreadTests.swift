import AppKit
@testable import HubCore

// The most active chat is spread out, and what is over stands beside it only while it is fresh and there is room.
// expanded version of the most active/prevalent thing. and i should be able to see it on hover anyways", then "actually on click").

private typealias S = Scenes
private typealias In = PageInput
private let now = 1_000_000.0

private func step(_ ago: Double, _ long: Double?, _ text: String?, failed: Bool = false) -> In.Act { In.Act(kind: .run, from: now - ago, to: long.map { now - ago + $0 }, failed: failed, text: text) }
private func steps(_ n: Int) -> [In.Act] { (0 ..< n).map { step(Double(n - $0) * 40, $0 == n - 1 ? nil : 20, "Digs bed \($0)") } }
private func agent(_ id: String) -> In.Kid { In.Kid(id: id, kind: .agent, name: "Waters bed \(id)", time: .init(from: now - 300, to: nil), step: .init(words: "Reads the plan", since: nil)) }
private func chat(_ id: String, agents: Int = 0, _ acts: [In.Act] = []) -> In.Chat {
    In.Chat(id: id, name: "Garden \(id)", rounds: [.init(from: now - 1200, to: nil)], step: .init(words: "Plans the spring beds", since: nil), acts: acts, kids: (0 ..< agents).map { agent("\($0)") })
}
private func quiet(_ id: String, _ ago: Double, _ said: String = "It is done.", _ acts: [In.Act] = []) -> In.Chat {
    In.Chat(id: id, name: "Quiet \(id)", rounds: [.init(from: now - ago - 900, to: now - ago)], isDone: true, said: said, ago: "\(Int(ago / 60))m ago", acts: acts)
}
private func page(_ chats: [In.Chat]) -> In { In(now: now, chats: chats) }
@MainActor private func look(_ r: inout Rows, _ p: In, picks: String? = nil, mayMove: Bool = false) { r.look(p, mayMove: mayMove, spreads: true, picks: picks) { Lines.said($0, p, isWide: p.isWide) } }
@MainActor private func rows(_ p: In, picks: String? = nil) -> Rows { var r = Rows(); look(&r, p, picks: picks); return r }
@MainActor private func words(_ p: In, _ r: Rows) -> [Word] { Lines(p, rows: r, isWide: p.isWide, bar: nil).words }
private func text(_ w: [Word], _ key: String) -> String? { w.first { $0.key == key }?.text }

@MainActor private func choice() {
    // Most agents first, then most steps in the last five minutes, then the first.
    same(Rows.mostActive(page([chat("a", agents: 1, steps(8)), chat("b", agents: 3)])), "b")
    same(Rows.mostActive(page([chat("a", steps(2)), chat("b", steps(5))])), "b")
    same(Rows.mostActive(page([chat("a", [step(900, 1, "x"), step(800, 1, "x")]), chat("b", [step(100, 1, "x")])])), "b")
    same(Rows.mostActive(page([chat("a"), chat("b")])), "a")
    // One that waits for the user does nothing, but it is not over either.
    var w = chat("w", agents: 5); w.waits = true
    same(Rows.mostActive(page([w, chat("a")])), "a"); same(Rows.mostActive(page([w, quiet("q", 60)])), "w")
    same(Rows.mostActive(page([quiet("q", 60), quiet("r", 90)])), "q"); same(Rows.mostActive(page([])), nil)
    // It stays while the page is open, whatever the others do, and goes to another only when it is over and nobody points.
    var r = rows(page([chat("a", agents: 2), chat("b")]))
    look(&r, page([chat("a"), chat("b", agents: 4)]), mayMove: true); same(r.spread, "a")
    look(&r, page([chat("b", agents: 4), quiet("a", 1)])); same(r.spread, "a")
    look(&r, page([chat("b", agents: 4), quiet("a", 1)]), mayMove: true); same(r.spread, "b")
    // What the user picked goes before all, as long as it is there.
    look(&r, page([chat("b", agents: 4), chat("c")]), picks: "c"); same(r.spread, "c")
    same(rows(page([chat("b")]), picks: "gone").spread, "b")
}

@MainActor private func shape() {
    // Every agent has a row, in every chat, above them what the chat did itself, by turns.
    let p = page([chat("a", agents: 2, steps(3)), chat("b", agents: 4, steps(6))]), r = rows(p)
    same(r.chats.map(\.id), ["a", "b"]); same(r.chats[0].rows, [.step(0), .step(1), .kid("0"), .kid("1")]); same(r.chats[1].rows, [.step(0), .step(1)] + (0 ..< 4).map { .kid("\($0)") })
    // Where they find none a chat says how many it has.
    let full = page([chat("a", agents: 2, steps(3)), chat("b", agents: 14, steps(6))]), many = rows(full), w = words(full, many)
    same(many.chats[0].rows, []); check(w.contains { $0.key.hasPrefix("a") && $0.text == "2 agents" }); check(!w.contains { $0.text == "14 agents" })
    // Without agents its last steps, the newest first, each with its time.
    let own = page([chat("a", steps(12))]), its = rows(own), all = words(own, its), did = own.chats[0].steps
    same(did.count, In.Chat.mostSteps); same(did.first?.act.text, "Digs bed 11")
    same(its.chats[0].rows, (0 ..< 3).map(Rows.Row.step))
    let shown = did.map { d in all.first { $0.key == d.id + "/step" }! }
    same(shown.map(\.text), (9 ..< 12).reversed().map { "Digs bed \($0)" }); same(shown.map(\.y), shown.map(\.y).sorted())
    same(text(all, did[0].id + "/time"), "0:40"); same(text(all, did[1].id + "/time"), "0:20")
    // Its times stand with the others, and what it does right now is not said twice.
    let right = all.first { $0.key == "a/time" }!.x; check(did.allSatisfy { d in all.first { $0.key == d.id + "/time" }?.x == right })
    var twice = own; twice.chats[0].step = .init(words: "Digs bed 11", since: nil); same(twice.chats[0].steps.first?.act.text, "Digs bed 10")
    // Two that begin in the same moment are two.
    same(Set(page([chat("a", [step(9, 1, "x"), step(9, 1, "x"), step(9, 1, "y")])]).chats[0].steps.map(\.id)).count, 3)
    check(text(words(page([chat("a", [step(50, 3, "Counts", failed: true)])]), rows(page([chat("a", [step(50, 3, "Counts", failed: true)])]))), page([chat("a", [step(50, 3, "Counts", failed: true)])]).chats[0].steps[0].id + "/failed") == "failed")
}

@MainActor private func over() {
    // Beside work only what ended within the hour, and never where the one that is spread out lacks a row.
    same(rows(page([chat("a"), quiet("new", 600), quiet("old", 3700), quiet("days", 90_000)])).chats.map(\.id), ["a", "new"])
    for n in 0 ... 14 { for s in [0, 3, 8] {
        let p = page([chat("a", agents: n, steps(s))] + (0 ..< 6).map { quiet("q\($0)", 60 + Double($0)) }), r = rows(p)
        let has = r.chats[0].rows.count, wants = n + p.chats[0].steps.count
        // Only one row for those that are over comes before the last of its own steps.
        if has < wants { check(r.chats.count <= 2, "\(n) agents, \(s) steps") }
        let last = r.chats.last!; check(last.y + last.high <= Design.Lines.bottom + Design.Lines.row, "\(n) agents, \(s) steps: \(last.y + last.high)")
    } }
    // One that waits for the user is not at work: the page is as full as without it.
    var asks = chat("w"); asks.waits = true
    let old = (0 ..< 10).map { quiet("o\($0)", 90_000 * Double($0 + 1)) }, dry = rows(page([asks] + old)); same(dry.spread, "w"); same(dry.chats.first?.id, "w"); check(dry.chats.count >= rows(page(old)).chats.count - 1, "\(dry.chats.count) rows")
    // Nothing at work: they fill the page, and the newest says what came of it and what it did.
    let long = "The shelf is drawn in three views. Each board is of oak and carries thirteen books. The cut list has nine boards, and the wall needs four screws, and so on and on."
    let p = page([quiet("a", 120, long, [step(300, 5, "Cuts the boards"), step(280, 4, "Counts them")]), quiet("b", 9000, long), quiet("c", 90_000), quiet("d", 200_000)]), r = rows(p), w = words(p, r)
    same(r.chats.map(\.id), ["a", "b", "c", "d"]); same(r.chats[0].lines, 3); same(r.chats[0].rows, [.step(0), .step(1)]); same(r.chats[1].lines, 1)
    let ys = w.filter { $0.key.hasPrefix("a/") || $0.key.hasPrefix("@a@") }.map(\.y); check(Set(ys).count == 5, "\(Set(ys))")
    let next = w.first { $0.key == "b/name" }!; check(ys.allSatisfy { $0 < next.y - 16 })
    // One of them can be spread instead, also the last.
    same(rows(p, picks: "d").chats.map(\.id), ["a", "b", "c", "d"]); same(rows(p, picks: "d").chats[0].rows, [])
}

private func command(_ id: String, _ from: Double, to: Double? = nil) -> In.Kid { In.Kid(id: id, kind: .command, name: "Runs the pump \(id)", time: .init(from: now - from, to: to.map { now - $0 })) }
private func isStep(_ r: Rows.Row) -> Bool { if case .step = r { true } else { false } }
/// As in the app: what lies still is in its bundle.
@MainActor private func dealt(_ p: In) -> (In, Rows) { var s = Swarm(); let p = s.look(p, mayMove: true); return (p, rows(p)) }

/// "that top one clearly doesnt need that much room".
@MainActor private func holes() {
    // A command that ended has no row, also where many are free; an agent that is back stands below those at work, and has none where it is full.
    var a = chat("a", agents: 2, steps(8)); let gone = (0 ..< 4).map { command("g\($0)", 200 + Double($0), to: 100) }
    a.kids = gone + a.kids + [agent("back")]; a.kids[6].time = .init(from: now - 50, to: now - 20)
    var r = rows(page([a])).chats[0].rows
    same(r.filter { !isStep($0) }, [.kid("0"), .kid("1"), .kid("back")])
    for others in 0 ... 3 { for n in 2 ... 16 {
        a.kids = gone + (0 ..< n).map { agent("\($0)") } + [a.kids.last!]
        let p = page([a] + (0 ..< others).map { chat("o\($0)", steps(8)) }), all = rows(p); r = all.chats[0].rows
        check(!r.contains { if case let .kid(id) = $0 { id.hasPrefix("g") } else { false } }, "\(n) agents: \(r)")
        if r.contains(.kid("back")) { same(r.last, .kid("back")); check(all.chats.dropFirst().allSatisfy { $0.rows.count == 3 }, "\(n) agents, \(others) others: the one that is back before what others did") }
    } }
    // No row is empty at the left, and none is left out: in every row of every chat words begin where the names do, and the page ends before the scale.
    for others in 0 ... 3 { for n in 0 ... 15 { for waiting in [0, 1, 4] {
        var b = chat("a", agents: n, steps(8)); b.kids += gone + (0 ..< waiting).map { command("w\($0)", 300 + Double($0)) }
        let (p, all) = dealt(page([b] + (0 ..< others).map { chat("o\($0)", agents: $0, steps(5)) } + [quiet("q", 60), quiet("r", 90)])), its = Lines(p, rows: all, isWide: p.isWide, bar: nil), w = its.words, x = w.first { $0.key == "a/name" }!.x
        for c in all.chats { for i in 0 ..< c.lines + c.rows.count {
            let y = its.origin.y + c.y + Design.Lines.row * Double(i) - Design.Lines.up
            check(w.contains { $0.x == x && abs($0.y - y) < 0.01 && !$0.text.isEmpty }, "\(n) agents, \(waiting) waiting, \(others) others: row \(i) of \(c.id) is empty at the left")
        } }
        for (c, d) in zip(all.chats, all.chats.dropFirst()) { check(d.y - c.y - c.high <= 13.01, "\(d.y - c.y - c.high) points between \(c.id) and \(d.id)") }
        check(all.chats.last!.y + all.chats.last!.high <= Design.Lines.bottom + Design.Lines.row)
    } } }
}

/// Rows go to all that work: first to who is at work, then to what each did.
@MainActor private func shared() {
    // What the other chat did has rows, too, also when it is not the one that is spread out, and a click gives the first choice.
    let p = page([chat("a", agents: 2, steps(8)), chat("b", steps(8))]), r = rows(p); same(r.spread, "a")
    check(r.chats[1].rows.count >= 3 && r.chats[0].rows.count { isStep($0) } >= 3, "\(r.chats.map(\.rows))")
    for n in 0 ... 15 { for m in 0 ... 6 {
        let r = rows(page([chat("a", agents: n, steps(8)), chat("b", agents: m, steps(8))]), picks: "a"), steps = r.chats.map { $0.rows.count { isStep($0) } }, out = r.chats.map { c in c.rows.count { !isStep($0) } }
        // Nobody at work goes without a row while a step has one, and none has old steps in many rows while another has none at all.
        if out != [n, m] { same(steps, [0, 0]) }
        if steps[0] > 1 { check(r.chats[1].rows.count > 0, "\(n) and \(m) agents: \(r.chats.map(\.rows))") }
        // The one that was picked has the first choice.
        if out[0] < n { same(out[1], 0) }
    } }
    // Beside its agents a few steps, and never what was before its present turn.
    same(rows(page([chat("a", agents: 1, steps(8))])).chats[0].rows, (0 ..< 3).map(Rows.Row.step) + [.kid("0")])
    for n in 5 ... 8 { let r = rows(page([chat("a", agents: n, steps(8)), quiet("q", 60)])); check(r.chats[0].rows.count { isStep($0) } == min(3, 11 - n) || r.chats.last?.id == "q", "\(n): \(r.chats.map(\.rows))") }
    var late = chat("a", steps(8)); late.rounds = [.init(from: now - 1200, to: now - 150), .init(from: now - 130, to: nil)]
    same(late.steps.map(\.act.text), ["Digs bed 7", "Digs bed 6", "Digs bed 5"])
}

/// What a chat did itself is told at a glance from who works for it: dimmer, and an arc that is back in the chat's line. "want things to recconect back to main line or to be active".
@MainActor private func arcs() {
    typealias A = Design.Lines.Arc
    for agents in [0, 2] { for apart in [0.5, 2, 40, 300, 700] { for isDone in [false, true] {
        let acts = (0 ..< 8).map { step(Double(8 - $0) * apart, apart * 0.6, "Digs bed \($0)") }
        var c = chat("a", agents: isDone ? 0 : agents, acts); c.rounds[0].from = now - 7000; if isDone { c.isDone = true; c.rounds[0].to = now - 0.4 * apart }
        let p = page([c]), r = rows(p), l = Lines(p, rows: r, isWide: p.isWide, bar: nil), its = c.steps.prefix(r.chats[0].rows.count { isStep($0) }), picture = l.picture(at: now), w = l.words
        let end = picture.rings.first.map { Double($0.at.x) } ?? l.origin.x + l.width, line = l.origin.y + r.chats[0].y + 0.5, x = w.first { $0.key == "a/name" }!.x, what = "\(agents) agents, \(apart) apart, \(isDone ? "over" : "at work")"
        // Every row has its arc and every arc its row: none hangs beside nothing.
        same(picture.strands.count { $0.id.contains("@") }, its.count); check(isDone || apart > 600 || its.count == 3, what)
        var right = end - A.ends
        for (n, s) in its.enumerated() {
            let word = w.first { $0.key == s.id + "/step" }!; same(word.x, x); same(word.tone, .three)
            guard let strand = picture.strands.first(where: { $0.id.hasPrefix("a" + s.id) }), strand.way.parts.count == 3, case let .flat(from, to, y) = strand.way.parts[1] else { check(false, "\(what): step \(n) has no arc"); continue }
            let a = strand.way.parts[0].start, b = strand.way.end!, long = l.away(now - s.act.from) - l.away(now - s.act.to!)
            near(a.y, line); near(b.y, line); near(y, l.origin.y + r.chats[0].at(n) + 0.5); check(strand.dot == nil, what)
            // Wide enough to be read, and no wider than it took.
            let wide = b.x - a.x - 2 * A.over; check(wide >= A.least - 0.01 && wide <= max(A.least, long) + 0.01 && to >= from, "\(what): \(wide) wide")
            // In their order, side by side, never past the end, and both bends the same.
            check(b.x - A.over <= right + 0.01 && a.x + A.over >= l.origin.x + l.foldAt - 0.01, "\(what): ends at \(b.x), the next begins at \(right)"); right = a.x + A.over
            // Where two meet they still lie in the chat's line.
            check(strand.way.parts[0].points.filter { $0.at.x <= a.x + A.over }.allSatisfy { $0.at.y - line < Design.Lines.pause.thick / 2 }, what)
            for (p, q) in zip(strand.way.parts[0].points, strand.way.parts[2].points.reversed()) { near(p.at.y, q.at.y, 0.01); near(p.at.x - a.x, b.x - q.at.x, 0.01) }
        }
        if !isDone, agents > 0 { let name = w.first { $0.key == "a:.0/name" }!; same(name.tone, .works); same(name.face, .page); check(Tone.works.strength - Tone.three.strength >= 0.2 && Tone.works.isWhite) }
    } } }
}

/// Lines go back to the edge, come back or run on to now, and an open circle is what runs beside a chat's own line.
@MainActor private func whole() {
    var a = chat("a", agents: 2, steps(8)), young = chat("y"), waits = chat("w"), rest = chat("r")
    a.kids += [command("c", 700), command("d", 500), agent("back")]; a.kids[4].time = .init(from: now - 400, to: now - 200)
    young.rounds[0].from = now - 20; waits.waits = true; waits.rounds[0].to = now - 60; rest.kids = (0 ..< 9).map { agent("\($0)") }
    var run = agent("u"); run.kind = .run; run.agents = (0 ..< 6).map { In.Thread(id: "t\($0)", time: .init(from: now - 200 - Double($0), to: $0 == 5 ? now - 40 : nil)) }
    var has = chat("u"); has.kids = [run]
    for (n, all) in [[a], [a, young, waits], [has, young], [rest, chat("p", agents: 8), young], [quiet("q", 60), quiet("s", 9000), quiet("t", 200_000)], [a, quiet("q", 60), quiet("s", 700)]].enumerated() {
        let (p, r) = dealt(page(all)), l = Lines(p, rows: r, isWide: p.isWide, bar: nil), picture = l.picture(at: now), end = l.origin.x + l.width, lines = Set(r.chats.map { l.origin.y + $0.y + 0.5 })
        for c in r.chats where c.id != Swarm.id { check(picture.strands.contains { ($0.id == c.id || $0.id.hasPrefix(c.id + "/")) && abs($0.way.parts[0].start.x - l.origin.x) < 0.01 && abs($0.way.parts[0].start.y - l.origin.y - c.y - 0.5) < 0.01 }, "\(n): \(c.id) begins in the middle") }
        let dots = picture.strands.compactMap(\.dot) + picture.rings.map { Strand.Dot(at: $0.at, radius: 0) }
        for s in picture.strands {
            let to = s.way.end!, isBack = lines.contains { abs($0 - to.y) < 0.01 }
            check(isBack || dots.contains { abs($0.at.x - to.x) <= 2.2 && abs($0.at.y - to.y) <= $0.high / 2 + 0.1 } || picture.strands.contains { o in o.id != s.id && o.way.parts.contains { abs($0.start.y - to.y) < 0.1 && $0.start.x <= to.x + 0.6 && $0.end.x >= to.x - 0.6 } }, "\(n): \(s.id) ends in the air at \(end - to.x) before now")
            if let d = s.dot, !s.id.hasPrefix(Swarm.id) { same(d.isOpen, s.kind != .chat); near(d.at.x, end) }
            // The line touches its circle and does not run into it.
            if let d = s.dot, d.isOpen, s.way.parts.count > 1 { check(to.x <= d.at.x - d.radius && to.x > d.at.x - d.radius - 0.5, "\(n): \(s.id) ends at \(d.at.x - to.x)") }
        }
    }
    // "can you ensure that there are no edges on this": on no line does the direction leap, neither within a bend nor where it meets the level parts, however deep it goes.
    let bends = [3.0, 6, 11, 12, 13, 16, 18, 36, 54, 90, 180].flatMap { h in [Way.strand(0, 0, h, 60), .strand(0, 0, h, 60, bend: Design.Lines.Bend.run), .strand(0, 0, h, 22.8, up: 1), .strand(0, 0, h, 80, up: 0.4), .strand(0, h, 0, 50)] } + [Way(parts: [.flat(from: 0, to: 20, y: 0), Way.bend(20, 0, 104, 6)])]
    for w in bends {
        var at: [CGPoint] = []
        for p in w.parts.flatMap(\.points).map(\.at) where at.isEmpty || hypot(p.x - at.last!.x, p.y - at.last!.y) > 1e-6 { at.append(p) }
        var pieces: [(long: Double, angle: Double)] = [], bent: [Double] = []
        for (a, b) in zip(at, at.dropFirst()) { pieces.append((Double(hypot(b.x - a.x, b.y - a.y)), Double(atan2(b.y - a.y, b.x - a.x)))) }
        // How much it turns over half a point, and how much that changes from one piece to the next.
        for (a, b) in zip(pieces, pieces.dropFirst()) { let long: Double = (min(a.long, 2) + min(b.long, 2)) / 2; bent.append((b.angle - a.angle) / long * 90 / .pi) }
        let most: Double = bent.map(abs).max()!, leaps: Double = zip([0] + bent, bent + [0]).map { abs($1 - $0) }.max()!
        check(most < 8.5 && leaps < 3, "\(at.last!) deep: turns by \(most) degrees, and that leaps by \(leaps)")
    }
    // Beside the arcs of steps an agent goes down, and comes back, between two of them and not through one.
    for from in stride(from: 6.0, through: 600, by: 9) { for to in [nil, 2.0, 30, 90, 200] where to == nil || to! < from {
        var c = chat("a", agents: 1, (0 ..< 6).map { step(Double(6 - $0) * 12, 5, "Digs bed \($0)") }); c.kids[0].time = .init(from: now - from, to: to.map { now - $0 })
        let p = page([c]), l = Lines(p, rows: rows(p), isWide: false, bar: nil), all = l.picture(at: now).strands, arcs = all.filter { $0.id.contains("@") }
        guard let its = all.first(where: { $0.id == "a.0" }) else { continue }
        for (n, a) in arcs.enumerated() { for part in its.way.parts { for q in part.points where q.at.y > its.way.parts[0].start.y + 3 && q.at.y < a.way.parts[1].start.y {
            let lefts = a.way.parts[0].points, rights = a.way.parts[2].points
            func x(_ all: [(at: CGPoint, far: Double)]) -> Double { all.min { abs($0.at.y - q.at.y) < abs($1.at.y - q.at.y) }!.at.x }
            check(q.at.x < x(lefts) - 0.4 || q.at.x > x(rights) + 0.4, "from \(from) to \(to ?? 0): through arc \(n) at \(q.at)")
        } } }
    } }
    // Every bead of an agent lies on its line, whenever that began: none hangs beside the bend.
    for ago in stride(from: 5.0, through: 4000, by: 37) {
        var c = chat("a", agents: 1); c.rounds[0].from = now - 5000; c.kids[0].time.from = now - ago; c.kids[0].acts = (0 ..< 60).map { step(Double(60 - $0) * ago / 60, ago / 90, nil) }
        let p = page([c]), l = Lines(p, rows: rows(p), isWide: false, bar: nil), picture = l.picture(at: now), from = picture.strands.first { $0.id == "a.0" }!.way.parts[1].start.x
        for b in picture.beads["a.0"]![0].at(now) where b.high > 0 { check(b.from >= from, "begun \(ago) s ago: a bead at \(b.from - from) before its line") }
    }
}

/// Under a pointer no row moves, whoever is through; when nobody points it goes.
@MainActor private func calm() {
    func with(_ gone: Bool, back: Bool = false) -> In {
        var a = chat("a", agents: 2, steps(4)); a.kids += [command("c", 200, to: gone ? 1 : nil)]; if back { a.kids[1].time.to = now - 1 }
        return page([a, chat("b", agents: 1, steps(4))])
    }
    var r = rows(with(false)); let first = r; check(first.chats[0].rows.contains(.kid("c")))
    look(&r, with(true)); same(r.chats, first.chats); look(&r, with(true, back: true)); same(r.chats, first.chats)
    look(&r, with(true, back: true), mayMove: true); same(r.chats, rows(with(true, back: true)).chats); check(!r.chats[0].rows.contains(.kid("c")))
    // Dealt once, and not at every look; one that comes under the pointer takes the row of the one that is over.
    let after = r; look(&r, with(true, back: true), mayMove: true); same(r, after)
    // A second later the same rows are the same, or the page would be drawn anew each time.
    var later = with(true, back: true); later.now += 1; look(&r, later, mayMove: true); same(r, after)
    r = rows(with(false)); var new = with(true); new.chats[0].kids.append(agent("new")); look(&r, new)
    same(r.chats[0].rows, first.chats[0].rows.map { $0 == .kid("c") ? .kid("new") : $0 }); same(r.chats.map(\.y), first.chats.map(\.y))
    // A click moves them, also under the pointer.
    r = rows(page([chat("a", agents: 8, steps(8)), chat("b", steps(8))])); let few = r.chats[1].rows.count
    look(&r, page([chat("a", agents: 8, steps(8)), chat("b", steps(8))]), picks: "b"); same(r.spread, "b"); check(r.chats[1].rows.count > few || few == 3, "\(few)")
}

/// A click, and Enter, spreads; a held one and "Open Claude" lead to Claude.
@MainActor private func click() {
    func state(_ working: Int = 3) -> HubState {
        S.state(chats: (0 ..< 3).map { i in var c = S.drawing; (c.id, c.name, c.agentsAtWork, c.openURL) = ("w\(i)", "Garden \(i)", 0, "claude://w\(i)"); c.work?.things = []; if i >= working { (c.state, c.turn.endedAt) = (.done, S.ago(1)) }; return c })
    }
    let m = Model(place: Place(Render.macBook), material: .blend, clock: { S.clock })
    (m.canShow, m.feed) = (true, Feed.init)
    m.take(Watch.News(state: state(), yesterday: [], settings: Settings(home: "/nowhere"), isFull: true)); m.startsFresh()
    var went: [String] = []
    m.go = { went.append($0) }
    m.send(.time, at: 0); m.send(.shortcut, at: 1); m.run(to: 3)
    func spread() -> String? { m.stage.panel.page?.rows.spread }
    func stop(_ key: String) -> Stop? { m.words?.layout.spots.first { $0.stop.key == key }?.stop }
    same(spread(), "w0"); same(stop(Feed.open)?.act, .open("claude://w0"))
    same(stop(Feed.chat("w1"))?.act, .spread("w1")); same(stop(Feed.chat("w1"))?.hold, .open("claude://w1"))
    let places = m.stage.panel.page!.rows.chats.map(\.id)
    m.send(.move(Feed.chat("w1")), at: 3); m.tap(Feed.chat("w1"), at: 3); m.refresh(at: 3)
    same(spread(), "w1"); same(m.machine.sheet, .hub); same(went, []); same(stop(Feed.open)?.act, .open("claude://w1")); same(m.stage.panel.page!.rows.chats.map(\.id), places)
    // It holds while the page is open, also when news come or a reply is read on the way; the next opening chooses anew.
    m.take(Watch.News(state: state(), yesterday: [], settings: Settings(home: "/nowhere"), isFull: true)); m.refresh(at: 4); same(spread(), "w1")
    m.send(.clickElsewhere, at: 5); m.run(to: 7); m.send(.shortcut, at: 8); m.run(to: 10); same(spread(), "w0")
    m.send(.move(Feed.chat("w1")), at: 10); m.tap(Feed.chat("w1"), at: 10); m.refresh(at: 10); same(spread(), "w1")
    m.send(.move(Feed.open), at: 11); m.tap(Feed.open, at: 11); same(went, ["claude://w1"]); m.run(to: 12)
    m.take(Watch.News(state: state(1), yesterday: [], settings: Settings(home: "/nowhere"), isFull: true)); m.refresh(at: 12)
    if m.machine.isOpen { m.send(.clickElsewhere, at: 12) }
    m.run(to: 14); m.send(.shortcut, at: 15); m.run(to: 17); same(spread(), "w0")
}

/// All glide in one movement, and none passes over another: neither at a click nor when a step comes.
@MainActor private func glide() {
    func places(_ p: In, _ r: Rows) -> [Rows.Place] { PanelPage(input: p, rows: r, bar: nil).places }
    let a = chat("a", steps(2)), b = chat("b", agents: 3, steps(5)), c = quiet("c", 100)
    var p = page([a, b, c])
    let one = rows(p, picks: "a")
    // On a full page a click gives the rows to another chat, and the ones below it make room.
    let full = page([chat("a", agents: 4, steps(4)), chat("b", agents: 9, steps(6)), chat("c", agents: 3, steps(4))])
    for x in ["a", "b", "c"] { for y in ["a", "b", "c"] where x != y {
        let old = places(full, rows(full, picks: x)), m = Moves(from: Dictionary(uniqueKeysWithValues: old.map { ($0.id, (y: $0.y, isQuiet: false)) }), to: places(full, rows(full, picks: y)), at: 0)
        same(m.hops, []); check(m.shifts["b"] != nil && m.shifts["c"] != nil, "\(x) to \(y): \(m.shifts)")
    } }
    let old = places(p, one)
    p.chats[0].acts[1].to = now; p.chats[0].acts.append(step(0, nil, "Sows"))
    var r = one; look(&r, p, picks: "a")
    let m = Moves(from: Dictionary(uniqueKeysWithValues: old.map { ($0.id, (y: $0.y, isQuiet: false)) }), to: places(p, r), at: 0)
    // A step that comes while one looks moves only the step before it, by one row; every chat stands still.
    same(m.hops, []); same(Array(m.shifts.values), [Design.Lines.row]); check(m.shifts.keys.allSatisfy { $0.hasPrefix("@a@") }, "\(m.shifts)")
}

@MainActor private func said() {
    for s in ["Bypass permissions", "bypass permissions on", "idle — send a prompt to start", "Idle, send a prompt"] { same(Feed.tells(s), nil) }
    for s in ["Reads about bypass roads", "Bypass permissions are explained in the notes", "Idle hands"] { same(Feed.tells(s), s) }
    // A phrase uses its room, but ends in no word that points on.
    let text = "Wait for the last drawing of the wall"
    same(Phrase.fit(text, Type.width("Wait for the last…", .page) + 1), "Wait for the last…"); same(Phrase.fit(text, Type.width("Wait for the…", .page) + 1), "Wait…")
    same(Phrase.fit("Four books are ordered, one is on its way", Type.width("Four books are ordered, one…", .page)), "Four books are ordered…")
}

@MainActor let spreadTests: [Test] = [
    ("spread: the most active chat, and it stays", { choice() }),
    ("spread: a row for each agent and each step, in every chat at work", { shape() }),
    ("spread: no row is empty, and what is over has none", { holes() }),
    ("spread: rows are shared among all chats at work", { shared() }),
    ("spread: a step is told from an agent, and its thread comes back", { arcs() }),
    ("spread: every line goes back, comes back, or runs into its circle", { whole() }),
    ("spread: under a pointer no row goes, else what is over does", { calm() }),
    ("spread: what is over stands there only while it is fresh and there is room", { over() }),
    ("spread: a click spreads another one, and Claude opens the one that is spread", { click() }),
    ("spread: all rows glide in one movement", { glide() }),
    ("spread: words use their room, and say something to a stranger", { said() }),
]
