import AppKit

@MainActor let quietTests: [Test] = [
    ("quiet for a film and for a game that fill the screen, never for work", {
        check(Ahead(fills: true, keepsAwake: true).wantsQuiet && Ahead(fills: true, isGame: true).wantsQuiet)
        check(!Ahead(fills: true).wantsQuiet && !Ahead(keepsAwake: true, isGame: true).wantsQuiet && !Ahead().wantsQuiet)
        for (kind, isGame) in [("public.app-category.games", true), ("public.app-category.puzzle-games", true), ("public.app-category.developer-tools", false), ("games", false), (nil, false)] { same(Ahead.isGame(kind), isGame) }
    }),
    ("the display is kept awake by the app itself or a helper in it, not by what somebody started there; Claude, terminals and editors never have a film", {
        // As `caffeinate -d` in a chat or a terminal.
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sleep"); p.arguments = ["20"]
        try p.run(); defer { p.terminate() }
        let child = p.processIdentifier, me = getpid(), film = ["LSApplicationCategoryType": "public.app-category.video"]
        check(Front.isBelow(child, me))
        func ahead(_ awake: [pid_t], bundle: String? = "/Applications/Garden.app", id: String = "garden", _ info: [String: Any]) -> Ahead { .of((me, id, bundle), info, awake: awake) }
        same(ahead([child], film), Ahead(fills: true)); same(ahead([], film), Ahead(fills: true))
        check(ahead([me], film).wantsQuiet && ahead([me], bundle: nil, [:]).wantsQuiet)
        // A browser shows a film in a process of its own, whose program lies in the browser.
        check(ahead([child], bundle: "/bin", film).wantsQuiet && !ahead([child], bundle: "/bi", film).wantsQuiet && !ahead([child], bundle: nil, film).wantsQuiet)
        let shell = ["CFBundleDocumentTypes": [["CFBundleTypeRole": "Viewer"], ["CFBundleTypeRole": "Shell"]]]
        for (id, info) in [(Front.claude, film), ("orrery", ["LSApplicationCategoryType": "public.app-category.developer-tools"]), ("kiln", shell)] as [(String, [String: Any])] {
            check(!ahead([me], id: id, info).wantsQuiet, id)
        }
        check(ahead([], ["LSApplicationCategoryType": "public.app-category.games"]).wantsQuiet)
        // What macOS' own terminal says of itself.
        let terminal = Bundle(path: "/System/Applications/Utilities/Terminal.app")
        check(terminal != nil && !ahead([me], id: "terminal", terminal?.infoDictionary ?? film).wantsQuiet)
    }),
    ("who keeps the display awake, and for whom", {
        let a = "AssertType", of = "AssertionOnBehalfOfPID"
        same(Ahead.awake([7: [[a: "NoDisplaySleepAssertion"]], 8: [[a: "PreventUserIdleSystemSleep"]], 9: [[a: "PreventUserIdleDisplaySleep", of: Int32(12)], [:]]]).sorted(), [7, 12])
        // The real question can be asked, whatever its answer is just now.
        _ = NSApplication.shared
        let now = Ahead.now
        check(now.fills || !now.wantsQuiet)
    }),
    ("the settings: what the file says, what it says when it says nothing, and a change leaves the rest alone", {
        let home = "/tmp/nh-set-\(getpid())", file = home + "/.config/autopilot-app/config.json"
        defer { try? FileManager.default.removeItem(atPath: home) }
        func written() -> String { (try? String(contentsOfFile: file, encoding: .utf8)) ?? "" }
        var s = Settings(home: home)
        check(s.notifies && s.isQuietForVideo)
        try Settings.set(.quietForVideo, false, home: home)
        s = Settings(home: home)
        check(s.notifies && !s.isQuietForVideo)
        try #"{"look": {"material": "glass"}, "cap": 1.5, "notifications": {"on": false, "later": [1]}}"#.write(toFile: file, atomically: true, encoding: .utf8)
        s = Settings(home: home)
        check(!s.notifies && s.isQuietForVideo && s.material == .glass)
        try Settings.set(.notifies, true, home: home)
        s = Settings(home: home)
        check(s.notifies && s.material == .glass && written().contains("1.5") && written().contains("later"), written())
        // This one stands beside the material.
        check(s.edgeAnswers)
        try Settings.set(.edgeAnswers, false, home: home)
        s = Settings(home: home)
        check(!s.edgeAnswers && s.notifies && s.material == .glass && written().contains("later"), written())
        // How long a finished message stays.
        same(s.stays, 10)
        for (n, stays) in [("0", 0.0), ("25", 25), ("2.5", 2.5), ("-3", 10), ("true", 10), (#""soon""#, 10), ("null", 10)] {
            try #"{"messages": {"staySeconds": \#(n)}}"#.write(toFile: file, atomically: true, encoding: .utf8)
            same(Settings(home: home).stays, stays)
            try #"{"messages": {"awayAfter": \#(n)}}"#.write(toFile: file, atomically: true, encoding: .utf8)
            same(Settings(home: home).awayAfter, stays == 10 ? 120 : stays); same(Settings(home: home).stays, 10)
        }
        // How much is seen through the glass. What is missing or unknown is as clear as it gets.
        for (look, sight) in [("", Sight.clear), (#""glass": "deep""#, .deep), (#""glass": "middle""#, .middle), (#""glass": "clear""#, .clear), (#""glass": "frosted""#, .clear), (#""glass": 3"#, .clear)] {
            try #"{"look": {\#(look)}}"#.write(toFile: file, atomically: true, encoding: .utf8)
            same(Settings(home: home).glass, sight)
        }
        same(Settings(home: home + "/none").glass, .clear); same(Stage(place: Place(Render.macBook), material: .blend).panel.sight, .clear)
        // A file with a mistake in it is the user's, and stays as it is.
        for broken in [#"{"look": "#, "[]", #"{"notifications": 3}"#] {
            try broken.write(toFile: file, atomically: true, encoding: .utf8)
            check(Settings(home: home).notifies)
            check((try? Settings.set(.notifies, false, home: home)) == nil); same(written(), broken)
        }
        // A link stays a link.
        let real = home + "/real.json"
        try "{}".write(toFile: real, atomically: true, encoding: .utf8)
        try FileManager.default.removeItem(atPath: file)
        try FileManager.default.createSymbolicLink(atPath: file, withDestinationPath: real)
        try Settings.set(.notifies, false, home: home)
        check(!Settings(home: home).notifies && (try? FileManager.default.destinationOfSymbolicLink(atPath: file)) == real)
    }),
    ("the app asks before it shows anything, and looks again until the film is over", {
        HubPanel.staysHidden = true
        NSApplication.shared.setActivationPolicy(.prohibited)
        let y = Yard(listens: false), app = App(home: y.home, isReal: false)
        app.facts = { [Render.macBook] }
        var ahead = Ahead(fills: true, keepsAwake: true)
        app.ahead = { ahead }
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        turn(5) { app.model != nil }
        guard let m = app.model else { check(false, "no state"); return }
        m.canShow = true
        turn(1) { m.machine.isQuiet }
        m.add(.init(id: UUID(), title: "Backup failed", text: "The disk is full."), at: CACurrentMediaTime())
        turn(0.5)
        check(m.machine.isQuiet && !m.machine.isOpen)
        ahead = Ahead(fills: true)
        check(turn(4) { m.machine.sheet == .line }, "nobody looked again")
        ahead = Ahead(fills: true, keepsAwake: true)
        check(turn(4) { !m.machine.isOpen })
        // The setting is read again while the app runs.
        try Settings.set(.quietForVideo, false, home: y.home)
        check(turn(5) { m.machine.sheet == .line })
    }),
    ("a right click turns notifications off and on again, and the page still says what happens", {
        HubPanel.staysHidden = true
        NSApplication.shared.setActivationPolicy(.prohibited)
        let y = Yard(listens: false), app = App(home: y.home, isReal: false)
        app.facts = { [Render.macBook] }
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        turn(5) { app.model != nil }
        guard let m = app.model else { check(false, "no state"); return }
        let menu = app.menu, film = "Quiet During Full-Screen Video and Games"
        same(menu.items.map(\.title), ["Notifications", film, "", "Quit Notch Hub"])
        /// As it looks when it opens: with a check mark or without, and "-" where it cannot be chosen.
        func looks() -> [String] { menu.update(); return menu.items.prefix(2).map { ($0.state == .on ? "on" : "off") + ($0.isEnabled ? "" : " -") } }
        same(looks(), ["on", "on"])
        check(m.notifies)
        menu.performActionForItem(at: 0)
        same(looks(), ["off", "on -"])
        // The app looks at its file every second.
        check(turn(2) { !m.notifies }, "still on after two seconds")
        menu.performActionForItem(at: 0)
        same(looks(), ["on", "on"])
        check(turn(2) { m.notifies })
        app.ahead = { Ahead(fills: true, keepsAwake: true) }
        App.ofTests.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        check(turn(1) { m.machine.isQuiet }, "a film, and not quiet")
        menu.performActionForItem(at: 1)
        same(looks(), ["on", "off"])
        check(turn(2) { !m.machine.isQuiet }, "still quiet after two seconds")
        // A file that cannot be read stays as it is, and the user hears why nothing changed.
        let file = y.home + "/.config/autopilot-app/config.json"
        try #"{"look": "#.write(toFile: file, atomically: true, encoding: .utf8)
        m.canShow = true
        menu.performActionForItem(at: 0)
        same(looks(), ["on", "on"])
        same(try String(contentsOfFile: file, encoding: .utf8), #"{"look": "#)
        check(turn(2) { m.machine.sheet == .line }, "nobody says that nothing changed")
        withExtendedLifetime(app) {}
    }),
]
