import Foundation

private func spot(_ key: String, _ side: Side = .left, _ y: Double, act: Act = .open("claude://a"), hold: Act? = nil) -> Spot {
    let item = String(key.split(separator: "/")[0])
    return Spot(stop: Stop(key: key, item: item, says: "", act: act, hold: hold), side: side, bar: CGRect(x: 0, y: y, width: 100, height: 24), item: y ... y + 40)
}
/// Return goes down at `t` and is let go after `s` seconds.
@MainActor private func press(_ m: inout Machine, at t: Double, for s: Double = 0.1) -> [Machine.Effect] { m.handle(.key(.press), at: t) + stay(&m, t, t + s) + m.handle(.release, at: t + s) }
/// Return stays down, and whoever looks sees it.
@MainActor private func stay(_ m: inout Machine, _ from: Double, _ to: Double, _ held: Machine.Held = .alone) -> [Machine.Effect] {
    var out: [Machine.Effect] = [], t = from
    while t < to { t = min(to, m.next.map { max($0, t + 0.001) } ?? to); out += m.handle(.look(held), at: t) }
    return out
}
private let rows = [spot("c:a/1", 0, act: .fold("c:a"), hold: .open("claude://a")), spot("c:b/1", 100), spot("c:b/2", 128), spot("i:x/1", .right, 90, act: .fold("i:x"))]
private func spot(_ key: String, _ y: Double, act: Act = .open("claude://a"), hold: Act? = nil) -> Spot { spot(key, .left, y, act: act, hold: hold) }

/// Opened by itself, and it has the keys.
@MainActor private func itself(_ spots: [Spot] = rows) -> Machine {
    var m = Machine()
    _ = m.handle(.news(["c:a"]), at: 0)
    m.page(spots, at: 0)
    _ = m.handle(.shortcut, at: 0)
    _ = m.handle(.time, at: 0.7)
    return m
}
/// Opened by the shortcut at 0 with these rows; from 1 on everything counts.
private func opened(_ spots: [Spot] = rows) -> Machine {
    var m = Machine()
    _ = m.handle(.shortcut, at: 0)
    m.page(spots, at: 0)
    _ = m.handle(.time, at: 1)
    return m
}

@MainActor let machineTests: [Test] = [
    ("a rest on the strip opens, a pass does not", {
        var m = Machine()
        _ = m.handle(.enter, at: 0)
        check(m.isInside && !m.isOpen)
        near(m.next!, 0.2, 0.0001)
        _ = m.handle(.leave, at: 0.15)
        _ = m.handle(.time, at: 0.3)
        check(!m.isOpen && !m.isInside && m.next == nil)
        _ = m.handle(.enter, at: 1)
        _ = m.handle(.time, at: 1.2)
        check(m.isOpen && !m.hasKeys && m.wantsKeys, "it waits until nobody types")
        _ = m.handle(.keys, at: 1.3)
        check(m.hasKeys)
    }),
    ("leaving closes it a moment later, coming back keeps it", {
        var m = Machine()
        _ = m.handle(.enter, at: 0); _ = m.handle(.time, at: 0.2)
        m.page(rows, at: 0.2)
        _ = m.handle(.leave, at: 1)
        _ = m.handle(.time, at: 1.3)
        check(m.isOpen)
        _ = m.handle(.enter, at: 1.31)
        _ = m.handle(.time, at: 2)
        check(m.isOpen)
        _ = m.handle(.leave, at: 3)
        _ = m.handle(.time, at: 3.33)
        check(!m.isOpen && !m.hasKeys && m.next == nil)
    }),
    ("opened with the keys it stays when the pointer goes by", {
        var m = opened()
        _ = m.handle(.enter, at: 1); _ = m.handle(.leave, at: 1.1); _ = m.handle(.time, at: 5)
        check(m.isOpen)
        _ = m.handle(.shortcut, at: 6)
        check(!m.isOpen)
    }),
    ("a click elsewhere or on another app closes it", {
        var m = opened()
        _ = m.handle(.clickElsewhere, at: 1)
        check(!m.isOpen)
    }),
    ("the bar starts at the first chat, else at an idea", {
        same(opened().bar, "c:a/1")
        same(opened([spot("d:yesterday/1", 0), rows[3]]).bar, "i:x/1")
        same(opened([spot("d:yesterday/1", 0)]).bar, "d:yesterday/1")
        same(opened([]).bar, nil)
    }),
    ("arrows walk a column and change to the nearest row beside it", {
        var m = opened()
        for (k, bar) in [(Key.down, "c:b/1"), (.down, "c:b/2"), (.right, "i:x/1"), (.right, "i:x/1"), (.left, "c:b/1"), (.up, "c:a/1")] { same(m.handle(.key(k), at: 1), []); same(m.bar, bar) }
        same(m.handle(.key(.up), at: 1), [.scrollToEnd(.left, isTop: true)])
        same(m.bar, "c:a/1")
    }),
    ("nothing is accepted right after the bar came by itself", {
        var m = Machine()
        _ = m.handle(.shortcut, at: 0)
        m.page(rows, at: 0)
        _ = m.handle(.key(.down), at: 0.1)
        check(m.showsDead)
        same(press(&m, at: 0.24), [])
        same(press(&m, at: 0.36), [.go("claude://a")])
        check(!m.showsDead)
    }),
    ("Return acts, holding it does the other thing", {
        var m = opened()
        same(m.handle(.key(.press), at: 1), [])
        same(m.holdFrom, 1)
        same(m.handle(.release, at: 1.2), [])
        same(m.open, "c:a")                      // a short press unfolds
        m = opened()
        _ = m.handle(.key(.press), at: 1)
        near(m.next!, 1.05, 0.0001)              // somebody has to look whether it is really down
        same(stay(&m, 1, 1.5), [])               // while it is down nothing leaves the sheet, or its release would come up elsewhere
        check(m.isArmed && m.next != nil)
        same(m.handle(.release, at: 1.6), [.go("claude://a")])
        same(m.open, nil)
        _ = m.handle(.key(.down), at: 2)
        same(m.handle(.key(.press), at: 2), [])  // also on a row with one meaning
        same(m.handle(.release, at: 2.1), [.go("claude://a")])
    }),
    ("a sheet that came by itself: held half a second and let go it acts, let go earlier nothing", {
        for (s, does) in [(0.05, false), (0.49, false), (0.5, true), (30, true)] {
            var m = itself()
            same(press(&m, at: 1, for: s), does ? [.go("claude://a")] : [])
            check(m.holdFrom == nil && !m.isArmed && m.next == nil)
        }
    }),
    ("Return was down before the sheet had the keys, and its repeats, do nothing until it was let go once", {
        var m = itself()
        for t in [1.0, 1.03, 1.5, 2] { same(m.handle(.still, at: t), []) }
        check(m.holdFrom == nil)
        same(m.handle(.release, at: 2.1), [])
        same(press(&m, at: 3, for: 0.6), [.go("claude://a")])
        // Repeats begin no hold anew after another key called it off, and none on the row that is under it then.
        m = itself()
        _ = m.handle(.key(.press), at: 1); _ = m.handle(.still, at: 1.4); _ = m.handle(.key(.down), at: 1.45)
        for t in [1.5, 1.6] { same(m.handle(.key(.press), at: t), []); same(m.handle(.still, at: t), []) }
        same(m.handle(.time, at: 2.5), [])
        same(m.handle(.release, at: 2.6), [])
    }),
    ("no Escape, no click away and no time ends a question", {
        var m = itself()
        for t in stride(from: 1.0, to: 100_000, by: 9_999) { for e in [Machine.Event.key(.escape), .time, .enter, .leave, .clickElsewhere, .click(nil)] { same(m.handle(e, at: t), []) } }
        check(m.asked != nil)
    }),
    ("another key calls the hold off", {
        for k in [Key.escape, .down] {
            var m = opened()
            _ = m.handle(.key(.press), at: 1)
            _ = m.handle(.key(k), at: 1.2)
            same(m.handle(.time, at: 2), [])
            same(m.handle(.release, at: 2.1), [])
            check(m.isOpen && m.open == nil)
        }
    }),
    ("Escape folds what is open, then closes", {
        let name = spot("c:a/:t", 0, act: .fold("c:a"), hold: .open("claude://a")), rows = [name] + rows[1...]
        var m = opened(rows)
        _ = m.handle(.key(.press), at: 1); _ = m.handle(.release, at: 1.1)
        m.page([name, spot("c:a/2", 60)] + rows[1...], at: 1.1)
        same(m.bar, "c:a/2")                     // on what can be done with it
        _ = m.handle(.key(.escape), at: 2)
        check(m.isOpen && m.open == nil)
        m.page(rows, at: 2)
        same(m.bar, "c:a/:t")
        // What has no line with a name, such as a long command, begins with its first row.
        m = opened([spot("c:p/r0", 0, act: .fold("c:p"))])
        _ = press(&m, at: 1)
        m.page([spot("c:p/r0", 60, act: .answer(UUID(), .deny(""))), spot("c:p/r2", 88)], at: 1)
        same(m.bar, "c:p/r0")
        same(press(&m, at: 1.5), [])
        m = opened(rows)
        _ = m.handle(.key(.escape), at: 1.2)
        check(!m.isOpen)
    }),
    ("a row that goes away takes no key with it", {
        var m = opened()
        _ = m.handle(.key(.down), at: 1)
        m.page([rows[0], rows[2], rows[3]], at: 2)   // the chat's first row is gone
        same(m.bar, "c:b/2")
        same(press(&m, at: 2.1), [])
        same(press(&m, at: 2.4), [.go("claude://a")])
        // The same row, moved by what came above it: also not at once.
        m.page([rows[0], spot("c:b/2", 180), rows[3]], at: 3)
        same(press(&m, at: 3.1), [])
        // A hold on a row that vanishes comes to nothing.
        m = opened()
        _ = m.handle(.key(.press), at: 1)
        m.page([rows[3]], at: 1.2)
        same(m.handle(.time, at: 1.6), [])
        // Return went down, its row moved, Return is let go: that press was meant for another picture.
        m = opened()
        _ = m.handle(.key(.press), at: 1)
        m.page([spot("c:a/1", 60, act: .fold("c:a"), hold: .open("claude://a"))] + rows[1...], at: 1.1)
        _ = m.handle(.release, at: 1.2)
        same(m.open, nil)
        // A list of the same rows is no reason to wait.
        m = opened()
        m.page(rows, at: 2)
        same(m.deadUntil, 0.35)
    }),
    ("a click counts only after the pointer moved, and not on nothing", {
        var m = Machine()
        _ = m.handle(.enter, at: 0); _ = m.handle(.time, at: 0.2)
        m.page(rows, at: 0.2)
        _ = m.handle(.move("c:b/1"), at: 0.5)    // the sheet has just come under it
        same(m.bar, "c:a/1")
        same(m.tap("c:b/1", at: 0.62), [])
        _ = m.handle(.move("c:b/1"), at: 0.7)
        same(m.bar, "c:b/1")
        same(m.tap(nil, at: 0.8), [])
        same(m.tap("c:gone/1", at: 0.8), [])
        same(m.tap("c:b/1", at: 0.8), [.go("claude://a")])
        _ = m.handle(.move(nil), at: 1)
        same(m.bar, "c:b/1")                     // between two rows it stays where it was
    }),
    ("a click on what came only opens it, wherever on the black it lands", {
        /// Two lines that came at 0, and the rows of what stands there.
        @MainActor func lines() -> Machine { var m = Machine(); _ = m.handle(.arrived(["a:1", "a:2"]), at: 0); rows(&m, 0); return m }
        @MainActor func rows(_ m: inout Machine, _ t: Double) { m.page([spot("a:1/t", 0, act: .whole), spot("a:2/t", 28, act: .whole)], at: t) }
        /// Opened by the click and with the keys, as one movement: nothing else follows it.
        @MainActor func opens(_ m: inout Machine, _ item: String, _ t: Double, line: Int = #line) {
            same(m.sheet, .whole, line: line); same(m.reply, item, line: line); check(m.hasKeys && !m.wantsKeys, line: line)
            let was = m; rows(&m, t)
            for d in [0.1, 0.25, 1] { same(m.handle(.time, at: t + d), [], line: line) }
            check(m.looks(like: was) || m.sheet == .whole && m.reply == item && m.hasKeys, line: line)
        }
        // On the strip: the reply, never the main page. Once more: nothing.
        var m = lines(); _ = m.handle(.enter, at: 5); same(m.handle(.clickStrip, at: 5.05), []); opens(&m, "a:1", 5.05)
        var was = m; same(m.handle(.clickStrip, at: 5.2), []); same(m, was); same(m.handle(.clickStrip, at: 9), []); same(m.sheet, .whole)
        // Nor by pointing at the strip, while something hangs there.
        m = lines(); _ = m.handle(.enter, at: 5); _ = m.handle(.time, at: 5.3); same(m.sheet, .whole)
        was = m; _ = m.handle(.clickStrip, at: 5.4); same(m, was)
        // On a line: right after the pointer arrived, before the line stands and without a move of its own.
        m = lines(); _ = m.handle(.enterSheet, at: 5); _ = m.tap("a:2/t", at: 5.02); opens(&m, "a:2", 5.02)
        m = lines(); _ = m.handle(.enterSheet, at: 0.1); _ = m.handle(.move("a:2/t"), at: 0.1); _ = m.tap("a:2/t", at: 0.15); opens(&m, "a:2", 0.15)
        m = lines(); _ = m.tap("a:1/t", at: 0.05); opens(&m, "a:1", 0.05)
        // Between two lines, or where the line has not grown to yet.
        m = lines(); _ = m.tap(nil, at: 3); opens(&m, "a:1", 3)
        // Pointing had opened it just before, or between press and release.
        m = lines(); _ = m.handle(.enterSheet, at: 5); _ = m.handle(.move("a:2/t"), at: 5); _ = m.handle(.time, at: 5.2); rows(&m, 5.2); same(m.sheet, .whole)
        _ = m.tap("a:2/t", at: 5.25); opens(&m, "a:2", 5.25)
        m = lines(); _ = m.handle(.enterSheet, at: 5); _ = m.handle(.move("a:2/t"), at: 5); _ = m.handle(.press("a:2/t"), at: 5.19); _ = m.handle(.time, at: 5.2); rows(&m, 5.2)
        _ = m.handle(.click("a:2/t"), at: 5.25); opens(&m, "a:2", 5.25)
        // With nothing there the strip leads to the main page as before.
        m = Machine(); _ = m.handle(.clickStrip, at: 1); same(m.sheet, .hub)
    }),
    ("only a line that goes by itself takes the strip: above one that stays it leads to the main page, and the line itself opens only the reply", {
        @MainActor func lines(_ items: [String], clock: Bool = false, stays: Double = 10, keeps: Set<String> = []) -> Machine {
            var m = Machine(); (m.hasClock, m.stays) = (clock, stays)
            _ = m.handle(.arrived(items), at: 0); m.page(items.enumerated().map { spot($1 + "/t", Double($0) * 28, act: .whole) }, at: 0)
            _ = m.pass(isHere: true, keeps: keeps, at: 0); return m
        }
        // A chat that waits in Claude, a notice, a told line that never goes or holds words that are nowhere else.
        for (i, m) in [lines(["b:1"]), lines(["n:1"]), lines(["a:1"], stays: 0), lines(["a:1"], keeps: ["a:1"])].enumerated() {
            var c = m; _ = c.handle(.enter, at: 5); _ = c.handle(.clickStrip, at: 5.05); check(c.sheet == .hub && c.hasKeys, "click \(i)")
            var p = m; _ = p.handle(.enter, at: 5); _ = p.handle(.time, at: 5.3); same(p.sheet, .hub)
            // It is not lost by that: afterwards it stands there again.
            _ = p.handle(.leave, at: 6); _ = p.handle(.time, at: 8); check(p.sheet == .line && p.stack == m.stack, "after \(i)")
            var l = m; _ = l.handle(.enterSheet, at: 5); _ = l.tap(m.stack[0] + "/t", at: 5.05); check(l.sheet == .whole && l.reply == m.stack[0], "line \(i)")
            var r = m; _ = r.handle(.enter, at: 5); _ = r.handle(.enterSheet, at: 5.05); _ = r.handle(.time, at: 5.4); check(r.sheet == .whole, "on to the line \(i)")
        }
        var m = lines(["b:1"], clock: true); _ = m.handle(.enter, at: 5); _ = m.handle(.time, at: 5.3); same(m.sheet, .clock)
        // Both kinds: the reply of the one that goes, whichever came first.
        m = lines(["b:1", "a:1"]); _ = m.handle(.clickStrip, at: 5); check(m.sheet == .whole && m.reply == "a:1")
    }),
    ("a click that began on an answer opens nothing when the question went before the release", {
        let id = UUID()
        var m = Machine(); _ = m.handle(.arrived(["a:1"]), at: 0); _ = m.handle(.news(["c:1"]), at: 1)
        m.page([spot("c:1/1", 0, act: .answer(id, .deny("")))], at: 1)
        _ = m.handle(.move("c:1/1"), at: 3); _ = m.handle(.press("c:1/1"), at: 3)
        m.page([], asks: false, at: 3.1); _ = m.handle(.time, at: 3.2 + Design.Plates.stays)
        m.page([spot("a:1/t", 0, act: .whole)], at: 4.9)
        same(m.sheet, .line)
        same(m.handle(.click("a:1/t"), at: 5), []); check(m.sheet == .line && !m.hasKeys)
        // Pressed and let go on the line it counts.
        _ = m.tap("a:1/t", at: 6); same(m.sheet, .whole)
    }),
    ("one request gets one answer, also if its rows still stand there", {
        let id = UUID(), all = [spot("c:a/1", 0, act: .answer(id, .deny(""))), spot("c:a/2", 28, act: .answer(id, .answers(["x"])))]
        var m = opened(all)
        same(press(&m, at: 1), [.answer(id, .deny(""))])
        for t in [2.0, 4, 60] { m.page(all, at: t); same(press(&m, at: t + 1), []) }
        _ = m.handle(.key(.down), at: 70)
        same(m.bar, "c:a/2")
        same(press(&m, at: 71), [])
        // And another request gets its own.
        let next = UUID()
        m.page([spot("c:a/1", 0, act: .answer(next, .deny("")))], at: 80)
        same(press(&m, at: 81), [.answer(next, .deny(""))])
    }),
    ("writing in the app in front gives the keys back", {
        var m = opened()
        _ = m.handle(.typesElsewhere, at: 1)
        check(m.isOpen && !m.hasKeys)
        same(m.handle(.key(.press), at: 1.1), [])
        check(!m.wantsKeys, "whoever writes pauses, too: it does not take them again and again")
        same(m.handle(.keys, at: 1.2), []); check(!m.hasKeys)
        _ = m.handle(.move("c:b/1"), at: 2)      // the pointer asks for them again, and nothing happens at once
        check(m.wantsKeys && m.showsBar)
        same(m.tap("c:b/1", at: 2.1), [])
        _ = m.handle(.move("c:b/1"), at: 2.5)
        same(m.tap("c:b/1", at: 2.5), [.go("claude://a")])
    }),
    ("the strip says only what the system answered", {
        var m = opened()
        _ = m.handle(.went(true), at: 1)
        same(m.toast, "Opening in Claude")
        check(!m.isOpen)
        _ = m.handle(.time, at: 2.9)
        same(m.toast, nil)
        _ = m.handle(.went(false), at: 4)
        same(m.toast, "Claude did not open")
        // A file or a page of the web is not Claude's.
        for (to, worked, says) in [("file:///a.png", true, "Opening"), ("https://example.com", false, "It did not open"), ("claude://a", false, "Claude did not open")] {
            var m = opened([spot("c:b/1", 100, act: .open(to))])
            _ = m.handle(.keys, at: 1); _ = m.handle(.move("c:b/1"), at: 1.5); same(m.tap("c:b/1", at: 2), [.go(to)])
            _ = m.handle(.went(worked), at: 2.2); same(m.toast, says)
        }
    }),
    // Both ways in which a short tap allowed something, and every other end of a hold.
    ("a hold ripens only while the keyboard itself says that Return is down, alone, all of the half second", {
        // Its end never came, as with Command, and a second tap comes later.
        var m = itself()
        _ = m.handle(.key(.press), at: 1); _ = m.handle(.time, at: 1.6); _ = m.handle(.time, at: 3)
        check(!m.isArmed, "the time alone")
        same(m.handle(.key(.press), at: 3), []); same(m.handle(.release, at: 3.1), [])
        // Seen up, and nobody said so.
        m = itself()
        _ = m.handle(.key(.press), at: 1); _ = stay(&m, 1, 1.1); _ = stay(&m, 1.1, 2, .up)
        check(m.holdFrom == nil && !m.isArmed); same(m.handle(.release, at: 2), [])
        // Up and down again between two looks at it.
        m = itself()
        _ = m.handle(.key(.press), at: 1); _ = stay(&m, 1, 1.3); _ = m.handle(.look(.up), at: 1.32); _ = stay(&m, 1.32, 2)
        same(m.handle(.release, at: 2), [])
        // Another key or a modifier, at the beginning, in the middle, and when it was ripe already.
        for t in [1.01, 1.3, 1.8] {
            m = itself()
            _ = m.handle(.key(.press), at: 1); _ = stay(&m, 1, t); _ = m.handle(.look(.other), at: t + 0.01); _ = stay(&m, t + 0.01, 3)
            same(m.handle(.release, at: 3), [])
        }
        // The Mac slept or hung meanwhile.
        m = itself()
        _ = m.handle(.key(.press), at: 1); _ = stay(&m, 1, 1.2); _ = m.handle(.look(.alone), at: 9); same(m.handle(.release, at: 9.1), [])
        m = itself()
        _ = m.handle(.key(.press), at: 1); _ = stay(&m, 1, 1.7); same(m.handle(.release, at: 9), [])
        // Its end is seen a little before it is heard.
        m = itself()
        _ = m.handle(.key(.press), at: 1); _ = stay(&m, 1, 1.7); _ = m.handle(.look(.up), at: 1.71)
        same(m.handle(.release, at: 1.72), [.go("claude://a")]); same(m.handle(.release, at: 1.73), [])
    }),
    ("a hold is for exactly this answer at this place", {
        for new in [spot("c:a/1", 1, act: .fold("c:a"), hold: .open("claude://a")), spot("c:a/1", 0, act: .open("claude://b"))] {
            var m = itself()
            _ = m.handle(.key(.press), at: 1); _ = stay(&m, 1, 1.3)
            m.page([new] + rows[1...], at: 1.3)
            _ = stay(&m, 1.3, 2)
            same(m.handle(.release, at: 2), [])
        }
        // Lost, and taken again.
        var m = itself()
        _ = m.handle(.key(.press), at: 1); _ = stay(&m, 1, 1.7); _ = m.handle(.clickElsewhere, at: 1.7); _ = m.handle(.move("c:a/1"), at: 1.75); _ = m.handle(.keys, at: 1.8)
        same(m.handle(.release, at: 1.9), [])
    }),
    ("what came never takes the keyboard: only Return is caught, and any other key, a click elsewhere or a tap gives it back", {
        func line(_ e: Machine.Event? = nil) -> Machine {
            var m = Machine()
            _ = m.handle(.arrived(["a:1"]), at: 0); check(m.wantsReturn && !m.wantsKeys && !m.hasReturn); _ = m.handle(.keys, at: 2)
            if let e { _ = m.handle(e, at: 3) }
            return m
        }
        check(line().hasReturn && !line().hasKeys && !line().wantsKeys)
        for e in [Machine.Event.key(.down), .key(.up), .key(.left), .key(.escape), .typesElsewhere, .clickElsewhere] {
            let m = line(e)
            check(!m.hasKeys && !m.wantsKeys && !m.hasReturn && !m.wantsReturn && m.sheet == .line && m.stack == ["a:1"], "\(e)")
        }
        var m = line()
        same(press(&m, at: 3), [.handOn])
        check(!m.hasReturn && !m.wantsReturn && m.stack == ["a:1"])
        same(m.handle(.release, at: 3.5), [])
        // Another key while it is held: over, and the next Return is for the app in front. This one would come after that key.
        m = line(); _ = m.handle(.key(.press), at: 3); _ = m.handle(.look(.other), at: 3.2); check(!m.hasReturn && m.holdFrom == nil)
        same(m.handle(.release, at: 3.3), [])
        // Something changes in the middle of a tap: another line, a question. It was still for the app in front.
        m = line(); _ = m.handle(.key(.press), at: 3); _ = m.handle(.arrived(["a:2"]), at: 3.1); same(m.handle(.release, at: 3.2), [.handOn])
        m = line(); _ = m.handle(.key(.press), at: 3); _ = m.handle(.news(["c:a"]), at: 3.1); m.page(rows, at: 3.1); same(m.handle(.release, at: 3.2), [.handOn]); check(m.asked != nil)
        // Held for long, but not looked at: he wanted to take it away, so it goes nowhere. Nor where a click or a loss of the keyboard came between.
        m = line(); _ = m.handle(.key(.press), at: 3); same(m.handle(.release, at: 4), [])
        m = line(); _ = m.handle(.key(.press), at: 3); _ = m.handle(.clickElsewhere, at: 3.1); same(m.handle(.release, at: 3.2), [])
        // After a click the sheet has the keyboard because the user wants it, and nothing is handed on.
        m = line(); m.page([spot("a:1:t", 0, act: .whole)], at: 3); _ = m.handle(.move("a:1:t"), at: 3); _ = m.tap("a:1:t", at: 4); m.page([], at: 4)
        _ = m.handle(.key(.press), at: 5); check(!m.handle(.release, at: 5.1).contains(.handOn))
        // Not a second time, whatever comes, goes and stands there in between, until the user points at it.
        _ = m.handle(.arrived(["a:2"]), at: 4); check(!m.wantsReturn)
        _ = m.handle(.news(["c:a"]), at: 5); m.page(rows, at: 5); check(m.wantsKeys, "a question is another sheet")
        _ = m.handle(.keys, at: 8); m.page([], asks: false, at: 9); _ = m.handle(.time, at: 10)
        check(m.sheet == .line && !m.wantsReturn && !m.hasKeys)
        _ = m.handle(.quiet(true), at: 11); _ = m.handle(.quiet(false), at: 12); check(m.sheet == .line && !m.wantsReturn)
        _ = m.handle(.enterSheet, at: 13); check(m.wantsReturn)
        _ = m.handle(.keys, at: 15); same(press(&m, at: 16, for: 0.6), [.seen("a:1"), .seen("a:2")])
        // What comes after all was let go is new.
        _ = m.handle(.arrived(["a:3"]), at: 20); check(m.wantsReturn)
        // A question had the keyboard; the line that is there again does not keep it.
        _ = m.handle(.news(["c:a"]), at: 21); m.page(rows, at: 21); _ = m.handle(.keys, at: 24); check(m.hasKeys)
        m.page([], asks: false, at: 25); _ = m.handle(.time, at: 27); check(m.sheet == .line && !m.hasKeys && !m.hasReturn && m.wantsReturn)
        // Also a reply that lay open behind it.
        m = line(); _ = m.handle(.enterSheet, at: 3); _ = m.handle(.time, at: 4); same(m.sheet, .whole)
        _ = m.handle(.news(["c:a"]), at: 5); m.page(rows, at: 5); _ = m.handle(.keys, at: 8); check(m.hasKeys)
        m.page([], asks: false, at: 9); _ = m.handle(.time, at: 11); check(m.sheet == .whole && !m.hasKeys && !m.hasReturn)
        // A click takes it, for a reply.
        m = line(); m.page([spot("a:1:t", 0, act: .whole)], at: 3); _ = m.handle(.move("a:1:t"), at: 3); _ = m.tap("a:1:t", at: 4)
        check(m.hasKeys && !m.hasReturn && !m.wantsReturn)
    }),
    ("of a question arrows, Return, Escape and Space are the sheet's, and all keys in its field", {
        var m = itself()
        for k in [Key.up, .down, .left, .right, .press, .escape] { check(m.takes(k), "\(k)") }
        for k in [Key.raise, .lower] { check(!m.takes(k)) }
        check(!m.takes(nil, " ") && !m.takes(nil, "x") && !m.takes(nil, "") && !m.takes(nil), "nothing here can be ticked")
        for k in [Key.up, .down, .left, .right, .escape] { _ = m.handle(.key(k), at: 1); check(m.hasKeys) }
        _ = press(&m, at: 2); check(m.hasKeys)
        _ = m.handle(.type("x"), at: 3)
        check(!m.hasKeys && !m.wantsKeys && m.asked != nil && m.drafts.isEmpty)
        // The next request of the same chat is another question.
        let a = UUID(), b = UUID()
        m = itself([spot("c:a/1", 0, act: .answer(a, .allow))]); _ = m.handle(.type("x"), at: 3)
        m.page([spot("c:a/1", 0, act: .answer(b, .allow))], at: 4); check(m.wantsKeys)
    }),
    ("what had the keyboard when the screen went dark waits for it again, what the user had turned away from does not, and the page he had opened closes", {
        var m = itself(); check(m.hasKeys); _ = m.handle(.hides, at: 3); check(!m.hasKeys && m.wantsKeys && m.isOpen)
        m = itself(); _ = m.handle(.clickElsewhere, at: 3); _ = m.handle(.hides, at: 4); check(!m.hasKeys && !m.wantsKeys && m.isOpen)
        m = Machine(); _ = m.handle(.shortcut, at: 0); check(m.hasKeys); _ = m.handle(.hides, at: 1); check(!m.isOpen)
    }),
    ("something new does not ask for Return again after the user turned away", {
        var m = Machine()
        _ = m.handle(.arrived(["a:1"]), at: 0)
        _ = m.handle(.clickElsewhere, at: 1)
        check(m.wantsReturn, "a click in another app is no typing")
        _ = m.handle(.keys, at: 2); _ = m.handle(.clickElsewhere, at: 3)
        check(!m.hasReturn && !m.wantsReturn && m.sheet == .line)
        _ = m.handle(.arrived(["a:2"]), at: 4)
        check(!m.wantsReturn)
    }),
]
