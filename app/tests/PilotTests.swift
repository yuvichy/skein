import AppKit
@testable import HubCore

// The switch, "Start now" and the countdown, through keys, pointer, watcher and a program that stands in for autopilot
// (app/tests/stand-in/autopilot): it keeps the state as autopilot does and starts nothing.

private typealias S = Scenes

extension Shed {
    static let standIn = ((#filePath as NSString).deletingLastPathComponent as NSString).appendingPathComponent("stand-in/autopilot").replacingOccurrences(of: "../../", with: FileManager.default.currentDirectoryPath + "/../../")
    /// With autopilot, that has looked at the list once, as it does every five minutes also while it is off.
    static func pilot(_ list: String = Shed.list, countdown: Int = 3, _ more: [String: Any] = [:]) -> Shed {
        let s = Shed(list, autopilot: standIn)
        s.m.canShow = true
        s.put("config.json", ["countdown_seconds": countdown, "week_percent_per_item": 5])
        s.put("stand-in.json", more)
        Shed.run(standIn, ["watch"], home: s.home)
        check(s.live { s.m.shows?.ideas.items.contains { $0.state == .next } == true && s.m.limits.countdown == countdown }, "autopilot never looked")
        return s
    }
    static func run(_ program: String, _ a: [String], home: String) {
        let p = Process()
        (p.executableURL, p.arguments, p.environment) = (URL(fileURLWithPath: program), a, ["HOME": home])
        try! p.run()
        p.waitUntilExit()
    }
    func put(_ name: String, _ j: [String: Any]) { try! JSONSerialization.data(withJSONObject: j).write(to: URL(fileURLWithPath: home + "/.claude/autopilot/" + name)) }
    /// Everything that was asked of autopilot.
    var calls: [[String]] {
        ((try? String(contentsOfFile: home + "/.claude/autopilot/calls", encoding: .utf8)) ?? "").split(separator: "\n").map { try! JSONSerialization.jsonObject(with: Data($0.utf8)) as! [String] }
    }
    var strip: String { let s = m.scene!.strip; return [s.title, s.words, s.figure ?? "", s.figure == nil ? "" : s.after].filter { !$0.isEmpty }.joined(separator: " ") }
    var auto: (note: String?, says: String) {
        for case let .line(_, note, _, _, _, "auto", s?) in page.left.first(where: { $0.key == "auto" })?.parts ?? [] { return (note, s.says) }
        return (nil, "")
    }
    /// As the settings page does it, the only place in the app that can: while autopilot is off the hub does not speak of it.
    func on() { m.ask(.on, for: "auto", at: now) }
    /// While a countdown runs its own sheet comes first.
    func hub() { open(); if m.machine.sheet == .clock { m.send(.clickStrip, at: now); rest() } }
    /// So much more time for the app alone.
    func skip(_ s: Double) { pass(s) }
}

@MainActor let pilotTests: [Test] = [
    ("the switch: nothing turns it on but the user's own word in the settings, and its line turns it off", {
        let s = Shed.pilot(countdown: 9)
        // The app has started, the hub opens and closes, an idea is said, moved, read and taken: nothing of that turns it on.
        s.open()
        s.bar("new:f"); s.press(.press); s.say("a lamp")
        s.bar(s.item("A clock") + ":t"); s.press(.raise); s.press(.lower); s.press(.press); s.press(.press)
        check(s.live { s.opened.count == 1 && s.list.contains("#hold @/work/garden") }, "\(s.opened)")
        s.live(0.5) { false }
        same(s.calls, []); same(s.m.state?.autopilot.enabled, false)
        s.open()
        check(!text(s.page).contains { $0.contains("utopilot") } && !s.strip.contains("utopilot"), "\(text(s.page)) \(s.strip)")
        Shed.run(Shed.standIn, ["watch"], home: s.home)
        s.on(); s.rest(); s.bar("auto")
        same(s.auto.note, "turning on"); same(s.auto.says, "")
        // Again and again: it is asked once.
        s.on(); s.tap(); s.press(.press); s.press(.press)
        // The state can say so a moment before the command has returned: until then the row still says "turning on".
        check(s.live { s.m.state!.autopilot.enabled && s.auto.note != "turning on" })
        same(s.calls.filter { $0 == ["on"] }.count, 1)
        same(s.m.machine.bar, "auto"); same(s.auto.says, "Return turns it off")
        // The hub is open, so the clock stands from its first moment.
        check(s.live { s.m.state!.autopilot.countdown?.held == true }, "\(s.calls)")
        same(s.calls, [["on"], ["hold"]])
        // (The core cuts the part of a second.)
        check(s.note("A kite")!.wholeMatch(of: /next, starts 0:0[6-9] after you leave/) != nil && s.strip.wholeMatch(of: /A kite for little wind on hold 0:0[6-9] left/) != nil, s.strip)
        same(s.auto.note, "up to 5% of the week for each idea")
        s.rest(); s.press(.press)
        check(s.live { !s.m.state!.autopilot.enabled })
        same(s.calls.last, ["off"]); check(s.m.state!.autopilot.countdown == nil && s.m.machine.isOpen)
    }),
    ("the clock runs when the user leaves, counts autopilot's own time, and the strip says what starts", {
        let s = Shed.pilot()
        s.open(); s.on()
        check(s.live { s.m.state!.autopilot.countdown?.held == true })
        // While it is held no time passes.
        let stands = s.strip
        s.live(1.2) { false }
        same(s.strip, stands)
        s.press(.escape)
        check(!s.m.machine.isOpen && s.live { s.calls.last == ["go"] })
        check(s.live { s.m.state!.autopilot.countdown?.held == false })
        var seen: [String] = []
        var isTrue = true
        s.live(6) {
            if seen.last != s.strip { seen.append(s.strip) }
            if let c = s.m.state!.autopilot.countdown, let at = c.startsAt, s.m.scene!.strip.words == "starts in" {
                let left = at.timeIntervalSinceNow
                if abs(Double(s.m.scene!.strip.figure!.suffix(2))! - left) > 1.1 { isTrue = false }
            }
            return s.m.state!.autopilot.worksOn != nil && s.strip.contains("started")
        }
        check(isTrue && seen.contains { $0.hasPrefix("A kite for little wind starts in 0:02") } && seen.contains { $0.hasPrefix("A kite for little wind starts in 0:01") }, "\(seen)")
        check(seen.allSatisfy { !$0.contains("-") } && seen.last == "A kite for little wind started", "\(seen)")
        s.skip(7)
        same(s.strip, "Autopilot on")
        s.open()
        same(s.note("A kite"), "autopilot works on it"); same(s.auto.note, "it works on A kite for little wind")
        same(s.auto.says, "Return turns it off and stops what it does")
        // It is not started or taken away while it is worked on.
        s.bar(s.item("A kite") + ":t"); s.press(.press)
        same(s.rows("A kite").map(\.label), ["Say more about it"])
    }),
    ("autopilot is late: the clock stands at zero and never counts on", {
        for late in [0, 0.4, 3, 20] {
            var s = S.state(chats: [])
            s.autopilot.enabled = true
            s.autopilot.countdown = .init(ideaId: "kite", title: "A kite for little wind", startsAt: S.clock.now - late, held: false, seconds: 120, left: nil)
            let strip = Words.strip(s, clock: S.clock)
            same([strip.title, strip.words, strip.figure], ["A kite for little wind", "starting", "0:00"]); same(strip.ruler, 0)
        }
    }),
    ("the pointer on strip or sheet holds the clock, and its sheet asks: together, alone, or not now", {
        let s = Shed.pilot(countdown: 100)
        s.open(); s.on(); s.press(.escape)
        check(s.live { s.m.state!.autopilot.countdown?.held == false }, "\(s.calls)")
        s.m.send(.enter, at: s.now)
        check(s.live { s.calls.last == ["hold"] && s.m.state!.autopilot.countdown?.held == true })
        s.rest()
        same(s.m.machine.sheet, .clock)
        let words = text(s.page)
        check(words.contains("Work on it together, or let it start alone?") && words.contains("One sail, light and quiet.") && words.contains("The clock stands while this is open and goes on when you leave."), "\(words)")
        same(s.page.rows.map(\.label), ["Work on it with me", "Start now", "Not now"]); same(s.m.machine.bar, s.page.rows[0].stop.key)
        same(s.page.rows[1].note, "alone, up to 5% of the week")
        s.m.send(.leave, at: s.now); s.rest()
        check(!s.m.machine.isOpen && s.live { s.calls.last == ["go"] && s.m.state!.autopilot.countdown?.held == false })
        // In and out before the first answer is there: what counts is where the pointer is in the end.
        let n = s.calls.count
        for _ in 0 ..< 5 { s.m.send(.enter, at: s.now); s.m.send(.leave, at: s.now) }
        s.live(1) { false }
        same(s.m.state!.autopilot.countdown?.held, false); check(s.calls.count - n <= 4, "\(s.calls)")
        // Not now: for two hours, with one command, and the sheet goes.
        s.m.send(.shortcut, at: s.now); s.rest()
        same(s.m.machine.sheet, .clock)
        check(s.live { s.m.state!.autopilot.countdown?.held == true })
        s.press(.down, .down)
        check(s.page.rows[2].note?.hasPrefix("autopilot asks again at ") == true && s.m.machine.bar == s.page.rows[2].stop.key)
        s.press(.press)
        check(s.live { s.m.state!.autopilot.pausedUntil != nil }); s.skip(1)
        same(s.calls.filter { $0 == ["pause", "2h"] }.count, 1)
        check(!s.m.machine.isOpen)
        near(s.m.state!.autopilot.pausedUntil!.timeIntervalSinceNow, 7200, 20)
        s.open()
        same(s.m.machine.sheet, .hub)
        check(s.auto.note?.hasPrefix("it asks again at ") == true && s.note("A kite")?.hasPrefix("next, not before ") == true, "\(s.auto) \(s.note("A kite") ?? "")")
        // And on again before that.
        s.bar("auto:go"); s.press(.press)
        check(s.live { s.m.state!.autopilot.pausedUntil == nil && s.calls.contains(["resume"]) })
    }),
    ("the strip offers to hold for eight seconds, Down opens the same sheet, a click leads on to the hub", {
        let s = Shed.pilot(countdown: 60)
        Shed.run(Shed.standIn, ["on"], home: s.home)
        check(s.live { s.m.state!.autopilot.countdown != nil })
        check(s.strip.hasSuffix("hover to hold") && s.m.machine.waitsForDown, s.strip)
        s.press(.down)
        same(s.m.machine.sheet, .clock); check(s.m.machine.hasKeys)
        check(s.live { s.calls.last == ["hold"] })
        s.m.send(.clickStrip, at: s.now); s.rest()
        same(s.m.machine.sheet, .hub)
        s.live(0.4) { false }
        same(s.calls.last, ["hold"])
        s.press(.escape)
        check(s.live { s.m.state!.autopilot.countdown?.held == false })
        // Touched once, it offers nothing more, and Down belongs to the app in front.
        check(!s.strip.contains("hover") && !s.m.machine.waitsForDown, s.strip)
        // Nobody touched this one, but eight seconds are over.
        var st = S.state(chats: [])
        st.autopilot.enabled = true
        for (left, offers) in [(53, true), (52, false), (0, false)] {
            let m = Model(place: Place(Render.macBook), material: .blend, clock: { Clock(now: S.clock.now) })
            m.state = st
            m.state!.autopilot.countdown = .init(ideaId: "kite", title: "A kite", startsAt: S.clock.now + Double(left), held: false, seconds: 60, left: nil)
            m.refresh(at: 0)
            same(m.machine.waitsForDown, offers); same(m.scene?.strip.figure, left == 0 ? "0:00" : "0:\(left)")
            if left == 0 { same(m.scene?.strip.words, "starting") }
        }
    }),
    ("start now hands over the item letter by letter, and leaves the switch as it was", {
        let odd = "- it's \"quoted\"; $(touch /tmp/nh-never) `x` \\n %s \u{1F331} Zu\u{308}rich * . With a text. @/work/garden"
        let s = Shed.pilot("# My list\n\n- [ ] \(odd)\n- [ ] Another. Text. @/work/garden\n", countdown: 100)
        Shed.run(Shed.standIn, ["on"], home: s.home)
        check(s.live { s.m.state!.autopilot.countdown != nil })
        s.hub()
        let key = "i:" + s.m.shows!.ideas.items.first { $0.item.contains("quoted") }!.id
        s.bar(key + ":t"); s.press(.press); s.bar(key + ":r1")
        s.press(.press)
        check(s.live { s.m.state!.autopilot.worksOn != nil }, "\(s.calls)")
        same(s.calls.filter { !["hold", "go"].contains($0[0]) }, [["on"], ["run", odd]]); same(s.m.state!.autopilot.enabled, true)
        check(!FileManager.default.fileExists(atPath: "/tmp/nh-never"))
        check(s.strip.contains("started"), s.strip)
        // Its own chat is not on: what it has started can only be stopped.
        same(s.page.right.first { $0.key == key }.flatMap { if case let .name(_, n, _, _, _, _) = $0.parts[0] { n } else { nil } }, "autopilot works on it")
    }),
    ("what did not start says why, under the idea and in plain words", {
        let s = Shed.pilot(countdown: 100, ["refuses": "somebody (12345678) is there"])
        Shed.run(Shed.standIn, ["on"], home: s.home)
        check(s.live { s.m.state!.autopilot.countdown != nil })
        s.hub(); s.bar(s.item("A clock") + ":t"); s.press(.press); s.bar(s.item("A clock") + ":r1")
        s.tap()
        same(s.note("A clock"), "starting"); same(s.strip, "A clock without hands starting")
        check(s.live { text(s.page).contains("It did not start: a chat is open in its folder.") }, "\(text(s.page))")
        same(s.strip, "A clock without hands did not start"); same(s.note("A clock"), "ready")
        s.skip(7)
        check(!s.strip.contains("did not start"), s.strip)
        s.hub()
        check(text(s.page).contains("It did not start: a chat is open in its folder."))
        // Again, and now it works: the old reason is gone.
        s.put("stand-in.json", [:])
        s.bar(s.item("A clock") + ":t"); s.press(.press); s.bar(s.item("A clock") + ":r1"); s.press(.press)
        check(s.live { s.m.state!.autopilot.worksOn != nil && !text(s.page).contains { $0.hasPrefix("It did not start") } })
        // Words of its log that nobody knows here are shown as they are.
        same(Words.why("something else"), "something else")
        for (says, plain) in [("usage limit (seven_day); starts at Mon 14:05", "the usage is at its limit"), ("at work: autopilot-1 (working) since 14:05", "autopilot is at work on something else"),
                              ("it had its share of this week, your own use beside it included; `autopilot run` or the next week goes on", "it had its share of the week"), ("claude is not logged in (x); run `claude` and /login", "Claude is not logged in"),
                              ("not started, A kite: it is no longer open, or has no repository", "it is not open any more, or its folder is no project that Claude knows")] { same(Words.why(says), plain) }
    }),
    ("start now in the sheet of the countdown: it says starting and goes; if that fails it stays and says why", {
        let s = Shed.pilot(countdown: 100)
        Shed.run(Shed.standIn, ["on"], home: s.home)
        check(s.live { s.m.state!.autopilot.countdown != nil })
        // The list was changed a moment ago, and autopilot has not looked yet.
        s.put("stand-in.json", ["fails": ["run": "no such open item in /somewhere/queue.md"]])
        s.m.send(.shortcut, at: s.now); s.rest(); s.press(.down)
        s.tap()
        same(s.page.rows[1].note, "starting"); same(s.page.rows[1].stop.act, .nothing)
        check(s.live { text(s.page).contains("It did not start: the list has it in other words by now.") })
        s.skip(2)
        check(s.m.machine.sheet == .clock && s.page.rows[1].note?.hasPrefix("alone") == true)
        s.put("stand-in.json", [:])
        s.press(.press)
        check(s.live { s.m.state!.autopilot.worksOn != nil }); s.skip(1.5)
        check(!s.m.machine.isOpen && s.strip == "A kite for little wind started", s.strip)
        same(s.calls.last { $0[0] == "run" }, ["run", "A kite for little wind. One sail, light and quiet. @/work/garden"])
    }),
    ("work on it with me stops the countdown for it, and autopilot goes on to the next one", {
        let s = Shed.pilot(countdown: 100)
        Shed.run(Shed.standIn, ["on"], home: s.home)
        check(s.live { s.m.state!.autopilot.countdown != nil })
        s.m.send(.shortcut, at: s.now); s.rest(); s.press(.press)
        check(s.live { s.opened.count == 1 && s.list.contains("quiet. #hold @/work/garden") }, s.list)
        check(s.live { s.strip.hasPrefix("A clock without hands starts in") }, s.strip)
        check(!s.calls.contains { $0[0] == "run" } && !s.m.machine.isOpen)
        // A countdown that ends for another reason takes its open sheet along.
        s.m.send(.shortcut, at: s.now); s.rest()
        same(s.m.machine.sheet, .clock)
        Shed.run(Shed.standIn, ["off"], home: s.home)
        check(s.live { !s.m.machine.isOpen })
    }),
    ("a command that fails or takes long: its row says so, and what is shown is autopilot's own state", {
        let s = Shed.pilot(countdown: 3, ["fails": ["on": "OSError: [Errno 28] No space left on device"], "slow": ["on": 1]])
        s.open(); s.on()
        s.skip(5)
        same(s.auto.note, "turning on, it takes longer than usual")
        check(s.live { text(s.page).contains("It did not turn on: OSError: [Errno 28] No space left on device.") }, "\(text(s.page))")
        same(s.m.state!.autopilot.enabled, false)
        // Said once.
        s.open()
        check(!text(s.page).contains { $0.hasPrefix("It did not turn on") })
        same(s.calls, [["on"]])
        // Without the program.
        let none = Shed()
        none.open(); none.on()
        check(none.live { text(none.page).contains("It did not turn on: autopilot is not installed here.") })
        // A start that autopilot never says anything about is not waited for all day.
        var p = Pilot()
        check(p.ask(.run("x"), for: "i:kite", at: 0, S.clock.now) && !p.ask(.run("x"), for: "i:kite", at: 1, S.clock.now))
        p.told("i:kite", nil)
        p.look(S.state(), at: Pilot.given)
        check(p.asked.count == 1 && p.note == nil)
        p.look(S.state(), at: Pilot.given + 1)
        check(p.asked.isEmpty && p.note?.text.contains("has not said what became of it") == true)
    }),
    ("the clock is held again before autopilot lets go, not by a sheet or a pointer that nobody minds", {
        var h = ClockHand()
        same(h.order(runs: false, looks: true, isAway: false, at: 0), nil)
        same(h.order(runs: true, looks: true, isAway: false, at: 1), .hold)
        // One at a time.
        same(h.order(runs: true, looks: false, isAway: false, at: 2), nil)
        h.done()
        same(h.order(runs: true, looks: true, isAway: false, at: 300), nil)
        same(h.order(runs: true, looks: true, isAway: false, at: 301), .hold); h.done()
        // Nobody has touched the Mac for five minutes.
        same(h.order(runs: true, looks: true, isAway: true, at: 700), nil)
        same(h.order(runs: true, looks: true, isAway: false, at: 701), .hold); h.done()
        same(h.order(runs: true, looks: false, isAway: false, at: 702), .go); h.done()
        same(h.order(runs: true, looks: false, isAway: false, at: 703), nil)
        var a = ClockHand()
        same(a.order(runs: true, looks: true, isAway: true, at: 0), nil)
        // A sheet that opened by itself holds nothing until the user takes it.
        let m = Model(place: Place(Render.macBook), material: .blend, clock: { Clock(now: S.clock.now) })
        nonisolated(unsafe) var told: [Order] = []
        m.order = { o, _ in told.append(o) }
        m.state = S.state(chats: [S.working])
        m.state!.autopilot.enabled = true
        m.state!.autopilot.countdown = .init(ideaId: "kite", title: "A kite", startsAt: S.clock.now + 100, held: false, seconds: 120, left: nil)
        m.startsFresh(); m.refresh(at: 0)
        m.state!.chats.append(S.short); m.state!.inbox = S.inbox(m.state!.chats)
        m.refresh(at: 1)
        check(m.machine.sheet == .line && told == [], "\(told) \(String(describing: m.machine.sheet))")
        m.run(to: 2); m.send(.keys, at: 2)
        same(told, [])
        // While a line hangs there the strip belongs to it; the shortcut leads to the clock.
        m.send(.shortcut, at: 2)
        same(told, [.hold])
    }),
    ("autopilot's own chat: pause, resume and stop do what they say", {
        var s = S.state(chats: [S.working])
        s.autopilot.enabled = true
        (s.autopilot.chatId, s.autopilot.worksOn, s.autopilot.ideaId) = (S.working.id, "A kite for little wind", "kite")
        let item = "c:" + S.working.id, open = View(open: item)
        var p = words(s, open), r = rows(p).filter { $0.stop.item == item }
        check(text(p).contains("A kite for little wind"))
        same(r.map(\.label), ["Pause", "Stop", "Open in Claude"]); same(r.map(\.stop.act).prefix(2).map { $0 }, [.order(.pause), .order(.off)])
        same(r[0].note, "it finishes this, then starts nothing for 2 hours"); same(r[1].note, "and turn autopilot off, what it did stays")
        s.autopilot.pausedUntil = S.clock.now + 7200
        r = rows(words(s, open)).filter { $0.stop.item == item }
        same(r[0].label, "Resume"); same(r[0].stop.act, .order(.resume))
        // Started by hand while it is off.
        (s.autopilot.enabled, s.autopilot.pausedUntil) = (false, nil)
        p = words(s, open); r = rows(p).filter { $0.stop.item == item }
        same(r.map(\.label), ["Stop", "Open in Claude"]); same(r[0].stop.act, .order(.stop))
        check(text(p).contains("started by you, runs alone"))
        // It can always be opened, also without a link and with nothing more to read.
        s.chats[0].openURL = nil; s.chats[0].lastMessage = nil
        check(stops(words(s)).contains { $0.key == item + ":t" && $0.act == .fold(item) })
    }),
    ("an idea that waited for its day waits for it again when it comes back", {
        let day = "- [ ] Tulips. In the front bed. @/work/garden #from:2099-01-02"
        let s = Shed(Shed.list + day + "\n")
        s.open(); s.bar(s.item("Tulips") + ":t"); s.press(.press); s.bar(s.item("Tulips") + ":r0"); s.press(.press)
        check(s.live { s.list.contains("Tulips") && !s.list.contains(day) }, s.list)
        s.open(); s.bar(s.item("Tulips") + ":t"); s.press(.press)
        same(s.rows("Tulips").map(\.label), ["Give it back"])
        s.press(.press)
        check(s.live { s.list.contains(day + "\n") }, s.list)
    }),
]
