import Foundation

// What keys and pointer do, as a machine without a window: events and the time go in, effects
// come out, and what the sheet shows is read from it. Everything that waits is a time in here, `next` says when to call again.

/// raise, lower: Option with an arrow moves the idea that has the bar.
enum Key { case up, down, left, right, press, escape, raise, lower }

struct Machine: Equatable {
    enum Event: Equatable {
        /// The pointer is on strip or sheet, or left both.
        case enter, leave
        /// It is on the window under the strip. For a line only said after a real move: a line often comes where the pointer lies.
        case enterSheet
        /// It really moved, over the row with this key or over none.
        case move(String?)
        /// The button went down over the row with this key; it was let go over this one.
        case press(String?), click(String?)
        case clickStrip, clickElsewhere
        /// Nobody can see it for now: the screen is locked or asleep, or a film fills one without a notch.
        case hides
        case key(Key)
        /// Return is still down: it repeats, or it went down before the sheet had the keys.
        case still
        /// Return was let go.
        case release
        /// What the keyboard itself says while Return is held. Only this lets a hold ripen, never the time alone: the end of a key does not always
        /// arrive (AppKit keeps it while Command is down).
        case look(Held)
        /// The shortcut that works everywhere.
        case shortcut
        /// Nobody was typing: the keyboard came to the sheet, or Return alone to what came.
        case keys
        /// A key that is none of the sheet's: the user is writing to the app in front.
        case typesElsewhere
        /// The same with the letter it wrote. Whoever has turned to the sheet writes here with it.
        case type(String)
        /// The words in the field that is in use.
        case wrote(String)
        /// Return is given back for now, as a short one would be lost; nobody typed.
        case spares
        /// The microphone is in use: whoever dictates here is writing.
        case speaks
        /// The pointer takes the row with this key along, and lets it go again, on strip or sheet or beside them.
        case lift(String), drop(isInside: Bool)
        /// Chats that need the user: they take the middle by themselves, one after the other.
        case news([String])
        /// Finished chats and notices: one line each, and nothing opens.
        case arrived([String])
        /// All that a chat of the page said last stands there now, by the user's hand.
        case opens(String)
        /// A film or a game begins: nothing of it shows any more. It ends: what waited is there again.
        case quiet(Bool)
        /// The user turned notifications off: nothing that came by itself is asked any more.
        case silent
        /// The Claude app took the address, or nothing did.
        case went(Bool)
        case time
    }
    /// alone: Return is down and nothing else. other: some other key is, too, or the hold cannot count for another reason.
    enum Held: Equatable { case alone, up, other }
    enum Effect: Equatable {
        case go(String), copy(String)
        /// This chat is to be spread out; all that it said last is to be read.
        case spread(String), read(String)
        case answer(UUID, Answer)
        case reply(String, String)
        case seen(String)
        /// The question of this item was put off: it is not asked again, also not after a new start of the app.
        case later(String)
        case change(Change)
        /// Something of autopilot, asked at this item; and a start of the idea with this key.
        case order(Order, String), start(String)
        /// A new chat about this idea.
        case work(String)
        /// The idea of this item goes up or down by one place.
        case shift(String, by: Int)
        /// It was let go at a place in the sheet.
        case drop(String)
        /// Up and down at the end of a column: show its very end.
        case scrollToEnd(Side, isTop: Bool)
        /// By most of what can be seen.
        case scroll(Side, isUp: Bool)
        /// To the chosen answer.
        case showBar
        /// The short Return that was caught for what came was meant for the app in front.
        case handOn
    }
    /// Where the bar wants to be when the next page is there: on what is asked first, else on this item; or on an item that was
    /// just folded, or unfolded: then on the first thing to do in it, not on its name.
    /// lead: on the answer that was chosen here before, at once.
    private enum Wish: Equatable { case first(String?), item(String, isOpen: Bool), lead }

    /// middle: the question of this chat, and nothing else can be reached. clock: autopilot is about to start something, and the user
    /// can step in. line: what came stands under the strip, one line each. whole: the same, all of it.
    enum Sheet: Equatable { case hub, clock, line, whole, middle(String) }
    private(set) var sheet: Sheet? {
        // A line that comes now has not been pointed at, wherever the pointer lies.
        didSet { if sheet == .line, oldValue != .line, oldValue != .whole { isOnLine = false } }
    }
    var isOpen: Bool { sheet != nil }
    /// What came and was not dismissed yet, the oldest first. Return, held and let go, takes it away.
    private(set) var stack: [String] = []
    /// What a chat only told ("a:") goes back into the notch by itself after so many seconds in which the user could read it; 0: never. `left`: how many
    /// each line still has. `ranAt`: they run since then. `againAt`: nobody is at the Mac, and it is looked again.
    var stays = Settings.stays
    private var left: [String: Double] = [:], ranAt: Double?, againAt: Double?, kept: Set<String> = []
    /// The lines that leave by themselves. While one stands there the strip belongs to its reply; above lines that stay it leads to the main page as ever, or
    /// a chat that waits in Claude would keep that shut for good.
    private var leaving: [String] { stays > 0 ? stack.filter { $0.hasPrefix("a:") && !kept.contains($0) } : [] }
    private var takesStrip: Bool { sheet == .line && !leaving.isEmpty }
    private(set) var isQuiet = false
    var showsStack: Bool { sheet == .line || sheet == .whole }
    /// Nothing of it is open.
    private var isAtRest: Bool { sheet == nil || sheet == .line }
    /// A countdown runs or is held, so strip and shortcut lead to it instead of the hub; and the strip offers to hold it.
    var hasClock = false, offersClock = false
    /// The chat whose question stands in the middle.
    var asked: String? { if case let .middle(item)? = sheet { item } else { nil } }
    /// Those that wait for the middle, the one that is there included.
    private(set) var asks: [String] = []
    /// What lay there when a question took the middle. It lies behind it, and afterwards it goes on exactly there.
    private struct Behind: Equatable {
        var sheet: Sheet, bar: String?, open: String?, shown: Set<String>, typing: String?, spots: [Spot], byPointer: Bool, points: Bool
    }
    private var behind: Behind?
    /// The sheet that the user has open, wherever a question stands.
    var base: Sheet? { asked == nil ? sheet : behind?.sheet }
    /// The keyboard belongs to the sheet.
    private(set) var hasKeys = false
    /// What the user had his hands on is gone: answered somewhere else, taken back, or the chat goes on. The sheet says so, with his words, and keeps the
    /// keyboard, and nothing that still comes does anything, neither here nor in the app in front, until he has paused. `draft`: where he was writing.
    struct Lost: Equatable { var item: String, draft: String?, words: String, until: Double }
    private(set) var lost: Lost?
    /// When a key last did something here that is not finished.
    private var keyAt = -Double.infinity
    /// The sheet has no keys and should get them as soon as nobody is typing. What only came never does, before a click on it.
    var wantsKeys: Bool { isOpen && !showsStack && !hasKeys && !isRested && closeAt == nil }
    /// For what came Return alone is taken from the app in front, as a shortcut: held it takes all of it away, and a short one or any other key gives it back.
    private var takesReturn = false
    /// Since when that one is down.
    private var returnAt: Double?
    var hasReturn: Bool { takesReturn && showsStack && !hasKeys }
    var wantsReturn: Bool { showsStack && !hasKeys && !takesReturn && !isRested && lost == nil && !isReading }
    /// The user turned to something else: only the pointer, the shortcut or something new asks for the keys again.
    private var isRested = false
    /// The sheets that gave the keys back: a question by its item, what came as "". They get them again only if the user points at them.
    private var given: Set<String> = []
    private var own: String? { asked ?? (showsStack ? "" : nil) }
    /// The pointer moved over the rows, so one of them has the bar also without the keys.
    private var points = false
    var showsBar: Bool { hasKeys || points }
    private(set) var isInside = false
    /// The user points at what came: the pointer moved over it since it is there.
    private(set) var isOnLine = false
    private(set) var bar: String?
    /// The main page as it is drawn now, without anything to answer: nothing has the bar before somebody goes there.
    var isPage = false
    private(set) var open: String?
    private(set) var shown: Set<String> = []
    private(set) var picks: [UUID: Picks] = [:]
    /// The words of each field, kept until they were sent, and the row whose field is in use.
    private(set) var drafts: [String: String] = [:]
    /// The draft whose words went to Claude on the clipboard, as they were then. It is gone as soon as Claude is there.
    private var carried: [String: String] = [:]
    private(set) var typing: String?
    private(set) var toast: String?
    /// Keys and clicks count again from here on, and whether the bar shows that it is not ready.
    private(set) var deadUntil = 0.0
    private(set) var showsDead = false
    private(set) var holdFrom: Double?
    /// When the keyboard was looked at last, and since when Return was seen up without a word of it.
    private var lookedAt = 0.0, upAt: Double?
    /// Return was held long enough: letting it go acts. Nothing acts before it is let go, so it never comes up in another app.
    private(set) var isArmed = false
    /// The item that the pointer carries.
    private(set) var lifted: String?
    /// What of each column can be seen now. The model keeps it up to date.
    var sight: [Side: ClosedRange<CGFloat>] = [:]
    /// The open reply shows its beginning, its end.
    var isAtTop = true, isAtEnd = true
    /// All of the question that is open, or of the command, was on the screen. Before that nothing answers it, neither Return nor a click.
    var hasRead = true
    /// The chosen answer is in sight.
    var seesBar = true
    var isUnread: Bool { asked != nil && !hasRead }

    /// Which of what came stands there whole, and which one the pointer is on.
    private(set) var reply: String?
    private var pointed: String?
    /// The user has turned to it with a click or the shortcut. Before that only Return is this sheet's, also while the pointer lies here: whoever reads
    /// this and writes there must not send it to another chat.
    private var isTouched = false

    private var byPointer = false
    /// When something was last written in a field here.
    private var wroteAt = -Double.infinity
    /// The pointer rests on the line and not on the strip.
    private var restsOnLine = false
    /// The last thing was done with a key, not with a click.
    private var byKey = false
    /// The arrows or a click brought the bar there, not a pointer that passed.
    private var isPicked = false
    /// The row that the pointer lies on.
    private var over: String?
    /// The pointer has not moved since what lies under it changed.
    private var isStill = true
    private var standsFrom = 0.0
    private var restUntil: Double?, leaveAt: Double?, toastUntil: Double?, closeAt: Double?
    private var wish: Wish?
    private var spots: [Spot] = []
    /// The row as it was when Return went down on it, or the button. Only that very row acts when it is let go.
    private var pressed: Stop?, under: Stop?, pressedIn: Sheet?
    /// What stood there when Return went down. What came since stays.
    private var dismisses: [String]?
    /// Return went down on the main page with nothing to answer or dismiss: held long enough it leads back to the Claude app, as that is.
    private(set) var leads = false
    /// The chat that Return is held on, on the main page, if there is a way to it: letting go leads there. For the word at the foot. It is fixed when
    /// Return goes down and stays until it is up, whatever the rows do meanwhile.
    var leadsTo: String? { holdFrom != nil && leadsWay != nil ? leadsItem : nil }
    private var leadsItem: String?, leadsWay: Act?
    /// Return is held on the main page: where it leads was decided when it went down, and no change of the rows calls it off.
    private var isBound: Bool { holdFrom != nil && isPage && sheet == .hub && (leads || leadsItem != nil) }
    /// The key of "Open Claude" on the page (`Feed.open`).
    static let open = "claude"
    /// The way to the chat of this row: its own, or that of another stop of the same chat. What a click on it opens (a result, a page of the web) is
    /// not that. "Open Claude" itself leads where it says.
    private func chatWay(_ s: Stop?) -> Act? {
        guard let s else { return nil }
        if let hold = s.hold ?? spots.first(where: { $0.stop.item == s.item && $0.stop.hold != nil })?.stop.hold, case .open = hold { return hold }
        if s.key == Self.open, case .open = s.act { return s.act }
        return nil
    }
    /// What was asked when the last address went out: only that is answered by going there, not what has come since.
    private var wentFrom: String?
    static let claude = "claude://"
    /// The chat that a word was just sent to goes by itself, and the one that was opened with it.
    private var goes: [String: Double] = [:], went: String?
    /// Where the last address leads; else to a file or a page of the web.
    private var toClaude = true
    /// Until it was let go, no new hold begins: not on the row that came under it, nor from its repeats.
    private var isDown = false
    private var answered: Set<UUID> = []
    private var isOwnStep = false

    /// Down opens what the strip offers.
    var waitsForDown: Bool { sheet == nil && offersClock }
    /// Everything in it is said, and it goes in a moment.
    var isClosing: Bool { closeAt != nil }
    /// The pointer has left it, and it goes if that does not come back.
    var isLeaving: Bool { leaveAt != nil }
    /// The user opened it and can leave it again.
    private var isUsers: Bool { sheet == .hub || sheet == .clock }
    private var spot: Spot? { spots.first { $0.stop.key == bar } }

    /// When something happens without an event.
    var next: Double? { [due, holdFrom.map { min(lookedAt + Design.Time.look, isArmed ? .infinity : $0 + Design.Time.hold) }].compactMap { $0 }.min() }
    /// The same without the looks at the keyboard.
    var due: Double? {
        [restUntil, leaveAt, toastUntil, closeAt, lost?.until, againAt, ranAt.flatMap { from in left.values.min().map { from + max(0, $0) } }, showsDead ? deadUntil : nil, goes.values.min(), waitsForPause ? wroteAt + Design.Time.pause : nil].compactMap { $0 }.min()
    }

    mutating func handle(_ e: Event, at now: Double) -> [Effect] {
        var out: [Effect] = []
        if let l = lost {
            if now >= l.until { found(now) }
            else if swallows(e, now) { return [] }
        }
        if now >= deadUntil { showsDead = false }
        if let t = toastUntil, now >= t { (toast, toastUntil) = (nil, nil) }
        if let t = restUntil, now >= t { restUntil = nil; if isInside, isAtRest { if sheet == .line, restsOnLine || takesStrip { whole(byPointer: true, now) } else { show(byPointer: true, now) } } }
        if let t = leaveAt, now >= t { leaveAt = nil; if !isInside, byPointer, typing == nil, lifted == nil, lost == nil { out += close() } }
        if let t = closeAt, now >= t { if asked != nil { done(now) } else { out += close() } }
        out += dismiss(goes.filter { now >= $0.value }.map(\.key))

        switch e {
        case .time: break
        case .enter:
            guard !isInside else { break }
            comes(now)
            (isInside, leaveAt) = (true, nil)
            if isAtRest { (restUntil, restsOnLine) = (now + Design.Time.rest, false) }
        case .enterSheet:
            comes(now)
            (isInside, leaveAt) = (true, nil)
            // A hand that was still coming to rest when the line came has not pointed at it.
            guard sheet != .line || now >= standsFrom else { break }
            isOnLine = true
            if showsStack { given.remove("") }
            // A line that comes under a pointer that lies there does not open.
            if sheet == .line, restUntil == nil || !restsOnLine { (restUntil, restsOnLine, isRested) = (now + Design.Time.rest, true, false) }
        case .leave:
            (isOnLine, over) = (false, nil)
            // A reply that was opened from the page goes as the page does, and the keyboard at once: what is typed next is not for that chat. Only words in its field
            // stay. A pointer that was not on it yet may be on its way there from the row it clicked. One that rests where it clicked is not told as gone (`Model.reads`).
            if isReading, lost == nil {
                guard !isAway else { break }
                letGo()
                way = now + (isInside ? 0 : Design.Time.way)
                if !holdsWords { leaveAt = now + (isInside ? Design.Time.leave : Design.Time.way) }
                (isInside, byPointer, hasKeys, bar, typing) = (false, true, false, nil, nil)
                break
            }
            guard isInside else { break }
            (isInside, restUntil) = (false, nil)
            // Neither what opened by itself nor a field in use closes because the pointer goes away.
            if isUsers || sheet == .whole, byPointer, typing == nil, lifted == nil, lost == nil { leaveAt = now + Design.Time.leave }
        case let .lift(key):
            guard sheet == .hub, lifted == nil, typing == nil, holdFrom == nil, now >= deadUntil, let s = spots.first(where: { $0.stop.key == key })?.stop, s.isName, s.item.hasPrefix("i:") else { break }
            // While it is carried it is one of many again, not open.
            (lifted, hasKeys, bar, open, isStill) = (s.item, true, key, nil, true)
        case let .drop(isInside):
            guard let item = lifted else { break }
            lifted = nil
            if isInside { out.append(.drop(item)) } else if byPointer { leaveAt = now + Design.Time.leave }
        case let .move(key):
            guard isOpen, closeAt == nil, lifted == nil, now >= standsFrom else { break }
            (isStill, isRested, over) = (false, false, key)
            if let own { given.remove(own) }
            // Here Return means all of it, so nothing takes it for itself because the pointer lies there.
            if showsStack {
                // The pointer goes from one to the next, and what it lies on is whole.
                pointed = spots.first { $0.stop.key == key }?.stop.item ?? pointed
                if sheet == .whole, typing == nil, lost == nil, holdFrom == nil, let pointed { reply = pointed }
                break
            }
            let s = key.flatMap { k in spots.first { $0.stop.key == k }?.stop }
            if !showsBar { points = true; guardAll(now); break }
            if let s, !s.isAside, s.key != bar, holdFrom == nil, typing == nil { (bar, isPicked) = (s.key, false) }
        case let .press(key): (under, pressedIn) = (now < deadUntil ? nil : spots.first { $0.stop.key == key }?.stop, sheet)
        // What came is one thing with the strip above it, and a click anywhere on it only opens it: also one that comes right after the line, or before the
        // pointer has rested there. On an open reply the strip does nothing.
        case .click where sheet == .line && now >= deadUntil, .clickStrip where takesStrip:
            // Pressed on something else that went before the release: that was meant for it.
            if case .click = e, pressedIn != .line { break }
            if case let .click(key?) = e { pointed = spots.first { $0.stop.key == key }?.stop.item ?? pointed }
            if e == .clickStrip { pointed = leaving.first { $0 == pointed } ?? leaving.first }
            (under, hasKeys, isRested, byKey, isTouched) = (nil, true, false, false, true)
            given.remove("")
            letGo()
            whole(byPointer: true, now)
        case .clickStrip where sheet == .whole: break
        case let .click(key):
            let from = under
            under = nil
            guard isOpen, closeAt == nil, !isStill, now >= deadUntil, let key, key != typing, let s = spots.first(where: { $0.stop.key == key }), s.stop.isSame(as: from), !isUnread || !s.stop.answers else { break }
            (hasKeys, isRested, typing, byKey, isTouched, lost) = (true, false, nil, false, true, nil)
            letGo()
            if let own { given.remove(own) }
            if s.stop.isAside || showsStack {
                pointed = s.stop.item
                if showsStack { bar = nil }
                if s.stop.field != nil { (bar, typing) = (key, key); break }
                out += act(s.stop.act, item: s.stop.item, now)
                break
            }
            (bar, isPicked) = (key, true)
            if let f = s.stop.field, !f.isOptional { typing = key } else if let tick = s.stop.tick { out += act(tick, now) } else { out += act(s.stop, now) }
        case .clickStrip:
            // From the countdown on to everything else.
            let isClock = sheet == .clock
            if sheet != .hub, asked == nil { out += close(); show(byPointer: isInside, now, isHub: isClock); (hasKeys, isTouched) = (true, true) }
        case .clickElsewhere:
            isDown = false
            if hasReturn { rest() }
            // What lay behind the question would be closed now.
            if asked != nil { behind = nil }
            if asked != nil || showsStack && (!isReading || holdsWords) { if hasKeys { rest() } } else if isOpen { out += close() }
        case .hides:
            // The user has not turned away from it: what had the keyboard waits for it again.
            let was = (isRested, given)
            out += handle(.clickElsewhere, at: now)
            if isOpen { (isRested, given) = was }
        case .shortcut:
            isTouched = true
            if sheet == .line { show(byPointer: false, now) } else if isOpen, !hasKeys, closeAt == nil { arm(now) } else if asked != nil { done(now) } else if isOpen { out += close() } else { show(byPointer: false, now) }
        case .keys: if wantsKeys { arm(now) } else if wantsReturn { takesReturn = true }
        case .typesElsewhere: if hasKeys || hasReturn { rest() }
        case .spares: if returnAt == nil { takesReturn = false }
        case .speaks: if typing != nil { wroteAt = now }
        case let .type(s):
            guard hasKeys else { break }
            keyAt = now
            if !takes(nil, s) { rest() } else if asked != nil, let tick = spot?.stop.tick { letGo(); out += act(tick, now) } else { write(s, now) }
        case let .wrote(words): letGo(); if let f = spot?.stop.field, typing == bar { (drafts[f.draft], wroteAt) = (words, now) }
        case let .news(items):
            asks += items.filter { !asks.contains($0) }
        case let .arrived(items):
            stack += items.filter { !stack.contains($0) }
            // A sixth takes the place of the oldest that only finished. It is still unread in the hub.
            let mine = lost?.item ?? (typing == nil ? nil : spot?.stop.item)
            while stack.count > Design.waits { stack.remove(at: stack.firstIndex { $0.hasPrefix("a:") && $0 != mine } ?? 0) }
            if sheet == nil, !isQuiet { fold(now) }
        case let .opens(item):
            // It is smaller than the page: the pointer that clicked may lie beside it now, and has not left it before it was there.
            stack = stack.filter { !Self.isRead($0) && $0 != item } + [item]
            whole(byPointer: false, now)
            (reply, hasKeys, isRested, isTouched, isInside, over, leaveAt, way, standsFrom) = (item, true, false, true, false, nil, nil, nil, now + Design.Time.stands)
            letGo()
        case let .quiet(on):
            guard on != isQuiet else { break }
            isQuiet = on
            if on {
                // Not answered and not put off: both come back afterwards.
                if asked != nil { leave(now) } else if showsStack { _ = close() }
            } else if sheet == nil, !stack.isEmpty { fold(now) }
        case .silent:
            asks = []
            // As for a film. In the hub it stands all the same.
            if asked != nil { leave(now) }
        case let .key(k) where hasReturn: if k == .press { returnAt = now; out += stackKey(k, now) ?? [] } else { rest() }
        case let .key(k): if isOpen, hasKeys, !takes(k) { rest() } else { if hasKeys { keyAt = now }; out += key(k, now) }
        case .still: isDown = true
        case let .look(held):
            // Handed on now, it would come after that other key.
            if held == .other { returnAt = nil }
            guard let from = holdFrom else { if held == .up { isDown = false }; break }
            if held == .other || now - lookedAt > Design.Time.blind || held == .alone && upAt != nil { if held == .other, hasReturn { rest(); isDown = true } else { letGo() }; break }
            lookedAt = now
            if held == .alone { if now >= from + Design.Time.hold { isArmed = true }; break }
            if let upAt { if now - upAt > Design.Time.heard { letGo(); isDown = false } } else { upAt = now }
        case .release:
            let p = holdFrom == nil ? nil : pressed, wasHeld = isArmed && now - lookedAt <= Design.Time.blind, all = dismisses, isTap = returnAt.map { now - $0 < Design.Time.hold } ?? false
            let led = leads && holdFrom != nil, from = holdFrom, to = leadsWay
            letGo()
            (isDown, returnAt) = (false, nil)
            if isTap { if hasReturn { rest() }; out.append(.handOn); break }
            // The page closes and Claude comes to the front. A short one on a page that only the pointer opened was meant for the app in front, as under a line.
            // Only one that was short: a long one that nobody could watch to its end does nothing, and is never typed into the app in front.
            if led { if wasHeld { let goes = lead(to); out += close() + goes } else if byPointer, !isTouched, let from, now - from < Design.Time.hold { rest(); out.append(.handOn) }; break }
            // A tap gives the keyboard back.
            if let all {
                // What was opened from the page is not dismissed: held, Return leads to its chat, as there, and without a way there to Claude as it is.
                if !wasHeld { rest() } else if !isReading { out += dismiss(all) } else if let r = reply, let way = spots.first(where: { $0.stop.key == r + ":o" })?.stop { out += act(way.act, item: r, now) } else { (toClaude, wentFrom, went) = (true, asked, reply); out.append(.go(Self.claude)) }
                break
            }
            // Held on a row of the main page it is that chat, and one without a way there leads to Claude as it is; the page closes at once. It is the
            // chat that was named when Return went down, also if its row has moved since.
            if wasHeld, p != nil, isPage, sheet == .hub { let goes = lead(to); out += close() + goes; break }
            guard let p, p.isSame(as: spot?.stop) else { break }
            // On the page a pointer that only lies there picks nothing for a short Return.
            if wasHeld || !needsHold && (!isPage || isPicked) { out += act(p, isHeld: wasHeld, now) }
        case let .went(worked):
            (toast, toastUntil) = (toClaude ? worked ? "Opening in Claude" : "Claude did not open" : worked ? "Opening" : "It did not open", now + Design.Time.toast)
            toClaude = true
            // The user has the words there now. What he wrote here since stays.
            if worked { drafts = drafts.filter { carried[$0.key] != $0.value } }
            carried = [:]
            if worked, let went { out += dismiss([went]) }
            // In Claude the user goes on with it there.
            // A question that came while macOS was still opening it is not answered by that.
            if worked, let asked { if asked == wentFrom { (behind, hasKeys) = (nil, false); done(now) } } else if isUsers { out += close() }
            (went, wentFrom) = (nil, nil)
        }
        ask(now)
        if !showsStack || hasKeys { takesReturn = false }
        return out
    }

    /// Where a held Return on the main page leads: to the chat it was held on, and with no row or one without a way there to Claude as it is. Nothing
    /// holds this up: it was decided when Return went down.
    private mutating func lead(_ to: Act?) -> [Effect] {
        guard case let .open(address)? = to else { (toClaude, wentFrom) = (true, asked); return [.go(Self.claude)] }
        (toClaude, wentFrom, keyAt) = (address.hasPrefix("claude:"), asked, -.infinity)
        return [.go(address)]
    }

    private mutating func key(_ k: Key, _ now: Double) -> [Effect] {
        byKey = true
        if waitsForDown { if k == .down { show(byPointer: false, now) }; return [] }
        guard isOpen, hasKeys else { return [] }
        // An answer stands for a moment. Escape is the only key that does something then.
        if closeAt != nil { if k == .escape { if asked != nil { done(now) } else { return close() } }; return [] }
        if showsStack, let out = stackKey(k, now) { return out }
        if lifted != nil { if k == .escape { lifted = nil }; return [] }
        if holdFrom != nil, k != .press {
            // Any other key calls the hold off; Escape does nothing more than that.
            letGo()
            if k == .escape { return [] }
        }
        switch k {
        case .escape:
            // The words stay as a draft.
            if typing != nil { typing = nil }
            else if let o = open { (open, wish) = (nil, .item(o, isOpen: false)) }
            // What came by itself goes only when Return is held.
            else if asked == nil { return close() }
        case .press:
            guard !isDown else { return [] }
            isDown = true
            // With no row picked, or with one that only the pointer lies on, on a page that only the pointer opened: held it leads, to that row's chat
            // or to Claude as it is, and a short one was not meant for this page.
            if isPage, sheet == .hub, typing == nil, now >= deadUntil, spot == nil || byPointer && !isTouched { (holdFrom, lookedAt, leads, pressed, leadsItem, leadsWay) = (now, now, true, spot?.stop, spot?.stop.item, chatWay(spot?.stop)); return [] }
            guard now >= deadUntil, let s = spot?.stop, !isUnread || !s.answers else { return [] }
            // Only what the user sees is sent.
            if asked != nil, !seesBar { return [.showBar] }
            if let f = s.field, !f.isOptional, typing != s.key { typing = s.key; return [] }
            (holdFrom, lookedAt, pressed) = (now, now, s)
            if isPage, sheet == .hub { (leadsItem, leadsWay) = (s.item, chatWay(s)) }
        case .up, .down:
            // Whoever picks a row with the arrows has turned to the page: Return is that row's from now on.
            if sheet == .hub { isTouched = true }
            if isPage, spot == nil { if let first = spots.first { to(first.stop) }; return [] }
            if isUnread { return [.scroll(.left, isUp: k == .up)] }
            guard let s = spot else { return [] }
            let column = spots.filter { $0.side == s.side && !$0.stop.isAside }, i = column.firstIndex(of: s)! + (k == .down ? 1 : -1)
            guard column.indices.contains(i) else { return typing == nil ? [.scrollToEnd(s.side, isTop: k == .up)] : [] }
            to(column[i].stop)
        case .raise, .lower:
            guard let s = spot?.stop, s.item.hasPrefix("i:"), typing == nil, now >= deadUntil else { return [] }
            isOwnStep = true
            return [.shift(s.item, by: k == .lower ? 1 : -1)]
        case .left where asked != nil, .right where asked != nil:
            // Going on leaves an answer behind.
            if isUnread { return [] }
            if let a = k == .left ? spot?.stop.back : spot?.stop.on { return act(a, now) }
            // Into the reason for a no.
            if k == .right, typing == nil, spot?.stop.field != nil { typing = bar }
        case .left, .right:
            // As Up and Down: whoever picks a row with an arrow has turned to the page.
            if sheet == .hub { isTouched = true }
            if isPage, spot == nil { if let first = spots.first(where: { $0.side == (k == .left ? .left : .right) }) { to(first.stop) }; return [] }
            guard let s = spot, (k == .right) == (s.side == .left), typing == nil else { return [] }
            // The nearest thing on the other side, at the row where it wants the bar.
            let other = spots.filter { $0.side != s.side && !$0.stop.isAside }
            if let near = other.min(by: { abs($0.bar.midY - s.bar.midY) < abs($1.bar.midY - s.bar.midY) }) { to(near.stop) }
        }
        return []
    }

    /// The keys of the line and of the whole of it; nil: as in every sheet.
    private mutating func stackKey(_ k: Key, _ now: Double) -> [Effect]? {
        if holdFrom != nil, k != .press { letGo(); if k == .escape { return [] } }
        switch k {
        case .press:
            guard bar == nil else { return nil }
            if !isDown, now >= deadUntil { (holdFrom, lookedAt, dismisses) = (now, now, stack) }
            isDown = true
        // No Escape takes it away.
        case .escape:
            if bar != nil { (bar, typing) = (nil, nil) } else if isReading, let r = reply {
                // Back to the list, to the same chat.
                forget()
                show(byPointer: false, now)
                (wish, isPicked) = (.first("c:" + r.dropFirst(2)), true)
            } else if sheet == .whole { fold(now) }
        case .up, .down:
            if sheet == .line { if k == .down { whole(byPointer: false, now) }; break }
            (bar, typing) = (nil, nil)
            // Through the text, and at its end on to the next one.
            if k == .down ? !isAtEnd : !isAtTop { return [.scroll(.left, isUp: k == .up)] }
            if let i = reply.flatMap(stack.firstIndex), stack.indices.contains(i + (k == .down ? 1 : -1)) { reply = stack[i + (k == .down ? 1 : -1)] }
        default: break
        }
        return []
    }

    /// The field that a letter begins to fill without being in use: the one under an open reply that the user turned to.
    private var hears: Stop? { sheet == .whole && isTouched && closeAt == nil ? spots.first { $0.stop.field != nil && $0.stop.item == reply }?.stop : nil }
    private mutating func write(_ s: String, _ now: Double) {
        guard let field = hears else { return }
        letGo()
        (bar, typing, wroteAt) = (field.key, field.key, now)
        drafts[field.field!.draft, default: ""] += s
    }

    /// Whether the page looks the same with both: they differ only in where the pointer was, what it is waited for and who has Return. Whatever else there is counts as a change.
    func looks(like other: Machine) -> Bool {
        var m = self
        (m.pointed, m.isStill, m.isRested, m.given, m.restUntil, m.restsOnLine) = (other.pointed, other.isStill, other.isRested, other.given, other.restUntil, other.restsOnLine)
        (m.takesReturn, m.wroteAt, m.lookedAt, m.under, m.pressedIn, m.kept, m.over, m.way) = (other.takesReturn, other.wroteAt, other.lookedAt, other.under, other.pressedIn, other.kept, other.over, other.way)
        return m == other
    }

    /// Whether this key is the sheet's while it has the keyboard. Every other one is meant for the app in front, and gives the keyboard back to it.
    /// `words`: what it writes; nil: nothing.
    func takes(_ k: Key?, _ words: String? = nil) -> Bool {
        if typing != nil || lost != nil { return true }
        if showsStack { return k == .press || isTouched && (k != nil || words != nil && hears != nil) }
        guard asked != nil else { return k != nil }
        return k.map { $0 != .raise && $0 != .lower } ?? (words == " " && spot?.stop.tick != nil)
    }

    /// With the keys the bar on a field is enough to write in it: typing or speaking starts at once.
    private mutating func to(_ s: Stop) { (bar, isPicked, typing) = (s.key, true, s.field?.isOptional != false ? nil : s.key) }

    /// An answer in the middle wants the whole gesture, also with own words. Words back to a chat that finished do not.
    private var needsHold: Bool { asked != nil }
    private mutating func letGo() { (holdFrom, upAt, pressed, dismisses, isArmed, leads, leadsItem, leadsWay) = (nil, nil, nil, nil, false, false, nil, nil) }

    private mutating func act(_ s: Stop, isHeld: Bool = false, _ now: Double) -> [Effect] {
        guard now >= deadUntil else { return [] }
        if isHeld, let other = s.hold { return act(other, now) }
        if let f = s.field {
            let words = (drafts[f.draft] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return !words.isEmpty || f.isEnough ? act(f.act(words), now) : f.isOptional ? act(s.act, now) : []
        }
        return act(s.act, now)
    }

    private mutating func act(_ a: Act, item: String? = nil, _ now: Double) -> [Effect] {
        guard now >= deadUntil else { return [] }
        let item = item ?? spot?.stop.item
        // What goes now goes because of this, and nobody has to be told.
        if case .pick = a {} else { keyAt = -.infinity }
        switch a {
        case .nothing: break
        case let .fold(item):
            let isFolded = open != item
            (open, wish) = (isFolded ? item : nil, .item(item, isOpen: isFolded))
        case let .show(what):
            shown.insert(what)
            wish = nil
        case let .open(address):
            // Whoever goes there reads it there.
            if showsStack { went = item }
            toClaude = address.hasPrefix("claude:")
            wentFrom = asked
            return [.go(address)]
        case let .pick(id, p):
            // Another question opens, or only a tick, and then the bar stays where it is.
            isOwnStep = true
            if p.at != picks[id]?.at ?? 0 {
                (wish, typing) = (.lead, nil)
                // The second click of two was meant for what stood there before.
                if !byKey { deadUntil = now + Design.Time.dead }
            }
            picks[id] = p
        case let .answer(id, answer):
            // Once, whatever happens to the sheet.
            guard answered.insert(id).inserted else { return [] }
            (wish, typing) = (.first(item), nil)
            return [.answer(id, answer)]
        case let .reply(chat, words):
            (wish, typing) = (.first(item), nil)
            if showsStack, let item { (goes[item], bar) = (now + Design.Time.answered, nil) }
            return [.reply(chat, words)]
        case let .carry(words, address):
            if let f = spot?.stop.field { carried = [f.draft: drafts[f.draft] ?? ""] }
            typing = nil
            if showsStack { went = item }
            wentFrom = asked
            return [.copy(words), .go(address)]
        case let .change(c):
            // The words are on their way. They come back if the list does not take them.
            if let f = spot?.stop.field { drafts[f.draft] = nil }
            typing = nil
            switch c { case .putBack, .letGo: (open, wish) = (nil, .first(nil)); case .giveBack: wish = item.map { .item($0, isOpen: true) }; default: break }
            return [.change(c)]
        case let .work(idea): return [.work(idea)]
        case let .spread(chat): return [.spread(chat)]
        case let .read(chat): return [.read(chat)]
        case .whole: whole(byPointer: true, now)
        case let .order(o):
            (typing, isOwnStep, deadUntil) = (nil, true, now + Design.Time.dead)
            if sheet == .clock { closeAt = now + Design.Time.answered }
            return [.order(o, item ?? "auto")]
        case let .start(idea):
            (typing, isOwnStep, deadUntil) = (nil, true, now + Design.Time.dead)
            if sheet == .clock { closeAt = now + Design.Time.answered }
            return [.start(idea)]
        case let .seen(item):
            if open == item { open = nil }
            wish = .first(item)
            if showsStack { return dismiss([item]) }
            if asked == item { done(now) }
            return [.seen(item)]
        case let .ask(item): asks = [item] + asks.filter { $0 != item }; ask(now, isWanted: true)
        case .later:
            let item = asked
            done(now)
            return item.map { [.later($0)] } ?? []
        }
        return []
    }

    private var waitsForPause: Bool { !asks.isEmpty && asked == nil && typing != nil }
    /// The next question takes the middle: at once, but not from under the hands of somebody who writes here, and not from the clock.
    private mutating func ask(_ now: Double, isWanted: Bool = false) {
        guard let item = asks.first, asked == nil, isWanted || !isQuiet, sheet != .clock, lifted == nil, lost == nil, typing == nil || now >= wroteAt + Design.Time.pause else { return }
        behind = isAtRest ? nil : Behind(sheet: sheet!, bar: bar, open: open, shown: shown, typing: typing, spots: spots, byPointer: byPointer, points: points)
        if isAtRest { hasKeys = false }
        (points, isRested, restUntil, leaveAt, standsFrom) = (false, false, nil, nil, now + Design.Time.stands)
        turn(to: item)
    }
    private mutating func turn(to item: String) {
        (isTouched, lost, keyAt) = (false, nil, -.infinity)
        (sheet, isRested, bar, typing, open, shown, spots, wish, closeAt, isStill) = (.middle(item), given.contains(item), nil, nil, nil, [], [], .first(nil), nil, true)
        letGo()
    }
    /// This question is answered, is asked no more, or was put off. The next one is there, or what was there before.
    private mutating func done(_ now: Double) {
        let item = asked
        asks.removeAll { $0 == item }
        if let item { given.remove(item) }
        if let next = asks.first, !isQuiet { turn(to: next); return }
        leave(now)
    }
    /// What was there before the question.
    private mutating func leave(_ now: Double) {
        guard let b = behind else { _ = close(); return }
        (sheet, bar, open, shown, typing, spots, byPointer, points) = (b.sheet, b.bar, b.open, b.shown, b.typing, b.spots, b.byPointer, b.points)
        (behind, wish, closeAt, isStill, lost, keyAt) = (nil, nil, nil, true, nil, -.infinity)
        // The keys were there for the question.
        if showsStack { (isRested, isTouched, hasKeys) = (given.contains(""), typing != nil, typing != nil && hasKeys) }
        letGo()
        // What was pressed for the question does nothing here.
        deadUntil = max(deadUntil, now + Design.Time.dead)
        if !isInside, byPointer, typing == nil { leaveAt = now + Design.Time.leave }
    }
    /// Time goes on for the lines, and those whose time is over leave: said here, as nobody has seen them for sure. The pointer, a held Return, the keyboard
    /// and an open reply stop it. Whoever comes back to the Mac (`isHere`) has the whole time again.
    /// `keeps`: in these lies something that is nowhere else.
    mutating func pass(isHere: Bool, keeps: Set<String> = [], at now: Double) -> [String] {
        kept = keeps
        if let ranAt { for k in left.keys { left[k]! -= now - ranAt } }
        left = left.filter { stays > 0 && isHere && stack.contains($0.key) && !keeps.contains($0.key) }
        if stays > 0 { for k in stack where k.hasPrefix("a:") && left[k] == nil && !keeps.contains(k) { left[k] = stays } }
        let runs = sheet == .line && !left.isEmpty && !isOnLine && !hasKeys && holdFrom == nil && lost == nil
        let over = runs ? stack.filter { left[$0].map { $0 < 0.001 } ?? false } : []
        for k in over { left[k] = nil }
        (ranAt, againAt) = (runs && isHere && !left.isEmpty ? now : nil, runs && !isHere ? now + Design.Time.again : nil)
        gone(over)
        return over
    }

    /// The time of these lines begins when somebody touches the Mac.
    var waitsForTouch: Bool { againAt != nil }
    /// The user is at the Mac again: what stands there has all its time once more, and a pointer that lies there has not pointed at it: a reply that
    /// only the pointer had opened is a line again.
    mutating func back(at now: Double) {
        (left, ranAt) = ([:], nil)
        if sheet == .whole, byPointer, !isTouched, typing == nil, lost == nil, holdFrom == nil { _ = close() }
        if sheet == .line { (isOnLine, restUntil, standsFrom) = (false, nil, now + Design.Time.stands) }
    }

    /// What the user opened from the page to read. It never becomes a line under the notch.
    static func read(_ chat: String) -> String { "r:" + chat }
    static func isRead(_ key: String) -> Bool { key.hasPrefix("r:") }
    var isReading: Bool { sheet == .whole && reply.map(Self.isRead) ?? false }
    /// Words stand in the field of the reply that is read.
    private var holdsWords: Bool { isReading && spots.contains { s in s.stop.item == reply && s.stop.field.map { !(drafts[$0.draft] ?? "").isEmpty } ?? false } }
    /// The pointer went away from what is read, or is on its way to it: until then.
    private var way: Double?
    var isAway: Bool { way != nil && !isInside }
    /// The pointer is on what is read. In time, it has the keyboard again.
    private mutating func comes(_ now: Double) {
        guard isReading, !isInside else { return }
        if leaveAt != nil || now < way ?? now { hasKeys = true }
        (isInside, byPointer, leaveAt, way) = (true, true, nil, nil)
    }
    /// With what was read the pointer's way to it ends, too: else keys would count as typed elsewhere on every sheet after it.
    private mutating func forget() { stack.removeAll(where: Self.isRead); if let r = reply, Self.isRead(r) { reply = nil }; way = nil }

    /// These are not asked any more, before their turn came.
    mutating func keep(asks isOpen: (String) -> Bool) { let item = asked; asks.removeAll { $0 != item && !isOpen($0) } }

    /// The user has seen these.
    private mutating func dismiss(_ items: [String]) -> [Effect] {
        let all = stack.filter(items.contains)
        gone(all)
        return all.map { .seen($0) }
    }
    /// They were dealt with somewhere else, or here.
    /// Other words stand in this line, so its time begins anew.
    mutating func again(_ item: String) { left[item] = nil }
    mutating func gone(_ items: [String]) {
        for i in items { goes[i] = nil }
        guard stack.contains(where: items.contains) else { return }
        let i = reply.flatMap(stack.firstIndex) ?? 0
        stack.removeAll(where: items.contains)
        // The one that stands there next is whole.
        if let r = reply, !stack.contains(r) { reply = stack.isEmpty ? nil : stack[min(i, stack.count - 1)] }
        if stack.isEmpty { given.remove(""); if showsStack { _ = close() } }
    }

    /// The same, not by the user's hand: what he writes to stays, and what he reads with the keys, until he has paused.
    mutating func gone(elsewhere items: [String], at now: Double) {
        let writes = typing.flatMap { t in spots.first { $0.stop.key == t }?.stop }
        if lost == nil, sheet == .whole, let mine = writes?.item ?? reply, items.contains(mine), isBusy(now) { lose(writes, item: mine, now) }
        gone(items.filter { $0 != lost?.item })
    }

    /// Whether his hands are on the keys of this sheet.
    private func isBusy(_ now: Double) -> Bool { hasKeys && closeAt == nil && (typing != nil || now < keyAt + Design.Time.pause) }
    /// `request`: all that was written for it goes with it.
    private mutating func lose(_ s: Stop?, item: String, request: UUID? = nil, _ now: Double) {
        let id = s?.act.request ?? request, draft = s?.field?.draft
        let its = drafts.filter { k, _ in k == draft || id.map { k.contains($0.uuidString) } ?? false }.sorted { $0.key < $1.key }
        for (k, _) in its { drafts[k] = nil }
        lost = Lost(item: item, draft: draft, words: its.map { $0.value.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: "\n"), until: now + Design.Time.pause)
        (typing, isTouched, leaveAt) = (nil, false, nil)
        if showsStack { bar = nil }
        letGo()
    }
    /// He has paused. What stands there now is there for him.
    private mutating func found(_ now: Double) {
        (lost, keyAt) = (nil, -.infinity)
        if !isInside, byPointer, isUsers || sheet == .whole { leaveAt = now + Design.Time.leave }
    }
    /// Whether this ends here, as it was meant for what is gone.
    private mutating func swallows(_ e: Event, _ now: Double) -> Bool {
        switch e {
        case .key(.press), .still: isDown = true
        case .release: isDown = false
        case .key, .type, .wrote, .speaks, .shortcut, .typesElsewhere, .keys: break
        default: return false
        }
        lost?.until = now + Design.Time.pause
        if closeAt != nil { closeAt = lost?.until }
        return true
    }

    /// Autopilot's countdown is over, or was taken back.
    mutating func endClock(at now: Double) {
        guard sheet == .clock, closeAt == nil else { return }
        if isBusy(now) { lose(nil, item: "clock", now); closeAt = lost?.until } else { _ = close() }
    }
    /// What was asked did not happen: the sheet stays and says why.
    mutating func stay() { if sheet == .clock { closeAt = nil } }
    /// The words did not get there, so this one stays.
    mutating func stay(_ item: String) { goes[item] = nil }

    /// The words got there. `to`: the request or chat they were for.
    mutating func sent(_ to: String) { drafts = drafts.filter { !$0.key.contains(to) } }
    /// What was written before the app started anew.
    mutating func restore(_ words: [String: String]) { drafts.merge(words) { mine, _ in mine } }
    /// The list did not take these words: they stand in their field again, in front of what was said since.
    mutating func keep(_ words: String, in draft: String) { drafts[draft] = [words, drafts[draft] ?? ""].filter { !$0.isEmpty }.joined(separator: "\n") }

    /// The page as it is laid out now. If the row with the bar is gone or lines moved by themselves, the bar is set down
    /// anew and nothing is accepted for a moment, so that no key meant for the old row hits the new one.
    /// `asks`: the question in the middle still waits for the user.
    mutating func page(_ new: [Spot], asks: Bool = true, at now: Double) {
        let old = spots, before = spot, writes = typing.flatMap { t in old.first { $0.stop.key == t }?.stop }
        spots = new
        guard isOpen else { return }
        // Words that are being written stay with what they are about. Without it there is no place for the next letter.
        if let w = writes, closeAt == nil, !new.contains(where: { $0.stop.key == w.key && $0.stop.field?.draft == w.field?.draft }) {
            lose(w, item: w.item, request: asked == nil ? nil : old.compactMap(\.stop.act.request).first, now)
            if asked != nil { wish = .first(nil) }
        }
        if showsStack {
            // Nothing has the bar before somebody goes there, and what comes moves nothing: it stands below.
            wish = nil
            if spot == nil || before?.stop.field?.draft != spot?.stop.field?.draft { (bar, typing) = (nil, nil) }
            return
        }
        if asked != nil {
            // Another command: it has to be read, too, and has its own first answer.
            let a = old.compactMap(\.stop.act.request).first, b = new.compactMap(\.stop.act.request).first
            if a != nil, b != nil, a != b { isRested = false; given.remove(asked!); letGo(); wish = .first(nil) }
            // It stood there with "Open Claude" only, as the files told of it first. Now it can be answered here, and the bar goes to the answer.
            if a == nil, b != nil, closeAt == nil, old.contains(where: { $0.stop.item == asked }) { isRested = false; letGo(); wish = .first(nil) }
            // Also words from an earlier question of a form, or only the keys that somebody uses here.
            let isMine = a.map(answered.contains) ?? false, words = drafts.contains { d in !d.value.isEmpty && a.map { d.key.contains($0.uuidString) } ?? false }
            if lost == nil, hasKeys, closeAt == nil, !isMine, !asks && isBusy(now) || words && (!asks || a != b) { lose(nil, item: asked!, request: a, now); wish = .first(nil) }
            if lost != nil, !asks { return }
            if asks { if closeAt != nil { (closeAt, wish) = (nil, .first(nil)) } }
            else {
                // The answer stands there alone for a moment, then it goes; the next question or what was there before comes back.
                if closeAt == nil { closeAt = now + Design.Plates.stays }
                (bar, typing, wish) = (nil, nil, nil)
                letGo()
                return
            }
        }
        if isPage {
            // Only what changes under the pointer makes a click there mean something else.
            if !old.isEmpty, over == nil ? old.map(\.stop.key) != new.map(\.stop.key) : !lies(old, new) { isStill = true }
            if case let .first(item?)? = wish, let s = new.first(where: { $0.stop.item == item && $0.side == .left }) { bar = s.stop.key }
            wish = nil
            if spot == nil { (bar, typing) = (nil, nil); return }
        }
        let changed = old.map(\.stop.key) != new.map(\.stop.key) || spot?.bar != before?.bar
        switch wish {
        case .lead?: if let s = new.first(where: \.stop.isLead)?.stop { to(s) }
        case let .first(item)?:
            // What is asked first; else a chat if there is one, else an idea.
            bar = (new.first { $0.stop.isLead } ?? new.first { $0.stop.item == item } ?? new.first { $0.stop.item.hasPrefix("c:") } ?? new.first { $0.stop.item.hasPrefix("i:") } ?? new.first)?.stop.key
            guardAll(now)
        case let .item(item, isOpen)?:
            let its = new.filter { $0.stop.item == item }
            // Something that is longer than the sheet is read from its beginning.
            let isLong = its.first.flatMap { s in sight[s.side].map { s.item.upperBound - s.item.lowerBound > $0.upperBound - $0.lowerBound } } ?? false
            let first = (isOpen && !isLong ? its.first { !$0.stop.isName } : nil) ?? its.first
            bar = first?.stop.key ?? bar
            // An idea that wants words first: with the keys they can be said at once.
            if isOpen, byKey, first?.stop.field != nil { typing = bar }
            guardAll(now)
        case nil: break
        }
        wish = nil
        if spot == nil {
            // The same thing if it is still there, else what stands where the bar was.
            let y = before?.bar.midY ?? 0, side = before?.side ?? .left
            let same = new.first { $0.stop.item == before?.stop.item }
            bar = (same ?? new.filter { $0.side == side }.min { abs($0.bar.midY - y) < abs($1.bar.midY - y) } ?? new.first)?.stop.key
            if !isBound { letGo() }
            guardAll(now)
        } else if let before, before.stop.key == bar {
            // The row stands where it stood, but means something else: another request of the same chat.
            let isOther = spot!.stop.act.request != before.stop.act.request || spot!.stop.act != before.stop.act && !isOwnStep || spot!.stop.field?.draft != before.stop.field?.draft
            if isOther, !isBound { letGo() }
            if isOther || changed && !old.isEmpty && spot!.bar != before.bar && typing == nil && !isOwnStep && lifted == nil { guardAll(now) }
        }
        isOwnStep = false
        // It was held for exactly this answer, at this place.
        if holdFrom != nil, asked != nil, spot?.bar != before?.bar || spot?.stop.isSame(as: before?.stop) != true { letGo() }
        if typing != nil, typing != bar || spot?.stop.field == nil { typing = nil }
        if changed, !isPage { isStill = true }
    }
    /// Whether what the pointer lies on is the same as before, at the same place.
    private func lies(_ old: [Spot], _ new: [Spot]) -> Bool {
        // "Open" has no place of its own here: it stands where its row does.
        func place(_ all: [Spot]) -> (stop: Stop, bar: CGRect)? { all.first { $0.stop.key == over }.map { s in (s.stop, s.bar != .zero ? s.bar : all.first { $0.stop.item == s.stop.item && $0.side == s.side }?.bar ?? .zero) } }
        guard let a = place(old), let b = place(new) else { return false }
        return a.stop.isSame(as: b.stop) && a.bar.minX == b.bar.minX && a.bar.minY == b.bar.minY && a.bar.height <= b.bar.height
    }

    private mutating func guardAll(_ now: Double) {
        deadUntil = max(deadUntil, now + (spot?.stop.isGrave == true ? Design.Time.deadPermission : Design.Time.dead))
        showsDead = true
    }

    private mutating func arm(_ now: Double) {
        // Where the pointer has set the bar already, nothing comes by itself.
        if !showsBar { guardAll(now) }
        (hasKeys, isRested) = (true, false)
    }

    /// Gives the keys back; the sheet stays.
    private mutating func rest() {
        (lost, keyAt, returnAt) = (nil, -.infinity, nil)
        (hasKeys, takesReturn, points, isRested, isStill, typing, isDown, isTouched) = (false, false, false, true, true, nil, false, false)
        letGo()
        if let own { given.insert(own) }
        if showsStack { bar = nil; if isReading { if !isInside, !holdsWords { _ = close() } } else if sheet == .whole, !isInside { sheet = .line } }
    }

    /// One line for each that came.
    private mutating func fold(_ now: Double) {
        forget()
        if stack.isEmpty { _ = close(); return }
        takesReturn = takesReturn && sheet != nil
        if sheet == nil { (hasKeys, points, isRested, isTouched, pointed, standsFrom) = (false, false, given.contains(""), false, nil, now + Design.Time.stands) }
        (sheet, spots, bar, typing, leaveAt) = (.line, [], nil, nil, nil)
        if restsOnLine { restUntil = nil }
    }
    private mutating func whole(byPointer: Bool, _ now: Double) {
        (sheet, spots, bar, typing, restUntil, self.byPointer) = (.whole, [], nil, nil, nil, byPointer)
        reply = byPointer ? pointed ?? reply : reply
        if reply.map(stack.contains) != true { reply = stack.first }
    }

    private mutating func show(byPointer: Bool, _ now: Double, isHub: Bool = false) {
        // A sheet that only the pointer opened waits for the keys like one that came by itself.
        (sheet, hasKeys, points, isRested, self.byPointer, isStill, open, shown) = (hasClock && !isHub ? .clock : .hub, !byPointer, byPointer, false, byPointer, true, nil, [])
        (standsFrom, wish, spots, bar, over, restUntil, closeAt, typing) = (now + Design.Time.stands, .first(nil), [], nil, nil, nil, nil, nil)
        // Whoever opened it with a key or a click has turned to it; the pointer alone has not, whatever was before.
        isTouched = !byPointer
        letGo()
    }

    private mutating func close() -> [Effect] {
        // The keyboard was there for this reply, not for the lines below it.
        if isReading { (hasKeys, isTouched) = (false, false) }
        forget()
        let waits = !stack.isEmpty, hadKeys = hasKeys, isHubs = isUsers
        // Line and whole are two sizes of one thing, and only an empty stack ends it.
        if showsStack, waits, !isQuiet { (sheet, lost, keyAt) = (.line, nil, -.infinity); (spots, bar, typing, leaveAt, restUntil) = ([], nil, nil, nil, nil); return [] }
        (points, isRested, lost, keyAt) = (false, false, nil, -.infinity)
        behind = nil
        (sheet, hasKeys, byPointer, open, leaveAt, restUntil, closeAt, typing) = (nil, false, false, nil, nil, nil, nil, nil)
        letGo()
        lifted = nil
        showsDead = false
        deadUntil = 0
        // What waits is there again. Whoever just turned away from the hub is not asked for the keys again.
        if waits, !isQuiet { (sheet, isRested, spots, bar) = (.line, isHubs && hadKeys || given.contains(""), [], nil) }
        return []
    }
}
