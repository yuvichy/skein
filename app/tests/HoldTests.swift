import AppKit
import HubCore

// A held Enter with nothing to answer or dismiss leads back to the Claude app, and how a held Enter looks on every sheet: the lower edge gives way
// and its lowest part is glass for as long as the hold lasts. Nothing comes to the screen.

private typealias S = Scenes

private func spot(_ key: String, _ y: Double, _ act: Act, hold: Act? = nil, side: Side = .right) -> Spot {
    Spot(stop: Stop(key: key, item: String(key.split(separator: "/")[0]), says: "", act: act, hold: hold), side: side, bar: CGRect(x: 0, y: y, width: 100, height: 20), item: y ... y + 20)
}
// As on the page: a short Return reads or does nothing, the way to the chat is the row's `hold`.
private let rows = [spot("c:a/t", 0, .read("a"), hold: .open("claude://a")), spot("c:b/t", 20, .nothing), spot("c:c/t", 40, .nothing, hold: .open("claude://c"))]

/// The main page with these rows, opened by the shortcut or by a pointer that rests on the strip. From 3 on everything counts.
private func page(byPointer: Bool = false) -> Machine {
    var m = Machine()
    if byPointer { _ = m.handle(.enter, at: 0); _ = m.handle(.time, at: 0.3) } else { _ = m.handle(.shortcut, at: 0) }
    m.isPage = true
    m.page(rows, at: 0.3)
    _ = m.handle(.time, at: 3)
    return m
}
/// Return goes down at `t` and is let go `s` later; whoever looks meanwhile sees it down, alone.
private func press(_ m: inout Machine, at t: Double, for s: Double) -> [Machine.Effect] {
    var out = m.handle(.key(.press), at: t), now = t
    while now < t + s { now = min(t + s, m.next.map { max($0, now + 0.001) } ?? t + s); out += m.handle(.look(.alone), at: now) }
    return out + m.handle(.release, at: t + s)
}

/// The main page of a sample day in the app's own model, opened with the shortcut and at rest.
@MainActor private func hub(isStill: Bool = false, isPlain: Bool = false) -> (Model, went: () -> [String]) {
    let m = Render.model("hub", material: .blend, isStill: isStill, isPlain: isPlain, isOld: false)!
    var went: [String] = []
    m.go = { went.append($0) }
    m.run(to: 3)
    return (m, { went })
}

@MainActor let holdTests: [Test] = [
    ("hold: with nothing to dismiss on the main page a held Return closes it and leads to Claude, a short one does not", {
        var m = page()
        check(m.sheet == .hub && m.hasKeys && m.bar == nil, "opened by the shortcut, Return is the page's at once")
        same(press(&m, at: 3, for: 0.2), [])
        check(m.isOpen && m.holdFrom == nil && !m.leads, "a short one does nothing, and is not handed on: the user opened this page")
        _ = m.handle(.key(.press), at: 4)
        check(m.holdFrom == 4 && m.leads && !m.isArmed)
        _ = m.handle(.look(.alone), at: 4.2); _ = m.handle(.look(.alone), at: 4.35); check(!m.isArmed)
        _ = m.handle(.look(.alone), at: 4.52); check(m.isArmed, "long enough")
        check(m.isOpen, "nothing happens before it is let go")
        same(m.handle(.release, at: 4.6), [.go(Machine.claude)])
        check(!m.isOpen && m.holdFrom == nil && !m.leads)
    }),
    ("hold: any other key, a modifier or a key that cannot be seen ends it, and letting go then does nothing", {
        for other in [Machine.Event.key(.down), .key(.escape), .type("a"), .typesElsewhere, .look(.other), .clickElsewhere] {
            var m = page()
            _ = m.handle(.key(.press), at: 3); _ = m.handle(.look(.alone), at: 3.2)
            check(m.leads)
            _ = m.handle(other, at: 3.3)
            check(m.holdFrom == nil && !m.leads && !m.isArmed, "\(other)")
            _ = m.handle(.look(.alone), at: 3.6)
            same(m.handle(.release, at: 3.9), [])
        }
        // Nobody could look at the key for too long: the Mac slept, or the app stood still.
        var m = page()
        _ = m.handle(.key(.press), at: 3); _ = m.handle(.look(.alone), at: 3.2); _ = m.handle(.look(.alone), at: 3.2 + Design.Time.blind + 0.1)
        same(m.handle(.release, at: 4), []); check(m.isOpen)
        // Its repeats begin no second hold.
        m = page()
        _ = m.handle(.key(.press), at: 3); _ = m.handle(.key(.down), at: 3.1); _ = m.handle(.still, at: 3.2); _ = m.handle(.key(.press), at: 3.3)
        check(m.holdFrom == nil)
    }),
    ("hold: on a page that the pointer opened Return is caught only with the keys, and a short one goes on to the app in front", {
        var m = page(byPointer: true)
        check(m.isOpen && !m.hasKeys && m.wantsKeys)
        // Somebody is typing: it is not the page's.
        same(m.handle(.key(.press), at: 3), []); check(m.holdFrom == nil); _ = m.handle(.release, at: 3.1)
        _ = m.handle(.keys, at: 5); check(m.hasKeys)
        _ = m.handle(.time, at: 6)
        same(press(&m, at: 6, for: 0.12), [.handOn])
        check(m.isOpen && !m.hasKeys && !m.wantsKeys, "the page stays, the keyboard is back, and it is not taken again by itself")
        // The pointer asks for it again, and held it leads.
        _ = m.handle(.move(nil), at: 7); check(m.wantsKeys); _ = m.handle(.keys, at: 9); _ = m.handle(.time, at: 10)
        same(press(&m, at: 10, for: 0.6), [.go(Machine.claude)]); check(!m.isOpen)
        // Whoever then takes it with the shortcut has turned to it: a short Return is not for the app in front.
        m = page(byPointer: true)
        _ = m.handle(.shortcut, at: 4); check(m.hasKeys); _ = m.handle(.time, at: 5)
        same(press(&m, at: 5, for: 0.12), []); check(m.isOpen && m.hasKeys)
    }),
    ("hold: with a row picked it is that chat, one without a way there leads to Claude as it is, and a short Return does what it did", {
        var m = page()
        _ = m.handle(.key(.down), at: 3); same(m.bar, "c:a/t")
        same(press(&m, at: 4, for: 0.1), [.read("a")]); check(m.isOpen, "a short one does what it did")
        m = page(); _ = m.handle(.key(.down), at: 3)
        same(press(&m, at: 4, for: 0.6), [.go("claude://a")]); check(!m.isOpen, "held, the page closes at once")
        m = page(); _ = m.handle(.key(.down), at: 3); _ = m.handle(.key(.down), at: 3.5); same(m.bar, "c:b/t")
        same(press(&m, at: 4, for: 0.1), []); check(m.isOpen)
        same(press(&m, at: 5, for: 0.6), [.go(Machine.claude)]); check(!m.isOpen)
        m = page(); for t in [3.0, 3.3, 3.6] { _ = m.handle(.key(.down), at: t) }; same(m.bar, "c:c/t")
        same(press(&m, at: 5, for: 0.6), [.go("claude://c")]); check(!m.isOpen)
    }),
    ("hold: with only the pointer on a row a short Return still goes on to the app in front, held it is that very chat, and the arrows or a click make the row Return's", {
        func pointed(_ key: String) -> Machine {
            var m = page(byPointer: true)
            _ = m.handle(.keys, at: 5); _ = m.handle(.move(key), at: 5.5); _ = m.handle(.time, at: 6)
            same(m.bar, key); check(m.hasKeys)
            return m
        }
        var m = pointed("c:a/t")
        same(press(&m, at: 6, for: 0.12), [.handOn]); check(m.isOpen && !m.hasKeys, "it was typed for the app in front, not for the row the pointer happens to lie on")
        m = pointed("c:c/t")
        _ = m.handle(.key(.press), at: 6); same(m.leadsTo, "c:c"); _ = m.handle(.look(.alone), at: 6.2); _ = m.handle(.look(.alone), at: 6.4); _ = m.handle(.look(.alone), at: 6.55)
        check(m.isArmed); same(m.handle(.release, at: 6.6), [.go("claude://c")]); check(!m.isOpen)
        m = pointed("c:a/t"); same(press(&m, at: 6, for: 0.6), [.go("claude://a")]); check(!m.isOpen)
        // A row without a way to its chat names none, and leads to Claude as it is.
        m = pointed("c:b/t"); _ = m.handle(.key(.press), at: 6); same(m.leadsTo, nil); _ = m.handle(.release, at: 6.1)
        m = pointed("c:b/t"); same(press(&m, at: 6, for: 0.6), [.go(Machine.claude)]); check(!m.isOpen)
        // Picked with the arrows, or after a click on the page, the row is meant.
        m = page(byPointer: true); _ = m.handle(.keys, at: 5); _ = m.handle(.key(.down), at: 5.5); same(m.bar, "c:a/t")
        same(press(&m, at: 6, for: 0.12), [.read("a")]); check(m.isOpen)
        // On a page of the shortcut the pointer picks as the arrows do, and held the foot can name the chat.
        m = page(); _ = m.handle(.move("c:c/t"), at: 3.5); _ = m.handle(.key(.press), at: 4); same(m.leadsTo, "c:c"); _ = m.handle(.key(.escape), at: 4.1); same(m.leadsTo, nil)
    }),
    ("hold: a long Return whose end nobody could watch is never handed on as a short one", {
        var m = page(byPointer: true)
        _ = m.handle(.keys, at: 5); _ = m.handle(.time, at: 6)
        // Armed, and then the app stands still for longer than it may be blind.
        _ = m.handle(.key(.press), at: 6); for t in [6.2, 6.4, 6.55] { _ = m.handle(.look(.alone), at: t) }
        check(m.isArmed)
        same(m.handle(.release, at: 6.55 + Design.Time.blind + 0.1), []); check(m.isOpen, "it neither leads nor is typed into the app in front")
        // Never seen at all, and long.
        m = page(byPointer: true); _ = m.handle(.keys, at: 5); _ = m.handle(.time, at: 6)
        _ = m.handle(.key(.press), at: 6); same(m.handle(.release, at: 6.7), [])
        // Opened with the shortcut and closed, then opened by the pointer alone: nothing of the first time is left.
        m = page(); same(press(&m, at: 4, for: 0.6), [.go(Machine.claude)]); check(!m.isOpen)
        _ = m.handle(.enter, at: 8); _ = m.handle(.time, at: 8.3); m.isPage = true; m.page(rows, at: 8.3); _ = m.handle(.time, at: 10); check(m.isOpen && !m.hasKeys)
        _ = m.handle(.keys, at: 11); _ = m.handle(.time, at: 12)
        same(press(&m, at: 12, for: 0.12), [.handOn])
        // A short one is handed on as before.
        m = page(byPointer: true); _ = m.handle(.keys, at: 5); _ = m.handle(.time, at: 6)
        _ = m.handle(.key(.press), at: 6); same(m.handle(.release, at: 6.3), [.handOn])
    }),
    ("hold: a question that comes while macOS still opens Claude is not answered by that", {
        var m = page()
        same(press(&m, at: 4, for: 0.6), [.go(Machine.claude)]); check(!m.isOpen)
        _ = m.handle(.news(["c:q"]), at: 4.65); same(m.asked, "c:q")
        _ = m.handle(.went(true), at: 4.7)
        same(m.asked, "c:q"); check(m.isOpen, "it stood not there when the address went out")
        // The same from a row.
        m = page(); _ = m.handle(.key(.down), at: 3)
        same(press(&m, at: 4, for: 0.6), [.go("claude://a")])
        _ = m.handle(.news(["c:q"]), at: 4.65); _ = m.handle(.went(true), at: 4.7); same(m.asked, "c:q")
    }),
    ("hold: held on a row the foot names that chat, and a long name is cut at a word", {
        let (m, went) = hub(), stage = m.stage
        // The sample day has no addresses: every chat gets its own.
        if var s = m.state {
            for i in s.chats.indices { s.chats[i].openURL = "claude://chat/" + s.chats[i].id }
            for i in (s.earlier ?? []).indices { s.earlier![i].openURL = "claude://chat/" + s.earlier![i].id }
            m.state = s
        }
        m.run(to: 3.1)
        // Down the rows to the first that has a way to its chat. Any other key calls a hold off.
        var t = 3.2
        for _ in 0 ..< 14 {
            m.send(.key(.down), at: t); m.run(to: t + 0.3); m.send(.key(.press), at: t + 0.3)
            if m.machine.leadsTo != nil { break }
            m.send(.key(.escape), at: t + 0.35); m.send(.release, at: t + 0.4); m.run(to: t + 0.6); t += 0.6
        }
        let from = t + 0.3
        m.run(to: from + 0.2)
        guard let item = m.machine.leadsTo, let name = m.state.flatMap({ s in s.chats.first { "c:" + $0.id == item }.map(Words.name) ?? s.earlier?.first { "c:" + $0.id == item }?.name }) else { check(false, "no row leads to a chat: \(m.machine.bar as Any)"); return }
        same(stage.panel.says, "Open " + name); check(stage.panel.isLit)
        m.run(to: from + 0.7); same(stage.panel.says, "Release to open " + name)
        m.send(.release, at: from + 0.7); m.run(to: from + 1)
        same(went(), ["claude://chat/" + item.dropFirst(2)]); check(!m.machine.isOpen)
        // Long: whole words and a sign that it goes on, within the room of the foot.
        let (n, _) = hub()
        n.stage.panel.lead(isHeld: true, isArmed: true, to: "A catalogue of every seed that the garden has seen since the spring before last")
        let says = n.stage.panel.says ?? ""
        check(says.hasPrefix("Release to open A catalogue") && says.hasSuffix("…") && says.count < 60, says)
        n.stage.panel.lead(isHeld: false, isArmed: false); same(n.stage.panel.says, "Open Claude")
    }),
    ("hold: on a reply that was opened from the page a held Return leads to exactly its chat, the foot answers the key, and nothing is dismissed", {
        let (m, went) = hub()
        m.stage.onGlaze = { _ in }
        if var s = m.state {
            for i in s.chats.indices { s.chats[i].openURL = "claude://chat/" + s.chats[i].id }
            for i in (s.earlier ?? []).indices { s.earlier![i].openURL = "claude://chat/" + s.earlier![i].id }
            m.state = s
        }
        m.run(to: 3.1)
        // Down to the first row that opens what its chat said, and a short Return on it.
        var t = 3.2
        for _ in 0 ..< 14 where !m.machine.isReading {
            m.send(.key(.down), at: t); m.run(to: t + 0.3); m.send(.key(.press), at: t + 0.3); m.run(to: t + 0.4); m.send(.release, at: t + 0.4); m.run(to: t + 1.4); t += 1.5
            if !m.machine.isOpen { check(false, "the page closed"); return }
        }
        guard m.machine.isReading, let chat = m.machine.reply.map({ String($0.dropFirst(2)) }) else { check(false, "no row opens a reply: \(m.machine.bar as Any) \(String(describing: m.machine.sheet))"); return }
        m.send(.keys, at: t); m.run(to: t + 0.5)
        m.send(.key(.press), at: t + 0.5); check(m.machine.holdFrom != nil, "Return is held on it"); m.run(to: t + 1.2)
        check(m.machine.isArmed && m.stage.glaze != nil, "armed, with the glass at its edge")
        m.send(.release, at: t + 1.2); m.run(to: t + 1.4)
        same(went(), ["claude://chat/" + chat]); check(m.machine.isReading && !m.machine.stack.isEmpty, "it stays until Claude is there")
    }),
    ("hold: a reply without a way to its chat goes like one with it when a held Return leads to Claude, also with Claude in front already", {
        HubPanel.staysHidden = true
        NSApplication.shared.setActivationPolicy(.prohibited)
        guard NSScreen.main != nil else { print("skipped, no screen: \(current)"); return }
        for isAhead in [false, true] {
            let y = Yard(listens: false), app = App(home: y.home, isReal: false)
            app.facts = { [Render.macBook] }
            app.isLocked = { false }
            app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
            turn(5) { app.model != nil }
            guard let m = app.model else { check(false, "no state"); return }
            var down: Machine.Held = .up, opened: [String] = []
            app.held = { down }
            app.open = { url, done in opened.append(url.absoluteString); done(true) }
            app.claudeIsAhead = { isAhead }
            turn(1)
            // No chat of that day has an address.
            var day = S.history(9)
            for i in day.chats.indices { day.chats[i].openURL = nil }
            for i in (day.earlier ?? []).indices { day.earlier![i].openURL = nil }
            for i in day.inbox.replies.indices { day.inbox.replies[i].openURL = nil }
            var all = Watch.News(state: day, yesterday: [], settings: Settings(home: y.home)); all.isFull = true
            m.send(.shortcut, at: CACurrentMediaTime()); turn(5) { m.machine.isPage && app.windows.sheet.isUp }; turn(1); app.arrived(.news(all)); turn(1)
            let sheet = app.windows.sheet, f = sheet.frame
            guard let at = stride(from: f.minX + 40, to: f.midX, by: 4).lazy.flatMap({ x in stride(from: f.maxY - 60, to: f.minY, by: -6).lazy.map { CGPoint(x: x, y: $0) } }).first(where: { m.row(at: m.place.inWindow($0))?.hasPrefix("s:") == true }) else { check(false, "no row"); return }
            app.pointer = { at }
            app.touch(.move(at), isStrip: false); turn(0.6); app.touch(.move(at), isStrip: false); app.touch(.press(at), isStrip: false); app.touch(.click(at), isStrip: false)
            check(m.machine.isReading, "no click"); turn(1)
            // Held until it counts; a computer that stood still is tried again.
            for _ in 0 ..< 10 where !m.machine.isArmed {
                down = .alone; strike(sheet, 36, "\r", isDown: true)
                if turn(5, until: { m.machine.isArmed || m.machine.holdFrom == nil }), m.machine.isArmed { break }
                down = .up; strike(sheet, 36, "\r", isDown: false); turn(0.1)
            }
            check(m.machine.isArmed, "held")
            down = .up; strike(sheet, 36, "\r", isDown: false); turn(2) { !m.machine.isReading }
            check(!m.machine.isReading && m.machine.stack.isEmpty, "with Claude \(isAhead ? "in front" : "behind") the reply stays")
            same(opened, [Machine.claude])
            app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        }
    }),
    ("hold: never while a line, a reply, a question or a permission is there: Enter does there what it did", {
        // A line: all of it is dismissed, and nothing leads anywhere.
        var m = Render.model("arrive-three", material: .blend)!, went: [String] = []
        m.go = { went.append($0) }
        m.run(to: 3); m.send(.keys, at: 3); m.run(to: 4)
        m.send(.key(.press), at: 4); check(!m.machine.leads && m.machine.holdFrom != nil); m.run(to: 4.7); check(m.machine.isArmed)
        m.send(.release, at: 4.7); m.run(to: 6)
        same(went, []); same(m.machine.stack, []); check(!m.machine.isOpen)
        // A reply that the pointer opened.
        m = Render.model("arrive-open", material: .blend)!; m.go = { went.append($0) }
        m.run(to: 3); m.send(.keys, at: 3); m.run(to: 4); check(m.machine.sheet == .whole)
        m.send(.key(.press), at: 4); check(!m.machine.leads); m.run(to: 4.7); m.send(.release, at: 4.7); m.run(to: 6)
        same(went, []); same(m.machine.stack, [])
        // A question and a permission over the page: the answer is sent.
        for scene in ["ask-four-over", "ask-perm-over"] {
            m = Render.model(scene, material: .blend)!; m.go = { went.append($0) }
            var answers = 0
            m.answer = { _, _ in answers += 1 }
            m.run(to: 5); check(m.machine.asked != nil && m.machine.hasKeys, scene)
            m.send(.key(.press), at: 5); check(!m.machine.leads && m.machine.holdFrom != nil, scene); m.run(to: 5.7); m.send(.release, at: 5.7); m.run(to: 6)
            same(answers, 1); same(went, [])
        }
    }),
    ("hold: the page's edge gives way and its lowest part is glass that grows with the hold, stands, and is gone at once when let go early", {
        let (m, went) = hub(), stage = m.stage, low = Design.Panel.height
        var all: [Glaze?] = []
        stage.onGlaze = { all.append($0) }
        m.run(to: 3.5)
        check(stage.glaze == nil && all.isEmpty && stage.panel.gives == 0, "nothing of it outside of a hold")
        // The clock of this test stands, so what was due since the opening is drawn only now. From here on nothing is due for ten seconds, and neither
        // Enter going down, nor being held long enough, nor another key draws the page anew.
        stage.show(m.scene!, at: 3.6); check(stage.panel.next ?? .infinity > 10, "\(stage.panel.next as Any)")
        let draws = stage.panel.draws
        same(stage.panel.says, "Open Claude"); check(!stage.panel.isLit)
        m.send(.key(.press), at: 4); check(stage.panel.isLit, "it lights up at once"); m.run(to: 4.25)
        guard let half = stage.glaze else { check(false, "no glass half way"); return }
        check(stage.held > 0.4 && stage.held < 0.6 && stage.panel.thaws > 0.2 && stage.panel.thaws < 0.8 && stage.panel.gives > 1, "\(stage.held) \(stage.panel.thaws) \(stage.panel.gives)")
        // The lowest part and no more: down to the edge, as wide as the black, and pitch black above.
        // The black has grown downwards with the bend, and of all of it the share is glass.
        let grown = Design.Hold.grow * min(1, stage.panel.gives / Design.Hold.dent), whole = low + grown
        check(grown > 3, "\(grown)"); near(half.frame.maxY, whole, 0.01); near(half.reach, Design.Hold.share * whole, 0.01); near(half.frame.height, half.reach * Design.Hold.run, 0.01); near(half.frame.width, Design.Panel.width, 0.01)
        near(half.foot, Design.Arrive.low + grown, 0.01)
        near(Double(half.frame.midX), Double(m.place.sheet.lowerBound + m.place.sheet.upperBound) / 2, 0.5)
        same(stage.panel.says, "Open Claude")
        m.run(to: 4.7)
        check(m.machine.isArmed); same(stage.panel.says, "Release"); near(stage.panel.thaws, 1, 0.001); near(stage.panel.gives, Design.Hold.dent + Design.Hold.dentArmed, 0.3)
        m.run(to: 6); near(stage.panel.thaws, 1, 0.001); check(stage.glaze != nil, "it stands as long as it is held")
        // Its middle is higher than its ends by what it gives way, and the outline is closed.
        let box = stage.glaze!.cut.boundingBoxOfPath, deep = low + Design.Hold.grow; near(box.maxY, deep, 0.01)
        check(!stage.glaze!.cut.contains(CGPoint(x: half.frame.midX, y: deep - 1), using: .evenOdd) && stage.glaze!.cut.contains(CGPoint(x: half.frame.minX + 40, y: deep - 1), using: .evenOdd), "the bend")
        // Another key: black again within a fifth of a second, and the word is as it was.
        m.send(.key(.escape), at: 6); same(stage.panel.says, "Open Claude"); check(!stage.panel.isLit)
        m.run(to: 6.2)
        check(stage.glaze == nil && all.last! == nil && stage.held == 0, "\(stage.held)")
        m.run(to: 7); same(stage.panel.gives, 0); check(m.machine.isOpen); same(went(), [])
        same(stage.panel.draws, draws)
    }),
    ("hold: released when it is long enough, the glass goes with the page as it closes, and nothing of it is left", {
        let (m, went) = hub(), stage = m.stage
        var all: [Glaze?] = []
        stage.onGlaze = { all.append($0) }
        m.send(.key(.press), at: 4); m.run(to: 4.7); m.send(.release, at: 4.7)
        same(went(), [Machine.claude]); check(!m.machine.isOpen)
        m.run(to: 4.75)
        check(stage.glaze != nil && stage.panel.thaws > 0.5, "it is still glass while the page goes: \(stage.panel.thaws)")
        let first = stage.glaze?.frame.maxY ?? 0
        m.run(to: 4.85); check((stage.glaze?.frame.maxY ?? 0) < first, "and it goes up with the edge")
        m.run(to: 7)
        check(stage.glaze == nil && all.last! == nil && !stage.hasSheet && stage.held == 0)
    }),
    ("hold: with less motion the edge stays where it is and the glass comes in place; with more contrast or less transparency the black stays black", {
        var (m, _) = hub(isStill: true)
        m.stage.onGlaze = { _ in }
        m.send(.key(.press), at: 4); m.run(to: 4.7)
        check(m.stage.glaze != nil && m.stage.panel.thaws > 0.99); same(m.stage.panel.gives, 0); same(m.stage.panel.says, "Release")
        (m, _) = hub(isPlain: true)
        m.stage.onGlaze = { _ in }
        m.send(.key(.press), at: 4); m.run(to: 4.7)
        check(m.stage.glaze == nil); same(m.stage.panel.thaws, 0); check(m.stage.panel.gives > 2); same(m.stage.panel.says, "Release")
        // A Mac without that glass: nobody asks for it, and the black stays black.
        (m, _) = hub()
        m.send(.key(.press), at: 4); m.run(to: 4.7)
        check(m.stage.glaze == nil); same(m.stage.panel.thaws, 0)
    }),
    ("hold: what came turns into glass at its edge in the same way, a single line less high, and it is taken along when it goes", {
        for (scene, high) in [("arrive-line", false), ("arrive-open", true)] {
            let m = Render.model(scene, material: .blend)!, a = m.stage.arrival
            m.stage.onGlaze = { _ in }
            m.run(to: 3); m.send(.keys, at: 3); m.run(to: 4)
            check(m.stage.glaze == nil, scene)
            m.send(.key(.press), at: 4); m.run(to: 4.7)
            guard let g = m.stage.glaze else { check(false, "no glass on \(scene)"); continue }
            // The black is 12 points longer under words that stay where they were.
            near(g.frame.maxY, a.moving.height + Design.Hold.grow, 0.01); near(g.frame.minX, Double(m.place.black.lowerBound), 0.01); near(g.frame.maxX, Double(m.place.black.upperBound), 0.01)
            if high { near(g.reach, Design.Hold.share * (a.moving.height + Design.Hold.grow), 0.01) } else { check(g.reach < Design.Hold.reach && g.reach > 8, "\(g.reach)") }
            // The same over the whole width: where the lowest words end most of the black is left, more above, and under them it opens to clear.
            let words = high ? g.foot : Design.Hold.overLine + Design.Hold.grow
            func ground(_ over: Double) -> Double { Glaze.ground(over, reach: g.reach, strength: 1, foot: g.foot) }
            check(ground(words) <= Design.Hold.ground, "\(scene): \(ground(words))")
            if high { near(Glaze.black(g.foot, reach: g.reach, strength: 1, foot: g.foot), Design.Hold.level, 0.001); check(ground(g.foot / 3) > 0.6, "\(ground(g.foot / 3))") }
            near(ground(0), 1 - Design.Hold.dark, 0.001); same(ground(g.reach * Design.Hold.run), 0)
            var last = 2.0
            for i in 0 ... 40 { let x = ground(g.reach * Design.Hold.run * Double(i) / 40); check(x <= last, "\(scene): brighter again at \(i)"); last = x }
            m.send(.release, at: 4.7); m.run(to: 4.75)
            check(m.stage.glaze != nil, "\(scene): it goes on into the closing")
            m.run(to: 7)
            check(m.stage.glaze == nil && !m.stage.hasSheet, scene)
        }
        // Let go early.
        let m = Render.model("arrive-line", material: .blend)!
        m.stage.onGlaze = { _ in }
        m.run(to: 3); m.send(.keys, at: 3); m.run(to: 4); m.send(.key(.press), at: 4); m.run(to: 4.3); check(m.stage.glaze != nil)
        m.send(.release, at: 4.3); m.run(to: 4.5)
        check(m.stage.glaze == nil && m.machine.stack.count == 1)
    }),
    ("hold: all else steps back to half while Enter is held, on lines and on a reply, and only the words of the foot stay whole", {
        for scene in ["arrive-open", "arrive-line", "arrive-three"] {
            let m = Render.model(scene, material: .blend)!, a = m.stage.arrival
            m.stage.onGlaze = { _ in }
            m.run(to: 3); m.send(.keys, at: 3); m.run(to: 4)
            let keys = a.moving.lines.map(\.key)
            guard !keys.isEmpty else { check(false, "nothing came in \(scene)"); continue }
            @MainActor func rest() -> [Double] { keys.compactMap { a.layer($0).map { Double($0.opacity) } } }
            same(rest(), keys.map { _ in 1 })
            m.send(.key(.press), at: 4); m.run(to: 4.2)
            check(rest().allSatisfy { $0 < 1 && $0 > 0.5 }, "\(scene): on the way \(rest())")
            m.run(to: 4.7); check(m.machine.isArmed)
            for r in rest() { near(r, 0.5, 0.001) }
            for k in keys { if let t = a.time(k), t.seen > 0 { near(t.seen, 0.5, 0.001) } }
            // "Release to dismiss" is whole.
            if scene == "arrive-open" { near(a.foot.first?.seen ?? 0, 1, 0.001) }
            // Let go in time, all of it is back. Any other key calls the hold off.
            m.send(.key(.down), at: 4.7); m.run(to: 5.5)
            for r in rest() { near(r, 1, 0.001) }
        }
    }),
    ("hold: under a question the same edge is glass while its answer is held", {
        let m = Render.model("ask-four-over", material: .blend)!
        m.stage.onGlaze = { _ in }
        m.run(to: 5); check(m.stage.glaze == nil)
        m.send(.key(.press), at: 5); m.run(to: 5.7)
        check(m.stage.glaze != nil && m.stage.panel.thaws > 0.99 && m.stage.panel.gives > 2)
        m.send(.key(.down), at: 5.7); m.run(to: 6)
        check(m.stage.glaze == nil && m.machine.asked != nil)
    }),
    ("hold: the glass is a view made for the hold, lies under the black's edge, and no view is left after it", {
        guard GlassPane.system != nil else { print("skipped, no glass on this system: \(current)"); return }
        HubPanel.staysHidden = true
        let (m, _) = hub(), w = StagePanel(m.stage, glass: GlassPane(.start, isOpaque: false))
        w.lie(on: CGRect(x: 0, y: 500, width: m.place.width, height: 482))
        let views = w.contentView!.subviews.count
        // What making it costs the main thread, for the budget of a picture (8 ms). Said, not judged: this Mac is busy while tests run.
        let from = CACurrentMediaTime(), spare = GlazePane()
        print(String(format: "a pane of glass for a hold is made in %.1f ms", (CACurrentMediaTime() - from) * 1000)); _ = spare
        m.run(to: 3.5); check(w.glazed == nil)
        m.send(.key(.press), at: 4); m.run(to: 4.7)
        guard let pane = w.glazed, let g = m.stage.glaze else { check(false, "no glass"); return }
        same(w.contentView!.subviews.count, views + 1)
        check(pane.view.superview === w.contentView && w.contentView!.subviews.firstIndex(of: pane.view)! < w.contentView!.subviews.count - 1, "under the black")
        let f = pane.view.frame, high = w.contentView!.bounds.height
        // AppKit lays a view on whole pixels.
        near(f.minX, g.frame.minX, 0.26); near(f.width, g.frame.width, 0.26); near(f.height, g.frame.height, 0.26); near(high - f.maxY, g.frame.minY, 0.26)
        check((pane.glass.value(forKey: "cornerRadius") as? Double) == g.corner && pane.view.layer?.mask != nil)
        m.run(to: 5); m.send(.key(.escape), at: 5); m.run(to: 5.3)
        check(w.glazed == nil, "\(m.stage.glaze == nil) \(m.stage.held) \(m.stage.panel.thaws) \(m.machine.holdFrom as Any) \(m.machine.isOpen)"); same(w.contentView!.subviews.count, views)
        // With "Reduce transparency" no such view is ever made.
        w.see(isOpaque: true); m.stage.isPlain = true
        m.send(.key(.press), at: 6); m.run(to: 6.7)
        check(w.glazed == nil); same(w.contentView!.subviews.count, views)
    }),
    ("hold: in the app, held on the main page it opens Claude once and shuts the page, with Claude in front it only shuts, and no edge answers meanwhile", {
        HubPanel.staysHidden = true
        NSApplication.shared.setActivationPolicy(.prohibited)
        guard Place.choose(NSScreen.screens.map { ScreenFacts($0) }) != nil else { print("skipped, no screen: \(current)"); return }
        let y = Yard(listens: false), app = App(home: y.home, isReal: false)
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        turn(5) { app.model != nil }
        guard let m = app.model else { check(false, "no state"); return }
        m.canShow = true
        var down: Machine.Held = .up, passed: [Int64] = [], opened: [String] = [], ahead = false, signs = Keyboard.Signs(sinceKey: 0)
        (app.held, app.mayPass, app.front, app.signs) = ({ down }, { true }, { 7 }, { signs })
        app.pass = { e, _ in passed.append(e.getIntegerValueField(.keyboardEventKeycode)) }
        app.open = { url, done in opened.append(url.absoluteString); done(true) }
        app.claudeIsAhead = { ahead }
        let sheet = app.windows.sheet
        /// Held until it counts; a computer that stood still is tried again.
        @MainActor func held() -> Bool {
            for _ in 0 ..< 10 {
                down = .alone; strike(sheet, 36, "\r", isDown: true)
                if m.machine.holdFrom == nil { return false }
                if turn(5, until: { m.machine.isArmed || m.machine.holdFrom == nil }), m.machine.isArmed { return true }
                down = .up; strike(sheet, 36, "\r", isDown: false); turn(0.1)
            }
            return false
        }
        for isAhead in [false, true] {
            ahead = isAhead
            HotKeys.send(.shortcut, isDown: true); HotKeys.send(.shortcut, isDown: false)
            turn(5) { m.machine.sheet == .hub && sheet.hasKeys && m.machine.isPage }
            check(m.machine.sheet == .hub && sheet.hasKeys && m.machine.isPage && m.machine.bar == nil, "the page with the keys")
            check(held(), "Return held on the page"); check(m.machine.leads)
            check(app.swells.all.allSatisfy { $0.stage.isFlush }, "no haze while it is held")
            down = .up; strike(sheet, 36, "\r", isDown: false)
            turn(3) { !m.machine.isOpen && !sheet.hasKeys }
            check(!m.machine.isOpen); same(opened, [Machine.claude]); same(passed, [])
            turn(2.5) { m.machine.toast == nil }
        }
        // Opened by the pointer: after two seconds without a key Return is the page's, and a short one is put into the app in front.
        signs = .init(sinceKey: 3)
        m.send(.enter, at: CACurrentMediaTime()); turn(5) { m.machine.sheet == .hub && sheet.hasKeys }
        check(sheet.hasKeys, "the page takes the keys when nobody types")
        turn(0.6)
        down = .alone; strike(sheet, 36, "\r", isDown: true); turn(0.05); down = .up; strike(sheet, 36, "\r", isDown: false)
        turn(2) { passed.count == 2 }
        same(passed, [36, 36]); check(m.machine.isOpen && !sheet.hasKeys, "\(m.machine.isOpen) \(sheet.hasKeys) \(m.machine.bar as Any) \(m.machine.holdFrom as Any)"); same(opened, [Machine.claude])
        app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    }),
    ("hold: the machine and the page mean the same stop by \"Open Claude\"", { same(Machine.open, Feed.open) }),
    ("hold: any of the four arrows picks a row for Return, also on a page that the pointer opened", {
        let both = [spot("c:l/t", 0, .read("l"), hold: .open("claude://l"), side: .left)] + rows
        for k in [Key.left, .right, .up, .down] {
            var m = Machine()
            _ = m.handle(.enter, at: 0); _ = m.handle(.time, at: 0.3); m.isPage = true; m.page(both, at: 0.3); _ = m.handle(.time, at: 3)
            _ = m.handle(.keys, at: 5); _ = m.handle(.key(k), at: 5.5)
            guard let chat = m.bar?.dropFirst(2).dropLast(2) else { check(false, "\(k) picks no row"); continue }
            same(press(&m, at: 6, for: 0.12), [.read(String(chat))]); check(m.isOpen && m.hasKeys, "\(k): never typed into the app in front")
        }
    }),
    ("hold: on a result mark a held Return leads to the chat that the foot names, and a short one opens the result", {
        let marked = rows + [spot("c:c/m", 60, .open("https://example.org/r")), spot("c:b/m", 80, .open("https://example.org/s"))]
        func page(_ picks: String, byPointer: Bool) -> Machine {
            var m = Machine()
            if byPointer { _ = m.handle(.enter, at: 0); _ = m.handle(.time, at: 0.3) } else { _ = m.handle(.shortcut, at: 0) }
            m.isPage = true; m.page(marked, at: 0.3); _ = m.handle(.time, at: 3)
            if byPointer { _ = m.handle(.keys, at: 4); _ = m.handle(.move(picks), at: 4.5) } else { var t = 3.2; while m.bar != picks, t < 6 { _ = m.handle(.key(.down), at: t); t += 0.2 } }
            _ = m.handle(.time, at: 6.5); same(m.bar, picks)
            return m
        }
        for byPointer in [false, true] {
            var m = page("c:c/m", byPointer: byPointer)
            _ = m.handle(.key(.press), at: 7); same(m.leadsTo, "c:c"); for t in [7.2, 7.4, 7.55] { _ = m.handle(.look(.alone), at: t) }
            same(m.handle(.release, at: 7.6), [.go("claude://c")]); check(!m.isOpen)
            // Its chat has no way: the foot names none, and Claude comes to the front as it is. The result is never what a hold opens.
            m = page("c:b/m", byPointer: byPointer)
            _ = m.handle(.key(.press), at: 7); same(m.leadsTo, nil); for t in [7.2, 7.4, 7.55] { _ = m.handle(.look(.alone), at: t) }
            same(m.handle(.release, at: 7.6), [.go(Machine.claude)])
        }
        var m = page("c:c/m", byPointer: false)
        same(press(&m, at: 7, for: 0.1), [.go("https://example.org/r")])
    }),
    ("hold: what the foot names when Return goes down is what opens, also if the rows move right before it is let go", {
        for byPointer in [false, true] {
            var m = page(byPointer: byPointer)
            if byPointer { _ = m.handle(.keys, at: 5); _ = m.handle(.move("c:a/t"), at: 5.5) } else { _ = m.handle(.key(.down), at: 5.5) }
            _ = m.handle(.time, at: 6.5); same(m.bar, "c:a/t")
            _ = m.handle(.key(.press), at: 7); for t in [7.2, 7.4, 7.55] { _ = m.handle(.look(.alone), at: t) }
            // Another row comes in above it, and its own has no way any more.
            m.page([spot("c:n/t", 0, .nothing), spot("c:a/t", 20, .nothing), spot("c:b/t", 40, .nothing, hold: .open("claude://b"))], at: 7.6)
            check(m.isArmed); same(m.leadsTo, "c:a")
            same(m.handle(.release, at: 7.65), [.go("claude://a")]); check(!m.isOpen, "byPointer \(byPointer)")
        }
    }),
    ("hold: the rows of the page stand still while Return is held, and what came meanwhile is there when it is up", {
        for byPointer in [false, true] { for late in [0.02, 0.5] {
            let m = Render.model("history-12", material: .blend, isOld: false)!
            var went: [String] = []; m.go = { went.append($0) }
            m.run(to: 3)
            if var s = m.state {
                for i in s.chats.indices { s.chats[i].openURL = "claude://chat/" + s.chats[i].id }
                for i in (s.earlier ?? []).indices { s.earlier![i].openURL = "claude://chat/" + s.earlier![i].id }
                m.state = s
            }
            m.run(to: 3.1); m.refresh(at: 3.1)
            let left = m.words!.layout.spots.filter { $0.side == .left && !$0.stop.isAside }.map(\.stop)
            guard left.count > 2 else { check(false, "no list at the left"); return }
            let mine = left[0], other = String(left[2].item.dropFirst(2))
            if byPointer { m.send(.move(mine.key), at: 3.5); m.run(to: 4); m.send(.move(mine.key), at: 4) } else { m.send(.key(.left), at: 3.5) }
            m.run(to: 5); same(m.machine.bar, mine.key)
            let was = m.words!.layout.spots.map(\.stop.key)
            m.send(.key(.press), at: 5); m.run(to: 5.6)
            let foot = m.stage.panel.says ?? ""
            check(foot.hasPrefix("Release to open "), foot)
            var s = m.state!
            if let k = s.chats.firstIndex(where: { $0.id == other }) { s.chats[k].lastMessage?.text = "It is done now."; s.chats[k].lastMessage?.at = Scenes.clock.now }
            else if let k = s.earlier?.firstIndex(where: { $0.id == other }) { s.earlier![k].at = Scenes.clock.now; s.earlier![k].reply?.at = Scenes.clock.now }
            m.state = s; m.refresh(at: 5.6)
            same(m.words!.layout.spots.map(\.stop.key), was); same(m.stage.panel.says ?? "", foot)
            m.run(to: 5.6 + late); m.send(.release, at: 5.6 + late); m.run(to: 7)
            same(went, ["claude://chat/" + mine.item.dropFirst(2)]); check(!m.machine.isOpen, "pointer \(byPointer), \(late) s after the news")
        } }
    }),
    ("hold: a reply that was opened from the page counts as high as it is, also after a tall one", {
        let m = Render.model("history-12", material: .blend, isOld: false)!; m.run(to: 3)
        var s = m.state!
        for i in s.chats.indices { let long: String = i % 2 == 0 ? String(repeating: "One more line about the garden and what grows in it.\n\n", count: 14) : "Short."; s.chats[i].lastMessage?.text = long }
        m.state = s; m.run(to: 3.1); m.refresh(at: 3.1)
        var t = 4.0, high: [Double] = []
        for n in 1 ... 6 {
            for _ in 0 ..< n { m.send(.key(.down), at: t); m.run(to: t + 0.3); t += 0.4 }
            guard m.machine.bar?.hasPrefix("s:") == true else { m.send(.clickElsewhere, at: t); m.run(to: t + 1); m.send(.shortcut, at: t + 1); m.run(to: t + 2); t += 2; continue }
            m.send(.key(.press), at: t); m.run(to: t + 0.1); m.send(.release, at: t + 0.1); m.run(to: t + 2)
            if m.machine.isReading, let f = m.stage.arrival.frame { high.append(m.stage.arrival.moving.height); check(f.maxY <= m.stage.arrival.moving.height + 1, "reply \(n): it counts down to \(f.maxY), the black ends at \(m.stage.arrival.moving.height)") }
            m.send(.clickElsewhere, at: t + 2); m.run(to: t + 4); m.send(.shortcut, at: t + 4); m.run(to: t + 6); t += 6
        }
        check(high.count >= 2 && (high.max() ?? 0) > (high.min() ?? 0) + 60, "a tall and a short one were read: \(high)")
    }),
    ("hold: in the app, a key that is still down is never typed into the app in front, and what was read leaves nothing behind", {
        HubPanel.staysHidden = true
        NSApplication.shared.setActivationPolicy(.prohibited)
        let y = Yard(listens: false), app = App(home: y.home, isReal: false)
        app.facts = { [Render.macBook] }; app.isLocked = { false }
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        turn(5) { app.model != nil }
        guard let m = app.model else { check(false, "no model"); return }
        turn(1)
        var passed: [(Int64, Bool)] = [], down: Machine.Held = .up, opened: [String] = []
        (app.held, app.mayPass, app.front) = ({ down }, { true }, { 7 })
        app.pass = { e, _ in passed.append((e.getIntegerValueField(.keyboardEventKeycode), e.getIntegerValueField(.keyboardEventAutorepeat) != 0)) }
        app.open = { u, d in opened.append(u.absoluteString); d(true) }
        // The page, and a reply opened from it with a click.
        var st = S.history(9)
        for i in st.chats.indices { st.chats[i].openURL = "claude://chat/" + st.chats[i].id }
        for i in (st.earlier ?? []).indices { st.earlier![i].openURL = "claude://chat/" + st.earlier![i].id }
        var all = Watch.News(state: st, yesterday: [], settings: Settings(home: y.home)); all.isFull = true
        m.send(.shortcut, at: CACurrentMediaTime()); turn(5) { m.machine.isPage && app.windows.sheet.isUp }; turn(1); app.arrived(.news(all)); turn(1)
        let f = app.windows.sheet.frame
        guard let at = stride(from: f.minX + 40, to: f.midX, by: 4).lazy.flatMap({ x in stride(from: f.maxY - 60, to: f.minY, by: -6).lazy.map { CGPoint(x: x, y: $0) } }).first(where: { m.row(at: m.place.inWindow($0))?.hasPrefix("s:") == true }) else { check(false, "no row to read"); return }
        app.pointer = { at }
        app.touch(.move(at), isStrip: false); turn(0.6); app.touch(.move(at), isStrip: false); app.touch(.press(at), isStrip: false); app.touch(.click(at), isStrip: false)
        turn(0.6)
        check(m.machine.isReading && m.machine.hasKeys, "a reply is read")
        let sheet = app.windows.sheet
        // Return is held on it, the pointer goes away, and the key repeats.
        down = .alone; strike(sheet, 36, "\r", isDown: true); turn(0.2)
        check(m.machine.holdFrom != nil, "Return is held")
        let away = CGPoint(x: at.x, y: f.minY - 200); app.pointer = { away }; app.touch(.leave, isStrip: false)
        for _ in 0 ..< 5 { strike(sheet, 36, "\r", isDown: true, again: true); turn(0.03) }
        check(passed.isEmpty, "handed on: \(passed)")
        down = .up; strike(sheet, 36, "\r", isDown: false); turn(1.5)
        check(passed.isEmpty && opened.isEmpty, "\(passed) \(opened)"); check(!m.machine.isAway, "the pointer's way to it ended with it")
        // Later, the page by the shortcut, and Escape held a little: it closes, and no Escape reaches the app in front.
        passed = []; turn(1)
        if m.machine.isOpen { m.send(.clickElsewhere, at: CACurrentMediaTime()); turn(1) }
        HotKeys.send(.shortcut, isDown: true); HotKeys.send(.shortcut, isDown: false)
        turn(5) { m.machine.sheet == .hub && sheet.hasKeys }; turn(0.8)
        check(m.machine.sheet == .hub && sheet.hasKeys, "the page with the keys")
        strike(sheet, 53, "\u{1b}", isDown: true); turn(0.02)
        for _ in 0 ..< 5 { strike(sheet, 53, "\u{1b}", isDown: true, again: true); turn(0.03) }
        strike(sheet, 53, "\u{1b}", isDown: false); turn(0.3)
        check(!m.machine.isOpen && passed.isEmpty, "open \(m.machine.isOpen), handed on: \(passed)")
        app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    }),
]
