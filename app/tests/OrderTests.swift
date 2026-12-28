import AppKit
import HubCore

// The order of the main page, and what a camera sees of it: lines without a hole, one edge for each column, the same distance between any two chats, every line at
// work alive. Each of these was wrong once and was found by looking.

private typealias In = PageInput
private let now = 1_000_000.0
private func span(_ from: Double, _ to: Double? = nil) -> In.Span { .init(from: now - from, to: to.map { now - $0 }) }
private func act(_ from: Double, _ to: Double? = nil, _ kind: In.Act.Kind = .run, failed: Bool = false) -> In.Act { .init(kind: kind, from: now - from, to: to.map { now - $0 }, failed: failed) }
private func agent(_ id: String, _ from: Double, to: Double? = nil, _ name: String = "Waters the beds", since: Double? = nil, failed: Int? = nil, acts: [In.Act] = [], writes: [In.Span] = []) -> In.Kid {
    .init(id: id, name: name, time: span(from, to), step: .init(words: "Watch for four minutes whose plants the lists hold", since: since.map { now - $0 }), failed: failed, rhythm: .init(writes: writes), acts: acts)
}
private func run(_ id: String, _ agents: Int, _ from: Double = 600, acts: [In.Act] = []) -> In.Kid {
    var k = In.Kid(id: id, kind: .run, name: "read-and-rank", time: span(from))
    k.phases = [.init(name: "Search", done: 0, all: agents, hasBegun: true)]
    k.agents = (0 ..< agents).map { .init(id: "\($0)", time: span(from - Double($0) * 5), acts: acts, after: nil) }
    return k
}
private func chat(_ id: String, _ rounds: [In.Span] = [span(1200)], kids: [In.Kid] = [], memory: Int? = 241_000, name: String? = nil) -> In.Chat {
    .init(id: id, name: name ?? "Garden \(id)", rounds: rounds, isDone: rounds.last?.to != nil, step: .init(words: "Plans the spring beds and all that grows in them until the summer", since: nil), said: "All is planted. The gate is painted too.", memory: memory, whole: 370_000, kids: kids)
}
private func page(_ chats: [In.Chat], isWide: Bool = false, limit: String = "Week") -> In {
    In(now: now, done: 4, limit: .init(name: limit, used: 59, then: "gone by Wednesday"), chats: chats, said: isWide ? [] : [.init(id: "w", name: "Compost", words: "It is warm inside.", at: now - 300, isNew: true, key: "w")])
}
@MainActor private func lines(_ p: In, bar: String? = nil) -> Lines {
    var r = Rows()
    r.look(p) { Lines.said($0, p, isWide: p.isWide) }
    return Lines(p, rows: r, isWide: p.isWide, bar: bar)
}
@MainActor private func left(_ w: Word) -> Double { w.isRight ? w.x - w.width : w.x }

/// What a camera sees of the page, in points of the panel.
@MainActor private struct Shot {
    let bytes: [UInt8], wide: Int, scale: Double
    /// How bright the place is, 0 to 255; the brightest pixel no further than `r` points away.
    func light(_ x: Double, _ y: Double, _ r: Double = 0) -> Double {
        var best = 0.0
        for j in Int(((y - r) * scale).rounded(.down)) ... Int(((y + r) * scale).rounded(.down)) { for i in Int(((x - r) * scale).rounded(.down)) ... Int(((x + r) * scale).rounded(.down)) {
            let at = (j * wide + i) * 4
            if at >= 0, at + 2 < bytes.count { best = max(best, (Double(bytes[at]) + Double(bytes[at + 1]) + Double(bytes[at + 2])) / 3) }
        } }
        return best
    }
    /// The page as it lives, pictures at these seconds after it was opened.
    static func film(_ p: In, _ times: [Double], scale: Double = 2, isStill: Bool = false, then: ((inout In, Double) -> Void)? = nil) -> [Shot] {
        var facts = Render.macBook
        facts.scale = scale
        let place = Place(facts), stage = Stage(place: place, material: .blend)
        stage.reducedMotion = isStill
        guard let camera = Camera(size: facts.frame.size, scale: scale, backdrop: nil) else { return [] }
        camera.look(at: stage)
        var rows = Rows()
        func show(_ t: Double) {
            var p = p
            p.now += t
            if t > 0 { then?(&p, t) }
            rows.look(p) { Lines.said($0, p, isWide: p.isWide) }
            stage.show(Scene(strip: StripWords(words: ""), sheet: Layout(p, rows: rows, [:], bar: nil, at: place), bar: nil), at: 1 + t, jump: t == 0)
        }
        show(0)
        if then != nil { show(0.001) }
        let box = CGRect(x: place.origin + stage.panelAt, y: 0, width: Design.Panel.width, height: Design.Panel.height), w = Int(box.width * scale), h = Int(box.height * scale)
        return times.compactMap { t in
            // What is due is done after one or two looks. Else it would be due for ever.
            var last = -Double.infinity, again = 0
            while let next = stage.panel.next, next <= 1 + t {
                again = next > last ? 0 : again + 1; last = max(last, next)
                if again > 20 { check(false, "due for ever at \(next)"); return nil }
                show(next - 1)
            }
            stage.tick(1 + t)
            guard let image = camera.shoot(box, at: 1 + t) else { return nil }
            var bytes = [UInt8](repeating: 0, count: w * h * 4)
            CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return Shot(bytes: bytes, wide: w, scale: scale)
        }
    }
}

/// Every kind of line there is.
private func everything() -> [In.Chat] {
    var a = chat("a", [span(18000, 16000), span(8400, 4700), span(3900, 1750), span(860, 500), span(400)], kids: [agent("k", 160, acts: [act(150, 60, failed: true), act(50)]), agent("m", 700, to: 90), .init(id: "s", kind: .command, name: "Serves the garden", time: span(730))])
    a.results = [.init(id: "o", name: "Old", at: now - 5000, key: "o"), .init(id: "n", name: "New", at: now - 300, key: "n")]
    a.acts = [act(700, 600, failed: true), act(380, 200, .write), act(90, 20, .read)]
    var c = chat("c", [span(5800, 4900), span(900, 130)]), d = chat("d", [span(9000, 7000), span(6000, 5000)]), e = chat("e", [span(2400)])
    e.waits = true
    return [a, chat("b", kids: [run("r", 5)]), c, d, e]
}

@MainActor private func noHole() {
    for scale in [1.0, 2] {
        let p = page(everything()), l = lines(p), picture = l.picture(at: now)
        guard let shot = Shot.film(p, [0], scale: scale).first else { check(false, "no camera"); return }
        let ground = shot.light(l.origin.x + 40, l.origin.y - 9), marks = l.uprights, isFree = { (x: Double) -> Bool in !marks.contains { abs($0 - x) < 1.6 } }
        for place in l.rows.chats {
            let id = place.id, y: Double = l.origin.y + place.y + 0.5
            let its = picture.strands.filter { $0.id == id || $0.id.hasPrefix(id + "/") }, begins: [Double] = its.map { Double($0.way.parts[0].start.x) }
            let begin: Double = begins.min() ?? 0, ring: Double? = picture.rings.first { $0.id == id }.map { Double($0.at.x) }, end: Double = ring.map { $0 - 2 } ?? l.origin.x + l.width
            check(id == "b" || begin < l.origin.x + 1, "\(id) begins at \(begin)")
            // That of one that needs the user goes on up to the mark.
            for x in stride(from: begin + 8, to: end, by: 1 / scale) where isFree(x) {
                let ink: Double = shot.light(x, y, 0.6) - ground
                check(ink > 38, "\(id) at \(scale)x has \(ink) at \(x - l.origin.x)")
            }
        }
        // Along every branch, from the edge of its chat's line on.
        for s in picture.strands where s.way.parts.count > 1 { for part in s.way.parts { for q in part.points where isFree(q.at.x) && q.at.y - part.start.y < 90 {
            check(shot.light(q.at.x, q.at.y, 0.6) - ground > 12, "\(s.id) at \(scale)x has \(shot.light(q.at.x, q.at.y, 0.6) - ground) at \(q.at)")
        } } }
    }
}
@MainActor private func joins() {
    let p = page([chat("a", kids: [agent("m", 900, to: 60)])]), l = lines(p), s = l.picture(at: now).strands.first { $0.id == "a.m" }!
    guard let shot = Shot.film(p, [0], isStill: true).first else { check(false, "no camera"); return }
    let y = l.origin.y + l.rows.chats[0].y + 0.5, x0 = s.way.parts[0].start.x, x1 = s.way.end!.x, plain = shot.light(l.origin.x + l.width - 12, y, 0.6), branch = shot.light((x0 + x1) / 2, y + 18, 0.6)
    // Nothing adds up beside the chat's line, and the way down and up is as bright as the row.
    for x in stride(from: x0 - 2, to: x1 + 2, by: 0.5) { for d in [0.0, 0.5, 1, 1.5, 2] { check(shot.light(x, y + d) <= plain * 1.1, "\(shot.light(x, y + d)) beside \(plain) at \(x - x0), \(d) under the line") } }
    for part in s.way.parts { for q in part.points where q.at.y > y + 3 { let its = shot.light(q.at.x, q.at.y, 0.6); check(abs(its - branch) < 0.2 * branch, "\(its) and \(branch) at \(q.at)") } }
}
@MainActor private func columns() {
    for isWide in [false, true] {
        let p = page([chat("a", [span(840)], kids: [agent("k", 5, since: 119, failed: 4), agent("m", 340_000, since: 4000, failed: 1288), agent("n", 60, since: 61), run("r", 5)], memory: 230_000), chat("b", [span(38 * 60)], memory: 40_000), chat("c", [span(7200)], memory: 500_000), chat("d", memory: nil)], isWide: isWide), l = lines(p), o = l.origin.x
        let words = l.words.filter { !$0.key.hasPrefix("top") && !$0.key.hasPrefix("tick") && $0.key != "open" }, times = words.filter { $0.key.hasSuffix("/time") }
        same(times.count, 8); same(Set(times.map { ($0.x * 100).rounded() }).count, 1); check(times.allSatisfy { $0.isRight && $0.width <= Design.Lines.minutes })
        // The words of a row end before what stands in it at the right, and no cut one leaves room for another word.
        let edge: Double = o + l.wordsEnd()
        near(edge, times[0].x - Design.Lines.minutes - Design.Lines.apart)
        // How full a memory is: a bar for each chat of which that is known, on whole points, with its right end at the edge of the figures.
        same(l.gauges.map(\.id), ["a", "b", "c"]); for (g, share) in zip(l.gauges, [230.0 / 370, 40.0 / 370, 1]) {
            near(g.share, share); near(g.x + 42, edge); let step = words.first { $0.key == g.id + "/step" }!
            near(g.y - 1.5, step.y + 7); check(step.text.hasSuffix("…") && step.x + step.width <= g.x - 16 + 0.01, "\(step.text) runs into the bar")
        }
        // Without one the words have its room.
        check(words.filter { ["c/step", "d/step"].contains($0.key) }.map(\.width).max()! == words.first { $0.key == "d/step" }!.width)
        for w in words where !times.contains(w) { let end = left(w) + w.width; check(end <= edge + 0.5, "\(w.key) ends at \(end - o)") }
        for w in words where w.key == "a.n/step" && w.text.hasSuffix("…") { check(left(w) + w.width > edge - 110, "\(w.text) ends at \(left(w) + w.width) of \(edge)") }
        // The figures of a step end at the same edge, whether its words are cut or not, one beside the other.
        for row in ["a.k", "a.m", "a.n"] {
            let step = words.first { $0.key == row + "/step" }!, figures = words.filter { $0.group == row + "/figures" }
            same(figures.count, row == "a.n" ? 1 : 2); check(!step.text.isEmpty || row == "a.m", "\(row) lost its words"); guard let last = figures.last else { continue }
            near(left(last) + last.width, edge); check(step.text.isEmpty || left(figures[0]) >= step.x + step.width + Design.Lines.behind - 0.01, "\(step.text) runs into \(figures[0].text)")
            // The one that came first keeps its place.
            if figures.count == 2 { same(last.text.hasSuffix("failed"), false); near(left(figures[0]) + figures[0].width + Design.Lines.behind, left(last)) }
        }
        let short: [Word] = lines(page([chat("a", kids: [{ var k = agent("k", 400, since: 119); k.step!.words = "Waits"; return k }()])])).words
        let clock = short.first { $0.key == "a.k/clock" }!; near(left(clock) + clock.width, short.first { $0.key == "a/time" }!.x - Design.Lines.minutes - Design.Lines.apart)
        check(words.contains { $0.text == "1288 failed" })
    }
    // The figures of a chat's own step stand before its bar.
    var fails = chat("a"); fails.failed = 5; fails.step!.since = now - 100
    let own = lines(page([fails])), figures = own.words.filter { $0.group == "a/figures" }.sorted { $0.x < $1.x }
    same(figures.count, 2); near(figures[1].x, own.gauges[0].x - 16); check(left(figures[1]) - figures[0].x >= Design.Lines.behind - 0.01)
    // Not known, not possible.
    for (memory, whole) in [(nil, 370_000), (230_000, nil), (230_000, 0)] as [(Int?, Int?)] { var c = chat("a"); (c.memory, c.whole) = (memory, whole); same(lines(page([c])).gauges.count, 0) }
    same(lines(page([chat("a", memory: 0), chat("b", memory: -5)])).gauges.map(\.share), [0, 0])
    // Chats that rest or wait have theirs in the same column. Then it stands before their longer times, and stays while minutes pass.
    func rests(_ ended: Double, _ ago: String? = nil, memory: Int? = 90_000) -> Lines {
        var w = chat("w"), d = chat("d", [span(5000, ended)], memory: memory); (w.waits, w.wants, w.since, d.ago) = (true, "Which of the beds beside the wall should I plant first, and what goes into the others?", now - ended, ago)
        if memory == nil { w.memory = nil }
        return lines(page([w, chat("a", kids: [agent("k", 300, since: 80)]), d]))
    }
    for (l, isUsual) in [(rests(540), true), (rests(3540), true), (rests(2 * 86_400, "Wednesday"), false), (rests(2 * 86_400, "Dec 23, 2025"), false)] {
        same(Set(l.gauges.map(\.id)), ["w", "a", "d"]); same(Set(l.gauges.map(\.x)).count, 1); near(l.words.first { $0.key == "a.k/clock" }!.x, l.gauges[0].x + 42); check(l.gauges[0].x == l.gauges[0].x.rounded())
        for g in l.gauges { for w in l.words where w.key.hasPrefix(g.id + "/") && abs(w.y + 8.5 - g.y) < 1 { check(w.isRight ? left(w) >= g.x + 42 + 8 - 0.01 : w.x + w.width <= g.x - Design.Lines.air + 0.01, "\(w.text) beside the bar") } }
        if isUsual { same(l.edge, rests(540).edge) } else { check(l.edge < rests(540).edge) }
    }
    // One that has no row on the page takes no room.
    let many = lines(page((0 ..< 12).map { chat("m\($0)", kids: [agent("k", 300)]) } + [chat("d", [span(5000, 900)])])); check(!many.rows.chats.contains { $0.id == "d" }); near(many.edge, many.right - 42)
    near(rests(540, memory: nil).edge, rests(540).right - Design.Lines.minutes - Design.Lines.apart)
    // It keeps its place whatever else comes or goes, and waits where the words that are still seen leave no room.
    var r = Rows()
    func edge(_ failed: Int?, _ since: Double?) -> [String] {
        let p = page([chat("a", kids: [agent("k", 400, "Sows", since: since, failed: failed)])]); r.look(p) { _ in 1 }
        return Lines(p, rows: r, isWide: false).words.filter { $0.group == "a.k/figures" }.sorted { $0.x < $1.x }.map { $0.text.hasSuffix("failed") ? "failed" : "clock" }
    }
    same(edge(6, nil), ["failed"]); same(edge(8, 90), ["clock", "failed"]); same(edge(nil, 90), ["clock"]); same(edge(3, 90), ["failed", "clock"])
    var c = Changes()
    let long = Word(key: "a/step", group: "a/step", text: "Watch for four minutes", x: 0, y: 0), figure = Word(key: "a/clock", group: "a/figures", text: "1:00", face: .pageFigure, x: long.width + 60, y: 0, isRight: true, after: "a/step")
    same(c.look([long, figure], at: 0, isFresh: true).count, 2)
    var short = long, tight = figure
    short.text = "Watch"; tight.x = short.width + 50
    same(c.look([short, tight], at: 0.1, isFresh: false).map(\.text), ["Watch for four minutes"])
    same(c.look([short, tight], at: 9, isFresh: false).map(\.text), ["Watch", "1:00"])
    // One second column on the whole page: what agents do, how far phases are, what a run without rows for them has.
    var q = run("q", 3)
    q.failed = 2
    let all: [Word] = lines(page([chat("a", kids: [agent("k", 90, "Sows"), agent("m", 80, "Reads the plant lists")]), chat("b", kids: [phased([("Search", 1, 2, 4), ("Check", 0, 0, nil)])]), chat("c", kids: [q])])).words
    let second: [Word] = all.filter { !$0.text.isEmpty && ($0.key.hasPrefix("a.") || $0.key.hasPrefix("b:") || $0.key.hasPrefix("c:")) && $0.key.hasSuffix("/step") }
    check(second.count >= 5, "\(second.map(\.key))"); same(Set(second.map(\.x)).count, 1)
}
@MainActor private func uprights() {
    for isWide in [false, true] {
        var a = chat("a", [span(7000)])
        a.results = [.init(id: "h", name: "Half an hour", at: now - 1800, key: nil), .init(id: "f", name: "Five", at: now - 300, key: nil), .init(id: "o", name: "One", at: now - 60, key: nil)]
        let l = lines(page([a], isWide: isWide)), picture = l.picture(at: now), marks = l.uprights
        same(marks.count, 4)
        near(marks[0], picture.strands.first { $0.kind == .chat }!.dot!.at.x)
        for (mark, r) in zip(marks.dropFirst(), picture.results.reversed()) { near(mark, r.x) }
        for (mark, name) in zip(marks, ["now", "1m", "5m", "30m"]) { let w = l.words.first { $0.key == "tick" + name }!; same(w.text, name); near(w.x + w.width / 2, mark) }
        let third: Double = (marks[0] - marks[3]) / 3
        for (a, b) in zip(marks, marks.dropFirst()) { near(a - b, third) }
        // The time runs without a jump or a bend that could be seen, and never backwards.
        var was = 0.0, speed = 0.0
        for s in 1 ... 1800 { let x = l.away(Double(s)), v = x - was; check(v > 0 && (s == 1 || v <= speed + 1e-9 && v > speed * 0.8), "\(v) after \(speed) at \(s)"); (was, speed) = (x, v) }
        guard let shot = Shot.film(page([a], isWide: isWide), [0]).first else { check(false, "no camera"); return }
        for x in marks { let d = shot.light(x, l.origin.y + 150, 0.4) - shot.light(x + 4, l.origin.y + 150, 0.4); check(d > 14 && d < 34, "\(d) at \(x)") }
    }
}
/// A run with these phases: how many of each are back, how many are out, and how many it will be.
private func phased(_ all: [(name: String, back: Int, out: Int, all: Int?)], _ from: Double = 900) -> In.Kid {
    var k = In.Kid(id: "r", kind: .run, name: "read-and-rank", time: span(from))
    k.phases = all.map { .init(name: $0.name, done: $0.back, all: $0.all, hasBegun: $0.back + $0.out > 0) }
    for (n, p) in all.enumerated() { for i in 0 ..< p.back + p.out {
        let begin = from - 200 * Double(n) - 4 * Double(i)
        k.agents.append(.init(id: "\(n).\(i)", time: span(begin, i < p.back ? begin - 90 : nil), after: nil, phase: p.name, step: .init(words: "\(p.name) step \(i)", since: nil)))
    } }
    return k
}
@MainActor private func distances() {
    let runs: [In.Kid] = [phased([("Search", 7, 9, 16), ("Check", 3, 4, 16), ("Rank", 0, 0, nil)]), phased([("Search", 2, 3, 5), ("Check", 0, 6, 8)]), phased([("Search", 0, 1, nil)]), phased([("Search", 0, 12, nil)]), run("r", 5), run("r", 0)]
    var cases: [(String, [In.Kid])] = runs.enumerated().map { ("run \($0.offset)", [$0.element]) }
    for n in [0, 1, 2, 5, 9, 60] { cases.append(("\(n) agents", (0 ..< n).map { agent("\($0)", 60 + 9 * Double($0), "Hoes") })) }
    cases.append(("back", [agent("0", 500, to: 60, "Hoes")])); cases.append(("command", [.init(id: "s", kind: .command, name: "Serves", time: span(700))]))
    for (what, kids) in cases { for isWide in [false, true] {
        var p = page([chat("a", kids: kids), chat("b", kids: [agent("x", 90, "Hoes")]), chat("c", kids: [phased([("Read", 0, 3, 3)])]), chat("d"), chat("e", [span(900, 200)])], isWide: isWide)
        for i in p.chats.indices { p.chats[i].name = "Hill" }
        let l = lines(p), marks = l.uprights
        guard let shot = Shot.film(p, [0], isStill: true).first else { check(false, "no camera"); return }
        /// Where the first letter of these words begins and ends, as the camera sees it. All of them stand on the baseline, and none reaches below it.
        func letter(_ w: Word) -> (top: Double, foot: Double) {
            let wide = Type.width(String(w.text.first!), w.face), all = stride(from: w.y - 1, to: w.y + 17, by: 0.5).map { y in (y, stride(from: w.x, to: w.x + wide, by: 0.5).map { shot.light($0, y) }.max()!) }
            let ground = all.map(\.1).min()!, most = all.map(\.1).max()!, ink = all.filter { $0.1 > (ground + most) / 2 }
            return (ink.first!.0, ink.last!.0 + 0.5)
        }
        // What the camera sees: how much stays empty between the last text of a chat or its lowest thread, whichever is lower, and the capitals of the next name. The lines are looked for beside the round ends, which are higher than a line.
        let xs = stride(from: l.origin.x + 12, to: l.origin.x + l.width - 6, by: 0.5).filter { x in !marks.contains { abs($0 - x) < 2 } && !l.picture(at: now).rings.contains { abs($0.at.x - x) < 5 } }
        func isInk(_ y: Double) -> Bool { let row = xs.map { shot.light($0, y) }.sorted(); return row.last! - row[row.count / 4] > 14 || row[row.count / 4] > 75 }
        let strands = l.picture(at: now).strands
        var empties: [Double] = []
        for (a, b) in zip(l.rows.chats, l.rows.chats.dropFirst()) {
            // Nothing goes lower than the letters of the last row, and what a chat started begins one row under its line.
            let last = a.y + 18 * Double(max(a.lines, 1 + a.rows.count) - 1), its = strands.filter { $0.id.hasPrefix(a.id + ".") && $0.way.parts.count > 1 }.map { Double($0.way.parts[1].start.y) - l.origin.y - 0.5 - a.y }
            near(b.y.truncatingRemainder(dividingBy: 1), 0)
            check(its.allSatisfy { $0 <= last - a.y + 6 && $0 >= (a.rows.isEmpty ? 3.9 : a.rows.contains(.rest) ? 13.9 : 17.99) }, "\(what), wide \(isWide): \(its)")
            let names = l.words.filter { $0.key.hasSuffix("/name") }, name = names.first { $0.key == b.id + "/name" }!, text = names.filter { $0.y < name.y - 1 }.max { $0.y < $1.y }!
            var y = l.origin.y + b.y - 1.25
            while !isInk(y), y > letter(text).foot { y -= 0.5 }
            empties.append(letter(name).top - max(y + 0.5, letter(text).foot))
        }
        check(empties.max()! - empties.min()! <= 1, "\(what), wide \(isWide): \(empties) between two chats"); check(empties.min()! >= 9, "\(what): \(empties)")
    } }
}
@MainActor private func parallel() {
    func look(_ k: In.Kid) -> (Lines, [(name: String, says: String, isAlive: Bool, y: Double)]) {
        let l = lines(page([chat("a", kids: [k])])), alive = l.atWork
        return (l, l.words.filter { $0.key.hasPrefix("a:") && $0.key.hasSuffix("/name") }.sorted { $0.y < $1.y }.map { w in (w.text, l.words.first { $0.key == w.key.dropLast(4) + "step" }?.text ?? "", alive.contains(w.key), w.y + Design.Lines.up) })
    }
    let (l, rows) = look(phased([("Search", 7, 9, 16), ("Check", 3, 4, 16), ("Rank", 0, 0, nil)]))
    same(rows.map(\.name), ["read-and-rank", "Search", "Check", "Rank"]); same(rows.map(\.says), ["", "7 of 16 done", "3 of 16 done", "waits"]); same(rows.map(\.isAlive), [false, false, false, false])
    same(Set(l.words.filter { $0.key.hasPrefix("a:") && $0.key.hasSuffix("/step") }.map(\.x)).count, 1)
    same(l.words.filter { $0.key.hasPrefix("a:.r/") && !$0.text.isEmpty }.map(\.key).sorted(), ["a:.r/name", "a:.r/time"])
    // Every agent at work has its thread; those of one phase stand together, clear of the next one's, around their row.
    let strands = l.picture(at: now).strands, y = { (s: Strand) in Double(s.way.parts.last!.end.y) }
    let search = strands.filter { $0.id.hasPrefix("a.r.0.") }, checks = strands.filter { $0.id.hasPrefix("a.r.1.") }
    same((search + checks).filter { $0.kind == .purple }.count, 13)
    let low = search.map(y).max()!
    // The one that waits has no line at all; those at work leave their stem.
    check(!strands.contains { $0.id.hasPrefix("a.r.2") || $0.id.hasPrefix("a.r") && y($0) > rows[2].y + 9 })
    let leaves = checks.map { Double($0.way.parts[0].start.y) }.filter { $0 > low }; same(Set(leaves).count, 1); check(leaves.count >= checks.count - 1)
    // More phases than rows: those at work, then the next that waits.
    let many = look(phased([("One", 4, 0, 4), ("Two", 4, 0, 4), ("Three", 1, 2, 4), ("Four", 0, 1, 4), ("Five", 0, 0, nil), ("Six", 0, 0, nil)])).1
    same(many.map(\.name), ["read-and-rank", "Three", "Four", "Five", "Six"])
    // Where the page has no room the one that waits goes first, also before one that is over.
    var seen: [[String]] = []
    for n in 0 ... 13 {
        let all = lines(page([chat("a", kids: [phased([("One", 4, 0, 4), ("Two", 1, 3, 4), ("Three", 0, 0, nil)])] + (0 ..< n).map { agent("k\($0)", 60 + Double($0)) })])).words.map(\.text), its = ["One", "Two", "Three"].filter(all.contains)
        if seen.last != its { seen.append(its) }
    }
    same(seen, [["One", "Two", "Three"], ["One", "Two"], ["Two"], []])
    // Nobody knows how many it will be; no phases at all: what the newest do.
    same(look(phased([("Search", 7, 9, nil), ("Check", 0, 2, nil)])).1.map(\.says), ["", "7 done, 9 at work", "2 at work"])
    var bare = phased([("Search", 2, 6, nil)]); bare.phases = []
    let steps = look(bare).1; same(steps.map(\.name), ["read-and-rank", "Search step 7", "Search step 6", "Search step 5"]); same(steps.map(\.isAlive), [false, true, true, true])
    // While the page is open no row moves and no thread changes its place; a phase that begins has the row it waited in, and one without a row takes that of one that is over.
    var p = page([chat("a", kids: [phased([("Search", 1, 3, 4), ("Check", 0, 0, 4)])]), chat("b")]), r = Rows()
    r.look(p) { _ in 1 }
    let before = r
    p.now += 60; p.chats[0].kids[0] = phased([("Search", 4, 0, 4), ("Check", 1, 3, 4), ("Rank", 0, 2, 2)]); r.look(p) { _ in 1 }
    same(r.chats, before.chats); same(r.blocks["a.r"]!.map(\.phase), ["Rank", "Check"]); same(r.blocks["a.r"]!.map(\.at), before.blocks["a.r"]!.map(\.at))
    check(r.blocks["a.r"]![1].threads.count >= 3); check(abs(r.blocks["a.r"]![1].middle - before.blocks["a.r"]![1].middle) <= 1.5, "a fourth thread moves the others by half a step")
    // Agents whose phase nobody knows are not lost.
    var lost = phased([("Search", 2, 6, 8), ("Check", 0, 0, 8)]); for i in lost.agents.indices { lost.agents[i].phase = i % 2 == 0 ? nil : "?" }
    same(look(lost).0.picture(at: now).strands.filter { $0.id.hasPrefix("a.r.") && $0.kind == .purple }.count, 6)
    let after = r; p.now += 1; r.look(p) { _ in 1 }; same(r, after)
}
/// What goes when the page is too full by so many rows: the phase that waits, then what runs without being an agent, then a phase with agents at work, for which the run's own row counts all of them.
@MainActor private func full() {
    let run = phased([("Search", 7, 9, 16), ("Check", 0, 4, 16), ("Rank", 0, 0, nil)]), serves = In.Kid(id: "s", kind: .command, name: "Serves", time: span(700))
    func look(_ agents: Int) -> Lines { lines(page([chat("a", kids: (0 ..< agents).map { agent("k\($0)", 60 + Double($0)) } + [serves]), chat("b", kids: [run])])) }
    func has(_ l: Lines, _ t: String) -> Bool { l.words.contains { $0.text == t } }
    /// How many agents there may be until a row is missing.
    let fits = (0 ... 12).last { n in has(look(n), "Rank") && has(look(n), "Serves") } ?? 0
    check(fits > 2, "\(fits)")
    for (over, rank, server, phases, all) in [(0, true, true, 2, false), (1, false, true, 2, false), (2, false, false, 2, false), (3, false, false, 1, true), (5, false, false, 0, true)] {
        let l = look(fits + over), what = "\(over) too many: \(l.words.map(\.text))"
        same(has(l, "Rank"), rank); same(has(l, "Serves"), server); check(["Search", "Check"].filter { has(l, $0) }.count == phases, what)
        // No phase ever stands beside the name of its run.
        check(has(l, "7 of 32 done") == all, what); check(!l.words.contains { $0.text.contains("Check ") || $0.text.contains("Search ") }, what)
        // What has a row has its threads, and what has none has no line.
        let strands = l.picture(at: now).strands
        same(strands.contains { $0.kind == .command }, server)
        for (n, name) in ["Search", "Check"].enumerated() where has(l, name) { same(strands.filter { $0.kind == .purple && $0.id.hasPrefix("b.r.\(n).") }.count, [9, 4][n]) }
        // The agents keep their rows as long as anything else could go.
        same(l.words.filter { $0.text == "Waters the beds" }.count, over < 5 ? fits + over : fits + 3)
        check(l.rows.chats.allSatisfy { $0.y + 18 * Double($0.rows.count) <= Design.Lines.bottom }, what)
    }
    // It fills up while it is open: the same rows go as on a page that is opened then, and the threads that stay do not begin anew.
    var p = page([chat("a", kids: (0 ..< fits).map { agent("k\($0)", 60 + Double($0)) } + [serves]), chat("b", kids: [run])]), open = Rows(), fresh = Rows(), asks = chat("w")
    open.look(p, mayMove: true) { _ in 1 }
    let before = open
    (asks.waits, p.now) = (true, p.now + 1); p.chats.append(asks)
    open.look(p) { _ in 1 }; same(open.chats, before.chats)
    open.look(p, mayMove: true) { _ in 1 }; fresh.look(p) { _ in 1 }
    same(open.chats, fresh.chats); same(open.blocks["b.r"]!.map(\.phase), ["Search", "Check"]); same(open.blocks["b.r"]!.map(\.threads), before.blocks["b.r"]!.prefix(2).map(\.threads))
}
@MainActor private func begins() {
    var cases: [(String, In.Kid)] = []
    for n in [1, 5, 16, 60] {
        cases.append(("\(n) out", phased([("Search", 3, 5, 8), ("Check", 0, n, n), ("Rank", 0, 0, nil)])))
        cases.append(("\(n), some back", phased([("Search", 3, 5, 8), ("Check", n / 3, n - n / 3, n)])))
        // The first one was back before the second began, long ago or just now; and all of them began a moment ago.
        for (first, back, next) in [(600.0, 400.0, 200.0), (600, 595, 60), (90, 40, 2), (3, 2, 1)] {
            var k = phased([("Search", 0, 2, 2), ("Check", 0, n, n)])
            for i in k.agents.indices where k.agents[i].phase == "Check" { k.agents[i].time = k.agents[i].id == "1.0" ? span(first, back) : span(next - 0.01 * Double(i)) }
            cases.append(("\(n), the first from \(first) to \(back), the others from \(next)", k))
        }
        cases.append(("\(n) without phases", { var k = phased([("Search", 0, n, n)]); k.phases = []; return k }()))
    }
    for (what, k) in cases {
        let p = page([chat("a", [span(3000)], kids: [k])]), l = lines(p), strands = l.picture(at: now).strands, chatLine: Double = l.origin.y + l.rows.chats[0].y + 0.5
        guard let shot = Shot.film(p, [0], isStill: true).first else { check(false, "no camera"); return }
        let ground = shot.light(l.origin.x + 40, l.origin.y - 9), its = strands.filter { $0.id.hasPrefix("a.r.") }
        check(!its.isEmpty, what)
        for s in its {
            let from = s.way.parts[0].start, x = Double(from.x), y = Double(from.y)
            // Another line passes there and has begun before.
            let other = strands.contains { o in o.id != s.id && o.way.parts.contains { part in part.points.contains { abs($0.at.y - y) < 0.05 } && part.start.x <= x - 0.4 && part.end.x >= x - 0.4 && abs(part.end.y - y) < 0.05 } }
            check(other || x < l.origin.x + 1, "\(what): \(s.id) begins in the air at \(x - l.origin.x), \(y - chatLine)")
            let ink = shot.light(x - 1, y, 0.5) - ground
            check(ink > 12 || x < l.origin.x + 2, "\(what): \(ink) before \(s.id) at \(x - l.origin.x), \(y - chatLine)")
        }
        // One place for each phase.
        for n in 0 ..< 2 { let froms = Set(its.filter { $0.id.hasPrefix("a.r.\(n).") }.map { ($0.way.parts[0].start.y * 10).rounded() / 10 }); check(froms.count <= (n == 0 ? 1 : 2) && froms.isSubset(of: Set([(chatLine * 10).rounded() / 10] + (froms.max().map { [$0] } ?? []))), "\(what): phase \(n) leaves from \(froms)") }
    }
}
@MainActor private func alive() {
    var a = chat("a", kids: [agent("k", 160, writes: [span(150)]), agent("m", 450, since: 400, acts: [act(400)]), agent("n", 590, acts: [act(580, 300, .write), act(290, nil, .read)]), agent("f", 300, failed: 8, acts: [act(290, 200, failed: true), act(3)]), .init(id: "s", kind: .command, name: "Serves", time: span(700))])
    a.acts = [act(500, 300, .write), act(200)]
    let p = page([a, chat("b", kids: [run("r", 5, acts: [act(300)])]), chat("c", [span(900, 200)])]), l = lines(p), film = Shot.film(p, (0 ... 50).map { 0.2 * Double($0) })
    guard film.count == 51 else { check(false, "no camera"); return }
    /// The biggest change of one place within 0.6 seconds, in this row of the graph: from one picture to the next a slow pack would count less than a fast one.
    func life(_ y: Double, over n: Int = 3) -> Double {
        var most = 0.0
        for (a, b) in zip(film, film.dropFirst(n)) { for x in stride(from: l.origin.x + 60, to: l.origin.x + l.width - 4, by: 0.5) { most = max(most, abs(a.light(x, y) - b.light(x, y))) } }
        return most
    }
    let y = l.origin.y + l.rows.chats[0].y + 0.5, rows = [y, l.origin.y + l.rows.chats[1].y + 0.5] + (1 ... 4).map { y + 18 * Double($0) }, all = rows.map { life($0) }, median = all.sorted()[all.count / 2]
    check(all.allSatisfy { $0 >= median * 0.6 && $0 >= 60 }, "\(all.map { Int($0) })")
    let rests = [life(y + 90, over: 1), life(l.origin.y + l.rows.chats[2].y + 0.5, over: 1)]
    check(rests.allSatisfy { $0 < 8 }, "what rests moves: \(rests)")
}
@MainActor private func topLine() {
    let P = Design.Panel.self, black = P.width / 2 - Lines.Strip(words: StripWords(words: "")).half + Design.Strip.toEnd
    func width(_ s: StripWords) -> Double { Type.width(s.rest, .page) }
    for used in [5.0, 59, 100] { for n in [0, 16, 300] {
        var p = page([chat("a", kids: (0 ..< n).map { agent("\($0)", 60 + Double($0)) }), chat("b"), chat("c", [span(900, 200)], name: String(repeating: "Winter ", count: 30))]); p.limit?.used = used
        let l = lines(p), top = l.words.filter { $0.key.hasPrefix("top.") }
        // The closed line stays, and the page writes only beside it: what was done at the far left, when it is gone behind the week.
        same(l.strip.words, StripWords(words: n == 0 ? "2 chats" : "2 chats, \(n) agents", figure: "Week \(Int(used))%"))
        same(top.map(\.text), ["4 done today", ", gone by Wednesday"]); same(left(top[0]), P.side); check(left(top[0]) + top[0].width < black - P.between)
        let week = P.width - black - Type.width(l.strip.words.figure!, .page), end = P.width - black + Type.width(l.strip.words.figure!, .page) - Type.inkEnd(l.strip.words.figure!, .page)
        check(week > P.width / 2 + l.strip.camera + Design.Strip.toCamera); near(left(top[1]), end); check(left(top[1]) + top[1].width <= P.width - P.side)
        for w in l.words { let t = Design.type(w.face), at = w.y + t.baseline; check(at == at.rounded(), "\(w.key) at \(at)") }
        func base(_ key: String) -> Double? { l.words.first { $0.key == key }.map { $0.y + Design.type($0.face).baseline } }
        same(base("ticknow"), base("open")); same(base("top.then"), 20)
        // A long name leaves its words their place, in the same line.
        check(l.words.filter { $0.key.hasPrefix("c/") }.allSatisfy { $0.y == l.words.first { $0.key == "c/name" }!.y })
        same(l.words.contains { $0.key == "c/step" }, l.rows.chats.contains { $0.id == "c" }); check(n > 0 || l.rows.chats.count == 3)
    } }
    // Behind who needs the user stands who works, if there is room: first the agents go.
    let agents = (0 ..< 17).map { agent("\($0)", 60) }; var w = chat("w"), v = chat("v"); (w.waits, v.waits) = (true, true)
    same(lines(page([w, v, chat("a")])).beside.work, ", 1 chat"); same(lines(page([w, v, chat("a", kids: agents), chat("b"), chat("c")])).beside.work, ", 3 chats"); same(lines(page([w, v])).beside.work, "")
    same(lines(page([w, chat("a")])).beside.work, "")
    // What the closed line says already is not said twice, and nothing stands behind a countdown.
    let calm = lines(page([chat("q", [span(900, 200)])])); same(calm.strip.words.words, "4 done today"); same(calm.beside.done, nil)
    var counts = lines(page([chat("a")])); counts.strip.words = StripWords(title: "A kite", words: "starts in", figure: "1:48", after: "hover to hold", ruler: 0.5); same(counts.beside.then, nil)
}
/// Runs of every size: the threads of a phase 3 points apart without a hole, their middle on the middle of their rows, or the first one row under the chat's line; phases clearly apart.
@MainActor private func bundles() {
    let L = Design.Lines.self
    for n in [1, 2, 9, 16, 23, 40] { for phases in 1 ... 4 { for back in [0, 3] { for scale in [1.0, 2] {
        // Of each phase some are back, long ago and just now.
        var k = phased((0 ..< phases).map { ("Phase \($0)", min(back, n - 1), $0 == 0 ? n - min(back, n - 1) : max(1, (n - min(back, n - 1)) / ($0 + 1)), n) })
        for i in k.agents.indices where k.agents[i].time.to != nil && i % 2 == 0 { k.agents[i].time.to = now - 1 }
        let what = "\(n) agents, \(phases) phases, \(back) back, \(scale)x"
        var l = lines(page([chat("a", kids: [k]), chat("b")])); l.scale = scale
        let strands: [Strand] = l.picture(at: now).strands.filter { $0.id.hasPrefix("a.r") }, top: Double = l.origin.y + l.rows.chats[0].y + 0.5 + L.row
        let blocks = l.rows.blocks["a.r"]!
        same(blocks.count, phases); var under = -Double.infinity, seen = 0
        for (i, b) in blocks.enumerated() {
            let ys: [Double] = Set(strands.filter { $0.id.hasPrefix("a.r.\(i).") || $0.id == "a.r/\(i)" }.map { Double($0.way.parts.last!.end.y) }).sorted()
            guard let first = ys.first, let last = ys.last else { check(false, "\(what): nothing in \(i)"); continue }
            seen += ys.count
            for (a, c) in zip(ys, ys.dropFirst()) { near(c - a, L.threads.apart) }
            for y in ys { near((y * scale).truncatingRemainder(dividingBy: 1), (ys[0] * scale).truncatingRemainder(dividingBy: 1)) }
            // The rows of its own; the first one also has that of the name.
            let own = Double(2 * b.at + b.rows - 1) / 2 * L.row, wide = Double(b.at + b.rows - 1) / 2 * L.row, middle = (first + last) / 2 - top
            check(abs(middle - own) <= 0.5 || i == 0 && (abs(middle - wide) <= 0.5 || abs(first - top) <= 0.5), "\(what): \(i) has its middle at \(middle), its rows \(own)")
            check(first - under >= (i == 1 ? 7.5 : 9), "\(what): \(first - under) between two phases"); under = last
            let name = l.words.first { $0.key.hasPrefix("a:") && $0.text == b.phase }!; check(abs(name.y + L.up - 0.0 - l.origin.y - l.rows.chats[0].y - L.row - b.words) < 0.01)
        }
        let out = k.agents.count { $0.time.to == nil }
        if out <= 23, phases <= 2 || n < 10 { check(seen >= out, "\(what): \(seen) threads for \(out)") }
        let next = l.rows.chats[1].y - l.rows.chats[0].y - L.row; check(next + top - under >= 18 + 4, "\(what): the next chat \(next + top - under) below")
    } } } }
    // One that leaves: its neighbours close up in half a second, and never by a jump.
    var p = page([chat("a", kids: [phased([("Search", 0, 9, 9)])])]), r = Rows()
    r.look(p) { _ in 1 }
    p.now += 100; p.chats[0].kids[0].agents[4].time.to = p.now; r.look(p) { _ in 1 }
    // First it goes away, and the others close up when it is gone.
    func ys(_ t: Double) -> [String: Double] { Dictionary(Lines(p, rows: r).picture(at: t).strands.filter { $0.id.hasPrefix("a.r.") }.map { ($0.id, Double($0.way.parts.last!.end.y)) }, uniquingKeysWith: { a, _ in a }) }
    var was = ys(p.now), all = was
    same(was.count, 8)
    for i in 1 ... 80 { let t = p.now + 0.01 * Double(i), new = ys(t); for (id, y) in new { check(abs(y - was[id]!) < 0.2, "\(id) jumps by \(y - was[id]!) after \(t - p.now)") }; was = new }
    check(ys(p.now + 0.19).allSatisfy { abs($0.value - all[$0.key]!) < 0.01 })
    let end = was.values.sorted(); for (a, b) in zip(end, end.dropFirst()) { near(b - a, 3) }
    check(all.contains { abs($0.value - was[$0.key]!) > 1 }); all = [:]
}
/// What is back leaves nothing between the threads at work, and on its way back a line and its dot are one: no hole, no dot that hangs beside it.
@MainActor private func returns() {
    let k = phased([("Search", 7, 5, 16), ("Check", 3, 4, 16)]), l = lines(page([chat("a", kids: [k])])), strands = l.picture(at: now).strands.filter { $0.id.hasPrefix("a.r") }
    check(strands.allSatisfy { $0.kind == .purple }, "\(strands.map(\.id))"); same(strands.count { $0.dot != nil }, 2)
    var p = page([chat("a", [span(3000)], kids: [agent("k", 200), agent("m", 900)])]), film: [Shot] = []
    p.chats[0].kids[0].name = "Sows"
    let times = (1 ... 60).map { Double($0) / 60 }
    film = Shot.film(p, times) { p, t in p.chats[0].kids[1].time.to = now }
    guard film.count == times.count else { check(false, "no camera"); return }
    let o = lines(p), y = o.origin.y + o.rows.chats[0].y + 0.5 + 18 * Double(o.rows.chats[0].rows.firstIndex(of: .kid("m"))! + 1), end = o.origin.x + o.width
    for (t, s) in zip(times, film) {
        let ground = s.light(end - 40, y - 7)
        // Along the line from its row up to that of the chat, or to where it is now: from each place to the next one there is light.
        var x = end - 30, at = y, holes = 0
        while x < end - 3 {
            // The brightest place in the column between the two lines; the line above is no part of it.
            let column = stride(from: y - 15, through: y + 1.5, by: 0.5).map { ($0, s.light(x, $0)) }.max { $0.1 < $1.1 }!
            if column.1 - ground < 14 { holes += 1 } else { at = column.0 }
            x += 0.5
            if at < y - 13 { break }
        }
        check(holes <= 1, "\(holes) holes after \(t)")
        // A dot that lies in the air has light around it, but no line beside it.
        for d in stride(from: 3.0, through: 15, by: 1) { let light = s.light(end - 0.5, y - d) - ground; check(t < 0.55 || light < 40, "\(light) hangs \(d) above after \(t)") }
    }
}
/// On a thread two beads close together are one stretch, one alone is round, and nothing jumps between the two.
@MainActor private func strings() {
    func thread(_ acts: [In.Act]) -> Beads {
        var k = run("r", 1, 1700); k.agents[0].acts = acts
        return lines(page([chat("a", [span(1750)], kids: [k])], isWide: true)).picture(at: now).beads["a.r"]![0]
    }
    func seen(_ b: Beads, _ t: Double = now) -> [Beads.Bead] { b.at(t).filter { $0.high > 0 }.sorted { $0.from < $1.from } }
    let one = seen(thread([act(1000, 975)])); same(one.count, 1); near(one[0].to - one[0].from, Design.Bead.thread)
    let long = seen(thread([act(300, 200)])); check(long[0].to - long[0].from > 20)
    let two = seen(thread([act(1000, 975), act(960, 930)])); same(two.count, 2); near(two[0].to, two[1].from); check(two[1].to - two[0].from > 2 * Design.Bead.thread)
    let apart = seen(thread([act(1000, 975), act(700, 675)])); check(apart[1].from - apart[0].to > 6)
    var last: [Beads.Bead]?; let b = thread([act(60, 30), act(22, 0), act(200, 170), act(140, 100)])
    for i in 0 ..< 6000 { let new = b.at(now + 0.05 * Double(i)); if let last { for (x, y) in zip(last, new) where x.high > 0.3 && y.high > 0.3 { check(abs(x.from - y.from) < 0.6 && abs(x.to - y.to) < 0.6, "\(x) \(y) at \(i)") } }; last = new }
}
/// The dots at the end: one size for each kind at any time; none but a line that comes back ends before now.
@MainActor private func ends() {
    var a = chat("a", kids: [agent("k", 160, writes: [span(150)]), agent("m", 450, acts: [act(400)]), .init(id: "s", kind: .command, name: "Serves", time: span(700))]), w = chat("w")
    a.rhythm.writes = [span(100, 95), span(60)]; w.waits = true
    let p = page([a, chat("b"), w, chat("c", kids: [phased([("Search", 4, 5, 9), ("Check", 2, 3, 9)])])]), l = lines(p), strands = l.picture(at: now).strands
    for s in strands { if let d = s.dot { near(d.radius, s.kind == .chat ? Design.Lines.dots.chat : Design.Lines.dots.agent) } }
    for s in strands where s.id.hasPrefix("a") == false && s.id.contains(".r") && Double(s.way.end!.x) < l.origin.x + l.width - 2.2 { let to = s.way.end!; check(strands.contains { o in o.id != s.id && o.way.parts.contains { abs($0.start.y - to.y) < 0.1 && $0.start.x <= to.x && $0.end.x > to.x } }, "\(s.id) ends in the air") }
    // What the camera sees: as wide at half its light, whatever it does and whenever.
    var sizes: [Bool: Set<Double>] = [:]
    for shot in Shot.film(p, stride(from: 0, through: 6, by: 0.75).map { $0 }) { for s in strands { guard let d = s.dot, s.kind != .purple else { continue }
        let x = Double(d.at.x), y = Double(d.at.y), most = shot.light(x, y, 0.5), ground = shot.light(x + 8, y - 6)
        let high = stride(from: -5.0, through: 5, by: 0.25).filter { shot.light(x + 0.5, y + $0) - ground > (most - ground) / 2 }.count
        sizes[s.kind == .chat, default: []].insert(Double(high) / 4)
    } }
    for (isChat, all) in sizes { check(all.max()! - all.min()! <= 0.5, "\(isChat ? "chats" : "agents"): \(all.sorted())") }
}
/// A chat that needs the user: the mark, what it wants, no movement; above those at work and counted first.
@MainActor private func needed() {
    var a = chat("a", kids: [agent("k", 90)]), b = chat("b", [span(33_000)]), c = chat("c", [span(2400)], memory: nil)
    (b.waits, b.wants, b.step) = (true, "Which bed should I plant first?", nil)
    (c.waits, c.wants, c.command, c.step) = (true, "asks for permission", "make planets && open build/orrery.html  --now\nand more", nil)
    c.acts = [act(100)]; a.acts = [act(100)]; (b.since, c.since) = (now - 32_500, now - 1500)
    let p = page([a, b, c]), l = lines(p), top = Lines.strip(p)
    same(l.rows.chats.map(\.id), ["b", "c", "a"])
    same(top.words, "2 need you"); check(top.needs); same(Lines.strip(page([b])).title, "Garden b"); check(!Lines.strip(page([a])).needs)
    let wants = l.words.first { $0.key == "b/step" }!, command = l.words.first { $0.key == "c/step" }!
    same(wants.text, "Which bed should I plant first?"); same(wants.tone, .one); check(["make planets && open build/orrery.html…", "make planets && open build/orrery.html  -…"].contains(command.text), command.text); same(command.tone, .one)
    same(l.words.first { $0.key == "b/name" }!.face, .pageName); same(l.words.first { $0.key == "b/time" }!.text, "9h ago"); same(l.words.first { $0.key == "a/time" }!.text, "20m")
    same(l.marks.map(\.id), ["b", "c"]); for m in l.marks { let its = l.picture(at: now).strands.filter { $0.id.hasPrefix(m.id + "/") }; check(its.allSatisfy { $0.dot == nil }); same(its.last?.kind, .pause); near(its.map { Double($0.way.end!.x) }.max() ?? 0, m.frame.minX) }
    for y in l.marks.map({ Double($0.frame.midY) }) { check(l.picture(at: now).strands.contains { abs(Double($0.way.parts[0].start.y) - Double(y)) < 0.01 }, "\(y) is beside its line") }
    // On the line of "now", where the others have their dot, and nothing in the row moves, not even the light over its words.
    for m in l.marks { near(m.frame.midX, l.uprights[0]); same(m.frame.size, CGSize(width: 2.5, height: 12)) }
    same(Double(l.picture(at: now).strands.first { $0.id == "a" }!.dot!.at.x), l.uprights[0]); same(Set(l.words.filter { ["a/name", "b/name", "c/name"].contains($0.key) }.map(\.x)).count, 1)
    let film = Shot.film(p, [0.2, 1, 2, 3, 4, 5, 6])
    guard film.count == 7 else { check(false, "no camera"); return }
    func moves(_ id: String) -> Double {
        let y = l.origin.y + l.rows.chats.first { $0.id == id }!.y; var most = 0.0
        for (s, t) in zip(film, film.dropFirst()) { for x in stride(from: l.origin.x + 60, to: l.origin.x + 300, by: 0.5) { for d in [-3.0, 0, 0.5, 3] { let v = abs(s.light(x, y + d) - t.light(x, y + d)); most = max(most, v) } } }
        return most
    }
    check(moves("b") < 8 && moves("c") < 8 && moves("a") > 45, "\(moves("b")), \(moves("c")), \(moves("a"))")
    for m in l.marks { check(film[0].light(m.frame.midX, m.frame.midY) > 240, "the mark is \(film[0].light(m.frame.midX, m.frame.midY))") }
    // It begins to need the user while the page is open: it goes up once nobody points at the page.
    var q = page([a, chat("d")]), r = Rows(); r.look(q) { _ in 1 }
    q.chats[1].waits = true; r.look(q) { _ in 1 }; same(r.chats.map(\.id), ["a", "d"]); r.look(q, mayMove: true) { _ in 1 }; same(r.chats.map(\.id), ["d", "a"])
    same(Phrase.exact("ls\n", 200), "ls"); same(Phrase.exact("", 200), ""); check(Phrase.exact(String(repeating: "x", count: 9000), 100).hasSuffix("…") && Type.width(Phrase.exact("rm -rf build/garden", 60), .page) <= 60)
}
/// Left of the "30m" line the time goes on: the longer ago a chat ended, the further left is its ring, and each has a line that comes softly out of the dark.
@MainActor private func older() {
    for isWide in [false, true] {
        let ends: [Double] = [24 * 60, 29 * 60, 52 * 60, 2 * 3600, 4 * 3600, 20 * 3600, 46 * 3600], p = page([]), many = ends.enumerated().map { i, s in chat("\(i)", [span(s + [450.0, 400, 1, 9000][i % 4], s)]) }
        var q = p; q.chats = many + [chat("now", [span(70)])]; if isWide { q.said = [] }
        let l = lines(q), picture = l.picture(at: now), at = ends.indices.map { i in Double(picture.rings.first { $0.id == "\(i)" }?.at.x ?? 0) }
        for (a, b) in zip(at, at.dropFirst()) { check(a - b >= 1.5, "\(at.map { $0 - l.origin.x })") }
        check(at.last! >= l.origin.x + 8)
        guard let shot = Shot.film(q, [0]).first else { check(false, "no camera"); return }
        for place in l.rows.chats {
            let its = picture.strands.filter { $0.id == place.id || $0.id.hasPrefix(place.id + "/") }, y = l.origin.y + place.y + 0.5, ground = shot.light(l.origin.x + 40, l.origin.y - 9)
            let begin = its.map { Double($0.way.parts[0].start.x) }.min() ?? 0, ring = place.id == "now" ? l.uprights[0] : at[Int(place.id)!]
            check(ring - begin >= 9.9 || place.id == "now", "\(place.id) has \(ring - begin) of line")
            let first = shot.light(begin + 0.75, y, 0.4) - ground, later = shot.light(begin + min(8, ring - begin - 3.5), y, 0.4) - ground
            check(first < 0.45 * later && later > 14, "\(place.id) begins with \(first) of \(later)")
            // And goes on so, without a step, also where work began just before the line of half an hour.
            let way = stride(from: 0.75, to: min(8, ring - begin - 3.5), by: 1).map { shot.light(begin + $0, y, 0.4) }
            check(place.id != "0" || zip(way, way.dropFirst()).allSatisfy { $1 - $0 < 0.4 * later }, "\(place.id): \(way)")
        }
    }
    // After an answer the time counts from that.
    var a = chat("a", [span(33_000)]); a.since = now - 130
    same(lines(page([a])).words.first { $0.key == "a/time" }!.text, "2m")
    a.waits = true; a.since = now - 7200; same(lines(page([a])).words.first { $0.key == "a/time" }!.text, "2h ago")
    let s = Scenes.all.first { $0.name == "eight" }!.state, clock = Scenes.clock, t = clock.now.timeIntervalSince1970, id = s.chats.first { $0.state == .working }!.id
    let f = Feed(s, [id: [.init(kind: .ask, from: t - 300, to: t - 200), .init(kind: .run, from: t - 301, to: t - 150), .init(kind: .ask, from: t - 9000, to: t - 8000)]], clock) { _ in false }, line = f.input.chats.first { $0.id == id }!
    near(line.since ?? 0, t - 200); same(line.acts.count, 1)
    // While it waited it did not work: up to the answer its line is thin. What had to be allowed first runs from then on.
    near(line.rounds.dropLast().last?.to ?? 0, t - 300); near(line.rounds.last!.from, t - 200); near(line.acts[0].from, t - 200)
    // One that was just answered here keeps its line, however long it waited.
    let m = Render.model("ask-answered", material: .blend)!; m.run(to: 8); let page = m.stage.panel.page!, its = page.input.chats.first { $0.name == "Garden plan" }!, shown = Lines(page.input, rows: page.rows, isWide: page.isWide), strands = shown.picture(at: page.input.now).strands.filter { $0.id.hasPrefix(its.id) }
    check(strands.contains { $0.kind == .pause && Double($0.way.parts[0].start.x) < shown.origin.x + 1 }, "\(strands.map { ($0.id, $0.kind) })")
    check(strands.contains { $0.kind == .chat && $0.dot != nil && Double($0.way.parts[0].start.x) > shown.origin.x + shown.width - 10 }); same(shown.words.first { $0.key == its.id + "/time" }?.text, "now")
}
/// Written down here once more for all tests of cuts, so that a word missing in the app's own list is found. Of the word itself, without the signs, quotes and brackets around it.
func hangs(_ s: String) -> Bool {
    let last = s.split(separator: " ").last?.lowercased().trimmingCharacters(in: CharacterSet.alphanumerics.inverted.subtracting(CharacterSet(charactersIn: "'’"))) ?? ""
    let numbers: Set<String> = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty",
                                "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety", "hundred", "thousand", "million", "billion", "dozen"]
    if !last.isEmpty, last.allSatisfy({ $0.isNumber || $0 == "," }) { return true }
    return ["a", "an", "the", "and", "or", "but", "of", "to", "for", "with", "in", "on", "at", "from", "by", "my", "your", "his", "her", "its", "our", "their", "whose", "which", "is", "are"].contains(last)
        || last.split(separator: "-").contains { numbers.contains(String($0)) } || ["'s", "’s", "s'", "s’"].contains { last.hasSuffix($0) }
}
/// A sign, a quote or a bracket at the word that points on changes nothing: in the rows, at the left and in the line of a reply, at every width.
@MainActor private func bareWords() {
    let texts = ["Checked all twenty-one files of Orion's belt and moved them over to the new place", "Ran all three: unit, layout and the keys, and they pass on both of the machines",
                 "Fixed the agents' notes and the users’ names in all the lists of the day before", "Moved “your” beans (all three) to Mars's wall and “Orion's” seven stars to the left",
                 "Looked at Orion's, then at the two others, and at each of the seven, one by one",
                 "Checked 60 files, a dozen of them twice, and moved the gardeners' tools and a million seeds", "Waters 3 beds, then (12) more of the gardeners’ rows and 1,200 pots behind the house"]
    var bad: Set<String> = [], seen = 0
    func look(_ s: String) { guard s.hasSuffix("…") else { return }; seen += 1; if hangs(String(s.dropLast())) { bad.insert(s) } }
    for t in texts {
        for room in 30 ..< Int(Type.width(t, .page)) { for orNothing in [false, true] { look(Phrase.fit(t, Double(room), orNothing: orNothing)) } }
        for w in stride(from: 120.0, to: 520, by: 2) { let p = Passage(name: "Seed scout", text: t + ". And more words follow here.", width: w); if p.cut.isCut { look(p.closed) } }
    }
    check(bad.isEmpty, bad.sorted().joined(separator: " | ")); check(seen > 5000, "\(seen)")
    // What only looks like one stays: a word with a hyphen, a quote that ends.
    for (text, cut) in [("Writes the follow-up letter", "Writes the follow-up…"), ("Paints the ‘beds’ green", "Paints the ‘beds’…"), ("Paints 'beds' green", "Paints 'beds'…"), ("Leaves at 5:40 from home", "Leaves at 5:40…"), ("Planted in 2026 by hand", "Planted in 2026…"), ("Is at 60% now", "Is at 60%…"), ("Comes on Dec 3 by train", "Comes on Dec 3…"), ("Reads the list (all of them) again", "Reads the list (all of them)…")] {
        same(Phrase.fit(text, Double(Type.width(cut, .page)) + 1), cut)
    }
}
/// Where words are cut: at the end of a word that says something, on both sides, whatever the length of the name; and names keep their distance from what stands beside them.
@MainActor private func cuts() {
    let texts = ["Which of the four beds beside the wall should I plant first, and what goes into the others?", "Two of the three trains are late, and an hour is lost on each of them", "Watch for four minutes whose plants the lists hold", "All of it is there, and that has been so since the four of them were here", "Your brother's eleven beans need a hundred days, and my sister’s twenty roses fewer", "A greenhouse"]
    func isGood(_ shown: String, _ text: String) -> Bool {
        guard shown.hasSuffix("…") else { return shown == text }
        let bare = String(shown.dropLast()), next = text.dropFirst(bare.count).first
        return text.hasPrefix(bare) && next.map { !$0.isLetter } ?? false && !hangs(bare)
    }
    /// Of a question rather some words that point on than none, but only where every shorter beginning does so, too.
    func isLast(_ shown: String, _ text: String) -> Bool {
        let words = shown.dropLast().split(separator: " ")
        return shown.hasSuffix("…") && words.count > 1 && text.hasPrefix(words.joined(separator: " ") + " ") && words.indices.allSatisfy { hangs(words[...$0].joined(separator: " ")) }
    }
    for n in stride(from: 3, through: 60, by: 3) { for text in texts { for isWide in [false, true] {
        let name = String("The long winter list of every garden between the river and the hills".prefix(n)).trimmingCharacters(in: .whitespaces)
        var w = chat("w", name: name), a = chat("a", kids: [agent("k", 90, name, since: 80, failed: 12), agent("m", 80, "Sows")], name: name), d = chat("d", [span(5000, 900)], name: name)
        (w.waits, w.wants, w.since, d.said) = (true, text, now - 400, text); a.step = .init(words: text, since: nil); a.kids[0].step!.words = text
        let l = lines(page([w, a, d], isWide: isWide))
        for (key, must) in [("w/step", true), ("a/step", false), ("a.k/step", false), ("d/step", false)] {
            let shown = l.words.first { $0.key == key }?.text ?? ""
            check(isGood(shown, text) || shown.isEmpty && !must || shown == "needs you" || key == "w/step" && isLast(shown, text), "\(key) after \(name): \(shown)")
        }
        check(l.words.contains { $0.key == "w/step" && $0.text != "needs you" } || n > 40, "\(name): only that it needs you")
        // Beside the name of an agent.
        for id in ["a.k", "a.m"] { let step = l.words.first { $0.key == id + "/step" }!, its = l.words.first { $0.y == step.y && $0.key.hasSuffix("/name") }!; check(step.x - its.x - its.width >= 16, "\(its.text) | \(step.text)") }
    } } }
    // The left, at every length.
    for text in texts { for n in 1 ... 12 {
        var p = page([]); p.said = [In.Said(id: "s", name: "Compost", words: String(repeating: "Rain ", count: n) + text + " " + texts.joined(separator: " "), at: now, key: "k")]
        let line = Aside(p, bar: nil).words.first { $0.key == "s.said" }!.text; check(line.hasSuffix("…") && !hangs(String(line.dropLast())), line)
    } }
    same(Phrase.fit("Four books are ordered, one is on its way", Type.width("Four books are ordered, one is on…", .page)), "Four books are ordered…"); same(Phrase.fit("Watch for four minutes", Type.width("Watch for four…", .page) + 1), "Watch…")
    for (text, cut) in [("Placing Orion's seven stars", "Placing…"), ("Moves your beans to the wall", "Moves…"), ("Digs beds for eleven beans", "Digs beds…"), ("Reads a hundred seed lists", "Reads…"), ("Paints the children’s swing red", "Paints…"), ("Counts twenty beans", "Counts…")] {
        let words = text.split(separator: " "); for n in words.indices.dropFirst().dropLast() { let part = words.prefix(n + 1).joined(separator: " "); if hangs(part) { same(Phrase.fit(text, Type.width(part + "…", .page) + 0.5), cut); break } }
    }
    same(Phrase.exact("make planets && open build/orrery.html", Type.width("make planets && open buil…", .page)), "make planets && open…")
}
/// The same from the state of the core on: after nine hours, and what only Claude can answer.
@MainActor private func needsFeed() {
    let s = Scenes.all.first { $0.name == "eight" }!, clock = Scenes.clock, f = Feed(s.state, [:], clock) { _ in false }, l = lines(f.input)
    same(f.input.chats.filter(\.waits).map(\.id), ["beds", "money", "orrery"]); same(l.marks.map(\.id), ["beds", "money", "orrery"])
    same(Lines.strip(f.input).words, "3 need you"); same(["beds", "money", "orrery"].map { id in l.words.first { $0.key == id + "/step" }?.text }, ["Which bed should I plant first?", "asks for permission", "make planets && open build/orrery.html"])
    check(["beds", "money", "orrery"].allSatisfy { f.stops[Feed.chat($0)] != nil })
    // "Later" only takes the question away, not the chat's row.
    let m = Model(place: Place(Render.macBook), material: .blend, clock: { clock })
    (m.state, m.asks, m.yesterday, m.canShow, m.feed) = (Scenes.seen(s.state), [], Scenes.yesterday, false, Feed.init)
    m.send(.time, at: 0); m.run(to: 1); m.send(.shortcut, at: 1); m.run(to: 3)
    same(m.scene?.sheet?.page?.input.chats.filter(\.waits).count, 3)
}
/// What a result is called on the page, for somebody who never heard of a push: of every kind, whatever was typed.
@MainActor private func called() {
    let kinds: [Outcome.Kind] = [.files, .page, .push, .merge, .request, .accepted], clock = Scenes.clock
    for branch in [nil, "dev"] { for typed in [nil, "Commit, push and open the pull request"] {
        var s = Scenes.state(chats: []); s.earlier = Scenes.past(1)
        s.earlier![0].results = kinds.enumerated().map { n, k in Outcome(at: clock.now - 9000 + 60 * Double(n), kind: k, name: k == .files || k == .page ? nil : typed, branch: branch) }
        let input = Feed(s, [:], clock) { _ in false }.input
        let says: [String?] = input.chats.flatMap(\.results).map { r in lines(input, bar: r.key).words.first { $0.key.hasSuffix("/result") }?.text }, into = branch == nil ? "Accepted on GitHub" : "Accepted into dev"
        same(says, ["Shown to you", "Published", "Sent to GitHub", into, "Ready to look at on GitHub", into])
        check(!says.contains { t in ["push", "merge", "pull request", "commit"].contains { t?.lowercased().contains($0) ?? true } }, "\(says)")
    } }
    same(Feed.called(.files, "The three beds", nil), "The three beds")
}
/// One that needs the user, chats at work and quiet ones on one page.
@MainActor private func together() {
    let f = Feed(Scenes.mixed, [:], Scenes.clock) { _ in false }, l = lines(f.input), chats = l.rows.chats.map(\.id)
    same(Array(chats.prefix(3)), ["beds", "orrery", "stars"]); check(chats.count >= 6, "\(chats)")
    same(l.marks.map(\.id), ["beds"]); same(l.picture(at: f.input.now).rings.count, chats.count - 3)
    let ys = l.rows.chats.map(\.y); check(zip(ys, ys.dropFirst()).allSatisfy { $1 - $0 >= 18 })
    // What it asks stands at the right only.
    let asks = "Which bed should I plant first?"
    same(l.words.filter { $0.text == asks }.count, 1); check(!f.input.said.contains { $0.words.contains(asks) }, "\(f.input.said.map(\.words))")
}
/// From the inbox to the picture: what nobody has read yet is brighter.
@MainActor private func unread() {
    var bright: [Double] = []
    for isRead in [false, true] {
        let m = Model(place: Place(Render.macBook), material: .blend, clock: { Scenes.clock })
        var state = Scenes.state(chats: Scenes.replies(2)); for i in state.inbox.replies.indices { state.inbox.replies[i].isRead = isRead || i > 0 }; state.inbox.waiting = []
        (m.state, m.asks, m.yesterday, m.canShow, m.feed) = (state, [], Scenes.yesterday, false, Feed.init)
        guard let camera = Camera(size: Render.macBook.frame.size, scale: 2, backdrop: nil) else { check(false, "no camera"); return }
        camera.look(at: m.stage)
        m.send(.time, at: 0); m.run(to: 1); m.send(.shortcut, at: 1); m.run(to: 3)
        guard let input = m.scene?.sheet?.page?.input, input.said.count == 2 else { check(false, "no page"); return }
        same(input.said.map(\.isNew), [!isRead, false])
        let spot = Aside(input, bar: nil).spots[0].frame, box = spot.offsetBy(dx: m.place.origin + m.stage.panelAt, dy: 0), w = Int(box.width * 2), h = Int(box.height * 2)
        guard let image = camera.shoot(box, at: 3) else { check(false, "no picture"); return }
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        // The words, below the name: as bright as their brightest parts.
        let ink = stride(from: w * 4 * 40, to: bytes.count, by: 4).map { Double(bytes[$0]) }.sorted(); bright.append(ink[ink.count * 98 / 100])
    }
    check(bright[0] > bright[1] + 20, "read \(bright[1]), not read \(bright[0])")
}
/// No words of a step for less than three seconds, however often they change or are missing in between.
@MainActor private func calm() {
    var c = Changes(), shown = "", since = 0.0, first = true, count = 0
    for i in 0 ... 600 {
        let t = 0.1 * Double(i), n = Int(t / 0.7)
        var k = agent("k", 300); k.step = n % 3 == 2 ? nil : .init(words: "Does \(n)", since: nil)
        let words = c.look(lines(page([chat("a", kids: [k])])).words, at: t, isFresh: i == 0).first { $0.key == "a.k/step" }?.text ?? ""
        if words != shown { if !first { check(t - since >= 2.99, "\(shown) for \(t - since)"); count += 1 }; (shown, since, first) = (words, t, false) }
    }
    check(count >= 12, "\(count) changes in a minute")
}
@MainActor private func pointed() {
    let p = page([chat("a", kids: [agent("k", 60)], memory: 230_000), chat("b", memory: nil)]), l = lines(p, bar: Feed.gauge("a"))
    same(l.words.first { $0.key == "a/result" }?.text, "230k of 370k, then summarized"); check(!l.words.contains { $0.key == "a/step" } && l.words.contains { $0.key == "b/step" })
    check(!lines(p).words.contains { $0.text.contains("230k") })
    // The name stays, and beside a long one at least the two figures do.
    for n in stride(from: 3, through: 60, by: 3) { for tool in [nil, "Codex"] {
        let name = String("The long winter list of every garden between the river and the hills".prefix(n)).trimmingCharacters(in: .whitespaces)
        var c = chat("a", memory: 230_000, name: name); c.tool = tool
        let l = lines(page([c, chat("d", [span(5000, 900)])]), bar: Feed.gauge("a")), its = l.words.first { $0.key == "a/name" }, says = l.words.first { $0.key == "a/result" }
        check(its.map { $0.text == name || $0.text.hasSuffix("…") } ?? false, "\(name) is gone"); check(["230k of 370k, then summarized", "230k of 370k…"].contains(says?.text), "\(says?.text ?? "nothing") after \(name)")
        check(says.map { $0.x + $0.width <= l.gauges[0].x - 8 + 0.01 && $0.x >= (its?.x ?? .infinity) + (its?.width ?? 0) + 5 } ?? false, "\(name) has no room")
        check(n > 9 || its?.text == name && (tool != nil || says!.text.hasSuffix("summarized")), "\(name) is cut")
    } }
    // Whole also beside the longer times of a quiet chat.
    let quiet = lines(page([chat("a", memory: 230_000), chat("d", [span(5000, 900)])]), bar: Feed.gauge("a")), its = quiet.words.first { $0.key == "a/result" }!
    check(its.text.hasSuffix("summarized") && its.x + its.width <= quiet.gauges[0].x - 8, its.text)
    let place = Place(Render.macBook), keys = [Feed.chat("a"), Feed.gauge("a"), Feed.chat("b"), Feed.gauge("b")]
    let sheet = Layout(p, rows: l.rows, Dictionary(uniqueKeysWithValues: keys.map { ($0, Stop(key: $0, item: "c", says: "", act: .nothing)) }), bar: nil, at: place), g = sheet.spots.first { $0.stop.key == Feed.gauge("a") }!, c = sheet.spots.first { $0.stop.key == Feed.chat("a") }!
    check(c.bar.contains(g.bar) && g.bar.width < c.bar.width / 3); check(!sheet.spots.contains { $0.stop.key == Feed.gauge("b") })
    same(p.spoken(Feed.gauge("a")), "Garden a. 230k of 370k, then summarized")
}

/// How full a memory is: at least a round dot, never more than the bar, and on its way there soft in both directions.
@MainActor private func bars() {
    let panel = Panel(); var p = page([chat("a", [span(300)], memory: 230_000)]), rows = Rows(), t = 100.0
    func show(_ after: Double, _ change: (inout In) -> Void = { _ in }) { t += after; p.now += after; change(&p); rows.look(p) { Lines.said($0, p, isWide: p.isWide) }; panel.show(PanelPage(input: p, rows: rows, bar: nil), at: t) }
    func moves(_ l: CALayer?, _ key: String) -> (from: Double, to: Double, long: Double)? { (l?.animation(forKey: key) as? CABasicAnimation).map { (($0.fromValue as! NSNumber).doubleValue, ($0.toValue as! NSNumber).doubleValue, $0.duration) } }
    func bar(_ id: String = "a") -> GaugeLayer? { panel.shownBars[id] }
    show(0); same(bar()?.layer.frame.size, CGSize(width: 42, height: 3)); near(Double(bar()!.fill.frame.width), 42 * 230 / 370); near(Double(bar()!.fill.frame.minX), 0); same(bar()!.fill.cornerRadius, 1.5)
    check(moves(bar()?.fill, "bounds.size.width") == nil, "it moves when the page opens")
    var was = 42.0 * 230 / 370
    for memory in [330_000, 500_000, 40_000, 0, 230_000] {
        show(1) { $0.chats[0].memory = memory }
        let wide = max(3, min(42, 42 * Double(memory) / 370_000)), its = moves(bar()?.fill, "bounds.size.width")
        near(Double(bar()!.fill.bounds.width), wide); near(its?.from ?? 0, was); near(its?.to ?? 0, wide); check(its?.long ?? 0 >= 0.4, "\(memory) in one jump")
        was = wide
    }
    // Right after a summary nobody knows. It comes back as it was, and goes to where it is now.
    show(1) { $0.chats[0].memory = nil; $0.chats[0].whole = nil }; check(bar() == nil)
    show(4) { $0.chats[0].memory = 40_000; $0.chats[0].whole = 370_000 }; show(3.5); near(moves(bar()?.fill, "bounds.size.width")?.from ?? 0, was); near(Double(bar()!.fill.bounds.width), 42 * 40 / 370)
    // Another chat ends: both bars go to the new edge, and the quiet one is as dim as its line.
    show(1) { $0.chats.append(chat("b", [span(200)])) }
    let x = bar()!.layer.position.x; show(1) { $0.chats[1].isDone = true; $0.chats[1].rounds[0].to = $0.now }
    check(bar()!.layer.position.x < x - 10); same(bar()!.layer.position.x, bar("b")!.layer.position.x); check(moves(bar()?.layer, "position.x") != nil)
    near(Double(bar("b")!.layer.opacity), Design.Panel.quiet.line); same(bar()!.layer.opacity, 1)
    panel.reducedMotion = true; show(1) { $0.chats[0].memory = 300_000 }; near(Double(bar()!.fill.bounds.width), 42 * 300 / 370)
    panel.clear(); check(panel.shownBars.isEmpty)
    show(1); show(1) { $0.chats[0].memory = 40_000 }; check(moves(bar()?.fill, "bounds.size.width") == nil, "less motion")
}
/// Where a figure changes, everything beside it that stays the same is fully there in every picture, as the camera sees it.
@MainActor private func stays() {
    func its(_ done: Int, _ failed: Int) -> In { page([chat("a", kids: [phased([("Search", done, 16 - done, 16)]), agent("k", 90, "Sows", since: 100, failed: failed), agent("m", 80, "Rakes")])]) }
    let old = its(7, 8), new = its(8, 9), was = lines(old).words, words = lines(new).words, times = stride(from: 0, through: 4.4, by: 1.0 / 30).map { $0 }
    let shots = Shot.film(old, times) { p, _ in p.chats = new.chats }
    guard shots.count == times.count else { return check(false, "no camera") }
    var parts = 0
    for w in words { guard let o = was.first(where: { $0.key == w.key }), o.text != w.text, !w.key.hasSuffix("/clock") else { continue }
        let before = String(zip(w.text, o.text).prefix { $0 == $1 }.map(\.0)), after = String(zip(w.text.reversed(), o.text.reversed()).prefix { $0 == $1 }.map(\.0).reversed()), x = left(w)
        for (from, to) in [(x, x + Type.width(before, w.face)), (x + w.width - Type.width(after, w.face), x + w.width)] where to - from > 4 {
            parts += 1
            // Most of its light in each picture; a glimmer may add to it.
            let ink = shots.map { s in stride(from: from + 1, to: to - 0.5, by: 0.5).reduce(0.0) { sum, x in sum + stride(from: w.y + 2, to: w.y + 15, by: 0.5).reduce(0.0) { $0 + max(0, s.light(x, $1) - 40) } } }
            let low = ink.min()!, usual = ink.sorted()[ink.count / 2]
            check(usual > 100 && low > 0.9 * usual, "\(o.text) to \(w.text): \(low) of \(usual) at \(times[ink.firstIndex(of: low)!]) s")
        }
    }
    check(parts >= 2, "\(parts)")
}
/// An agent that came back keeps its name; beside it stands what it brought, and how long ago that was.
@MainActor private func brings() {
    for (since, says) in [(20.0, "now"), (70, "1m ago"), (4000, "1h ago")] {
        var k = agent("k", 5000, to: since, "Waters the beds", since: 5000, failed: 5); k.brought = "The beds beside the wall are dry again, and the others will be on Sunday"
        let l = lines(page([chat("a", kids: [k, agent("m", 50)])])), its = l.words.filter { $0.key.hasPrefix("a:.k/") || $0.key.hasPrefix("a.k/") }, time = its.first { $0.key == "a:.k/time" }!, step = its.first { $0.key == "a.k/step" }
        same(its.first { $0.key == "a:.k/name" }?.text, "Waters the beds"); same(time.text, says); same(its.count, 3)
        guard let step else { check(false, "\(its)"); continue }
        check(step.text.hasPrefix("The beds beside"), step.text); near(step.x, l.words.first { $0.key == "a.m/step" }!.x); check(step.x + step.width <= left(time) - Design.Lines.beside + 0.01, "\(step.text) | \(says)")
        same(l.words.first { $0.key == "a:.m/time" }?.text, "now")
    }
}
/// When an agent comes back, its time and what it brought change in the same moment, also if its step had only just changed.
@MainActor private func comesBack() {
    var p = page([chat("a", kids: [agent("k", 300, "Waters the beds"), agent("m", 50)])]), changes = Changes(), seen: Set<String> = [], isOver = false
    for i in 0 ... 60 {
        let t = Double(i) / 10
        if i == 5 { p.chats[0].kids[0].step?.words = "Fills the can" }
        if i == 38 { p.chats[0].kids[0].time.to = p.now; p.chats[0].kids[0].step = nil; p.chats[0].kids[0].brought = "The beds are dry" }
        let its = changes.look(lines(p).words, at: t, isFresh: i == 0), time = its.first { $0.key == "a:.k/time" }?.text, step = its.first { $0.key == "a.k/step" }?.text
        seen.insert("\(step ?? "nothing"), \(time ?? "nothing")"); isOver = time == "now"
    }
    same(seen.count, 3); check(isOver && seen.contains("Fills the can, 5m") && seen.contains("The beds are dry, now"), "\(seen)")
}
/// The second column moves when an agent with a longer name comes. Words that stand there for their three seconds go along.
@MainActor private func moveAlong() {
    var p = page([chat("a", kids: [agent("k", 300, "Sows"), agent("m", 200, to: 100, "Digs")])]), changes = Changes()
    p.chats[0].kids[1].brought = "The holes are deep enough"
    func at(_ key: String, _ all: [Word]) -> Word? { all.first { $0.key == key } }
    let old = changes.look(lines(p).words, at: 0, isFresh: true)
    p.chats[0].kids[0].step?.words = "Fills the can"; p.chats[0].kids[1].brought = "Wide enough, too"; p.chats[0].kids.append(agent("n", 1, "Waters all of the long beds"))
    let new = lines(p).words, held = changes.look(new, at: 1, isFresh: false)
    for key in ["a.k/step", "a.m/step"] {
        same(at(key, held)?.text, at(key, old)?.text); check(at(key, new)!.x > at(key, old)!.x + 20, "the column stands still")
        near(at(key, held)?.x ?? 0, at(key, new)!.x)
    }
    for key in ["a:.k/time", "a:.m/time"] { near(at(key, held)?.x ?? 0, at(key, new)!.x) }
}
/// While the black grows or draws back no letter is cut hard at its edges: what stands there is dark, and at rest there is no mask at all.
@MainActor private func dusk() {
    let p = page(everything()), stage = Stage(place: Place(Render.macBook), material: .blend), P = Design.Panel.self
    guard let camera = Camera(size: Render.macBook.frame.size, scale: 2, backdrop: nil) else { return check(false, "no camera") }
    camera.look(at: stage)
    var rows = Rows(); rows.look(p) { Lines.said($0, p, isWide: p.isWide) }
    stage.show(Scene(strip: StripWords(words: ""), sheet: Layout(p, rows: rows, [:], bar: nil, at: stage.place), bar: nil), at: 1, jump: true); stage.tick(1)
    let box = CGRect(x: stage.place.origin + stage.panelAt, y: 0, width: P.width, height: P.height)
    func shoot(_ r: Double, _ bottom: Double) -> Shot? {
        stage.panel.draw(0, r, bottom, form: 1)
        guard let image = camera.shoot(box, at: 1) else { return nil }
        var bytes = [UInt8](repeating: 0, count: 1736 * 648 * 4)
        CGContext(data: &bytes, width: 1736, height: 648, bitsPerComponent: 8, bytesPerRow: 1736 * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.draw(image, in: CGRect(x: 0, y: 0, width: 1736, height: 648))
        return Shot(bytes: bytes, wide: 1736, scale: 2)
    }
    guard let whole = shoot(P.width, P.height) else { return check(false, "no camera") }
    check(stage.panel.root.all.allSatisfy { !($0.mask === stage.panel.dusks.0 || $0.mask === stage.panel.dusks.1) }, "a mask at rest")
    var inks = 0
    for bottom in [120.0, 163, 200, 247] { guard let cut = shoot(P.width, bottom) else { continue }
        // From the lower edge up, in the black and in the window, whose own edge is 8 points higher.
        for (xs, edge) in [(stride(from: 24.0, to: 320, by: 0.5), bottom), (stride(from: 480.0, to: 800, by: 0.5), bottom - 8)] { for x in xs { for up in [2.0, 5, 30, 40] {
            let full = whole.light(x, edge - up), now = cut.light(x, edge - up); guard full > 120 else { continue }
            inks += 1
            check(up < 10 ? now < 0.55 * full : now > 0.9 * full, "\(now) of \(full) at \(x), \(up) above the edge at \(bottom)")
        } } }
    }
    check(inks > 100, "\(inks)")
    guard let cut = shoot(600, P.height) else { return }
    for y in stride(from: 40.0, to: 300, by: 0.5) { for x in stride(from: 588.0, to: 591, by: 0.5) { let full = whole.light(x, y); check(full < 120 || cut.light(x, y) < 0.6 * full, "\(cut.light(x, y)) of \(full) at the right edge, \(y)") } }
}

@MainActor let orderTests: [Test] = [
    ("order: no line has a hole from its beginning to its end, and nothing on one is darker than its pause", { noHole() }),
    ("order: a line is as bright where it leaves and closes as in its middle", { joins() }),
    ("order: one edge for each column, whatever stands in it", { columns() }),
    ("order: the upright lines stand where the clock puts what happened then", { uprights() }),
    ("order: the same distance between any two chats, as a camera measures it from the lowest line of one to that of the next", { distances() }),
    ("order: a run shows a row for each phase, and its threads beside it", { parallel() }),
    ("order: what goes first when the page is one, two and five rows too full", { full() }),
    ("order: runs of any size have threads three points apart, without a hole, from one row under the line on", { bundles() }),
    ("order: what is back leaves nothing behind, and its line and its dot go back as one", { returns() }),
    ("order: beads close together on a thread are one stretch, and one alone is round", { strings() }),
    ("order: one size for the dots of a kind, and no line ends square", { ends() }),
    ("order: no words of a step for less than three seconds", { calm() }),
    ("order: pointing at the memory says how much it is, and only that", { pointed() }),
    ("order: the bar of a memory goes softly to where it is, also back", { bars() }),
    ("order: a chat that needs the user has the mark and says what it wants, above the others, and rests", { needed() }),
    ("order: the longer ago a chat ended the further left is its ring, and none stands alone", { older() }),
    ("order: a cut ends at a word that does not point on, and names keep their distance", { cuts() }),
    ("order: no sign, quote or bracket hides a word that points on", { bareWords() }),
    ("order: when an agent comes back its time and its words change together", { comesBack() }),
    ("order: words that are held go along when their column moves", { moveAlong() }),
    ("order: an agent that came back keeps its name beside what it brought", { brings() }),
    ("order: beside a figure that changes everything stays, in every picture", { stays() }),
    ("order: no line is cut hard while the black moves", { dusk() }),
    ("order: whoever needs the user stands there, from the state of the core on", { needsFeed() }),
    ("order: chats that need the user, that work and that rest, on one page", { together() }),
    ("order: results are called by what they mean", { called() }),
    ("order: what nobody has read is brighter, from the inbox to the picture", { unread() }),
    ("order: every thread begins on the line it leaves, as the camera sees it", { begins() }),
    ("order: every row at work is alive, also one whose step has been running for long", { alive() }),
    ("order: the texts of the top line keep their distance, and every baseline is a whole point", { topLine() }),
]
