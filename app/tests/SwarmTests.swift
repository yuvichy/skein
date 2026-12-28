import AppKit
@testable import HubCore

// Lines on which nothing happens lie in one dim bundle.

private typealias In = PageInput
private let now = 1_000_000.0

/// `last`: how long ago its last step ended; nil: one is running for `runs` seconds.
private func agent(_ id: String, last: Double? = nil, runs: Double = 10, from: Double = 2000) -> In.Kid {
    var k = In.Kid(id: id, kind: .agent, name: "Waters bed \(id)", time: .init(from: now - from, to: nil), step: .init(words: "Reads the plan", since: nil))
    k.acts = [.init(kind: .run, from: now - (last.map { $0 + 5 } ?? runs), to: last.map { now - $0 })]
    return k
}
private func command(_ id: String, from: Double = 300) -> In.Kid { In.Kid(id: id, kind: .command, name: "Serves the garden \(id)", time: .init(from: now - from, to: nil)) }
private func chat(_ id: String, _ kids: [In.Kid] = []) -> In.Chat { In.Chat(id: id, name: "Garden \(id)", rounds: [.init(from: now - 3000, to: nil)], step: .init(words: "Plans the beds", since: nil), kids: kids) }
private func quiet(_ id: String, _ ago: Double) -> In.Chat { In.Chat(id: id, name: "Quiet \(id)", rounds: [.init(from: now - ago - 900, to: now - ago)], isDone: true, said: "It is done.", ago: "\(Int(ago / 60))m ago") }
private func page(_ chats: [In.Chat], at t: Double = now) -> In { In(now: t, chats: chats) }
private func first(_ p: In) -> In { var s = Swarm(); return s.look(p, mayMove: true) }

@MainActor private func who() {
    check(Swarm.isStill(command("a"), now)); check(Swarm.isStill(command("a", from: 0), now))
    check(!Swarm.isStill(agent("a"), now)); check(!Swarm.isStill(agent("a", last: 179), now)); check(Swarm.isStill(agent("a", last: 180), now))
    // One step that runs on and on is no news either, but one that writes is at work, and so is one that has just begun.
    check(!Swarm.isStill(agent("a", runs: 170), now)); check(Swarm.isStill(agent("a", runs: 200), now))
    var w = agent("a", last: 900); w.rhythm.writes = [.init(from: now - 800, to: nil)]; check(!Swarm.isStill(w, now)); w.rhythm.writes[0].to = now - 500; check(Swarm.isStill(w, now))
    var new = agent("a", from: 20); new.acts = []; check(!Swarm.isStill(new, now))
    // What is over is no longer there, and a run has a bundle of its own.
    var over = command("a"); over.time.to = now; check(!Swarm.isStill(over, now)); var run = command("a"); run.kind = .run; check(!Swarm.isStill(run, now))
    // With a step it is out, and stays out for longer than a minute.
    let t = now + 100; var back = agent("a", last: 900); back.acts.append(.init(kind: .read, from: t, to: t + 1))
    for s in stride(from: 0.0, to: 175, by: 5) { check(!Swarm.isStill(back, t + s)) }
}

@MainActor private func bundles() {
    // One alone keeps its row.
    same(first(page([chat("a", [command("1"), agent("2")])])).chats[0].kids.map(\.id), ["1", "2"])
    let p = first(page([chat("a", [command("1"), agent("2"), agent("3", last: 400), command("4", from: 700)])])), its = p.chats[0].kids
    same(its.map(\.id), ["2", Swarm.id]); same(its[1].agents.map(\.id), ["1", "3", "4"]); same(its[1].name, "3 waiting"); same(its[1].time.from, now - 2000); same(its[1].step?.words, "Serves the garden 1")
    // They are counted as before: a command is no agent.
    same(Lines.agents(p.chats[0]), 2)
    same(first(page([chat("a", [command("1"), command("2")])])).chats[0].kids[0].name, "2 waiting")
    // Chats that rest: beside work, two or more, only fresh ones.
    let q = [quiet("q", 60), quiet("r", 700), quiet("s", 9000)]
    same(first(page([chat("a")] + q)).chats.map(\.id), ["a", Swarm.id, "s"]); same(first(page([chat("a")] + q)).chats[1].name, "2 quiet")
    same(first(page([chat("a"), q[0], q[2]])).chats.map(\.id), ["a", "q", "s"]); same(first(page(q)).chats.map(\.id), ["q", "r", "s"])
    // The same page twice gives the same, and without anything still nothing changes.
    let plain = page([chat("a", [agent("2")])]); same(first(plain), plain)
}

/// As it stood on the user's screen (Dec 27, 9:44 PM): five commands in the background, begun before and after five agents that are at it for two days, and another chat at work.
@MainActor private func real() {
    let names = ["Record for 25 minutes how long the kilns stand", "Bake, touched tiles and the full set", "Wait for the glaze", "Watch the kiln", "Count the tiles"]
    for began in [[13.0, 13, 9, 4, 1], [3000, 2990, 2950, 5, 1]] {
        var c = Scenes.drawing, other = Scenes.working
        let one = c.work!.things.first { $0.kind == .agent }!
        func thing(_ id: String, _ name: String, _ ago: Double) -> Thing { var t = one; (t.id, t.parent, t.name, t.startedAt, t.ended) = (id, c.id, name, Scenes.ago(ago), nil); return t }
        c.work!.things = began.enumerated().map { i, at in var t = thing("c\(i)", names[i], at); (t.kind, t.step, t.stretches) = (.command, nil, []); return t }
            + (0 ..< 5).map { i in var t = thing("a\(i)", "Lays tile \(i)", 2880 + Double(i)); t.stretches = [Stretch(kind: .writing, from: Scenes.ago(0.2), to: nil)]; return t }
        c.agentsAtWork = 5; (other.id, other.name) = ("other", "Seed list")
        let m = Model(place: Place(Render.macBook), material: .blend, clock: { Scenes.clock }); (m.canShow, m.feed) = (true, Feed.init)
        m.take(Watch.News(state: Scenes.state(chats: [c, other]), yesterday: [], settings: Settings(home: "/nowhere"), isFull: true)); m.startsFresh()
        m.send(.time, at: 0); m.send(.shortcut, at: 1); m.run(to: 3)
        guard let page = m.stage.panel.page, let its = page.rows.chats.first(where: { $0.id == c.id }) else { check(false, "no page"); return }
        same(page.rows.spread, c.id); same(Set(page.rows.chats.map(\.id)), [c.id, other.id])
        check((0 ..< 5).allSatisfy { its.rows.prefix(5).contains(.kid("a\($0)")) }, "\(its.rows)"); same(its.rows.last, .kid(Swarm.id)); same(its.rows.count { if case .kid = $0 { true } else { false } }, 6)
        let words = Lines(page.input, rows: page.rows, isWide: page.isWide, bar: nil).words
        same(words.filter { $0.text.hasSuffix(" waiting") }.map(\.text), ["5 waiting"]); same(words.filter { w in names.contains { w.text.hasPrefix($0.prefix(8)) } }.map { String($0.text.prefix(5)) }, ["Count"])
        // A click spreads the five, and another one folds them.
        m.send(.move(Feed.swarm(c.id)), at: 3); m.tap(Feed.swarm(c.id), at: 3); m.run(to: 5); let all = m.stage.panel.page!.rows.chats.first { $0.id == c.id }!.rows; check(!all.contains(.kid(Swarm.id)) && (0 ..< 5).allSatisfy { i in ["a", "c"].allSatisfy { all.contains(.kid("\($0)\(i)")) } }, "\(all)")
        m.send(.move(Feed.swarm(c.id) + ":c4"), at: 5); m.tap(Feed.swarm(c.id) + ":c4", at: 6); m.run(to: 8); same(m.stage.panel.page!.rows.chats.first { $0.id == c.id }!.rows, its.rows)
    }
}

/// Those at work come before those on which nothing happens: which chat is spread, who has a row, and where it stands.
@MainActor private func below() {
    func dealt(_ p: In, _ s: inout Swarm, _ r: inout Rows) -> Rows { let its = s.look(p, mayMove: true); r.look(its, mayMove: true, spreads: true, picks: s.picked) { _ in 1 }; return r }
    func rows(_ p: In) -> Rows { var s = Swarm(), r = Rows(); return dealt(p, &s, &r) }
    // Three that are silent are less than two that work, and so is a single one.
    same(rows(page([chat("a", [agent("1", last: 600), agent("2", last: 600), agent("3", last: 600)]), chat("b", [agent("4"), agent("5")])])).spread, "b")
    same(rows(page([chat("a", [agent("1", last: 600)]), chat("b", [agent("4")])])).spread, "b")
    // One alone stands below them, too, however new it is, and dim; no click of its own.
    let one = page([chat("a", [agent("1"), command("c", from: 5), agent("2")])]), its = rows(one); same(its.chats[0].rows, [.kid("1"), .kid("2"), .kid("c")])
    let still = first(page([chat("a", [agent("1"), agent("2", last: 600)])])), words = Lines(still, rows: rows(still), isWide: false, bar: nil).words
    same(words.filter { $0.text.hasPrefix("Waters bed") }.map(\.tone), [.works, .three])
    // On a full page the bundle goes before two agents share a row.
    for n in 1 ... 16 { for others in 0 ... 3 {
        let r = rows(page([chat("a", (0 ..< n).map { agent("\($0)") } + [command("c"), command("d")])] + (0 ..< others).map { chat("o\($0)") })).chats.first { $0.id == "a" }!.rows
        check(!r.contains(.rest) || !r.contains(.kid(Swarm.id)), "\(n) agents, \(others) others: \(r)"); if n < 6 { same(r.last, .kid(Swarm.id)); same(r.count, n + 1) }
    } }
    // Who joins the bundle leaves no empty row behind, and it stays the last one.
    var s = Swarm(), r = Rows()
    _ = dealt(page([chat("a", [command("c"), command("d"), agent("1"), agent("2")])]), &s, &r)
    same(dealt(page([chat("a", [command("c"), command("d"), agent("1", last: 600), agent("2")])]), &s, &r).chats[0].rows, [.kid("2"), .kid(Swarm.id)])
    // Beside work one that waits for its first word is among those that rest; beside one that only waits for the user all have their rows.
    var new = quiet("n", 0); (new.rounds, new.ago) = ([], "2h ago")
    let rest = first(page([chat("a"), quiet("q", 60), new])); same(rest.chats.map(\.id), ["a", Swarm.id]); same(rest.chats[1].name, "2 quiet"); check(rows(rest).chats.count == 2)
    let both = Lines(rest, rows: rows(rest), isWide: false, bar: nil).picture(at: now).strands; same(both.count { $0.id.hasPrefix(Swarm.id + "/") }, 1)
    var asks = chat("w"); asks.waits = true; same(first(page([asks, quiet("q", 60), quiet("r", 90)])).chats.map(\.id), ["w", "q", "r"])
    // The same from the core's state.
    var idle = Scenes.finished; (idle.id, idle.name, idle.state, idle.turn.startedAt, idle.turn.endedAt, idle.since, idle.work) = ("idle", "Attic", .idle, nil, nil, Scenes.ago(200), nil)
    let f = Feed(Scenes.state(chats: [Scenes.working, Scenes.finished, idle]), [:], Scenes.clock) { _ in false }; same(first(f.input).chats.last?.name, "2 quiet")
}

@MainActor private func calm() {
    var s = Swarm()
    let one = page([chat("a", [command("1"), command("2"), agent("3")])]), more = page([chat("a", [command("1"), command("2"), agent("3", last: 500), command("4")])])
    func ids(_ p: In) -> [String] { p.chats[0].kids.map(\.id) }
    same(ids(s.look(one, mayMove: false)), ["3", Swarm.id])
    // Under a pointer nobody goes in or out.
    same(ids(s.look(more, mayMove: false)), ["3", "4", Swarm.id]); same(ids(s.look(more, mayMove: true)), [Swarm.id])
    // A click spreads it, another one folds it; a chat that is picked folds it, too.
    s.take(Swarm.of("a")); same(ids(s.look(more, mayMove: false)), ["1", "2", "3", "4"]); check(s.look(more, mayMove: false).chats[0].kids.allSatisfy(\.isStill))
    s.take(Swarm.of("a")); same(ids(s.look(more, mayMove: false)), [Swarm.id])
    s.take(Swarm.of("a")); s.take("a"); same(ids(s.look(more, mayMove: false)), [Swarm.id]); same(s.picked, "a")
    // The bundle of chats: all of them have a row then, and one that is picked leaves it.
    let q = page([chat("a", [agent("1")]), quiet("q", 60), quiet("r", 90), quiet("s", 120)])
    s.take(Swarm.id); let all = s.look(q, mayMove: false); same(all.chats.map(\.id), ["a", "q", "r", "s"])
    var r = Rows(); r.look(all, spreads: true, picks: s.picked) { _ in 1 }
    same(r.chats.map(\.id), ["a", "q", "r", "s"]); same(r.chats.map(\.rows), [[.kid("1")], [], [], []])
    s.take("q"); same(s.look(q, mayMove: false).chats.map(\.id), ["a", "q", Swarm.id])
}

/// Grey and dim, equally far from each other around its row, no light that runs and no beads; with a click of its own.
@MainActor private func drawn() {
    for joins in [false, true] { for scale in [1.0, 2] { for n in 2 ... 5 {
        let p = first(page([chat("a", [agent("x")] + (0 ..< n).map { command("\($0)", from: 100 + Double($0) * 90) })] + (0 ..< n).map { quiet("q\($0)", 60 + Double($0) * 300) }))
        var r = Rows(); r.joins = joins; r.look(p, spreads: true) { _ in 1 }
        var l = Lines(p, rows: r, isWide: p.isWide, bar: nil); l.scale = scale
        let picture = l.picture(at: now), kids = picture.strands.filter { $0.id.hasPrefix("a.\(Swarm.id).") }, chats = picture.strands.filter { $0.id.hasPrefix(Swarm.id + "/") }
        // It is the last row of its chat; and the threads of chats that rest always come together.
        same(r.chats[0].rows.last, .kid(Swarm.id))
        for (its, at, joins) in [(kids, r.chats[0].at(r.chats[0].rows.count - 1), joins), (chats, r.chats[1].y, true)] {
            same(its.count, n); check(its.allSatisfy { $0.kind == .command && $0.streams.isEmpty })
            let i = joins ? 2 : 1, ys = its.map { Double($0.way.parts[$0.way.parts.count - i].end.y) }.sorted()
            // Joined, that piece is the flat one before the ends come together.
            for (a, b) in zip(ys, ys.dropFirst()) { check(abs(b - a - Design.Lines.threads.apart) < 0.01, "\(ys)") }
            check(abs((ys.first! + ys.last!) / 2 - l.origin.y - at - 0.5) <= 0.51, "\(ys) around \(at)")
            if scale == 1 { check(ys.allSatisfy { $0.rounded(.down) + 0.5 == $0 }) }
            // One open circle for all of them, as high as they lie apart where they end; chats that are over end in a small full dot.
            let dots = picture.strands.filter { $0.id.hasPrefix(its[0].id.hasPrefix("a.") ? "a." + Swarm.id : Swarm.id + "/") }.compactMap(\.dot)
            same(dots.count, 1); same(dots.first?.isOpen, its[0].id.hasPrefix("a.")); near(dots.first?.high ?? -1, joins ? 0 : ys.last! - ys.first!)
            if joins { same(Set(its.map { $0.way.end!.y }).count, 1) }
        }
        check(picture.beads["a.\(Swarm.id)"] == nil)
        check(l.words.contains { $0.text == "\(n) waiting" } && l.words.contains { $0.text == "\(n) quiet" })
    } } }
}

@MainActor private func small() {
    same(Feed.tells("cd /work/garden && make beds"), "make beds"); same(Feed.tells("cd /work/garden"), nil); same(Feed.tells("cd a; cd b; make beds"), "make beds"); same(Feed.tells("cdrecord x"), "cdrecord x"); same(Feed.tells(""), nil)
    // On the left a chat stands once, with its newest words.
    var s = Scenes.state(chats: [Scenes.finished])
    func reply(_ id: String, _ ago: Double, _ text: String) -> Reply { Reply(id: id, chatId: Scenes.finished.id, name: "Train times", at: Scenes.ago(ago), kind: .tells, line: text, text: text, spans: [], cut: false, isRead: true, until: nil, openURL: nil, otherURL: nil) }
    s.inbox.replies = [reply("old", 9, "The first words."), reply("new", 2, "The last words.")]
    same(Feed(s, [:], Scenes.clock) { _ in true }.input.said.map(\.words), ["The last words."])
}

@MainActor let swarmTests: [Test] = [
    ("swarm: who lies in it", { who() }),
    ("swarm: two or more lie in one, a single one keeps its row", { bundles() }),
    ("swarm: five commands that wait are one row below the agents", { real() }),
    ("swarm: those at work come before it", { below() }),
    ("swarm: it is dealt only while nobody points, and a click spreads and folds it", { calm() }),
    ("swarm: grey threads, equally far from each other, around its row", { drawn() }),
    ("swarm: a step says something, and a chat stands once at the left", { small() }),
]
