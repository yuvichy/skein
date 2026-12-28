import AppKit
@testable import HubCore

private typealias In = PageInput
private let now = 1_000_000.0
private func agent(_ id: String, _ from: Double, to: Double? = nil, _ name: String = "Waters the beds", step: String? = "Reading plants.txt", since: Double? = nil, failed: Int? = nil) -> In.Kid {
    In.Kid(id: id, name: name, time: .init(from: now - from, to: to.map { now - $0 }), step: step.map { .init(words: $0, since: since.map { now - $0 }) }, failed: failed, rhythm: .init(writes: [.init(from: now - 3, to: nil)]))
}
private func run(_ id: String, _ agents: Int, _ from: Double = 600) -> In.Kid {
    var k = In.Kid(id: id, kind: .run, name: "read-and-rank", time: .init(from: now - from, to: nil))
    k.phases = [.init(name: "Search", done: 2, all: max(16, agents), hasBegun: true), .init(name: "Rank", done: 0, all: nil, hasBegun: false)]
    k.agents = (0 ..< agents).map { .init(id: "\($0)", time: .init(from: now - from + Double($0) * 5, to: $0 % 5 == 4 ? now - from + Double($0) * 5 + 60 : nil), rhythm: .init(writes: [.init(from: now - 20, to: nil)]), after: nil) }
    return k
}
private func chat(_ id: String, _ from: Double = 1200, kids: [In.Kid] = [], name: String? = nil) -> In.Chat {
    In.Chat(id: id, name: name ?? "Garden \(id)", rounds: [.init(from: now - from, to: nil)], step: .init(words: "Plans the spring beds", since: nil), memory: 241_000, whole: 370_000, rhythm: .init(writes: [.init(from: now - 9, to: nil)]), kids: kids)
}
private func page(_ chats: [In.Chat], said: [In.Said] = []) -> In {
    In(now: now, done: 4, limit: .init(name: "Week", used: 59, then: "gone by Sunday"), chats: chats, said: said)
}
private let word = In.Said(id: "w", name: "Compost", words: "It is warm inside.", at: now - 300, isNew: true, key: "w")
@MainActor private func lines(_ p: In, _ rows: Rows? = nil, bar: String? = nil) -> Lines {
    let isWide = p.isWide
    var r = rows ?? Rows()
    if rows == nil { r.look(p) { Lines.said($0, p, isWide: isWide) } }
    return Lines(p, rows: r, isWide: isWide, bar: bar)
}
private func text(_ w: [Word], _ key: String) -> String? { w.first { $0.key == key }?.text }

/// Whatever comes: nothing over anything else, nothing outside, no line without a place.
@MainActor private func sound(_ p: In, _ l: Lines, _ what: String, line: Int = #line) {
    let o = l.origin, words = l.words.filter { !$0.key.hasPrefix("top.") && $0.key != "open" && !$0.key.hasPrefix("tick") }
    for w in words {
        let x = w.isRight ? w.x - w.width : w.x
        check(x >= o.x - 0.5 && x + w.width <= o.x + l.right + 0.5, "\(what): \(w.key) from \(x) to \(x + w.width)", line: line)
        check(w.y >= o.y - 2 && w.y <= o.y + Design.Lines.bottom + 1, "\(what): \(w.key) at \(w.y)", line: line)
    }
    for (_, row) in Dictionary(grouping: words, by: { $0.y.rounded() }) {
        let bars = l.gauges.filter { abs($0.y - 8.5 - row[0].y) < 1 }.map { ($0.id + " bar", $0.x, $0.x + Design.Lines.gauge.long) }
        let its = (bars + row.map { w in (w.key, w.isRight ? w.x - w.width : w.x, w.isRight ? w.x : w.x + w.width) }).sorted { $0.1 < $1.1 }
        for (a, b) in zip(its, its.dropFirst()) { check(a.2 <= b.1 + 0.5, "\(what): \(a.0) runs into \(b.0)", line: line) }
    }
    let ys = Set(words.filter { $0.key.hasSuffix("/name") }.map(\.y)).sorted()
    for (a, b) in zip(ys, ys.dropFirst()) { check(b - a >= 16, "\(what): rows \(b - a) apart", line: line) }
    let picture = l.picture(at: p.now)
    for s in picture.strands { for part in s.way.parts { for q in [part.start, part.end] {
        check(q.x.isFinite && q.y.isFinite && q.x >= o.x - 4 && q.x <= o.x + l.width + 1 && q.y >= o.y && q.y <= o.y + 262, "\(what): \(s.id) at \(q)", line: line)
    } } }
    same(Set(picture.strands.map(\.id)).count, picture.strands.count, line: line)
}

private func act(_ from: Double, _ long: Double?, _ kind: In.Act.Kind = .run, failed: Bool = false) -> In.Act { In.Act(kind: kind, from: now - from, to: long.map { now - from + $0 }, failed: failed) }
@MainActor private func beads(_ acts: [In.Act], commits: [Double] = []) -> Beads {
    var c = chat("a", 9000)
    (c.acts, c.commits) = (acts, commits)
    return lines(page([c], said: [word])).picture(at: now).beads["a"]![0]
}
private func seen(_ all: [Beads.Bead]) -> [Beads.Bead] { all.filter { $0.high > 0 } }
/// From the newest to the oldest, inside the line, and no two in one place.
@MainActor private func sound(_ b: Beads, _ t: Double, line: Int = #line) {
    let all = seen(b.at(t)).sorted { $0.from > $1.from }
    for x in all { check(x.from.isFinite && x.to.isFinite && x.to - x.from > x.high - 0.01 && x.high <= b.high + 0.01 && x.from >= b.low - b.high && x.to <= b.end, "\(x)", line: line) }
    for (x, y) in zip(all, all.dropFirst()) where x.high > 0.99 * b.high && y.high > 0.99 * b.high { check(y.to <= x.from - 0.5, "\(y) touches \(x)", line: line) }
}

@MainActor private func quietFill() {
    func quiet(_ n: Int, _ ago: Double = 0) -> In.Chat { In.Chat(id: "q\(n)", name: "Quiet \(n)", rounds: [.init(from: now - 4000 - ago - Double(600 * n), to: now - 700 - ago - Double(600 * n))], isDone: true, said: "It is done and the door is shut for the night. \(n)", ago: "\(n)h ago") }
    for work in [0, 1, 3, 6, 14] {
        for n in [0, 1, 4, 20] {
            var out = (0 ..< work).map { chat("w\($0)", kids: $0 == 1 ? [agent("1", 300), agent("2", 200)] : []) }
            out += (0 ..< n).map { quiet($0) }
            let p = page(out, said: [word]); var r = Rows(); r.look(p, spreads: true) { Lines.said($0, p, isWide: p.isWide) }
            let l = lines(p, r), its = l.rows.chats, q = its.filter { $0.id.hasPrefix("q") }
            sound(p, l, "\(work) and \(n)")
            same(its.map(\.id), Array(its.filter { $0.id.hasPrefix("w") } + q).map(\.id)); same(q.map(\.id), (0 ..< q.count).map { "q\($0)" })
            // Beside work only those of the last hour; without any the page is full of them.
            if work > 0 { check(q.count <= 5, "\(q.count) old ones beside \(work)") } else if n == 20 { check(Design.Lines.bottom - its.last!.y < 28 && q.count > 5, "empty below \(its.last!.y)") }
            check(q.dropFirst(work > 0 ? 0 : 1).allSatisfy { $0.lines == 1 && $0.rows.isEmpty })
            if let last = its.last { check(last.y + Design.Lines.row * Double(max(last.lines, 1 + last.rows.count)) - 8 + 18 <= Design.Lines.ticks + 1, "\(last.y) is close to the scale") }
            check(!l.words.contains { $0.key == "fold" && work < 10 }, "quiet ones are not counted as more")
            let moves = l.picture(at: now).strands.filter { $0.id.hasPrefix("q") }; check(moves.allSatisfy { $0.streams.isEmpty && $0.dot == nil })
            for c in q { same(text(l.words, c.id + "/time"), "\(c.id.dropFirst())h ago") }
        }
    }
    // Words that everybody can read, on the glass over a white page, however much is seen through it: the clear one lets all of its light through.
    func light(_ c: Double) -> Double { let c = c / 255; return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    for sight in Sight.allCases {
        let k = sight.quiet, ground = 255 * (1 - sight.black)
        for (tone, dim) in [(Tone.one, k.name), (.two, k.words), (.three, k.time)] {
            let a = tone.strength * dim, ink = ground + ((tone.isWhite ? 255 : 235) - ground) * a, ratio = (light(ink) + 0.05) / (light(ground) + 0.05)
            check(ratio >= 4.5, "\(sight): \(ratio)")
        }
    }
    check(Sight.middle.quiet == Design.Panel.quiet && Sight.deep.quiet == Design.Panel.quiet)
}

@MainActor private func quietMoves() {
    func quiet(_ id: String) -> In.Chat { In.Chat(id: id, name: id, rounds: [.init(from: now - 9000, to: now - 8000)], isDone: true, said: "It is done.", ago: "2h ago") }
    var p = page([chat("a"), chat("b", kids: [agent("1", 60)]), quiet("x"), quiet("y")], said: [word]), r = Rows()
    @MainActor func look(_ mayMove: Bool) { r.look(p, mayMove: mayMove) { Lines.said($0, p, isWide: false) } }
    look(false); let first = r.chats; same(first.map(\.id), ["a", "b", "x", "y"])
    let panel = Panel(); panel.sight = .middle; var media = 100.0
    func show() { p.now += 1; media += 1; panel.show(PanelPage(input: p, rows: r, bar: nil), at: media) }
    @MainActor func ring(_ id: String) -> [CALayer] { panel.shownRings[id].map { [$0] } ?? [] }
    show()
    // It dims from the top: of a quiet row the name to about three quarters, the words further; all of one at work is as bright as ever.
    func drawn(_ key: String) -> Double { panel.shown.first { $0.key == key }.map { $0.tone.strength * panel.light(of: $0) } ?? -1 }
    for id in ["x", "y"] { near(drawn(id + "/name"), 0.75, 0.03); near(drawn(id + "/step"), 0.575, 0.025); near(Double(panel.shownRings[id]?.opacity ?? 0), 0.75, 0.03) }
    same(drawn("a/name"), Tone.one.strength); same(drawn("a/step"), Tone.two.strength)
    // Where more is seen through the glass they are brighter, at once, not only when the page changes the next time.
    panel.sight = .clear; near(drawn("x/time"), Tone.three.strength); check(drawn("x/step") > 0.61, "\(drawn("x/step"))"); near(drawn("x/name"), 0.75, 0.03); panel.sight = .middle; near(drawn("x/step"), 0.575, 0.025); show()
    p.chats[0].isDone = true; p.chats[0].rounds[0].to = p.now; p.chats[0].said = "All is planned."; p.chats[0].ago = "just now"
    p.chats = [p.chats[1], p.chats[0], p.chats[2], p.chats[3]]
    look(false); show(); same(r.chats, first)
    // It fades to that; saying the same of the glass once more meanwhile changes nothing of it.
    func fades() -> [String] {
        panel.wordLayers.map { l in let f = l.animation(forKey: "appear") as? CABasicAnimation; return "\(l.word.key) \(l.opacity) \(f.map { "\($0.fromValue ?? "") \($0.toValue ?? "") \($0.beginTime)" } ?? "")" }.sorted()
    }
    let before = fades(); check(before.contains { $0.hasPrefix("a/") && $0.split(separator: " ").count > 2 }, "nothing fades")
    panel.sight = .middle; same(fades(), before)
    look(true); same(r.chats.map(\.id), ["b", "a", "x", "y"]); check(r.chats[0].rows == first[1].rows)
    show()
    guard let l = ring("a").first else { check(false, "no ring"); return }
    same(l.opacity, Float(Design.Panel.quiet.line)); check(l.animation(forKey: "transform.translation.y") != nil, "it jumped")
    let still = r.chats; look(true); show(); same(r.chats, still)
    // A new one takes the last row while somebody points, and its place afterwards.
    p.chats += (0 ..< 12).map { quiet("z\($0)") }; look(true); let full = r.chats
    p.chats.insert(chat("n"), at: 1); look(false); same(r.chats.map(\.y), full.map(\.y)); same(r.chats.last?.id, "n")
    look(true); same(r.chats.prefix(3).map(\.id), ["b", "n", "a"])
    // It works again: bright.
    p.chats.removeAll { $0.id == "a" }; p.chats.insert(chat("a"), at: 1); look(true); show()
    check(!r.chats.filter { $0.id == "a" }.isEmpty && panel.shownRings["a"] == nil)
}

@MainActor private func quietPast() {
    let s = Scenes.history(12), clock = Scenes.clock, f = Feed(s, [:], clock) { _ in false }, quiet = f.input.chats.filter(\.isDone)
    same(quiet.map(\.id), s.chats.filter { $0.state == .done }.map(\.id) + Earlier.order(s.earlier!, now: clock.now).map(\.id))
    // Each says when it was, and its line has an end also before its turns are counted.
    check(quiet.allSatisfy { $0.ago != nil && $0.rounds.last?.to != nil })
    // One that ended holds what it held; of a closed one nobody knows.
    for c in s.chats where c.state == .done { same(f.input.chats.first { $0.id == c.id }?.memory, c.work?.context) }
    for e in s.earlier! { same(quiet.first { $0.id == e.id }?.ago, Earlier.ago(e.at, now: clock.now)) }
    var all = Rows(); all.look(f.input) { Lines.said($0, f.input, isWide: false) }
    let ends = Lines(f.input, rows: all, isWide: false, bar: nil).picture(at: f.input.now).rings.map(\.id); for c in all.chats { check(ends.contains(c.id) || !quiet.contains { $0.id == c.id }, "\(c.id) has no end") }
    // The left goes on with what they said, each chat once; the right says what it was for, or what it said where the left has no room.
    let left = Set(Aside(f.input, bar: nil).spots.map(\.key)), there = Set(f.input.said.filter { left.contains($0.key!) }.map(\.name))
    same(Set(f.input.said.map(\.name)).count, f.input.said.count); check(there.count >= 4, "\(there)")
    for e in s.earlier! { let says = quiet.first { $0.id == e.id }!.said; same(says, there.contains(e.name) || e.reply == nil ? e.about : e.reply!.line) }
    // Each spreads with a click; a held Return only leads to one that has a link.
    var r = Rows(); r.look(f.input) { Lines.said($0, f.input, isWide: false) }
    let l = Layout(f.input, rows: r, f.stops, bar: nil, at: Place(Render.macBook)), keys = Set(l.spots.map(\.stop.key))
    for c in r.chats where c.id.hasPrefix("past") { check(keys.contains(Feed.chat(c.id))); same(f.stops[Feed.chat(c.id)]?.act, .spread(c.id)); same(f.stops[Feed.chat(c.id)]?.hold != nil, c.id == "past0") }
    check(r.chats.contains { $0.id == "past0" } && r.chats.contains { $0.id == "past1" })
    // On the left a click opens what the chat said, whatever it is and also when the chat is over; a held Return leads to it.
    var n = s; n.earlier![0].reply!.openURL = "claude://a"; n.inbox.replies = [Reply.Kind.tells, .question, .permission, .error, .limit].enumerated().map { i, k in
        Reply(id: "r\(i)", chatId: "r\(i)", name: "Chat \(i)", at: clock.now - Double(i), kind: k, line: "Words", text: "Words", spans: [], cut: false, isRead: false, until: nil, openURL: "claude://r\(i)", otherURL: nil)
    }
    let ways = Feed(n, [:], clock) { _ in false }
    for said in ways.input.said { if case .read? = ways.stops[said.key!]?.act {} else { check(false, "\(said.id) cannot be read") }; if said.id.hasPrefix("s:r") { same(ways.stops[said.key!]?.hold, .open("claude://" + said.id.dropFirst(2))) } }
    check(["s:r0", "s:r1", "s:" + s.earlier![0].id].allSatisfy { ways.stops[$0] != nil })
    // In the inbox still, or open again: once.
    var t = s; t.inbox.replies.append(t.earlier![0].reply!); t.earlier![1].id = "stars"
    let g = Feed(t, [:], clock) { _ in false }; same(g.input.said.filter { $0.name == t.earlier![0].name }.count, 1); same(g.input.chats.filter { $0.id == "stars" }.count, 1)
    // They come a moment after the page was opened: what stands there stays, and they fill what is free, also under the pointer.
    var u = s; u.earlier = nil
    let first = Feed(u, [:], clock) { _ in false }; var rows = Rows()
    rows.look(first.input) { Lines.said($0, first.input, isWide: false) }; let before = rows.chats
    rows.look(f.input, mayMove: false) { Lines.said($0, f.input, isWide: false) }
    for b in before { same(rows.chats.first { $0.id == b.id }?.y, b.y) }
    check(rows.chats.count > before.count)
    // Nothing open at all: the page is full of them, and the closed line counts as it does.
    let calm = Feed(Scenes.resting, [:], clock) { _ in false }
    same(calm.input.chats.count, 5); same(calm.input.done, 3); same(Words.strip(Scenes.resting, clock: clock).words, "3 done today")
}

/// "Calm": what cannot be read is no chat less, claims nothing, and is no reason to say that there was none.
@MainActor private func unread() {
    let clock = Scenes.clock, s = Scenes.damaged, f = Feed(s, [:], clock) { _ in false }.input
    same(Set(f.chats.map(\.id)), ["stars", "lost", "half", s.earlier![0].id]); same(f.nothing, nil)
    let lost = f.chats.first { $0.id == "lost" }!, half = f.chats.first { $0.id == "half" }!
    check(lost.isDone && half.isDone)
    // Nobody knows when it ended: no ring, no time. The other one's last turn did end.
    same(lost.rounds, []); same(lost.ago, nil); same(half.ago, "26m ago"); same(half.said, "Nine kinds are in the catalogue.")
    var r = Rows(); r.look(f) { Lines.said($0, f, isWide: false) }
    let l = Lines(f, rows: r, isWide: f.isWide, bar: nil), p = l.picture(at: f.now), words = l.words.map(\.text)
    check(!p.rings.contains { $0.id == "lost" } && p.rings.contains { $0.id == "half" } && !p.strands.contains { $0.id.hasPrefix("lost") })
    check(words.contains("Garden plan") && words.contains("Seed scout"))
    // How many are at work stands beside the camera, open as closed.
    check((Lines.strip(f).title + Lines.strip(f).words).hasPrefix("Star map"), "\(Lines.strip(f))"); check(!words.contains { $0.hasSuffix("at work") }, "\(words)")
    // Only the one that is over counts as done, on the page and in the closed line; and the only chat there is may be such a one.
    same(Feed.done(s, clock), 1); check(words.contains("1 done today"))
    var t = s; (t.chats, t.earlier) = ([s.chats[1]], []); let only = Feed(t, [:], clock) { _ in false }.input
    same(only.nothing, nil); same(only.chats.map(\.id), ["lost"])
    // Only Codex: the same line, and its week.
    let c = Feed(Scenes.onlyCodex, [:], clock) { _ in false }.input
    same(c.nothing, "Nothing yet. Your next chat shows up here."); same(c.limit?.name, "Week"); same(c.limit?.used, 31); same(Words.strip(Scenes.onlyCodex, clock: clock).figure, "Week 31%")
}

/// "Calm": one line at the foot of the left part, only while something is broken, in plain words, and the rest of the page is as before.
@MainActor private func broken() {
    let clock = Scenes.clock
    func page(_ all: [(String, String)], pilot: Bool = false) -> (PageInput, HubState) {
        var s = Scenes.history(12); s.problems = all.map { Problem(source: $0, text: $1) }; s.autopilot.enabled = pilot
        return (Feed(s, [:], clock) { _ in false }.input, s)
    }
    func line(_ all: [(String, String)], pilot: Bool = false) -> String? { page(all, pilot: pilot).0.broken }
    let whole = page([]), a = Aside(whole.0, bar: nil), full = page([("disk", "6.4 GiB free")]), b = Aside(full.0, bar: nil)
    same(whole.0.broken, nil); check(!a.words.contains { $0.key == "broken" })
    // On the line of "Open Claude", light grey, and the list ends above it: the same rows, one less.
    let word = b.words.first { $0.key == "broken" }!, open = lines(full.0).words.first { $0.text == "Open Claude" }!
    same(word.text, "Disk nearly full, 6.9 GB free"); same([word.y, word.x], [open.y, Design.Panel.side]); same(word.tone, .two); same(word.face, open.face)
    check(b.spots.allSatisfy { $0.frame.maxY <= word.y - 11 } && a.spots.last!.frame.maxY > word.y - 11, "\(b.spots.map(\.frame.maxY))"); same(b.spots.count, a.spots.count - 1)
    same(b.words.filter { $0.key != "broken" }.map(\.text), Array(a.words.map(\.text).prefix(b.words.count - 1)))
    // Nothing else moves: the right side is the same, and the closed line never speaks of it.
    var same_ = full.0; same_.broken = nil; same(same_, whole.0); same(Words.strip(full.1, clock: clock), Words.strip(whole.1, clock: clock))
    // The worst comes first, and what is said twice counts once.
    same(line([("chats", "/x/y.json cannot be read"), ("disk", "3.0 GiB free")]), "Disk nearly full, 3.2 GB free, and 1 more")
    same(line([("chats", "/x/y.json cannot be read"), ("chats", "/x/z.jsonl cannot be read")]), "The logs of 2 chats cannot be read")
    same(line([("golive", "a"), ("canary", "b"), ("retired", "c")]), "Your setup needs a look")
    same(line([("ci:somebody/star-map@dev", "failed on dev")]), "The tests of star-map fail")
    // What stands elsewhere or is not broken.
    same(line([("usage", "7d 99%"), ("power", "on battery, 5%"), ("load", "load 90"), ("ideas", "no cleaner version for now: it said nothing")]), nil)
    same(line([("autopilot", "stopped checking for work")]), nil); same(line([("autopilot", "stopped checking for work")], pilot: true), "Autopilot has stopped")
    // Never a path, a tool or a unit of programmers, and always whole, with what follows it.
    for id in ["login", "disk", "hooks", "chats", "inbox", "config", "ideas", "backup", "memory", "heat", "autopilot", "retired", "something new"] {
        guard let says = line([(id, "the newest is 12 days old: /a/b.json, 3.0 GiB of swap, queue.md, claude-status")], pilot: true) else { check(false, id); continue }
        check(!["/", ".json", ".md", "GiB", "claude-"].contains { says.contains($0) }, says)
        check(Type.width(says + ", and 9 more", .page) <= Design.Panel.left, says)
    }
    // Comes, changes and goes while the page is open.
    let m = Model(place: Place(Render.macBook), material: .blend, clock: { clock })
    (m.state, m.canShow, m.feed) = (whole.1, false, Feed.init)
    m.send(.time, at: 0); m.run(to: 1); m.send(.shortcut, at: 1); m.run(to: 3)
    func shown() -> String? { m.scene?.sheet?.page?.input.broken }
    func spoken() -> [String] { m.sheetVoices.filter { $0.key == "broken" }.map(\.words) }
    same(shown(), nil); same(spoken(), [])
    m.state = full.1; m.refresh(at: 3); m.run(to: 4); same(shown(), "Disk nearly full, 6.9 GB free"); same(spoken(), [shown()!])
    var more = full.1; more.problems.append(Problem(source: "login", text: "")); m.state = more; m.refresh(at: 4); m.run(to: 5); same(shown(), "Claude is logged out, and 1 more")
    m.state = whole.1; m.refresh(at: 5); m.run(to: 6); same(shown(), nil); same(spoken(), [])
}

@MainActor private func untouched() {
    let clock = Scenes.clock, says = "Nothing yet. Your next chat shows up here."
    var s = Scenes.untouched
    let p = Feed(s, [:], clock) { _ in false }.input, l = lines(p)
    // One line in the middle, and the way to Claude; no figures, no scale, no empty column.
    same(l.words.map(\.text).sorted(), [says, "Open Claude"]); same(l.uprights, [])
    let w = l.words.first { $0.key == "nothing" }!; near(w.x + w.width / 2, (Design.Panel.window + Design.Panel.width - Design.Panel.edge) / 2); check(!l.isWide && w.x > Design.Panel.window, "the usual frame")
    same(Words.strip(s, clock: clock).words, "")
    let m = Render.model("first", material: .blend)!; same(m.sheetVoices.map(\.words), [says, "Open Claude"])
    // Not looked yet: the same page, and nothing is claimed. With a chat, or one that is over, it is gone.
    s.earlier = nil; let early = Feed(s, [:], clock) { _ in false }.input; same(early.nothing, nil); check(!early.isWide, "glass over the whole width without a word")
    s.earlier = Scenes.past(1); same(Feed(s, [:], clock) { _ in false }.input.nothing, nil)
    s.earlier = []; s.chats = [Scenes.working]; same(Feed(s, [:], clock) { _ in false }.input.nothing, nil)
}

@MainActor private func quietTimes() {
    let clock = Scenes.clock
    func ago(_ s: Double) -> String { Earlier.ago(clock.now - s, now: clock.now) }
    func q(_ id: String, _ s: Double, _ took: Double?) -> Feed.Quiet { (In.Chat(id: id, isDone: true, ago: ago(s)), clock.now - s, took) }
    same(Feed.sorted([q("old", 10 * 86400, 9), q("a", 7300, 60), q("b", 7900, 900), q("new", 60, 1), q("older", 11 * 86400, 99)]).map(\.id), ["new", "b", "a", "old", "older"])
    // One that is not counted yet keeps its place.
    same(Feed.sorted([q("a", 7300, 60), q("x", 7500, nil), q("b", 7900, 900)]).map(\.id), ["b", "x", "a"])
    var s = Scenes.state(chats: Scenes.replies(6) + [Scenes.working]); s.chats[5].since = clock.now - 30 * 3600; s.chats[5].turn.endedAt = s.chats[5].since
    let f = Feed(s, [:], clock) { _ in false }, l = lines(f.input)
    same(l.beside.done, "5 done today"); same(f.input.chats.filter(\.isDone).count, 6); same(f.input.chats.last?.ago, "yesterday"); same(f.input.chats.first?.id, "stars")
    // What stands on the left has its words there; what has no room there keeps its words here.
    let left = Set(Aside(f.input, bar: nil).spots.map(\.key))
    for c in f.input.chats where c.isDone { let isLeft = f.input.said.contains { $0.name == c.name && left.contains($0.key!) }; let its = text(l.words, c.id + "/step"), asked = s.chats.first { $0.id == c.id }?.userMessage?.preview, says = isLeft ? asked : s.chats.first { $0.id == c.id }?.lastMessage?.preview; check(says == nil ? its == nil : its != nil && says!.hasPrefix(its!.prefix(8)), "\(c.id) says \(its ?? "nothing")"); check(text(l.words, c.id + "/time") != nil) }
    var done = Scenes.replies(6)[5]; same(Feed.about(done.userMessage?.preview, [], In.Chat(id: "x")), nil); same(Feed.about(done.userMessage?.preview, [], In.Chat(id: "x", commits: [1, 2])), "2 commits"); done.userMessage = Message(text: "Go on", preview: "Go on", at: nil); same(Feed.about(done.userMessage?.preview, [], In.Chat(id: "x", commits: [1])), "Go on")
    s.chats = [Scenes.working]; s.inbox.replies = []; same(lines(Feed(s, [:], clock) { _ in false }.input).beside.done, nil)
}

let linesTests: [Test] = [
    ("how much a chat can hold comes from the core, and without what it holds there is no share", {
        @MainActor func whole(_ context: Int?, _ whole: Int?) -> Int? {
            var c = Scenes.turning; (c.work!.context, c.work!.whole) = (context, whole)
            return Feed(Scenes.state(chats: [c]), [:], Scenes.clock) { _ in false }.input.chats[0].whole
        }
        same(whole(90_000, 367_000), 367_000); same(whole(250_000, nil), nil); same(whole(nil, 367_000), nil)
    }),
    ("lines: any number of chats and agents has a sound page", {
        for n in [0, 1, 6, 16, 61, 300] {
            for chats in [0, 1, 2, 3, 4, 7, 12, 13, 40] {
                for said in [[], [word]] {
                    var all = (0 ..< chats).map { chat("\($0)", Double(300 + 400 * $0)) }
                    if chats > 0 { for i in 0 ..< n { all[i % min(chats, 3)].kids.append(agent("k\(i)", Double(20 + 7 * i), since: i % 4 == 0 ? 90 : nil, failed: i % 6 == 0 ? 5 : nil)) } }
                    let p = page(all, said: said), l = lines(p)
                    sound(p, l, "\(chats) chats, \(n) agents")
                    same(l.picture(at: now).strands.filter { $0.kind == .chat }.count, chats <= 11 ? chats : 10)
                    let its = Lines.strip(p), counted = its.title + its.words
                    if chats > 0, n > 0 { check(counted.contains("\(n) agent"), counted) }
                }
            }
        }
    }),
    ("lines: a run of any size, threads apart", {
        for n in [0, 1, 6, 16, 61, 300] {
            let p = page([chat("a", kids: [run("r", n)]), chat("b", 600), chat("c", 900)], said: [word]), l = lines(p)
            sound(p, l, "run of \(n)")
            if n == 16 {
                var one = l
                one.scale = 1
                let ys = Set(one.picture(at: now).strands.filter { $0.kind == .purple && !$0.streams.isEmpty }.map { $0.way.end!.y }).sorted()
                check(ys.count >= 13 && zip(ys, ys.dropFirst()).allSatisfy { $1 - $0 >= 2 } && ys.allSatisfy { $0 - $0.rounded(.down) == 0.5 }, "\(ys)")
            }
            let threads = l.picture(at: now).strands.filter { $0.kind == .purple && !$0.streams.isEmpty }
            if n == 16 { check(threads.count >= 13, "\(threads.count)") }
            let ys = Set(threads.map { ($0.way.end!.y * 100).rounded() / 100 }).sorted()
            for (a, b) in zip(ys, ys.dropFirst()) { check(b - a >= 1.5, "threads \(b - a) apart in a run of \(n)") }
        }
    }),
    ("lines: long, empty and missing", {
        let long = String(repeating: "Everything about the winter garden and what grows there ", count: 40), one = String(repeating: "x", count: 500)
        for name in ["", long, one, "庭の計画", "🌱🌱🌱"] {
            var c = chat("a", kids: [agent("k", 60, name, step: name, since: 4000, failed: 12), agent("m", 80, to: 30, name)], name: name)
            c.step = .init(words: name, since: now - 30_000); c.failed = 7
            c.kids[1].brought = name
            var d = chat("b", 4000, name: name)
            (d.isDone, d.said, d.rounds) = (true, name, [.init(from: now - 4000, to: now - 700)])
            let p = page([c, d], said: [word])
            sound(p, lines(p), "name of \(name.count)")
        }
        // What is not known is not there, and nothing stands for it.
        var bare = In(now: now, chats: [In.Chat(id: "a", name: "Bare")])
        bare.chats[0].kids = [In.Kid(id: "k", name: "", time: .init(from: now - 5, to: nil))]
        let l = lines(bare)
        sound(bare, l, "bare")
        let keys = l.words.filter { !$0.text.isEmpty }.map(\.key).filter { !$0.contains("tick") }.sorted()
        same(keys, ["a/name", "a:.k/time", "open", "top.work"].filter(keys.contains)); check(keys.contains("a/name"), "\(keys)")
        check(l.beside.done == nil && l.beside.then == nil && Lines.strip(bare).figure == nil)
        let none = lines(In(now: now))
        sound(In(now: now), none, "nothing")
        check(none.picture(at: now).strands.isEmpty)
    }),
    ("lines: a clock that goes backwards", {
        var c = chat("a", -500, kids: [agent("k", -300, since: -80), agent("m", 100, to: 400), run("r", 6, -100)])
        c.rounds = [.init(from: now - 50, to: now - 900), .init(from: now + 500, to: nil)]
        (c.commits, c.results) = ([now + 60, now - 10], [.init(id: "x", name: "Later", at: now + 90, key: "x")])
        let p = page([c], said: [word]), l = lines(p)
        sound(p, l, "backwards")
        check(!l.words.contains { $0.text.contains("-") && !$0.text.contains("read-and-rank") }, "a time below nothing")
        check(l.picture(at: now).results.isEmpty)
    }),
    ("lines: no row moves while the page is open, and an agent keeps its own", {
        var p = page([chat("a", kids: [agent("1", 300), agent("2", 200), agent("3", 100, to: 50)]), chat("b", kids: [agent("4", 60)])], said: [word]), r = Rows()
        @MainActor func look() { r.look(p) { Lines.said($0, p, isWide: false) } }
        look()
        let first = r.chats
        p.now += 30; p.chats[0].kids[0].time.to = p.now; p.chats[0].kids[0].brought = "It is wet"; p.chats[0].isDone = false
        look(); same(r.chats, first)
        // A new one takes the row of the one that has been back the longest.
        p.now += 30; p.chats[0].kids.append(In.Kid(id: "5", name: "Sows", time: .init(from: p.now, to: nil)))
        look()
        same(r.chats.map(\.y), first.map(\.y))
        for (a, b) in zip(r.chats[0].rows, first[0].rows) { check(a == b || b == .kid("3") && a == .kid("5"), "\(a) took the row of \(b)") }
        // A finished chat keeps its place, one that leaves leaves nothing behind that moves.
        let before = r.chats
        p.chats[1].isDone = true; p.chats[1].said = "Done"; look(); same(r.chats, before)
        p.chats.removeFirst(); look(); same(r.chats.last!.y, before.last!.y)
        p.chats.append(chat("new")); look()
        check(r.chats.last!.id == "new" && r.chats.last!.y >= before.last!.y + 18)
    }),
    ("quiet: earlier chats fill the page when nothing is at work, only fresh ones stand beside work, and nothing in them moves", quietFill),
    ("quiet: what is broken has one line at the foot of the left part, only as long as it is", broken),
    ("quiet: a chat that ends dims and goes to its place, but not while somebody points at the page", quietMoves),
    ("quiet: chats that are over stand there as well, once each, and only those with a link answer the pointer", quietPast),
    ("page: a Mac without any record says so in one line", untouched),
    ("page: a log that cannot be read, and a Mac with Codex only", unread),
    ("quiet: how long ago, who comes first, and a count that the page can show", quietTimes),
    ("lines: what does not fit is one row in plain words", {
        let p = page([chat("a", kids: (0 ..< 61).map { agent("\($0)", Double(10 + $0)) })], said: [word]), l = lines(p)
        let names = l.words.filter { $0.key.hasSuffix("/name") }.map(\.text), folded = names.filter { $0.hasPrefix("and ") }
        same(folded.count, 1)
        same(names.count - 2 + (Int(folded[0].split(separator: " ")[1]) ?? 0), 61)
        let many = lines(page((0 ..< 40).map { chat("\($0)") }, said: [word])).words.map(\.text)
        check(many.contains { $0.hasPrefix("and ") && $0.hasSuffix("more chats") }, "\(many)")
    }),
    ("lines: failures from three in a row, a clock from a minute", {
        @MainActor func row(_ failed: Int?, _ since: Double?) -> [Word] { lines(page([chat("a", kids: [agent("k", 900, since: since, failed: failed)])], said: [word])).words }
        for n in [nil, 0, 1, 2] { check(!row(n, nil).contains { $0.text.contains("failed") }) }
        check(row(3, nil).contains { $0.text == "3 failed" && $0.tone == .two })
        check(!row(nil, 59).contains { $0.key.hasSuffix("/clock") } && !row(nil, nil).contains { $0.key.hasSuffix("/clock") })
        check(row(nil, 126).contains { $0.key.hasSuffix("/clock") && $0.text == "2:06" })
        same(Lines.watch(3661), "1:01:01"); same(Lines.age(59), "now"); same(Lines.age(60), "1m"); same(Lines.age(7200), "2h")
        same(Lines.thousands(999_600), "1M"); same(Lines.thousands(191_400), "191k")
    }),
    ("lines: results swell, a commit is a small bead of the same form", {
        var c = chat("a", 1700)
        c.commits = [now - 900, now - 880, now - 3]
        c.results = [.init(id: "p", name: "Four looks, as pictures", at: now - 800, key: "p"), .init(id: "m", name: "Merged the pond into dev", at: now - 1, key: "m")]
        let p = page([c], said: [word]), l = lines(p), all = l.picture(at: now)
        // Green only as beads: the larger is a result, commits close together are a string, and none lies on another.
        same(all.results.filter { !$0.isCommit }.map(\.name), c.results.map(\.name)); check(all.results.contains(where: \.isCommit) && all.results.filter(\.isCommit).allSatisfy { $0.key == nil })
        for (a, b) in zip(all.results, all.results.dropFirst()) { check(b.x - a.x >= Design.Result.apart - 0.01, "\(b.x - a.x) apart") }
        var many = c; many.commits = (0 ..< 200).map { now - 4 * Double($0) }; let string = lines(page([many], said: [word])).picture(at: now).results; check(string.filter(\.isCommit).count > 5 && string.count < 40 && string.filter { !$0.isCommit }.count == 2, "\(string.count)")
        let dot = all.strands.first { $0.kind == .chat }!.dot!
        check(all.results.last!.x + Design.Result.half + Design.Result.clear <= dot.at.x - dot.radius + 0.01, "it touches the dot")
        // Under the pointer the row says what it is, and the others stay as they are.
        let on = lines(p, l.rows, bar: "p").words
        same(text(on, "a/result"), "Four looks, as pictures"); check(text(on, "a/step") == nil && text(l.words, "a/step") != nil)
        same(on.filter { $0.key.hasSuffix("/name") }, l.words.filter { $0.key.hasSuffix("/name") })
        // The outline has no edge: it leaves the line and comes back to it without a step.
        let bell = Design.Result.bell
        for i in 0 ... 800 { let a = ResultMark.half(Double(i) / 100, bell), b = ResultMark.half(Double(i + 1) / 100, bell); check(a >= b && a - b < 0.005, "a step at \(i)") }
        near(ResultMark.half(0, bell), 1.575); near(ResultMark.half(8, bell), 0.575); near(ResultMark.spring(0), 0); near(ResultMark.spring(1.2), 1)
        // Two at one moment stand beside each other.
        c.results.append(.init(id: "n", name: "Another", at: now - 1, key: "n"))
        let two = lines(page([c], said: [word])).picture(at: now).results.filter { !$0.isCommit }.map(\.x)
        same(two.count, 3); near(two[2] - two[1], Design.Result.apart)
    }),
    ("lines: a phrase takes the width there is, and says when it was cut", {
        let s = "Watch for four minutes whose usage the files hold, ids as labels"
        same(Phrase.fit("Reading p5.jpg", 200), "Reading p5.jpg")
        for room in stride(from: 40.0, through: 320, by: 10) {
            let f = Phrase.fit(s, room)
            check(Type.width(f, .page) <= room + 0.5, "\(f) in \(room)")
            check(f == s || f.hasSuffix("…"), f); check(f == s || room < 90 || Type.width(f, .page) > room - 90, "\(f) leaves too much of \(room)")
            if room > 90 { check(!["the", "for", "as", "whose", "and"].contains(String(f.dropLast()).split(separator: " ").last.map(String.init) ?? ""), f) }
        }
        let l = Phrase.lines("The four mockups are ready. The wall is the strongest at first sight.", 310, most: 2)
        same(l.joined(separator: " "), "The four mockups are ready. The wall is the strongest at first sight.")
        check(Phrase.lines(String(repeating: "word ", count: 90), 200, most: 3).count == 3 && Phrase.lines("", 200, most: 3).count <= 1)
    }),
    ("lines: words change one place at a time, not before three seconds, figures at once", {
        func w(_ id: String, _ s: String) -> Word { Word(key: id + "/step", group: id + "/step", text: s, x: 0, y: 0) }
        func time(_ s: String) -> Word { Word(key: "a/time", group: "a/time", text: s, x: 0, y: 0) }
        var c = Changes()
        _ = c.look([w("a", "1"), w("b", "1"), time("1m")], at: 0, isFresh: true)
        same(c.look([w("a", "2"), w("b", "2"), time("2m")], at: 1, isFresh: false).map(\.text), ["1", "1", "2m"])
        // Also the words that were there when the page opened stay for three seconds.
        near(c.next ?? 0, 3)
        same(c.look([w("a", "2"), w("b", "2"), time("2m")], at: 3, isFresh: false).map(\.text), ["2", "1", "2m"])
        near(c.next ?? 0, 3.6)
        same(c.look([w("a", "3"), w("b", "2"), time("2m")], at: 3.6, isFresh: false).map(\.text), ["2", "2", "2m"])
        near(c.next ?? 0, 6)
        same(c.look([w("a", "4"), w("b", "2"), time("2m")], at: 6, isFresh: false).map(\.text), ["4", "2", "2m"])
        check(c.next == nil)
    }),
    ("lines: old words go out as they were, never with the new ones in their place", {
        let l = WordLayer(scale: 2), view = CALayer(), a = Word(key: "a/step", group: "a/step", text: "Check the pond", x: 10, y: 10)
        view.addSublayer(l)
        l.show(a, at: 1, changes: false); l.displayIfNeeded()
        var b = a
        b.text = "Water the beds"
        l.show(b, at: 2, changes: true); l.displayIfNeeded()
        check(l.old?.word == a && l.word == b && l.old?.contents as AnyObject !== l.contents as AnyObject)
        l.tidy(3)
        check(l.old == nil && l.mask == nil && view.sublayers!.count == 1)
    }),
    ("beads: none, one, one longer than the clock, and the running one that reaches the dot", {
        same(beads([]).at(now).count, 0)
        // A blink is a round dot, a long step as long as it lasted.
        let short = seen(beads([act(300, 0)]).at(now)); same(short.count, 1); near(short[0].to - short[0].from, 2.4); near(short[0].high, 2.4)
        let b = beads([act(300, 200)]), long = seen(b.at(now))[0]
        near(long.from, b.end - Lines.away(300, b.wide)); near(long.to, b.end - Lines.away(100, b.wide))
        // From before the half hour and still running: from the fold to the dot, without a gap there.
        let all = seen(beads([act(9000, nil)]).at(now))[0]
        near(all.from, b.low); check(all.to > b.end - Design.Lines.dots.chat, "it does not reach the dot")
        // Over, and gone from the clock.
        same(seen(beads([act(9000, 60)]).at(now)).count, 0)
    }),
    ("beads: a clock that jumps back, ends before beginnings, times in the future", {
        same(seen(beads([act(-50, nil), act(-50, 20)]).at(now)).count, 0)
        for acts in [[act(100, -80)], [act(100, 200)], [act(20, 500), act(10, -3)], [act(100, 5), act(100, 5), act(100, 5)]] {
            for t in [now, now - 95, now - 5000, now + 9000] { sound(beads(acts), t) }
        }
    }),
    ("beads: four hundred steps in half an hour stand apart and never jump", {
        let acts = (0 ..< 400).map { i in act(1800 - 4.5 * Double(i), 1 + 4 * Pace.lot("long", i), [.write, .run, .read][i % 3], failed: i % 11 == 0) }
        var b = beads(acts)
        b.avoids = [now - 400]
        var last = b.at(now)
        check(seen(last).count > 12, "\(seen(last).count) beads")
        for i in 0 ... 600 {
            let t = now + 0.05 * Double(i)
            sound(b, t)
            let new = b.at(t)
            for (x, y) in zip(last, new) where max(x.high, y.high) > 0.3 { check(abs(x.high - y.high) < 0.3 && abs(x.from + x.to - y.from - y.to) < 0.6, "at \(t - now): \(x) \(y)") }
            // Also what is not seen waits at its own place, or it would come flying from somewhere else.
            for (x, y) in zip(last, new) { check(abs(x.from + x.to - y.from - y.to) < 3, "at \(t - now): \(x) \(y)") }
            last = new
        }
        // Beside a new result the one that lets go of the dot goes out within its own movement.
        var c = beads([act(4.5, 7.9, .read)])
        c.avoids = [now - 2]
        for i in 0 ... 100 { let t = now + 3 + 0.01 * Double(i); sound(c, t); check(abs(c.at(t)[0].high - c.at(t + 0.01)[0].high) < 0.3, "at \(t - now)") }
        // An edit is not lost among what only looks, however close they are.
        same(seen(beads([act(900, 1, .read), act(899, 0.1, .write), act(898, 1, .read)]).at(now)).map(\.shade), [.write])
        // One step more changes the row only where it is.
        var more = b
        more.acts.append(act(0, 3, .write))
        for (x, y) in zip(b.at(now + 1), more.at(now + 1)) where x.to < b.end - 25 { same(x, y) }
        // Beside a result there is plain line.
        let z = b.end - Lines.away(400, b.wide)
        check(seen(b.at(now)).allSatisfy { $0.to <= z - 5.9 || $0.from >= z + 5.9 })
    }),
    ("beads: what comes and goes while somebody looks does so softly", {
        let old = [act(100, 50), act(10, nil)], one = In.Act.told([], old, at: now - 5), two = In.Act.told(one, [act(100, 50), act(10, 9), act(0.5, nil, .write)], at: now)
        same(two.map(\.came), [now - 5, now - 5, now]); same(two.map(\.went), [nil, now, nil])
        same(In.Act.told(two, two.map { var x = $0; (x.came, x.went) = (nil, nil); return x }, at: now + 1), two)
        same(In.Act.told(two, [act(10, 9)], at: now + 1).map(\.went), [now])
        let b = beads(two)
        near(b.at(now)[2].high, 0); near(b.at(now + 0.3)[2].high, 2.4)
        check(abs(b.at(now)[2].from - b.at(now + 0.3)[2].from) < 3, "it comes flying")
        // The one that is over lets go of the dot and does not leap from it.
        check(b.at(now)[1].to > b.end - 5.5 && b.at(now + 0.4)[1].to <= b.end - 3.9)
        // What saved something is a green bead, and where an agent leaves the fork is the mark; a long step runs on through it.
        same(seen(beads([act(20, 5)], commits: [now - 15]).at(now)).count, 0)
        var fork = beads([act(200, 199), act(150, 20), act(120, 119)]); fork.forks = [now - 200, now - 100]
        same(seen(fork.at(now)).map { ($0.to - $0.from) > 5 }, [false, true])
        // What failed is no mark of its own: the line is plain there. The present step has its bead whatever becomes of it.
        same(seen(beads([act(20, 5, failed: true)]).at(now)).count, 0); same(seen(beads([act(20, nil, failed: true)]).at(now)).count, 1)
    }),
    ("beads: one layer for a shade, laid only when a step begins or ends", {
        let l = BeadLayer(scale: 2), beat = Beat(offset: now - 100)
        var b = beads((0 ..< 400).map { act(1800 - 4.5 * Double($0), 2, [.write, .run, .read][$0 % 3]) })
        l.show([b], now, beat, isStill: false)
        same(l.layer.sublayers?.count, 3)
        let first = l.layer.sublayers![0].animation(forKey: "path")
        check(first != nil)
        for i in 1 ... 12 { l.show([b], now + Double(i), beat, isStill: false) }
        check(l.layer.sublayers![0].animation(forKey: "path") === first, "laid again without need")
        b.acts.append(act(0, nil))
        l.show([b], now + 2, beat, isStill: false)
        check(l.layer.sublayers![0].animation(forKey: "path") !== first)
        l.show([b], now + 2, beat, isStill: true); l.show([beads([])], now + 3, beat, isStill: true)
        same(l.layer.sublayers?.count ?? 0, 0)
        // Each round keeps its beads on its own piece of the line.
        var two = chat("a", 300)
        two.rounds.insert(.init(from: now - 1500, to: now - 900), at: 0)
        two.acts = [act(1500, 0), act(1200, 100), act(902, 1), act(600, 5), act(300, 0), act(3, nil)]
        let picture = lines(page([two], said: [word])).picture(at: now), pieces = picture.strands.map { s -> ClosedRange<Double> in Double(s.way.parts[0].start.x) ... Double(s.way.end!.x) + 1 }, all = picture.beads["a"]!.flatMap { seen($0.at(now)) }
        check(picture.beads["a"]!.allSatisfy { !seen($0.at(now)).isEmpty } && all.count == 3, "\(all.count)")
        for x in all { check(pieces.contains { $0.contains(x.from) && $0.contains(x.to) }, "\(x) beside \(pieces)") }
        // Rows that rest keep them, a run has one set for all its threads.
        var c = chat("a", kids: [run("r", 16), agent("k", 90)]), d = chat("b")
        d.waits = true; (c.acts, d.acts) = ([act(30, 5)], [act(30, 5)])
        for i in c.kids[0].agents.indices { c.kids[0].agents[i].acts = [act(60, 20)] }
        c.kids[1].acts = [act(20, 5)]
        let p = lines(page([c, d], said: [word])).picture(at: now).beads
        same(p.keys.sorted(), ["a", "a.k", "a.r", "b"]); check(p["a.r"]!.count > 10); check(!seen(p["b"]![0].at(now)).isEmpty)
    }),
    ("panel: nothing moves while it is shut, nor with less movement", {
        @MainActor func stage(_ still: Bool) -> Stage {
            let s = Stage(place: Place(Render.macBook), material: .blend)
            s.reducedMotion = still
            let p = page([chat("a", kids: [agent("k", 60), run("r", 16)]), chat("b")], said: [word]), r = lines(p).rows
            s.show(Scene(strip: StripWords(words: ""), sheet: Layout(p, rows: r, [:], bar: nil, at: s.place), bar: nil), at: 1, jump: true)
            return s
        }
        let a = stage(false), b = stage(true)
        check(a.panel.moving > 20, "\(a.panel.moving) layers move"); check(a.panel.next != nil)
        same(b.panel.moving, 0)
        a.show(Scene(strip: StripWords(words: ""), sheet: nil, bar: nil), at: 2, jump: true)
        a.tick(4)
        same(a.panel.moving, 0); check(a.panel.next == nil && a.panel.shown.isEmpty)
    }),
    ("glimmer: every row at its own moment, and a good second of rest between two passes", {
        typealias G = Design.Glimmer
        for n in [2, 5, 9, 16] {
            var g = Glimmers()
            let at = (0 ..< n).map { g.start("r\($0)") }.sorted()
            check(at.allSatisfy { $0 < 0 && $0 >= -G.period })
            for (a, b) in zip(at, at.dropFirst() + [at[0] + G.period]) { check(b - a > 0.3 * G.period / Double(n), "\(b - a) apart for \(n)") }
            let first = g.start("r0"); _ = g.start("new"); same(g.start("r0"), first)
        }
    }),
    ("glimmer: over the steps of rows at work, only there, and it goes with the old words", { MainActor.assumeIsolated {
        // Between two passes even the longest step the page can hold rests a good second; a third of the slope at each end is too faint to be seen.
        for n in [1, 6, 16] {
            let long = String(repeating: "Reads every plant list ", count: 20)
            var b = chat("b", name: "B"); b.step = .init(words: long, since: nil)
            let l = lines(page([chat("a", kids: (0 ..< n).map { agent("k\($0)", 60, step: long) }), b]))
            for w in l.words where w.key.hasSuffix("/step") { let rest = Design.Glimmer.period - (w.width + 4 / 3 * Design.Glimmer.slope) / Design.Glimmer.speed; check(rest >= 1, "\(w.key) \(w.width) rests \(rest)") }
        }
        let l = WordLayer(scale: 2)
        var w = Word(key: "s", group: "s", text: "Read the plan", x: 10, y: 10)
        l.show(w, at: 1, changes: false); l.glimmer(from: -1, at: 1)
        let b = l.bright; check(b?.mask?.animation(forKey: "run") != nil)
        l.glimmer(from: -1, at: 2); check(l.bright === b, "the same light runs on")
        w.text = "Read the notes"; l.show(w, at: 3, changes: true)
        check(l.bright == nil && b?.superlayer === l.old, "it leaves with its words")
        l.glimmer(from: -1, at: 3); same(l.bright?.word.text, "Read the notes")
        l.glimmer(from: nil, at: 5); l.tidy(5.1); check(l.bright != nil); l.tidy(6); check(l.bright == nil, "the row rests")
    } }),
    ("page: from the state to the page, without questions, which stand in the middle", {
        let s = Scenes.all.first { $0.name == "hub-both" }!, m = Model(place: Place(Render.macBook), material: .blend, clock: { Scenes.clock })
        (m.state, m.asks, m.yesterday, m.canShow, m.feed) = (s.state, s.asks, Scenes.yesterday, false, Feed.init)
        m.send(.time, at: 0); m.run(to: 1)
        m.send(.shortcut, at: 1); m.run(to: 3)
        let sheet = m.scene!.sheet!
        check(sheet.page != nil && m.stage.panel.moving > 0)
        // Nothing is picked before somebody goes there. The keys begin at what was said last, and no answer can be given from here.
        same(m.machine.bar, nil); m.send(.key(.down), at: 3); m.run(to: 3.1); same(m.machine.bar, sheet.spots.first?.stop.key)
        check(sheet.spots.allSatisfy { switch $0.stop.act { case .open, .read, .spread, .nothing: true; default: false } })
        check(sheet.spots.contains { $0.stop.key == Feed.open })
        for spot in sheet.spots { let f = spot.bar; check(m.row(at: CGPoint(x: f.midX + sheet[spot.side].x, y: f.midY + m.place.band + Design.look(m.stage.material).gap + Design.Sheet.top)) != nil, spot.stop.key) }
        m.send(.shortcut, at: 3); m.run(to: 6)
        same(m.stage.panel.moving, 0)
        check(m.stage.panel.next == nil)
    }),
]
