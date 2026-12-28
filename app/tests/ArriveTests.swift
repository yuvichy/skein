import AppKit
@testable import HubCore

private typealias S = Scenes
private typealias A = Design.Arrive

/// What came, with its layers and its own time.
@MainActor private func scene(_ chats: [Chat], open: Int? = nil, at: Double = 3) -> Model {
    let m = Render.model("closed-quiet", material: .blend)!
    m.canShow = true
    m.startsFresh(); m.refresh(at: 0)
    var all: [Chat] = [S.working]
    for (n, c) in chats.enumerated() {
        var c = c
        c.opens = Opens(now: true, because: "", at: S.clock.now + Double(n) + 1)
        all.append(c)
        m.state = S.state(chats: all); m.refresh(at: 0.1 * Double(n + 1)); m.changed?()
    }
    m.run(to: at - 1.5)
    if let open { S.point(m, open, at: at - 1.5) }
    m.run(to: at)
    return m
}
@MainActor private func says(_ last: String, _ name: String = "Kiln") -> Chat { S.chat(name.lowercased(), name, .done, 0, last: last) }
/// Every place of the outline, corners and the ends of its curves.
private func points(_ p: CGPath) -> [CGPoint] {
    var out: [CGPoint] = []
    p.applyWithBlock { e in for i in 0 ..< [.moveToPoint: 1, .addLineToPoint: 1, .addQuadCurveToPoint: 2, .addCurveToPoint: 3][e.pointee.type, default: 0] { out.append(e.pointee.points[i]) } }
    return out
}
private func letters(_ l: Passage.Line) -> Int { CTLineGetStringRange(l.ct).length }

@MainActor private let replyTests: [Test] = [
    // MARK: the words
    ("the closed line is the reply's own first line, and opening moves none of it", {
        for t in [S.rich, S.story, "One. Two.", "- First point\n- Second", "**Done.** It runs"] {
            let r = Passage(name: "Greenhouse", text: t, width: 412)
            let a = r.first.lines[0], b = r.all.lines[0]
            check(a.at == b.at && a.width == b.width && CTLineGetStringRange(a.ct).length == CTLineGetStringRange(b.ct).length)
            check(r.cut.width <= a.width + 0.01 && r.cut.width > 60, "\(r.cut)")
        }
        same(Passage(name: "Kiln", text: "One. Two.", width: 412).closed, "Kiln One.")
        // Longer than the line: it stops where a thought ends, without the comma.
        let r = Passage(name: "Seed scout", text: "The new catalogue drops the old tomato, so I moved your four orders to the next best one and kept the list.", width: 412)
        same(r.closed, "Seed scout The new catalogue drops the old tomato, so I moved…")
        // The page's rule for every cut, at every width: it never ends in a word that points on, and is as long as the rule allows.
        for text in ["The frost comes on Tuesday, two days earlier than the almanac says, and the wind turns to the north in the night before.", r.words.replacingOccurrences(of: "Seed scout ", with: "")] {
            for w in stride(from: 200.0, through: 420, by: 7) {
                let p = Passage(name: "Kiln", text: text, width: w), last = p.closed.dropLast()
                check(p.cut.isCut && !hangs(String(last)), "\(w): \(p.closed)")
            }
        }
        // Where every word points on, some of them are better than none.
        check(Passage(name: "Kiln", text: "to the one of the two that was in the one with the two over the one from the ten that were by the six", width: 200).closed.count > 15)
    }),
    ("a name has all the room that its words do not need, and leaves long words a beginning", {
        let long = "Orrery with all planets and everything that turns"
        check(Type.width(long, .pageName) > 250)
        for text in ["Done.", "All eight planets turn now, and the moons follow them on their own rings around the sun."] {
            let p = Passage(name: long, text: text, width: 412)
            check(p.closed.hasPrefix(long + " ") && p.first.lines.allSatisfy { $0.at.x + $0.width <= 412.5 }, p.closed)
        }
        check(Passage(name: long, text: "Done.", width: 412).closed == long + " Done.")
        // Longer than that it is cut, and what it says still begins.
        let p = Passage(name: String(repeating: "orrery ", count: 40), text: "All eight planets turn now, and the moons follow.", width: 412)
        check(p.closed.contains("… All eight"), p.closed)
    }),
    ("lists, code, links, headings and quotes stand as Claude wrote them", {
        let t = Passage(name: "Greenhouse", text: S.rich + "\n\n> said by the wind", width: 412).all
        same(t.links.map(\.url), ["https://garden.example/list"]); same(t.links.map(\.words), ["The whole list"])
        // One block, five pieces of code in the lines, three dashes and one bar beside the quote and one line under the link.
        same(t.boxes.filter { $0.corner == 8 }.count, 1); same(t.boxes.filter { $0.corner == 4 }.count, 5)
        same(t.strokes.count, 3 + 1 + 1)
        for b in t.boxes + t.strokes { check(b.frame.minX >= -0.01 && b.frame.maxX <= 412.01, "\(b.frame)") }
        for l in t.lines { check(l.at.x >= -0.01 && l.at.x + l.width <= 412.5, "\(l.at.x + l.width)") }
        // Code at the beginning of a line begins where the words above it do.
        check(t.boxes.filter { $0.corner == 4 }.contains { abs($0.frame.minX - A.indent) < 0.01 })
        check(t.lines.allSatisfy { $0.at.y == $0.at.y.rounded() }, "a line between two points of the screen is blurred")
    }),
    ("an empty reply, one word of 300 letters, and one from right to left", {
        // What the core has read already looks the same, and signs that are left in it are words.
        let read = Styled(S.rich), its = Passage(name: "Greenhouse", text: read.text, spans: read.spans, width: 412), raw = Passage(name: "Greenhouse", text: S.rich, width: 412)
        same(its.all.lines.map(\.at), raw.all.lines.map(\.at)); same(its.all.links, raw.all.links); same(its.all.boxes.count, raw.all.boxes.count); same(its.closed, raw.closed)
        same(Passage(name: "Kiln", text: "Two **stars**.", spans: [], width: 412).spoken, "Two **stars**.")
        let none = Passage(name: "Kiln", text: "", ends: "finished", width: 412)
        same(none.closed, "Kiln finished"); same(none.all.lines.count, 1)
        same(Passage(name: "Kiln", text: "  \n\n ", width: 412).closed, "Kiln")
        let long = Passage(name: "Kiln", text: String(repeating: "m", count: 300), width: 412)
        same(long.all.lines.reduce(0) { $0 + letters($1) }, 305)
        for l in long.all.lines { check(l.width <= 412.01, "\(l.width)") }
        check(long.cut.isCut && long.cut.width > 370 && long.closed.hasSuffix("m…") && long.all.lines.count > 5)
        let turned = Passage(name: "Kiln", text: "התנור מוכן. אפשר להתחיל מחר בבוקר עם הכדים הגדולים, ואז לבדוק שוב אם הטמפרטורה יציבה לאורך כל הלילה.\n\n- דבר ראשון\n- דבר שני", width: 412)
        check(turned.isTurned && !none.isTurned)
        for l in turned.all.lines { near(l.at.x + l.width, l.at.y >= turned.first.height ? 412 - A.indent : 412, 0.6) }
        check(turned.closed.hasPrefix("Kiln"))
        // Three words of an English reply in Hebrew do not turn it.
        check(!Passage(name: "Kiln", text: "It says שלום now.", width: 412).isTurned)
    }),
    ("nothing of a command is missing, however it is written", {
        let command = "find . -name '*.stl' \\\n  -exec sh -c 'cat \"$1\"' _ {} +\n\n\tdone && " + String(repeating: "x", count: 200)
        let t = Passage(name: "Kiln", text: "Run this?\n\n```\n\(command)\n```", width: 412).all
        same(t.lines.dropFirst().reduce(0) { $0 + letters($1) }, command.filter { $0 != "\n" }.count)
        check(t.lines.allSatisfy { $0.width <= 412 - 2 * A.blockSide + 0.01 || $0.at.y == 0 })
    }),
    ("a reply of 200 KB costs little, and only what can be seen is drawn", {
        let text = (1 ... 2500).map { "Paragraph \($0) with `code` and **bold** words, " + String(repeating: "word ", count: 6) }.joined(separator: "\n\n")
        check(text.utf8.count > 190_000)
        let clock = ContinuousClock()
        let shut = clock.measure { _ = scene([says(text)]) }
        let base = clock.measure { _ = scene([says("One.")]) }
        check(shut - base < .milliseconds(1500), "closed it is one line: \(shut - base)")
        let m = scene([says(text)], open: 0), a = m.stage.arrival
        /// The first line, and every tile of the text that is in sight; how many those are at once depends on where the text stands.
        @MainActor func drawn(_ what: String) {
            let from = a.moving.scroll.x, to = min(from + a.moving.rows.0[0].height, Double(a.reply(a.stack!.items[0]).full)), seen = Int(to / A.tile) - Int(from / A.tile) + 1
            same(a.layer("a:1")!.pictures, seen + 1); check(seen <= Int(a.moving.room / A.tile) + 2, "\(what): \(seen) tiles at \(from)")
        }
        drawn("at its beginning")
        same(a.ends.0, true); same(a.ends.1, false)
        // To its very end.
        let r = a.moving.reach
        // The core keeps 20,000 letters of a reply, and says so; what comes with more is still set whole.
        check(r > 2_000)
        check(Passage(name: "Greenhouse", text: text, width: 412).full > 20_000)
        m.stage.scroll(.left, by: r + 500); m.run(to: 4)
        same(a.moving.scroll.x, r); check(a.ends.1)
        drawn("at its end")
        for i in 0 ..< 60 { m.stage.scroll(.left, by: -37); m.run(to: 4 + Double(i + 1) / 60); drawn("on its way up") }
        m.stage.scroll(.left, by: -r); m.run(to: 7); same(a.moving.scroll.x, 0); drawn("at its beginning again")
    }),

]

@MainActor private let blackTests: [Test] = [
    // MARK: the black
    ("the black grows by one line for each, in the order they came", {
        var tall: [Double] = []
        for n in 1 ... 5 {
            let chats: [Chat] = (1 ... n).map { says("Fired \($0).", "Kiln \($0)") }
            let m = scene(chats), a = m.stage.arrival
            same(a.moving.rows.0.map(\.key), (1 ... n).map { "a:\($0)" })
            same(a.moving.rows.0.map { $0.hair }, Array(repeating: 0, count: n))
            tall.append(a.moving.height)
        }
        same(tall, (1 ... 5).map { (n: Int) -> Double in 46 + 20 * Double(n) })
    }),
    ("the outline is closed, straight on both sides and has no step in it", {
        for (a, b) in [(400.0, 1100.0), (536, 976), (600, 900)] {
            for h in [33.0, 34, 40, 59, 120, 324] {
                let p = Black.outline(a, b, bottom: h, corner: 22, ear: 12, bump: .init(at: 220, half: 150, by: -5)), all = points(p)
                check(all.allSatisfy { $0.x.isFinite && $0.y.isFinite }, "\(h)")
                check(p.boundingBoxOfPath.maxY <= h + 0.6 && p.boundingBoxOfPath.minY >= -0.01, "\(a) \(b) \(h): \(p.boundingBoxOfPath)")
                // Between the ears and the round corners both sides are straight.
                for y in stride(from: 13.0, to: h - 35, by: 2) { check(p.contains(CGPoint(x: a + 0.1, y: y)) && !p.contains(CGPoint(x: a - 0.1, y: y)) && p.contains(CGPoint(x: b - 0.1, y: y)) && !p.contains(CGPoint(x: b + 0.1, y: y)), "\(h) at \(y)") }
            }
        }
    }),
]
@MainActor private let sceneTests: [Test] = [
    ("a reply opens behind its first line, the thin line only beside it", {
        let m = scene([S.panes, S.scout, S.maps]), a = m.stage.arrival, key = { (n: Int) in m.machine.stack[n] }
        let before = a.moving.rows.0
        m.send(.enterSheet, at: 3); m.send(.move(key(1) + ":t"), at: 3)
        m.run(to: 3.21)
        same(m.machine.reply, key(1))
        // No line ever stands above one that came before it, and the first one does not move at all.
        for i in 1 ... 60 {
            m.run(to: 3.21 + Double(i) / 60)
            let r = a.moving.rows.0
            check(r[0].y == before[0].y && r[1].y >= r[0].y + r[0].height - 0.01 && r[2].y >= r[1].y + r[1].height - 0.01)
        }
        m.run(to: 5)
        same(a.moving.rows.0.map(\.hair), [1, 1, 0])
        same(m.scene?.sheet?.stack?.items.map(\.name), ["Greenhouse", "Seed scout", "Path drawings"])
        // Another one: the first closes, and no word of it is left open.
        m.send(.move(key(0) + ":t"), at: 5); m.run(to: 7)
        same(a.moving.rows.0.map(\.open), [1, 0, 0]); same(a.moving.rows.0.map(\.hair), [1, 0, 0])
        check(a.moving.height <= Double(m.place.height) * A.deepest + 0.5)
        m.send(.leave, at: 7); m.run(to: 9)
        same(a.moving.rows.0, before)
    }),
    ("nothing lies on anything: opening, closing, scrolling, going, in every frame", {
        for isStill in [false, true] { for (what, chats) in [("one", [S.scout]), ("tall", [S.saga]), ("three", [S.panes, S.saga, S.maps]), ("needs", [S.panes, S.short])] {
            let m = scene(chats), a = m.stage.arrival
            m.stage.reducedMotion = isStill
            var foots = 0
            @MainActor func film(_ to: Double, _ doing: String) {
                while m.stage.now < to {
                    m.run(to: m.stage.now + 1 / 120)
                    guard a.isShown else { return }
                    let rows = a.moving.rows.0, at = "\(what), \(doing) at \((m.stage.now * 1000).rounded() / 1000), still \(isStill)"
                    let ends = rows.compactMap { a.layer($0.key) }.map { Double($0.frame.maxY) }, low = ends.max() ?? 0
                    for f in a.foot where f.seen > 0.01 {
                        foots += 1
                        check(f.y >= low - 0.01, "the text reaches \(low - f.y) into the foot: \(at)")
                        check(f.y + A.line <= a.moving.height + 0.01, "the foot is cut: \(at)")
                    }
                    for (r, next) in zip(rows, rows.dropFirst()) {
                        if let l = a.layer(r.key) { check(Double(l.frame.maxY) <= next.y + 0.01, "a row on the next: \(at)") }
                        if let t = a.time(r.key), t.seen > 0.01 { check(t.y + 13 <= next.y + 0.01, "a time on the next row: \(at)") }
                    }
                }
            }
            for n in chats.indices {
                let k = m.machine.stack[n], t = m.stage.now
                m.send(.enterSheet, at: t); m.send(.move(k + ":t"), at: t); film(t + 0.6, "opens \(n)")
                m.stage.scroll(.left, by: 45); film(t + 1, "scrolls \(n)")
                m.stage.scroll(.left, by: 4000); film(t + 2, "scrolls to the end \(n)")
            }
            check(foots > 100, "no foot in \(what)")
            m.send(.leave, at: m.stage.now); film(m.stage.now + 1.5, "closes")
            let t = m.stage.now
            m.send(.enterSheet, at: t); m.send(.move(m.machine.stack[0] + ":t"), at: t); film(t + 0.35, "opens again")
            m.send(.keys, at: m.stage.now); film(t + 1.2, "has the keys")
            m.send(.key(.press), at: m.stage.now); film(t + 1.8, "is held"); m.send(.release, at: m.stage.now); film(t + 4, "goes")
        } }
    }),
    ("a chat that is finished says how long ago, one that comes now says now, and no words run under it", {
        var past = 0.0
        let m = Model(place: Place(Render.macBook), material: .blend, clock: { Clock(now: S.clock.now + past, zone: S.clock.zone) })
        (m.canShow, m.state) = (true, S.state(chats: [S.working]))
        m.startsFresh(); m.refresh(at: 0)
        var c = S.chat("kiln", "Kiln", .done, 0, last: String(repeating: "It fires the large pots first and keeps the small ones for later ", count: 6))
        c.opens = Opens(now: true, because: "", at: S.clock.now)
        m.state = S.state(chats: [S.working, c]); m.refresh(at: 0.1); m.changed?(); m.run(to: 2)
        for (n, (minutes, says)) in [(0.0, "now"), (4, "4m ago"), (59, "59m ago"), (23 * 60, "23h ago")].enumerated() {
            past = minutes * 60; m.refresh(at: 2 + Double(n)); m.run(to: 2.9 + Double(n))
            guard let i = m.scene?.sheet?.stack?.items.first else { check(false, "\(says): it is not there"); continue }
            same(i.time, says)
            let row = m.stage.arrival.layer(i.key)!, words = Double(row.frame.width) - 22
            check(words + 10 <= m.stage.arrival.wide - Double(Type.width(says, .page)), "\(says): the words are \(words) wide of \(m.stage.arrival.wide)")
        }
    }),
    ("a long reply that was read further down closes without a jump", {
        let m = scene([S.saga, S.scout], open: 0), a = m.stage.arrival
        check(a.moving.reach > 40)
        m.stage.scroll(.left, by: 60); m.run(to: 3.2)
        m.send(.move(m.machine.stack[1] + ":t"), at: 3.2)
        var was = a.moving.rows.0[0].scroll
        check(was > 40)
        for i in 1 ... 60 { m.run(to: 3.2 + Double(i) / 60); let s = a.moving.rows.0[0].scroll; check(abs(s - was) < 12, "\(was) \(s)"); was = s }
        m.run(to: 6); same(a.moving.rows.0[0].scroll, 0)
    }),
    ("the arrows read to the end and go on to the next one", {
        let m = scene([S.saga, S.maps], open: 0), a = m.stage.arrival
        m.run(to: 3); m.send(.move("a:1:t"), at: 3); m.tap("a:1:t", at: 3.1); m.run(to: 4)
        @MainActor func down(_ k: Key = .down) { m.send(.key(k), at: m.stage.now); m.run(to: m.stage.now + 1) }
        same(m.machine.reply, m.machine.stack[0]); same(a.ends.0, true)
        var n = 0
        while !a.ends.1, n < 20 { down(); n += 1 }
        check(n > 0 && n < 20); same(m.machine.reply, m.machine.stack[0])
        down(); same(m.machine.reply, m.machine.stack[1])
        down(); same(m.machine.reply, m.machine.stack[1])
        down(.up); same(m.machine.reply, m.machine.stack[0])
    }),
    ("holding dims it and gives way, letting go early brings it back, release takes it", {
        let m = scene([S.panes, S.maps], open: 1), a = m.stage.arrival
        m.send(.keys, at: 3); m.run(to: 4)
        same(a.moving.press, 0)
        m.send(.key(.press), at: 4); m.run(to: 4.3)
        check(a.moving.held > 0.5 && a.moving.press > 2 && !m.machine.isArmed, "\(a.moving.press)")
        m.send(.release, at: 4.3); m.run(to: 5.3)
        same(a.moving.held, 0); same(a.moving.press, 0); same(m.machine.stack.count, 2)
        // A tap gave the keyboard back; the pointer asks for it again.
        check(!m.machine.hasKeys); m.send(.move(nil), at: 5.3); m.send(.keys, at: 5.4); m.run(to: 6)
        m.send(.key(.press), at: 6); m.run(to: 6.6)
        check(m.machine.isArmed && a.stack?.isArmed == true)
        near(a.moving.press, A.dent + A.dentArmed, 0.8)
        m.send(.release, at: 6.6); m.run(to: 6.65)
        check(a.isShown && a.stack == nil)
        m.run(to: 8.5)
        check(!a.isShown && m.machine.sheet == nil && !m.stage.hasSheet)
    }),
    ("one that comes while the others go stands there alone, and is not lost", {
        let m = scene([S.maps])
        m.send(.keys, at: 3); m.run(to: 4)
        m.send(.key(.press), at: 4); m.run(to: 4.6); m.send(.release, at: 4.6); m.run(to: 4.7)
        var c = S.scout
        c.opens = Opens(now: true, because: "", at: S.clock.now + 60)
        m.state = S.state(chats: [S.working, c]); m.refresh(at: 4.7); m.changed?(); m.run(to: 7)
        same(m.stage.arrival.moving.rows.0.count, 1); same(m.stage.arrival.stack?.items.map(\.name), ["Seed scout"])
        near(m.stage.arrival.moving.height, 33 + A.top + A.bottom + A.pitch, 0.1)
    }),
    ("the pointer finds lines, links and the way to the chat, and the sheet stays under it", {
        let m = scene([says("[The list](https://garden.example/list) is short."), S.maps, S.panes], open: 0), a = m.stage.arrival, x = a.frame!.minX + A.side
        let r = a.moving.rows.0, link = a.reply(a.stack!.items[0]).all.links[0].frame
        same(a.stop(at: CGPoint(x: x + link.midX, y: r[0].y + link.midY)), "a:1:l0"); same(a.url("a:1:l0"), "https://garden.example/list")
        same(a.stop(at: CGPoint(x: x + 300, y: r[0].y + 5)), "a:1:t"); same(a.stop(at: CGPoint(x: x + 30, y: r[2].y + 5)), "a:3:t")
        same(a.stop(at: CGPoint(x: x + 400, y: a.moving.height - 12)), "a:1:o"); same(a.stop(at: CGPoint(x: x + 5, y: a.moving.height - 12)), nil)
        same(a.url("a:1:l7"), nil); same(a.url("a:1:t"), nil)
        // A long one was open: the window keeps its height under the pointer, or the change to a short one would push the pointer out.
        S.point(m, 2, at: 3); let tall = a.frame!.height
        S.point(m, 0, at: 5); same(a.frame!.height, tall)
        m.send(.leave, at: 7); m.run(to: 9); check(a.frame!.height < 100)
        // A link leads out; everything stays as it was.
        var visited: [String] = []
        m.visit = { visited.append($0) }
        S.point(m, 0, at: 9); m.tap("a:1:l0", at: 11)
        same(visited, ["https://garden.example/list"]); same(m.machine.sheet, .whole); same(m.machine.stack.count, 3)
        for (s, ok) in [("https://a.example", true), ("mailto:a@b.example", true), ("file:///etc/hosts", false), ("claude://x", false), ("javascript:1", false), ("", false)] { same(App.outside(s) != nil, ok) }
    }),
    ("Open Claude leads into the chat, and what was read there is not waiting any more", {
        let m = scene([S.maps, S.scout], open: 0)
        var went: [String] = []
        m.go = { went.append($0) }
        m.tap(m.machine.stack[0] + ":o", at: 3); m.run(to: 3.1)
        same(went, ["claude://code/continue?session=local_maps"]); same(m.machine.stack.count, 2)
        m.send(.went(false), at: 3.1); same(m.machine.stack.count, 2)
        m.tap(m.machine.stack[0] + ":o", at: 4); m.send(.went(true), at: 4.1); m.run(to: 5)
        same(m.stage.arrival.stack?.items.map(\.name), ["Seed scout"])
    }),
    ("with less motion nothing travels, and it is there and gone softly", {
        let m = Render.model("arrive-three", material: .blend, isStill: true)!, a = m.stage.arrival
        m.run(to: 1.5)
        let y = a.moving.height
        m.send(.enterSheet, at: 1.5); m.send(.move(m.machine.stack[0] + ":t"), at: 1.5); m.run(to: 1.75)
        let open = a.moving.height
        check(open > y); m.run(to: 3); same(a.moving.height, open)
        m.send(.keys, at: 3); m.run(to: 4); m.send(.key(.press), at: 4); m.run(to: 4.6)
        same(a.moving.press, 0); check(m.machine.isArmed)
        m.send(.release, at: 4.6); m.run(to: 4.68)
        check(a.root.opacity > 0 && a.root.opacity < 1 && a.moving.height == open, "\(a.root.opacity)")
        m.run(to: 6); check(!a.isShown)
    }),
    ("it rests: nothing is drawn while nothing moves", {
        let m = scene([S.panes, S.scout], open: 0)
        m.run(to: 6)
        check(!m.stage.tick(6.02), "still moving")
    }),
]


// MARK: one piece with what stands beside the camera

/// Rows of the picture from the screen's upper edge down to `deep`, at two pixels a point.
@MainActor final class Eye {
    let cam: Camera, m: Model, scale: Double
    init(_ m: Model, scale: Double = 2) {
        (self.m, self.scale) = (m, scale)
        // White behind it: what is dark is the black.
        let c = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.setFillColor(.white); c.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        cam = Camera(size: Render.macBook.frame.size, scale: scale, backdrop: c.makeImage()!)!
        cam.look(at: m.stage)
    }
    /// In coordinates of the stage.
    func see(_ r: CGRect) -> [[Double]] {
        let rep = NSBitmapImageRep(cgImage: cam.shoot(r.offsetBy(dx: m.place.origin, dy: 0))!)
        return (0 ..< rep.pixelsHigh).map { y in (0 ..< rep.pixelsWide).map { Double(rep.colorAt(x: $0, y: y)!.greenComponent) } }
    }
    /// Where the black begins and ends at these heights, all in one picture.
    func sides(_ ys: [Double]) -> [(Double, Double)?] {
        let x = 200.0, image = cam.shoot(CGRect(x: x + m.place.origin, y: 0, width: 720, height: ys.max()! + 1))!, data = image.dataProvider!.data! as Data, long = image.bytesPerRow
        return ys.map { y in
            // The image is a part of the whole picture and keeps its rows.
            let row = Int(y * scale) * long, dark = (0 ..< image.width).filter { data[data.startIndex + row + $0 * 4 + 1] < 30 }
            return dark.first.map { (x + Double($0) / scale, x + Double(dark.last! + 1) / scale) }
        }
    }
}
@MainActor private let pieceTests: [Test] = [
    ("bar and sheet are one piece at every moment, also while the bar's words change and with the longest", {
        @MainActor func piece(_ m: Model, _ eye: Eye, _ what: String) {
            let band = m.place.band, low = m.stage.arrival.moving.height
            // Under the ears, and above the round corners; the darkest shadow is no black.
            guard low > band + 34 else { return }
            let ys = [16] + Array(stride(from: band - 4, to: low - 32, by: 9)), all = eye.sides(ys)
            guard let up = all[0] else { check(false, "\(what): no black"); return }
            for (y, s) in zip(ys, all) {
                guard let s else { check(false, "\(what): nothing at \(y)"); continue }
                check(abs(s.0 - up.0) <= 0.5 && abs(s.1 - up.1) <= 0.5, "\(what): \(up) above, \(s) at \(y)")
            }
            let n = m.stage.moment
            check(m.stage.arrival.frame.map { abs(Double($0.minX) + A.side - n.first) < 0.01 } ?? true, "\(what): the words above begin at \(n.first), not where those below do")
        }
        // They come, one is opened, the words above change with it open, and all go.
        for isLong in [false, true] {
            let m = scene([S.panes, S.scout, S.maps], at: 1.5), eye = Eye(m), before = m.state!
            @MainActor func film(_ to: Double) { var t = m.stage.now; while t < to { t += 1 / 30; m.run(to: t); piece(m, eye, "\(isLong) \((t * 100).rounded() / 100)") } }
            S.point(m, 0, at: 1.5, for: 0); film(2.3)
            var s = before
            s.chats = before.chats.filter { $0.state == .done } + (isLong ? [S.endless] : S.busy)
            m.state = s; m.refresh(at: 2.3); m.changed?(); film(3.1)
            m.state = before; m.refresh(at: 3.1); m.changed?(); film(3.9)
            m.send(.keys, at: 3.9); m.run(to: 4.5); m.send(.key(.press), at: 4.5); m.run(to: 5.1); m.send(.release, at: 5.1); film(6)
            check(!m.stage.arrival.isShown)
        }
        // The same for a question.
        let m = Render.model("ask-coming", material: .blend)!, eye = Eye(m)
        for i in 1 ... 40 { let t = m.stage.now + 1 / 30; m.run(to: t); piece(m, eye, "question \(i)") }
    }),
    ("on its way nothing jumps: neither the sides nor the first letter", {
        for isStill in [false, true] {
            let m = Render.model("closed-many", material: .blend, isStill: isStill)!
            m.run(to: 1)
            var was = m.stage.moment
            let first = was.strip
            @MainActor func film(_ to: Double) { var t = m.stage.now; while t < to { t += 1 / 120; m.run(to: t); let n = m.stage.moment; if !isStill { check(abs(n.first - was.first) < 6 && abs(n.strip.lowerBound - was.strip.lowerBound) < 6 && abs(n.strip.upperBound - was.strip.upperBound) < 6, "\(was.strip) \(n.strip) at \(t)") }; was = n } }
            var c = S.panes
            c.opens = Opens(now: true, because: "", at: S.clock.now + 5)
            m.canShow = true
            m.state = S.state(chats: S.busy + [c]); m.refresh(at: 1); m.changed?(); film(3)
            check(m.stage.arrival.isShown); same(was.strip, first)
        }
    }),
    ("no letter of a closed line is cut through, at one pixel a point and at two", {
        for scale in [1.0, 2] {
            for (n, text) in [S.scout.lastMessage!.text, "14 panes checked. More.", S.short.lastMessage!.text, "It runs with the *half*, so the rest can wait until the whole roof is dry and somebody has time", String(repeating: "m", count: 300)].enumerated() {
                let m = scene([says(text)]), eye = Eye(m, scale: scale), a = m.stage.arrival
                m.change(place: { var p = m.place; p.scale = scale; return p }(), at: 3); m.run(to: 4)
                let r = a.reply(a.stack!.items[0]), row = a.moving.rows.0[0], w = 14.0, x = (r.cut.width - w).rounded(), box = CGRect(x: a.frame!.minX + A.side + x, y: row.y, width: w + 14, height: 16)
                let seen = eye.see(box)
                // The same line with all the room it wants.
                let c = CGContext(data: nil, width: Int(box.width * scale), height: Int(16 * scale), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
                c.setFillColor(.black); c.fill(CGRect(x: 0, y: 0, width: 999, height: 999))
                c.translateBy(x: 0, y: 16 * scale); c.scaleBy(x: scale, y: -scale); c.translateBy(x: -x, y: 0)
                Passage.draw(r.first, 0 ... 11, in: c)
                let rep = NSBitmapImageRep(cgImage: c.makeImage()!), last = Int(((r.cut.width - x) * scale).rounded(.down))
                var ink = (0.0, 0.0)
                for px in 0 ..< last { for py in 0 ..< Int(16 * scale) { ink.0 += seen[py][px]; ink.1 += Double(rep.colorAt(x: px, y: py)!.greenComponent) } }
                check(ink.1 > 5 && abs(ink.0 - ink.1) < ink.1 * 0.04, "text \(n) at \(scale): \(ink.0) of \(ink.1)")
                // What is really cut says so with three dots, and what is whole does not.
                let behind = seen.map { $0.dropFirst(last).reduce(0, +) }.reduce(0, +)
                check(r.cut.isCut == (behind > 0.5) && r.cut.isCut == (n != 1) && r.cut.isCut == r.closed.hasSuffix("…"), "text \(n) at \(scale): \(behind) behind it, \(r.cut) \(r.closed.suffix(6))")
            }
        }
    }),
    ("every word on the black has room in its picture", {
        @MainActor func room(_ m: Model, _ name: String) {
            for case let l as PieceLayer in m.stage.root.all where !l.isHidden {
                guard case .text = l.piece.kind else { continue }
                for r in l.piece.runs { for (i, t) in r.set.lines.enumerated() {
                    let f = CTLineGetBoundsWithOptions(t.ct, .useGlyphPathBounds).offsetBy(dx: r.x, dy: 0)
                    check(f.maxX <= l.bounds.maxX + 0.01 && f.minX >= l.bounds.minX - 0.01, "\(name): line \(i) of \(r.text) needs \(f.minX) to \(f.maxX), has \(l.bounds.minX) to \(l.bounds.maxX)")
                } }
            }
        }
        for s in S.all where s.name.hasPrefix("arrive") || s.name.hasPrefix("ask") || s.name.hasPrefix("closed") || s.name.hasPrefix("count") { let m = Render.model(s.name, material: .blend)!; m.run(to: 9); room(m, s.name) }
    }),
]

@MainActor let arriveTests = replyTests + blackTests + sceneTests + pieceTests
