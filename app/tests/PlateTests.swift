import AppKit
@testable import HubCore

// The question in the middle: its places, how it moves, and what the page behind does meanwhile.

private typealias S = Scenes
private typealias P = Design.Plates

@MainActor private func scene(_ name: String, at t: Double = 9, isStill: Bool = false, isPlain: Bool = false, screen: ScreenFacts = Render.macBook) -> Model {
    let m = Render.model(name, material: .blend, screen: screen, isStill: isStill, isPlain: isPlain)!
    m.run(to: t)
    return m
}
/// A question of these answers over the closed notch, with the keys.
@MainActor private func ask(_ questions: [[String: Any]], over: Bool = false, screen: ScreenFacts = Render.macBook) -> Model {
    let a = S.plate(["questions": questions]), m = Render.model(over ? "calm" : "closed-quiet", material: .blend, screen: screen, isOld: false)!
    m.run(to: 1)
    m.canShow = true
    (m.state, m.asks) = (S.state(chats: [S.chat(S.question, asks: a)]), [a])
    m.send(.time, at: 1); m.run(to: 3); m.send(.keys, at: 3); m.run(to: 4)
    return m
}
private let arabic = "\u{627}\u{644}\u{62D}\u{62F}\u{64A}\u{642}\u{629} \u{627}\u{644}\u{635}\u{63A}\u{64A}\u{631}\u{629}"
private final class Sent { var all: [Answer] = [] }
@MainActor private func hold(_ m: Model, at t: Double) { m.send(.key(.press), at: t); m.run(to: t + 0.55); m.send(.release, at: t + 0.55) }

/// Every word of the block stands inside its answer, no two answers touch, and all of it is on the screen.
@MainActor private func whole(_ m: Model, _ name: String, _ screen: ScreenFacts = Render.macBook) {
    let a = m.stage.asking, parts = a.moving.parts
    guard let q = a.question else { check(false, "\(name): nothing is asked"); return }
    let set = PlateSet(q)
    var end = set.top
    for (i, p) in parts.enumerated() {
        check(p.y >= end - 0.01, "\(name): question \(i) lies over what is above"); end = p.y + p.head
        guard i == q.at else { continue }
        for b in p.plates { check(b.y >= end - 0.01, "\(name): two answers touch"); end = b.y + b.height }
    }
    for (k, r) in a.runs {
        check(r.set.width <= Double(r.width) + 1, "\(name) \(k): \(r.text) is \(r.set.width) wide")
        guard k.hasPrefix("a") || k.hasPrefix("m"), !k.hasPrefix("any") else { continue }
        check(r.x + r.set.width <= P.width - 2 * P.side + 1, "\(name) \(k): \(r.text) runs out")
    }
    check(m.stage.sheetFrame!.maxY <= screen.frame.height - Design.Sheet.below + 0.5, "\(name) reaches \(m.stage.sheetFrame!.maxY)")
    for v in m.sheetVoices { check(v.frame.maxY <= screen.frame.height - Design.Sheet.below + 0.5, "\(name): \(v.words) is under the screen") }
}

@MainActor private let placeOfPlates: [Test] = [
    ("while a question stands there nothing stands beside the camera, and it comes back without a jump", {
        for over in [false, true] {
            let a = S.askFour, m = Render.model(over ? "calm" : "closed-working", material: .blend, isOld: false)!
            m.run(to: 1); m.canShow = true
            let before = m.stage.moment
            same(before.says, 1)
            (m.state, m.asks) = (S.state(chats: [S.chat(S.question, asks: a), S.working]), [a])
            m.send(.time, at: 1)
            var was = before
            @MainActor func film(_ to: Double) { var t = m.stage.now; while t < to { t += 1 / 120; m.run(to: t); let n = m.stage.moment
                check(abs(n.says - was.says) < 0.1 && abs(n.first - was.first) < 6 && abs(n.strip.lowerBound - was.strip.lowerBound) < 6, "\(over) at \(t): \(was) \(n)")
                // Over an open page its neck stands still.
                if over { same(n.strip, before.strip) }
                was = n } }
            film(3)
            check(m.machine.asked != nil); same(was.says, 0); same(m.scene?.strip, StripWords(words: "")); same(m.stripVoices.count, 0)
            // Also what became of the way to Claude is said in the question itself.
            m.send(.went(false), at: 3); m.run(to: 3.1)
            same(was.says, m.stage.moment.says); same(m.stage.asking.question?.hint, "Claude did not open"); film(6)
            m.send(.keys, at: 6); m.run(to: 7); hold(m, at: 7); m.run(to: 7.6)
            same(m.stage.moment.says, 0)
            m.asks = []; m.state = S.state(chats: over ? [S.finished, S.working] : [S.working]); m.send(.time, at: 7.6)
            was = m.stage.moment; film(9.5)
            check(m.machine.asked == nil); same(was.says, 1); same(was.strip, before.strip); same(was.first, before.first)
        }
    }),
    ("the plates stand where the picked drawing has them", {
        // ask2.html, version 1: 16 for the first line, 7 under it, 22 for the question, 26 for an answer of one line, 42 for two.
        let m = scene("ask-four"), p = m.stage.asking.moving.parts[0]
        same(p.y, 23); same(p.head, 22)
        same(p.plates.map(\.y), [47, 92, 121, 166, 195])
        same(p.plates.map(\.height), [42, 26, 42, 26, 26])
        same(p.plates.map(\.lit), [1, 0, 0, 0, 0])
        // In a form it stands as far from the name; the questions that are not open are one line each.
        let f = scene("ask-form").stage.asking.moving.parts
        same(f[0].y, 23); same(f.map(\.head), [22, 22, 22, 22]); same(f.dropFirst().map(\.box), [0, 0, 0])
        // A permission says why and for how long under the name; the command is as high as its lines.
        let c = scene("ask-perm3").stage.asking.moving.parts[0]
        same(c.y, 39); same(c.head, 3 * 16 + 6)
        // Over an open page it stands in its middle, under the camera.
        let o = scene("ask-four-over"), page = o.stage.pageFrame, a = o.stage.asking.voices(o.scene!.sheet!.spots)[0].frame
        near(a.minX, Double(o.place.camera.lowerBound + o.place.camera.upperBound) * 0.5 - 194, 0.51)
        near(a.minY + (o.stage.asking.moving.height + P.foot) * 0.5, page.midY, 0.51)
    }),
    ("a text breaks only where the whole width of its plate is used up", {
        let wide = P.width - 2 * P.side
        @MainActor func texts(_ name: String) -> [PlateSet.Answer] { PlateSet(scene(name).stage.asking.question!).parts.flatMap(\.answers) }
        for name in S.cases.map({ "ask-" + $0.0 }) {
            for a in texts(name) {
                for r in [a.label] + a.more where r.set.lines.count > 1 {
                    let l = r.set.lines.map(\.text)
                    same(r.x + r.width, wide)
                    // The next word has no room. At the end one word takes another one with it.
                    for (i, next) in l.dropFirst().enumerated() where i < l.count - 2 || next.split(separator: " ").count != 2 {
                        check(Type.width(l[i] + " " + next.split(separator: " ")[0], r.face) > r.width, "\(name): \(l)")
                    }
                }
            }
        }
    }),
    ("what is recommended runs on behind the explanation like its last word, or begins the next line where the explanations begin", {
        let wide = P.width - 2 * P.side
        @MainActor func both(_ label: String, _ text: String?) -> [PlateSet.Answer] {
            PlateSet(ask([S.asked("Which one?", [S.option(label + " (Recommended)", text), S.option("Not yet", "It waits")])]).stage.asking.question!).parts[0].answers
        }
        @MainActor func first(_ label: String, _ text: String?) -> PlateSet.Answer { both(label, text)[0] }
        /// Where the tag is, against the end of the words before it.
        @MainActor func follows(_ a: PlateSet.Answer, _ words: Run, onNext: Bool, _ what: String) {
            guard let tag = a.more.first(where: { $0.text == "Recommended" }) else { check(false, "no tag, " + what); return }
            let l = words.set.lines, end = words.x + l.last!.width, line = Double(l.count - 1)
            if onNext { same(tag.x, words.x); same(tag.y, words.y + (line + 1) * P.line) } else { near(tag.x - end, 12, 1.01); same(tag.y, words.y + line * P.line) }
            check(tag.x + tag.width <= wide + 1 && (end + 12 + tag.width <= wide + 1) == !onNext, what)
            same(a.height, tag.y + P.line + P.top)
        }
        let long = "The long bed at the south wall of the old house", more = "It has sun from the morning on, and the water is not far from there"
        // Beside the label: one line with room, one without, two lines.
        for (text, onNext, lines) in [("All that needs sun", false, 1), ("All that needs sun, in one long bed", true, 1), (more, false, 2), (more + ", all summer", true, 2)] {
            let a = first("The south wall", text), words = a.more.first { $0.text == text }
            check(words!.x > 0); same(words?.set.lines.count, lines); follows(a, words!, onNext: onNext, text)
        }
        // Under it.
        for (text, onNext, lines) in [("It has sun", false, 1), ("It has sun from the morning on, and water is not far", true, 1), (more + ", which helps", false, 2)] {
            let a = first(long, text), words = a.more.first { $0.text == text }
            same(words?.x, 0); same(words?.y, P.top + P.line); same(words?.set.lines.count, lines); follows(a, words!, onNext: onNext, text)
        }
        // Without an explanation it stands where that would begin, or behind the long name.
        let bare = both("The south wall", nil), alone = first(long, nil)
        same(bare[0].more.map(\.text), ["Recommended"]); same(bare[0].more[0].x, bare[1].more[0].x); same(bare[0].more[0].y, P.top); same(bare[0].height, P.line + 2 * P.top)
        follows(alone, alone.label, onNext: alone.label.set.lines.last!.width + 12 + Type.width("Recommended", .page) > wide, "alone")
    }),
    ("every case is whole on every screen", {
        for (w, h) in [(1512.0, 982.0), (1147, 745), (1024, 665)] {
            for s in S.plates + S.plateMoments where !["ask-answered", "ask-gone"].contains(s.name) { let screen = Render.macBook(w, h); whole(scene(s.name, screen: screen), "\(s.name) at \(w)", screen) }
        }
    }),
    ("words nobody has thought of: none, one of 300 letters, from right to left, long names, long explanations", {
        let w = String(repeating: "w", count: 300), long = String(repeating: "It grows beside the wall and wants water twice a week. ", count: 12)
        let sets: [[[String: Any]]] = [[S.asked("", [S.option("", ""), S.option(" ")])], [S.asked(w, [S.option(w, w), S.option("Not yet", w)])], [S.asked(arabic + "?", [S.option(arabic, arabic + " " + arabic), S.option(arabic)])],
                                       [S.asked("Which one?", [S.option("The long bed at the south wall of the house", "It has sun"), S.option("Both", long)])], (0 ..< 4).map { _ in S.asked(long, (0 ..< 4).map { _ in S.option("The wall", long) }) }]
        for (n, q) in sets.enumerated() { for over in [false, true] { whole(ask(q, over: over), "set \(n)") } }
    }),
    ("nothing of a question and its answers is cut, on no screen, and what is out of sight cannot be sent", {
        func many(_ n: Int, _ end: String) -> String { (0 ..< n).map { "part\($0)" }.joined(separator: " ") + " " + end }
        let long = many(60, "AND DELETE ALL"), why = many(90, "AND SEND IT"), question = many(80, "AND THIS IS THE END")
        for screen in [Render.macBook, Render.macBook(1024, 665)] {
            for q in [[S.asked(question, [S.option(long, why), S.option("No", why), S.option("Two\nlines", "No more")])], [S.asked("Which one?", [S.option("Two\nlines"), S.option("Yes")])]] {
                let m = ask(q, screen: screen), sent = Sent(); m.answer = { sent.all.append($1) }
                let a = m.stage.asking
                for (k, r) in a.runs { check(r.set.more == 0 && !(r.set.lines.last?.text.hasSuffix("…") ?? false), "\(k): \(r.set.lines.last?.text ?? "")") }
                let all = Set(a.runs.values.map { $0.set.lines.map(\.text).joined(separator: " ") })
                for o in q[0]["options"] as! [[String: Any]] { for t in o.values { check(all.contains((t as! String).replacingOccurrences(of: "\n", with: " ")), "\(t)") } }
                // Every line of an answer lies on its own surface.
                for (j, p) in PlateSet(a.question!).parts[0].answers.enumerated() { for r in [p.label] + p.more { check(r.y + Double(r.set.lines.count) * P.line + P.top <= p.height + 0.01, "\(j): \(r.text.prefix(20))") } }
                whole(m, "\(screen.frame.width)", screen)
                check(m.sheetVoices.allSatisfy { $0.frame.minY >= m.stage.asking.voices([])[0].frame.minY - 0.5 })
                var t = 4.0
                if m.machine.isUnread {
                    hold(m, at: t); m.tap("c:beds:q0:r0", at: t + 0.6); t += 1
                    same(sent.all, [])
                    same(m.stage.asking.question!.foot(nil), "Down for the rest")
                    for _ in 0 ..< 40 where m.machine.isUnread { m.send(.key(.down), at: t); m.run(to: t + 0.5); t += 0.5 }
                    check(!m.machine.isUnread)
                    // The first answer is out of sight by now, so Return only shows it.
                    if !a.moving.seesBar {
                        same(a.question!.foot(nil), "Enter shows the chosen answer")
                        check(m.row(at: CGPoint(x: m.sheetVoices[0].frame.midX, y: a.root.frame.minY + 1)) == nil)
                        hold(m, at: t); m.run(to: t + 1.5); t += 1.5; same(sent.all, [])
                    }
                }
                check(a.moving.seesBar && m.machine.bar == "c:beds:q0:r0")
                // The arrows take the view along.
                for k in [Key.down, .down, .up, .up] where q[0]["options"].map({ ($0 as! [Any]).count }) == 3 { m.send(.key(k), at: t); m.run(to: t + 0.7); t += 0.7; check(a.moving.seesBar) }
                hold(m, at: t)
                same(sent.all, [.answers([(q[0]["options"] as! [[String: Any]])[0]["label"] as! String])])
            }
        }
        check(ask([S.asked(question, [S.option(long, why), S.option("No", why)])], screen: Render.macBook(1024, 665)).machine.isUnread)
    }),
    ("each question of a form that is too long is read for itself, and own words stay in sight", {
        let screen = Render.macBook(1024, 665), why = String(repeating: "It grows beside the wall and wants water twice a week. ", count: 12)
        let m = ask((0 ..< 2).map { n in S.asked("Which bed is number \(n)?", (0 ..< 4).map { S.option("Bed \($0)", why) }) }, screen: screen), sent = Sent()
        m.answer = { sent.all.append($1) }
        var t = 4.0
        @MainActor func read() { for _ in 0 ..< 40 where m.machine.isUnread { m.send(.key(.down), at: t); m.run(to: t + 0.5); t += 0.5 } }
        check(m.machine.isUnread)
        m.send(.key(.right), at: t); m.run(to: t + 0.5); t += 0.5
        same(m.stage.asking.question?.at, 0)
        read(); m.stage.asking.scrollToBar(); m.send(.time, at: t); m.run(to: t + 0.5); t += 0.5
        hold(m, at: t); m.run(to: t + 1.5); t += 1.5
        same(m.stage.asking.question?.at, 1); check(m.machine.isUnread, "the second one was not read"); near(m.stage.asking.moving.scroll.x, 0)
        read()
        // Its last answer is a field. Typed or scrolled, that never leaves its place.
        for _ in 0 ..< 4 { m.send(.key(.down), at: t); m.run(to: t + 0.5); t += 0.5 }
        same(m.machine.typing, "c:beds:q1:f")
        m.send(.wrote(String(repeating: "Between the pear and the wall. ", count: 6)), at: t); m.run(to: t + 1); t += 1
        m.scroll(.left, by: -400, at: t); m.run(to: t + 0.5)
        let f = m.stage.fieldFrame!, foot = m.sheetVoices.last!.frame
        check(f.maxY <= foot.minY && f.height >= 3 * P.line - 0.1, "\(f) \(foot)")
        same(sent.all, [])
    }),
    ("what always covers stands there exactly, or it is not offered", {
        let m = scene("ask-perm")
        check(m.stage.asking.runs.values.contains { $0.text == "Bash(git push:*)" && $0.face == .pageCode && $0.set.lines.count == 1 && $0.set.width <= $0.width })
        let wide = S.plate(["command": "make"], "Bash", rule: String(repeating: "make planets/", count: 8))
        let p = words(S.state(chats: [S.chat(S.permission, asks: wide)]), View(own: ["c:orrery"]), asks: [wide])
        same(p.question!.rows[0].map(\.label), ["Allow", "Deny"])
    }),
    ("a command of 200 KB is there at once, can be read to its end, and only what is in sight is a picture", {
        let big = S.plate(["command": (1 ... 4000).map { "cp build/planets/part-\($0).svg site/planets/part-\($0).svg" }.joined(separator: "\n")], "Bash"), m = Render.model("closed-quiet", material: .blend)!
        m.run(to: 1); m.canShow = true
        (m.state, m.asks) = (S.state(chats: [S.chat(S.permission, asks: big)]), [big])
        let t = Date()
        m.send(.time, at: 1); m.run(to: 2)
        check(Date().timeIntervalSince(t) < 3, "\(Date().timeIntervalSince(t)) s")
        check(m.machine.isUnread)
        m.scroll(.left, by: 1e7, at: 2); m.run(to: 3)
        check(!m.machine.isUnread)
        check(m.stage.asking.pictures <= 3, "\(m.stage.asking.pictures)")
        // While Return is held somebody looks at the keyboard twenty times a second. That must not stand in the way.
        m.send(.keys, at: 3); m.run(to: 4); m.send(.key(.press), at: 4)
        let h = Date()
        for i in 1 ... 10 { m.send(.time, at: 4 + Double(i) / 20) }
        check(m.machine.isArmed && Date().timeIntervalSince(h) < 0.25, "\(Date().timeIntervalSince(h)) s")
    }),
]

@MainActor private let motionOfPlates: [Test] = [
    ("the page behind is made soft once, however long the question stands, and is itself again afterwards", {
        let m = Render.model("calm", material: .blend, isOld: false)!
        m.run(to: 2)
        let before = m.stage.panel.shown, height = m.stage.sheetFrame!
        check(before.count > 5)
        m.canShow = true
        (m.state, m.asks) = (S.state(chats: [S.chat(S.question, asks: S.askFour), S.finished, S.working]), [S.askFour])
        m.send(.time, at: 2); m.run(to: 3); m.send(.keys, at: 3); m.run(to: 4)
        same(m.stage.asking.softened, 1); same(m.stage.asking.covers, 1)
        m.send(.key(.down), at: 4); m.run(to: 5)
        same(m.stage.panel.shown.map(\.text), before.map(\.text)); same(m.stage.panel.covers, 1)
        hold(m, at: 5); m.run(to: 5.7)
        check(m.machine.asked != nil && m.stage.asking.softened == 1)
        // What came next in the files: it works again.
        (m.state, m.asks) = (S.state(chats: [S.finished, S.working]), [])
        m.refresh(at: 5.7); m.run(to: 8)
        check(m.machine.sheet == .hub && !m.stage.asking.isShown && m.stage.asking.veil.isHidden && m.stage.asking.covers == 0)
        same(m.stage.asking.softened, 1)
        same(m.stage.sheetFrame, height)
        same(m.stage.panel.shown.map { "\($0.text) \($0.x) \($0.y)" }, before.map { "\($0.text) \($0.x) \($0.y)" }); same(m.stage.panel.covers, 0); check(m.stage.panel.over.isHidden)
    }),
    ("all of it comes to rest, open, held and gone", {
        for name in ["ask-four", "ask-four-over", "ask-form-later", "ask-ticked", "ask-hold", "ask-huge", "ask-answered"] {
            let m = Render.model(name, material: .blend)!
            m.run(to: 12)
            check(!m.stage.tick(12.02), "\(name) goes on")
        }
    }),
    ("it moves without a jump, and the black never gives way when the next one takes its place", {
        let m = Render.model("closed-quiet", material: .blend)!
        m.run(to: 1); m.canShow = true
        (m.state, m.asks) = (S.state(chats: [S.chat(S.permission, asks: S.push), S.chat(S.question, asks: S.askFour)]), [S.push, S.askFour])
        m.send(.time, at: 1); m.run(to: 3); m.send(.keys, at: 3); m.run(to: 4)
        let first = m.machine.asked!, low = m.stage.sheetFrame!.height
        hold(m, at: 4)
        var t = 4.55, last = m.stage.asking.moving.height, least = last
        while t < 6 { t += 1 / 120; m.run(to: t); let h = m.stage.asking.moving.height; check(abs(h - last) < 14, "it jumps by \(h - last) at \(t)"); (last, least) = (h, min(least, h)); check(m.stage.asking.moving.here > 0.95, "the black gives way at \(t)") }
        check(m.machine.asked != nil && m.machine.asked != first && least > 40 && low > 100)
        // Not a key that was meant for the first one counts for the second.
        check(!m.machine.isArmed)
    }),
    ("only one is asked at a time, and one that is answered in Claude makes room by itself", {
        let m = Render.model("closed-quiet", material: .blend)!
        m.run(to: 1); m.canShow = true
        let a = S.chat(S.permission, asks: S.push), b = S.chat(S.question, asks: S.askFour)
        (m.state, m.asks) = (S.state(chats: [a]), [S.push])
        m.send(.time, at: 1); m.run(to: 2)
        (m.state, m.asks) = (S.state(chats: [a, b]), [S.push, S.askFour])
        m.send(.time, at: 2); m.run(to: 3)
        same(m.machine.asked, "c:orrery")
        same(m.stage.asking.question?.name, "Orrery")
        (m.state, m.asks) = (S.state(chats: [S.working, b]), [S.askFour])
        m.refresh(at: 3); m.run(to: 4)
        same(m.machine.asked, "c:beds")
        same(m.stage.asking.question?.name, "Garden plan")
        (m.state, m.asks) = (S.state(chats: [S.working]), [])
        m.refresh(at: 4); m.run(to: 6)
        check(m.machine.sheet == nil && !m.stage.asking.isShown && !m.stage.hasSheet)
    }),
    ("held, the chosen answer is squeezed and the others step back; let go early all of it is as before", {
        let m = scene("ask-four", at: 5), a = m.stage.asking
        m.send(.key(.press), at: 5); m.run(to: 5.45)
        let p = a.moving.parts[0].plates
        check(p[0].press > 0.8 && p[1].press == 0 && p[0].strength == 1 && p[1].strength < 0.45, "\(p)")
        m.send(.release, at: 5.45); m.run(to: 7)
        same(a.moving.parts[0].plates.map(\.press), [0, 0, 0, 0, 0]); same(a.moving.parts[0].plates.map(\.strength), [1, 1, 1, 1, 1])
        check(m.machine.asked != nil)
    }),
    ("with less motion nothing travels or is squeezed; with nothing that shines through the page is gone behind it", {
        let m = scene("ask-four", at: 1.2, isStill: true)
        same(m.stage.asking.moving.here, 1)
        m.run(to: 5); m.send(.key(.press), at: 5); m.run(to: 5.4)
        same(m.stage.asking.moving.parts[0].plates[0].press, 0)
        let o = scene("ask-four-over", isStill: true)
        check(o.stage.asking.softened == 1 && o.stage.asking.covers == 1)
        let p = scene("ask-four-over", isPlain: true)
        check(p.stage.asking.softened == 0 && p.stage.asking.covers == 1)
        // Nothing shines through, nor a light page: the words at the foot are white.
        let light = Render.model("ask-four-over", material: .light)!
        light.run(to: 6)
        check(light.stage.asking.hidesGlass && o.stage.asking.hidesGlass && p.stage.asking.hidesGlass)
        // The strip says it with fewer greys: the third one is lighter.
        check(Design.Black.plain.three.alphaComponent > Design.Black.three.alphaComponent)
    }),
]

@MainActor private let handOnPlates: [Test] = [
    ("a form: a click on a question opens it, its answer stays beside it, and the last one sends all", {
        let m = scene("ask-form", at: 4)
        var sent: [Answer] = []
        m.answer = { sent.append($1) }
        @MainActor func click(_ k: String, _ t: Double) { m.send(.move(k), at: t); m.run(to: t + 0.7); m.tap(k, at: t + 0.7); m.run(to: t + 1.5) }
        click("c:beds:h2", 4)
        same(m.stage.asking.question?.at, 2)
        click("c:beds:q2:r1", 6)                              // The first twelve; on to the next that was not seen
        same(m.stage.asking.question?.at, 3)
        same(m.stage.asking.question?.heads.map(\.said), ["The south wall", nil, "The first twelve", "Flat stones"])
        click("c:beds:q3:r1", 8)
        same(m.stage.asking.question?.at, 1); check(sent.isEmpty)
        click("c:beds:q1:r0", 10)
        same(sent, [.answers(["The south wall (Recommended)", "The compost (Recommended)", "The first twelve", "Oak boards"])])
    }),
    ("letters are own words only in their field: an arrow or a click goes there, and Right goes from Deny to its reason", {
        let m = scene("ask-four", at: 4)
        m.send(.type("o"), at: 4); m.run(to: 4.1)
        check(!m.machine.hasKeys && m.machine.drafts.isEmpty, "a letter for the app in front")
        let n = scene("ask-four", at: 4)
        for i in 0 ..< 4 { n.send(.key(.down), at: 4 + Double(i) / 50) }
        same(n.machine.typing, "c:beds:q0:f")
        n.send(.wrote("o"), at: 4.1); n.run(to: 4.2)
        same(n.machine.drafts.values.map { $0 }, ["o"])
        check(n.stage.fieldFrame != nil)
        // A short tap does not send them.
        n.send(.key(.press), at: 5); n.run(to: 5.1); n.send(.release, at: 5.1); n.run(to: 6)
        check(n.machine.asked != nil)
        let p = scene("ask-perm", at: 4)
        var sent: [Answer] = []
        p.answer = { sent.append($1) }
        p.send(.key(.up), at: 4); p.send(.key(.down), at: 4); p.send(.type("n"), at: 4.1); p.run(to: 4.2)
        check(p.machine.typing == nil && !p.machine.hasKeys)
        p.send(.shortcut, at: 5); p.run(to: 6)
        p.send(.key(.right), at: 6); same(p.machine.typing, nil)
        p.send(.key(.down), at: 6); same(p.machine.typing, nil)
        p.send(.key(.right), at: 6.2); p.send(.wrote("not today"), at: 6.3); p.run(to: 6.4)
        hold(p, at: 7)
        same(sent, [.deny("not today")])
    }),
    ("a click ticks, and the hint itself sends what is ticked", {
        let m = scene("ask-any", at: 4)
        var sent: [Answer] = []
        m.answer = { sent.append($1) }
        m.send(.move("c:beds:q0:r2"), at: 4); m.run(to: 5)
        m.tap("c:beds:q0:r2", at: 5); m.run(to: 6)
        check(sent.isEmpty && m.stage.asking.question!.rows[0][2].isTicked)
        guard let v = m.sheetVoices.first(where: { $0.words == "Send these" }) else { check(false, "nothing sends it"); return }
        same(m.row(at: CGPoint(x: v.frame.midX, y: v.frame.midY)), "c:beds:send")
        m.send(.move("c:beds:send"), at: 6); m.tap("c:beds:send", at: 6.1)
        same(sent, [.answers(["Roses"])])
    }),
]

@MainActor let plateTests: [Test] = placeOfPlates + motionOfPlates + handOnPlates
