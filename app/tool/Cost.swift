import AppKit
import HubCore

/// What a picture of a movement costs this app: the whole way from an event to Core Animation, without a window. What the window server does then is not in it.
///   hub-lab --cost [real] [300]     real: with the chats of this Mac, only read, and only numbers are printed; 300: so many pieces of news, for a profiler
@MainActor enum Cost {
    /// The time that passes here is made up, and the clock of the chats goes with it.
    private static var t = 100.0
    private static let began = Date()

    /// How much of one core `s` seconds take, in time of the processor: the alarms of the model, a picture only while something moves, a piece of news each
    /// second at most as the reader tells it, and what the pointer does. Not in it: the reader itself, AppKit and the window server.
    private static func share(_ what: String, _ m: Model, _ s: Double, news: Bool, moves: (Int) -> Void = { _ in }) {
        func used() -> Double { var t = timespec(); clock_gettime(CLOCK_THREAD_CPUTIME_ID, &t); return Double(t.tv_sec) + Double(t.tv_nsec) / 1e9 }
        var isMoving = true, pictures = 0, looks = 0
        m.changed = { isMoving = true }
        let from = used()
        for i in 1 ... Int(s * 120) {
            t += 1.0 / 120
            moves(i)
            if news, i % 120 == 0 { let its = m.state; m.state = its; m.refresh(at: t); isMoving = true }
            if let n = m.next, n <= t { looks += 1; m.send(.time, at: t) }
            if isMoving { pictures += 1; isMoving = m.stage.tick(t); for l in m.stage.root.all where l.needsDisplay() { l.displayIfNeeded() } }
            CATransaction.flush()
        }
        m.changed = nil
        print(what.padding(toLength: 34, withPad: " ", startingAt: 0) + String(format: "%5.2f %% of a core, %d pictures and %d looks in %.0f s", (used() - from) / s * 100, pictures, looks, s))
    }

    static func main(_ a: [String]) {
        let isReal = a.first == "real", often = a.compactMap(Int.init).first ?? 10
        guard let m = isReal ? Model(place: Place(Render.macBook), material: .blend, clock: { Clock(now: Date(timeInterval: t - 100, since: began)) }) : Render.model("hub", material: .blend) else { print("no such scene"); exit(2) }
        if isReal {
            let hub = Hub(home: NSHomeDirectory())
            (hub.waitsForEarlier, hub.isOpen) = (true, true)
            let s = hub.read()
            (m.state, m.canShow) = (s, false)
            m.acts = Feed.acts(hub, s)
            m.startsFresh()
            print("\(s.chats.count) chats, \(m.acts.values.reduce(0) { $0 + $1.count }) steps, \(m.acts.values.reduce(0) { $0 + $1.count { $0.kind == .ask } }) of them questions")
        }
        var feeds = 0, feedTime = 0.0
        let feed = Feed.init
        m.feed = { let from = CACurrentMediaTime(); defer { feeds += 1; feedTime += CACurrentMediaTime() - from }; return feed($0, $1, $2, $3, $4) }
        func ms(_ f: () -> Void) -> Double { let from = CACurrentMediaTime(); f(); CATransaction.flush(); return (CACurrentMediaTime() - from) * 1000 }
        func picture() -> Double { t += 1.0 / 120; return ms { m.stage.tick(t); for l in m.stage.root.all where l.needsDisplay() { l.displayIfNeeded() } } }
        func say(_ what: String, _ all: [Double]) {
            let s = all.sorted()
            print(what.padding(toLength: 34, withPad: " ", startingAt: 0) + String(format: "median %6.2f ms, worst %6.2f ms, all %7.1f ms in %d", s[s.count / 2], s.last!, s.reduce(0, +), s.count) + ", \(feeds) feeds in \(String(format: "%.1f", feedTime * 1000)) ms")
            (feeds, feedTime) = (0, 0)
        }
        func rest(_ s: Double) -> [Double] { (0 ..< Int(s * 120)).map { _ in picture() } }
        for round in 1 ... 2 {
            print(round == 1 ? "the first time" : "again")
            if m.machine.isOpen { m.send(.shortcut, at: t); _ = rest(1.5) }
            m.send(.enter, at: t)
            var all = [ms { t += 0.25; m.send(.time, at: t) }]
            say("open the page, the event", all)
            all = rest(1); say("open the page, its pictures", all)
            let keys = m.words?.layout.spots.map(\.stop.key) ?? []
            guard keys.count > 1 else { print("nothing to point at"); return }
            all = (0 ..< 100).map { i in ms { m.send(.move(keys[i * keys.count / 100]), at: t); m.stage.tick(t); for l in m.stage.root.all where l.needsDisplay() { l.displayIfNeeded() }; t += 1.0 / 120 } }
            say("100 moves across the page", all)
            all = (0 ..< 100).map { _ in ms { m.send(.move(keys[0]), at: t); t += 1.0 / 120 } }
            say("100 moves on one row", all)
            all = (0 ..< often).map { _ in _ = rest(0.2); return ms { let s = m.state; m.state = s; m.refresh(at: t) } }
            say("news on the open page", all)
            m.send(.leave, at: t)
            all = rest(1.5); say("close it", all)
        }
        if m.machine.isOpen { m.send(.clickElsewhere, at: t) }; _ = rest(1)
        share("shut, no news", m, 60, news: false); share("shut, news each second", m, 60, news: true)
        m.send(.shortcut, at: t); _ = rest(1.5); m.send(.leave, at: t)
        share("open, no news", m, 60, news: false); share("open, news each second", m, 60, news: true)
        if let keys = m.words?.layout.spots.map(\.stop.key), keys.count > 1 {
            // Once down the page and up again each second.
            share("open, the pointer goes over it", m, 10, news: true) { i in let at = abs(Double(i % 120) / 60 - 1); m.send(.move(keys[Int(at * Double(keys.count - 1))]), at: t) }
        }
        // A line that came grows into its reply, from a chat that was made up.
        if m.machine.isOpen { m.send(.clickElsewhere, at: t) }; _ = rest(1)
        m.add(.init(id: UUID(), title: "Kite", text: String(repeating: "The tail is on, and it flies in little wind. ", count: 30)), at: t); _ = rest(1)
        m.send(.enterSheet, at: t); t += 0.3
        var all = [ms { m.send(.time, at: t) }]
        say("line to reply, the event", all)
        all = rest(1); say("line to reply, its pictures", all)
    }
}
