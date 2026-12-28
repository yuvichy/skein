import AppKit
import Carbon.HIToolbox

// The app itself with its windows, which are made but never come to the screen, on an empty home folder, without
// taking a key or a click from anyone.

private typealias S = Scenes

@discardableResult @MainActor func turn(_ s: Double, until ok: () -> Bool = { false }) -> Bool {
    let end = Date() + s
    while Date() < end, !ok() {
        let from = Date()
        RunLoop.main.run(until: from + 0.01)
        // A busy computer, on purpose.
        if stall > 0 { Thread.sleep(forTimeInterval: stall); stall = 0 }
        longest = max(longest, Date().timeIntervalSince(from))
    }
    return ok()
}
/// The longest time in which nothing ran since it was last set to 0, and how long the next turn stands still.
@MainActor private var longest = 0.0, stall = 0.0
/// Return, pressed and held until the release counts. The app rightly drops a hold when it could not look at the key for `blind`: only if this
/// computer really stood still that long is it pressed again.
@MainActor private func hold(_ p: HubPanel, _ m: Model, line: Int = #line) {
    for _ in 0 ..< 10 {
        longest = 0
        strike(p, 36, "\r", isDown: true)
        check(m.machine.holdFrom != nil, "Return starts no hold", line: line)
        if turn(5, until: { m.machine.isArmed || m.machine.holdFrom == nil }), m.machine.isArmed { return }
        // In one step of the loop the timer can have run at its beginning and at its end.
        guard longest > Design.Time.blind - Design.Time.look else { check(false, "the hold ended after \(longest)", line: line); return }
        strike(p, 36, "\r", isDown: false); turn(0.1)
    }
    check(false, "this computer stands still all the time", line: line)
}

@MainActor let windowTests: [Test] = [
    ("Down is taken only while the strip offers something, and stays taken until it is let go", {
        var all: [HotKeys.Pressed] = []
        let keys = HotKeys(isReal: false) { k, isDown, _ in if isDown { all.append(k) } }
        same(keys.count, 1)              // only the shortcut
        keys.take([.down])
        same(keys.count, 2)
        HotKeys.send(.down, isDown: true)
        keys.take([])
        same(keys.count, 2)
        HotKeys.send(.down, isDown: false)
        same(keys.count, 1)
        // Offered again while it is still down.
        keys.take([.down]); HotKeys.send(.down, isDown: true); keys.take([]); keys.take([.down]); HotKeys.send(.down, isDown: false)
        same(keys.count, 2)
        keys.take([])
        same(keys.count, 1)
        HotKeys.send(.shortcut, isDown: true); HotKeys.send(.shortcut, isDown: false)
        same(all, [.down, .down, .shortcut])
        // Return for what came: its press and its end are told.
        var both: [Bool] = []
        let other = HotKeys(isReal: false) { k, isDown, _ in if k == .enter { both.append(isDown) } }
        other.take([.enter]); HotKeys.send(.enter, isDown: true); other.take([]); same(other.count, 2); HotKeys.send(.enter, isDown: false)
        same(both, [true, false]); same(other.count, 1)
    }),
    ("moves of the pointer are taken together, always the newest place, and before anything else it does", {
        HubPanel.staysHidden = true
        NSApplication.shared.setActivationPolicy(.prohibited)
        guard Place.choose(NSScreen.screens.map { ScreenFacts($0) }) != nil else { print("skipped, no screen: \(current)"); return }
        let y = Yard(listens: false), app = App(home: y.home, isReal: false)
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        turn(5) { app.model != nil }
        guard let m = app.model else { check(false, "no state"); return }
        m.add(.init(id: UUID(), title: "Kite", text: "The tail is on."), at: CACurrentMediaTime())
        turn(5) { m.machine.sheet == .line && app.windows.sheet.isUp }; turn(1)
        let f = app.windows.sheet.frame, there = CGPoint(x: f.midX, y: f.midY), away = CGPoint(x: f.midX, y: f.minY - 400)
        // The first counts at once, those after it only once for each picture.
        var at: [CGPoint] = []
        app.onMove = { at.append($0) }
        for i in 0 ..< 50 { app.touch(.move(CGPoint(x: there.x + Double(i), y: there.y)), isStrip: false) }
        check(at.count < 5 && at.first == there, "\(at.count)")
        turn(0.05); same(at.last, CGPoint(x: there.x + 49, y: there.y))
        // A click counts where the pointer is by now, and opens only the line.
        app.touch(.move(away), isStrip: false); app.touch(.move(there), isStrip: false)
        app.touch(.press(there), isStrip: false); same(at.last, there); app.touch(.click(there), isStrip: false)
        same(m.machine.sheet, .whole); check(m.machine.hasKeys)
        app.touch(.click(there), isStrip: true); same(m.machine.sheet, .whole)
    }),
    ("a reply opened with a click has the keyboard as long as the pointer rests, also when the window under it goes; and none once it has moved away", {
        HubPanel.staysHidden = true
        NSApplication.shared.setActivationPolicy(.prohibited)
        guard NSScreen.main != nil else { print("skipped, no screen: \(current)"); return }
        let y = Yard(listens: false), app = App(home: y.home, isReal: false)
        app.facts = { [Render.macBook] }
        app.isLocked = { false }
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        turn(5) { app.model != nil }
        guard let m = app.model else { check(false, "no state"); return }
        turn(1)
        var all = Watch.News(state: S.history(9), yesterday: [], settings: Settings(home: y.home)); all.isFull = true
        // The app's own reader brings its empty home at the opening, so these come after it.
        m.send(.shortcut, at: CACurrentMediaTime()); turn(5) { m.machine.isPage && app.windows.sheet.isUp }; turn(1); app.arrived(.news(all)); turn(1)
        // The left end of a row, as far from the reply as it can be.
        let f = app.windows.sheet.frame
        guard let at = stride(from: f.minX + 40, to: f.midX, by: 4).lazy.flatMap({ x in stride(from: f.maxY - 60, to: f.minY, by: -6).lazy.map { CGPoint(x: x, y: $0) } }).first(where: { m.row(at: m.place.inWindow($0))?.hasPrefix("s:") == true }) else { check(false, "no row: \(m.state?.chats.count ?? -1) chats, \(f), \(m.machine)".prefix(600).description); return }
        app.pointer = { at }
        app.touch(.move(at), isStrip: false); turn(0.6); app.touch(.move(at), isStrip: false); app.touch(.press(at), isStrip: false); app.touch(.click(at), isStrip: false)
        check(m.machine.isReading, "no click"); app.touch(.leave, isStrip: false); turn(1.5); app.touch(.leave, isStrip: false)
        check(m.machine.isReading && m.machine.hasKeys && !app.windows.sheet.frame.contains(at), "it took a resting pointer for one that left")
        let away = CGPoint(x: at.x, y: f.minY - 200); app.pointer = { away }; app.touch(.leave, isStrip: false); check(!m.machine.hasKeys)
        turn(3) { !m.machine.isOpen }; check(!m.machine.isOpen && m.machine.stack.isEmpty)
    }),
    ("news waits until a movement stands, a film is asked for only when one may have begun, and what nobody sees stands still", {
        HubPanel.staysHidden = true
        NSApplication.shared.setActivationPolicy(.prohibited)
        guard NSScreen.main != nil else { print("skipped, no screen: \(current)"); return }
        let y = Yard(listens: false), app = App(home: y.home, isReal: false)
        app.facts = { [Render.macBook] }
        app.isLocked = { false }
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        turn(5) { app.model != nil }
        guard let m = app.model else { check(false, "no state"); return }
        turn(1)
        var feeds = 0, asked = 0
        m.feed = { feeds += 1; return Feed($0, $1, $2, gone: $3, isNew: $4) }
        app.ahead = { asked += 1; return Ahead() }
        /// So many chats at work, and nothing else.
        @MainActor func news(_ n: Int) -> Watch.Event {
            var s = S.state(chats: (0 ..< n).map { i in var c = S.working; c.id += "\(i)"; return c })
            s.inbox = m.state!.inbox
            // Read while somebody looks, as only the first of those is taken at once: also the one that the app's own reader brings at the opening.
            var all = Watch.News(state: s, yesterday: [], settings: Settings(home: y.home)); all.isFull = true
            return .news(all)
        }
        app.arrived(news(1)); same(m.state?.chats.count, 1)
        // In the middle of the opening nothing of it is read, and the newest counts when it stands.
        m.send(.shortcut, at: CACurrentMediaTime()); turn(0.1); (feeds, asked) = (0, 0)
        app.arrived(news(2)); app.arrived(news(3))
        same(m.state?.chats.count, 1); same(feeds, 0)
        check(turn(2) { m.state?.chats.count == 3 }, "it never comes"); same(feeds, 1)
        turn(1)
        // At rest it comes at once.
        app.arrived(news(2)); same(m.state?.chats.count, 2)
        // However long something moves: what a hook tells stands there within half a second, the time of the reader included.
        let ends = CACurrentMediaTime() + 1.2, from = CACurrentMediaTime(); app.arrived(news(5))
        while CACurrentMediaTime() < ends, m.state?.chats.count != 5 { m.send(.shortcut, at: CACurrentMediaTime()); turn(0.1) { m.state?.chats.count == 5 } }
        check(m.state?.chats.count == 5 && CACurrentMediaTime() - from < 0.35, "it waits \(CACurrentMediaTime() - from) s")
        // What became of an answer comes after the state that goes with it.
        m.send(.move(m.words?.layout.spots.last?.stop.key), at: CACurrentMediaTime() + 1); app.arrived(news(4)); m.catchUp?(); same(m.state?.chats.count, 4)
        same(asked, 0)
        App.ofTests.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil); check(asked > 0)
        // Behind the lock nothing moves, as there is no window; afterwards it is there again.
        app.isLocked = { true }; App.ofTests.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil); check(app.windows.stage?.isUp == false)
        app.isLocked = { false }; App.ofTests.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil); check(app.windows.stage?.isUp == true)
        // Shut, no layer moves by itself, whatever works.
        if m.machine.isOpen { m.send(.shortcut, at: CACurrentMediaTime()) }; turn(2)
        same(m.machine.sheet, nil); same(m.stage.root.all.filter { !($0.animationKeys() ?? []).isEmpty }.count, 0)
    }),
    ("the windows: never in front of the user's app, and only two take the pointer", {
        HubPanel.staysHidden = true
        NSApplication.shared.setActivationPolicy(.prohibited)
        guard let facts = Place.choose(NSScreen.screens.map { ScreenFacts($0) }) else { print("skipped, no screen: \(current)"); return }
        let home = "/tmp/nh-window-\(getpid())"
        try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: home) }
        let app = App(home: home, isReal: false)
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        turn(5) { app.model != nil }
        guard let m = app.model, let stage = app.windows.stage else { check(false, "no state"); return }
        let (strip, sheet) = (app.windows.strip, app.windows.sheet), place = Place(facts)
        for w in [stage, strip, sheet] {
            check(!w.canBecomeKey && !w.canBecomeMain && w.styleMask.contains(.nonactivatingPanel) && w.level.rawValue > NSWindow.Level.mainMenu.rawValue && w.level.rawValue < NSWindow.Level.popUpMenu.rawValue)
            check(!w.isVisible, "a window came to the screen")
        }
        check(stage.ignoresMouseEvents && !strip.ignoresMouseEvents && !sheet.ignoresMouseEvents)
        // Closed: a low window at the very top, and the strip's own.
        same(m.place, place)
        same(stage.frame.maxY, facts.frame.maxY)
        same(stage.frame.height, place.band + 10)
        check(strip.frame.height == place.band && strip.frame.minX < place.corner.x + place.origin + place.camera.lowerBound - Design.Strip.toEnd, "\(strip.frame)")
        check(strip.has(CGPoint(x: strip.frame.midX, y: facts.frame.maxY)) && !strip.has(CGPoint(x: strip.frame.midX, y: strip.frame.minY - 5)) && !sheet.has(sheet.frame.origin))
        // The system leaves the stage's layer as it is: it counts from the top.
        stage.contentView!.layoutSubtreeIfNeeded()
        same(m.stage.root.frame, CGRect(x: 0, y: 0, width: place.width, height: place.band + 10))
        check(m.stage.root.contentsAreFlipped())

        // The shortcut as the system reports it.
        HotKeys.send(.shortcut, isDown: true); HotKeys.send(.shortcut, isDown: false)
        check(m.machine.isOpen)
        check(sheet.isUp && !sheet.isVisible)
        let height = m.scene!.sheet!.height
        // The main page has its own width, in the middle of the place.
        let middle = place.corner.x + place.origin + (place.sheet.lowerBound + place.sheet.upperBound) / 2, wide = Design.Panel.width
        same(sheet.frame, CGRect(x: middle - wide / 2, y: facts.frame.maxY - place.band - height, width: wide, height: height).integral)
        same(stage.frame.maxY, facts.frame.maxY)
        check(stage.frame.minY <= sheet.frame.minY - 60, "no room for the shadow")
        // The one line of a Mac without chats comes softly once it is known; the pictures are of what stands.
        turn(5) { m.scene?.sheet?.page?.input.nothing != nil }
        turn(0.6)
        // The window's own layers give the same picture as the stage alone, which is what all other pictures show. The glass is the system's and
        // lies under them (GlassTests), so for this the window of the page is dark by itself.
        (stage as? StagePanel)?.see(isOpaque: true)
        defer { (stage as? StagePanel)?.see(isOpaque: false) }
        for i in 1 ... 120 { m.stage.tick(CACurrentMediaTime() + Double(i) / 60) }
        stage.contentView!.layoutSubtreeIfNeeded()
        let size = facts.frame.size
        if let one = Camera(size: size, scale: 2, backdrop: nil), let two = Camera(size: size, scale: 2, backdrop: nil) {
            let host = m.stage.root.superlayer!, index = host.sublayers!.firstIndex(of: m.stage.root)!
            var up: CALayer = host
            while let s = up.superlayer { up = s }
            one.look(atWindow: up, stage.frame.size, at: CGPoint(x: place.origin, y: 0))
            let a = NSBitmapImageRep(cgImage: one.shoot()!)
            two.look(at: m.stage)
            let b = NSBitmapImageRep(cgImage: two.shoot()!)
            if let to = ProcessInfo.processInfo.environment["HUB_SHOTS"] { for (r, n) in [(a, "window"), (b, "stage")] { try r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: to + "/\(n).png")) } }
            same(NSBitmapImageRep.differing(a, b), 0)
            host.insertSublayer(m.stage.root, at: UInt32(index))
            m.stage.root.isGeometryFlipped = true
        }
        let first = m.machine.bar
        check(sheet.canBecomeKey && !stage.canBecomeKey && !strip.canBecomeKey)
        strike(sheet, 53, isDown: true)     // Escape
        check(!m.machine.isOpen && sheet.isUp && sheet.hasKeys && sheet.ignoresMouseEvents, "its end would reach the app behind")
        strike(sheet, 53, isDown: false)
        check(first == nil || !m.machine.isOpen)
        check(!m.machine.isOpen && !sheet.isUp)
        withExtendedLifetime(app) {}
    }),
    ("it leads into the Claude app and nowhere else, least of all to a terminal", {
        same(App.inClaude("claude://code/continue?session=a")?.absoluteString, "claude://code/continue?session=a")
        for a in ["ssh://x", "x-apple.systempreferences:", "file:///System/Applications/Utilities/Terminal.app", "https://example.com", "claude", ""] { same(App.inClaude(a), nil) }
        // A chat that runs in a terminal has a line that says where it is, and no way there.
        var c = S.permission
        (c.runsIn, c.openURL) = (.terminal, nil)
        check(!stops(words(S.state(chats: [c]), View(open: "c:orrery"))).contains { if case .open = $0.act { $0.item == "c:orrery" } else { false } })
    }),
    ("the window says where the button goes down and where it comes up", {
        var told: [String] = []
        let p = TouchPanel { t in switch t { case .press: told.append("press"); case .click: told.append("click"); case .grab: told.append("grab"); case .drop: told.append("drop"); default: break } }
        @MainActor func mouse(_ kind: NSEvent.EventType) -> NSEvent { NSEvent.mouseEvent(with: kind, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
        p.contentView!.mouseDown(with: mouse(.leftMouseDown)); same(told, ["press"])
        p.contentView!.mouseUp(with: mouse(.leftMouseUp)); same(told, ["press", "click"])
    }),
    ("a window that macOS moved goes back to its place", {
        HubPanel.staysHidden = true
        let w = HubPanel(level: 0), f = CGRect(x: 300, y: 900, width: 200, height: 40)
        w.lie(on: f)
        w.setFrameOrigin(CGPoint(x: 300, y: 840))
        check(turn(1) { w.frame == f }, "\(w.frame)")
        // One that is pushed away again and again is not fought over for ever.
        nonisolated(unsafe) var n = 0
        let o = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: w, queue: nil) { _ in MainActor.assumeIsolated { if w.frame == f, n < 1000 { n += 1; w.setFrameOrigin(.zero) } } }
        w.setFrameOrigin(.zero)
        turn(0.5)
        check(n < 30, "\(n)")
        NotificationCenter.default.removeObserver(o)
        w.lie(on: f.offsetBy(dx: 5, dy: 0))
        check(turn(1) { w.frame.minX == 305 })
    }),
    ("screens that change: what macOS knows half a second later counts, also without a notch", {
        HubPanel.staysHidden = true
        NSApplication.shared.setActivationPolicy(.prohibited)
        let y = Yard(listens: false), app = App(home: y.home, isReal: false)
        let monitor = ScreenFacts(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), visible: CGRect(x: 0, y: 0, width: 1920, height: 1056), top: 0, left: nil, right: nil, scale: 1)
        var all = [Render.macBook]
        app.facts = { all }
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        turn(5) { app.model != nil }
        guard let m = app.model else { check(false, "no state"); return }
        check(m.place.hasNotch)
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        turn(0.2)
        all = [monitor]
        check(m.place.hasNotch, "macOS said something old")
        check(turn(1) { m.place == Place(monitor) })
        turn(0.1)
        same(app.windows.stage?.frame.maxY, 1080)
        check(app.windows.strip.frame.contains(CGPoint(x: 960, y: 1070)), "\(app.windows.strip.frame)")
        // What arrives hangs under the middle of its upper edge.
        m.canShow = true
        m.add(.init(id: UUID(), title: "Backup failed", text: "The disk is full."), at: CACurrentMediaTime())
        turn(1)
        check(m.machine.sheet == .line && app.windows.sheet.isUp && abs(app.windows.sheet.frame.midX - 960) <= 1 && app.windows.sheet.frame.maxY == 1056, "\(app.windows.sheet.frame)")
    }),
    ("nothing comes while nobody can see it, and it comes when somebody can: a locked screen, and one whose menu bar is hidden and that has no notch", {
        HubPanel.staysHidden = true
        NSApplication.shared.setActivationPolicy(.prohibited)
        let frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let bare = ScreenFacts(frame: frame, visible: frame, top: 0, left: nil, right: nil, scale: 1), menu = ScreenFacts(frame: frame, visible: CGRect(x: 0, y: 0, width: 1920, height: 1056), top: 0, left: nil, right: nil, scale: 1)
        for isLock in [true, false] {
            let y = Yard(listens: false), app = App(home: y.home, isReal: false), n = isLock ? "locked" : "bare"
            var isSeen = false
            app.facts = { [isLock ? Render.macBook : isSeen ? menu : bare] }
            app.isLocked = { isLock && !isSeen }
            app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
            turn(5) { app.model != nil }
            guard let m = app.model else { check(false, "no state"); return }
            m.add(.init(id: UUID(), title: "Backup failed", text: "The disk is full."), at: CACurrentMediaTime()); turn(1)
            check(!m.canShow && !m.machine.isOpen && !app.windows.sheet.isUp && !app.windows.strip.isUp, n)
            isSeen = true
            App.ofTests.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
            check(turn(2) { m.machine.sheet == .line }, "\(n): it never comes"); check(m.canShow && app.windows.strip.isUp, n)
            app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        }
    }),
    ("a question that nobody can see has neither a window for the pointer nor the keyboard, whatever is told meanwhile: locked, asleep, and a full screen without a notch", {
        HubPanel.staysHidden = true
        NSApplication.shared.setActivationPolicy(.prohibited)
        let frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let bare = ScreenFacts(frame: frame, visible: frame, top: 0, left: nil, right: nil, scale: 1), menu = ScreenFacts(frame: frame, visible: CGRect(x: 0, y: 0, width: 1920, height: 1056), top: 0, left: nil, right: nil, scale: 1)
        // front, keys: the lock comes to the front, or takes the keyboard, before macOS says that the screen is locked.
        for how in ["locked", "front", "keys", "asleep", "bare"] {
            let y = Yard(listens: false), app = App(home: y.home, isReal: false), desk = App.ofTests
            var isSeen = true, key = -Double.infinity
            y.chat("a", "busy")
            app.facts = { [how == "bare" ? isSeen ? menu : bare : Render.macBook] }
            app.isLocked = { ["locked", "front", "keys"].contains(how) && !isSeen }
            (app.signs, app.held, app.untouched) = ({ Keyboard.Signs(sinceKey: CACurrentMediaTime() - key) }, { .up }, { 0 })
            app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
            turn(5) { app.model != nil }
            guard let m = app.model else { check(false, "no state"); return }
            y.chat("a", "waiting"); let h = y.ask("a", "make a")
            check(turn(6) { m.machine.hasKeys && app.windows.sheet.isUp }, "\(how): it is not even asked")
            turn(1); let f = app.windows.sheet.frame, there = CGPoint(x: f.midX, y: f.midY)
            isSeen = false
            if how == "front" { desk.post(name: NSWorkspace.didActivateApplicationNotification, object: nil) }
            if how == "keys" { NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: app.windows.sheet) }
            desk.post(name: how == "asleep" ? NSWorkspace.screensDidSleepNotification : NSWorkspace.activeSpaceDidChangeNotification, object: nil)
            /// Nothing can be clicked, written or sent.
            @MainActor func isDead(_ n: String) {
                let w = app.windows
                check(!w.sheet.isUp && !w.strip.isUp && w.stage?.isUp == false && !w.sheet.hasKeys && !m.machine.hasKeys, "\(how), \(n): sheet \(w.sheet.isUp), strip \(w.strip.isUp), keys \(w.sheet.hasKeys) \(m.machine.hasKeys)")
            }
            isDead("at once")
            // Any news, and any other thing that was told.
            m.state = m.state; m.refresh(at: CACurrentMediaTime()); m.changed?(); isDead("after news")
            app.touch(.move(there), isStrip: false); turn(0.8); app.touch(.press(there), isStrip: false); app.touch(.click(there), isStrip: false); turn(0.3); isDead("after a click")
            check(m.asks.count == 1, "\(how): answered unseen")
            // The password.
            key = CACurrentMediaTime()
            isSeen = true; desk.post(name: how == "asleep" ? NSWorkspace.screensDidWakeNotification : NSWorkspace.activeSpaceDidChangeNotification, object: nil)
            check(turn(6) { m.machine.asked != nil && app.windows.sheet.isUp && app.windows.strip.isUp }, "\(how): it is not there again")
            // He was at it, so it has the keyboard again by the usual rule, without a touch of the pointer: his Return is for it, and none of the password was.
            check(CACurrentMediaTime() - key > 1.5 || !m.machine.hasKeys, "\(how): taken at once"); check(turn(4) { m.machine.hasKeys && app.windows.sheet.hasKeys }, "\(how): the keyboard never comes back")
            check(CACurrentMediaTime() - key >= Design.Time.pause, "\(how): from under his hands")
            h.end()
            app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        }
    }),
    ("a right click on the strip and on the sheet under it brings the menu there", {
        HubPanel.staysHidden = true
        NSApplication.shared.setActivationPolicy(.prohibited)
        let y = Yard(listens: false), app = App(home: y.home, isReal: false)
        var shown: [(NSMenu, NSView)] = []
        (app.facts, app.pop) = ({ [Render.macBook] }, { menu, _, view in shown.append((menu, view)) })
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        turn(5) { app.model != nil }
        let click = NSEvent.mouseEvent(with: .rightMouseDown, location: CGPoint(x: 5, y: 5), modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        for (n, p) in [app.windows.strip, app.windows.sheet].enumerated() {
            p.contentView?.rightMouseDown(with: click)
            same(shown.count, n + 1); check(shown.last?.0 === app.menu && shown.last?.1 === p.contentView)
        }
        withExtendedLifetime(app) {}
    }),
    ("the real text field stands exactly where the stage has the words, and breaks the lines alike", {
        var told: [Writing.Told] = []
        let w = Writing(look: Design.strip) { told.append($0) }, panel = HubPanel(level: 0), view = NSView()
        panel.contentView = view
        view.addSubview(w)
        w.lie(on: CGRect(x: 0, y: 0, width: 440, height: 60))
        w.begin("One line", label: "")
        near(w.baseline, Design.type(.text).baseline, 0.5)
        for t in ["One line", "Put both dates in my calendar and remind me the day before each one, and then look for a seat by the window in the first train", "a\nb\n\nc", String(repeating: "w", count: 120), "Über die große Brücke, 100% sure; e.g. the \"south\" wall (or not) and 東京 as well, over and over again until it breaks"] {
            w.begin(t, label: "Say something")
            same(w.lines, Type.set(t, .text, width: 440).lines.count)
        }
        // Empty, the caret stands two points before the grey words, which stay where they were; with the first letter it is where macOS has it.
        w.begin("", label: "Say something else"); near(w.caret + Design.caret.width / 2, -2, 0.01)
        w.type("S"); near(w.caret, Type.width("S", .text), 0.6)
        w.command(#selector(NSResponder.deleteBackward(_:))); near(w.caret + Design.caret.width / 2, -2, 0.01)
        w.begin("Said", label: "Say something else"); near(w.caret, Type.width("Said", .text), 0.6)
        // On the black it is as small as the words around it.
        let small = Writing(look: Design.strip, face: .page) { _ in }
        view.addSubview(small)
        small.lie(on: CGRect(x: 0, y: 0, width: 368, height: 48))
        for t in ["One line", "Put both dates in my calendar and remind me the day before each one, and then look for a seat by the window in the first train", "a\nb"] {
            small.begin(t, label: "Say something else")
            same(small.lines, Type.set(t, .page, width: 368).lines.count); near(small.baseline, Design.type(.page).baseline, 0.5)
        }
        w.begin("", label: "Say something")
        // Without words Left and Right belong to the sheet.
        w.command(#selector(NSResponder.moveLeft(_:))); w.command(#selector(NSResponder.moveRight(_:)))
        let two = told.suffix(2).compactMap { t -> Key? in if case let .key(k) = t { k } else { nil } }
        same(two, [.left, .right])
        w.type("Hello")
        same(w.words, "Hello")
        guard case .wrote("Hello")? = told.last else { check(false, "\(told)"); return }
        told = []
        @MainActor func press(_ code: UInt16, _ s: String, _ flags: NSEvent.ModifierFlags = [], again: Bool = false) {
            panel.firstResponder?.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: again, keyCode: code)!)
        }
        func keys() -> [Key] { defer { told = [] }; return told.compactMap { if case let .key(k) = $0 { k } else { nil } } }
        press(36, "\r"); same(keys(), [.press])
        press(36, "\r", again: true); same(keys(), [])          // still down from putting it in use
        press(36, "\r", .shift); same(keys(), []); same(w.words, "Hello\n")
        w.type("you")
        w.command(#selector(NSResponder.moveUp(_:))); same(keys(), [])      // to the first line
        w.command(#selector(NSResponder.moveUp(_:))); same(keys(), [.up])   // and out of it
        w.command(#selector(NSResponder.moveDown(_:))); same(keys(), [])
        w.command(#selector(NSResponder.moveDown(_:))); same(keys(), [.down])
        w.command(#selector(NSResponder.cancelOperation(_:))); same(keys(), [.escape])
    }),
    ("two short taps allow nothing, a key for another app goes to that app, and Return alone, held, allows", {
        HubPanel.staysHidden = true
        NSApplication.shared.setActivationPolicy(.prohibited)
        guard Place.choose(NSScreen.screens.map { ScreenFacts($0) }) != nil else { print("skipped, no screen: \(current)"); return }
        let y = Yard(listens: false), app = App(home: y.home, isReal: false)
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        turn(5) { app.model != nil }
        guard let m = app.model else { check(false, "no state"); return }
        m.canShow = true
        // The keyboard as it really is, whatever the events say.
        var down: Machine.Held = .up, passed: [Int64] = [], wereCaught: [Int] = [], isUp: [Bool] = []
        app.mayPass = { true }
        (app.held, app.pass) = ({ down }, { e, _ in passed.append(e.getIntegerValueField(.keyboardEventKeycode)); wereCaught.append(app.keyCount); isUp.append(e.type == .keyUp) })
        let sheet = app.windows.sheet
        y.chat("a", "waiting")
        let h = y.ask("a", "make a")
        turn(5) { m.machine.hasKeys }
        turn(3) { !m.machine.showsDead }
        // The end of a key that goes up while Command is down never arrives.
        strike(sheet, 36, "\r", .command, isDown: true)
        check(m.machine.holdFrom == nil && !sheet.hasKeys, "Command and Return are for the app in front"); same(passed, [36])
        @MainActor func again() { m.send(.move(m.machine.bar), at: CACurrentMediaTime()); turn(3) { m.machine.hasKeys }; turn(3) { !m.machine.showsDead } }
        again()
        // Return first, then Command: the same.
        down = .alone; strike(sheet, 36, "\r", isDown: true); turn(0.1); down = .up
        sheet.sendEvent(NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: .command, timestamp: CACurrentMediaTime(), windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 55)!)
        turn(0.8); check(!m.machine.isArmed)
        strike(sheet, 36, "\r", isDown: true); turn(0.02); strike(sheet, 36, "\r", isDown: false)
        // Its end was lost some other way, and a tap comes later.
        turn(0.1); strike(sheet, 36, "\r", isDown: true); turn(0.8); check(!m.machine.isArmed)
        strike(sheet, 36, "\r", isDown: true); strike(sheet, 36, "\r", isDown: false)
        turn(0.5); check(h.process.isRunning && m.machine.asked != nil && sheet.hasKeys)
        // One that waited while the app was busy was pressed for something else.
        down = .alone
        sheet.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: CACurrentMediaTime() - 1, windowNumber: 0, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!)
        check(m.machine.holdFrom == nil); strike(sheet, 36, "\r", isDown: false)
        // Command and V give the keyboard back at once, and nothing takes it a second time.
        passed = []
        strike(sheet, 9, "v", .command, isDown: true)
        check(!sheet.hasKeys && !m.machine.wantsKeys && m.machine.asked != nil); same(passed, [9])
        turn(0.5); check(!sheet.hasKeys)
        again()
        // Once on a computer that stands still in the middle of it: that hold is over, and the next one counts.
        strike(sheet, 36, "\r", isDown: true); stall = Design.Time.blind + 0.1; turn(0.8); check(!m.machine.isArmed && m.machine.holdFrom == nil)
        strike(sheet, 36, "\r", isDown: false); turn(0.1)
        hold(sheet, m); check(h.process.isRunning); strike(sheet, 36, "\r", isDown: false)
        turn(5) { !h.process.isRunning }
        check(h.end(within: 0.1)?.out.contains("allow") == true)
        // Space ticks once, however long it is down.
        turn(5) { !m.machine.isOpen }; y.chat("a", "busy"); turn(0.5); y.chat("a", "waiting")
        let q = y.hook("PermissionRequest", S.hook("a", "AskUserQuestion", ["questions": [S.asked("What does it have?", [S.option("Thyme"), S.option("Roses")], several: true)]]))
        turn(5) { m.machine.hasKeys && !m.machine.showsDead }
        strike(sheet, 49, " ", isDown: true); for _ in 0 ..< 3 { strike(sheet, 49, " ", isDown: true, again: true) }
        strike(sheet, 49, " ", isDown: false)
        check(sheet.hasKeys); check(m.scene?.sheet?.question?.rows.first?.first?.isTicked == true, "\(String(describing: m.machine.asked)) \(String(describing: m.scene?.sheet?.question))")
        q.end()
        // What only came never has the keyboard. Return is taken from the app in front by a shortcut, once nobody has typed for two seconds.
        y.chat("a", "idle"); turn(5) { !m.machine.isOpen }
        var signs = Keyboard.Signs(sinceKey: 0)
        app.signs = { signs }; down = .up
        @MainActor func line(_ n: Int) { m.add(.init(id: UUID(), title: "Backup \(n)", text: "Done."), at: CACurrentMediaTime()); turn(5) { m.machine.sheet == .line } }
        @MainActor func enter(_ isDown: Bool) { down = isDown ? .alone : .up; signs.sinceKey = 0; HotKeys.send(.enter, isDown: isDown) }
        line(1); turn(0.5); same(app.keyCount, 1)
        for other in [{ signs.sinceKey = 0 }, { (signs.sinceKey, signs.listens) = (5, true) }, { enter(true); turn(0.1); enter(false) }] {
            signs = .init(sinceKey: 3); m.send(.enterSheet, at: CACurrentMediaTime()); m.send(.leave, at: CACurrentMediaTime())
            turn(5) { m.machine.hasReturn }
            check(app.keyCount == 2 && !sheet.hasKeys && !sheet.canBecomeKey)
            // A key, somebody who dictates, or a tap: the next Return is not caught any more.
            (passed, wereCaught, isUp) = ([], [], [])
            other(); turn(5) { app.keyCount == 1 }
            check(app.keyCount == 1 && !m.machine.hasReturn && !m.machine.wantsReturn && m.machine.sheet == .line)
        }
        // The tap was the last of them. All of it goes to the app in front, once, and after the shortcut was given back: it would catch it again.
        same(passed, [36, 36]); same(isUp, [false, true]); same(wereCaught, [1, 1])
        signs = .init(sinceKey: 3); m.send(.enterSheet, at: CACurrentMediaTime()); m.send(.leave, at: CACurrentMediaTime()); turn(5) { m.machine.hasReturn }
        // Another app came to the front in between: it was not meant for that.
        var front: pid_t = 1; app.front = { front }; passed = []
        enter(true); front = 2; enter(false); turn(0.2); same(passed, [])
        signs = .init(sinceKey: 3); m.send(.enterSheet, at: CACurrentMediaTime()); m.send(.leave, at: CACurrentMediaTime()); turn(5) { m.machine.hasReturn }
        for _ in 0 ..< 10 {
            longest = 0; enter(true)
            if turn(5, until: { m.machine.isArmed || m.machine.holdFrom == nil }), m.machine.isArmed { break }
            check(longest > Design.Time.blind - Design.Time.look, "the hold ended after \(longest)")
            enter(false); signs = .init(sinceKey: 3); m.send(.enterSheet, at: CACurrentMediaTime()); m.send(.leave, at: CACurrentMediaTime()); turn(5) { m.machine.hasReturn }
        }
        // It stays caught until it is let go, also when there is no line any more.
        check(app.keyCount == 2); enter(false); turn(1) { !m.machine.isOpen }
        check(!m.machine.isOpen && app.keyCount == 1, "held and let go, it is gone"); same(passed, [])
        app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    }),
    ("Return is nobody's while the screen is locked or asleep, and one that waited in the queue is not handed on late", {
        HubPanel.staysHidden = true
        NSApplication.shared.setActivationPolicy(.prohibited)
        let y = Yard(listens: false), app = App(home: y.home, isReal: false)
        var isLocked = false, signs = Keyboard.Signs(sinceKey: 3), down = Machine.Held.up, passed = 0
        (app.facts, app.isLocked) = ({ [Render.macBook] }, { isLocked })
        (app.signs, app.held, app.pass, app.mayPass, app.front) = ({ signs }, { down }, { _, _ in passed += 1 }, { true }, { 7 })
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        turn(5) { app.model != nil }
        guard let m = app.model else { check(false, "no state"); return }
        m.add(.init(id: UUID(), title: "Backup", text: "Done."), at: CACurrentMediaTime())
        let desk = App.ofTests
        // After a lock a second passes until he counts as back, and then the two seconds without a key.
        @MainActor func isCaught(_ s: Double = 5) -> Bool { turn(s) { app.keyCount == 2 }; return app.keyCount == 2 && m.machine.hasReturn }
        check(isCaught(), "it is not even taken")
        for (n, hides, shows) in [("locked", { isLocked = true; desk.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil) }, { isLocked = false; desk.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil) }),
                                  ("asleep", { desk.post(name: NSWorkspace.screensDidSleepNotification, object: nil) }, { desk.post(name: NSWorkspace.screensDidWakeNotification, object: nil) })] as [(String, () -> Void, () -> Void)] {
            hides(); check(turn(0.5) { app.keyCount == 1 } && !m.machine.hasReturn, "\(n): still taken")
            // Nobody has typed for three seconds, and all the same nothing is taken there.
            var most = 1; turn(1) { most = max(most, app.keyCount); return false }; same(most, 1)
            // Whoever comes back types at first.
            signs.sinceKey = 0.5; shows(); check(!isCaught(1), "\(n): taken from under the hands"); signs.sinceKey = 3; check(isCaught(), "\(n): never again")
        }
        // Held when the screen locks: that ends the hold as another key does, and the line stays. Pointed at, it may have Return again.
        down = .alone; HotKeys.send(.enter, isDown: true); turn(0.2); check(m.machine.holdFrom != nil)
        isLocked = true; desk.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil); turn(0.8); down = .up; HotKeys.send(.enter, isDown: false); turn(0.3)
        check(app.keyCount == 1 && m.machine.stack.count == 1 && passed == 0, "\(app.keyCount) keys, \(m.machine.stack), \(passed) handed on, \(m.machine.hasReturn)"); isLocked = false; desk.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        @MainActor func points() { m.send(.enterSheet, at: CACurrentMediaTime()); m.send(.leave, at: CACurrentMediaTime()) }
        // Not in the moment in which he comes back: then the pointer only lies there.
        check(!isCaught(2)); points(); check(isCaught())
        // The app was busy, and what was pressed meanwhile was for something else. A fresh one is handed on.
        HotKeys.send(.enter, isDown: true, ago: 3); HotKeys.send(.enter, isDown: false, ago: 2.9); turn(0.5); same(passed, 0)
        check(isCaught() && m.machine.stack.count == 1)
        HotKeys.send(.enter, isDown: true); HotKeys.send(.enter, isDown: false); turn(0.5); same(passed, 2)  // press and end
        app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    }),
    ("a short Return is handed on only if no other key went down since: not after a busy moment, and not between two looks", {
        HubPanel.staysHidden = true
        NSApplication.shared.setActivationPolicy(.prohibited)
        let y = Yard(listens: false), app = App(home: y.home, isReal: false)
        var passed = 0, looks = 0
        (app.facts, app.isLocked) = ({ [Render.macBook] }, { false })
        (app.signs, app.held, app.pass, app.mayPass, app.front) = ({ looks += 1; return Keyboard.Signs(sinceKey: 3) }, { .up }, { _, _ in passed += 1 }, { true }, { 7 })
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        turn(5) { app.model != nil }
        guard let m = app.model else { check(false, "no state"); return }
        m.add(.init(id: UUID(), title: "Backup", text: "Done."), at: CACurrentMediaTime())
        @MainActor func isCaught() -> Bool { turn(3) { app.keyCount == 2 }; return app.keyCount == 2 && m.machine.hasReturn }
        check(isCaught(), "it is not even taken")
        // Return and then a letter while the app was busy: the last key is 50 ms old, Return is older, and would arrive behind the letter.
        HotKeys.another(); HotKeys.send(.enter, isDown: true, ago: 0.05); HotKeys.send(.enter, isDown: false); turn(0.5); same(passed, 0)
        // Two of them waited: the second is no better.
        HotKeys.another(); HotKeys.send(.enter, isDown: true, ago: 0.05); HotKeys.send(.enter, isDown: false)
        let all = HotKeys.downs(); HotKeys.send(.enter, isDown: true, ago: 0.05, isCounted: false); same(HotKeys.downs(), all); HotKeys.send(.enter, isDown: false); turn(0.5); same(passed, 0)
        // Who writes fast has the letter down before Return is up. It ends the hold, and Return is his again.
        check(isCaught()); HotKeys.send(.enter, isDown: true); HotKeys.another(); HotKeys.send(.enter, isDown: false); turn(0.5); same(passed, 0)
        check(app.keyCount == 1 && !m.machine.hasReturn && m.machine.sheet == .line, "\(app.keyCount) keys taken")
        // Nothing is caught or waited for, so nothing looks at the keyboard.
        looks = 0; HotKeys.another(); HotKeys.another(); turn(0.5); same(looks, 0)
        m.send(.enterSheet, at: CACurrentMediaTime()); m.send(.leave, at: CACurrentMediaTime()); check(isCaught() && looks > 0)
        // Alone it is handed on, whatever was typed before the line took it.
        HotKeys.send(.enter, isDown: true); HotKeys.send(.enter, isDown: false); turn(0.5); same(passed, 2)  // press and end
        app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    }),
    ("where a short Return could not be passed on, a line catches Return only under the pointer, however long nobody has typed", {
        HubPanel.staysHidden = true
        NSApplication.shared.setActivationPolicy(.prohibited)
        guard Place.choose(NSScreen.screens.map { ScreenFacts($0) }) != nil else { print("skipped, no screen: \(current)"); return }
        let y = Yard(listens: false)
        try FileManager.default.createDirectory(atPath: y.home + "/.config/autopilot-app", withIntermediateDirectories: true)
        try #"{"messages": {"staySeconds": 1}}"#.write(toFile: y.home + "/.config/autopilot-app/config.json", atomically: true, encoding: .utf8)
        y.chat("a", "busy"); y.chat("b", "busy")
        let app = App(home: y.home, isReal: false)
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        turn(5) { app.model != nil }
        guard let m = app.model else { check(false, "no state"); return }
        m.canShow = true
        var signs = Keyboard.Signs(sinceKey: 0), may = false, asked = 0, down = Machine.Held.up, passed = 0
        (app.signs, app.held, app.pass, app.mayPass) = ({ signs }, { down }, { _, _ in passed += 1 }, { asked += 1; return may })
        @MainActor func now() -> Double { CACurrentMediaTime() }
        @MainActor func caught(_ s: Double = 1.5) -> Bool { turn(s) { app.keyCount == 2 }; return app.keyCount == 2 && m.machine.hasReturn }
        @MainActor func given(_ s: Double = 1.5) -> Bool { turn(s) { app.keyCount == 1 }; return app.keyCount == 1 && !m.machine.hasReturn }
        // He writes, and stops to think: a line comes and goes by itself, and Return is his all the time.
        y.ends("a", "Painted. " + String(repeating: "Both coats are dry by now. ", count: 30))
        turn(6) { m.machine.sheet == .line }; check(m.machine.sheet == .line, "no line")
        var most = 1; let from = now()
        turn(4) { most = max(most, app.keyCount); signs.sinceKey = (now() - from).truncatingRemainder(dividingBy: 0.3) * 40; return !m.machine.isOpen }
        check(!m.machine.isOpen && most == 1 && passed == 0, "\(most) keys taken, \(String(describing: m.machine.sheet))"); check(now() - from < 2.5, "typing keeps it")
        // A line that stays.
        m.add(.init(id: UUID(), title: "Backup", text: "Done."), at: now()); turn(5) { m.machine.sheet == .line }
        // He thinks about his message for as long as he likes: the Return that sends it is his.
        for t in [3.0, 14.8, 15.1, 600] { signs.sinceKey = t; check(!caught() && asked > 0, "after \(t) s") }
        // Under the pointer it is about the line, and no longer than that. Two seconds without a key hold there, too.
        signs.sinceKey = 1; m.send(.enterSheet, at: now()); check(!caught()); signs.sinceKey = 3; check(caught(3)); m.send(.leave, at: now()); check(given())
        // The right comes and goes while the app runs; that is no key, so the line takes Return again.
        may = true; check(caught()); may = false; check(given()); may = true; check(caught())
        // Not in the middle of a hold.
        longest = 0; down = .alone; HotKeys.send(.enter, isDown: true); may = false; turn(1.3); check(app.keyCount == 2 && (m.machine.holdFrom != nil || longest > Design.Time.blind - Design.Time.look), "the hold is over")
        down = .up; HotKeys.send(.enter, isDown: false); turn(1) { app.keyCount == 1 }; check(app.keyCount == 1)
        // A question keeps its two seconds, whatever macOS allows.
        y.chat("b", "waiting"); let h = y.ask("b", "make b"); turn(5) { m.machine.asked != nil }; signs.sinceKey = 2.1; turn(5) { m.machine.hasKeys }; check(m.machine.hasKeys)
        h.end()
        app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    }),
    ("a line that came with nobody there goes when its time is over, also if he comes back by the keyboard only: whatever is due has its alarm", {
        HubPanel.staysHidden = true
        NSApplication.shared.setActivationPolicy(.prohibited)
        let y = Yard(listens: false)
        try FileManager.default.createDirectory(atPath: y.home + "/.config/autopilot-app", withIntermediateDirectories: true)
        try #"{"messages": {"staySeconds": 2}}"#.write(toFile: y.home + "/.config/autopilot-app/config.json", atomically: true, encoding: .utf8)
        y.chat("a", "busy")
        let app = App(home: y.home, isReal: false)
        @MainActor func now() -> Double { CACurrentMediaTime() }
        var idle: Double? = now() - 30
        (app.facts, app.isLocked, app.untouched, app.each) = ({ [Render.macBook] }, { false }, { idle.map { now() - $0 } ?? 0 }, 1.5)
        (app.signs, app.held, app.mayPass) = ({ Keyboard.Signs(sinceKey: 100) }, { .up }, { false })
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        turn(5) { app.model != nil }
        guard let m = app.model else { check(false, "no state"); return }
        y.ends("a", "Painted."); check(turn(6) { m.machine.sheet == .line }, "it never comes")
        // An open sheet is told the time now and then, and each time that puts the next look off: the alarm comes too early then, and has to be set again.
        var isLost = false
        check(!turn(12) { if let next = m.next, app.due.map({ $0 > next + 0.01 }) ?? true { isLost = true }; return m.arrived.isEmpty }, "it went with nobody there")
        check(!isLost, "something is due, and no alarm is set for it")
        idle = nil; let from = now()
        check(turn(6) { m.arrived.isEmpty } && now() - from < 4.5, "after \(now() - from) s")
        app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    }),
    ("a line that waits for the keyboard looks at it when it can be free, asks for the microphone only then, and what stands there makes nothing anew", {
        HubPanel.staysHidden = true
        NSApplication.shared.setActivationPolicy(.prohibited)
        let y = Yard(listens: false), app = App(home: y.home, isReal: false)
        @MainActor func now() -> Double { CACurrentMediaTime() }
        var key = now(), looks = 0, asked = 0
        (app.facts, app.isLocked, app.held, app.mayPass) = ({ [Render.macBook] }, { false }, { .up }, { true })
        (app.signs, app.listens) = ({ looks += 1; return Keyboard.Signs(sinceKey: now() - key) }, { asked += 1; return false })
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        turn(5) { app.model != nil }
        guard let m = app.model else { check(false, "no state"); return }
        key = now(); m.add(.init(id: UUID(), title: "Backup", text: "Done."), at: now())
        // One more letter in between, and it starts anew.
        turn(1); key = now(); check(turn(5) { app.keyCount == 2 }); check(now() - key >= 2 && now() - key < 2.4, "after \(now() - key)")
        check(looks <= 5 && asked <= 2, "\(looks) looks, \(asked) questions about the microphone")
        // Caught, only the keys are watched, for whoever writes to the app in front.
        turn(0.5); let drawn = m.stage.pictures; asked = 0; turn(2); same(asked, 0); same(m.stage.pictures, drawn)
        key = now(); check(turn(0.3) { app.keyCount == 1 }, "his next Return is caught")
        app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    }),
    ("nobody is there: neither a line nor a question takes a key before he is back and has written nothing for two seconds, and nothing asks the keyboard meanwhile", {
        HubPanel.staysHidden = true
        NSApplication.shared.setActivationPolicy(.prohibited)
        for isQuestion in [false, true] {
            let y = Yard(listens: false)
            try FileManager.default.createDirectory(atPath: y.home + "/.config/autopilot-app", withIntermediateDirectories: true)
            try #"{"messages": {"staySeconds": 0, "awayAfter": 3}}"#.write(toFile: y.home + "/.config/autopilot-app/config.json", atomically: true, encoding: .utf8)
            y.chat("a", "busy")
            let app = App(home: y.home, isReal: false)
            var idle: Double? = nil, looks = 0
            @MainActor func now() -> Double { CACurrentMediaTime() }
            (app.facts, app.isLocked, app.untouched) = ({ [Render.macBook] }, { false }, { idle.map { now() - $0 } ?? 0 })
            (app.signs, app.held, app.mayPass, app.front, app.pass) = ({ looks += 1; return Keyboard.Signs(sinceKey: 100) }, { .up }, { true }, { 7 }, { _, _ in })
            app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
            turn(5) { app.model != nil }
            guard let m = app.model else { check(false, "no state"); return }
            @MainActor func has() -> Bool { isQuestion ? m.machine.hasKeys : app.keyCount == 2 }
            idle = now() - 600; turn(1); var h: Hook?
            if isQuestion { y.chat("a", "waiting"); h = y.ask("a", "make a"); turn(5) { m.machine.asked != nil }; check(m.machine.asked != nil) } else { m.add(.init(id: UUID(), title: "Backup", text: "Done."), at: now()); turn(1) }
            looks = 0; check(!turn(4) { has() }, "taken with nobody there"); same(looks, 0)
            idle = nil; check(!turn(1.8) { has() }, "taken from under his hands"); check(turn(3) { has() }, "never")
            h?.end()
            app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        }
    }),
    ("waking up and unlocking are one return, and nothing takes a Return before two seconds after it, nor the first key of who comes back", {
        HubPanel.staysHidden = true
        NSApplication.shared.setActivationPolicy(.prohibited)
        for isLocked in [true, false] {
            let y = Yard(listens: false)
            try FileManager.default.createDirectory(atPath: y.home + "/.config/autopilot-app", withIntermediateDirectories: true)
            try #"{"messages": {"staySeconds": \#(isLocked ? 4 : 0), "awayAfter": 3}}"#.write(toFile: y.home + "/.config/autopilot-app/config.json", atomically: true, encoding: .utf8)
            y.chat("a", "busy")
            let app = App(home: y.home, isReal: false), desk = App.ofTests
            var locked = false, idle: Double? = 0
            @MainActor func now() -> Double { CACurrentMediaTime() }
            // nil: somebody touches it all the time; else since when nobody does.
            idle = nil
            // Nobody has typed for a long time: he comes back with the pointer or a finger.
            (app.facts, app.isLocked, app.untouched) = ({ [Render.macBook] }, { locked }, { idle.map { now() - $0 } ?? 0 })
            (app.signs, app.held, app.mayPass, app.front, app.pass) = ({ Keyboard.Signs(sinceKey: 100) }, { .up }, { true }, { 7 }, { _, _ in })
            app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
            turn(5) { app.model != nil }
            guard let m = app.model else { check(false, "no state"); return }
            y.ends("a", "Painted. " + String(repeating: "Both coats are dry by now. ", count: 30))
            turn(6) { app.keyCount == 2 }; check(app.keyCount == 2 && m.machine.hasReturn, "it is not even taken")
            var back = now()
            if isLocked {
                turn(8) { m.arrived.isEmpty }; check(m.arrived.isEmpty)
                (locked, idle) = (true, now()); desk.post(name: NSWorkspace.screensDidSleepNotification, object: nil); turn(0.5)
                // The first event: still locked. The second one: open.
                idle = nil; desk.post(name: NSWorkspace.screensDidWakeNotification, object: nil); turn(1.5); check(m.arrived.isEmpty, "over the lock")
                locked = false; desk.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
                let from = now(); check(turn(4) { !m.arrived.isEmpty }, "it does not come back"); back = now(); check(back - from > 0.9, "after \(back - from)"); same(m.arrived.count, 1)
            } else {
                // It stands there, and Return was caught for it. As soon as nobody is there it is not any more.
                idle = now(); check(turn(6) { app.keyCount == 1 }, "the first Return of who comes back is taken"); check(!m.machine.hasReturn && m.arrived.count == 1)
                turn(0.5); same(app.keyCount, 1); idle = nil; check(turn(1.5) { !m.isAbsent }, "by the keys alone"); back = now()
            }
            check(!turn(1.7) { app.keyCount == 2 }, "taken \(now() - back) after he came back")
            check(turn(2) { app.keyCount == 2 }, "never again")
            if isLocked {
                turn(8) { m.arrived.isEmpty }
                // Once more the same two events, and it has had its second time.
                (locked, idle) = (true, now()); desk.post(name: NSWorkspace.screensDidSleepNotification, object: nil); turn(0.3); idle = nil; desk.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
                locked = false; desk.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil); check(!turn(2.5) { !m.arrived.isEmpty }, "a third time")
            }
            app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        }
    }),
    ("a pointer that only lies where a line comes is not on it: neither Return nor its ten seconds wait for that; one that moves over it is", {
        HubPanel.staysHidden = true
        NSApplication.shared.setActivationPolicy(.prohibited)
        guard Place.choose(NSScreen.screens.map { ScreenFacts($0) }) != nil else { print("skipped, no screen: \(current)"); return }
        let y = Yard(listens: false)
        try FileManager.default.createDirectory(atPath: y.home + "/.config/autopilot-app", withIntermediateDirectories: true)
        try #"{"messages": {"staySeconds": 2}}"#.write(toFile: y.home + "/.config/autopilot-app/config.json", atomically: true, encoding: .utf8)
        y.chat("a", "busy")
        let app = App(home: y.home, isReal: false)
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        turn(5) { app.model != nil }
        guard let m = app.model, let view = app.windows.sheet.contentView else { check(false, "no state"); return }
        m.canShow = true
        // Three seconds since a key, and a Return could not be passed on.
        (app.signs, app.mayPass) = ({ Keyboard.Signs(sinceKey: 3) }, { false })
        @MainActor func enters() { view.mouseEntered(with: NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!) }
        @MainActor func moves(by d: Int64) {
            let e = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: .zero, mouseButton: .left)!
            e.setIntegerValueField(.mouseEventDeltaX, value: d); view.mouseMoved(with: NSEvent(cgEvent: e)!)
        }
        // A hand that was still coming to rest when the line came has not pointed at it either.
        for way in ["lies", "comes to rest", "moves"] {
            let doesMove = way == "moves"
            y.ends("a", "It \(way). " + String(repeating: "Both coats are dry by now. ", count: 30))
            turn(6) { m.machine.sheet == .line }; check(m.machine.sheet == .line, "no line")
            if way == "comes to rest" { moves(by: 3); check(!m.machine.isOnLine, "on it before it stands") }
            // It comes under the pointer, and its window grows there once more. macOS says each time that the pointer entered, and that it moved by nothing.
            enters(); turn(0.6); enters(); moves(by: 0)
            if doesMove { moves(by: 3) }
            var most = 1; turn(4) { most = max(most, app.keyCount); return !m.machine.isOpen }
            check(m.machine.isOpen == doesMove && most == (doesMove ? 2 : 1), "\(way): \(String(describing: m.machine.sheet)), \(most) keys")
            if doesMove { check(m.machine.sheet == .whole) }
            y.chat("a", "busy")
        }
        app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    }),
    ("from the hook to the answer through the whole app: opens by itself, takes the keyboard, a field, Return", {
        HubPanel.staysHidden = true
        NSApplication.shared.setActivationPolicy(.prohibited)
        guard Place.choose(NSScreen.screens.map { ScreenFacts($0) }) != nil else { print("skipped, no screen: \(current)"); return }
        let y = Yard(listens: false)
        let app = App(home: y.home, isReal: false)
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        turn(5) { app.model != nil }
        guard let m = app.model else { check(false, "no state"); return }
        // The real screen may be locked now; the windows are not on it anyway.
        m.canShow = true
        let sheet = app.windows.sheet
        y.chat("a", "waiting")
        var signs = Keyboard.Signs(sinceKey: 0)
        app.signs = { signs }
        app.held = { .alone }
        let h = y.ask("a", "make a")
        turn(5) { m.machine.asked != nil }
        same(m.machine.asked, "c:a")
        turn(0.5)
        check(sheet.isUp && !sheet.canBecomeKey && m.machine.wantsKeys && app.keyCount == 1, "it took the keyboard from somebody who types")
        signs.sinceKey = 3
        turn(5) { m.machine.hasKeys }
        check(sheet.canBecomeKey && m.machine.hasKeys)
        // Return was down when the keyboard came: its repeats and its end do nothing.
        for _ in 0 ..< 3 { strike(sheet, 36, "\r", isDown: true, again: true) }
        strike(sheet, 36, "\r", isDown: false)
        check(m.machine.holdFrom == nil && h.process.isRunning)
        @MainActor func key(_ n: Int) { turn(3) { !m.machine.showsDead }; strike(sheet, n, isDown: true); strike(sheet, n, isDown: false); turn(0.3) }
        key(126); key(125); key(125)      // Up does nothing on the first row; Allow is first here, and Deny is last
        // Whoever goes to another app on this Mac meanwhile is no business of the test's.
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didActivateApplicationNotification, object: NSWorkspace.shared); turn(0.05)
        check(m.machine.hasKeys)
        key(124); turn(3) { sheet.field != nil }   // Right: the reason
        guard let f = sheet.field, let at = m.stage.fieldFrame else { check(false, "no text field: \(m.machine.bar ?? "")"); return }
        check(sheet.canBecomeKey && m.stage.hidesField)
        turn(1)
        let place = m.place.onScreen(m.stage.fieldFrame ?? at)
        near(f.frame.minX + sheet.frame.minX + Design.caret.room, place.minX, 0.6); near(f.frame.width - 2 * Design.caret.room, place.width, 0.6); near(f.frame.minY + sheet.frame.minY, place.minY, 3)
        f.type("Only „small“ ones")
        same(m.field?.words, "Only „small“ ones")
        f.command(#selector(NSResponder.cancelOperation(_:)))
        turn(3) { sheet.field == nil }
        check(sheet.field == nil && sheet.canBecomeKey && !m.stage.hidesField && m.machine.isOpen)
        key(124); turn(3) { sheet.field != nil }   // in use again, with its words
        same(sheet.field?.words, "Only „small“ ones")
        hold(sheet, m)
        // The sheet goes while Return is still down: its repeats and its end stay here.
        m.send(.release, at: CACurrentMediaTime())
        turn(5) { !h.process.isRunning }
        check(h.end(within: 0.1)?.out.contains("They wrote: Only „small“ ones") == true)
        check(sheet.field == nil)
        turn(5) { !m.machine.isOpen }
        check(!m.machine.isOpen && sheet.isUp && sheet.hasKeys && sheet.ignoresMouseEvents)
        strike(sheet, 36, "\r", isDown: true, again: true)
        check(sheet.hasKeys)
        strike(sheet, 36, "\r", isDown: false)
        turn(1) { !sheet.isUp }
        check(!sheet.isUp && !sheet.hasKeys)

        // A letter belongs to the app in front, and the sheet does not ask for the keys again.
        y.chat("a", "waiting")
        let l = y.ask("a", "make d")
        turn(5) { m.machine.hasKeys }
        strike(sheet, 0, "a", isDown: true)
        turn(0.5)
        check(sheet.isUp && !sheet.hasKeys && !m.machine.wantsKeys && m.machine.asked != nil)
        l.end(); y.chat("a", "busy")
        turn(8) { !m.machine.isOpen }
        check(!m.machine.isOpen)

        // With VoiceOver: the strip opens the sheet, and the first press on a sheet that opened by itself counts.
        @MainActor func said(_ p: NSPanel) -> [NSAccessibilityElement] { p.contentView!.accessibilityChildren()!.compactMap { $0 as? NSAccessibilityElement } }
        same(said(app.windows.strip).map { $0.accessibilityRole() }, [.button])
        check(said(app.windows.strip)[0].accessibilityPerformPress() && m.machine.isOpen)
        turn(0.8)
        guard let way = said(sheet).first(where: { $0.accessibilityLabel() == "Open Claude" }) else { check(false, "nothing to hear on the main page"); return }
        check(way.accessibilityRole() == .button && sheet.frame.contains(way.accessibilityFrame()))
        check(said(sheet).contains { $0 === way }, "a line that stays is the same one")
        said(app.windows.strip)[0].accessibilityPerformPress()
        m.send(.clickElsewhere, at: CACurrentMediaTime()); turn(0.5)
        y.chat("a", "waiting")
        signs.sinceKey = 0
        let v = y.ask("a", "make c")
        turn(5) { m.machine.asked != nil }
        signs.sinceKey = 0
        turn(0.8)
        let deny = said(sheet).first { $0.accessibilityLabel()?.hasPrefix("Deny") == true }
        check(deny?.accessibilityRole() == .button && deny?.accessibilityHelp() == "Hold Enter to deny", "\(said(sheet).map { $0.accessibilityLabel() ?? "-" })")
        check(!m.machine.showsBar && deny?.accessibilityPerformPress() == true)
        turn(5) { !v.process.isRunning }
        check(v.end(within: 0.1)?.out.contains("deny") == true)
        turn(5) { !m.machine.isOpen }
        same(said(sheet).count, 0)

        // Quitting: the last entry behind a right click, and the hooks that wait end at once.
        same(app.menu.items.last?.title, "Quit Notch Hub")
        same(app.menu.items.last?.action, #selector(NSApplication.terminate(_:)))
        y.chat("a", "waiting")
        let last = y.ask("a", "make b")
        turn(1)
        check(last.process.isRunning)
        app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        same(last.end(within: 1)?.out, "")
        check(!FileManager.default.fileExists(atPath: y.socket))
        withExtendedLifetime(app) {}
    }),
]

private extension NSBitmapImageRep {
    /// Pixels that are not nearly the same.
    static func differing(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Int {
        guard a.bytesPerRow == b.bytesPerRow, a.pixelsHigh == b.pixelsHigh, let x = a.bitmapData, let y = b.bitmapData else { return -1 }
        return stride(from: 0, to: a.bytesPerRow * a.pixelsHigh, by: a.bitsPerPixel / 8).count { i in (0 ..< 3).contains { abs(Int(x[i + $0]) - Int(y[i + $0])) > 3 } }
    }
}
