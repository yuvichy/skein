import AppKit
import HubCore

/// Connects the model with this Mac: windows, pointer, keys, screens, the state in the background and the Claude app.
@MainActor final class App: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private(set) var model: Model?
    private let home: String
    /// Not in tests: takes keys, listens to clicks elsewhere and opens the Claude app.
    private let isReal: Bool

    private let socket: String?, autopilot: String?, cleaner: Watch.Helper, accounts: Watch.Helper

    /// `autopilot`: its program. A test has none, or a stand-in, and nobody or a stand-in as `cleaner` and for the `accounts`.
    init(home: String, socket: String? = nil, autopilot: String? = nil, cleaner: Watch.Helper = .nobody, accounts: Watch.Helper = .nobody, isReal: Bool = true) {
        (self.home, self.socket, self.autopilot, self.cleaner, self.accounts, self.isReal) = (home, socket, autopilot, cleaner, accounts, isReal)
    }

    private var stagePanel: StagePanel?
    private lazy var onStrip = TouchPanel { [weak self] in self?.touch($0, isStrip: true) }
    private lazy var onSheet = TouchPanel { [weak self] in self?.touch($0, isStrip: false) }
    /// The edge that answers the pointer, on every screen: together with the strip where that hangs.
    private(set) lazy var swells = SwellPanels { [weak self] s in
        guard let self, let model, s.frame == ours, stagePanel?.isUp == true else { return (Swell.Body(s), true) }
        return (model.stage.black, !model.stage.hasSheet)
    }
    private var keys: HotKeys?
    private var watch: Watch?
    private(set) var news: Watch.News?
    private var isListening = false, isAsleep = false, isLookedAt = false
    /// The screens as they were last looked at, which one has the strip, and whether anybody can see them.
    private var all: [ScreenFacts] = [], ours: CGRect?, isSeen = false

    private var link: CADisplayLink?
    private var alarm: Timer?, alarmAt: Double?, minute: Timer?, looks: Timer?, film: Timer?, unlooked: Timer?
    private var elsewhere: Any?
    private var keyboard = Keyboard()
    /// Whether somebody types. Tests say it themselves.
    lazy var signs: () -> Keyboard.Signs = { [isReal] in isReal ? .now : .init() }
    /// Whether Return is held, by the keyboard itself.
    lazy var held: () -> Machine.Held = { [isReal] in isReal ? Keyboard.Signs.held : .up }
    /// Puts a key that was not meant for the sheet into the app in front, where macOS allows this app such a thing already. It is never asked for, so without
    /// that the first key after a take is lost, once. `later`: the keyboard has to be back there first.
    lazy var pass: (CGEvent, _ later: Double) -> Void = { [isReal] e, later in
        guard isReal, let app = NSWorkspace.shared.frontmostApplication, app != .current else { return }
        nonisolated(unsafe) let e = e
        let pid = app.processIdentifier
        if later == 0 { e.postToPid(pid) } else { DispatchQueue.main.asyncAfter(deadline: .now() + later) { e.postToPid(pid) } }
    }
    /// Whether macOS lets this app do that. It can change while the app runs, so it is asked each time, without a prompt.
    lazy var mayPass: () -> Bool = { [isReal] in isReal && CGPreflightPostEventAccess() }
    /// The app in front, and which one that was when the caught Return went down.
    lazy var front: () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier }
    private var returnFor: pid_t?
    /// That Return came through the panel, on the main page: the keyboard has to be back in the app in front first.
    private var returnWasOurs = false
    /// The keyboard was there all the time, unless the page had it.
    private func handOn() {
        guard let returnFor, front() == returnFor, mayPass() else { return }
        for isDown in [true, false] { if let e = CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: isDown) { e.flags = []; pass(e, returnWasOurs ? 0.03 : 0) } }
    }
    /// Whether the Claude app is in front. Tests say it themselves.
    lazy var claudeIsAhead: () -> Bool = { [isReal] in isReal && NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Front.claude }
    /// How long nobody has touched this Mac: no key, no pointer. Tests say it themselves.
    lazy var untouched: () -> Double = { [isReal] in isReal ? CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) : 0 }
    /// Whether some app listens to the microphone. Tests say it themselves.
    lazy var listens: () -> Bool = { [isReal] in isReal && Keyboard.Signs.microphoneRuns }
    private var now: Double { CACurrentMediaTime() }

    /// What an app in a test hears of the Mac: only what the test says. When somebody went to another app on the real one, it lost the keyboard.
    static let ofTests = NotificationCenter()

    func applicationDidFinishLaunching(_ n: Notification) {
        if isReal {
            Pulse.watch()
            // It decides what Return does over a line, and nothing on the screen tells it (docs/keyboard.md).
            FileHandle.standardError.write(Data("\(Date()): started, \(mayPass() ? "with" : "without") the right to post events\n".utf8))
        }
        keys = HotKeys(isReal: isReal) { [weak self] in self?.hotKey($0, isDown: $1, ago: $2) }
        if isReal { microphone = Microphone { [weak self] in self?.heard() } }
        let center = NotificationCenter.default, desk = isReal ? NSWorkspace.shared.notificationCenter : Self.ofTests
        center.addObserver(self, selector: #selector(otherScreens), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.accessibilityDisplayOptionsDidChangeNotification] {
            desk.addObserver(self, selector: #selector(screens), name: name, object: nil)
        }
        desk.addObserver(self, selector: #selector(another), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        desk.addObserver(self, selector: #selector(sleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        desk.addObserver(self, selector: #selector(wake), name: NSWorkspace.screensDidWakeNotification, object: nil)
        center.addObserver(self, selector: #selector(lostKeys), name: NSWindow.didResignKeyNotification, object: onSheet)
        // Nobody sees a sheet over a locked screen. UNDOCUMENTED names, in use since many versions of macOS.
        if isReal { for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(screens), name: Notification.Name(name), object: nil)
        } }
        let watch = Watch(home: home, socket: socket, writes: isReal, autopilot: autopilot, cleaner: cleaner, accounts: accounts) { [weak self] e in DispatchQueue.main.async { self?.arrived(e) } }
        self.watch = watch
        isListening = watch.listen()
        tellFront()
        watch.start()
        // A click can give a film the whole screen, a moment later. Several are one.
        if isReal { NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.clicked == nil else { return }
                let t = Timer(timeInterval: 1, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.clicked = nil; self?.listen() } }
                RunLoop.main.add(t, forMode: .common)
                self.clicked = t
            }
        } }
    }
    private func tellFront() { let a = NSWorkspace.shared.frontmostApplication; watch?.front(a?.bundleIdentifier, a?.processIdentifier ?? 0) }

    /// Every hook that waits ends as if the app had not been there.
    func applicationWillTerminate(_ n: Notification) { keepWords(); watch?.hangUp() }

    /// Tests have their own.
    lazy var unsent: Unsent? = isReal ? Unsent(home: home) : nil
    private var drafts: [String: String] = [:], keepsWords: Timer?
    /// A moment after the last change, as somebody who writes writes on.
    private func noteWords() {
        guard let new = model?.machine.drafts, new != drafts, unsent != nil else { return }
        drafts = new
        guard keepsWords == nil else { return }
        let t = Timer(timeInterval: 1, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.keepWords() } }
        RunLoop.main.add(t, forMode: .common)
        keepsWords = t
    }
    private func keepWords() { stop(&keepsWords); if let model { unsent?.keep(model.machine.drafts) } }

    // MARK: state

    /// What was read while something moves waits until that stands, so that no picture of it comes late; but not for long.
    private var late: Watch.News?, isDue: Timer?
    private func catchUp() {
        stop(&isDue)
        guard let n = late else { return }
        late = nil
        take(n)
    }
    func arrived(_ e: Watch.Event) {
        switch e {
        case let .news(n):
            // The first one that knows what runs decides who gets a row: the sooner the better.
            guard model != nil, link != nil, isSeen, n.isFull ? news?.isFull == true : !n.knows else { stop(&isDue); late = nil; take(n); return }
            late = n
            if isDue == nil {
                let t = Timer(timeInterval: Design.Time.holds, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.catchUp() } }
                RunLoop.main.add(t, forMode: .common)
                isDue = t
            }
        // Before the first state there is no sheet, and the sender hears nothing.
        case let .notice(n): listen(); model?.add(n, at: now)
        case let .tooLate(id): model?.drop(id, at: now)
        case let .ping(line): watch?.alive(line)
        }
    }
    private func take(_ news: Watch.News) {
        let old = self.news
        self.news = news
        guard let model else { screens(); return }
        model.take(news)
        // Something may show in a moment.
        listen(asks: old?.asks != news.asks || old?.state.inbox.waiting != news.state.inbox.waiting || old?.settings != news.settings)
        if model.stage.material != news.settings.material { model.change(material: news.settings.material, at: now); stagePanel?.dress(model.stage) }
        stagePanel?.see(news.settings.glass)
        model.refresh(at: now)
        changed()
    }

    /// What the app in front does with its screen. Tests say it themselves.
    lazy var ahead: () -> Ahead = { [isReal] in isReal ? .now : .init() }
    /// The answer is kept, as each one costs macOS some milliseconds. Asked when another app or space is in front, after a click, before something shows, and
    /// every two seconds while an app has a whole screen and something of ours stands there or waits: a film begins and pauses without a word.
    private var isAhead: Ahead?, clicked: Timer?
    private func listen(asks: Bool = true) {
        guard let model else { return }
        let a = news?.settings.isQuietForVideo != true ? Ahead() : asks ? ahead() : isAhead ?? ahead()
        isAhead = a
        model.hush(a.wantsQuiet, at: now)
        watchFilm()
    }
    private func watchFilm() {
        guard isSeen, isAhead?.fills == true, model?.isWaitedFor == true else { stop(&film); return }
        if film == nil { film = repeating(Design.Time.film) { [weak self] in self?.listen() } }
    }

    @objc private func sleep() { (isAsleep, isSeen) = (true, false); model?.canShow = false; model?.isShut = true; model?.send(.look(.other), at: now); watch?.stop(); rest(); answer() }
    /// Nobody sees it: then nothing in it moves either, and no clock of it runs.
    /// The keyboard is given back: what he writes to unlock it is nobody's here, and afterwards a sheet takes it again by the usual rule.
    private func rest() {
        if onSheet.hasKeys || model?.machine.hasKeys == true { model?.send(.hides, at: now) }
        [stagePanel, onStrip, onSheet].forEach { $0?.down() }
        changed()
        link?.invalidate(); link = nil
        stop(&film)
        catchUp()
    }
    @objc private func wake() { isAsleep = false; screens() }
    /// Tests say it themselves: the real screen may be locked while they run.
    lazy var isLocked: () -> Bool = { (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false }

    // MARK: screens

    /// The user went to another app: a sheet opened with the keys is done.
    @objc private func another() {
        tellFront()
        if let m = model?.machine, m.isOpen, !m.isInside { model?.send(turned, at: now) }
        screens()
    }

    /// He went to something else, or the lock did: it can come to the front and take the keyboard before macOS tells that the screen is locked.
    private var turned: Machine.Event { isLocked() || isReal && NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.loginwindow" ? .hides : .clickElsewhere }

    /// macOS may say so before it knows the new screens itself, so it is looked at once more. After CodeIsland (wxtsky/CodeIsland,
    /// PanelWindowController, commit cf5b429, MIT, THIRD-PARTY.md).
    @objc private func otherScreens() {
        screens()
        DispatchQueue.main.asyncAfter(deadline: .now() + Design.Time.screens) { [weak self] in self?.screens() }
    }
    /// Tests have their own.
    lazy var facts: () -> [ScreenFacts] = { NSScreen.screens.map { ScreenFacts($0) } }

    /// Finds the strip's place again: another screen, another resolution, the lid, full screen, reduced motion.
    @objc private func screens() {
        defer { answer() }
        all = facts()
        let chosen = Place.choose(all)
        let wasSeen = isSeen
        (ours, isSeen) = (chosen?.frame, !isAsleep && !isLocked())
        // Behind the lock nobody reads what the chats write. What a hook asks comes all the same.
        if !isSeen { watch?.stop() } else if !wasSeen { watch?.start() }
        guard let news, let facts = chosen else { hide(); return }
        let place = Place(facts)
        if model == nil {
            let m = Model(place: place, material: news.settings.material, clock: { Clock(now: Date()) })
            m.home = home
            m.take(news)
            m.startsFresh()
            m.feed = Feed.init
            m.handOn = { [weak self] in self?.handOn() }
            m.go = { [weak self] in self?.go($0) }
            m.visit = { [isReal] in if isReal, let url = Self.outside($0) { NSWorkspace.shared.open(url) } }
            m.copy = { [isReal] words in if isReal { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(words, forType: .string) } }
            m.changed = { [weak self] in self?.changed() }
            m.pointer = { [weak self, weak m] in if let self, let m { m.place.inWindow(self.pointer()) } else { .zero } }
            m.held = { [weak self] in self?.held() ?? .up }
            // The reader knows it already, and looks again whenever another app comes to the front.
            m.isInFront = { [weak self] in $0.id == self?.news?.inFront }
            // Whoever has not touched the Mac for so long does not look, wherever the pointer lies.
            m.isAway = { [weak self] in self.map { $0.untouched() >= ClockHand.again } ?? false }
            m.isHere = { [weak self] in self.map { $0.untouched() < Design.Time.here } ?? true }
            m.untouched = { [weak self] in self?.untouched() ?? 0 }
            watch?.serve(m) { CACurrentMediaTime() }
            if let unsent { m.restore(unsent.words) }
            m.catchUp = { [weak self] in self?.catchUp() }
            model = m
            stagePanel = StagePanel(m.stage, glass: GlassPane(news.settings.glass))
            onSheet.key = { [weak self] in self?.keyed($0) ?? false }
            for (p, voices) in [(onStrip, { [weak m] in m?.stripVoices ?? [] }), (onSheet, { [weak m] in m?.sheetVoices ?? [] })] {
                p.voices = voices
                p.onScreen = { [weak m] f in m?.place.onScreen(f) ?? .zero }
                p.press = { [weak self] p in
                    guard let self else { return }
                    self.model?.press(p, at: self.now) { s, then in DispatchQueue.main.asyncAfter(deadline: .now() + s) { [weak self] in if let self { then(self.now) } } }
                }
            }
            if !isListening { m.add(.init(id: UUID(), title: "Nothing can be answered here", text: "Another app has the address to which the chats write."), at: now) }
        }
        guard let model else { return }
        model.stage.reducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        model.stage.isPlain = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency || NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        stagePanel?.see(isOpaque: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency)
        let shows = Place.shows(facts, isFullScreen: NSApp.currentSystemPresentationOptions.contains(.fullScreen))
        (model.canShow, model.isShut) = (shows && isSeen, !isSeen)
        if !model.canShow { model.send(.look(.other), at: now) }
        if model.place != place { model.change(place: place, at: now) } else { model.refresh(at: now) }
        guard shows else { hide(); return }
        guard isSeen else { rest(); return }
        listen()
        changed()
        stagePanel?.up()
        onStrip.up()
    }

    /// The edge answers the pointer on every screen that somebody sees, unless a film has it or it is turned off.
    private func answer() {
        // Nor while Enter is held: no colour lies at any edge then.
        let isOn = isSeen && model?.machine.isQuiet == false && news?.settings.edgeAnswers == true && (model?.machine.holdFrom == nil || swells.all.allSatisfy { $0.stage.isFlush })
        swells.show(on: isOn ? all : [], isStill: model?.stage.reducedMotion ?? false)
    }

    private func hide() {
        model?.canShow = false
        if model?.machine.isOpen == true { model?.send(.hides, at: now) }
        [stagePanel, onStrip, onSheet].forEach { $0?.down() }
    }

    // MARK: whatever changed

    private func changed() {
        guard let model else { return }
        noteWords()
        let m = model.machine
        // Only a line under the strip is no page. Where the pointer lies on the strip one opens in a moment, and what runs is read by then.
        if m.isInside || m.isOpen && m.sheet != .line {
            stop(&unlooked)
            if !isLookedAt { isLookedAt = true; watch?.opened(true) }
        } else if isLookedAt, unlooked == nil {
            let t = Timer(timeInterval: Design.Time.looks, repeats: false) { [weak self] _ in MainActor.assumeIsolated { guard let self else { return }; (self.unlooked, self.isLookedAt) = (nil, false); self.watch?.opened(false) } }
            RunLoop.main.add(t, forMode: .common)
            unlooked = t
        }
        frames()
        write()
        speak()
        answer()
        watchFilm()
        if !m.hasReturn { caughtAt = nil }
        keys?.take(caught(m))
        // What the keyboard is watched for. As long as that is the same, whoever looked last knows when to look again.
        let new = Watched(words: m.typing != nil || m.lost != nil, wants: m.wantsKeys || m.wantsReturn || m.waitsForDown, hasReturn: m.hasReturn, gives: onSheet.hasKeys && !m.hasKeys,
                          isOnLine: m.isOnLine, isAbsent: model.isAbsent, isSeen: model.canShow)
        if !new.wants, !new.hasReturn { isGone = false }
        if new != watched { watched = new; look(in: new.words || new.wants || new.hasReturn || new.gives ? 0 : nil) }
        waitForTouch(isGone || model.isAbsent || m.waitsForTouch)
        if m.isOpen, isSeen, minute == nil { minute = repeating(each) { [weak self] in guard let self else { return }; self.model?.refresh(at: self.now); self.changed() } }
        if !m.isOpen || !isSeen { stop(&minute) }
        if m.isOpen, elsewhere == nil, isReal {
            elsewhere = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated { guard let self else { return }; self.model?.send(.clickElsewhere, at: self.now) }
            }
        } else if !m.isOpen, let e = elsewhere { NSEvent.removeMonitor(e); elsewhere = nil }
        // Beside a reply that is read the pointer is over other apps.
        if m.isReading, strays == nil, isReal {
            strays = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in MainActor.assumeIsolated { self?.reads() } }
        } else if !m.isReading, let e = strays { NSEvent.removeMonitor(e); strays = nil }
        setAlarm()
        move()
    }

    /// Whatever the model waits for has its alarm. One that comes too early, as its time was put off meanwhile, changes nothing, and is set again here.
    private func setAlarm() {
        let at = model?.next
        guard at != alarmAt || alarm?.isValid != true else { return }
        stop(&alarm)
        alarmAt = at
        guard let at else { return }
        let t = Timer(timeInterval: max(0, at - now), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { guard let self else { return }; self.model?.send(.time, at: max(self.now, at)); self.setAlarm() }
        }
        RunLoop.main.add(t, forMode: .common)
        alarm = t
    }
    /// Tests ask when it comes.
    var due: Double? { alarm?.isValid == true ? alarmAt : nil }
    /// How often an open sheet is told the time. Tests do not wait that long.
    var each = 20.0

    private struct Watched: Equatable { var words = false, wants = false, hasReturn = false, gives = false, isOnLine = false, isAbsent = false, isSeen = true }
    private var watched = Watched()
    private var microphone: Microphone?
    /// Some app began or ended to listen: the user dictated until now.
    private func heard() { keyboard.busy(at: now); if watched != Watched(isSeen: watched.isSeen) { look(in: 0) } }
    private func look(in s: Double?) {
        stop(&looks)
        guard let s else { return }
        let t = Timer(timeInterval: s, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.take() } }
        RunLoop.main.add(t, forMode: .common)
        looks = t
    }

    /// Nobody is at the Mac, or somebody came back then. Until he touches it nothing takes the keyboard, or his first key would be for what he has not seen yet.
    private var isGone = false, cameAt = -Double.infinity, hand: Any?, near: Timer?
    /// The first move of the pointer or click says so. A key does not, as macOS tells about it only whoever may read them all: for that one number is looked
    /// at once a second, and nothing else is done.
    private func waitForTouch(_ isOn: Bool) {
        // Where nothing can be shown nothing comes back either.
        if !isOn || model?.canShow != true { if let h = hand { NSEvent.removeMonitor(h); hand = nil }; stop(&near); return }
        if near == nil { near = repeating(Design.Time.near) { [weak self] in if let self, self.untouched() < Design.Time.near { self.touched() } } }
        guard isReal, hand == nil else { return }
        hand = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .rightMouseDown, .scrollWheel]) { [weak self] _ in MainActor.assumeIsolated { self?.touched() } }
    }
    func touched() {
        if let h = hand { NSEvent.removeMonitor(h); hand = nil }
        if isGone { (isGone, cameAt) = (false, now) }
        model?.touched(at: now)
        look(in: 0)
    }

    /// Looks at the keyboard, and again as soon as something can be different.
    private func take() {
        stop(&looks)
        var again = askKeys()
        if let m = model?.machine, onSheet.hasKeys, !m.hasKeys {
            if isReal { keyboard.look(Keyboard.Signs.isDown) }
            frames()
            if onSheet.hasKeys { again = min(again ?? 0.1, 0.1) }
        }
        if let again, looks == nil { look(in: again) }
    }
    /// Takes the keyboard when nobody types, and gives Return back. nil: the next look is due when something is told.
    private func askKeys() -> Double? {
        guard let model else { return nil }
        let m = model.machine
        // Nobody sees what Return would be for: it is given back, one that is down as soon as it is let go. Who comes back gets it taken only when he writes nothing.
        guard model.canShow else { if m.hasReturn { model.send(.spares, at: now) }; return nil }
        if m.typing != nil || m.lost != nil { guard listens() else { return nil }; model.send(.speaks, at: now); return 0.5 }
        let wants = m.wantsKeys || m.wantsReturn || m.waitsForDown
        guard wants || m.hasReturn else { return nil }
        // The first touch after a pause is often a key, one that wakes the screen or a password: it is nobody's here. That the user is back counts as a key.
        let idle = untouched(), isAway = idle >= (model.awayAfter > 0 ? model.awayAfter : Settings.awayAfter)
        if isGone, !isAway { cameAt = now - idle }
        isGone = isAway
        if isGone || m.showsStack && model.isAbsent {
            waitForTouch(true)
            if m.hasReturn { model.send(.spares, at: now) }
            return Design.Time.again
        }
        // Counted before the look, so that a key in between is one too many and not one too few.
        let before = HotKeys.downs()
        var signs = signs()
        if microphone?.runs == true { signs.listens = true }
        if !m.hasReturn { signs.sinceKey = min(signs.sinceKey, now - max(cameAt, m.wantsReturn ? model.backAt ?? cameAt : cameAt)) }
        var isFree = wants && keyboard.isFree(signs, at: now)
        // To be sure it is asked once more right before.
        if isFree, !offersDown, listens() { keyboard.busy(at: now); isFree = false }
        // Nor does a line take a Return that would be lost: however long he thinks, it may be the one that sends what he wrote. Under the pointer it is about the line.
        let isSpared = (m.hasReturn || m.wantsReturn && isFree) && !m.isOnLine && !passes()
        // The user writes to the app in front again, so the next Return is for that. The one that just went down here is told in a moment.
        if m.hasReturn, m.holdFrom == nil, signs.isDown || signs.listens || signs.sinceKey < now - (caughtAt ?? now), held() != .alone { model.send(.typesElsewhere, at: now); return nil }
        if m.hasReturn, isSpared, m.holdFrom == nil, held() != .alone { model.send(.spares, at: now); return Design.Time.asks }
        offersDown = m.waitsForDown && isFree
        keys?.take(caught(m))
        if m.wantsKeys || m.wantsReturn && !isSpared, isFree { if m.wantsReturn { (caughtAt, downs) = (now, before) }; model.send(.keys, at: now); return 0.5 }
        // While a key is caught that may be meant for the app in front, whoever writes there gets it back at once.
        if m.hasReturn { return Design.Time.look }
        if offersDown || signs.isDown || signs.listens && microphone == nil { return 0.1 }
        return isSpared ? Design.Time.asks : signs.listens ? nil : max(0.02, keyboard.wait(signs, at: now))
    }
    private func passes() -> Bool {
        if let r = right, now - r.at < Design.Time.asks { return r.is_ }
        right = (mayPass(), now)
        return right!.is_
    }
    private var right: (is_: Bool, at: Double)?
    /// The keys that are taken alone, whoever has the keyboard; and since when Return is.
    private func caught(_ m: Machine) -> Set<HotKeys.Pressed> { Set([m.hasReturn ? .enter : nil, offersDown && m.waitsForDown ? .down : nil].compactMap { $0 }) }
    private var offersDown = false, caughtAt: Double?
    /// How many keys had gone down when Return was taken, or when it went down last.
    private var downs: UInt32 = 0
    /// The panel has the keys as long as the machine says so, and longer while one of them is down: else its repeats and its end would
    /// reach the app behind.
    private func holdKeys(_ sheet: Bool) {
        guard let m = model?.machine else { return }
        if m.hasKeys, sheet { if !onSheet.hasKeys { onSheet.takeKeys() } } else if onSheet.hasKeys, keyboard.held.isEmpty { onSheet.giveKeys() }
    }

    /// Puts the real text field where the stage shows one in use, and takes it away again.
    private func write() {
        guard let model else { return }
        guard let row = model.field, let f = model.stage.fieldFrame else {
            if onSheet.field != nil { onSheet.end(); writes = nil; model.stage.hidesField = false }
            return
        }
        let on = model.place.onScreen(f).offsetBy(dx: -onSheet.frame.minX, dy: -onSheet.frame.minY)
        if writes != row.key {
            let field = Writing(look: model.stage.fieldLook, face: model.stage.fieldFace) { [weak self] t in
                guard let self, let model = self.model else { return }
                switch t {
                case let .wrote(words): self.wrote = words; model.send(.wrote(words), at: self.now)
                case let .key(k): model.send(.key(k), at: self.now)
                case .release: model.send(.release, at: self.now)
                }
            }
            (writes, wrote) = (row.key, row.words)
            model.stage.hidesField = true
            onSheet.begin(field, on: on, row.words, label: row.label)
        } else {
            // Its words were taken, or came back.
            if row.words != wrote { wrote = row.words; onSheet.field?.begin(row.words, label: row.label) }
            onSheet.field?.lie(on: on)
        }
    }
    /// The draft that the text field has, and its words as they were last told.
    private var writes: String?, wrote = ""
    @objc private func lostKeys() {
        guard onSheet.hasKeys else { return }
        onSheet.lostKeys()
        keyboard.lost()
        model?.send(turned, at: now)
    }

    /// The showing window is as large as the sheet only while there is one or may soon be, so that nothing lies over the screen
    /// all day.
    private func frames() {
        guard let model, let stagePanel else { return }
        let p = model.place, stage = model.stage
        // As far as something of it reaches, with its shadow: the system mixes all of a window into the screen, also where it is empty. The page has its room as
        // soon as the pointer comes, so that no window grows in the first picture of it, and while something moves it never gets less.
        let isOpen = stage.hasSheet || model.machine.isInside, needs = isOpen ? min(p.lowest, max(stage.deepest, p.band + Design.Panel.height)) + Design.Sheet.margin : p.band + Design.Strip.corner
        let height = isOpen && link != nil ? max(needs, stagePanel.frame.height) : needs
        stagePanel.lie(on: p.onScreen(CGRect(x: 0, y: 0, width: p.width, height: height)))
        onStrip.lie(on: p.onScreen(CGRect(x: p.black.lowerBound, y: 0, width: p.black.upperBound - p.black.lowerBound, height: p.band)))
        // Where nobody can see the sheet nobody can click it or write into it either, whatever is told meanwhile.
        if model.canShow, let sheet = stage.sheetFrame {
            // Up to the strip, so that the way from one to the other is no way out.
            onSheet.lie(on: p.onScreen(CGRect(x: sheet.minX, y: p.band, width: sheet.width, height: sheet.maxY - p.band)))
            if !onSheet.isUp { onSheet.up() }
            onSheet.ignoresMouseEvents = false
            holdKeys(true)
        } else if onSheet.isUp {
            holdKeys(false)
            // Nobody sees it or can click it, but it still has the keyboard.
            if onSheet.hasKeys { onSheet.ignoresMouseEvents = true; return }
            onSheet.down()
            // The window that goes does not say that the pointer left it.
            if !onStrip.has(NSEvent.mouseLocation) { model.send(.leave, at: now) }
        }
    }

    // MARK: time

    /// The screen's own clock runs only while something moves.
    private func move() {
        guard link == nil, isSeen, let model, let view = stagePanel?.contentView else { return }
        // One picture shows whether anything moves at all.
        guard model.stage.tick(CACurrentMediaTime()) else { model.hear(); stands(); return }
        // A window that is not on the screen gets no frames. In tests they come from the screen itself.
        link = HubPanel.staysHidden ? NSScreen.main?.displayLink(target: self, selector: #selector(tick)) : view.displayLink(target: self, selector: #selector(tick))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link?.add(to: .main, forMode: .common)
    }
    @objc private func tick(_ l: CADisplayLink) {
        guard let model else { return }
        let moves = model.stage.tick(l.targetTimestamp)
        swells.look()
        if onSheet.field != nil { write() }
        model.hear()
        if moves { return }
        l.invalidate()
        link = nil
        stands()
        catchUp()
    }
    private func stands() { frames(); speak(); swells.look() }
    private func speak() { onStrip.speak(); onSheet.speak() }
    private func repeating(_ s: Double, _ f: @escaping @MainActor () -> Void) -> Timer {
        let t = Timer(timeInterval: s, repeats: true) { _ in MainActor.assumeIsolated { f() } }
        t.tolerance = s / 5
        RunLoop.main.add(t, forMode: .common)
        return t
    }
    private func stop(_ t: inout Timer?) { t?.invalidate(); t = nil }

    // MARK: pointer and keys

    /// Where the pointer is by now, and when that was said last: at most once for each picture of the screen, and before anything else it does.
    private var moved: (p: CGPoint, isStrip: Bool)?, movedAt = -Double.infinity
    /// Tests hear it.
    var onMove: ((CGPoint) -> Void)?
    /// Tests say it.
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    private var strays: Any?
    private func reads() { if let model { model.reads(model.place.inWindow(pointer()), at: now) } }
    private func tellMove() {
        guard let model, let m = moved else { return }
        (moved, movedAt) = (nil, now)
        onMove?(m.p)
        if model.machine.isReading {
            model.reads(model.place.inWindow(m.p), at: now)
            guard model.machine.isInside else { return }
        }
        if !m.isStrip, model.machine.sheet == .line { model.send(.enterSheet, at: now) }
        model.send(.move(m.isStrip ? nil : model.row(at: model.place.inWindow(m.p))), at: now)
    }

    func touch(_ t: TouchPanel.Touch, isStrip: Bool) {
        guard let model, model.canShow else { return }
        // The system says nothing of our own windows to `hand`.
        if near != nil { touched() }
        if case let .move(p) = t {
            let isLate = moved != nil, wait = movedAt + Design.Time.picture - now
            moved = (p, isStrip)
            if wait <= 0 { tellMove() } else if !isLate { DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in self?.tellMove() } }
            return
        }
        tellMove()
        // The window goes from the page to the reply under a pointer that rests.
        if model.machine.isReading {
            switch t { case .enter, .leave: reads(); return; default: break }
        }
        func row(_ p: CGPoint) -> String? { isStrip ? nil : model.row(at: model.place.inWindow(p)) }
        switch t {
        // macOS says it also when a line only came under a pointer that lies there. If it is on its way, it moves in a moment.
        case .enter: if isStrip || model.machine.sheet != .line { model.send(isStrip ? .enter : .enterSheet, at: now) }
        case .leave:
            // From the strip to the sheet the pointer leaves one window and enters the other.
            let p = pointer()
            if !onStrip.has(p), !onSheet.has(p) { model.send(.leave, at: now) }
        case .move: break
        case let .press(p): if !isStrip { model.send(.press(row(p)), at: now) }
        case let .click(p): model.send(isStrip ? .clickStrip : .click(row(p)), at: now)
        case let .grab(p): if let row = row(p) { model.send(.lift(row), at: now) }
        case let .carry(p): model.carry(to: model.place.inWindow(p), at: now)
        case let .drop(p): model.send(.drop(isInside: onStrip.has(p) || onSheet.has(p)), at: now)
        case let .menu(e): if let v = (isStrip ? onStrip : onSheet).contentView { pop(menu, e, v) }
        case let .wheel(p, d):
            let x = model.place.inWindow(p).x
            model.scroll(x < (model.place.left.x + model.place.left.width + model.place.right.x) / 2 ? .left : .right, by: -d, at: now)
        }
    }

    /// A right click on strip or sheet: the two switches of the first version, and the one way to end it by hand. An app without Dock and
    /// menu bar has no other place for them.
    private(set) lazy var menu: NSMenu = {
        let m = NSMenu()
        for (title, s) in [("Notifications", Settings.Switch.notifies), ("Quiet During Full-Screen Video and Games", .quietForVideo)] {
            let i = NSMenuItem(title: title, action: #selector(flip), keyEquivalent: "")
            (i.target, i.representedObject) = (self, s.rawValue)
            m.addItem(i)
        }
        m.addItem(.separator())
        let i = NSMenuItem(title: "Quit Notch Hub", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        i.target = NSApp
        m.addItem(i)
        return m
    }()
    /// Tests see it here, and none comes on the screen.
    lazy var pop: (NSMenu, NSEvent, NSView) -> Void = { [isReal] menu, e, v in if isReal { NSMenu.popUpContextMenu(menu, with: e, for: v) } }
    /// Asked by macOS each time the menu opens: the file says what holds, not what was clicked last.
    func validateMenuItem(_ i: NSMenuItem) -> Bool {
        guard let s = Self.meant(i) else { return true }
        let its = Settings(home: home)
        i.state = its[s] ? .on : .off
        return s != .quietForVideo || its.notifies
    }
    @objc private func flip(_ i: NSMenuItem) {
        guard let s = Self.meant(i) else { return }
        do {
            try Settings.set(s, !Settings(home: home)[s], home: home)
        } catch {
            model?.add(.init(id: UUID(), title: "Nothing changed", text: "The settings file can't be read. Ask Claude to repair it."), at: now)
        }
    }
    private static func meant(_ i: NSMenuItem) -> Settings.Switch? { (i.representedObject as? String).flatMap(Settings.Switch.init) }

    private func hotKey(_ what: HotKeys.Pressed, isDown: Bool, ago: Double) {
        if near != nil { touched() }
        switch what {
        case .shortcut: if isDown { model?.send(.shortcut, at: now) }
        case .down: if isDown { model?.send(.key(.down), at: now) }
        // It goes down anew, so it was up, whatever was heard of that.
        case .enter:
            // It waited while the app was busy, as in `keyed`: whatever it was for, it is too late to hand it on. If it is not the only key since, `ago` is
            // the age of another one, and Return would arrive behind that.
            let all = HotKeys.downs(), isAlone = all &- downs == (isDown ? 1 : 0)
            downs = all
            if isDown, ago > Design.Time.blind || !isAlone { return }
            if !isAlone { model?.send(.look(.other), at: now) }
            if isDown { (returnFor, returnWasOurs) = (front(), false); model?.send(.look(model?.machine.holdFrom == nil ? .up : .other), at: now) }; model?.send(isDown ? .key(.press) : .release, at: now)
        }
    }

    /// What a key writes, without the signs that stand for arrows and the like.
    static func letters(_ s: String?) -> String { String(String.UnicodeScalarView((s ?? "").unicodeScalars.filter { $0.value >= 0x20 && $0.value != 0x7F && !(0xF700 ... 0xF8FF).contains($0.value) })) }
    private static let known: [Int: Key] = [126: .up, 125: .down, 123: .left, 124: .right, 36: .press, 76: .press, 53: .escape]

    /// A key while the panel has the keyboard.
    private func keyed(_ e: NSEvent) -> Bool {
        guard let model else { return false }
        let with = e.modifierFlags.intersection([.command, .control, .option, .shift])
        if e.type == .flagsChanged { if !with.isEmpty { model.send(.look(.other), at: now) }; return false }
        let code = Int(e.keyCode), isReturn = Self.known[code] == .press
        if e.type == .keyUp {
            keyboard.key(code, isDown: false)
            if isReturn { model.send(.release, at: now) } else { changed() }
            return onSheet.field == nil || isReturn
        }
        // Whatever was heard of the pointer: before a key counts for a reply it is looked at.
        reads()
        // Return counts only alone.
        var k = Self.known[code]
        if with == .option, k == .up || k == .down { k = k == .up ? .raise : .lower } else if !(isReturn ? with : with.subtracting(.shift)).isEmpty { k = nil }
        if k == .press, !e.isARepeat {
            // It waited while the app was busy: pressed for what stood there before.
            if now - e.timestamp > Design.Time.blind { return true }
            // It goes down anew, so it was up, whatever was heard of that.
            model.send(.look(model.machine.holdFrom == nil ? .up : .other), at: now)
            (returnFor, returnWasOurs) = (front(), true)
        }
        // In a field in use all keys belong to the text.
        if onSheet.field != nil {
            if k == .press { keyboard.key(code, isDown: true) } else { model.send(.look(.other), at: now) }
            return isReturn && !with.isDisjoint(with: [.command, .control])
        }
        // Tab begins to write, too, for those who dictate.
        let words = with.isDisjoint(with: [.command, .control]) ? Self.letters(e.characters) : "", said = words.isEmpty && code != 48 ? nil : words
        guard model.machine.hasKeys ? model.machine.takes(k, said) : k != nil && !model.machine.isAway else {
            // A key that is still down from before is never typed into the app in front: it went down here, and there it would act again and again.
            if e.isARepeat { return true }
            let copy = e.cgEvent?.copy()
            model.send(.typesElsewhere, at: now)
            if let copy, mayPass() { pass(copy, 0.03) }
            return true
        }
        keyboard.key(code, isDown: true)
        switch k {
        // Held, Space would tick and untick.
        case nil: if !e.isARepeat { model.send(.type(words), at: now) }
        case .press?: model.send(e.isARepeat ? .still : .key(.press), at: now)
        case let k?: model.send(.key(k), at: now)
        }
        return true
    }

    // MARK: for tests

    var keyCount: Int { keys?.count ?? 0 }
    var windows: (stage: HubPanel?, strip: HubPanel, sheet: TouchPanel) { (stagePanel, onStrip, onSheet) }

    // MARK: the Claude app

    /// What a click on a link in a reply may open: a page of the web, or a letter. No other address of a text does anything.
    static func outside(_ address: String) -> URL? { URL(string: address).flatMap { ["https", "http", "mailto"].contains($0.scheme?.lowercased()) ? $0 : nil } }

    /// `claude://code/continue?session=...` brings the Claude app to the front with exactly that chat. This link is
    /// UNDOCUMENTED: tried by hand on Dec 25, 2026 with version 20.3155.1, so it can stop working with any update.
    /// `claude://code/new?q=...` (a new chat with an idea filled in) is documented. Nothing but `claude://` is opened, and what
    /// the strip says afterwards is only what the system answered: it took the address, or it did not.
    static func inClaude(_ address: String) -> URL? { URL(string: address).flatMap { $0.scheme == "claude" ? $0 : nil } }
    private func go(_ address: String) {
        // A held Enter closed the page to lead back to Claude, and Claude is in front: there is nothing more to do or to say. A reply that was read
        // goes only when it is told that Claude is there.
        if address == Machine.claude, model?.machine.isReading != true, claudeIsAhead() { return }
        guard let url = Self.inClaude(address) else {
            let done: @MainActor @Sendable (Bool) -> Void = { [weak self] in if let self { self.model?.send(.went($0), at: self.now) } }
            // What a chat showed: a page in the browser, a file as Finder would open it.
            switch Lead.of(address, shown: news.map { Lead.shown($0.state) } ?? []) {
            case let .open(url)?: open(url, done)
            case let .reveal(url)?: reveal(url); done(true)
            case nil: done(false); watch?.missed()
            }
            return
        }
        let chat = news?.state.chats.first { $0.openURL == address }, other = chat?.otherURL.flatMap { Self.inClaude($0) }
        open(url) { [weak self] worked in
            guard let self else { return }
            guard let other else { self.model?.send(.went(worked), at: self.now); return }
            guard worked else { self.open(other) { [weak self] in if let self { self.model?.send(.went($0), at: self.now) } }; return }
            self.model?.send(.went(true), at: self.now)
            // The app takes any address of its own, also one it does not know. Then another chat has the focus a moment later.
            DispatchQueue.main.asyncAfter(deadline: .now() + Design.Time.arrives) { [weak self] in
                guard let self, let there = self.focused(), there != chat?.hostSessionId else { return }
                self.open(other) { _ in }
            }
        }
    }
    /// Tests say themselves what the system does with an address, and which chat has the focus then.
    lazy var open: (URL, @escaping @MainActor @Sendable (Bool) -> Void) -> Void = { [isReal] url, done in
        guard isReal else { done(false); return }
        NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration()) { _, error in let worked = error == nil; DispatchQueue.main.async { done(worked) } }
    }
    lazy var reveal: (URL) -> Void = { [isReal] in if isReal { NSWorkspace.shared.activateFileViewerSelecting([$0]) } }
    lazy var focused: () -> String? = { [home] in Front.focused(home: home) }
}
