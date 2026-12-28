import AppKit
@testable import HubCore

private typealias S = Scenes

func number(_ a: Any?) -> Double { (a as? CGFloat).map { Double($0) } ?? a as! Double }

/// Every line of a scene: where its baseline is on the screen.
@MainActor private func baselines(_ name: String, bar: String? = nil) -> [String: (x: Double, y: Double)] {
    let m = Render.model(name, material: .blend)!
    m.run(to: 3)
    var out: [String: (x: Double, y: Double)] = [:]
    for l in Render.measures(m) { out[l["text"] as! String] = (number(l["x"]), number(l["baseline"])) }
    return out
}

@MainActor let layoutTests: [Test] = [
    ("the lines stand where the mockup has them", {
        // Measured in the first drawing, in Chrome, with the same words. The strip has the small type of
        // the drawing of what arrives. Only the right column is 12
        // higher now: it begins on the baseline of the left one. And a permission has one line less, as it is answered
        // in the middle, and as autopilot is off, the day stands where the mockup speaks of it.
        let at = baselines("hub")
        for (t, x, y) in [("Garden plan", 268.0, 71.0), ("needs you, waiting 9 hours", 352, 71), ("Which bed should I plant first?", 268, 103), ("The three drawings are ready. The south wall gets the most light.", 268, 131),
                          ("Answer in Claude", 268, 275), ("Orrery", 268, 203), ("make planets && open build/orrery.html", 268, 243), ("Train times", 268, 315), ("Star map", 268, 395), 
                          ("Usage runs out on Sunday", 860, 71), ("Ideas", 860, 191), ("A kite for little wind", 860, 219), ("Say a new idea", 860, 519), ("Today", 268, 487), ("Yesterday", 268, 575), ("Week 59%", 931, 20)] {
            guard let p = at[t] else { check(false, "\(t) is missing"); continue }
            near(p.x, x, 1); near(p.y, y, 0.01)
        }
    }),
    ("neighbours are 40 apart, headings 52 below", {
        for name in ["hub", "eight", "one", "idea"] {
            let m = Render.model(name, material: .blend)!, sheet = m.scene!.sheet!
            for side in Side.allCases {
                let c = sheet[side]
                /// The last baseline of a block and the first of the next.
                @MainActor func lines(_ b: Block) -> [CGFloat] { b.pieces.flatMap { p in p.runs.map { r in b.frame.minY + p.frame.minY + r.y + CGFloat(r.set.lines.count - 1) * Design.type(r.face).line + Design.type(r.face).baseline } }.sorted() }
                @MainActor func first(_ b: Block) -> CGFloat { let p = b.pieces.first { !$0.runs.isEmpty }!; return b.frame.minY + p.frame.minY + p.runs[0].y + Design.type(p.runs[0].face).baseline }
                for (a, b) in zip(c.blocks, c.blocks.dropFirst()) {
                    let gap = first(b) - lines(a).last!, isHeading = b.pieces[0].runs.first?.face == .heading, isCalm = a.key == "calm"
                    check(isCalm || gap == 40 || gap == 20 || isHeading && gap == 52 || a.key == "ideas" && gap == 28, "\(name): \(a.key) to \(b.key) is \(gap)")
                }
            }
        }
    }),
    ("nothing sticks out of its column", {
        for s in Scenes.all where !s.isClosed {
            let m = Render.model(s.name, material: .blend)!
            guard let sheet = m.scene!.sheet else { continue }
            // What came and what is asked set themselves (ArriveTests, PlateTests).
            if sheet.stack != nil || sheet.question != nil { continue }
            for stop in sheet.spots where !stop.stop.says.isEmpty {
                let l = Layout(m.words!.page, bar: stop.stop.key, at: m.place)
                for side in Side.allCases { for b in l[side].blocks { for p in b.pieces where p.kind == .text { for r in p.runs {
                    check(r.x + r.set.width + p.frame.minX <= l[side].width + 1, "\(s.name) \(p.key): \(r.text) ends at \(r.x + r.set.width + p.frame.minX)")
                } } } }
                // What Return does is always there and whole, and the words before it end before it.
                let says = l[stop.side].blocks.flatMap { b in b.pieces.filter(\.isSays) }
                same(says.count, 1)
                check(says[0].runs[0].text == "Return" || stop.stop.says.hasPrefix(says[0].runs[0].text), "\(s.name) \(stop.stop.key): \(says[0].runs[0].text)")
                near(Type.width(says[0].runs[0].text, .small), says[0].runs[0].set.width)
                let spot = l.spot(stop.stop.key)!
                let row = l[stop.side].blocks.flatMap { b in b.pieces.filter { !$0.isSays && !$0.runs.isEmpty && abs(b.frame.minY + $0.frame.midY - spot.bar.midY) < 4 } }
                same(row.count, 1)
                // An explanation under the label goes below what Return does.
                for r in row.flatMap(\.runs) where r.y < 20 { check(r.x + r.set.width <= says[0].frame.minX - 8, "\(s.name) \(stop.stop.key): \(r.text) runs into \(stop.stop.says)") }
                check(spot.bar.height == 24 || spot.bar.height > 40 && (spot.bar.height - 24).truncatingRemainder(dividingBy: 20) == 0, "\(spot.bar.height)")
            }
        }
    }),
    ("the bar moves no line", {
        let m = Render.model("eight", material: .blend)!, plain = m.words!.layout
        for s in plain.spots { let l = Layout(m.words!.page, bar: s.stop.key, at: m.place); same(l.spots, plain.spots); same(l.height, plain.height) }
    }),
    ("cutting: a name at a letter, a paragraph after a word, a command says what is missing", {
        let name = Type.set("A name that is much too long for its line", .name, width: 100, most: 1)
        check(name.lines.count == 1 && name.width <= 100 && name.width > 85)
        let text = Type.set("one two three four five six seven eight nine ten", .text, width: 100, most: 2, cut: .word)
        same(text.lines.count, 2)
        check(text.lines[1].text.hasSuffix("…") && text.width <= 100 && text.more > 0, text.lines[1].text)
        // Whole words, and no full stop before the dots.
        same(Type.set("It ends here. And then something longer comes that has no room", .text, width: 90, most: 1, cut: .word).lines[0].text.last, "…")
        for w in stride(from: 60.0, to: 400, by: 7) {
            let t = Type.set("It ends here. And then, something: longer comes (that has no room) in it at all and goes on", .text, width: w, most: 1, cut: .word).lines[0]
            check(t.width <= w && !t.text.dropLast().hasSuffix(".") && !t.text.dropLast().hasSuffix(",") && "It ends here. And then, something: longer comes (that has no room) in it at all and goes on".contains(t.text.dropLast()), "\(w): \(t.text)")
        }
        let code = Type.set("a\n  b\nc\nd\ne", .code, width: 100, most: 3, cut: .word)
        same(code.lines.map(\.text), ["a", "b", "c"])
        same(code.more, 2)
        same(Type.set("", .text, width: 100).lines.count, 1)
        // One word longer than the line is broken, not lost.
        check(Type.set(String(repeating: "w", count: 90), .text, width: 100).lines.count > 5)
        // Two lines of a question are about as long.
        let q = Type.set("Which of the two old apple trees do we have to cut before spring?", .ask, width: 544, balanced: true)
        check(q.lines.count == 2 && abs(q.lines[0].width - q.lines[1].width) < 100, "\(q.lines.map(\.width))")
    }),
    ("contrast is at least 4.5 on every ground", {
        func light(_ c: [Double]) -> Double { let l = c.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }; return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2] }
        func parts(_ c: NSColor) -> [Double] { [c.redComponent, c.greenComponent, c.blueComponent] }
        func over(_ c: NSColor, _ under: [Double]) -> [Double] { zip(parts(c), under).map { $0 * c.alphaComponent + $1 * (1 - c.alphaComponent) } }
        func ratio(_ a: [Double], _ b: [Double]) -> Double { let x = light(a), y = light(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05) }
        for m in Material.allCases {
            let look = Design.look(m)
            // The blur lies between black and, darkened what a white wall leaves of it.
            for wall in m == .blend ? [0.0] : m == .glass ? [0, 0.42] : [0, 1] {
                for g in look.ground {
                    let ground = over(g, [wall, wall, wall])
                    for ink in [Ink.ink, .second, .third, .accent] { check(ratio(parts(look.color(ink)), ground) >= 4.5, "\(m) \(ink) on \(wall): \(ratio(parts(look.color(ink)), ground))") }
                    for ink in [Ink.ink, .second] { check(ratio(parts(look.color(ink)), over(look.bar, ground)) >= 4.5, "\(m) \(ink) on the bar over \(wall): \(ratio(parts(look.color(ink)), over(look.bar, ground)))") }
                }
            }
        }
    }),
    ("a sheet of its own: under the notch, 640 wide, everything from one edge", {
        // What came and what is asked draw themselves; this is the countdown.
        var n = 0
        for s in Scenes.all where !s.isClosed {
            let m = Render.model(s.name, material: .blend)!
            guard let sheet = m.scene?.sheet, sheet.isOwn, sheet.stack == nil, sheet.question == nil else { continue }
            n += 1
            same(sheet.span, 435.5 - m.place.origin ... 1075.5 - m.place.origin)
            check(sheet.isOwn && sheet.right.blocks.isEmpty && sheet.left.x + m.place.origin == 483.5 && sheet.left.width == 544)
            // The neck of the strip ends inside the sheet, also under a long name.
            m.run(to: 20)
            check(m.stage.moment.strip.lowerBound + m.place.origin >= 436 + 36 - 0.5, "\(s.name): \(m.stage.moment.strip)")
            for b in sheet.left.blocks { for p in b.pieces { for r in p.runs { check(r.x + p.frame.minX + r.set.width <= 545, "\(s.name): \(r.text)") } } }
            // 24 under the last line, as in the mockup.
            near(sheet.height, sheet.left.height + 24 + Design.Sheet.top, 1)
        }
        check(n > 0)
    }),
    ("both columns begin on one baseline", {
        for s in Scenes.all where s.isOld {
            guard let sheet = Render.model(s.name, material: .blend)!.scene!.sheet else { continue }
            // The sheet of the countdown has one column.
            if sheet.isOwn { continue }
            same(Layout.first(sheet.left), Layout.first(sheet.right))
            check(min(sheet.left.blocks[0].frame.minY, sheet.right.blocks[0].frame.minY) == 0, "both were moved")
        }
    }),
    ("no word stands alone on a last line, and no line is more or lost", {
        let texts = ["A bench for two under the pear tree, wide enough for a book and a cup of tea, that nobody has to carry in when it rains for years.",
                     "One sail, light and quiet, like a sheet of paper. It rises when the leaves barely move.\nThe frame folds into a tube that fits under an arm, and nothing on it needs a tool or lay them."]
        var saved = 0
        for t in texts { for width in stride(from: 90.0, through: 460, by: 3.7) {
            let was = Type.set(t, .text, width: width), now = Type.set(t, .text, width: width, cut: .word)
            same(now.lines.count, was.lines.count)
            same(now.lines.map(\.text).joined(separator: " "), t.replacingOccurrences(of: "\n", with: " "))
            check(now.lines.allSatisfy { $0.width <= width })
            for (i, l) in now.lines.enumerated() where i > 0 && !l.text.contains(" ") && (l.text.hasSuffix(".") && (i == now.lines.count - 1 || t.contains(l.text + "\n"))) {
                check(now.lines[i - 1].text.split(separator: " ").count <= 2 || Type.width(now.lines[i - 1].text.split(separator: " ").last! + " " + l.text, .text) > width, "\(width): \(l.text)")
            }
            if now.lines.map(\.text) != was.lines.map(\.text) { saved += 1 }
        } }
        check(saved > 5, "\(saved)")
        // One that is cut ends as before, and a command breaks where it breaks.
        same(Type.set(texts[0], .text, width: 200, most: 2, cut: .word).lines[0].text, Type.set(texts[0], .text, width: 200).lines[0].text)
        for w in stride(from: 100.0, through: 400, by: 7) { same(Type.set("make planets && open build/orrery.html now", .code, width: w, cut: .word).lines.map(\.text), Type.set("make planets && open build/orrery.html now", .code, width: w).lines.map(\.text)) }
    }),
    ("VoiceOver gets every line once, with its words and its place, and every row as something to press", {
        for s in Scenes.all {
            let m = Render.model(s.name, material: .blend)!
            m.run(to: 20)
            // Nothing is said beside a question, nor where nothing is known yet.
            same(m.stripVoices.count, m.scene?.sheet?.question == nil && s.name != "first" ? 1 : 0)
            guard let sheet = m.scene?.sheet else { same(m.sheetVoices, []); continue }
            let all = m.sheetVoices, frame = m.stage.sheetFrame!
            same(Set(all.map(\.key)).count, all.count)
            for v in all { check(!v.words.isEmpty && v.frame.minX >= frame.minX && v.frame.maxX <= frame.maxX + 0.01 && v.frame.height >= 16, "\(s.name): \(v)") }
            let rows = all.compactMap { v -> String? in if case let .row(stop)? = v.press { stop.key } else { nil } }
            // The field in use speaks for itself.
            // (On the main page a reply without a link is only read.)
            same(rows.sorted(), sheet.spots.filter { sheet.page == nil || $0.stop.act != .nothing }.map(\.stop.key).filter { $0 != m.machine.typing && (sheet.stack == nil || $0 != sheet.stack!.open.map { $0 + ":t" }) }.sorted())
            let said = all.map(\.words).joined(separator: "\n")
            for side in Side.allCases { for b in sheet[side].blocks { for p in b.pieces where !p.isSays { for r in p.runs {
                if case .field(true, _) = p.kind { continue }
                check(said.contains(r.text), "\(s.name): \(r.text) is not said")
            } } } }
            // It is pressed where it is seen.
            for v in all { if case let .row(stop)? = v.press, frame.insetBy(dx: 0, dy: 20).contains(v.frame) { same(m.row(at: CGPoint(x: v.frame.midX, y: v.frame.midY)), stop.key) } }
        }
        let m = Render.model("own-several", material: .blend)!
        m.run(to: 20)
        check(m.sheetVoices.contains { $0.words.hasPrefix("Ticked, ") }, "\(m.sheetVoices.map(\.words))")
    }),
    ("a press of VoiceOver on a sheet that waits counts once, and only for the request it was meant for", {
        for isAnother in [false, true] {
            let m = Render.model("own-permission", material: .blend)!
            var answers: [String] = [], wait: (Double, @MainActor (Double) -> Void)?
            m.answer = { id, a in answers.append("\(id == S.makes.id ? "first" : "second") \(a)") }
            m.run(to: 2)
            guard let deny = m.sheetVoices.first(where: { $0.words.hasPrefix("Deny") })?.press else { check(false, "\(m.sheetVoices.map(\.words))"); return }
            check(!m.machine.showsBar)
            m.press(deny, at: 2) { s, then in wait = (s, then) }
            check(answers.isEmpty && m.machine.showsBar && (wait?.0 ?? 0) > 0.3, "\(answers)")
            if isAnother { (m.state, m.asks) = (S.state(chats: [S.chat(S.permission, asks: S.runs), S.working]), [S.runs]); m.refresh(at: 2.2) }
            m.run(to: 3)
            wait?.1(3)
            same(answers.count, isAnother ? 0 : 1); check(answers.allSatisfy { $0.hasPrefix("first deny") }, "\(answers)")
        }
        // With the keys there nothing has to wait.
        let m = Render.model("calm", material: .blend)!
        m.run(to: 3)
        m.press(m.sheetVoices.first { $0.words.hasPrefix("Train times") }!.press!, at: 3) { _, _ in check(false, "it waits") }
        same(m.machine.open, "c:trains")
    }),
    ("a field shows its last three lines and grows with them", {
        @MainActor func field(_ draft: String) -> Piece {
            let row = Row(label: "Say it", draft: draft, isUsed: true, stop: Stop(key: "c:a:f", item: "c:a", says: "Return sends it", act: .nothing, field: .reply("a", address: nil)))
            let l = Layout(Page(left: [Item(key: "c:a", isApart: false, parts: [.rows([row], stepsBack: false)])], right: [], isOwn: true), bar: "c:a:f", at: Place(Render.macBook))
            same(l.spots[0].bar.height, l.left.blocks[0].pieces[0].frame.height - 4)
            return l.left.blocks[0].pieces[0]
        }
        same([0, 1, 2, 3, 9].map { field((0 ..< $0).map { "line \($0)" }.joined(separator: "\n")).frame.height }, [28, 28, 48, 68, 68])
        same(field("a\n").frame.height, 48)
    }),
    ("an explanation follows its note as a sentence reads", {
        for (note, text, want) in [("ticked", "Low and green", "Ticked. Low and green"), ("Recommended", "by the door", "Recommended, by the door"), ("ticked", nil, "ticked"), (nil, "By the door", "By the door")] {
            let row = Row(label: "Thyme", note: note, text: text, stop: Stop(key: "c:a:r0", item: "c:a", says: "Return ticks it", act: .nothing))
            let l = Layout(Page(left: [Item(key: "c:a", isApart: false, parts: [.rows([row], stepsBack: false)])], right: [], isOwn: true), bar: nil, at: Place(Render.macBook))
            same(l.left.blocks[0].pieces.flatMap(\.runs).map(\.text), ["Thyme", want])
        }
    }),
]
