import AppKit
@testable import HubCore

// The last chats at the left.

private typealias In = PageInput
private let now = 1_766_800_000.0, P = Design.Panel.self

private func said(_ n: Int, isNew: Bool = false, opens: Bool? = true, _ words: String = "Two trains changed. The night train to Vienna leaves at 10 PM, not at 11.\nMore follows.") -> [In.Said] {
    (0 ..< n).map { In.Said(id: "s\($0)", name: "Garden \($0)", words: words, at: now - 400 * Double($0), isNew: isNew, key: "k\($0)", opens: opens) }
}
@MainActor private func aside(_ all: [In.Said], _ bar: String? = nil, broken: String? = nil) -> Aside { var p = In(now: now, said: all); p.broken = broken; return Aside(p, bar: bar) }

@MainActor private func rows() {
    for n in 0 ... 9 {
        let a = aside(said(n)); same(a.spots.map(\.key), (0 ..< min(n, 6)).map { "k\($0)" }); same(a.words.count, 3 * min(n, 6)); check(a.lit == nil)
    }
    let a = aside(said(9)), names = a.words.filter { $0.key.hasSuffix(".name") }, lines = a.words.filter { $0.key.hasSuffix(".said") }, times = a.words.filter { $0.key.hasSuffix(".time") }
    // All rows are of the same height; the first name is level with the first row at the right, and so is every second one.
    check(zip(names, names.dropFirst()).allSatisfy { $1.y - $0.y == P.chat } && zip(names, lines).allSatisfy { $1.y - $0.y == P.under })
    var p = In(now: now, chats: [In.Chat(id: "a", name: "A", rounds: [.init(from: now - 90, to: nil)])]); p.said = said(9); var r = Rows(); r.look(p) { _ in 1 }
    let first = Lines(p, rows: r, isWide: p.isWide, bar: nil).words.first { $0.key == "a/name" }!.y; same(names[0].y, first); check((2 * P.chat).truncatingRemainder(dividingBy: Design.Lines.row) == 0)
    same(times.map(\.text).prefix(3), ["just now", "6m ago", "13m ago"]); check(times.allSatisfy { $0.isRight && $0.x == P.side + P.left })
    // One line, cut at a word, and never what stands on the next one.
    check(lines.allSatisfy { $0.text.hasSuffix("…") && $0.width <= P.left && !$0.text.contains("More") }); same(aside(said(1, "\n  \nDone.\nMore")).words.last?.text, "Done.")
    // As far from the upper edge of the glass as from the lower one, also when all of them are lit in turn.
    let glass = P.windowTop ... P.height - P.edge; near(a.spots[0].frame.minY - glass.lowerBound, glass.upperBound - a.spots.last!.frame.maxY)
    // A long name leaves its time alone.
    var long = said(1); long[0].name = String(repeating: "Garden ", count: 12); let w = aside(long).words; check(w[0].text.hasSuffix("…") && w[0].x + w[0].width < w[1].x - w[1].width - 8)
    // What is broken takes the place of the last one.
    same(aside(said(9), broken: "Disk nearly full").spots.count, 5)
}

@MainActor private func lights() {
    let plain = aside(said(6))
    for i in 0 ..< 6 {
        let a = aside(said(6), "k\(i)"); same(a.lit?.key, "k\(i)"); same(a.lit?.frame, plain.spots[i].frame)
        // Nothing moves or grows: only the time gives its place to the way to Claude.
        same(a.words.filter { !$0.key.hasSuffix(".time") && !$0.key.hasSuffix(".open") }.map { [$0.x, $0.y, $0.width] }, plain.words.filter { !$0.key.hasSuffix(".time") }.map { [$0.x, $0.y, $0.width] })
        same(a.words.first { $0.key == "s\(i).open" }.map { [$0.y, $0.x] }, plain.words.first { $0.key == "s\(i).time" }.map { [$0.y, $0.x] }); check(!a.words.contains { $0.key == "s\(i).time" }); same(a.words.count, plain.words.count)
        let open = a.spots.first { $0.key == Aside.open("k\(i)") }!; check(a.lit!.frame.contains(open.frame) && open.frame.width < 60)
        same(a.words.first { $0.key == "s\(i).name" }?.tone, .one); same(a.words.filter { $0.key.hasSuffix(".name") && $0.tone == .one }.count, 1)
    }
    // Without a way there is none.
    let none = aside(said(3, opens: false), "k1"); check(none.lit != nil && !none.words.contains { $0.text == "Open" } && none.spots.count == 3 && none.words.contains { $0.key == "s1.time" })
    // What nobody has read is brighter.
    check(aside(said(2, isNew: true)).words.filter { $0.key.hasSuffix(".name") }.allSatisfy { $0.tone == .one } && plain.words.filter { $0.key.hasSuffix(".name") }.allSatisfy { $0.tone == .two })
}

@MainActor private func stops() {
    // The line is filled: the core's first sentence, and what follows it in the same paragraph.
    func filled(_ text: String) -> String { Feed.Told(id: "", chat: "", name: "", line: Hub.opening(text), text: Styled(text).text, spans: [], isCut: false, at: .now, url: nil).words }
    same(filled("Two seats are booked for Friday. The night train leaves at 10 PM.\n\nMore follows."), "Two seats are booked for Friday. The night train leaves at 10 PM."); same(filled("Done."), "Done.")
    let long = String(repeating: "word ", count: 60) + "end."; check(filled(long).hasPrefix(String(repeating: "word ", count: 40)))
    var s = Scenes.state(chats: Scenes.replies(4) + [Scenes.working]); s.earlier = Scenes.past(4)
    let f = Feed(s, [:], Scenes.clock) { _ in false }
    let told = Feed.told(s) { _ in false }; check(f.input.said.count >= 6); same(Set(f.input.said.map(\.id)).count, f.input.said.count); check(f.input.said.allSatisfy { x in told.contains { "s:" + $0.chat == x.key } }); check(zip(f.input.said, f.input.said.dropFirst()).allSatisfy { $0.at! >= $1.at! })
    for x in f.input.said {
        let stop = f.stops[x.key!], open = f.stops[Aside.open(x.key!)]
        guard case let .read(chat)? = stop?.act else { check(false, "\(x.name) cannot be read"); continue }
        check(told.contains { $0.chat == chat && $0.words == x.words && !$0.text.isEmpty })
        // The held Return and "Open" lead to the same place.
        same(open?.act, stop?.hold); check(open?.isAside ?? true); same(x.opens, open != nil)
    }
}

/// What is said or changes elsewhere takes neither the bar nor a click away; what changes under the pointer does.
@MainActor private func news() {
    typealias S = Scenes
    func works(_ id: String) -> Chat { var c = S.drawing; (c.id, c.name, c.openURL, c.agentsAtWork) = (id, "Garden \(id)", "claude://\(id)", 0); c.work?.things = []; return c }
    func done(_ id: String, _ ago: Double) -> Chat { var c = S.chat(id, "Garden \(id)", .done, ago, last: "It is done.", took: 200); c.openURL = "claude://\(id)"; return c }
    func reply(_ id: String, _ chat: String, _ ago: Double) -> Reply { Reply(id: id, chatId: chat, name: nil, at: S.ago(ago), kind: .tells, line: "Words \(id).", text: "Words \(id).", spans: [], cut: false, isRead: true, until: nil, openURL: nil, otherURL: nil) }
    func give(_ m: Model, _ chats: [Chat], _ replies: [Reply] = [], at t: Double) { var s = S.state(chats: chats); s.inbox.replies = replies; m.take(Watch.News(state: s, yesterday: [], settings: Settings(home: "/nowhere"), isFull: true)); m.refresh(at: t) }
    func open(_ chats: [Chat], _ replies: [Reply] = [], byPointer: Bool = true) -> Model {
        let m = Model(place: Place(Render.macBook), material: .blend, clock: { S.clock }); (m.canShow, m.feed) = (true, Feed.init)
        give(m, chats, replies, at: 0); m.startsFresh(); m.send(.time, at: 0)
        if byPointer { m.send(.enter, at: 1); m.send(.clickStrip, at: 1.1) } else { m.send(.shortcut, at: 1) }
        m.run(to: 3); return m
    }
    let two = [works("a"), works("b")]
    // The same chat says more: its row keeps bar, light and key, for the pointer and the arrows.
    for byPointer in [true, false] {
        let m = open(two, [reply("1", "a", 5), reply("2", "b", 9)], byPointer: byPointer)
        if byPointer { m.send(.move("s:a"), at: 3); m.send(.press("s:a"), at: 3.1) } else { m.send(.key(.down), at: 3) }
        same(m.machine.bar, "s:a"); give(m, two, [reply("3", "a", 1), reply("2", "b", 9)], at: 3.2); same(m.machine.bar, "s:a"); check(m.stage.panel.page?.input.said.first?.words == "Words 3.")
        if byPointer { m.send(.click("s:a"), at: 3.3) } else { m.send(.key(.press), at: 4); m.run(to: 4.1); m.send(.release, at: 4.1) }
        m.run(to: 5); check(m.machine.isReading); same(m.arrived.last?.text, "Words 3.")
    }
    // News at the left, a hand that rests at the right.
    var m = open(two, [reply("1", "a", 5)]); let old = m.stage.panel.page!.rows.spread!, other = old == "a" ? "b" : "a"
    m.send(.move(Feed.chat(other)), at: 3); give(m, two, [reply("2", "b", 1), reply("1", "a", 5)], at: 5); m.tap(Feed.chat(other), at: 7); m.run(to: 8); same(m.stage.panel.page?.rows.spread, other)
    // Another chat slides under the pointer: that click was not meant for it.
    m = open(two, [reply("1", "a", 5), reply("2", "b", 9)]); m.send(.move("s:a"), at: 3); give(m, two, [reply("3", "b", 1), reply("1", "a", 5)], at: 5); m.tap("s:b", at: 7); m.run(to: 8); check(!m.machine.isReading); m.send(.move("s:b"), at: 8); m.tap("s:b", at: 9); m.run(to: 10); check(m.machine.isReading)

    // One of those that rest works again or needs the user, under the pointer: it has a row at once.
    let rest = [done("q", 5), done("r", 9), done("t", 12)]
    for needs in [true, false] {
        m = open([works("a")] + rest); check(m.stage.panel.page!.input.chats.contains { $0.name == "3 quiet" })
        var q = needs ? S.permission : works("q"); (q.id, q.name, q.openURL) = ("q", "Garden q", "claude://q"); if needs { (q.runsIn, q.since) = (.background, S.clock.now) }
        give(m, [works("a"), q] + rest.dropFirst(), at: 4); m.run(to: 20)
        let page = m.stage.panel.page!; check(page.rows.chats.contains { $0.id == "q" }, "\(page.rows.chats.map(\.id))"); check(page.input.chats.contains { $0.name == "2 quiet" })
        // Seen there, it does not come again.
        m.send(.leave, at: 20); m.run(to: 30); same(m.machine.stack, [])
    }
    // Without room for a row nobody has seen it: it comes when the page is shut.
    var full = works("a"); let one = S.drawing.work!.things.first { $0.kind == .agent }!
    full.work!.things = (0 ..< 14).map { i in var t = one; (t.id, t.parent, t.name, t.startedAt, t.ended) = ("a\(i)", "a", "Lays tile \(i)", S.ago(20), nil); t.stretches = [Stretch(kind: .writing, from: S.ago(1), to: nil)]; return t }; full.agentsAtWork = 14
    m = open([full, works("b")]); var asks = S.permission; (asks.id, asks.name, asks.openURL, asks.runsIn, asks.since) = ("q", "Garden q", "claude://q", .background, S.clock.now)
    give(m, [full, works("b"), asks], at: 4); m.run(to: 20); check(!m.stage.panel.page!.rows.chats.contains { $0.id == "q" }, "there is room"); same(m.machine.stack, [])
    m.send(.leave, at: 20); m.run(to: 30); same(m.arrived.map(\.name), ["Garden q"])
}

@MainActor let leftTests: [Test] = [
    ("left: every chat has a row of the same height, as many as there is room for", { rows() }),
    ("left: the row with the bar is lit, and nothing else changes", { lights() }),
    ("left: news take a bar or a click away only where they change what lies under it, and who had no row was not seen", { news() }),
    ("left: each chat once, the newest first, with what it said and the way to it", { stops() }),
]
