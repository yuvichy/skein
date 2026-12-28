import AppKit
import Foundation
@testable import HubCore

private typealias S = Scenes

/// The whole app without a window, with its own time, and with everything it wants to do written down.
@MainActor private final class Desktop_ {
    let m: Model
    var now = S.clock.now, t = 0.0
    var sent: [(UUID, Answer)] = [], replied: [(String, String)] = [], went: [String] = [], copied: [String] = [], shown: [UUID] = []
    var front: String?, dismissed: [String] = [], unseen: [String] = [], returned: [String] = []
    /// Since when nobody has touched the Mac; nil: somebody does all the time.
    var leftAt: Double?
    /// As the core keeps it: every end that came until it is dismissed, at most five of them waiting, the oldest first.
    private var box: [Reply] = [], isBehind = false
    private func state(_ chats: [Chat]) -> HubState {
        var s = S.state(chats: chats)
        for r in s.inbox.replies where !box.contains(where: { $0.id == r.id }) { box.removeAll { $0.chatId == r.chatId && $0.text == r.text }; box.append(r) }
        box.sort { $0.at < $1.at }
        // The newest word of a chat stands for those before it.
        if m.comes == .everything { box = box.enumerated().filter { i, r in !box[(i + 1)...].contains { $0.chatId == r.chatId } }.map(\.element) }
        let unread = box.filter { !$0.isRead && !$0.isTold }
        s.inbox = Inbox(waiting: unread.prefix(5).map(\.id), more: max(0, unread.count - 5), replies: box.reversed())
        return s
    }
    func show(_ s: HubState) { let i = state(s.chats).inbox; var s = s; s.inbox = i; m.state = s; m.refresh(at: t) }

    init(_ chats: [Chat] = [S.working], asks: [Ask] = [], replies: Set<String> = [], knows: Bool = true, comes: Comes = .everything) {
        var clock: () -> Clock = { S.clock }
        m = Model(place: Place(Render.macBook), material: .blend, clock: { clock() })
        (m.yesterday, m.asks, m.replies, m.comes) = ([], asks, replies, comes)
        // What stood there the first time the app began is read.
        if knows { _ = state(chats); for i in box.indices { box[i].isRead = true } }
        m.state = state(chats)
        clock = { [unowned self] in Clock(now: self.now, zone: S.clock.zone) }
        m.answer = { [unowned self] in sent.append(($0, $1)) }
        m.reply = { [unowned self] in replied.append(($0, $1)) }
        m.go = { [unowned self] in went.append($0) }
        m.copy = { [unowned self] in copied.append($0) }
        m.shown = { [unowned self] in shown.append($0) }
        m.dismiss = { [unowned self] ids in dismissed += ids; for i in box.indices where ids.contains(box[i].id) { (box[i].isRead, box[i].isTold, box[i].returns) = (true, false, false) }; isBehind = true }
        m.unseen = { [unowned self] ids in unseen += ids; for i in box.indices where ids.contains(box[i].id) { box[i].isTold = true }; isBehind = true }
        m.returned = { [unowned self] ids in returned += ids; for i in box.indices where ids.contains(box[i].id) { (box[i].isTold, box[i].returns) = (false, false) }; isBehind = true }
        m.untouched = { [unowned self] in leftAt.map { self.t - $0 } ?? 0 }
        m.isInFront = { [unowned self] in $0.id == front }
        if knows { m.startsFresh() }
        m.send(.time, at: 0)
        pass(1)
    }
    func pass(_ s: Double) { let to = t + s; while t < to { let d = min(0.05, to - t); t += d; now += d; if isBehind, let s = m.state { isBehind = false; show(s) }; m.run(to: t) } }
    func chats(_ c: [Chat], asks: [Ask] = [], replies: Set<String> = []) { (m.state, m.asks, m.replies) = (state(c), asks, replies); m.refresh(at: t); m.changed?(); pass(0.05) }
    /// Nobody has typed for two seconds.
    func keys() { m.send(.keys, at: t); pass(0.7) }
    /// Return is tapped, and held where the sheet came by itself.
    func key(_ keys: Key...) { for k in keys { m.send(.key(k), at: t); pass(k == .press && (own != nil || m.machine.showsStack) ? 0.55 : 0.02); if k == .press { m.send(.release, at: t) }; pass(0.7) } }
    func click(_ key: String) { m.send(.move(key), at: t); pass(0.7); m.send(.move(key), at: t); m.tap(key, at: t); pass(0.05) }
    /// Nobody is there for so long; then somebody is, and it takes a moment until that is seen.
    func leaves(_ s: Double) { leftAt = t; m.isHere = { [unowned self] in leftAt.map { self.t - $0 < 10 } ?? true }; pass(s) }
    func isBack(_ s: Double = 1.1) { leftAt = nil; m.touched(at: t); pass(s) }
    func shut(_ on: Bool) { (m.isShut, m.canShow) = (on, !on); m.refresh(at: t); m.changed?() }
    /// The names of the lines that stand there.
    var lines: [String] { m.arrived.map(\.name) }
    func space() { m.send(.type(" "), at: t); pass(0.1) }
    func write(_ s: String) { m.send(.wrote(s), at: t); pass(0.05) }
    var own: [String]? { m.machine.asked.map { [$0] } }
    var says: [String] { m.words.map { text($0.page) } ?? [] }
    var bar: String? { m.words.flatMap { w in w.layout.spot(m.machine.bar)?.stop.says } }
    var foot: String? { m.words.flatMap { w in w.page.question.map { $0.foot(w.layout.spot(m.machine.bar)?.stop) } } }
    var label: String? { m.words.flatMap { w in rows(w.page).first { $0.stop.key == m.machine.bar }?.label } }
}
@MainActor private func asking(_ a: Ask = S.makes, _ c: Chat = S.permission) -> Chat { var c = S.chat(c, asks: a); c.opens = Opens(now: true, because: "", at: S.clock.now + 1); return c }
private func finishes(_ name: String, _ seconds: Double = 1, _ words: String? = nil) -> Chat { ended(S.chat(name.lowercased(), name, .done, 0, last: words ?? name + " is done."), seconds) }
private func ended(_ c: Chat = S.short, _ seconds: Double = 1) -> Chat { var c = c; (c.since, c.opens) = (S.clock.now + seconds, Opens(now: true, because: "", at: S.clock.now + seconds)); return c }

/// A command as its hook sends it, with the rules that Claude suggests to keep.
@MainActor private func runs(_ command: String, rules: [String] = []) -> Ask {
    var j = try! JSONSerialization.jsonObject(with: S.hook("orrery", "Bash", ["command": command])) as! [String: Any]
    if !rules.isEmpty { j["permission_suggestions"] = [["type": "addRules", "behavior": "allow", "destination": "localSettings", "rules": rules.map { ["toolName": "Bash", "ruleContent": $0] }]] }
    guard case let .ask(a)? = Call(try! JSONSerialization.data(withJSONObject: j)) else { fatalError("no request") }
    return a
}

@MainActor let answerTests: [Test] = [
    // MARK: sheets that open by themselves
    ("a request opens its sheet, without bar and keys until nobody types", {
        let d = Desktop_()
        d.chats([asking(), S.working], asks: [S.makes])
        same(d.own, ["c:orrery"])
        check(!d.m.machine.hasKeys && d.m.scene?.bar == nil && d.m.machine.wantsKeys)
        check(d.says.contains("make planets && open build/orrery.html") && d.says.contains("Orrery"), "\(d.says)")
        // The question is the only thing there.
        same(d.m.scene?.strip, StripWords(words: ""))
        // The keys belong to the app in front, however long it stands.
        d.pass(30)
        d.key(.press, .up, .escape, .right, .down)
        check(d.sent.isEmpty && d.own != nil && !d.m.machine.hasKeys)
        d.keys()
        same(d.label, "Always allow")
        d.m.send(.key(.press), at: d.t); d.pass(0.4); d.m.send(.release, at: d.t); d.pass(1)
        check(d.sent.isEmpty, "let go too early")
        d.key(.press)
        same(d.sent.map(\.0), [S.makes.id]); same(d.sent.map(\.1), [.always])
    }),
    ("a real pointer movement sets the bar, a pointer that lies there does not", {
        let d = Desktop_()
        d.m.send(.enter, at: d.t)                      // on its way to somewhere, over the strip
        d.chats([asking(), S.working], asks: [S.makes])
        same(d.own, ["c:orrery"])
        d.pass(1)
        check(!d.m.machine.showsBar)
        d.m.tap("c:orrery:r0", at: d.t)       // a click that was meant for what was there before
        check(d.sent.isEmpty)
        d.m.send(.move("c:orrery:r0"), at: d.t)
        check(d.m.machine.showsBar && !d.m.machine.hasKeys, "the pointer alone takes no keys")
        d.m.tap("c:orrery:r0", at: d.t + 0.3)
        check(d.sent.isEmpty, "too soon for a permission")
        d.pass(0.7)
        d.m.send(.move("c:orrery:r0"), at: d.t); d.m.send(.leave, at: d.t)
        d.pass(2)
        check(d.own != nil, "it stays when the pointer goes")
    }),
    ("an open page that nobody points at goes on by itself: it is drawn anew every ten seconds and not each second", {
        let d = Desktop_([S.working])
        var feeds = 0
        let began = d.now.timeIntervalSince1970 - 100
        d.m.feed = { feeds += 1; return Feed($0, $1, $2, gone: $3, isNew: $4) }
        d.m.send(.shortcut, at: d.t); d.pass(3)
        let drawn = d.m.stage.panel.draws; feeds = 0; d.pass(30)
        check(d.m.stage.panel.draws - drawn <= 4 && feeds <= 7, "drawn \(d.m.stage.panel.draws - drawn) times, read \(feeds) times")
        // A step that counts its seconds does so all the same, and only its words are written.
        d.m.feed = { var f = Feed($0, $1, $2, gone: $3, isNew: $4); f.input.chats[0].step?.since = began; return f }
        d.m.state = d.m.state; d.m.refresh(at: d.t); d.pass(3)
        @MainActor func clock() -> String? { d.m.stage.panel.shown.first { $0.key.hasSuffix("/clock") }?.text }
        let was = d.m.stage.panel.draws; var said: Set<String> = []
        for _ in 0 ..< 60 { d.pass(0.1); if let c = clock() { said.insert(c) } }
        check(said.count >= 6 && d.m.stage.panel.draws - was <= 2, "\(said.sorted()), drawn \(d.m.stage.panel.draws - was) times")
    }),
    ("what the page costs with hundreds of rounds and steps: the budget of a picture, of a pointer and of an open page, in time of the processor", {
        // Only the build that the user gets counts.
        if _isDebugAssertConfiguration() { print("skipped, no optimized build: \(current)"); return }
        let d = Desktop_([S.working, S.question, S.finished]); d.m.feed = Feed.init
        let end = d.now.timeIntervalSince1970
        var acts: [PageInput.Act] = []
        for i in 0 ..< 700 {
            let from: Double = end - 7000 + Double(i) * 10
            acts.append(PageInput.Act(kind: i % 5 < 2 ? .ask : i % 5 == 2 ? .write : .read, from: from, to: from + 3))
        }
        d.m.acts = [S.working.id: acts]
        @MainActor func used() -> Double { var t = timespec(); clock_gettime(CLOCK_THREAD_CPUTIME_ID, &t); return Double(t.tv_sec) * 1000 + Double(t.tv_nsec) / 1e6 }
        @MainActor func cost(_ f: @MainActor () -> Void) -> Double { let from = used(); f(); CATransaction.flush(); return used() - from }
        @MainActor func picture() { d.t += 1.0 / 120; d.m.stage.tick(d.t) }
        d.m.send(.shortcut, at: d.t)
        var opens: [Double] = [], moves = 0.0, news: [Double] = []
        for _ in 0 ..< 120 { opens.append(cost { picture() }) }
        opens.sort(); check(opens[117] < 4, "a picture of the opening takes \(opens[117]) ms")
        let keys = d.m.words!.layout.spots.map(\.stop.key)
        for i in 0 ..< 100 { moves += cost { d.m.send(.move(keys[i * keys.count / 100]), at: d.t); picture() } }
        check(moves < 100, "a second of pointing takes \(moves) ms")
        for _ in 0 ..< 9 { news.append(cost { let s = d.m.state; d.m.state = s; d.m.refresh(at: d.t) }) }
        news.sort(); check(news[4] < 8, "news on the open page takes \(news[4]) ms")
        d.pass(1); let rests = cost { d.pass(10) }; check(rests < 300, "ten seconds of an open page take \(rests) ms")
        print("   a picture \(opens[60]) ms, a second of pointing \(moves) ms, news \(news[4]) ms, ten seconds at rest \(rests) ms")
    }),
    ("a pointer that moves makes nothing anew", {
        let d = Desktop_([S.permission, S.working])
        var feeds = 0, told = 0
        d.m.feed = { feeds += 1; return Feed($0, $1, $2, gone: $3, isNew: $4) }
        d.m.send(.shortcut, at: d.t); d.pass(3)
        let keys = d.m.words!.layout.spots.map(\.stop.key)
        check(keys.count > 2 && d.m.stage.panel.draws > 0)
        // The page of before, which nobody sees, is not written beside it.
        same(d.m.words!.page, Page(left: [], right: [])); check(d.m.content?.left.isEmpty == false)
        d.m.send(.enterSheet, at: d.t); d.m.send(.move(keys[0]), at: d.t); d.pass(0.05)
        (feeds, told) = (0, d.m.stage.panel.draws)
        // Two hundred moves on one row, within the time of one picture.
        for i in 0 ..< 200 { d.m.send(.move(keys[0]), at: d.t + Double(i) / 1e5) }
        d.m.send(.enter, at: d.t); d.m.send(.enterSheet, at: d.t)
        same(feeds, 0); same(d.m.stage.panel.draws, told)
        // Another row is only another bar: nothing is read again, and no line is drawn.
        for i in 0 ..< 20 { let key = keys[i % keys.count]; d.m.send(.move(key), at: d.t); same(d.m.scene?.bar, key); same(d.m.stage.panel.page?.bar, key) }
        same(feeds, 0); same(d.m.stage.panel.draws, told)
        // It says the same, and leads to the same, as a page that is made anew with that bar.
        for key in keys {
            d.m.send(.move(key), at: d.t)
            let kept = d.m.scene!.sheet!, words = d.m.stage.panel.shown
            (feeds, told) = (0, d.m.stage.panel.draws)
            d.now += 0.001; d.m.state = d.m.state; d.m.refresh(at: d.t)
            // Nothing in it is new, so the lines stay as they were laid.
            same(feeds, 1); same(d.m.stage.panel.draws, told)
            same(d.m.scene!.sheet!.spots, kept.spots); same(d.m.stage.panel.shown, words)
        }
        // Other news, or a reply that was let go, is another page.
        d.chats([S.permission, S.working, S.short]); check(d.m.words!.layout.spots.count > keys.count)
        // What came: two hundred moves on its line change nothing either, and it opens in time.
        let e = Desktop_(); e.chats([ended(), S.working]); e.pass(2)
        var changes = 0
        e.m.changed = { changes += 1 }
        let key = e.m.machine.stack[0] + ":t"
        for i in 0 ..< 200 { e.m.send(.enterSheet, at: e.t + Double(i) / 1e5); e.m.send(.move(key), at: e.t + Double(i) / 1e5) }
        check(changes < 4, "\(changes)")
        same(e.m.machine.sheet, .line); e.pass(0.25); same(e.m.machine.sheet, .whole)
    }),
    ("each thing opens it once", {
        let d = Desktop_(), c = asking()
        d.chats([c, S.working], asks: [S.makes])
        d.keys(); d.key(.down, .down, .press)
        same(d.sent.map(\.1), [.deny("")])
        d.pass(3)
        same(d.own, nil)
        d.chats([c, S.working], asks: [S.makes]); d.pass(5)
        same(d.own, nil)
        // The same chat asks something else, or finishes later.
        d.chats([asking(S.runs), S.working], asks: [S.runs])
        same(d.own, ["c:orrery"])
        d.keys(); d.key(.press); d.pass(3)
        d.chats([ended(S.short, 20), S.working])
        same(d.m.machine.sheet, .line)
        d.keys(); d.key(.press)
        d.chats([ended(S.short, 20), S.working]); d.pass(3)
        same(d.m.machine.sheet, nil)
        d.chats([ended(S.short, 60), S.working])
        same(d.m.machine.sheet, .line)
    }),
    ("what stood there when the app began, what the core does not call news, and what nobody watches", {
        let d = Desktop_([asking(), ended(), S.working], asks: [S.makes])
        d.pass(3)
        same(d.m.machine.sheet, nil)
        var small = ended(S.short, 9)
        small.opens.now = false
        d.chats([small, S.working]); d.pass(2)
        same(d.m.machine.sheet, nil)
        var scratch = ended(S.short, 19)
        scratch.folder = "/private/tmp/x"
        d.chats([scratch, S.working]); d.pass(2)
        same(d.m.machine.sheet, nil)
        var s = S.state(chats: [ended(S.short, 29)])
        s.autopilot.chatId = "trains"
        d.show(s); d.pass(2)
        same(d.m.machine.sheet, nil)
        // It ended its turn, but agents or workflows of it still work: that is a line, and only for whoever wants no more than what is finished it waits for them.
        var half = ended(S.short, 39)
        half.state = .working
        for (agents, workflows) in [(2, 0), (0, 1)] {
            (half.agentsAtWork, half.running) = (agents, Running(agents: agents, workflows: workflows, shells: 0, monitors: 0))
            let e = Desktop_(); e.chats([half, S.working]); same(e.m.machine.sheet, .line)
            let f = Desktop_(comes: .finished); f.chats([half, S.working]); f.pass(2); same(f.m.machine.sheet, nil)
            f.chats([ended(S.short, 39), S.working]); same(f.m.machine.sheet, .line)
        }
        // A server or a watcher holds nothing back.
        for r in [Running(agents: 0, workflows: 0, shells: 1, monitors: 0), Running(agents: 0, workflows: 0, shells: 0, monitors: 1)] {
            let e = Desktop_()
            (half.agentsAtWork, half.running) = (0, r)
            e.chats([half, S.working])
            same(e.m.machine.sheet, .line)
        }
    }),
    ("what finishes while the hub is open stands there, and the chat in front tells itself", {
        let d = Desktop_()
        d.m.send(.shortcut, at: d.t); d.pass(1)
        d.chats([ended(S.frost), S.working]); d.pass(1)
        check(d.m.machine.sheet == .hub && d.says.contains("Frost watch"), "it stands in the hub")
        d.key(.escape); d.pass(3)
        check(!d.m.machine.isOpen, "it was seen in the hub")
        d.front = "trains"
        d.chats([ended(), S.working]); d.pass(1)
        d.front = nil
        d.chats([ended(), S.working]); d.pass(5)
        same(d.m.machine.sheet, nil)
    }),
    ("while a film or a game has the screen nothing shows; afterwards one line tells what came, and what needs the user is asked", {
        let d = Desktop_()
        d.chats([ended(S.frost), S.working])
        same(d.m.machine.sheet, .line)
        // What waited already goes out of sight, and so do the words beside the notch.
        d.m.hush(true, at: d.t); d.pass(1)
        check(!d.m.machine.isOpen); same(d.m.scene?.strip, StripWords(words: ""))
        d.m.add(.init(id: UUID(), title: "Backup failed", text: "The disk is full. Two files are missing."), at: d.t)
        check(d.shown.count == 1, "whoever sent it would tell it in some other way")
        d.chats([ended(S.frost), asking(), S.working], asks: [S.makes])
        d.pass(5)
        check(!d.m.machine.isOpen && !d.m.machine.wantsKeys && d.m.machine.asked == nil)
        // The user can look all the same, and answer there.
        d.m.send(.shortcut, at: d.t); d.pass(1)
        same(d.m.machine.sheet, .hub); check(d.says.contains("Backup failed") && d.says.contains("Orrery"), "\(d.says)")
        d.key(.escape); d.pass(1)
        check(!d.m.machine.isOpen)
        d.m.hush(false, at: d.t); d.pass(1)
        // It still waits, so it is asked as if it came now, and is the only thing there.
        same(d.own, ["c:orrery"])
        d.chats([ended(S.frost), S.working]); d.pass(4)
        // The old line is there again, and one more for all that came.
        same(d.m.machine.sheet, .line); same(d.m.machine.stack.count, 2)
        check(d.says.contains("Meanwhile") && d.says.contains { $0.contains("1 came.") } && !d.says.contains { $0.contains("needed you") || $0.contains("disk") }, "\(d.says)")
        d.m.send(.enterSheet, at: d.t); d.pass(0.5)
        d.m.send(.move(d.m.machine.stack.last! + ":t"), at: d.t); d.pass(0.5)
        check(d.says.contains { $0.contains("Backup failed: The disk is full.") }, "\(d.says)")
        // Told once.
        d.m.hush(true, at: d.t); d.pass(1); d.m.hush(false, at: d.t); d.pass(1)
        same(d.m.machine.stack.count, 2)
    }),
    ("what needs the user during a film is asked after it if it still waits, one after the other, also if he looked in the hub meanwhile", {
        var one = asking(), two = asking(); (two.id, two.name) = ("kiln", "Kiln")
        for looks in [false, true] {
            let d = Desktop_()
            d.chats([S.working]); d.m.hush(true, at: d.t); d.pass(1)
            if looks { d.m.send(.shortcut, at: d.t); d.pass(1); same(d.m.machine.sheet, .hub) }
            d.chats([one, two, S.working], asks: [S.makes]); d.pass(2)
            check(d.m.machine.asked == nil && d.m.machine.stack.isEmpty)
            if looks { d.key(.escape); d.pass(1) }
            check(!d.m.machine.isOpen); d.now += 3600
            d.m.hush(false, at: d.t); d.pass(1)
            same(d.own?.count, 1); check(d.m.machine.stack.isEmpty, "\(d.says)")
            let first = d.own?.first
            d.chats([first == "c:kiln" ? one : two, S.working], asks: first == "c:kiln" ? [S.makes] : []); d.pass(4)
            same(d.own, [first == "c:kiln" ? "c:orrery" : "c:kiln"])
            d.chats([S.working]); d.pass(4); check(!d.m.machine.isOpen, "\(d.says)")
        }
        // Answered in Claude meanwhile: nothing is asked and nothing told.
        var d = Desktop_()
        d.chats([S.working]); d.m.hush(true, at: d.t); d.chats([one, S.working], asks: [S.makes]); d.pass(5); d.chats([S.working]); d.pass(5)
        d.m.hush(false, at: d.t); d.pass(2); check(!d.m.machine.isOpen, "\(d.says)")
        // Notifications off as well: that stays quiet afterwards, as without a film.
        for isFilmLonger in [false, true] {
            d = Desktop_(); d.m.notifies = false
            d.chats([S.working]); d.m.hush(true, at: d.t); d.chats([one, S.working]); d.pass(2)
            if !isFilmLonger { d.m.hush(false, at: d.t); d.pass(1) }
            d.m.notifies = true; d.m.refresh(at: d.t); d.pass(1); d.m.hush(false, at: d.t); d.pass(1); check(!d.m.machine.isOpen, "\(d.says)")
        }
        // Two that need him where only Claude can answer are lines of their own, not a number.
        one.runsIn = .background
        d = Desktop_(); d.chats([S.working]); d.m.hush(true, at: d.t); d.chats([one, S.working]); d.pass(2); d.m.hush(false, at: d.t); d.pass(1)
        same(d.m.machine.stack, ["b:orrery"])
    }),
    ("a question that stood there when the film began is asked again afterwards", {
        let d = Desktop_()
        d.chats([asking(), S.working], asks: [S.makes])
        same(d.own, ["c:orrery"])
        d.m.hush(true, at: d.t); d.pass(1)
        check(!d.m.machine.isOpen && d.sent.isEmpty)
        d.m.hush(false, at: d.t); d.pass(1)
        same(d.own, ["c:orrery"])
    }),
    ("with notifications off nothing comes by itself, and the hub has it all", {
        let d = Desktop_()
        d.m.notifies = false
        d.m.add(.init(id: UUID(), title: "Backup failed", text: "The disk is full."), at: d.t)
        d.chats([ended(S.frost), asking(), S.working], asks: [])
        d.pass(3)
        check(!d.m.machine.isOpen && d.shown.count == 1)
        // The words beside the notch are no notification.
        same(d.m.scene?.strip.words, "needs your OK")
        d.m.send(.shortcut, at: d.t); d.pass(1)
        check(d.says.contains("Backup failed") && d.says.contains("Orrery") && d.says.contains("Frost watch"), "\(d.says)")
        d.key(.escape)
        // On again: what is old by then stays quiet.
        d.m.notifies = true; d.m.refresh(at: d.t); d.pass(1)
        check(!d.m.machine.isOpen)
    }),
    ("notifications off while a question stands there: it goes back at once with its keys, and the chat stays counted", {
        for overHub in [false, true] {
            let d = Desktop_()
            if overHub { d.m.send(.shortcut, at: d.t); d.pass(1) }
            var two = asking(); (two.id, two.name) = ("kiln", "Kiln")
            d.chats([asking(), two, S.working], asks: [S.makes]); d.keys(); check(d.own != nil && d.m.machine.hasKeys)
            // The hook that waited is let go at the same time.
            d.m.notifies = false; d.chats([asking(), two, S.working]); d.pass(0.1)
            same(d.m.machine.asked, nil); same(d.m.machine.sheet, overHub ? .hub : nil); check(d.sent.isEmpty && d.went.isEmpty)
            if overHub { d.key(.escape); d.pass(1) }
            check(!d.m.machine.isOpen && !d.m.machine.hasKeys && !d.m.machine.wantsKeys)
            same(d.m.scene?.strip.words, "2 need you")
            // Whoever wants to answer finds it in the hub.
            d.m.send(.shortcut, at: d.t); d.pass(1); check(d.says.contains("Orrery"), "\(d.says)"); d.key(.escape)
            // On again: it is old by then.
            d.m.notifies = true; d.m.refresh(at: d.t); d.pass(5); same(d.m.machine.asked, nil)
        }
    }),
    ("a chat that needs him and has no way to it goes after ten seconds like all others, and stays counted; one that can be opened stays", {
        for way in [nil, "claude://code/continue?session=local_orrery"] {
            var c = asking(); (c.runsIn, c.openURL) = (.background, way)
            let d = Desktop_(); d.chats([c, S.working]); d.pass(8)
            same(d.m.machine.sheet, .line); check(d.says.contains("Orrery"), "\(d.says)")
            // Only while he is there.
            d.m.isHere = { false }; d.pass(60); same(d.m.machine.stack.count, 1); d.m.isHere = { true }; d.pass(8); same(d.m.machine.stack.count, 1)
            d.pass(4); same(d.m.machine.stack.count, way == nil ? 0 : 1)
            d.pass(60); same(d.m.machine.stack.count, way == nil ? 0 : 1)
            if way == nil { same(d.m.scene?.strip.words, "needs your OK") }
            d.m.send(.shortcut, at: d.t); d.pass(1); check(d.says.contains("Orrery"), "\(d.says)"); d.key(.escape)
            // Answered there, it goes everywhere.
            d.chats([S.working]); d.pass(1); same(d.m.machine.stack, [])
        }
    }),
    ("what came while notifications were off comes in no line when they are on again, and stays unread until he sees it", {
        for hasFilm in [false, true] {
            let d = Desktop_()
            if hasFilm { d.m.hush(true, at: d.t) }
            d.m.notifies = false
            d.chats([ended(S.frost), S.working]); d.pass(3)
            d.m.notifies = true; d.m.refresh(at: d.t); d.pass(1)
            if hasFilm { d.m.hush(false, at: d.t); d.pass(1) }
            check(!d.m.machine.isOpen, "\(d.says)")
            check(d.m.state!.inbox.replies.contains { $0.chatId == S.frost.id && d.m.isNew($0) } && d.dismissed.isEmpty, "read, and nobody saw it")
            // What comes from now on is told again.
            d.chats([ended(S.frost), ended(S.short, 9), S.working]); d.pass(1)
            same(d.m.machine.sheet, .line); same(d.m.arrived.map(\.chat), [S.short.id])
        }
    }),
    ("a finished chat is one line and opens nothing; pointing at it shows all of it", {
        let d = Desktop_()
        d.chats([ended(S.frost), S.working], replies: ["frost"])
        same(d.m.machine.sheet, .line)
        check(d.own == nil && d.says.contains("Frost watch") && !d.says.contains { $0.contains("lemon tree") }, "\(d.says)")
        // The strip does not say it, too.
        same(d.m.scene?.strip, StripWords(title: "Star map", words: ", 3 agents", figure: "Week 59%"))
        d.pass(1)
        // Over the strip is not over the line.
        d.m.send(.enter, at: d.t); d.pass(0.1); d.m.send(.enterSheet, at: d.t); d.pass(0.15)
        same(d.m.machine.sheet, .line)
        d.pass(0.1)
        same(d.m.machine.sheet, .whole)
        check(d.says.contains { $0.contains("lemon tree") } && d.says.contains { $0.contains("heater has not run") }, "\(d.says)")
        d.m.send(.leave, at: d.t); d.pass(0.2); d.m.send(.enter, at: d.t); d.pass(0.3)
        same(d.m.machine.sheet, .whole)
        d.m.send(.leave, at: d.t); d.pass(0.4)
        same(d.m.machine.sheet, .line)
        // Nothing but time takes it away: no Escape, no click elsewhere and nothing that is typed.
        d.m.stays = 0
        d.keys(); d.key(.escape); d.m.send(.clickElsewhere, at: d.t); d.pass(600)
        d.keys(); d.m.send(.typesElsewhere, at: d.t); d.pass(3)
        same(d.m.machine.sheet, .line)
        // The hub can be opened over it, and it is there again afterwards.
        d.m.send(.shortcut, at: d.t); d.pass(1)
        same(d.m.machine.sheet, .hub)
        d.key(.escape); d.pass(1)
        same(d.m.machine.sheet, .line); check(!d.m.machine.wantsKeys)
        d.m.send(.shortcut, at: d.t); d.pass(1)
        d.m.setBar("c:frost:t"); d.key(.press); d.key(.press); d.pass(1)
        check(d.m.machine.stack.isEmpty, "seen in the hub")
    }),
    ("what a chat only told goes back into the notch after ten seconds, stays unread, and never comes again", {
        let d = Desktop_()
        d.chats([ended(), S.working], replies: ["trains"])
        let id = d.m.arrived[0].replies[0], core = d.m.unseen
        d.pass(9.8); same(d.m.machine.sheet, .line)
        // The core hears of it a moment later.
        var late: [String] = []
        d.m.unseen = { late += $0 }
        d.pass(0.4); same(d.m.machine.sheet, nil); d.m.refresh(at: d.t); d.pass(0.5); same(d.m.machine.stack, [])
        d.m.unseen = core; core?(late); d.pass(0.1)
        check(d.unseen == [id] && d.dismissed.isEmpty && d.m.shows!.inbox.replies.first { $0.id == id }.map { d.m.isNew($0) } == true, "it is read")
        for _ in 0 ..< 5 { d.m.refresh(at: d.t); d.pass(5) }
        same(d.m.machine.stack, [])
        // The page shows it as unread, and after that it is read.
        d.m.send(.shortcut, at: d.t); d.pass(1); check(d.m.shows!.inbox.replies.first { $0.id == id }.map { d.m.isNew($0) } == true)
        d.key(.escape); d.pass(1)
        check(d.dismissed == [id] && d.m.shows!.inbox.replies.first { $0.id == id }.map { d.m.isNew($0) } == false && d.m.machine.stack.isEmpty)
        // More than five that went by keep no place from the next ones.
        var all: [Chat] = []
        for n in 1 ... 8 { all.append(ended(S.chat("k\(n)", "Kiln \(n)", .done, 0, last: "Fired \(n)."), Double(n + 100))); d.chats(all); d.pass(11) }
        same(d.m.machine.stack, []); same(d.m.state!.inbox.replies.filter(\.isTold).count, 8)
        // On the page only those are seen that had room there. The others are unread the next time, too.
        d.m.feed = Feed.init; d.m.send(.shortcut, at: d.t); d.pass(1)
        let rows = d.m.words!.layout.spots.map(\.stop.key), seen = d.m.state!.inbox.replies.filter { $0.chatId.hasPrefix("k") && rows.contains("s:" + $0.chatId) }.map(\.id); check((2 ... 6).contains(seen.count), "\(seen)")
        d.dismissed = []; d.key(.escape); d.pass(1); same(d.dismissed.sorted(), seen.sorted()); same(d.m.state!.inbox.replies.filter { d.m.isNew($0) }.count, 8 - seen.count)
    }),
    // MARK: whoever comes back
    ("while nobody is there the app does not wake up for him, and a line that stood there when notifications were turned off comes back like any other", {
        var d = Desktop_(); d.chats([finishes("Kiln")]); d.pass(11); same(d.lines, [])
        var n = 0; d.m.changed = { n += 1 }; d.leaves(1800); check(n < 200, "\(n) times in half an hour")
        d.isBack(); same(d.lines, ["Kiln"])
        // The same behind a film that he came back to once.
        d = Desktop_(); d.chats([finishes("Kiln")]); d.pass(11); d.m.hush(true, at: d.t); d.leaves(300); d.isBack(5)
        n = 0; d.m.changed = { n += 1 }; d.leaves(1800); check(n < 200, "\(n) times during a film")
        d = Desktop_(); d.chats([finishes("Kiln")]); d.pass(3); same(d.lines, ["Kiln"])
        d.m.notifies = false; d.m.refresh(at: d.t); d.pass(1); d.m.notifies = true; d.m.refresh(at: d.t); d.pass(12); same(d.lines, [])
        d.leaves(200); d.isBack(); same(d.lines, ["Kiln"])
    }),
    ("away is two minutes without a touch, a number in the settings: the first touch after that shows again what went by itself, with its ten seconds", {
        for (after, gone, isShown) in [(120.0, 118.0, false), (120, 123, true), (30, 32, true), (0, 9000, false)] {
            let d = Desktop_(); d.m.awayAfter = after; d.chats([finishes("Kiln")]); d.pass(11); same(d.lines, [])
            // Nobody there: nothing comes, however long.
            d.leaves(gone); same(d.lines, []); d.isBack()
            same(d.lines, isShown ? ["Kiln"] : []); same(d.m.machine.sheet, isShown ? .line : nil)
            d.pass(8.5); same(d.lines, isShown ? ["Kiln"] : []); d.pass(2); same(d.lines, [])
        }
    }),
    ("locked or asleep is away, too, however short, but only a touch after that brings it back", {
        let d = Desktop_(); d.chats([finishes("Kiln")]); d.pass(11)
        d.shut(true); d.pass(1); d.leaves(40); d.shut(false)
        // The screen went on by itself, and before that somebody only passed by.
        d.pass(20); same(d.lines, []); d.isBack(); same(d.lines, ["Kiln"])
    }),
    ("what came while nobody was there is there afterwards, too, and has had its second time with that", {
        for isLocked in [false, true] {
            let d = Desktop_(); d.leaves(130); if isLocked { d.shut(true) }
            d.chats([finishes("Kiln", d.t + 1)]); d.pass(300); same(d.lines, isLocked ? [] : ["Kiln"])
            if isLocked { d.leftAt = nil; d.shut(false); d.pass(0.5); same(d.lines, []); d.pass(0.6) } else { d.isBack() }
            same(d.lines, ["Kiln"]); d.pass(8.5); same(d.lines, ["Kiln"]); d.pass(2); same(d.lines, [])
            d.leaves(200); d.isBack(); same(d.lines, [])
        }
        // The core reads it only a moment after he is back.
        let d = Desktop_(); d.shut(true); d.pass(60); let at = d.t; d.shut(false); d.pass(2); d.chats([finishes("Kiln", at)]); same(d.lines, ["Kiln"]); d.pass(11); d.leaves(200); d.isBack(); same(d.lines, [])
        // What comes later is something new, and may come once more.
        d.chats([finishes("Kiln", at), finishes("Orrery", d.t)]); same(d.lines, ["Orrery"]); d.pass(11); d.leaves(200); d.isBack(); same(d.lines, ["Orrery"])
        // Also a moment after he is back.
        d.pass(3); d.chats([finishes("Kiln", at), finishes("Seeds", d.t)]); d.pass(11); same(d.lines, []); d.leaves(200); d.isBack(); same(d.lines, ["Seeds"])
    }),
    ("of each chat only its newest words come back, the older ones of the chat never", {
        let d = Desktop_(comes: .finished); d.chats([finishes("Kiln", 1, "Fired once.")]); d.pass(11); d.chats([finishes("Kiln", 14, "Fired twice.")]); d.pass(11)
        // One of them stands there still.
        d.leaves(130); d.chats([finishes("Kiln", d.t - 2, "Fired three times.")]); d.chats([finishes("Kiln", d.t - 1, "Fired four times.")]); same(d.lines, ["Kiln", "Kiln"])
        d.isBack(); same(d.m.arrived.map(\.text), ["Fired four times."]); same(Set(d.returned).count, 4)
        d.pass(11); d.leaves(200); d.isBack(); same(d.lines, [])
    }),
    ("five lines at most come back, the newest, and the rest in one that says Meanwhile", {
        for n in [5, 6, 8] {
            let d = Desktop_(), all = (1 ... n).map { finishes("Kiln \($0)", Double($0)) }
            for i in 1 ... n { d.chats(Array(all.prefix(i))); d.pass(11) }
            d.leaves(200); d.isBack()
            same(d.lines, n == 5 ? all.map { $0.name! } : ["Meanwhile"] + all.suffix(4).map { $0.name! })
            if n > 5 { same(d.m.arrived[0].text, "\(n - 4) came.\n\n" + all.prefix(n - 4).map { "- \($0.name!): \($0.name!) is done." }.joined(separator: "\n")) }
            d.pass(11); same(d.lines, []); same(Set(d.returned).count, n); d.leaves(200); d.isBack(); same(d.lines, [])
        }
        // Five stand there already, and one that went is older: no sixth, and none is lost.
        let d = Desktop_(), old = finishes("Orrery"); d.chats([old]); d.pass(11); d.leaves(130)
        d.chats([old] + (1 ... 5).map { finishes("Kiln \($0)", 140 + Double($0)) }); same(d.lines.count, 5); d.isBack()
        same(d.lines.sorted(), ["Kiln 2", "Kiln 3", "Kiln 4", "Kiln 5", "Meanwhile"]); check(d.m.arrived.contains { $0.text.contains("Orrery") && $0.text.contains("Kiln 1") })
        // What stands there and is no message of a chat keeps its place.
        let e = Desktop_(); e.chats((1 ... 5).map { finishes("Kiln \($0)", Double($0)) }); e.pass(11); e.m.add(.init(id: UUID(), title: "Backup", text: "Done."), at: e.t); e.leaves(200); e.isBack()
        same(e.lines, ["Backup", "Meanwhile", "Kiln 3", "Kiln 4", "Kiln 5"])
    }),
    ("each message comes back once and not at every return, and half of its ten seconds is a first time", {
        let d = Desktop_(); d.chats([finishes("Kiln")]); d.pass(5)
        // Its clock stands as soon as he is gone for ten seconds, so it is still there.
        d.leftAt = d.t - 10; d.leaves(0); d.leftAt = d.t - 10; d.pass(130); same(d.lines, ["Kiln"])
        d.isBack(); d.pass(8.5); same(d.lines, ["Kiln"]); d.pass(2); same(d.lines, [])
        for _ in 0 ..< 3 { d.leaves(200); d.isBack(3); same(d.lines, []) }
        // It is unread all the same.
        check(d.m.state!.inbox.replies.contains { $0.name == "Kiln" && d.m.isNew($0) } && d.dismissed.isEmpty)
    }),
    ("never comes back: the chat he looks at, what he dismissed or has read, and what came while notifications were off", {
        var d = Desktop_(); d.chats([finishes("Kiln"), finishes("Orrery", 2)]); d.pass(11); d.leaves(200); d.front = "kiln"; d.isBack(); same(d.lines, ["Orrery"])
        // Held away.
        d = Desktop_(); d.chats([finishes("Kiln")]); d.keys(); d.key(.press); same(d.lines, []); d.leaves(200); d.isBack(); same(d.lines, [])
        // Seen on the page.
        d = Desktop_(); d.chats([finishes("Kiln")]); d.pass(11); d.m.send(.shortcut, at: d.t); d.pass(1); d.key(.escape); d.leaves(200); d.isBack(); same(d.lines, [])
        // Off, and on again before he goes, or while he is gone; and off when he comes back.
        for isLate in [false, true] {
            d = Desktop_(); d.m.notifies = false; d.chats([finishes("Kiln")]); if isLate { d.leaves(200) }; d.m.notifies = true; d.m.refresh(at: d.t); d.pass(1); if !isLate { d.leaves(200) }
            d.isBack(); same(d.lines, [])
        }
        d = Desktop_(); d.chats([finishes("Kiln")]); d.pass(11); d.m.notifies = false; d.leaves(200); d.isBack(); same(d.lines, []); d.m.notifies = true; d.m.refresh(at: d.t); d.pass(5); same(d.lines, [])
    }),
    ("during a film or a game nothing comes back; after it all of it does, in one movement with what came meanwhile", {
        let d = Desktop_(); d.chats([finishes("Kiln")]); d.pass(11); d.m.hush(true, at: d.t); d.leaves(300)
        d.chats([finishes("Kiln"), finishes("Orrery", d.t)]); d.pass(5); d.isBack(30); same(d.lines, [])
        d.m.hush(false, at: d.t); same(d.lines, ["Meanwhile", "Kiln"]); check(d.m.arrived[0].text.contains("Orrery")); d.pass(9); same(d.lines.count, 2); d.pass(2); same(d.lines, [])
        d.leaves(200); d.isBack(); same(d.lines, [])
        // The film ends with nobody there.
        let e = Desktop_(); e.chats([finishes("Kiln")]); e.pass(11); e.m.hush(true, at: e.t); e.leaves(300); e.isBack(); e.leaves(300); e.m.hush(false, at: e.t); e.pass(5); same(e.lines, []); e.isBack(); same(e.lines, ["Kiln"])
    }),
    ("all lines come back in one movement, soft and without a jump", {
        // The scene for pictures, too: nobody there, then three lines.
        let m = Render.model("returns", material: .blend)!; m.run(to: 4); same(m.arrived.map(\.name), ["Frost watch", "Orrery", "Seed budget"]); same(m.machine.sheet, .line)
        let d = Desktop_(); d.chats([finishes("Kiln"), finishes("Orrery", 2), finishes("Seeds", 3)]); d.pass(11.5); same(d.lines, []); d.leaves(200); d.isBack(0)
        var counts: [Int] = [], heights: [CGFloat] = []
        for _ in 0 ..< 200 { d.pass(0.01); counts.append(d.lines.count); heights.append(d.m.stage.arrival.moving.height) }
        same(Set(counts), [3]); check(heights.last! > heights[0] + 40 && zip(heights, heights.dropFirst()).allSatisfy { abs($1 - $0) < 12 }, "\(heights)")
    }),
    ("a pointer that rests where the lines come back has not pointed at them, also if it did before he went", {
        for stood in [false, true] {
            let d = Desktop_(); d.chats([finishes("Kiln")])
            d.pass(1); if stood { d.m.send(.enterSheet, at: d.t); d.pass(1); same(d.m.machine.sheet, .whole) } else { d.pass(10) }
            d.leaves(200); same(d.lines, stood ? ["Kiln"] : [])
            // The first touch is a move there. It lies there in the moment in which they come.
            d.isBack(0); if stood { d.m.send(.enterSheet, at: d.t) }; for _ in 0 ..< 120 where d.m.isAbsent { d.pass(0.01) }; d.m.send(.enterSheet, at: d.t)
            check(!d.m.machine.isOnLine, "\(stood)"); same(d.lines, ["Kiln"]); d.pass(8.5); same(d.m.machine.sheet, .line); d.pass(2); same(d.lines, [])
            // One that moves over it has.
            if !stood { d.chats([finishes("Orrery", d.t)]); d.pass(1); d.leaves(200); d.isBack(); d.pass(1); d.m.send(.enterSheet, at: d.t); d.pass(1); same(d.m.machine.sheet, .whole) }
        }
    }),
    ("what comes back and a permission in the same moment: the permission has the middle and Allow lit, the lines come after it with their ten seconds", {
        let push = runs("git push origin planets", rules: ["git push:*"])
        // It comes while he is away, with his first touch, or when the lines have just begun to open.
        for when in 0 ... 2 {
            let d = Desktop_(), told = [finishes("Kiln"), finishes("Seeds", 2)], all = told + [asking(push), S.working]
            d.chats(told + [S.working]); d.pass(11); same(d.lines, []); d.leaves(200)
            if when == 0 { d.chats(all, asks: [push]) }
            if when == 1 { d.leftAt = nil; d.chats(all, asks: [push]) } else { d.isBack() }
            if when == 2 { same(d.lines, ["Kiln", "Seeds"]); d.chats(all, asks: [push]) }
            d.pass(2); check(d.own == ["c:orrery"] && !d.m.machine.hasKeys && d.sent.isEmpty, "\(when)")
            // It stands for as long as he needs.
            d.pass(20); d.keys(); same(d.label, "Allow"); check(d.foot?.contains("allow") == true && d.foot?.contains("always") == false, d.foot ?? "no foot")
            d.key(.press); same(d.sent.map(\.0), [push.id]); same(d.sent.map(\.1), [.allow])
            d.chats(told + [S.working]); d.pass(1); same(d.lines, ["Kiln", "Seeds"]); same(d.m.machine.sheet, .line)
            d.pass(6); same(d.lines.count, 2); d.pass(5); same(d.lines, []); same(Set(d.returned).count, 2)
            d.leaves(200); d.isBack(); same(d.lines, [])
        }
    }),
    ("a question that stands there is not touched when he comes back, and what comes back lies behind it", {
        let d = Desktop_(); d.chats([finishes("Kiln"), S.working]); d.pass(11); d.chats([finishes("Kiln"), asking(), S.working], asks: [S.makes]); d.keys(); d.key(.down)
        let bar = d.bar, scene = d.m.scene?.sheet?.question?.rows; check(d.own == ["c:orrery"] && d.m.machine.hasKeys)
        d.leaves(300); d.isBack(); check(d.own == ["c:orrery"] && d.m.machine.hasKeys && d.sent.isEmpty); same(d.bar, bar); same(d.m.scene?.sheet?.question?.rows, scene)
        d.chats([finishes("Kiln"), S.working]); d.pass(1); same(d.lines, ["Kiln"]); same(d.m.machine.sheet, .line)
    }),
    ("on the page what went by itself stands bright once among what was read and what is over, and dark after the user saw it there", {
        let d = Desktop_(); var drawn: [PageInput.Said] = []
        d.m.feed = { let f = Feed($0, $1, $2, gone: $3, isNew: $4); drawn = f.input.said; return f }
        @MainActor func show(_ c: [Chat]) { d.chats(c); var s = d.m.state!; s.earlier = Scenes.past(4); d.m.state = s; d.m.refresh(at: d.t) }
        /// What the page draws of it: how bright its name and its words are.
        @MainActor func look(_ key: String) -> (tone: Tone?, ink: Bool) {
            let a = Aside(PageInput(now: 0, said: drawn), bar: nil), id = drawn.first { $0.id.contains(key) }?.id ?? "-"
            return (a.words.first { $0.key == id + ".name" }?.tone, drawn.first { $0.id == id }?.isNew == true)
        }
        // One that the user takes away himself, and one that goes.
        show([ended(), S.working]); d.pass(1); d.m.send(.enterSheet, at: d.t); d.pass(0.1); d.keys(); d.key(.press); d.m.send(.leave, at: d.t); d.pass(1)
        same(d.m.machine.stack, [])
        let kiln = ended(S.chat("kiln", "Kiln", .done, 0, last: "Fired twice."), 20)
        show([ended(), kiln, S.working]); d.pass(12); same(d.m.machine.stack, [])
        for _ in 0 ..< 3 { show([ended(), kiln, S.working]) }
        d.m.send(.shortcut, at: d.t); d.pass(1); check(d.m.machine.isPage)
        check(drawn.count > 3); same(drawn.filter { $0.name == "Kiln" }.count, 1); same(drawn.filter(\.isNew).map(\.name), ["Kiln"])
        check(look("kiln") == (.one, true) && look("trains") == (.two, false), "\(look("kiln")) \(look("trains"))")
        // As long as the page is open, whatever comes.
        show([ended(), kiln, S.working]); d.pass(3); same(drawn.filter(\.isNew).map(\.name), ["Kiln"])
        d.key(.escape); d.pass(1); check(!d.m.state!.inbox.replies.contains { d.m.isNew($0) })
        // At once, before the core says so, and later; and the page behind a question shows the same.
        d.m.send(.shortcut, at: d.t); d.pass(1); same(drawn.filter { $0.name == "Kiln" }.map(\.isNew), [false]); check(look("kiln") == (.two, false))
        // It is over meanwhile: still once.
        d.key(.escape); d.pass(1); d.m.send(.shortcut, at: d.t); show([ended(), S.working]); d.pass(1); check(drawn.filter { $0.name == "Kiln" }.count <= 1 && !drawn.contains(where: \.isNew))
    }),
    ("left: a click or a short Return on a chat opens all it said last in the notch, Escape leads back to the list, and a held Return goes to that chat", {
        let long = "The kiln is hot. " + String(repeating: "Four bowls stand inside. ", count: 60)
        for byKey in [true, false] {
            let kiln = ended(S.chat("kiln", "Kiln", .done, 40, last: long), 0.5), d = Desktop_([ended(), kiln, S.working]); var said: [PageInput.Said] = []
            d.m.feed = { let f = Feed($0, $1, $2, gone: $3, isNew: $4); said = f.input.said; return f }
            if !byKey { d.m.send(.enterSheet, at: d.t) }
            d.m.send(.shortcut, at: d.t); d.pass(1); check(d.m.machine.isPage && d.m.machine.bar == nil); same(said.map(\.name).prefix(2), ["Train times", "Kiln"])
            let key = said[1].key!
            if byKey {
                // A pointer that only lies there picks nothing for a short Return.
                d.m.send(.move(key), at: d.t); d.pass(0.7); same(d.m.machine.bar, key); d.key(.press); check(d.m.machine.isPage && d.went.isEmpty); d.m.send(.shortcut, at: d.t); d.pass(1); d.m.send(.shortcut, at: d.t); d.pass(1)
                d.key(.down); same(d.m.machine.bar, said[0].key); d.key(.down); same(d.m.machine.bar, key); d.key(.press)
            } else {
                d.click(key)
            }
            d.pass(1); same(d.m.machine.sheet, .whole); same(d.m.scene?.sheet?.stack?.items.map(\.name), ["Kiln"]); check(d.m.scene?.sheet?.stack?.items.first?.text.hasSuffix("inside.") == true && d.went.isEmpty)
            check(d.m.scene?.sheet?.stack?.items.first?.link?.act == kiln.openURL.map(Act.open))
            // It stays as long as the user reads, also if the pointer was never on it and rests.
            d.pass(30); same(d.m.machine.sheet, .whole)
            d.key(.escape); d.pass(1); check(d.m.machine.isPage && d.m.machine.stack.isEmpty); same(d.m.machine.bar, key)
            // Another Escape closes it, and no line of it is left under the notch.
            d.key(.press); same(d.m.machine.sheet, .whole); d.m.send(.clickElsewhere, at: d.t); d.pass(1); check(!d.m.machine.isOpen && d.m.machine.stack.isEmpty, "\(String(describing: d.m.machine.sheet))")
            // "Open" leads there at once, and is no place for the arrows.
            d.m.send(.shortcut, at: d.t); d.pass(1); d.m.send(.move(key), at: d.t); d.pass(0.7); d.click(Aside.open(key)); same(d.went, [kiln.openURL!])
        }
    }),
    ("left: once the pointer has left what is read, or a letter was not meant for its field, nothing that is typed goes to that chat", {
        enum Way { case leaves, arrows }
        @MainActor func open(_ way: Way) -> Desktop_ {
            let kiln = ended(S.chat("kiln", "Kiln", .done, 40, last: "The kiln is hot."), 0.5), d = Desktop_([kiln, S.working], replies: ["kiln"]); d.m.feed = { Feed($0, $1, $2, gone: $3, isNew: $4) }
            if way != .arrows { d.m.send(.enterSheet, at: d.t) }
            d.m.send(.shortcut, at: d.t); d.pass(1)
            if way == .arrows { d.key(.down, .press) } else { d.click("s:kiln") }
            d.pass(1); same(d.m.machine.sheet, .whole); check(d.m.machine.hasKeys && d.m.words!.layout.spots.contains { $0.stop.field != nil })
            return d
        }
        @MainActor func types(_ d: Desktop_) { for c in ["y", "e", "s"] { d.m.send(.type(c), at: d.t); if d.m.machine.typing != nil { d.write("yes") } }; d.key(.press); d.m.send(.key(.press), at: d.t); d.pass(0.8); d.m.send(.release, at: d.t); d.pass(1) }
        // It was on it, or went another way from the row it had clicked.
        for wasOn in [true, false] {
            let d = open(.leaves); if wasOn { d.m.send(.enterSheet, at: d.t) }; d.m.send(.leave, at: d.t)
            // The keyboard is given back at once, also while the reply still goes.
            check(!d.m.machine.hasKeys); types(d); d.pass(1)
            check(d.replied.isEmpty && d.sent.isEmpty && d.went.isEmpty && d.copied.isEmpty, "\(wasOn): \(d.replied) \(d.went)"); check(!d.m.machine.isOpen && d.m.machine.stack.isEmpty, "\(wasOn): \(String(describing: d.m.machine.sheet))")
        }
        // It goes as the page does, also if nobody types; and a pointer that comes back in time keeps it.
        var d = open(.leaves); d.m.send(.enterSheet, at: d.t); d.m.send(.leave, at: d.t); d.pass(0.2); d.m.send(.enterSheet, at: d.t); d.pass(2); same(d.m.machine.sheet, .whole); d.m.send(.leave, at: d.t); d.pass(1); check(!d.m.machine.isOpen)
        // A second short Return: no line of it is left.
        d = open(.arrows); d.m.send(.key(.press), at: d.t); d.pass(0.1); d.m.send(.release, at: d.t); d.pass(1); check(d.went.isEmpty && !d.m.machine.isOpen && d.m.machine.stack.isEmpty, "\(d.m.machine.stack)")
        // With the pointer on it one simply types, as on a line, also after a click on it or on the words of its foot. Each at its real place.
        @MainActor func on(_ d: Desktop_, click: Bool = false, foot: Bool = false) {
            let f = d.m.stage.arrival.frame!, key = d.m.row(at: foot ? CGPoint(x: f.minX + 30, y: f.maxY - 16) : CGPoint(x: f.midX, y: f.minY + 12)); check(key != nil)
            d.m.send(.enterSheet, at: d.t); d.m.send(.move(key), at: d.t); if click { d.m.send(.press(key), at: d.t); d.m.send(.click(key), at: d.t) }; d.pass(0.1)
        }
        for click in [false, true] {
            d = open(.leaves); on(d, click: click); d.m.send(.type("N"), at: d.t); check(d.m.machine.typing != nil, "nobody can answer"); d.write("No"); d.key(.press); d.pass(0.1); same(d.replied.map(\.1), ["No"])
        }
        d = open(.leaves); on(d, click: true, foot: true); check(d.m.machine.typing != nil, "the foot does not answer"); d.write("No"); d.key(.press); d.pass(0.1); same(d.replied.map(\.1), ["No"])
        // A line that came by itself has no such place.
        let e = Desktop_(); e.chats([ended(S.finished), S.working], replies: ["trains"]); e.m.send(.enterSheet, at: e.t); e.click(e.m.machine.stack[0] + ":t"); e.pass(0.6); same(e.m.machine.sheet, .whole); let f = e.m.stage.arrival.frame!; same(e.m.row(at: CGPoint(x: f.minX + 30, y: f.maxY - 16)), nil)
        // Held, Return leads to that chat, and nothing is dismissed.
        for way in [Way.leaves, .arrows] { d = open(way); d.m.send(.key(.press), at: d.t); d.pass(0.6); check(d.m.machine.isArmed); d.m.send(.release, at: d.t); d.pass(0.1); same(d.went, [d.m.state!.chats.first { $0.id == "kiln" }!.openURL!]); check(d.dismissed.isEmpty) }
        d = open(.leaves); on(d); d.m.send(.type("N"), at: d.t); d.write("Not ye"); d.m.send(.leave, at: d.t); check(!d.m.machine.hasKeys)
        d.pass(30); types(d); same(d.m.machine.sheet, .whole); d.m.send(.clickElsewhere, at: d.t); d.pass(1); same(d.m.machine.sheet, .whole); check(d.replied.isEmpty && d.went.isEmpty && d.copied.isEmpty)
        on(d, click: true); check(d.m.machine.hasKeys); d.m.send(.type("t"), at: d.t); same(d.m.words?.layout.spots.first { $0.stop.field != nil }.flatMap { d.m.machine.drafts[$0.stop.field!.draft] }, "Not yet"); d.write("Not yet"); d.key(.press); d.pass(0.1); same(d.replied.map(\.1), ["Not yet"])
    }),
    ("left: who opens a reply can type at once, until the pointer moves and is not on it; each at its real place", {
        var at = CGPoint.zero
        @MainActor func page() -> Desktop_ {
            let kiln = ended(S.chat("kiln", "Kiln", .done, 40, last: "The kiln is hot."), 0.5), d = Desktop_([kiln, S.working], replies: ["kiln"]); d.m.feed = { Feed($0, $1, $2, gone: $3, isNew: $4) }; d.m.pointer = { at }
            d.m.send(.shortcut, at: d.t); d.pass(1); return d
        }
        /// As the window tells it: where the pointer goes, and what lies there.
        @MainActor func goes(_ d: Desktop_, _ p: CGPoint) { at = p; d.m.reads(p, at: d.t); if !d.m.machine.isReading || d.m.machine.isInside { d.m.send(.move(d.m.row(at: p)), at: d.t) } }
        /// Clicks the name at the left end of the row, which lies beside the reply.
        @MainActor func clicked() -> Desktop_ {
            let d = page(); at = .zero
            find: for y in stride(from: 40.0, to: 340, by: 4) { for x in stride(from: 0.0, to: 1500, by: 4) where d.m.row(at: CGPoint(x: x, y: y)) == "s:kiln" { at = CGPoint(x: x + 12, y: y + 8); break find } }
            goes(d, at); d.pass(0.7); goes(d, at); d.m.send(.press(d.m.row(at: at)), at: d.t); d.m.send(.click(d.m.row(at: at)), at: d.t); check(d.m.machine.isReading, "no click at \(at)")
            let f = d.m.stage.arrival.frame!; check(at.x < f.minX - 20, "\(at) lies on \(f)")
            return d
        }
        @MainActor func types(_ d: Desktop_) { for c in ["y", "e", "s"] { d.m.send(.type(c), at: d.t); d.pass(0.05) } }
        @MainActor func words(_ d: Desktop_) -> String? { d.m.words?.layout.spots.first { $0.stop.field != nil }.flatMap { d.m.machine.drafts[$0.stop.field!.draft] } }
        @MainActor func on(_ d: Desktop_) -> CGPoint { let f = d.m.stage.arrival.frame!; return CGPoint(x: f.midX, y: f.minY + 12) }
        // At once, after a while, and when the hand only trembled.
        for wait in [0.0, 0.3, 20] { let d = clicked(); d.pass(wait); goes(d, CGPoint(x: at.x + 3, y: at.y - 2)); types(d); same(words(d), "yes"); d.write("yes"); d.key(.press); d.pass(0.1); same(d.replied.map(\.1), ["yes"]) }
        var d = page(); at = CGPoint(x: 20, y: 700); d.key(.down, .press); d.pass(0.1); check(d.m.machine.isReading); types(d); same(words(d), "yes"); d.write("yes"); d.key(.press); d.pass(0.1); same(d.replied.map(\.1), ["yes"])
        // Away, by whatever way: nothing arrives, and it closes.
        for byKey in [false, true] {
            if byKey { d = page(); at = CGPoint(x: 20, y: 700); d.key(.down, .press); d.pass(0.1) } else { d = clicked() }
            goes(d, CGPoint(x: at.x + 5, y: at.y + 300)); check(!d.m.machine.hasKeys); types(d); d.key(.press); d.pass(1.1)
            check(d.replied.isEmpty && d.went.isEmpty && d.copied.isEmpty && !d.m.machine.isOpen && d.m.machine.drafts.isEmpty, "\(d.replied) \(d.went) \(d.m.machine.drafts)")
        }
        // Over the gap onto it: it stays, and has the keyboard again. Too late it is gone.
        d = clicked(); goes(d, CGPoint(x: at.x + 10, y: at.y)); check(!d.m.machine.hasKeys); d.pass(0.6); goes(d, on(d)); check(d.m.machine.hasKeys); d.pass(3); types(d); same(words(d), "yes")
        // Then as ever: once it was there and leaves, the words stay and the keyboard goes.
        goes(d, CGPoint(x: 20, y: 700)); check(!d.m.machine.hasKeys); d.pass(3); check(d.m.machine.isReading); types(d); same(words(d), "yes"); goes(d, on(d)); check(!d.m.machine.hasKeys)
        // Words typed before the way are not in its way.
        d = clicked(); types(d); goes(d, CGPoint(x: at.x + 10, y: at.y)); d.pass(0.3); goes(d, on(d)); types(d); same(words(d), "yesyes")
        // A click elsewhere.
        d = clicked(); d.m.send(.clickElsewhere, at: d.t); types(d); d.key(.press); d.pass(1); check(d.replied.isEmpty && !d.m.machine.isOpen)
    }),
    ("each line has its own ten seconds, and pointer, held Return, keyboard, an open reply, a question and an absent user stop them", {
        @MainActor func lines(_ n: Int = 1) -> Desktop_ { let d = Desktop_(); d.chats((1 ... n).map { ended(S.chat("k\($0)", "Kiln \($0)", .done, 0, last: "Fired \($0)."), Double($0)) }); return d }
        var d = Desktop_(), all = [ended(S.chat("k1", "Kiln 1", .done, 0, last: "Fired 1."), 1)]
        d.chats(all); d.pass(6)
        all.append(ended(S.chat("k2", "Kiln 2", .done, 0, last: "Fired 2."), 7)); d.chats(all); d.pass(4.5)
        same(d.m.arrived.map(\.name), ["Kiln 2"]); d.pass(6); same(d.m.arrived.count, 0)
        // The pointer.
        d = lines(); d.pass(5); d.m.send(.enter, at: d.t); d.pass(0.1); d.m.send(.enterSheet, at: d.t); d.pass(60); same(d.m.machine.stack.count, 1)
        d.m.send(.leave, at: d.t); d.pass(4); same(d.m.machine.stack.count, 1); d.pass(2); same(d.m.machine.stack.count, 0)
        // It came where the pointer lay already, on the sheet before it or beside the notch: it does not open, and it goes like any other.
        d = Desktop_(); d.m.send(.enterSheet, at: d.t); d.chats([ended()]); d.pass(9); same(d.m.machine.sheet, .line); d.pass(2); same(d.m.machine.stack.count, 0)
        d = Desktop_(); d.chats([asking(), ended(), S.working], asks: [S.makes]); d.m.send(.enterSheet, at: d.t); d.chats([ended(), S.working]); d.pass(4); same(d.m.machine.sheet, .line); check(!d.m.machine.isOnLine); d.pass(12); same(d.m.machine.stack.count, 0)
        // Return, held longer than the rest of the time.
        d = lines(); d.keys(); d.pass(8.5); d.m.send(.key(.press), at: d.t); d.pass(3); same(d.m.machine.stack.count, 1)
        d.m.send(.release, at: d.t); d.pass(0.1); check(d.m.machine.stack.isEmpty && d.unseen.isEmpty && d.dismissed.count == 1, "held is seen")
        // A reply that the user has opened with a click, the pointer gone.
        d = lines(); d.m.send(.enterSheet, at: d.t); d.pass(0.7); d.click("a:1:t"); d.m.send(.leave, at: d.t); d.m.send(.type("B"), at: d.t); d.pass(60)
        same(d.m.machine.typing, "a:1:f"); same(d.m.machine.stack.count, 1)
        // A question in front of it, the hub, and a film.
        d = lines(); d.chats([asking(S.runs), ended(S.chat("k1", "Kiln 1", .done, 0, last: "Fired 1."), 1)], asks: [S.runs]); d.pass(60); same(d.m.machine.stack.count, 1)
        d = lines(); d.m.send(.quiet(true), at: d.t); d.pass(60); d.m.send(.quiet(false), at: d.t); same(d.m.machine.stack.count, 1); d.pass(8); same(d.m.machine.stack.count, 1); d.pass(3); same(d.m.machine.stack.count, 0)
        // Nobody there: it waits, and whoever comes back has all the time.
        d = lines(); d.pass(8); d.m.isHere = { false }; d.pass(90); same(d.m.machine.stack.count, 1)
        d.m.isHere = { true }; d.m.touched(at: d.t); d.pass(9); same(d.m.machine.stack.count, 1); d.pass(2.5); same(d.m.machine.stack.count, 0)
        // Locked, or the screen sleeps.
        d = lines(); d.m.canShow = false; d.pass(600); same(d.m.machine.stack.count, 1); d.m.canShow = true; d.pass(9); same(d.m.machine.stack.count, 1); d.pass(2.5); same(d.m.machine.stack.count, 0)
        // Words that reached nobody are still in it.
        for isGone in [false, true] {
            d = Desktop_(); d.chats([ended(), S.working], replies: ["trains"]); d.m.send(.enterSheet, at: d.t); d.pass(0.7); d.click("a:1:t"); d.m.send(.type("B"), at: d.t); d.pass(0.1); d.write("Book the seat")
            if isGone { d.chats([S.working]) } else { d.m.send(.key(.press), at: d.t); d.pass(0.1); d.m.send(.release, at: d.t); d.pass(0.1); d.m.sent("trains", request: nil, words: "Book the seat", ok: false, at: d.t) }
            d.pass(3); d.m.send(.leave, at: d.t); d.m.send(.clickElsewhere, at: d.t); d.pass(60)
            check(d.m.machine.stack.count == 1 && !d.m.machine.hasKeys, "\(isGone): \(d.m.machine.stack)")
        }
        // Words that he did not send yet: the screen locks while he writes, or he goes elsewhere. They stand there again when he opens it.
        for locks in [true, false] {
            d = Desktop_(); d.chats([ended(), S.working], replies: ["trains"]); d.m.send(.enterSheet, at: d.t); d.pass(0.7); d.click("a:1:t"); d.m.send(.type("B"), at: d.t); d.pass(0.1); d.write("Book the seat")
            d.m.send(.leave, at: d.t); d.m.send(.clickElsewhere, at: d.t); if locks { d.shut(true); d.pass(30); d.shut(false); d.m.touched(at: d.t) }
            d.pass(90); same(d.m.arrived.map(\.key), ["a:1"]); check(d.unseen.isEmpty && !d.m.machine.hasKeys)
            d.m.send(.enterSheet, at: d.t); d.pass(0.7); d.click("a:1:t"); d.m.send(.type("!"), at: d.t); d.pass(0.1); same(d.m.machine.typing.flatMap { k in d.m.words?.layout.spot(k)?.stop.field?.draft }.flatMap { d.m.machine.drafts[$0] }, "Book the seat!")
            d.write(""); d.m.send(.leave, at: d.t); d.m.send(.clickElsewhere, at: d.t); d.pass(12); same(d.m.arrived.count, 0)
        }
        // Never, if the user wants that; and what needs him, and what somebody told him that stands nowhere else, stay.
        d = lines(); d.m.stays = 0; d.pass(90); same(d.m.machine.stack.count, 1)
        d = Desktop_(); d.m.add(.init(id: UUID(), title: "Backup failed", text: "The disk is full."), at: d.t); d.pass(90); same(d.m.arrived.map(\.name), ["Backup failed"])
        d = Desktop_(); d.chats([asking(S.runs), S.working], asks: [S.runs]); d.pass(90); same(d.own, ["c:orrery"])
        // It goes as one goes that was taken away: the same black, moving in the same way.
        d = lines(); while d.m.machine.sheet != nil { d.pass(0.01) }
        let alone = (0 ..< 40).map { _ in d.pass(0.02); return d.m.stage.arrival.moving.height }, low = alone[0]
        check(low > alone.last! + 10 && zip(alone, alone.dropFirst()).allSatisfy { $0 >= $1 - 1.5 }, "\(alone)")
    }),
    ("a newer word of a chat takes the older one's place in the same line: softly, with its ten seconds anew, and nothing moves", {
        let d = Desktop_(); d.chats([finishes("Kiln", 1, "Fired once."), finishes("Loom", 2)]); d.pass(6)
        let a = d.m.stage.arrival; same(d.m.arrived.map(\.key), ["a:1", "a:2"])
        @MainActor func places() -> [Double] { [a.moving.height] + a.moving.rows.0.flatMap { [$0.y, $0.height] } }
        let stood = places(); d.chats([finishes("Kiln", 7, "Fired twice, and it is still warm."), finishes("Loom", 2)])
        same(d.m.arrived.map(\.key), ["a:1", "a:2"]); same(d.m.arrived.map(\.text), ["Fired twice, and it is still warm.", "Loom is done."]); same(d.m.arrived[0].replies.count, 1)
        // The old words go out while the new ones come in, from the first one that is another.
        check(a.layer("a:1")!.old != nil && a.layer("a:2")!.old == nil, "it changes hard")
        let was = Passage(name: "Kiln", text: "Fired once.", width: 400), new = Passage(name: "Kiln", text: "Fired twice, and it is still warm.", width: 400)
        check(new.differs(from: was) > Passage(name: "Kiln", text: "", width: 400).cut.width + 10 && new.differs(from: was) < was.cut.width, "\(new.differs(from: was))")
        for _ in 0 ..< 60 { d.pass(0.05); same(places(), stood) }
        // The other line goes after its own ten seconds, this one after new ones. With the next change nothing of the old words is left.
        d.pass(2); same(d.lines, ["Kiln"]); check(a.layer("a:1")!.old == nil, "the old words are still in the line"); d.pass(4.5); same(d.lines, ["Kiln"]); d.pass(1); same(d.lines, [])
        // The same words again tell nothing and hold nothing.
        d.chats([finishes("Kiln", 40, "All quiet.")]); d.pass(6); d.chats([finishes("Kiln", 46, "All quiet.")]); same(d.lines, ["Kiln"]); d.pass(4.5); same(d.lines, [])
        // The pointer on it holds it, also with the new words.
        let e = Desktop_(); e.chats([finishes("Kiln", 1, "Fired once.")]); e.pass(1); e.m.send(.enterSheet, at: e.t); e.pass(0.1)
        e.chats([finishes("Kiln", 3, "Fired twice.")]); same(e.m.arrived.map(\.text), ["Fired twice."]); e.pass(60); same(e.lines, ["Kiln"])
    }),
    ("a chat that ends a turn five times a minute is one line that stays where it is", {
        let d = Desktop_(); var tall: Set<Double> = []
        for n in 0 ..< 15 {
            d.chats([finishes("Kiln", d.t + 0.5, "Look \(n) is over."), finishes("Loom", 5)])
            for _ in 0 ..< 20 { d.pass(0.4); if d.t > 14 { tall.insert(d.m.stage.arrival.moving.height.rounded()) } }
            same(d.m.arrived.filter { $0.name == "Kiln" }.map(\.key), ["a:1"]); same(d.m.arrived[0].text, "Look \(n) is over.")
        }
        same(tall.count, 1)
        d.pass(11); same(d.lines, []); same(d.unseen.count, 2)
    }),
    ("what the user reads, writes to or lets go just now keeps its words; the newer ones come afterwards, as one line", {
        // He reads it.
        var d = Desktop_(); d.chats([finishes("Kiln", 1, "Fired once."), S.working]); d.m.send(.enterSheet, at: d.t); d.pass(0.7); d.click("a:1:t"); same(d.m.machine.sheet, .whole)
        for n in 2 ... 4 { d.chats([finishes("Kiln", Double(n) * 3, "Fired \(n) times."), S.working]); d.pass(1); same(d.m.arrived.map(\.text), ["Fired once."]) }
        d.keys(); d.key(.press); d.pass(0.5); same(d.m.arrived.map(\.text), ["Fired 4 times."]); same(d.m.machine.sheet, .line)
        // He writes to it. The chat went on, so he is told that, with his words kept as ever; and nothing else comes into the line.
        d = Desktop_(); d.chats([finishes("Kiln", 1, "Fired once."), S.working], replies: ["kiln"]); d.m.send(.enterSheet, at: d.t); d.pass(0.7); d.click("a:1:t"); d.m.send(.type("B"), at: d.t); d.pass(0.1); d.write("Brick by brick")
        d.chats([finishes("Kiln", 5, "Fired twice."), S.working], replies: ["kiln"]); d.pass(0.5); same(d.m.arrived.map(\.text), ["Fired once."]); same(d.m.machine.lost?.words, "Brick by brick"); same(d.replied.count, 0)
        // Return is held on it: what goes is what he saw.
        d = Desktop_(); d.chats([finishes("Kiln", 1, "Fired once.")]); let id = d.m.arrived[0].replies[0]; d.keys(); d.m.send(.key(.press), at: d.t); d.pass(0.2)
        d.chats([finishes("Kiln", 5, "Fired twice.")]); same(d.m.arrived.map(\.text), ["Fired once."]); d.pass(0.6); d.m.send(.release, at: d.t); d.pass(1)
        same(d.dismissed, [id]); same(d.m.arrived.map(\.text), ["Fired twice."])
    }),
    ("whatever a chat says while nobody can see it, afterwards its newest word stands there once: a film, the lock, notifications off, and the chat in front", {
        @MainActor func talks(_ d: Desktop_) { for n in 1 ... 4 { d.chats([finishes("Kiln", d.t + 0.1, "Fired \(n) times."), finishes("Loom", 0.5)]); d.pass(2) } }
        var d = Desktop_(); d.m.send(.quiet(true), at: d.t); talks(d); same(d.lines, []); d.m.send(.quiet(false), at: d.t); d.pass(1)
        same(d.lines, ["Meanwhile"]); check(d.m.arrived[0].text.contains("Kiln: Fired 4 times") && !d.m.arrived[0].text.contains("3 times") && d.m.arrived[0].text.hasPrefix("2 came"), d.m.arrived[0].text)
        // A line stood there already.
        d = Desktop_(); d.chats([finishes("Kiln", 1, "Fired once.")]); d.pass(1); d.shut(true); talks(d); d.shut(false); d.m.touched(at: d.t); d.pass(2); same(d.lines.sorted(), ["Kiln", "Loom"]); same(d.m.arrived.first { $0.name == "Kiln" }?.text, "Fired 4 times.")
        d = Desktop_(); d.m.notifies = false; talks(d); same(d.lines, []); d.m.notifies = true; d.m.refresh(at: d.t); d.pass(1); same(d.lines, [])
        d = Desktop_(); d.chats([finishes("Kiln", 1, "Fired once.")]); d.front = "kiln"; talks(d); same(d.lines, ["Loom"])
    }),
    ("several wait in one stack, up to five, and one release takes away what stood there", {
        let d = Desktop_()
        func one(_ n: Int, _ s: String) -> Chat { S.chat("k\(n)", "Kiln \(n)", .done, 0, last: s) }
        var all: [Chat] = []
        for n in 1 ... 3 { all.append(ended(one(n, "Fired \(n)."), Double(n))); d.chats(all) }
        same(d.m.machine.stack.count, 3); same(d.m.machine.sheet, .line)
        same(d.m.words?.page.stack?.items.map(\.name), ["Kiln 1", "Kiln 2", "Kiln 3"])
        // Another end of the first chat stands in the place of its first one, and the same words again are nothing new.
        all[0] = ended(one(1, "Fired again."), 9); d.chats(all)
        all[1] = ended(one(2, "Fired 2."), 10); d.chats(all)
        same(d.m.arrived.map(\.text), ["Fired again.", "Fired 2.", "Fired 3."])
        d.keys()
        d.m.send(.key(.press), at: d.t); d.pass(0.3)
        all.append(ended(one(4, "Fired 4."), 11)); d.chats(all); d.pass(0.3)
        d.m.send(.release, at: d.t); d.pass(0.1)
        same(d.m.arrived.map(\.text), ["Fired 4."])          // what came after Return went down stays
        // Notices stay longer than what only finished.
        d.m.add(.init(id: UUID(), title: "Backup failed", text: ""), at: d.t)
        for n in 5 ... 9 { all.append(ended(one(n, "Fired \(n)."), Double(n + 10))); d.chats(all) }
        same(d.m.arrived.map(\.name), ["Kiln 4", "Backup failed", "Kiln 5", "Kiln 6", "Kiln 7"])
        // Nobody has seen the others yet, so they come when there is room.
        d.pass(3); d.keys(); d.m.send(.key(.press), at: d.t); d.pass(0.55)
        d.dismissed = []
        d.m.send(.release, at: d.t); d.pass(0.7)
        same(d.dismissed, ["k4-", "k5-", "k6-", "k7-"].map { k in d.m.state!.inbox.replies.first { $0.id.hasPrefix(k) }!.id })
        same(d.m.arrived.map(\.name), ["Kiln 8", "Kiln 9"])
        d.pass(3); d.keys(); d.key(.press)
        same(d.m.machine.sheet, nil); same(d.m.arrived, []); same(d.m.state!.inbox.waiting, [])
    }),
    ("a chat that needs the user opens over the line, and the line is there again afterwards", {
        let d = Desktop_()
        d.chats([ended(), S.working])
        d.keys()
        // Return is down on the line when the question comes: it dismisses nothing and answers nothing.
        d.m.send(.key(.press), at: d.t); d.pass(0.6)
        d.chats([asking(S.runs), ended(), S.working], asks: [S.runs])
        same(d.own, ["c:orrery"])
        d.pass(1); d.m.send(.release, at: d.t); d.pass(0.1)
        check(d.sent.isEmpty && d.own != nil && d.m.machine.stack.count == 1)
        d.keys(); d.key(.press)
        same(d.sent.count, 1)
        d.pass(3)
        same(d.m.machine.sheet, .line)
    }),
    ("nothing can be shown now: later, not never", {
        let d = Desktop_()
        d.m.canShow = false
        d.chats([asking(), S.working], asks: [S.makes]); d.pass(2)
        same(d.own, nil)
        d.m.canShow = true
        d.m.refresh(at: d.t)
        same(d.own, ["c:orrery"])
    }),
    ("what the files alone tell comes at once, and what the hook says later fills it in", {
        let d = Desktop_()
        var c = S.chat("orrery", "Orrery", .needsYou, 0, needs: Need(kind: .permission, text: "needs your OK"))
        c.opens.at = d.now
        d.chats([c, S.working])
        same(d.own, ["c:orrery"]); d.pass(1.3)
        check(d.says.contains("It asks for your permission."))
        // The hook comes all the same, late: the same sheet says more now, and nothing opens again.
        d.keys()
        d.chats([asking(), S.working], asks: [S.makes])
        same(d.own, ["c:orrery"])
        check(d.says.contains("make planets && open build/orrery.html"))
        // Bar and Return belong to the new rows only after a moment.
        d.m.send(.key(.press), at: d.t); d.pass(0.6); d.m.send(.release, at: d.t)
        check(d.sent.isEmpty && d.went.isEmpty)
        // The bar has left "Open Claude": Return, held, answers.
        d.pass(1); d.keys(); d.key(.press)
        same(d.sent.map(\.0), [S.makes.id]); check(d.went.isEmpty)
    }),
    ("one question at a time; who comes later moves nothing under the keys and has its turn afterwards", {
        let d = Desktop_()
        let all = [asking(S.runs), asking(S.beds, S.question), S.working]
        d.chats([all[1], S.working], asks: [S.beds])
        d.keys()
        d.chats(all, asks: [S.runs, S.beds])
        same(d.own, ["c:beds"])
        check(!d.says.contains("Run this command?"))
        d.key(.press)
        same(d.sent.map(\.0), [S.beds.id])
        // At once, and a Return that comes too soon allows nothing.
        same(d.own, ["c:orrery"])
        d.chats(all, asks: [S.runs, S.beds]); d.pass(1)
        d.keys(); d.key(.press)
        same(d.sent.map(\.0), [S.beds.id, S.runs.id])
        d.pass(3)
        same(d.m.machine.sheet, nil)
        // One that was answered in Claude before its turn does not come.
        let e = Desktop_()
        e.chats(all, asks: [S.runs, S.beds])
        same(e.m.machine.asks.count, 2)
        let first = e.own![0], other = all.first { "c:" + $0.id == first }!
        e.chats([other, S.working], asks: [S.runs, S.beds])
        same(e.m.machine.asks, [first])
    }),
    ("until it is answered or put off: neither the strip nor a click nor writing elsewhere takes it away", {
        let d = Desktop_()
        d.chats([asking(), S.working], asks: [S.makes])
        d.keys()
        d.m.send(.typesElsewhere, at: d.t)
        check(d.own != nil && !d.m.machine.hasKeys && !d.m.machine.wantsKeys)
        d.m.send(.clickElsewhere, at: d.t); d.m.send(.clickStrip, at: d.t); d.pass(60)
        check(d.own != nil, "it stays until it is answered")
        d.m.send(.shortcut, at: d.t); d.pass(1)
        check(d.m.machine.hasKeys)
        d.key(.up); d.key(.down, .down, .down, .escape, .down, .down)
        same(d.label, "Deny")
        d.click("c:orrery:r9"); d.pass(0.5)
        check(d.m.machine.sheet == nil && d.sent.isEmpty && d.went.isEmpty)
        same(d.m.scene?.strip.words, "needs your OK")
        d.chats([asking(), S.working], asks: [S.makes]); d.pass(5)
        same(d.m.machine.sheet, nil)
        // In the hub it is one row, and that brings it into the middle again.
        d.m.send(.shortcut, at: d.t); d.pass(1)
        same(d.label, "Answer")
        d.key(.press)
        check(d.own == ["c:orrery"] && d.m.behind != nil)
        same(d.label, "Always allow")
    }),
    ("over an open page: what was there is out of reach, and back exactly as before", {
        let d = Desktop_([S.finished, S.working] + (0 ..< 4).map { S.chat("x\($0)", "Kiln \($0)", .done, 40, last: S.story) })
        d.m.change(place: Place(Render.macBook(1024, 420)), at: d.t)
        d.m.send(.shortcut, at: d.t); d.pass(1)
        d.m.setBar("new:f"); d.key(.press)
        d.write("a bench under")
        same(d.m.machine.typing, "new:f")
        let was = d.m.machine, page = d.m.words!.page
        d.m.stage.scroll(.left, by: 60); d.pass(0.5)
        let at = d.m.stage.scrolled(.left)
        check(at > 0)
        // Whoever writes goes on writing. Two seconds after the last letter it is there.
        d.write("a bench under the pear")
        let chats = [asking()] + d.m.state!.chats
        d.chats(chats, asks: [S.makes]); d.pass(1)
        same(d.m.machine.sheet, .hub)
        d.write("a bench under the pear tree"); d.pass(1.5)
        same(d.m.machine.sheet, .hub)
        d.pass(0.6)
        same(d.own, ["c:orrery"])
        check(d.m.machine.hasKeys && !d.says.contains("Ideas") && d.m.behind != nil)
        // No key and no click reaches what lies behind.
        d.m.send(.move("new:f"), at: d.t); d.m.tap("new:f", at: d.t); d.write("x")
        same(d.m.machine.drafts, ["idea": "a bench under the pear tree"])
        d.pass(1); d.key(.press)
        same(d.sent.map(\.1), [.always])
        same(d.m.machine.sheet, .hub)
        let now = d.m.machine
        check(now.bar == was.bar && now.typing == was.typing && now.open == was.open && now.shown == was.shown && now.hasKeys, "\(String(describing: now.bar))")
        near(d.m.stage.scrolled(.left), at, 0.5)
        same(d.m.field?.words, "a bench under the pear tree")
        same(d.m.words!.page.right.map(\.key), page.right.map(\.key))
        // It did not arrive: the question has to say so, and nowhere else would.
        d.m.sent("orrery", request: S.makes.id, words: nil, ok: false, at: d.t); d.pass(3)
        check(d.own != nil && d.says.contains("Your answer did not reach the chat."), "\(d.says)")
    }),
    ("a chat in the background, and an agent of one, only get a line that says where", {
        let d = Desktop_()
        var c = asking(S.runs)
        (c.runsIn, c.needs!.request) = (.background, nil)
        d.now += 5
        d.chats([c, S.working]); d.pass(2)
        same(d.m.machine.sheet, .line)
        check(d.says.contains("Orrery") && d.says.contains("Answer in Claude."), "\(d.says)")
        same(d.m.words?.page.stack?.items.map(\.needs), [true])
        d.m.send(.enterSheet, at: d.t); d.pass(0.7); d.click("b:orrery:t")
        check(d.says.contains("Answer in Claude. Run this command?") && d.says.contains("rm -r build/planets") && !d.says.contains("Allow"), "\(d.says)")
        d.m.send(.move("b:orrery:o"), at: d.t); d.m.tap("b:orrery:o", at: d.t); d.pass(0.1)
        same(d.went, [c.openURL!])
        (c.state, c.needs) = (.working, nil)
        d.chats([c, S.working]); d.pass(0.1)
        check(d.m.machine.sheet == nil, "it needs nobody any more")
        let e = Desktop_()
        var a = asking(S.runs)
        a.needs!.request = nil
        e.now += 5
        e.m.agents = ["orrery"]
        e.chats([a, S.working]); e.pass(2)
        check(e.m.machine.sheet == .line && e.says.contains("Answer in Claude."))
    }),

    // MARK: answers
    ("an answer goes out once, the sheet says it and closes by itself", {
        let d = Desktop_()
        d.chats([asking(), S.working], asks: [S.makes])
        d.keys(); d.key(.down)
        d.m.send(.key(.press), at: d.t); d.pass(0.5); d.m.send(.release, at: d.t)
        d.pass(0.2)
        same(d.sent.count, 1)
        check(d.m.scene!.sheet!.question!.isDone && rows(d.m.words!.page).isEmpty, "\(d.says)")
        // Keys that come too late do nothing, and what was chosen stands there alone for a moment.
        d.m.send(.key(.press), at: d.t); d.m.send(.key(.down), at: d.t); d.m.send(.release, at: d.t)
        same(d.sent.count, 1)
        check(d.own != nil)
        d.pass(0.2)
        same(d.own, nil)
        // The files still say that it waits. That is not the user's fault, and later they are right.
        d.chats([S.chat("orrery", "Orrery", .needsYou, 0, needs: Need(kind: .permission, text: "needs your OK")), S.working]); d.pass(1)
        same(d.m.scene?.strip.title, "")
        same(d.own, nil)
    }),
    ("an answer that did not arrive says so, keeps the words, and shows the way", {
        let d = Desktop_()
        d.chats([asking(), S.working], asks: [S.makes])
        d.keys(); d.key(.down, .down)
        same(d.label, "Deny")
        d.key(.right)
        d.write("only the small ones")
        d.key(.press)
        same(d.sent.map(\.1), [.deny("only the small ones")])
        d.m.sent("orrery", request: S.makes.id, words: "only the small ones", ok: false, at: d.t); d.pass(0.7)
        check(d.says.contains("Your words did not reach the chat.") && d.own != nil, "\(d.says)")
        d.keys(); d.pass(5)
        same(d.label, "Open Claude")
        d.key(.press)
        same(d.copied, ["only the small ones"])
        same(d.went, ["claude://code/continue?session=local_orrery"])
        same(d.sent.count, 1)
    }),
    ("answered in Claude first: nothing looks chosen, and it goes by itself", {
        let d = Desktop_()
        d.chats([asking(), S.working], asks: [S.makes])
        var c = S.permission
        (c.state, c.needs, c.opens.now) = (.working, nil, false)
        d.chats([c, S.working])
        check(d.m.scene!.sheet!.question!.isDone && !d.m.scene!.sheet!.question!.isHere)
        d.pass(0.3)
        check(d.m.stage.asking.moving.parts[0].plates.allSatisfy { !$0.isOn && $0.strength < 0.05 })
        d.pass(0.2)
        same(d.own, nil)
        check(d.sent.isEmpty)
    }),
    ("another request of the same chat under the finger gets nothing", {
        let d = Desktop_()
        d.chats([asking(S.runs), S.working], asks: [S.runs])
        d.keys()
        // Return goes down on the first request; it is over and the next one stands there with the same rows.
        d.m.send(.key(.press), at: d.t)
        let next = S.ask("orrery", "Bash", ["command": "rm -r build"], folder: "/work/orrery")
        d.chats([asking(next), S.working], asks: [next])
        d.pass(0.6)
        d.m.send(.release, at: d.t)
        check(d.sent.isEmpty, "\(d.sent)")
        same(d.m.machine.bar, "c:orrery:r0")
        d.chats([asking(S.makes), S.working], asks: [S.makes]); d.pass(1)
        d.chats([asking(next), S.working], asks: [next])
        check(d.m.scene!.isDead)
        d.pass(0.4)
        d.m.send(.key(.press), at: d.t); d.pass(0.6); d.m.send(.release, at: d.t)
        check(d.sent.isEmpty, "a new permission wants 0.6 s")
        d.pass(0.7); d.key(.press)
        same(d.sent.map(\.0), [next.id])
    }),
    ("Always is only there when all of what it covers can be read", {
        @MainActor func offers(_ rules: [String]) -> (String?, code: String?, drawn: [String]) {
            let a = runs("make", rules: rules), d = Desktop_()
            d.chats([asking(a), S.working], asks: [a]); d.keys()
            let code = d.m.words!.page.question!.rows[0].first?.code
            return (d.label, code, d.m.stage.asking.runs.values.filter { $0.face == .pageCode }.flatMap { $0.set.lines.map(\.text) })
        }
        // A break shows as a sign, and whatever stands behind it, the next rule too, stands there as well or nothing is offered.
        let two = offers(["git add .\ncat:*", "ls:*"])
        same(two.0, "Always allow"); same(two.code, "Bash(git add .\u{240A}cat:*) and Bash(ls:*)"); same(two.drawn, [two.code!])
        for rules in [["git commit -m \"Fix\n\nMore of what it was about\"", "git push:*", "rm -rf ~/everything"], ["ls\n" + String(repeating: "x", count: 80)], (0 ..< 30).map { "make \($0)" }] {
            let o = offers(rules); same(o.0, "Allow"); same(o.code, nil)
        }
        // Signs that nobody sees are named.
        same(offers(["a\tb\u{200B}c \n"]).code, "Bash(a\u{2409}b<U+200B>c\u{2423}\u{240A})")
    }),
    ("the request goes while its reason is written: nothing typed after it does anything, and the words are kept", {
        let a = runs("make a"), b = runs("make b"), here = asking(a)
        // Answered in Claude, the chat is gone altogether, its hook is, or it asks something else already.
        for (n, then) in [([S.working], []), ([S.chat("orrery", "Orrery", .working, 0), S.working], []), ([here, S.working], []), ([asking(b), S.working], [b])].enumerated() as EnumeratedSequence<[([Chat], [Ask])]> {
            let d = Desktop_()
            d.chats([here, S.working], asks: [a]); d.keys(); d.key(.down, .down); d.key(.right)
            d.write("not in this fol")
            d.chats(then.0, asks: then.1); d.pass(0.1)
            // It says what happened, and has the keyboard as long as somebody writes.
            check(d.says.contains("Your words did not reach the chat.") && d.says.contains("It was answered in Claude first, or the chat has ended."), "\(n): \(d.says)")
            for c in ["d", "e", "r", " ", ".", "D"] { check(d.m.machine.takes(nil, c), c); d.m.send(.type(c), at: d.t); d.pass(0.4) }
            // Neither a tap nor a hold, nor the arrows, nor what the text field still had.
            for k in [Key.press, .down, .left, .escape] { d.key(k) }
            d.write("x"); d.m.send(.shortcut, at: d.t); d.pass(0.1)
            check(d.own != nil && d.m.machine.hasKeys && d.sent.isEmpty && d.went.isEmpty && d.copied.isEmpty && d.replied.isEmpty, "\(n): \(d.sent) \(d.went)")
            // A Return that is still down when the pause is over began before.
            d.m.send(.key(.press), at: d.t); for _ in 0 ..< 60 { d.pass(0.05); d.m.send(.still, at: d.t) }
            d.m.send(.release, at: d.t); d.pass(2.1)
            check(d.went.isEmpty && d.own != nil && !d.m.machine.takes(nil, "a"), "\(n)")
            same(d.foot, "Hold Enter to open Claude")
            if n == 3 {
                // "Got it" makes room for what the chat asks now, and that wants a hold of its own.
                d.key(.down, .press)
                check(d.sent.isEmpty && d.says.contains("make b") && !d.says.contains("Your words did not reach the chat."), "\(d.says)")
                d.keys(); d.key(.press); same(d.sent.map(\.0), [b.id])
                continue
            }
            d.key(.press)
            same(d.copied, ["not in this fol"]); same(d.went, [here.openURL!])
            d.m.send(.went(true), at: d.t); d.pass(3)
            check(!d.m.machine.isOpen, "\(n)")
        }
    }),
    ("a form goes while it is filled in: all words that were written in it are kept", {
        let d = Desktop_()
        d.chats([asking(S.askForm, S.question), S.working], asks: [S.askForm]); d.keys()
        let rows = d.m.words!.page.question!.rows[0]
        d.m.setBar(rows.last!.stop.key); d.key(.press); d.write("Under the pear"); d.key(.press)
        check(d.sent.isEmpty && d.says.contains("2 of 4"), "\(d.says)")
        d.pass(10)
        d.chats([S.working]); d.pass(0.1)
        check(d.says.contains("Your words did not reach the chat.") && d.m.machine.hasKeys, "\(d.says)")
        d.pass(2.1); d.key(.press)
        same(d.copied, ["Under the pear"])
    }),
    ("the request goes while the arrows are used: the keyboard stays until nobody has pressed a key, and then it goes by itself", {
        let d = Desktop_()
        d.chats([asking(), S.working], asks: [S.makes]); d.keys(); d.key(.down)
        d.chats([S.working]); d.pass(0.5)
        check(d.m.machine.hasKeys && d.own != nil && d.says.contains("It was answered in Claude first, or the chat has ended.") && !d.says.contains { $0.contains("Your words") }, "\(d.says)")
        d.key(.down); d.m.send(.key(.press), at: d.t); d.pass(0.6); d.m.send(.release, at: d.t); d.pass(1.5)
        check(d.m.machine.hasKeys && d.sent.isEmpty)
        d.pass(1.5)
        check(!d.m.machine.isOpen && !d.m.machine.hasKeys && d.went.isEmpty)
        // Whoever has not touched a key for a while is not kept waiting, and neither is one who has just answered.
        for answers in [false, true] {
            let d = Desktop_()
            d.chats([asking(), S.working], asks: [S.makes]); d.keys(); d.key(.down); d.pass(3)
            if answers { d.key(.press) }
            d.chats([S.working]); d.pass(0.6)
            check(!d.m.machine.isOpen, "\(answers)")
        }
    }),
    ("whoever speaks is writing, too: neither a question nor the end of a pause comes in between", {
        let d = Desktop_(), a = runs("make a")
        d.chats([asking(a), S.working], asks: [a]); d.keys(); d.key(.down, .down); d.key(.right); d.write("Only the")
        d.chats([S.working]); for _ in 0 ..< 60 { d.pass(0.1); d.m.send(.speaks, at: d.t) }
        check(d.m.machine.takes(nil, "a") && d.m.machine.lost != nil)
        d.pass(2.1); same(d.m.machine.lost, nil)
        let e = Desktop_([S.finished, S.working])
        e.m.send(.shortcut, at: e.t); e.pass(1); e.m.setBar("new:f"); e.key(.press); e.write("a bench")
        let chats = [asking()] + e.m.state!.chats
        e.chats(chats, asks: [S.makes]); for _ in 0 ..< 60 { e.pass(0.1); e.m.send(.speaks, at: e.t) }
        same(e.m.machine.sheet, .hub)
        e.pass(2.1); same(e.own, ["c:orrery"])
    }),
    ("the button goes down on one answer and comes up on another: nothing was chosen", {
        let a = runs("make a"), b = runs("make b"), d = Desktop_(), allow = "c:orrery:r0"
        d.chats([asking(a), S.working], asks: [a]); d.pass(1)
        d.m.send(.move(allow), at: d.t); d.pass(0.8); d.m.send(.move(allow), at: d.t); d.m.send(.press(allow), at: d.t)
        d.chats([asking(b), S.working], asks: [b]); d.pass(0.7); d.m.send(.move(allow), at: d.t)
        d.m.send(.click(allow), at: d.t); d.pass(0.1)
        check(d.sent.isEmpty, "\(d.sent)")
        // Nor does one that went down beside it, on its neighbour, or before the new one counts.
        for from in [nil, "c:orrery:r2"] { d.m.send(.press(from), at: d.t); d.m.send(.click(allow), at: d.t); d.pass(0.1) }
        d.chats([asking(a), S.working], asks: [a]); d.m.send(.move(allow), at: d.t); d.m.send(.press(allow), at: d.t); d.pass(0.7); d.m.send(.move(allow), at: d.t); d.m.send(.click(allow), at: d.t)
        check(d.sent.isEmpty, "\(d.sent)")
        d.m.tap(allow, at: d.t)
        same(d.sent.map(\.0), [a.id]); same(d.sent.map(\.1), [.allow])
    }),
    ("a command that is longer than its place allows nothing before its end was seen", {
        let d = Desktop_()
        d.chats([asking(S.huge), S.working], asks: [S.huge]); d.keys()
        same(d.m.scene!.sheet!.question!.hint, "Down for the rest")
        d.key(.press)
        check(d.sent.isEmpty, "allowed unread")
        for _ in 0 ..< 20 where d.m.machine.isUnread { d.key(.down) }
        same(d.foot, "Hold Enter to allow")
        same(d.label, "Allow")
        d.key(.press)
        same(d.sent.map(\.1), [.allow])
    }),
    ("pointing at an answer is no reading: neither Return nor a click allows what was not seen, and the wheel reads, too", {
        let d = Desktop_()
        d.chats([asking(S.huge), S.working], asks: [S.huge]); d.keys()
        d.m.send(.move("c:orrery:r0"), at: d.t); d.pass(0.05); d.m.send(.move(nil), at: d.t); d.pass(0.7)
        check(d.m.machine.isUnread)
        d.key(.press); d.click("c:orrery:r0"); d.pass(0.1); d.m.tap("c:orrery:r2", at: d.t)
        check(d.sent.isEmpty && d.m.machine.typing == nil, "\(d.sent)")
        // What answers nothing needs no reading.
        d.click("c:orrery:r8"); same(d.went.count, 1); d.pass(3)
        d.m.scroll(.left, by: 100, at: d.t)
        check(d.m.machine.isUnread)
        d.m.scroll(.left, by: 100_000, at: d.t)
        check(!d.m.machine.isUnread && d.m.scene!.sheet!.question!.hint == nil)
        // Another command, however much of it is the same, has to be read, too; also after a short one.
        let next = runs(String(repeating: "echo a\n", count: 40) + "rm -rf ~/everything")
        for (a, isLong) in [(next, true), (runs("ls"), false), (runs(String(repeating: "echo b\n", count: 40)), true)] {
            d.chats([asking(a), S.working], asks: [a]); d.keys()
            d.m.send(.move("c:orrery:r0"), at: d.t); d.pass(0.7)
            same(d.m.machine.isUnread, isLong)
            d.key(.press)
            same(d.sent.last?.0 == a.id, !isLong)
        }
    }),

    ("nothing is allowed while the command is out of sight", {
        // A very low screen: all of the question is scrolled as one.
        let d = Desktop_(), a = runs((1 ... 41).map { "make ring-\($0)" }.joined(separator: "\n"))
        d.m.change(place: Place(Render.macBook(1024, 300)), at: d.t)
        d.chats([asking(a), S.working], asks: [a])
        d.keys()
        same(d.label, "Allow"); same(d.foot, "Down for the rest")
        d.key(.press); d.click(d.m.machine.bar!); check(d.sent.isEmpty, "allowed unread")
        var n = 0
        while d.m.machine.isUnread, n < 40 { d.key(.down); n += 1 }
        check(n > 2 && !d.m.machine.isUnread, "\(n)")
        // Back at its beginning the answer is out of sight, so Return only goes there.
        d.m.scroll(.left, by: -5000, at: d.t); d.pass(0.5)
        check(!d.m.machine.seesBar); d.key(.press)
        check(d.sent.isEmpty && d.m.machine.seesBar, "allowed out of sight")
        d.key(.press); same(d.sent.map(\.1), [.allow])
    }),
    ("always allowed: what is confirmed is the rule, and the foot says always", {
        let a = runs("make planets && open build/orrery.html", rules: ["make planets *"]), d = Desktop_()
        d.chats([asking(a), S.working], asks: [a]); d.keys()
        same(d.label, "Always allow"); same(d.foot, "Hold Enter to always allow")
        d.key(.press)
        same(d.sent.map(\.1), [.always])
        d.m.send(.shortcut, at: d.t); d.pass(0.1)
        check(d.says.contains("Always allowed here: make planets *") && !d.says.contains { $0.contains("Always") && $0.contains("open build") }, "\(d.says)")
    }),
    ("allow once: for what publishes or deletes Allow is lit first, Always allow is one arrow key up, and what is held is what is sent", {
        @MainActor func sheet(_ a: Ask) -> Desktop_ { let d = Desktop_(); d.chats([asking(a), S.working], asks: [a]); d.keys(); return d }
        let push = runs("git push origin dev", rules: ["git push:*"])
        for (keys, label, foot, answer) in [([], "Allow", "Hold Enter to allow", .allow), ([.up], "Always allow", "Hold Enter to always allow", .always), ([.up, .up], "Always allow", "Hold Enter to always allow", .always), ([.down], "Deny", "Hold Enter to deny", .deny("")), ([.up, .down], "Allow", "Hold Enter to allow", .allow)] as [([Key], String, String, Answer)] {
            let d = sheet(push); for k in keys { d.key(k) }
            same(d.label, label); same(d.foot, foot)
            d.key(.press); same(d.sent.map(\.0), [push.id]); same(d.sent.map(\.1), [answer])
        }
        // The order and every word are those of any other command.
        let pull = sheet(runs("git pull origin dev", rules: ["git pull:*"])), d = sheet(push)
        same(d.m.words!.page.question!.rows[0].map(\.label), ["Always allow", "Allow", "Deny"])
        same(d.says.map { $0.replacingOccurrences(of: "push", with: "pull") }, pull.says); same(pull.label, "Always allow")
        // Put off with another answer lit, and back.
        d.key(.up); d.click("c:orrery:r9"); d.pass(0.5); check(d.own == nil && d.sent.isEmpty)
        d.m.send(.shortcut, at: d.t); d.pass(1); d.key(.press)
        same(d.own, ["c:orrery"]); same(d.label, "Allow"); same(d.foot, "Hold Enter to allow")
        // The command does nothing of the kind, but what always would cover does.
        same(sheet(runs("git status", rules: ["git:*"])).label, "Allow"); same(sheet(runs("git status", rules: ["git status:*"])).label, "Always allow")
        same(sheet(runs("ls && rm a", rules: ["ls:*"])).label, "Allow"); same(sheet(runs("echo 'rm a'", rules: ["echo:*"])).label, "Always allow")
        // What the user added.
        let own = runs("make ship", rules: ["make ship:*"]), e = Desktop_()
        same(sheet(own).label, "Always allow")
        e.m.allowOnceFirst = ["make ship"]; e.chats([asking(own), S.working], asks: [own]); e.keys(); same(e.label, "Allow")
    }),
    ("allow once: the next request in the place of one that was answered elsewhere has its own first answer lit", {
        let make = runs("make test", rules: ["make test:*"]), push = runs("git push", rules: ["git push:*"]), rm = runs("rm a", rules: ["rm:*"]), d = Desktop_()
        for (a, label) in [(make, "Always allow"), (push, "Allow"), (make, "Always allow"), (rm, "Allow")] {
            d.chats([asking(a), S.working], asks: [a]); d.pass(1); d.keys()
            same(d.label, label)
        }
        // Also if another one was chosen, and while Enter is down.
        d.key(.up); same(d.label, "Always allow")
        d.m.send(.key(.press), at: d.t); d.pass(0.6)
        d.chats([asking(push), S.working], asks: [push]); d.pass(1); d.m.send(.release, at: d.t); d.pass(0.3)
        check(d.sent.isEmpty, "\(d.sent)"); d.keys(); same(d.label, "Allow")
        d.key(.press); same(d.sent.map(\.0), [push.id]); same(d.sent.map(\.1), [.allow])
    }),

    ("whatever happens while Enter is held, nothing is allowed; only the whole hold on the same request allows it", {
        let a = runs("make a"), b = runs("make b")
        @MainActor func held(_ what: String, sends n: Int = 0, _ f: (Desktop_) -> Void) {
            let d = Desktop_(); d.chats([asking(a), S.working], asks: [a]); d.pass(1); d.keys()
            d.m.send(.key(.press), at: d.t); d.pass(0.6); check(d.m.machine.isArmed)
            f(d); d.m.send(.release, at: d.t); d.pass(0.3)
            check(d.sent.count == n, "\(what): \(d.sent.count)")
            // What was let go for nothing leaves no half a hold behind.
            d.m.send(.release, at: d.t); d.pass(1); check(d.sent.count == n, "\(what): \(d.sent.count)")
        }
        held("nothing", sends: 1) { _ in }
        held("another screen") { d in d.m.change(place: Place(Render.macBook(1147, 745)), at: d.t) }
        held("sleep or lock") { d in d.m.send(.look(.other), at: d.t) }
        held("the keyboard goes") { d in d.m.send(.clickElsewhere, at: d.t) }
        held("the chat goes on") { d in d.chats([S.working]) }
        held("nobody looked at the key") { d in d.t += 0.5; d.now += 0.5 }
        held("an arrow") { d in d.m.send(.key(.down), at: d.t) }
        held("the hook is gone") { d in d.chats([asking(a), S.working], asks: []) }
        held("another request") { d in d.chats([asking(b), S.working], asks: [b]) }
        held("another one and back") { d in d.chats([asking(b), S.working], asks: [a, b]); d.chats([asking(a), S.working], asks: [a, b]) }
        // Down since before the sheet came.
        let d = Desktop_(); d.m.send(.still, at: d.t); d.chats([asking(a), S.working], asks: [a]); d.pass(1); d.keys()
        for _ in 0 ..< 20 { d.m.send(.still, at: d.t); d.pass(0.05) }
        d.m.send(.release, at: d.t); d.pass(0.2); check(d.sent.isEmpty)
    }),
    ("a huge question holds nothing up: it is for Claude, and the longest one that is shown costs little", {
        let word = "earth under the wall "
        @MainActor func one(_ n: Int) -> Ask { S.plate(["questions": [S.asked("Which bed?", [S.option("South", String(repeating: word, count: n)), S.option("North", "Shade")])]]) }
        check(one(5000).can == .nothing); let a = one(900); check(a.can != .nothing)
        let d = Desktop_(), from = Date(); d.chats([S.chat(S.question, asks: a), S.working], asks: [a]); d.pass(1)
        check(d.m.machine.isUnread && Date().timeIntervalSince(from) < 3, "\(Date().timeIntervalSince(from)) s for one second")
        // A command of nearly ten thousand lines, also where the screen is so low that all of the question is scrolled.
        for height in [982.0, 300] {
            let a = runs(String(repeating: "a\n", count: 9_900)), d = Desktop_(), from = Date()
            d.m.change(place: Place(Render.macBook(1512, height)), at: d.t)
            d.chats([asking(a), S.working], asks: [a]); d.pass(1)
            check(d.m.machine.isUnread && Date().timeIntervalSince(from) < 3, "\(height): \(Date().timeIntervalSince(from)) s for one second")
        }
    }),

    // MARK: questions
    ("a question: the recommended answer has the bar, the label goes back as it came", {
        let d = Desktop_()
        d.chats([asking(S.beds, S.question), S.working], asks: [S.beds])
        check(d.says.contains("The south wall") && d.says.contains("Recommended") && !d.says.contains { $0.contains("(Recommended)") }, "\(d.says)")
        d.keys()
        same(d.label, "The south wall")
        d.key(.press)
        same(d.sent.map(\.1), [.answers(["The south wall (Recommended)"])])
        d.pass(1)
        same(d.own, nil)
    }),
    ("two questions, one after the other, sent together; Left and Right go between them, Space ticks", {
        let d = Desktop_()
        d.chats([asking(S.two, S.question), S.working], asks: [S.two])
        d.keys()
        check(d.says.contains("1 of 2") && d.says.contains("What goes in between?"))
        d.key(.down, .press)
        check(d.sent.isEmpty && d.says.contains("2 of 2") && d.says.contains("Oak boards"), "\(d.says)")
        same(d.label, "Lavender")
        d.key(.left)
        check(d.says.contains("1 of 2") && d.own != nil)
        same(d.label, "Oak boards")
        d.key(.escape); check(d.own != nil)
        d.key(.right)
        // Nothing ticked: nothing sent.
        same(d.foot, "Space ticks it")
        d.key(.press)
        check(d.sent.isEmpty && d.own != nil)
        d.key(.down); d.space()                                          // Thyme
        d.key(.down); d.space(); d.space()                               // Strawberries on and off
        d.key(.down); d.space()                                          // Marigolds
        same(rows(d.m.words!.page).map(\.isTicked), [false, true, false, true, false])
        same(d.foot, "Space ticks it, hold Enter to answer")
        d.key(.press)
        same(d.sent.map(\.1), [.answers(["Oak boards", "Thyme, Marigolds"])])
    }),
    ("own words answer a question, also beside what is ticked", {
        let d = Desktop_()
        d.chats([asking(S.two, S.question), S.working], asks: [S.two])
        d.keys(); d.key(.down, .down, .down)
        same(d.label, "Say something else")
        same(d.m.machine.typing, "c:beds:q0:f")
        d.write("  Willow, woven ")
        d.key(.press)
        check(d.sent.isEmpty && d.says.contains("What goes in between?"))
        same(d.m.machine.typing, nil)
        d.space(); d.key(.down, .down, .down, .down)
        d.write("Sage")
        d.key(.press)
        same(d.sent.map(\.1), [.answers(["Willow, woven", "Lavender, Sage"])])
    }),

    // MARK: words
    ("words back: writing alone begins them, Return sends, an empty one sends nothing, Escape keeps the words", {
        let d = Desktop_()
        d.chats([ended(), S.working], replies: ["trains"])
        // The keyboard never comes by itself, only Return is caught: a letter is meant for the app in front, and gives that up, too.
        d.keys(); check(d.m.machine.hasReturn && !d.m.machine.hasKeys)
        d.m.send(.typesElsewhere, at: d.t); d.m.send(.type("x"), at: d.t); d.pass(0.1)
        check(!d.m.machine.hasReturn && !d.m.machine.hasKeys && d.m.machine.drafts.isEmpty)
        // The pointer lies on it, and the user goes on writing there: Return there must never send it from here.
        d.m.send(.enterSheet, at: d.t); d.m.send(.move("a:1:t"), at: d.t); d.pass(0.7)
        same(d.m.machine.sheet, .whole)
        d.keys(); check(d.m.machine.hasReturn && !d.m.machine.hasKeys)
        d.m.send(.type("x"), at: d.t); d.pass(0.1)
        check(!d.m.machine.hasKeys && d.m.machine.drafts.isEmpty); same(d.m.machine.typing, nil)
        // A click is. Then the arrows pass the field by.
        d.click("a:1:t"); check(d.m.machine.hasKeys); same(d.m.machine.typing, nil)
        d.key(.down, .down); same(d.m.machine.typing, nil)
        d.m.send(.type(""), at: d.t); d.pass(0.1)
        same(d.m.machine.typing, "a:1:f")
        same(d.bar, "Enter sends it")
        d.key(.press)
        check(d.replied.isEmpty && d.m.machine.stack.count == 1, "Return in a field takes nothing away")
        d.key(.escape)
        d.m.send(.type("B"), at: d.t); d.pass(0.1)
        same(d.m.field?.words, "B")
        d.write("Book the seat")
        // While somebody writes, neither the pointer nor its leaving changes anything.
        d.m.send(.move("a:1:f"), at: d.t); d.m.send(.enter, at: d.t); d.m.send(.leave, at: d.t); d.pass(1)
        same(d.m.machine.typing, "a:1:f")
        d.key(.escape)
        check(d.m.machine.typing == nil && d.m.machine.sheet == .whole)
        same(rows(d.m.words!.page).last?.draft, "Book the seat")
        d.m.send(.type(""), at: d.t); d.pass(0.1)
        same(d.m.machine.typing, "a:1:f")
        d.m.send(.key(.press), at: d.t); d.pass(0.1); d.m.send(.release, at: d.t); d.pass(0.1)
        same(d.replied.map(\.0), ["trains"]); same(d.replied.map(\.1), ["Book the seat"])
        check(d.says.contains("You said: Book the seat"), "\(d.says)")
        // Kept until it is known that they arrived.
        check(d.m.machine.drafts.count == 1)
        d.m.sent("trains", request: nil, words: "Book the seat", ok: true, at: d.t)
        check(d.m.machine.drafts.isEmpty)
        d.pass(1)
        check(d.m.machine.sheet == nil, "it was answered, so it does not wait any more")
    }),
    ("words that did not arrive: the reply stays, says so, and shows the way", {
        let d = Desktop_()
        d.chats([ended(), S.working], replies: ["trains"])
        d.m.send(.enterSheet, at: d.t); d.pass(0.7); d.click("a:1:t"); d.m.send(.type("B"), at: d.t); d.pass(0.1)
        d.write("Book the seat")
        d.m.send(.key(.press), at: d.t); d.pass(0.1); d.m.send(.release, at: d.t); d.pass(0.1)
        d.m.sent("trains", request: nil, words: "Book the seat", ok: false, at: d.t); d.pass(5)
        check(d.m.machine.sheet == .whole && d.says.contains("Your words did not reach the chat."), "\(d.says)")
        d.m.send(.move("a:1:o"), at: d.t); d.m.tap("a:1:o", at: d.t); d.pass(0.1)
        same(d.copied, ["Book the seat"]); same(d.went, ["claude://code/continue?session=local_trains"])
        d.m.send(.went(true), at: d.t); d.pass(0.1)
        same(d.m.machine.sheet, nil)
    }),
    ("a chat without its hook gets the words on the clipboard, and that is said before", {
        let d = Desktop_()
        d.chats([ended(), S.working])
        d.m.send(.enterSheet, at: d.t); d.pass(0.7); d.click("a:1:t"); d.m.send(.type("B"), at: d.t); d.pass(0.1)
        same(d.bar, "Enter copies it and opens Claude")
        d.write("Book it"); d.key(.press)
        same(d.copied, ["Book it"]); same(d.went, ["claude://code/continue?session=local_trains"])
        check(d.replied.isEmpty)
        d.m.send(.went(false), at: d.t); d.pass(0.1)
        check(d.m.machine.stack.count == 1, "nothing opened, so it stays")
        var c = ended(S.short, 50)
        c.openURL = nil
        c.lastMessage?.text = "Other trains."
        // He still has the first words open, so they stay; what the chat said since follows in the same line, and words from here would answer something else.
        d.chats([c, S.working]); check(d.m.arrived.count == 1 && !d.says.contains("Other trains.") && !d.says.contains("Say something back"))
        d.m.send(.leave, at: d.t); d.m.send(.clickElsewhere, at: d.t); d.pass(0.5); same(d.m.arrived.map(\.text), ["Other trains."])
        d.m.send(.enterSheet, at: d.t); d.pass(0.7); d.click("a:1:t"); check(d.says.contains("Other trains.") && !d.says.contains("Say something back"), "words that cannot go anywhere")
        d.chats([S.working]); check(d.m.arrived.count == 1 && !d.says.contains("Say something back"))
    }),
    ("words that went to Claude on the clipboard are gone here as soon as it is there: the next line of the chat has an empty field and goes after its time", {
        let d = Desktop_(), draft = Field.reply("trains", address: nil).draft
        d.chats([ended(), S.working])
        d.m.send(.enterSheet, at: d.t); d.pass(0.7); d.click("a:1:t"); d.m.send(.type("B"), at: d.t); d.pass(0.1); d.write("Book it"); d.key(.press)
        same(d.copied, ["Book it"]); same(d.m.machine.drafts[draft], "Book it")
        // Nothing opened: he can try again.
        d.m.send(.went(false), at: d.t); d.pass(0.1); same(d.m.machine.drafts[draft], "Book it")
        d.click("a:1:t"); d.m.send(.type("!"), at: d.t); d.pass(0.1); d.key(.press); same(d.copied, ["Book it", "Book it!"])
        d.m.send(.went(true), at: d.t); d.pass(1); same(d.m.machine.drafts[draft], nil); same(d.lines, [])
        d.m.send(.leave, at: d.t); d.m.send(.clickElsewhere, at: d.t)
        d.chats([finishes("Trains", d.t, "Other trains."), S.working]); d.pass(1); same(d.m.arrived.count, 1); d.pass(12); same(d.lines, [])
    }),
    ("a line with words that were never sent stays when its chat's other news is told once more", {
        let d = Desktop_()
        d.chats([finishes("Kiln", 1)]); d.m.send(.enterSheet, at: d.t); d.pass(0.7); d.click("a:1:t"); d.m.send(.type("B"), at: d.t); d.pass(0.1); d.write("Brick by brick")
        d.m.send(.leave, at: d.t); d.m.send(.clickElsewhere, at: d.t); d.pass(1); same(d.lines, ["Kiln"])
        d.leaves(200); d.chats(["Kiln", "Loom", "Orrery", "Garden", "Kite", "Lamp"].enumerated().map { finishes($1, $0 == 0 ? 1 : d.t + Double($0)) }); d.pass(20); d.isBack()
        check(d.lines.contains("Kiln") && d.lines.contains("Meanwhile"), "\(d.lines)"); same(d.lines.count, 5)
    }),
    ("words for one request never go to the next", {
        let d = Desktop_()
        d.chats([asking(S.runs), S.working], asks: [S.runs])
        d.keys(); d.key(.down, .down)
        d.write("keep the moons")
        let next = S.ask("orrery", "Bash", ["command": "make moons"], folder: "/work/orrery")
        d.chats([asking(next), S.working], asks: [next])
        same(d.m.machine.typing, nil)
        d.m.send(.key(.press), at: d.t); d.pass(0.6); d.m.send(.release, at: d.t); d.pass(0.7)
        check(d.sent.isEmpty)
        check(!d.says.contains("keep the moons"))
    }),
    // MARK: what others tell
    ("a notice is told only when it stands there", {
        let d = Desktop_(), n = Desk.Notice(id: UUID(), title: "Backup failed", text: "The disk is full.")
        d.m.canShow = false
        d.m.add(n, at: d.t); d.pass(0.5)
        check(d.shown.isEmpty)
        d.m.drop(n.id, at: d.t)
        d.m.canShow = true; d.m.refresh(at: d.t); d.pass(2)
        check(!d.m.machine.isOpen && d.shown.isEmpty, "somebody else told it already")
        let a = Desk.Notice(id: UUID(), title: "Backup failed", text: "The disk is full."), b = Desk.Notice(id: UUID(), title: "Backup failed", text: "The disk is full."), c = Desk.Notice(id: UUID(), title: "Login lost", text: "")
        d.m.add(a, at: d.t); d.pass(0.6)
        same(d.shown, [a.id])
        same(d.m.machine.sheet, .line); same(d.m.arrived.count, 1)
        // The same again is one, and its sender hears it, too; another one stands beside it.
        d.m.add(b, at: d.t); d.m.add(c, at: d.t); d.pass(0.6)
        same(Set(d.shown), [a.id, b.id, c.id])
        same(d.m.arrived.count, 2)
        d.m.drop(a.id, at: d.t)
        same(d.m.notices.count, 2)
        // It stays until it was taken away.
        d.pass(60)
        same(d.m.arrived.count, 2)
        d.keys()
        d.key(.press); d.pass(1)
        check(!d.m.machine.isOpen && d.m.notices.isEmpty)
    }),
    ("words back to one chat never reach another: it goes on while they are written, and three more finish", {
        for how in 0 ..< 4 {
            let one = ended(S.short, 5), two = ended(S.frost, 9), d = Desktop_()
            d.chats([one, two, S.working], replies: [one.id, two.id]); d.pass(1)
            let first = d.m.arrived[0], other = d.m.arrived[1]
            d.m.send(.enterSheet, at: d.t); d.pass(0.5); d.click(first.key + ":t")
            for c in ["D", "e", "l"] { d.m.send(.type(c), at: d.t); d.pass(0.05) }
            same(d.m.field?.words, "Del")
            func more(_ i: Int) -> Chat { var c = S.chat("late\(i)", "Late \(i)", .done, 0, last: "Done with \(i)."); (c.since, c.opens) = (S.clock.now + 20 + Double(i), Opens(now: true, because: "", at: S.clock.now + 20 + Double(i))); return c }
            var gone = first.chat == one.id ? one : two
            let stays = first.chat == one.id ? two : one
            switch how {
            // Read in Claude; it works again; it is closed; and only its end is marked as read.
            case 0: gone.state = .working; gone.opens.now = false; d.chats([gone, stays, S.working] + (0 ..< 3).map(more), replies: [two.id, one.id])
            case 1: d.chats([stays, S.working] + (0 ..< 3).map(more), replies: [stays.id])
            case 2: d.m.dismiss?(first.replies); d.pass(0.1)
            // It said something new, which is another line.
            default: gone.lastMessage = S.chat("x", "x", .done, 0, last: "And another thing.").lastMessage; gone.since = S.clock.now + 30; gone.opens.at = S.clock.now + 30; d.chats([gone, stays, S.working], replies: [stays.id, gone.id])
            }
            for c in ["e", "t", "e", " ", "i", "t"] { check(d.m.machine.takes(nil, c), "\(how) \(c)"); d.m.send(.type(c), at: d.t); d.pass(0.05) }
            check(d.says.contains("Not sent: the chat went on or has ended."), "\(how): \(d.says)")
            same(d.m.machine.reply, first.key); same(d.m.machine.typing, nil)
            // A short Return and a held one, and the pointer that trembles.
            d.m.send(.key(.press), at: d.t); d.pass(0.05); d.m.send(.release, at: d.t); d.pass(0.2)
            d.m.send(.move(other.key + ":t"), at: d.t); d.key(.press)
            check(d.replied.isEmpty && d.went.isEmpty && d.m.machine.stack.contains(first.key) && d.m.machine.stack.contains(other.key), "\(how): \(d.replied)")
            same(d.m.machine.reply, first.key)
            d.pass(2.2)
            // Afterwards letters belong to the app in front again, and the words can still be taken along.
            check(!d.m.machine.takes(nil, "a"), "\(how)")
            check(d.m.machine.stack.contains(first.key) && d.m.machine.reply == first.key, "\(how)")
            d.click(first.key + ":o")
            same(d.copied, ["Del"]); same(d.went, [(first.chat == one.id ? one : two).openURL!])
        }
    }),
    ("somebody reads with the arrows and the chat goes on: the next key does not reach the app in front", {
        let one = ended(S.short, 5), d = Desktop_()
        d.chats([one, S.working]); d.pass(1); d.m.send(.enterSheet, at: d.t); d.pass(0.5); d.click(d.m.machine.stack[0] + ":t"); d.key(.down)
        d.m.dismiss?(d.m.arrived[0].replies); d.pass(0.3)
        check(d.m.machine.hasKeys && d.m.machine.takes(nil, "a") && d.m.machine.stack.count == 1)
        d.pass(2)
        check(!d.m.machine.isOpen)
    }),
    ("in the hub, too: a chat goes on or an idea is gone while somebody writes about it", {
        let d = Desktop_([S.finished, S.working], replies: [S.finished.id])
        d.m.send(.shortcut, at: d.t); d.pass(1); d.m.unfold("c:" + S.finished.id, at: d.t); d.t += 1; d.now += 1
        d.m.setBar("c:\(S.finished.id):f"); d.key(.press); d.write("And the rest")
        var c = S.finished; c.state = .working
        d.chats([c, S.working]); d.key(.press); d.m.send(.type("a"), at: d.t); d.pass(0.1)
        check(d.m.machine.takes(nil, "b") && d.m.machine.sheet == .hub && d.replied.isEmpty && d.sent.isEmpty && d.says.contains("Your words did not reach the chat."), "\(d.says)")
        same(d.m.words?.page.rows.first { $0.note == "with your words on the clipboard" }?.stop.act, .carry("And the rest", to: c.openURL!))
        let e = Desktop_(), idea = S.state(chats: []).ideas.items.first { $0.state == .ready || $0.state == .next }!
        e.m.send(.shortcut, at: e.t); e.pass(1); e.m.unfold("i:" + idea.id, at: e.t); e.t += 1; e.now += 1
        e.m.setBar("i:\(idea.id):f"); e.key(.press); e.write("in green")
        same(e.m.machine.typing, "i:\(idea.id):f")
        var s = e.m.state!; s.ideas.items.removeAll { $0.id == idea.id }
        e.m.state = s; e.m.refresh(at: e.t); e.key(.press); e.m.send(.type("a"), at: e.t); e.pass(0.1)
        check(e.m.machine.takes(nil, "b") && e.went.isEmpty, "\(e.m.machine.typing ?? "-") \(e.m.machine.lost as Any) \(e.went) \(e.m.machine.drafts)")
        // The words are where a new idea is said, and it says so.
        same(e.m.machine.drafts["idea"], "in green")
        check(e.says.contains("Nothing can be added to that idea now. Your words are here."), "\(e.says)")
    }),
    ("the countdown ends under the keys: its sheet stays until nobody has pressed one", {
        let d = Desktop_(); var s = d.m.state!
        s.autopilot.countdown = S.count(60)
        d.m.state = s; d.m.refresh(at: d.t); d.m.send(.shortcut, at: d.t); d.pass(1); d.key(.down)
        same(d.m.machine.sheet, .clock)
        s.autopilot.countdown = nil; d.m.state = s; d.m.refresh(at: d.t); d.pass(0.5); d.key(.press)
        check(d.m.machine.sheet == .clock && d.m.machine.hasKeys && d.went.isEmpty)
        d.pass(2.1); check(!d.m.machine.isOpen)
    }),
    ("a notice while the hub is open stands in the hub", {
        let d = Desktop_(), n = Desk.Notice(id: UUID(), title: "Backup failed", text: "The disk is full.")
        d.m.send(.shortcut, at: d.t); d.pass(1)
        d.m.add(n, at: d.t); d.pass(0.4)
        same(d.shown, [n.id])
        check(d.says.contains("Backup failed"))
        d.key(.escape); d.pass(2)
        check(!d.m.machine.isOpen && d.m.notices.count == 1, "it was seen, and still stands in the hub")
    }),
]
