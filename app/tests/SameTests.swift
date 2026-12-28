import AppKit
@testable import HubCore

// The page is the same at every opening, and whoever works has a row.
// and then i see one of the agents in a better view with everything spread out").

private typealias S = Scenes

/// Two chats with four agents each, and nine that rest. `isFull`: somebody looked, so the core read what they run.
@MainActor private func news(isFull: Bool, agents: [Int] = [4, 4], quiet: Int = 9, over: Int = 0) -> Watch.News {
    var chats: [Chat] = agents.enumerated().map { i, n in
        var c = S.drawing
        (c.id, c.name, c.agentsAtWork) = ("w\(i)", "Garden \(i)", n - over)
        let one = c.work!.things.first { $0.kind == .agent }!
        c.work!.things = (0 ..< n).map { k in
            var a = one
            (a.id, a.parent, a.name, a.startedAt) = ("k\(k)", c.id, "Waters bed \(k)", S.ago(9 - Double(k)))
            if k < over { a.ended = Ended(at: S.ago(1), how: .finished, proof: .note) }
            return a
        }
        if !isFull { c.work = nil }
        return c
    }
    for i in 0 ..< quiet {
        var c = S.finished
        (c.id, c.name, c.opens.now, c.turn.endedAt, c.since) = ("q\(i)", "Quiet \(i)", false, S.ago(Double(60 + i * 60)), S.ago(Double(60 + i * 60)))
        chats.append(c)
    }
    return Watch.News(state: S.state(chats: chats), yesterday: [], settings: Settings(home: "/nowhere"), isFull: isFull)
}
@MainActor private func model() -> Model {
    let m = Model(place: Place(Render.macBook), material: .blend, clock: { S.clock })
    (m.canShow, m.feed) = (true, Feed.init)
    m.take(news(isFull: false)); m.startsFresh()
    m.send(.time, at: 0)
    return m
}
@MainActor private func rows(_ m: Model) -> [Rows.Place] { m.stage.panel.page?.rows.chats ?? [] }

@MainActor private func openings() {
    let full = news(isFull: true), shut = news(isFull: false), m = model()
    var t = 1.0
    func come(_ n: Watch.News) { m.take(n); m.refresh(at: t) }
    /// Opens it, by the pointer or the keys, with the news so long after the page is there; nil: before.
    func open(_ after: Double?, byPointer: Bool) -> [Rows.Place] {
        if after == nil { come(full) }
        if byPointer { m.send(.enter, at: t); t += Design.Time.rest + 0.01; m.send(.time, at: t) } else { m.send(.shortcut, at: t) }
        same(m.machine.sheet, .hub)
        if let after { m.run(to: t + after); t += after; come(full) }
        m.run(to: t + 2); t += 2
        let its = rows(m)
        if byPointer { m.send(.leave, at: t); t += Design.Time.leave + 0.01; m.send(.time, at: t) } else { m.send(.clickElsewhere, at: t) }
        m.run(to: t + 2); t += 2
        check(!m.machine.isOpen)
        come(shut)
        return its
    }
    let first = open(nil, byPointer: true)
    same(first.prefix(2).map(\.id), ["w0", "w1"])
    // Every agent has a row, in both chats.
    same(first.first?.rows, ["k3", "k2", "k1", "k0"].map(Rows.Row.kid)); same(first.dropFirst().first?.rows, first.first?.rows); check(first.prefix(2).allSatisfy(\.loose.isEmpty))
    for byPointer in [true, false] { for after in [0.02, 0.15, 0.4, 1.2, nil] { same(open(after, byPointer: byPointer), first) } }
    // Nothing was ever known of what they run, and it comes under the pointer.
    for after in [0.02, 0.15, 0.4, 1.2] {
        let m = model()
        m.send(.enter, at: 1); m.send(.time, at: 1.3); m.run(to: 1.3 + after)
        m.take(full); m.refresh(at: 1.3 + after); m.run(to: 4)
        same(rows(m), first)
    }
}

/// What was known when somebody looked last stands there from the first picture on.
@MainActor private func known() {
    let m = model()
    m.take(news(isFull: true)); m.take(news(isFull: false))
    check(!m.isFull)
    m.send(.shortcut, at: 1)
    same(rows(m).first?.rows.count, 4)
    // The core also counts them while nobody looks: when all are back, none is claimed.
    m.send(.clickElsewhere, at: 2); m.run(to: 4)
    var n = news(isFull: false); n.state.chats[0].agentsAtWork = 0
    m.take(n); same(m.state?.chats[0].work?.things.count, 0); same(m.state?.chats[1].work?.things.count, 4)
    // One that rests now is as the core says it.
    m.take(news(isFull: true)); n.state.chats[1].state = .done
    m.take(n); check(m.state?.chats[1].work == nil)
}

/// Nobody at work goes without a row while a quiet chat has one, however many there are.
@MainActor private func crowded() {
    for a in 0 ... 9 { for b in 0 ... 5 { for quiet in [0, 1, 4, 9] {
        let its = Feed(news(isFull: true, agents: [a, b], quiet: quiet).state, [:], S.clock) { _ in false }.input
        var r = Rows(); r.look(its) { Lines.said($0, its, isWide: false) }
        let lacks = r.chats.contains { c in !c.loose.isEmpty || c.rows.contains(.rest) }
        if lacks { check(!r.chats.contains { $0.id.hasPrefix("q") }, "\(a) and \(b) agents, \(quiet) quiet") }
        if a + b <= 8 { check(!lacks, "\(a) and \(b) agents, \(quiet) quiet") }
    } } }
}

/// An agent that begins while the page is open gets its row as soon as nobody points, and quiet chats make room.
@MainActor private func later() {
    let one = Feed(news(isFull: true, agents: [1, 4]).state, [:], S.clock) { _ in false }.input, more = Feed(news(isFull: true).state, [:], S.clock) { _ in false }.input
    var r = Rows(), fresh = Rows()
    func look(_ p: PageInput, _ mayMove: Bool) { r.look(p, mayMove: mayMove) { Lines.said($0, p, isWide: false) } }
    fresh.look(more) { Lines.said($0, more, isWide: false) }
    look(one, true); let before = r.chats
    look(more, false); same(r.chats.map(\.y), before.map(\.y)); same(r.chats[0].rows.count, 1)
    look(more, true); same(r.chats, fresh.chats)
    // Dealt once, and not at every look.
    let after = r; look(more, true); same(r, after)
    // When some are back they have a row only where those at work leave one, as on a page that is dealt anew.
    let back = Feed(news(isFull: true, over: 2).state, [:], S.clock) { _ in false }.input
    look(back, true); var anew = Rows(); anew.look(back) { Lines.said($0, back, isWide: false) }; same(r.chats, anew.chats)
}

@MainActor private func app() throws {
    NSApplication.shared.setActivationPolicy(.prohibited)
    guard Place.choose(NSScreen.screens.map { ScreenFacts($0) }) != nil else { print("skipped, no screen: \(current)"); return }
    let y = Yard(listens: false), app = App(home: y.home, isReal: false)
    y.chat("a", "busy"); y.call("a", "make a", as: "t1")
    app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
    defer { app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification)) }
    turn(5) { app.model?.state?.chats.count == 1 }
    guard let m = app.model else { check(false, "no state"); return }
    m.canShow = true
    func now() -> Double { CACurrentMediaTime() }
    turn(2.5); check(!m.isFull)
    // The pointer only passes: what runs is read, no page comes, and a few seconds later nobody reads it any more.
    m.send(.enter, at: now()); m.send(.leave, at: now())
    turn(2) { m.isFull }; check(m.isFull); check(!m.machine.isOpen)
    turn(Design.Time.looks + 0.5); y.result("a", of: "t1"); turn(4) { !m.isFull }; check(!m.isFull)
    // While the page still opens, the first news that knows what runs is taken at once, and the next ones wait.
    m.send(.shortcut, at: now()); same(m.machine.sheet, .hub)
    var n = Watch.News(state: m.state!, yesterday: [], settings: Settings(home: y.home), isFull: true)
    app.arrived(.news(n)); check(m.isFull)
    n.state.chats[0].name = "Another"
    app.arrived(.news(n)); check(m.state?.chats[0].name != "Another")
}

/// After a start nobody has looked yet, and the first picture of the first page has all: the bar, a row for each agent, and what it did on its line.
@MainActor private func first(byPointer: Bool) throws {
    NSApplication.shared.setActivationPolicy(.prohibited)
    guard Place.choose(NSScreen.screens.map { ScreenFacts($0) }) != nil else { print("skipped, no screen: \(current)"); return }
    let y = Yard(listens: false), app = App(home: y.home, isReal: false)
    /// A chat that made something, has two agents at work and says how much it holds in mind.
    func works(_ id: String) {
        y.chat(id, "busy"); y.tell(id, "user", [["type": "text", "text": "Go"]])
        for a in ["1", "2"] {
            y.tell(id, "assistant", [["type": "tool_use", "id": "t" + a, "name": "Agent", "input": ["description": "Waters bed " + a]]])
            y.tell(id, "user", [["type": "tool_result", "tool_use_id": "t" + a, "content": "ok"]], ["toolUseResult": ["status": "async_launched", "isAsync": true, "agentId": id + a]])
            let its = "\(id)/subagents/agent-\(id)\(a)"
            y.call(its, "make bed", as: "b" + a); y.result(its, of: "b" + a); y.call(its, "make path", as: "p" + a)
            y.write(".claude/projects/-work-garden/\(its).meta.json", ["agentType": "general-purpose", "description": "Waters bed " + a, "spawnDepth": 1])
        }
        y.call(id, "make a", as: "c1"); y.result(id, of: "c1")
        y.tell(id, "assistant", [], ["message": ["id": "m-" + id, "role": "assistant", "model": "claude", "stop_reason": "tool_use", "content": [["type": "text", "text": "Both are at it."]],
                                                  "usage": ["input_tokens": 2, "cache_read_input_tokens": 90_000, "cache_creation_input_tokens": 10, "output_tokens": 9]]])
    }
    // As if summaries of this model had been seen before.
    y.write(".local/state/autopilot-app/memory.json", ["claude": [["size": 200_000, "at": Date().timeIntervalSince1970 - 3600]]])
    works("a")
    app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
    defer { app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification)) }
    turn(5) { app.model?.state?.chats.count == 1 }
    guard let m = app.model else { check(false, "no state"); return }
    m.canShow = true
    turn(2.5)
    check(!m.isFull); check(!m.machine.isOpen)
    // Nothing is read between here and the picture: it is all in one turn of the main thread.
    let t = CACurrentMediaTime()
    if byPointer { m.send(.enter, at: t); m.send(.time, at: t + Design.Time.rest + 0.01) } else { m.send(.shortcut, at: t) }
    same(m.machine.sheet, .hub)
    guard let page = m.stage.panel.page, let c = page.input.chats.first else { check(false, "no page"); return }
    same(page.rows.chats.first?.rows, [.step(0), .kid("a2"), .kid("a1")]); same(Array(m.stage.panel.shownBars.keys), ["a"])
    check(!c.acts.isEmpty); check(c.kids.count == 2 && c.kids.allSatisfy { !$0.acts.isEmpty })
    guard byPointer else { return }
    // One that begins while nobody looks waits for its turn, and is then known, too.
    m.send(.leave, at: t + 1); m.send(.time, at: t + 1 + Design.Time.leave + 0.01); check(!m.machine.isOpen)
    turn(Design.Time.looks + 1.5); works("b"); turn(3) { m.state?.chats.count == 2 }
    turn(Watch.everyGlance + 3) { m.state?.chats.first { $0.id == "b" }?.work?.things.count == 2 }
    same(m.state?.chats.first { $0.id == "b" }?.work?.things.count, 2); check(!m.isFull)
}

@MainActor let sameTests: [Test] = [
    ("same: the first page after a start has all, by the keys", { try first(byPointer: false) }),
    ("same: the first page after a start has all, by the pointer, and one that begins later is known, too", { try first(byPointer: true) }),
    ("same: the page is the same at every opening, whenever the news comes", { openings() }),
    ("same: what was known last stands there from the first picture on", { known() }),
    ("same: nobody at work goes without a row while a quiet chat has one", { crowded() }),
    ("same: an agent that begins gets its row when nobody points", { later() }),
    ("same: what runs is read when the pointer comes near, and its news does not wait", { try app() }),
]
