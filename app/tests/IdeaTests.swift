import AppKit
@testable import HubCore

private typealias S = Scenes

/// The whole way from the keys to the file: an invented home folder with a list, the real watcher and writer, and the model. What
/// would be opened is only noted.
@MainActor final class Shed {
    let home = "/tmp/nh-" + String(UUID().uuidString.prefix(8)).lowercased()
    let m: Model
    private(set) var watch: Watch!
    private(set) var opened: [String] = []
    /// Whether the Claude app takes an address.
    var opens = true
    private let began = CACurrentMediaTime()
    /// Time that only the model saw pass.
    private var skipped = 0.0
    nonisolated static let list = """
    # My list

    ## Garden
    - [ ] A kite for little wind. One sail, light and quiet. @/work/garden
      > 2026-12-20 09:30: a kite, a red one
    - [ ] A clock without hands. The hour is a shadow. @/work/garden
    - [ ] Bread for one week. One dough on Sunday. @/work/garden
    - [x] The fence @/work/garden

    ## Ideas
    - [ ] A shelf that turns #rough #hold
    - [ ] The paper boat, but big #rough #hold @/work/garden
      > 2026-12-21 10:00: the paper boat, but big

    """

    init(_ list: String = Shed.list, writes: Bool = true, autopilot: String? = nil, cleaner: Watch.Helper = .nobody) {
        m = Model(place: Place(Render.macBook), material: .blend, clock: { Clock(now: Date()) })
        m.home = home
        m.canShow = false
        try! FileManager.default.createDirectory(atPath: home + "/.claude/autopilot", withIntermediateDirectories: true)
        write(list)
        watch = Watch(home: home, socket: home + "/ask.sock", writes: writes, autopilot: autopilot, cleaner: cleaner) { [weak self] e in
            guard case let .news(n) = e else { return }
            DispatchQueue.main.async { guard let self else { return }; self.m.take(n); self.m.refresh(at: self.now) }
        }
        watch.serve(m) { [weak self] in self?.now ?? 0 }
        m.go = { [weak self] a in DispatchQueue.main.async { guard let self else { return }; self.opened.append(a); self.m.send(.went(self.opens), at: self.now) } }
        watch.start()
        turn(5) { self.m.state != nil }
    }
    deinit {
        watch.stop()
        // At once out of the way: the stand-in for autopilot may still be writing there.
        rename(home, home + "-over")
        try? FileManager.default.removeItem(atPath: home + "-over")
    }

    var now: Double { CACurrentMediaTime() - began + skipped }
    var file: String { home + "/.claude/autopilot/queue.md" }
    var list: String { (try? String(contentsOfFile: file, encoding: .utf8)) ?? "" }
    func write(_ s: String) { try! s.write(toFile: file, atomically: true, encoding: .utf8) }

    /// Lets the app live, with its pictures, until this is so.
    @discardableResult func live(_ most: Double = 5, until ok: () -> Bool) -> Bool {
        let end = Date() + most
        while Date() < end { turn(0.01); m.run(to: now); if ok() { return true } }
        return ok()
    }
    /// Opens the hub and waits until keys count.
    func open() { if m.machine.isOpen { m.send(.shortcut, at: now) }; m.send(.shortcut, at: now); rest() }
    func rest() { pass(0.6) }
    func pass(_ s: Double) { skipped += s; m.run(to: now); turn(0.01) }
    /// Return, down and up again.
    func tap() { m.send(.key(.press), at: now); m.send(.release, at: now) }
    func press(_ keys: Key...) { for k in keys { m.send(.key(k), at: now); if k == .press { m.send(.release, at: now) }; rest() } }
    func leaveField() { if m.machine.typing != nil { press(.escape) } }
    func say(_ words: String) { m.send(.wrote(words), at: now); press(.press) }
    /// Sets the bar on a row, as the pointer would.
    func bar(_ key: String, line: Int = #line) { m.setBar(key); same(m.machine.bar, key, line: line) }
    var page: Page { m.words!.page }
    func idea(_ title: String) -> Idea? { m.shows?.ideas.items.first { Words.title($0).hasPrefix(title) } }
    func item(_ title: String) -> String { "i:" + (idea(title)?.id ?? "?") }
    func rows(_ title: String) -> [Row] { page.rows.filter { $0.stop.item == item(title) } }
    func note(_ title: String) -> String? { page.right.first { $0.key == item(title) }.flatMap { if case let .name(_, n, _, _, _, _) = $0.parts[0] { n } else { nil } } }
    var titles: [String] { m.shows?.ideas.items.map { Words.title($0) } ?? [] }
    var isAtRest: Bool { m.state?.ideas.items.map(\.title).sorted() == m.shows?.ideas.items.map(\.title).sorted() }
}

@MainActor let ideaTests: [Test] = [
    ("a new idea stands there at once, goes into the list word for word, and stays in its place", {
        let s = Shed()
        s.open()
        s.bar("new:f")
        s.press(.press)
        same(s.m.machine.typing, "new:f")
        let words = "a bench   for two, #hold it like @/work\nso that nobody sits alone"
        s.m.send(.wrote(words), at: s.now)
        s.tap()
        // Before anything was written.
        check(!s.list.contains("a bench"))
        same(s.idea("A bench")?.words.map(\.text), [words]); same(s.note("A bench"), "rough")
        same(s.m.machine.drafts["idea"], nil); same(s.m.machine.typing, nil)
        let item = s.item("A bench"), n = s.titles.firstIndex { $0.hasPrefix("A bench") }
        check(s.live { s.list.contains("a bench") && s.m.state!.ideas.items.count == 6 }, s.list)
        check(s.list.contains(": a bench   for two, #hold it like @/work\n  > so that nobody sits alone\n"), s.list)
        check(s.list.contains("#rough #hold"), "nothing may start it")
        s.rest()
        same(s.item("A bench"), item); same(s.titles.firstIndex { $0.hasPrefix("A bench") }, n); same(s.titles.count { $0.hasPrefix("A bench") }, 1)
        // A cleaner version comes: the text is another one, the line is the same.
        let before = s.m.stage.linesNow[item + ":t"]!.at
        s.write(s.list.split(separator: "\n", omittingEmptySubsequences: false).map { $0.hasPrefix("- [ ] a bench") || $0.hasPrefix("- [ ] A bench") ? "- [ ] A bench for two. Wide enough that nobody sits alone. #rough #hold" : String($0) }.joined(separator: "\n"))
        check(s.live { s.idea("A bench")?.text != nil }, "\(s.titles)")
        same(s.item("A bench"), item)
        same(s.m.stage.linesNow[item + ":t"]?.at, before)
    }),
    ("more words about an idea; a draft stays when the sheet closes", {
        let s = Shed()
        s.open()
        s.bar(s.item("A kite") + ":t"); s.press(.press)
        same(s.rows("A kite").map(\.label), ["Work on it with me", "Say more about it"])
        check(text(s.page).contains("“a kite, a red one”") && text(s.page).contains("One sail, light and quiet."))
        s.press(.down)
        same(s.m.machine.typing, s.item("A kite") + ":f")
        s.m.send(.wrote("no, a white"), at: s.now)
        s.open(); s.bar(s.item("A kite") + ":t"); s.press(.press, .down)
        same(s.m.field?.words, "no, a white")
        s.say("no, a white one")
        check(text(s.page).contains("“no, a white one”"), "at once")
        check(s.live { s.list.contains(": no, a white one\n") }, s.list)
        let lines = s.list.components(separatedBy: "\n"), i = lines.firstIndex { $0.contains("a red one") }!
        check(lines[i + 1].hasPrefix("  > ") && lines[i + 1].hasSuffix(": no, a white one"), lines[i + 1])
        // One that has no words but its title asks for them first.
        s.bar(s.item("A shelf") + ":t"); s.press(.press)
        check(text(s.page).contains("Only a title so far. Say what you mean by it."))
        same(s.rows("A shelf").map(\.label), ["Say more about it", "Work on it with me"])
        same(s.m.machine.typing, s.item("A shelf") + ":f")
        s.say("it turns with the sun")
        check(text(s.page).contains("it turns with the sun") && !text(s.page).contains("Only a title so far. Say what you mean by it."), "the words as they were said are the text")
        check(s.live { s.list.contains(": it turns with the sun") })
    }),
    ("Option with an arrow moves an idea among its kind, and the bar goes with it", {
        let s = Shed()
        s.open()
        let kite = s.item("A kite"), was = s.titles
        s.bar(kite + ":t")
        s.m.send(.key(.lower), at: s.now); s.m.send(.key(.lower), at: s.now); s.m.send(.key(.lower), at: s.now)
        same(s.titles.prefix(3).map { $0 }, ["A clock without hands", "Bread for one week", "A kite for little wind"])
        // On its way the bar lies on its line in every picture, at full strength.
        var isOn = true
        s.live(0.3) { let l = s.m.stage.linesNow[kite + ":t"]!, b = s.m.stage.moment; if abs(l.at.y - 2 - b.bar.minY) > 0.5 || b.barAlpha != 1 { isOn = false }; return false }
        check(isOn, "the bar left its line")
        check(s.live { s.list.range(of: "Bread")!.lowerBound < s.list.range(of: "A kite")!.lowerBound }, s.list)
        // Its words went with it.
        check(s.list.contains("@/work/garden\n  > 2026-12-20 09:30: a kite, a red one\n- [x] The fence"), s.list)
        s.m.send(.key(.raise), at: s.now); s.m.send(.key(.raise), at: s.now); s.m.send(.key(.raise), at: s.now)
        same(s.titles, was); same(s.m.machine.bar, kite + ":t")
        s.live(1) { false }
        same(s.titles, was); same(s.list, Shed.list)
        // Rough ones move among themselves, not over ready ones.
        s.bar(s.item("A shelf") + ":t"); s.press(.raise)
        same(s.titles, was)
        s.press(.lower)
        same(s.titles.suffix(2).map { $0 }, ["The paper boat, but big", "A shelf that turns"])
    }),
    ("carried with the pointer: the others make room, outside it goes back, inside it stays", {
        let s = Shed()
        s.open()
        let was = s.titles, key = s.item("Bread") + ":t"
        @MainActor func at(_ title: String, _ dy: CGFloat = 0) -> CGPoint {
            let b = s.m.words!.layout.right.blocks.first { $0.key == s.item(title) }!.frame
            return CGPoint(x: 900, y: s.m.stage.sheetFrame!.minY + Design.Sheet.top + b.minY + 10 + dy)
        }
        s.m.send(.lift(key), at: s.now)
        s.m.carry(to: at("Bread"), at: s.now)
        same(s.titles, was)
        let grabbed = s.m.stage.linesNow[key]!.at
        s.m.carry(to: at("A kite", -15), at: s.now); s.rest()
        same(s.titles.first, "Bread for one week")
        near(s.m.stage.linesNow[key]!.at.y, s.m.words!.layout.right.blocks.first { $0.key == s.item("Bread") }!.frame.minY, 0.01)
        check(grabbed.y > s.m.stage.linesNow[key]!.at.y + 60)
        near(s.m.stage.moment.bar.minY, s.m.stage.linesNow[key]!.at.y - 2, 0.01)
        same(s.list, Shed.list)
        // The pointer leaves the sheet: it stays open, and what is let go there goes back.
        s.m.send(.leave, at: s.now); s.rest()
        check(s.m.machine.isOpen)
        s.m.send(.drop(isInside: false), at: s.now)
        same(s.titles, was)
        s.rest(); s.live(0.5) { false }
        near(s.m.stage.linesNow[key]!.at.y, grabbed.y, 0.01); same(s.list, Shed.list)
        // Escape puts it back, too, and closes nothing.
        s.m.send(.lift(key), at: s.now); s.m.carry(to: at("Bread"), at: s.now); s.m.carry(to: at("A kite", -15), at: s.now)
        s.press(.escape)
        check(s.titles == was && s.m.machine.isOpen && s.m.machine.lifted == nil)
        // Only where it was let go inside, it is written.
        s.m.send(.lift(key), at: s.now); s.m.carry(to: at("Bread"), at: s.now); s.m.carry(to: at("A clock", -15), at: s.now)
        s.m.send(.drop(isInside: true), at: s.now)
        check(s.live { s.list.range(of: "Bread")!.lowerBound < s.list.range(of: "A clock")!.lowerBound }, s.list)
        same(s.titles.prefix(3).map { $0 }, ["A kite for little wind", "Bread for one week", "A clock without hands"])
        // Rows and other lines are not carried.
        for k in ["new:f", "d:yesterday", "?"] { s.m.send(.lift(k), at: s.now); same(s.m.machine.lifted, nil) }
    }),
    ("the list changed meanwhile: the idea goes back, and one quiet line says so once", {
        let s = Shed()
        s.open()
        let kite = s.item("A kite")
        s.bar(kite + ":t")
        s.write(Shed.list + "- [ ] Something new from a session @/work/x\n")
        s.m.send(.key(.lower), at: s.now)
        same(s.titles.first, "A clock without hands")
        let line = "The list changed meanwhile, so it went back to its place."
        check(s.live { text(s.page).contains(line) }, "\(text(s.page))")
        same(s.titles.first, "A kite for little wind")
        check(s.live { s.titles.contains("Something new from a session") })
        check(s.list.range(of: "A kite")!.lowerBound < s.list.range(of: "A clock")!.lowerBound)
        // It stands under the idea it is about, and is gone when the sheet opens again.
        check(s.page.right.first { $0.key == kite }!.parts.contains(.text(line, .second, most: 3, key: "told")))
        s.open()
        check(!text(s.page).contains(line))
        // The new list is known now.
        s.bar(kite + ":t"); s.press(.lower)
        check(s.live { s.list.range(of: "A clock")!.lowerBound < s.list.range(of: "A kite")!.lowerBound }, s.list)
    }),
    ("work on it with me: a new chat with the text, then the idea is the user's until it is given back", {
        for (title, tag) in [("A kite", " @/work/garden"), ("The paper boat", " #rough #hold @/work/garden"), ("A shelf", " #rough #hold")] {
            let s = Shed()
            s.open()
            s.bar(s.item(title) + ":t"); s.press(.press)
            s.leaveField(); s.bar(s.item(title) + ":r0")
            // Claude does not open: nothing happened to the idea.
            s.opens = false
            s.press(.press)
            check(s.live { s.opened.count == 1 }); s.rest()
            same(s.m.scene?.strip.words, "Claude did not open"); same(s.list, Shed.list)
            s.opens = true
            s.open(); s.bar(s.item(title) + ":t"); s.press(.press); s.leaveField(); s.bar(s.item(title) + ":r0"); s.press(.press)
            check(s.live { s.list != Shed.list }, "\(title): \(s.opened)")
            let c = URLComponents(string: s.opened.last ?? "")
            same(c?.scheme, "claude"); same((c?.host ?? "") + (c?.path ?? ""), "code/new")
            check(c?.queryItems?.first { $0.name == "q" }?.value?.contains(title) == true)
            check(s.list.contains(" #hold\(title == "A shelf" ? "" : " @/work")") && !s.list.components(separatedBy: "\n").contains { $0.contains(title) && $0.contains("#rough") }, s.list)
            check(!s.m.machine.isOpen)
            s.open()
            same(s.note(title), "with you in Claude")
            s.bar(s.item(title) + ":t"); s.press(.press)
            same(s.rows(title).map(\.label), ["Give it back"])
            same(s.rows(title).first?.note, "it waits in the list again")
            // It is still known after a new start.
            check(Taken(home: s.home).all.count == 1)
            s.press(.press)
            check(s.live { s.list.contains(title) && s.list.components(separatedBy: "\n").contains { $0.contains(title) && $0.hasSuffix(tag) } }, "\(title): \(s.list)")
            check(s.live { Taken(home: s.home).all.isEmpty })
            same(s.note(title), title == "A kite" ? "ready, said once" : "rough")
        }
    }),
    ("the text for a chat: never less than the clean version, the last words first, and which item to tick", {
        var i = S.kite
        i.item = "A kite for little wind. One sail @/work/garden"
        let t = Brief.text(i)
        check(t.contains(i.title) && t.contains(i.text!) && i.words.allSatisfy { t.contains("\"\($0.text)\"") } && t.contains("queue.md") && t.contains(i.item) && t.contains("Tick it there"), t)
        check(!t.contains("would not fit"))
        // Words for hours: the oldest go, and the text says so.
        i.words = (1 ... 400).map { Idea.Words(at: "2026-12-20 09:30", text: "word \($0) of a long talk about wind") }
        let long = Brief.text(i)
        check(long.count <= Brief.most && long.contains(i.text!) && long.contains("word 400 of") && !long.contains("word 1 of") && long.contains("older parts of them that would not fit here"), "\(long.count)")
        // One part alone that is too long.
        i.words = [Idea.Words(at: nil, text: String(repeating: "wind ", count: 4000))]
        check(Brief.text(i).contains("1 older part of them") && Brief.text(i).count <= Brief.most)
        // The clean version is never cut.
        i.text = String(repeating: "A sail. ", count: 2000)
        check(Brief.text(i).contains(plain(i.text!)[0]) && Brief.text(i).contains("Tick it there"))
        i.folder = "~/work/a & b"
        let c = URLComponents(string: Brief.address(i, home: "/home/x"))
        same(c?.queryItems?.last?.value, "/home/x/work/a & b"); same(c?.queryItems?.first?.value, Brief.text(i))
    }),
    ("words that are safe but not in the list yet: said once, and they are never in it twice", {
        let s = Shed(Shed.list + "<!-- a comment that somebody is still writing\n")
        s.open()
        s.bar("new:f"); s.press(.press)
        s.say("a lamp from paper")
        check(s.live { s.note("A lamp") == "kept, not in the list yet" }, "\(text(s.page))")
        check(text(s.page).contains("Your words are safe. They go into the list as soon as it can be written.") && !s.list.contains("lamp"))
        same(s.m.machine.drafts["idea"], nil)
        s.open()
        check(!text(s.page).contains { $0.hasPrefix("Your words are safe") } && s.note("A lamp") == "kept, not in the list yet")
        // Somebody closes the comment and leaves the list alone for a while.
        s.write(Shed.list)
        try FileManager.default.setAttributes([.modificationDate: Date() - 60], ofItemAtPath: s.file)
        check(s.live { s.list.contains(": a lamp from paper\n") }, s.list)
        check(s.live { s.note("A lamp") == "rough" })
        same(s.titles.count { $0 == "A lamp from paper" }, 1)
    }),
    ("words that the list refuses come back into their field", {
        let s = Shed(writes: false)
        s.open()
        s.bar("new:f"); s.press(.press)
        s.say("a lamp from paper")
        check(s.live { s.m.machine.drafts["idea"] == "a lamp from paper" })
        check(text(s.page).contains("Not in the list yet: this one only looks. Your words are still in the field.") && s.idea("A lamp") == nil)
        same(s.list, Shed.list)
        same(try FileManager.default.contentsOfDirectory(atPath: s.home + "/.claude/autopilot"), ["queue.md"])
    }),
    ("words that went missing: one line, and the user decides", {
        let s = Shed()
        try s.writeOld("a lantern for the path", about: "A kite for little wind")
        check(s.live { s.m.state!.ideas.missing.count == 1 }, "\(s.m.state!.problems)")
        s.open()
        let m = s.m.shows!.ideas.missing[0], item = "m:\(m.n)"
        check(text(s.page).contains("Something you said is missing in the list") && !text(s.page).contains { $0.contains("something you said") })
        check(!s.page.rows.contains { $0.stop.item == item })
        s.bar(item + ":t"); s.press(.press)
        check(text(s.page).contains("“a lantern for the path”"))
        same(s.page.rows.filter { $0.stop.item == item }.map(\.label), ["Put it back", "Let it go"])
        s.press(.press)
        check(!text(s.page).contains("Something you said is missing in the list"), "at once")
        check(s.live { s.list.contains(": a lantern for the path\n") }, s.list)
        // Gone again. Now the user lets it go.
        s.write(Shed.list)
        try s.age()
        check(s.live { s.m.state!.ideas.missing.count == 1 && s.m.state!.ideas.missing[0].again }, "\(s.m.state!.ideas.missing)")
        s.open(); s.bar(item + ":t"); s.press(.press)
        s.bar(item + ":r1"); s.press(.press)
        s.live(1.5) { false }
        check(s.m.state!.ideas.missing.isEmpty && s.list == Shed.list, s.list)
    }),
    ("a cleaner version takes the place of the words: the open idea, its draft and its hold stay", {
        let s = Shed(), words = "um a bench for two, no, for three"
        s.open(); s.bar("new:f"); s.press(.press); s.say(words)
        check(s.live { s.list.contains(words) && s.isAtRest }, s.list)
        let item = s.item("Um a bench")
        s.leaveField(); s.bar(item + ":t"); s.press(.press); s.bar(item + ":f")
        if s.m.machine.typing == nil { s.press(.press) }
        s.m.send(.wrote("with a ro"), at: s.now)
        same(s.m.machine.typing, item + ":f")
        // The core's own cleaner, twenty seconds later on its clock.
        let cleaner = s.cleaner(["title": "Bench for three", "text": "A bench for three."])
        cleaner.step(); cleaner.step(now: Date() + 21)
        same(cleaner.problem, nil)
        let line = s.m.stage.linesNow[item + ":t"]!.at
        check(s.live { s.idea("Bench for three") != nil }, "\(s.titles)")
        same(s.item("Bench"), item); same(s.m.machine.open, item); same(s.m.machine.typing, item + ":f"); same(s.m.field?.words, "with a ro")
        same(s.m.stage.linesNow[item + ":t"]?.at, line)
        check(text(s.page).contains("A bench for three.") && text(s.page).contains("“\(words)”"))
        // The words go to it, whatever it is called now.
        s.say("with a roof")
        check(s.live { s.list.contains(": with a roof") }, s.list)
        // It is with the user, and is cleaned once more.
        s.leaveField(); s.bar(item + ":t"); if s.m.machine.open != item { s.press(.press) }
        guard let row = s.rows("Bench").first(where: { $0.label == "Work on it with me" }) else { return check(false, "\(s.rows("Bench").map(\.label))") }
        s.bar(row.stop.key); s.press(.press)
        check(s.live { s.list.contains("#hold") && s.opened.count == 1 && s.isAtRest }, s.list)
        s.pass(2); s.open()
        s.answer(["title": "Bench with a roof", "text": "For three."])
        cleaner.step(); cleaner.step(now: Date() + 80)
        check(s.live { s.idea("Bench with a roof") != nil }, "\(s.titles)")
        same(s.note("Bench"), "with you in Claude"); same(s.item("Bench"), item)
        s.bar(item + ":t"); if s.m.machine.open != item { s.press(.press) }
        same(s.rows("Bench").map(\.label), ["Give it back"])
        s.bar(s.rows("Bench")[0].stop.key); s.press(.press)
        check(s.live { s.note("Bench") == "rough" && s.list.contains("Bench with a roof. For three. #rough #hold") }, s.list)
    }),
    ("the app runs the cleaner itself, once, and while the screens sleep only for an autopilot that is on", {
        let s = Shed(cleaner: .standIn(Shed.claude))
        func autopilot(_ on: Bool) { try! JSONSerialization.data(withJSONObject: ["enabled": on, "status": "idle"]).write(to: URL(fileURLWithPath: s.home + "/.claude/autopilot/state.json")) }
        autopilot(false)
        s.open(); s.bar("new:f"); s.press(.press); s.say("a lamp of paper, very quiet")
        check(s.live { s.list.contains("a lamp of paper") })
        // Waking up starts no second one.
        s.watch.start(); turn(0.2); s.watch.stop(); turn(0.2); s.watch.start(); turn(0.2); s.watch.stop()
        turn(0.2); same(s.watch.cleaners, 1)
        turn(32); same(s.asked.count, 0)
        s.watch.start(); autopilot(true); check(s.live { s.m.state?.autopilot.enabled == true }); s.watch.stop()
        let end = Date() + 40
        while Date() < end, !s.list.contains("A lamp of paper. A lamp") { turn(0.2) }
        check(s.list.contains("- [ ] A lamp of paper. A lamp of paper, very quiet. #rough #hold\n"), s.list)
        same(s.idea("A lamp")?.text, nil)
        s.watch.start()
        check(s.live { s.idea("A lamp")?.text == "A lamp of paper, very quiet." }, "\(s.titles)")
        turn(6)
        let calls = s.asked
        same(calls.count, 1); check(calls[0].contains("a lamp of paper, very quiet"))
        // Never in what others can see.
        check(!calls[0].components(separatedBy: "\"words\"")[0].contains("very quiet"), "the words are in the arguments")
    }),
    ("that Claude cannot be asked is said only after ten minutes", {
        var s = Stuck()
        let p = Problem(source: "ideas", text: "no cleaner version for now: claude gave no answer in time"), t = Date()
        s.note(p, at: t); check(s.shown(at: t + 599) == nil)
        s.note(p, at: t + 300); same(s.shown(at: t + 600), p)
        s.note(nil, at: t + 601); check(s.shown(at: t + 700) == nil)
        s.note(p, at: t + 800); check(s.shown(at: t + 1000) == nil)
    }),
    ("names in the sheet stay, whatever becomes of the ids", {
        var n = Names()
        @MainActor func state(_ ideas: [Idea]) -> HubState { var s = S.state(ideas: ideas); s.ideas.revision = "r"; return s }
        let words = [("2026-12-20 09:30", "a kite, a red one")]
        same(n.name(state([S.idea("a", "A", .ready), S.idea("b", "B", .rough, words: words)])).ideas.items.map(\.id), ["a", "b"])
        // Another text, the same first words.
        same(n.name(state([S.idea("c", "Kite", .ready, words: words + [("2026-12-21 09:30", "white")]), S.idea("a", "A", .ready)])).ideas.items.map(\.id), ["b", "a"])
        same(n.id("b"), "c"); same(n.key("c"), "b")
        // Its old id comes back for something else.
        same(n.name(state([S.idea("b", "B", .rough), S.idea("c", "Kite", .ready, words: words)])).ideas.items.map(\.id), ["b'", "b"])
        // A new one is known by its words, and by the id that the writer says.
        n.add("new 1", words: "a  lamp\nof paper"); n.add("new 2", words: "ink")
        same(n.id("new 1"), nil)
        n.give("k", to: "new 2")
        same(n.name(state([S.idea("l", "A lamp", .rough, words: [("2026-12-25 09:30", "a lamp of paper")]), S.idea("k", "Ink", .rough)])).ideas.items.map(\.id), ["new 1", "new 2"])
        // The list cannot be read for a moment.
        var no = S.state(ideas: [])
        no.ideas.revision = nil
        _ = n.name(no)
        same(n.id("new 1"), "l")
        // What points at an idea has the same names.
        var s = state([S.idea("l", "A lamp", .rough)])
        s.autopilot.countdown = .init(ideaId: "l", title: "A lamp", startsAt: nil, held: true, seconds: 120, left: 100)
        s.autopilot.ideaId = "l"
        let named = n.name(s).autopilot
        check(named.countdown?.ideaId == "new 1" && named.ideaId == "new 1")
        // Two that began with the same words, both cleaned: the core says which is which.
        var two = Names()
        same(two.name(state([S.idea("a", "Kite", .rough, words: words), S.idea("b", "Kite 2", .rough, words: words)])).ideas.items.map(\.id), ["a", "b"])
        var new = state([S.idea("y", "White kite", .rough, words: words), S.idea("x", "Red kite", .rough, words: words)])
        new.ideas.renamed = ["a": "x", "b": "y"]
        same(two.name(new).ideas.items.map(\.id), ["b", "a"])
    }),
]

extension Shed {
    static let claude = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("stand-in/claude").standardizedFileURL.path
    private var place: String { home + "/.local/state/autopilot-app" }
    /// What the stand-in for Claude was given, one line for each call.
    var asked: [String] { ((try? String(contentsOfFile: place + "/claude-calls", encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }
    func answer(_ a: [String: Any]) {
        try! FileManager.default.createDirectory(atPath: place, withIntermediateDirectories: true)
        try! JSONSerialization.data(withJSONObject: a).write(to: URL(fileURLWithPath: place + "/claude.json"))
    }
    func cleaner(_ a: [String: Any]) -> Cleaner { answer(a); return Cleaner(home: home, claude: Self.claude) }
    private var journal: String { home + "/.claude/autopilot/queue-journal.jsonl" }
    /// Something the user said eleven minutes ago that is not in the list any more.
    func writeOld(_ words: String, about title: String) throws {
        let w = QueueWriter(home: home), before = list
        try w.say(words, about: m.state!.ideas.items.first { $0.title == title }!.id)
        try age()
        write(before)
    }
    /// Everything in the journal happened eleven minutes earlier.
    func age() throws {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        let lines = try String(contentsOfFile: journal, encoding: .utf8).split(separator: "\n").map { l -> String in
            var e = try JSONSerialization.jsonObject(with: Data(l.utf8)) as! [String: Any]
            for k in ["at", "time"] { if let t = e[k] as? Double { e[k] = t - 660 } else if let t = (e[k] as? String).flatMap(f.date) { e[k] = f.string(from: t - 660) } }
            return String(decoding: try JSONSerialization.data(withJSONObject: e, options: .sortedKeys), as: UTF8.self)
        }
        try (lines.joined(separator: "\n") + "\n").write(toFile: journal, atomically: true, encoding: .utf8)
    }
}
