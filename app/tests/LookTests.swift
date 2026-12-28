import AppKit
@testable import HubCore

// The same thing looks the same everywhere: one width, one foot, one time beside the name, whole lines, whole words. Measured, not looked at.

private typealias S = Scenes
private typealias P = Design.Plates
private typealias A = Design.Arrive

@MainActor private func scene(_ name: String, at t: Double = 9, screen: ScreenFacts = Render.macBook) -> Model {
    let m = Render.model(name, material: .blend, screen: screen)!
    m.run(to: t)
    return m
}
/// This question over the closed notch, with the keys.
@MainActor private func ask(_ a: Ask, _ c: Chat = S.permission) -> Model {
    let m = Render.model("closed-quiet", material: .blend)!
    m.run(to: 1); m.canShow = true
    (m.state, m.asks) = (S.state(chats: [S.chat(c, asks: a)]), [a])
    m.send(.time, at: 1); m.run(to: 3); m.send(.keys, at: 3); m.run(to: 4)
    return m
}
/// This reply, opened under the notch.
@MainActor private func reply(_ text: String, screen: ScreenFacts = Render.macBook) -> Model {
    let m = Render.model("closed-quiet", material: .blend, screen: screen)!
    var c = S.chat("kiln", "Kiln", .done, 0, last: text)
    c.opens = Opens(now: true, because: "", at: S.clock.now + 1)
    m.canShow = true; m.startsFresh(); m.refresh(at: 0)
    m.state = S.state(chats: [S.working, c]); m.refresh(at: 0.1); m.changed?(); m.run(to: 1.5)
    S.point(m, 0, at: 1.5); m.run(to: 4)
    return m
}
/// What stands at the foot of a question.
@MainActor private func foot(_ m: Model) -> String? { m.stage.asking.runs["hint"]?.text }
/// Every line of words that can be seen: where it stands in the window, and its baseline.
@MainActor private func words(_ m: Model) -> [(String, CGRect, Double)] {
    func seen(_ l: CALayer) -> Double { l.isHidden ? 0 : Double(l.opacity) * (l.superlayer.map(seen) ?? 1) }
    return m.stage.root.all.compactMap { l in
        guard let l = l as? PieceLayer, case .text = l.piece.kind, let r = l.piece.runs.first, !r.text.isEmpty, let over = l.superlayer, seen(l) > 0.3 else { return nil }
        let at = over.convert(l.position, to: m.stage.root), wide = l.piece.runs.map { $0.x + $0.set.width }.max()!
        return (l.piece.runs.map(\.text).joined(), CGRect(x: at.x, y: at.y, width: wide, height: Double(r.height)), at.y + l.size!.baseline)
    }.sorted { ($0.1.minY, $0.1.minX) < ($1.1.minY, $1.1.minX) }
}
/// The words at the left of the camera.
@MainActor private func beside(_ m: Model) -> String { m.stage.stripRuns.filter { $0.1.x < m.place.camera.lowerBound }.sorted { $0.1.x < $1.1.x }.map(\.0.text).joined() }
/// The surfaces of the answers, from the top.
@MainActor private func surfaces(_ m: Model) -> [CGRect] {
    m.stage.asking.root.all.compactMap { $0 as? PlateLayer }.filter { !$0.isHidden }.compactMap { ($0.sublayers?.first as? CAShapeLayer)?.path?.boundingBoxOfPath }.sorted { $0.minY < $1.minY }
}

@MainActor let lookTests: [Test] = [
    // MARK: closed
    ("the black has one width in every state, as far on both sides of the camera", {
        for name in S.all.map(\.name) where name.hasPrefix("closed") || name.hasPrefix("count") || name.hasPrefix("arrive") || name == "words-missing" {
            let m = scene(name), eye = Eye(m)
            guard let s = eye.sides([16])[0] else { check(false, name); continue }
            near(s.0 + m.place.origin, 505, 0.5); near(s.1 + m.place.origin, 1006, 0.5)
            near(Double(m.place.camera.lowerBound) - s.0, s.1 - Double(m.place.camera.upperBound), 0.5)
            // Nothing written there goes under the camera or comes near the edge.
            for (t, f, _) in words(m) where f.minY < m.place.band - 8 { check(f.minX >= s.0 + 13 && f.maxX <= Double(m.place.camera.lowerBound) - 7 || f.minX >= Double(m.place.camera.upperBound) + 7 && f.maxX <= s.1 - 13 + 1, "\(name): \(t) at \(f)") }
        }
    }),
    ("work, nothing at work and somebody who waits differ at first sight", {
        let work = scene("closed-working"), done = scene("closed-quiet"), needs = scene("closed-one")
        same([beside(work), beside(done), beside(needs)], ["Star map, 3 agents", "3 done today", "Garden plan asks you"])
        @MainActor func ink(_ m: Model) -> Double { let b = CGRect(x: m.place.black.lowerBound + 14, y: 8, width: 120, height: 18); return Eye(m).see(b).joined().max()! }
        check(ink(work) > 0.85 && ink(needs) > 0.85 && ink(done) < 0.75, "\(ink(work)) \(ink(needs)) \(ink(done))")
        // The white mark stands beside what waits, and nowhere else.
        @MainActor func mark(_ m: Model) -> Bool { Eye(m).see(CGRect(x: m.place.black.lowerBound + 2, y: 12, width: 8, height: 8)).joined().contains { $0 > 0.9 } }
        same([mark(work), mark(done), mark(needs)], [false, false, true])
    }),
    ("the closed line and every line at rest stand on whole points", {
        for name in ["closed-working", "arrive-open", "arrive-tall", "ask-two", "ask-four", "ask-form", "ask-perm", "ask-perm3", "ask-own", "own-edit", "ask-huge"] {
            for (t, _, b) in words(scene(name)) where !t.isEmpty { check(abs(b - b.rounded()) < 0.001, "\(name): \(t) stands at \(b)") }
        }
        for (_, f, b) in words(scene("closed-working")) where f.minY < 30 { same(b, 20) }
    }),
    // MARK: a question
    ("every answer has the same edges; the chosen one is only lit, and held it gives way inwards", {
        for name in ["ask-four", "ask-any", "ask-form", "ask-perm"] {
            let m = scene(name), a = m.stage.asking, all = a.voices(m.scene!.sheet!.spots).filter { $0.key.contains(":r") }
            check(all.count >= 2, name)
            for f in surfaces(m) { near(f.minX, 0, 0.01); near(f.width, P.width, 0.01) }
            check(m.stage.asking.root.all.allSatisfy { $0.shadowOpacity == 0 }, "\(name): a shadow makes one look bigger")
        }
        let m = scene("ask-four", at: 5)
        @MainActor func wide() -> [Double] { surfaces(m).map { Double($0.width) } }
        let before = wide()
        m.send(.key(.press), at: 5); m.run(to: 5.6)
        let held = wide()
        check(held[0] < before[0] - 1, "\(before[0]) \(held[0])"); same(Array(held.dropFirst()), Array(before.dropFirst()))
        for t in stride(from: 5.6, to: 6.4, by: 0.02) { m.run(to: t); check(wide()[0] <= before[0] + 0.01, "wider at \(t)") }
    }),
    ("one foot line: what Enter does with the chosen answer at the left, then Later and Open Claude at the right", {
        let m = scene("ask-perm", at: 5)
        same(foot(m), "Hold Enter to allow")
        m.send(.key(.down), at: 5); m.run(to: 6)
        same(foot(m), "Hold Enter to deny")
        m.send(.key(.press), at: 6); m.run(to: 6.6); same(foot(m), "Release to deny")
        same(foot(scene("ask-four")), "Hold Enter to answer"); same(foot(scene("ask-hold")), "Release to answer")
        // Without the keys nothing is said about them.
        same(foot(scene("own-permission")), nil)
        for name in ["ask-two", "ask-four", "ask-any", "ask-form", "ask-perm", "ask-perm3", "ask-huge", "own-edit"] {
            let m = scene(name), a = m.stage.asking, all = words(m), hint = all.first { $0.0 == foot(m) }
            guard let hint else { check(false, "\(name): no foot"); continue }
            let last = a.voices(m.scene!.sheet!.spots).filter { Double($0.frame.width) == P.width }.map(\.frame.maxY).max()!
            // The same distance under what is above, whatever that is.
            near(hint.1.minY - last, P.foot - P.line + (name == "ask-form" ? 0 : P.between + P.last), 0.01)
            guard name != "own-edit" else { continue }
            let later = all.first { $0.0 == "Later" }!.1, claude = all.first { $0.0 == "Open Claude" }!.1
            check(hint.1.minY == later.minY && later.minY == claude.minY && hint.1.maxX < later.minX && later.maxX < claude.minX, name)
        }
        // The same below a reply.
        let r = scene("arrive-open"), f = words(r).filter { ["Hold Enter to dismiss", "Open Claude"].contains($0.0) }
        same(f.map(\.0).sorted(), ["Hold Enter to dismiss", "Open Claude"]); same(Set(f.map(\.1.minY)).count, 1)
        let h = scene("arrive-hold"); check(words(h).contains { $0.0 == "Release to dismiss" })
    }),
    ("since when stands beside the name, and how far a form is keeps its place without touching it", {
        for (name, says) in [("ask-four", "asked 9h ago"), ("ask-form", "asked 9h ago"), ("ask-perm", "asked 4m ago"), ("own-long-name", "asked 4m ago")] {
            let m = scene(name), all = words(m), title = m.stage.asking.question!.name
            guard let t = all.first(where: { $0.0 == says }), let n = all.first(where: { title.hasPrefix($0.0.replacingOccurrences(of: "…", with: "")) || $0.0 == title }) else { check(false, "\(name): \(all.map(\.0))"); continue }
            check(t.1.minY == n.1.minY && t.1.minX > n.1.minX + 20, name)
        }
        let long = "The whole garden behind the old house with all of its beds"
        var q = scene("ask-form").stage.asking.question!
        q.name = long
        let s = PlateSet(q)
        same(s.first.map(\.text).dropFirst().map { $0 }, ["asked 9h ago", "1 of 4"])
        for (a, b) in zip(s.first, s.first.dropFirst()) { check(a.x + a.set.width + 8 <= b.x, "\(a.text) touches \(b.text)") }
        near(s.first[2].x + s.first[2].set.width, P.width, 1)
    }),
    ("names are cut between words once the room is used, a path loses its middle and never its last part", {
        var q = scene("ask-perm").stage.asking.question!
        (q.name, q.place) = ("Orrery with all planets and the moons", "/work/orrery")
        let one = PlateSet(q).first
        same(one[2].text, "/work/orrery")
        let shown = one[0].set.lines[0].text
        check(shown.hasSuffix("…") && q.name.hasPrefix(shown.dropLast() + " "), shown)
        check(one[1].x - one[0].x - one[0].set.width < 24, "room is left beside the name")
        q.name = "Orrery"; same(PlateSet(q).first[0].set.lines[0].text, "Orrery")
        let deep = "/work/projects/gardens/glasshouse/orrery-with-planets"
        for w in stride(from: 60.0, to: 340, by: 7) {
            let p = Type.path(deep, .page, width: w)
            check(Type.width(p, .page) <= w && (w < 160 || p.hasSuffix("/orrery-with-planets")), "\(w): \(p)")
        }
        same(Type.path(deep, .page, width: 1000), deep)
    }),
    ("the name is semibold and stands as far from the question everywhere", {
        for name in ["ask-two", "ask-four", "ask-any", "ask-form", "ask-perm", "ask-perm3", "own-edit"] {
            let m = scene(name), q = m.stage.asking.question!, s = PlateSet(q)
            same(s.first[0].face, .pageName)
            let last = s.first.map { $0.y + Double($0.set.lines.count) * P.line }.max()!
            near(s.top - last, P.under, 0.01)
        }
    }),
    ("a form numbers its questions, and the answers of all of them share their columns", {
        let q = scene("ask-form").stage.asking.question!, s = PlateSet(q)
        same(s.parts.map { $0.number?.text }, ["1", "2", "3", "4"])
        same(Set(s.parts.flatMap { [$0.bold!.x, $0.plain!.x] }).count, 1)
        // What each answer means begins at the same place in every question.
        same(Set(s.parts.flatMap { p in p.answers.compactMap { a in a.field == nil ? a.more.last { $0.x > 0 && $0.text != "Recommended" }?.x : nil } }).count, 1)
        same(PlateSet(scene("ask-four").stage.asking.question!).parts[0].number, nil)
    }),
    ("a command breaks at its spaces, a word is whole wherever a line can hold it, and two hyphens are two", {
        for text in ["gh pr create --base main --head outer-planets --title \"Planets: the rings and the moons\" --body-file notes/outer-planets.md --reviewer second-reader",
                     (1 ... 30).map { "word-\($0)/with-a-path" }.joined(separator: " "), "a " + String(repeating: "x", count: 200) + " b"] {
            var t = Passage.Text()
            Passage.put(code: text, .white, into: &t, x: 0, width: P.width)
            var at = 0
            let ns = text as NSString, ends = t.lines.map { l -> Int in at += CTLineGetStringRange(l.ct).length; return at }
            same(ends.last, ns.length)
            for e in ends.dropLast() where ns.character(at: e - 1) != 0x20 && ns.character(at: e) != 0x20 {
                let from = ns.range(of: " ", options: .backwards, range: NSRange(location: 0, length: e)).location, to = ns.range(of: " ", range: NSRange(location: e, length: ns.length - e)).location
                check((to == NSNotFound ? ns.length : to) - from > 60, "\(text.prefix(30)) breaks inside a word at \(e)")
            }
            check(t.lines.allSatisfy { $0.width <= P.width + 0.5 })
        }
        // In the picture, at one pixel a point and at two: dark between the two strokes.
        for scale: Double in [1, 2] {
            let c = CGContext(data: nil, width: Int(40 * scale), height: Int(16 * scale), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            c.setFillColor(.black); c.fill(CGRect(x: 0, y: 0, width: 99, height: 99)); c.translateBy(x: 0, y: 16 * scale); c.scaleBy(x: scale, y: -scale)
            var t = Passage.Text()
            Passage.put(code: "--a", .white, into: &t, x: 2, width: 40)
            Passage.draw(t, 0 ... 1, in: c)
            let rep = NSBitmapImageRep(cgImage: c.makeImage()!), column = (0 ..< Int(17 * scale)).map { x in (0 ..< Int(16 * scale)).map { Double(rep.colorAt(x: x, y: $0)!.greenComponent) }.max()! }
            let strokes = column.split { $0 < 0.45 }
            same(strokes.count, 2)
        }
    }),
    ("no comes with or without a reason", {
        same(scene("ask-perm").stage.asking.question!.rows[0].last?.text, "With or without a reason")
    }),
    ("a question that opens by itself stands over the whole page, out of focus from its first moment to its last", {
        for name in ["ask-two", "ask-four", "ask-form", "ask-perm"] {
            let m = scene(name), o = scene(name + "-over")
            same(m.stage.pageFrame.origin, o.stage.pageFrame.origin); same(m.stage.pageFrame.width, o.stage.pageFrame.width); check(m.stage.asking.isAlone && !o.stage.asking.isAlone)
            // The page is the main page, black at the left and the window at the right, and as high as the question needs, never lower than it is itself.
            for x: Model in [m, o] { same(x.stage.pageFrame.width, Design.Panel.width); check(x.stage.panel.page != nil && x.stage.pageFrame.maxY >= Design.Panel.height, "\(x.stage.pageFrame)") }
            // The picture of it covers all of it, and nothing of it lies outside of the black.
            // The cut lies on the box around it since a held Enter thins the picture out at its lower edge with a mask of its own.
            check(o.stage.asking.veil.superlayer === o.stage.panel.over && o.stage.panel.over.superlayer?.mask != nil && !o.stage.panel.over.isHidden)
        }
        let m = Render.model("closed-quiet", material: .blend)!
        m.run(to: 1); m.canShow = true
        (m.state, m.asks) = (S.state(chats: [S.chat(S.question, asks: S.askFour), S.working]), [S.askFour])
        m.send(.time, at: 1)
        var least = 1.0
        @MainActor func film(_ to: Double) { while m.stage.now < to { m.run(to: m.stage.now + 1 / 60); if m.stage.pageFrame.height > 1 { least = min(least, m.stage.asking.covers) } } }
        film(3); m.send(.keys, at: 3); film(4)
        m.send(.key(.press), at: 4); film(4.6); m.send(.release, at: 4.6); film(5)
        (m.state, m.asks) = (S.state(chats: [S.working]), []); m.refresh(at: 5); film(8)
        same(least, 1); check(m.machine.sheet == nil && !m.stage.asking.isShown && !m.stage.hasSheet)
        // The screen changes meanwhile: the page has its new place at once, and is as far out of focus as before.
        let c = scene("ask-four", at: 4), small = Place(Render.macBook(1147, 745))
        c.change(place: small, at: 4); same(c.stage.pageFrame.width, Design.Panel.width)
        near(Double(c.stage.pageFrame.midX), Double(small.camera.lowerBound + small.camera.upperBound) * 0.5, 0.51); same(c.stage.asking.covers, 1); check(c.stage.asking.isAlone)
        (c.state, c.asks) = (S.state(chats: [S.working]), []); c.refresh(at: 4.1)
        while c.stage.now < 7 { c.run(to: c.stage.now + 1 / 60); check(!c.stage.asking.isShown || c.stage.asking.covers == 1) }
        check(!c.stage.hasSheet)
        // Put off it closes as well.
        let p = scene("ask-four", at: 4)
        let later = p.stage.asking.question!.later!.key
        p.send(.move(later), at: 4); p.tap(later, at: 4.1); p.run(to: 7)
        check(p.machine.sheet == nil && !p.stage.hasSheet, "\(String(describing: p.machine.sheet))")
    }),
    // MARK: what came
    ("what came has its time at the right edge, under each other and beside its first line", {
        for name in ["arrive-three", "arrive-open", "arrive-middle"] {
            let m = scene(name), all = words(m), times = all.filter { ["2m ago", "1m ago", "now"].contains($0.0) }
            same(times.map(\.0).sorted(), name == "arrive-open" ? ["now", "now", "now"] : ["1m ago", "2m ago", "now"])
            for t in times { near(t.1.maxX, Double(m.place.black.upperBound) - A.side, 1.01); check(m.stage.arrival.moving.rows.0.contains { abs($0.y - t.1.minY) < 0.01 }, "\(name): \(t)") }
        }
    }),
    ("beside an open reply lies a thin faint line and no dashes", {
        let m = scene("arrive-open"), r = m.stage.arrival.moving.rows.0, y = r[0].y + r[0].height
        let seen = Eye(m).see(CGRect(x: m.place.black.lowerBound + 14, y: y - 2, width: 470, height: r[1].y - y + 2)), rows = seen.filter { $0.min()! > 0.02 }
        check(rows.count == 1 || rows.count == 2, "\(rows.count) lines")
        check(rows.allSatisfy { $0.max()! - $0.min()! < 0.02 && $0.max()! < 0.3 })
    }),
    ("an opened reply is there as a whole up to two thirds of the screen; beyond that it scrolls by whole lines", {
        @MainActor func text(_ n: Int) -> String { (0 ... n % 7).map { "Line \($0)" }.joined(separator: "\n") + "\n\n" + (1 ... n).map { "Point \($0) of the list.\n\n```\nmake part-\($0) --dry\n```" }.joined(separator: "\n\n") }
        for (w, h) in [(1512.0, 982.0), (1147, 745)] {
            let screen = Render.macBook(w, h)
            for n in 1 ... 24 {
                let m = reply(text(n), screen: screen), a = m.stage.arrival, all = Double(a.reply(a.stack!.items[0]).full)
                check(a.moving.height <= h * 2 / 3 + 0.5, "\(n): \(a.moving.height)")
                guard a.moving.reach > 0 else { check(a.moving.height >= all); continue }
                check(a.moving.height > h * 2 / 3 - 60, "\(n) scrolls at \(a.moving.height)")
                // The lower edge lies under a whole line, also after reading on.
                let lines = a.reply(a.stack!.items[0]).all.lines
                func isWhole(_ y: Double) -> Bool { !lines.contains { Double($0.at.y) < y - 0.5 && Double($0.at.y) + A.line > y + 0.5 } }
                check(isWhole(a.moving.room), "\(n) of \(h): a line is cut at \(a.moving.room)")
                m.send(.move("a:1:t"), at: 4); m.tap("a:1:t", at: 4.1)
                for k in 0 ..< 4 { m.send(.key(.down), at: 5 + Double(k)); m.run(to: 6 + Double(k)); check(a.moving.scroll.to > 0 && isWhole(a.moving.scroll.to + a.moving.room), "\(n): cut at \(a.moving.scroll.to)") }
            }
        }
    }),
    ("a command that is longer than its place shows whole lines, the last of them fading", {
        let m = scene("ask-huge"), s = PlateSet(m.stage.asking.question!)
        same(s.view.truncatingRemainder(dividingBy: P.line), 0); check(Double(s.command!.height) > s.view)
    }),
]
