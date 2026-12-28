import AppKit
import HubCore

// What came, under the notch (build/moments/arrive.html, version 1): the black grows by one line for each, in the order they came. Pointing at a
// line opens the reply behind its own first line; a held Enter dims all of it, the black gives way and springs back, and letting go takes it away.

/// What stands there.
struct Stack: Equatable {
    struct Item: Equatable {
        var key: String, name: String
        /// As it was written; with `spans` the core has read it already.
        var text: String, spans: [Span]? = nil
        /// What it says without any words.
        var ends = ""
        var isCut = false
        /// It needs the user: a small white line in the margin.
        var needs = false
        /// How long ago it came: "2m".
        var time = ""
        /// The way to the chat, and what stands in the foot instead of it while words are written.
        var link: Stop?
        /// Words back to the chat. They take the foot as soon as somebody writes.
        var field: Row?
        /// What became of them.
        var told: String?
    }
    var items: [Item]
    /// The one that stands there whole.
    var open: String?
    var isArmed = false
    /// It was opened from the page: Return held leads to its chat, and nothing is dismissed.
    var isRead: Bool { open.map(Machine.isRead) ?? false }

    var stops: [Stop] {
        items.flatMap { i in [Stop(key: i.key + ":t", item: i.key, says: "Shows all of it", act: .whole), i.key == open ? i.link : nil, i.key == open ? i.field?.stop : nil].compactMap { $0 } }
    }
}

/// How it moves, without a layer: the rows, the black around them, and where everything is at this moment. Points from the screen's upper edge.
struct Arriving: Equatable {
    struct Line: Equatable {
        var key: String, full: Double
        /// How far it is there, and how far it is open.
        var here = Spring(0), open = Spring(0)
        /// How far its text is moved up.
        var scroll = Spring(0)
        var leaves = false
    }
    struct Row: Equatable { var key: String, y: Double, height: Double, here: Double, open: Double, scroll: Double, gap: Double, hair: Double }
    private(set) var lines: [Line] = []
    private(set) var open: String?
    private(set) var isGone = false
    private var opens = Spring(0), goes = Spring(0), dent = Spring(0)
    private(set) var thumb = Spring(0)
    /// Of the open one.
    var scroll: Spring { lines.first { $0.key == open }?.scroll ?? Spring(0) }
    private var grip = Grip(), scrolledAt = -Double.infinity
    var held: Double { grip.held }
    /// The lower edge leads while it moves, as it is pushed from the notch.
    private(set) var sag = 0.0
    private(set) var height: Double
    let band: Double
    /// How far down it may reach, what the foot needs more for long words, and what a long reply leaves free, so that it ends with a whole line.
    var most = 0.0, footMore = 0.0, less = 0.0

    private typealias A = Design.Arrive
    private typealias M = Design.Motion
    init(band: Double) { (self.band, height) = (band, band) }

    var isEmpty: Bool { lines.isEmpty }
    /// How far a reply is open; how far it has gone back into the notch.
    var opened: Double { min(1.05, max(0, opens.x)) }
    var gone: Double { Black.ease(goes.x) }
    var press: Double { dent.x }
    private var foot: Double { A.foot + footMore }

    /// `all`: the lines with the height of their whole text; nil: it goes back into the notch.
    mutating func show(_ all: [(key: String, full: Double)]?, open new: String?, holdFrom: Double?, at now: Double, jump: Bool) {
        grip.set(all == nil ? nil : holdFrom, at: now)
        guard let all, !all.isEmpty else {
            if !lines.isEmpty, !isGone { isGone = true; aim(jump: jump) }
            return
        }
        if isGone { isGone = false; if goes.x > 0.5 { lines = []; grip = Grip() }; goes.go(0, M.retreat, jump: jump || lines.isEmpty) }
        var next: [Line] = all.map { a in
            var l = lines.first { $0.key == a.key } ?? Line(key: a.key, full: a.full)
            (l.full, l.leaves) = (a.full, false)
            return l
        }
        // What was dealt with somewhere else closes where it stood.
        for (i, l) in lines.enumerated() where !all.contains(where: { $0.key == l.key }) && !jump {
            var l = l
            l.leaves = true
            let after = lines[..<i].last { old in next.contains { $0.key == old.key } }
            next.insert(l, at: after.flatMap { a in next.firstIndex { $0.key == a.key } }.map { $0 + 1 } ?? 0)
        }
        lines = next
        if open != new { scrolledAt = -.infinity }
        open = new
        aim(jump: jump)
    }

    /// The room has changed.
    mutating func settle(jump: Bool) { aim(jump: jump) }
    private mutating func aim(jump: Bool) {
        for i in lines.indices {
            lines[i].here.go(lines[i].leaves ? 0 : 1, M.arrive, jump: jump)
            lines[i].open.go(lines[i].key == open && !isGone && !lines[i].leaves ? 1 : 0, M.reply, jump: jump)
            // It closes over its own first line, wherever it was read.
            if lines[i].key != open { lines[i].scroll.go(0, M.reply, jump: jump) } else if lines[i].scroll.to > reach { lines[i].scroll.go(reach, M.scroll, jump: jump) }
        }
        opens.go(open != nil && !isGone ? 1 : 0, M.unfold, jump: jump)
        goes.go(isGone ? 1 : 0, M.retreat, jump: jump)
        if jump { height = target; sag = 0; if isGone { lines = [] } }
    }

    /// The room for the open reply, and how far it can be scrolled.
    var room: Double {
        let n = Double(lines.filter { !$0.leaves }.count), i = lines.firstIndex { $0.key == open }
        let between = lines.count < 2 ? 0 : A.gap * (i.map { $0 > 0 && $0 < lines.count - 1 } == true ? 2 : 1)
        return max(A.line, most - band - A.top - 1 - A.bottom - foot - max(0, n - 1) * A.pitch - between - 4 - less)
    }
    private var openFull: Double { lines.first { $0.key == open }?.full ?? A.line }
    var reach: Double { max(0, openFull - room) }
    /// What of the open text can be seen, once it has come to rest.
    var sight: ClosedRange<Double>? { open == nil ? nil : scroll.to ... scroll.to + min(openFull, room) }

    mutating func scroll(to y: Double, at now: Double, jump: Bool) {
        guard let i = lines.firstIndex(where: { $0.key == open }) else { return }
        lines[i].scroll.go(min(max(0, y), reach), M.scroll, jump: jump)
        scrolledAt = now
    }

    /// False when all rests.
    mutating func step(_ d: Double, _ now: Double, isStill: Bool = false) -> Bool {
        guard !lines.isEmpty else { return false }
        let was = held
        grip.step(d, now, falls: !isGone)
        let press = isGone ? 0 : A.dent * Black.out(held) + (held >= 1 ? A.dentArmed : 0)
        dent.go(press, M.press, jump: isStill)
        if isStill { dent.go(0, jump: true) }
        for i in lines.indices { lines[i].here.step(d, near: 0.001, slow: 0.005); lines[i].open.step(d, near: 0.001, slow: 0.005); lines[i].scroll.step(d) }
        opens.step(d, near: 0.001, slow: 0.005); goes.step(d, near: 0.001, slow: 0.005)
        dent.step(d, near: 0.02, slow: 0.1)
        lines.removeAll { $0.leaves && $0.here.rests }
        thumb.go(now - scrolledAt < A.thumb.stays ? 1 : 0, M.thumb, jump: isStill); thumb.step(d, near: 0.004, slow: 0.02)
        let before = height
        height = rows.1
        if d > 0 {
            let v = isStill ? 0 : (height - before) / d
            sag += (min(4.5, max(-4, v * 0.012)) - sag) * min(1, d / 0.045)
            if abs(sag) < 0.02, v == 0 { sag = 0 }
        }
        if isGone, goes.rests { lines = []; height = band; grip = Grip(); sag = 0; dent = Spring(0); return false }
        return sag != 0 || held != was || grip.isHeld && held < 1 || now - scrolledAt < A.thumb.stays + 0.1 || !([opens, goes, dent, thumb] + lines.flatMap { [$0.here, $0.open, $0.scroll] }).allSatisfy(\.rests)
    }

    /// Where every line is now, and the lower edge of the black.
    var rows: ([Row], Double) {
        let first = Black.part(lines.first?.here.x ?? 0), room = room
        var y = band + first * A.top, out: [Row] = []
        for (i, l) in lines.enumerated() {
            let here = max(0, l.here.x), open = min(1.03, max(0, l.open.x)), next = i + 1 < lines.count ? lines[i + 1] : nil
            let h = here * (A.pitch + open * (min(l.full, room) + 4 - A.pitch)), hair = next.map { max(open, Black.part($0.open.x)) } ?? 0
            let gap = A.gap * hair * max(0, next?.here.x ?? 0) * Black.part(here)
            out.append(Row(key: l.key, y: y, height: h, here: here, open: open, scroll: l.scroll.x, gap: gap, hair: hair))
            y += h + gap
        }
        return (out, max(band, Black.mix(y + first * A.bottom + foot * opened, band, gone)))
    }
    /// Where that edge would be if nothing went back into the notch.
    var low: Double { let all = rows.0; return (all.last.map { $0.y + $0.height } ?? band) + Black.part(lines.first?.here.x ?? 0) * A.bottom + foot * opened }
    /// Where the foot begins: so far over the lower edge, and never on what stands above it. As long as there is no room for it, it waits under the edge.
    var footTop: Double { let (all, h) = rows; return max(h - A.line - A.low - footMore, all.last.map { $0.y + $0.height } ?? band) }
    /// Where the lower edge is going.
    var target: Double {
        guard !isGone, !lines.isEmpty else { return band }
        let n = lines.filter { !$0.leaves }
        var y = band + A.top + A.bottom + Double(n.count) * A.pitch
        if let i = n.firstIndex(where: { $0.key == open }) { y += min(n[i].full, room) + 4 - A.pitch + foot + A.gap * Double((i > 0 ? 1 : 0) + (i < n.count - 1 ? 1 : 0)) }
        return y
    }
}

/// How strongly Enter is held. Let go early it falls back quickly.
struct Grip: Equatable {
    private(set) var held = 0.0
    private var from: Double?
    var isHeld: Bool { from != nil }

    private func part(_ now: Double) -> Double { from.map { Black.part((now - $0) / Design.Time.hold) } ?? held }
    mutating func set(_ new: Double?, at now: Double) { if new == nil, from != nil { held = max(held, now > 0 ? part(now) : held) }; from = new }
    mutating func step(_ d: Double, _ now: Double, falls: Bool) { if from != nil { held = part(now) } else if falls { held = max(0, held - d / Design.Black.lets) } }
}

@MainActor final class ArriveLayer {
    let root = Bare()
    private(set) var stack: Stack?
    private(set) var moving = Arriving(band: 0)
    /// With less motion nothing travels: it is there and gone, softly.
    var isStill = false
    var scale = 2.0
    var hidesField = false
    /// Glass can lie under the black while Enter is held.
    var thaws = false
    var glaze: Glaze? { root.isHidden ? nil : black.glaze }
    private var replies: [String: (Stack.Item, Passage)] = [:], layers: [String: RowLayer] = [:], times: [String: PieceLayer] = [:]
    private let black = BlackLayer(), body = Bare(), hairs = Bare(), thumb = Bare(), hint = PieceLayer(), way = PieceLayer(), field = PieceLayer()
    private let edge = Dusk()
    private var fade = Fade(1), place: Place?, shownAt = 0.0
    private typealias A = Design.Arrive
    private typealias B = Design.Black

    init() {
        for l in [black, body] { root.addSublayer(l) }
        for l in [hairs, thumb, hint, way, field] as [CALayer] { body.addSublayer(l) }
        (thumb.cornerRadius, body.masksToBounds, root.isHidden) = (A.thumb.width / 2, true, true)
        thumb.backgroundColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: A.thumb.ink)
    }

    /// Its two sides, those of the strip, and between them the words with the column of the times.
    private var left: Double { Double(place?.black.lowerBound ?? 0) }
    private var right: Double { Double(place?.black.upperBound ?? 0) }
    private var begin: Double { left + A.side }
    var wide: Double { right - left - 2 * A.side }
    private var width: CGFloat { max(1, wide - A.time) }
    private var ink = Passage.Inks()
    /// The user wants more contrast, or nothing that shines through.
    var isPlain = false { didSet {
        if isPlain != oldValue { ink = isPlain ? Passage.Inks(two: B.plain.two, three: B.plain.three) : Passage.Inks(); replies = [:]; layers.values.forEach { $0.removeFromSuperlayer() }; layers = [:]; if let s = stack { show(s, holdFrom: nil, in: place!, at: shownAt, jump: true) } }
    } }

    var isShown: Bool { !moving.isEmpty }

    func reply(_ i: Stack.Item) -> Passage {
        if let (old, r) = replies[i.key], old.name == i.name, old.text == i.text, old.spans == i.spans, old.isCut == i.isCut, old.ends == i.ends { return r }
        let r = Passage(name: i.name, text: i.text, spans: i.spans, ends: i.ends, isCut: i.isCut, width: width, ink: ink)
        replies[i.key] = (i, r)
        return r
    }

    /// nil: it goes.
    func show(_ new: Stack?, holdFrom: Double?, in place: Place, at now: Double, jump: Bool) {
        shownAt = now
        if self.place != place { replies = [:]; layers.values.forEach { $0.removeFromSuperlayer() }; layers = [:] }
        if self.place != place || moving.isEmpty { self.place = place; if moving.isEmpty || jump { moving = Arriving(band: place.band) } }
        guard let new else {
            guard !moving.isEmpty else { return }
            if isStill { fade.go(0, now, B.fade, jump: jump) }
            if !isStill || jump { moving.show(nil, open: nil, holdFrom: nil, at: now, jump: jump) }
            stack = nil
            if jump { draw(now) }
            return
        }
        let isFresh = stack == nil
        if fade.at(now) < 1 || moving.isEmpty { if moving.isEmpty { fade = Fade(isStill ? 0 : 1) }; fade.go(1, now, B.fade, jump: !isStill || jump) }
        stack = new
        moving.most = min((Double(place.height) * A.deepest).rounded(), Double(place.lowest))
        let open = new.items.first { $0.key == new.open }
        moving.footMore = open.map { Double(max(0, footLines($0) - 1)) * A.line } ?? 0
        // Only the open one is set whole. The others keep their height for as long as they close.
        moving.less = 0
        moving.show(new.items.map { i in (i.key, i.key == new.open || layers[i.key]?.isWhole == true ? reply(i).full : A.line) }, open: new.open, holdFrom: holdFrom, at: now, jump: jump || isStill)
        // What it shows ends with a whole line, however the paragraphs are apart.
        if let open, moving.reach > 0 { let r = moving.room; moving.less = r - Double(reply(open).end(above: r)); moving.settle(jump: jump || isStill) }
        for i in new.items {
            let t = times[i.key] ?? { let t = PieceLayer(); times[i.key] = t; body.addSublayer(t); return t }(), (r, w) = atRight(i.time, .third)
            t.contentsScale = scale
            t.show(Piece(key: "", frame: CGRect(x: 0, y: 0, width: w, height: A.line), runs: [r]), look)
            let l = layers[i.key] ?? { let l = RowLayer(); l.contentsScale = scale; layers[i.key] = l; body.insertSublayer(l, at: 0); return l }()
            l.show(reply(i), needs: i.needs, isOpen: i.key == new.open, scale: scale, changesAt: jump || isStill ? nil : now)
        }
        // It only grows while the pointer goes from one line that came to the next. A reply that was opened from the page, and whatever comes after
        // nothing was there, begins with its own height: else letters typed far under a short reply would go into its field.
        let isNext = new.open != nil && !isFresh && (new.open == tallOf || !Machine.isRead(new.open!) && !(tallOf.map(Machine.isRead) ?? false))
        (tallest, tallOf) = (isNext ? max(tallest, moving.target) : moving.target, new.open)
        for k in replies.keys where !new.items.contains(where: { $0.key == k }) { replies[k] = nil }
        write(new, open, isHeld: holdFrom != nil)
    }

    // MARK: the foot

    private func says(_ i: Stack.Item) -> String { i.field.map { $0.stop.says } ?? "" }
    private func fieldRun(_ i: Stack.Item) -> Run? {
        guard let f = i.field, f.isUsed else { return nil }
        let draft = f.draft ?? ""
        return Run(text: draft.isEmpty ? f.label : draft, face: .page, ink: draft.isEmpty ? .second : .ink, width: width - Type.width(says(i), .page) - A.side, most: .max)
    }
    private func footLines(_ i: Stack.Item) -> Int { fieldRun(i).map { ($0.text == i.field?.label ? 1 : min(Design.fieldLines, $0.set.lines.count)) } ?? 1 }

    /// Words whose ink ends one point before their layer does, and how wide that is: so all of them end on one line, whatever their last letter is.
    private func atRight(_ t: String, _ i: Ink) -> (Run, Double) {
        let wide = Double(Type.width(t, .page)).rounded(.up) + 1
        return (Run(text: t, face: .page, ink: i, x: wide - 1 - Type.inkEnd(t, .page), width: wide), wide)
    }

    var look: Design.Look { var l = Design.strip; (l.ink, l.second, l.third) = (ink.one, ink.two, ink.three); return l }
    /// A reply that was opened from the page is read, not dismissed: a held Enter leads to its chat, and "Open Claude" answers the key as on the page.
    private var reads = false
    private func write(_ s: Stack, _ open: Stack.Item?, isHeld: Bool = false) {
        func put(_ l: PieceLayer, _ r: Run?, _ height: Double = A.line, _ kind: Piece.Kind = .text, wide: Double? = nil) {
            l.contentsScale = scale
            l.isHidden = r == nil
            guard var r else { return }
            r.width = max(r.width, 1)
            l.show(Piece(key: "", frame: CGRect(x: 0, y: 0, width: wide ?? r.width.rounded(.up), height: height), kind: kind, runs: [r]), look)
        }
        guard let open else { return }
        let f = fieldRun(open)
        func words(_ t: String, _ i: Ink) -> Run { Run(text: t, face: .page, ink: i, width: Type.width(t, .page) + 1) }
        reads = s.isRead && f == nil
        put(hint, f != nil ? nil : open.told.map { words($0, .ink) } ?? (s.isRead ? open.field.map { _ in words(A.answer, .third) } : s.isArmed ? words("Release to dismiss", .ink) : words("Hold Enter to dismiss", .third)))
        // "Open Claude" answers the key at once, as on the page: lit while Enter is held, "Release" when it is long enough.
        let (r, w) = atRight(f != nil ? says(open) : s.isRead && s.isArmed ? "Release" : "Open Claude", reads && (isHeld || s.isArmed) ? .ink : .second)
        put(way, f != nil || open.link != nil ? r : nil, wide: w)
        put(field, f, Double(footLines(open)) * A.line, .field(isUsed: true, hasBar: true))
    }

    // MARK: time

    func step(_ d: Double, _ now: Double) -> Bool {
        guard !moving.isEmpty else { return false }
        if isStill, stack == nil, fade.rests(now) { moving.show(nil, open: nil, holdFrom: nil, at: now, jump: true) }
        return moving.step(d, now, isStill: isStill) || !fade.rests(now)
    }

    func draw(_ now: Double) {
        root.isHidden = moving.isEmpty
        guard !moving.isEmpty, place != nil else { (Array(layers.values) + Array(times.values)).forEach { $0.removeFromSuperlayer() }; (layers, times) = ([:], [:]); replies = stack == nil ? [:] : replies; return }
        let m = moving, (rows, h) = m.rows, band = m.band, left = left, right = right, g = m.gone, o = m.opened
        // The black.
        let dent = m.press * (1 - g), by = m.sag * (1 - 0.5 * o) - dent
        let bump = Black.Bump(at: (right - left) / 2, half: min((right - left) * 0.36, A.dentWide), by: by)
        // It turns into glass at its edge as the hold grows, and takes that along when it goes.
        let clear = thaws && !isPlain ? Black.ease(m.held) * Black.part(1 - g * 1.2) * (fade.at(now) < 1 ? 0 : 1) : 0
        root.opacity = Float(fade.at(now))
        // The words, cut by the lower edge.
        let x = begin, w = wide
        body.frame = CGRect(x: left, y: band, width: right - left, height: max(0, h + max(0, by) - band))
        body.bounds.origin = body.frame.origin
        // Back into the notch the edge passes over all of it.
        edge.lie(on: body, edge: h, clear: A.bottom + 4 - (m.low - h), keeps: A.bottom + 4)
        // Released, the words are out before the edge passes over them: it would cut a line for the time of a picture.
        let dim = 1 - Design.Hold.dim * Black.out(m.held), stays = Black.part(1 - g * (m.held > 0 && thaws ? 4 : 1.5))
        var lines: [(Double, Double)] = []
        for r in rows {
            guard let l = layers[r.key] else { continue }
            let strength = dim * stays * (moving.lines.first { $0.key == r.key }!.leaves ? Black.part(r.here * 1.4 - 0.4) : 1)
            l.draw(r, x: x, width: Double(width), scroll: r.scroll, strength: strength)
            if let t = times[r.key] { t.position = CGPoint(x: x + w - Double(t.piece.frame.width) + 1, y: r.y); t.opacity = Float(strength * Black.part((r.height - A.line) / 4)) }
            if r.gap > 0.3 { lines.append((r.y + r.height + r.gap / 2 - 0.5, Black.part(r.hair * 1.3) * dim * stays)) }
        }
        for (k, l) in layers where !rows.contains(where: { $0.key == k }) { l.removeFromSuperlayer(); layers[k] = nil }
        for (k, t) in times where !rows.contains(where: { $0.key == k }) { t.removeFromSuperlayer(); times[k] = nil }
        while (hairs.sublayers?.count ?? 0) < lines.count { let l = Bare(); l.backgroundColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: A.hair.ink); hairs.addSublayer(l) }
        for (i, l) in (hairs.sublayers ?? []).enumerated() {
            l.isHidden = i >= lines.count
            // Never thinner than a pixel.
            if i < lines.count { l.frame = CGRect(x: x, y: lines[i].0, width: w, height: max(A.hair.width, 1 / scale)); l.opacity = Float(lines[i].1) }
        }
        // Where in the text it is.
        let row = rows.first { $0.key == m.open }, seen = m.thumb.x * Black.part(row?.open ?? 0)
        thumb.opacity = Float(max(0, seen) * stays)
        if let row, seen > 0.01, let full = m.lines.first(where: { $0.key == m.open })?.full {
            let long = max(A.thumb.least, row.height * row.height / full)
            thumb.frame = CGRect(x: right - 6, y: row.y + 2 + (row.height - 4 - long) * Black.part(m.scroll.x / max(1, full - row.height)), width: A.thumb.width, height: long)
        }
        // The foot.
        // It is seen only as far as the black has room for it.
        let y = m.footTop, there = min(Black.part((o - 0.55) / 0.4), Black.part((h - y - A.line - m.footMore) / A.low + 0.001)) * stays
        hint.position = CGPoint(x: x, y: y); hint.opacity = Float(there)
        way.position = CGPoint(x: x + w - Double(way.piece.frame.width) + 1, y: y); way.opacity = Float(there * (reads ? 1 : dim * (1 - (clear > 0 ? Black.ease(m.held) : 0))))
        field.position = CGPoint(x: x, y: y); field.opacity = hidesField ? 0 : Float(there)
        // "Open Claude" means nothing while Enter is held, and goes. The black grows with the hold, under words that stay.
        let grown = thaws && !isPlain ? Design.Hold.grow * min(1, m.press / A.dent) * (1 - g) : 0
        black.draw((left, right), band: band, bottom: h + grown, bump: bump, thaw: clear, foot: A.low + grown, isPlain: isPlain)
    }

    // MARK: for the pointer, the keys and the tests

    /// What it covers once it rests, from the strip's lower edge on. While replies are open it only grows: else a shorter one would slip away from
    /// under the pointer that opened it, and all of it would close.
    var frame: CGRect? {
        guard let place, stack != nil else { return nil }
        return CGRect(x: left, y: place.band, width: right - left, height: tallest - place.band)
    }
    private var tallest = 0.0, tallOf: String?
    private var footY: Double { moving.footTop }

    /// The stop under a point of the window: a link, the way to the chat, or the line itself.
    func stop(at p: CGPoint) -> String? {
        guard let stack, let f = frame, f.contains(p), p.y <= moving.height else { return nil }
        if let i = stack.items.first(where: { $0.key == stack.open }) {
            if p.y >= CGFloat(footY - 3) {
                if i.field?.isUsed != true, let l = i.link, p.x >= right - A.side - Type.width("Open Claude", .page) - 8 { return l.key }
                if stack.isRead, i.told == nil, let f = i.field, !f.isUsed, p.x <= begin + Type.width(A.answer, .page) + 8 { return f.stop.key }
                return nil
            }
            if let row = moving.rows.0.first(where: { $0.key == i.key }), p.y >= row.y, p.y < row.y + row.height, let n = link(i, CGPoint(x: p.x - begin, y: p.y - row.y + moving.scroll.x)) { return i.key + ":l\(n)" }
        }
        let rows = moving.rows.0
        return (rows.last { p.y >= $0.y - 2 } ?? rows.first).map { $0.key + ":t" }
    }
    /// Where a link of the open reply leads: its key ends with its number.
    func url(_ key: String) -> String? {
        guard let i = stack?.items.first(where: { $0.key == stack?.open }), key.hasPrefix(i.key + ":l"), let n = Int(key.dropFirst(i.key.count + 2)), let all = Optional(reply(i).all.links), all.indices.contains(n) else { return nil }
        return all[n].url
    }
    /// Whether its text shows its beginning and its end.
    var ends: (Bool, Bool) { (moving.scroll.to < 1, moving.scroll.to > moving.reach - 1) }
    private func link(_ i: Stack.Item, _ p: CGPoint) -> Int? { reply(i).all.links.firstIndex { $0.frame.insetBy(dx: -2, dy: 0).contains(p) } }

    /// Where the words of the field in use stand.
    var fieldFrame: CGRect? {
        guard let i = stack?.items.first(where: { $0.key == stack?.open }), let r = fieldRun(i) else { return nil }
        return CGRect(x: begin, y: footY, width: r.width, height: Double(footLines(i)) * A.line)
    }
    /// Whether this line can be read now.
    func shows(_ key: String) -> Bool { stack != nil && fade.at(shownAt + 1) == 1 && moving.lines.contains { $0.key == key && $0.here.x > 0.9 } }

    /// Every line with its words, the open one with all of them, its links and the way to the chat.
    func voices(_ spots: [Spot]) -> [Voice] {
        guard let stack else { return [] }
        let rows = moving.rows.0, left = begin
        func stop(_ key: String) -> Voice.Press? { spots.first { $0.stop.key == key }.map { .row($0.stop) } }
        return stack.items.flatMap { i -> [Voice] in
            guard let r = rows.first(where: { $0.key == i.key }) else { return [] }
            let f = CGRect(x: left, y: r.y, width: wide, height: max(A.line, r.height)), all = reply(i)
            guard i.key == stack.open else { return [Voice(key: i.key, words: [all.closed, i.time].filter { !$0.isEmpty }.joined(separator: ", "), frame: f, press: stop(i.key + ":t"))] }
            var out = [Voice(key: i.key, words: [i.name, all.spoken.isEmpty ? i.ends : all.spoken].joined(separator: ". "), frame: f)]
            for (n, l) in all.all.links.enumerated() {
                let at = l.frame.offsetBy(dx: left, dy: r.y - moving.scroll.x)
                if f.intersects(at) { out.append(Voice(key: i.key + ":l\(n)", words: l.words, frame: at.intersection(f), press: .link(l.url))) }
            }
            if let t = i.told { out.append(Voice(key: i.key + ":told", words: t, frame: CGRect(x: left, y: footY, width: wide / 2, height: A.line))) }
            else if let f = i.field, !f.isUsed { out.append(Voice(key: i.key + ":f", words: f.label, frame: CGRect(x: left, y: footY, width: wide / 2, height: A.line), press: stop(i.key + ":f"))) }
            if i.link != nil { out.append(Voice(key: i.key + ":o", words: "Open Claude", frame: CGRect(x: left + wide / 2, y: footY, width: wide / 2, height: A.line), press: stop(i.key + ":o"))) }
            return out
        }
    }

    func scroll(by d: Double, at now: Double) { moving.scroll(to: moving.scroll.x + d, at: now, jump: true) }
    /// By what can be seen, two lines less, and again to a whole line at its lower edge.
    func scroll(isUp: Bool, at now: Double) {
        let to = moving.scroll.to + (isUp ? -1 : 1) * max(A.line, moving.room - 3 * A.line), open = stack?.items.first { $0.key == stack?.open }
        moving.scroll(to: to <= 0 || to >= moving.reach ? to : open.map { Double(reply($0).end(above: to + moving.room + 0.5)) - moving.room } ?? to, at: now, jump: isStill)
    }

    /// For tests: where each part of the foot begins and how much of it is seen, and the same of the times.
    var foot: [(y: Double, seen: Double)] { [hint, way, field].filter { !$0.isHidden }.map { (Double($0.position.y), Double($0.opacity)) } }
    func time(_ key: String) -> (y: Double, seen: Double)? { times[key].map { (Double($0.position.y), Double($0.opacity)) } }
    /// For tests: how many layers hold a picture of words.
    var pictures: Int { layers.values.reduce(0) { $0 + $1.pictures } }
    func layer(_ key: String) -> RowLayer? { layers[key] }
    /// Where the words begin right now.
    var words: Double? { layers.values.first.map { Double($0.frame.minX - $0.bounds.minX) } }
}

/// One line, or a whole reply behind it.
final class RowLayer: Bare {
    @MainActor private var reply: Passage?
    @MainActor private let head = Bare(), first = Drawing(), after = Drawing(), dots = Drawing(), rest = Bare(), tiles = Tiles(), line = Bare()
    @MainActor private lazy var ends: CAGradientLayer = { let g = CAGradientLayer(); g.delegate = Still.one; return g }()
    @MainActor private lazy var headEnd = Dusk()
    @MainActor private lazy var restEnd = Dusk()
    @MainActor private lazy var side: CAGradientLayer = { let g = CAGradientLayer(); g.delegate = Still.one; (g.startPoint, g.endPoint) = (.zero, CGPoint(x: 1, y: 0)); return g }()
    /// The white line in the margin, seen from the first letter.
    static let mark = CGRect(x: -8, y: 2, width: 2.5, height: 12)
    /// It was open, so its whole text is set.
    @MainActor private(set) var isWhole = false
    @MainActor private var scale = 2.0
    private typealias A = Design.Arrive
    /// What sticks out of the words: the mark in the margin, and plates under code.
    private static let out = 11.0

    /// The words that were here before, on their way out, and when the new ones stand there.
    @MainActor private(set) var old: Drawing?, stands = -Double.infinity

    /// `changesAt`: from then on other words in the closed line go out and come in as on the page. nil: they are there at once.
    @MainActor func show(_ r: Passage, needs: Bool, isOpen: Bool, scale s: Double, changesAt now: Double? = nil) {
        if head.superlayer == nil {
            addSublayer(rest); rest.addSublayer(tiles); addSublayer(head); for l in [first, after, dots] { head.addSublayer(l) }; addSublayer(line)
            for l in [head, rest] { l.masksToBounds = true }
            (line.backgroundColor, line.cornerRadius) = (.white, Self.mark.width / 2)
        }
        scale = s
        line.isHidden = !needs
        if isOpen { isWhole = true }
        if old != nil, isOpen || now.map({ $0 > stands + 0.1 }) ?? true { old?.removeFromSuperlayer(); (old, first.mask) = (nil, nil) }
        guard r !== reply else { return }
        let was = reply
        reply = r
        // The letters that a closed line shows, those that come when it opens, and the sign that there are more. No letter is ever cut through.
        let f = CGRect(x: -4, y: -2, width: r.width + 8, height: A.line + 4)
        for l in [first, after, dots] { l.contentsScale = s }
        first.set(f) { c in r.drawFirst(isAfter: false, in: c) }
        after.set(f) { c in r.drawFirst(isAfter: true, in: c) }
        dots.set(f) { c in r.drawDots(in: c) }
        // What is still to come simply comes with other words.
        guard let was, let now, !isOpen, was.closed != r.closed, now > stands - Design.Lines.come else { return }
        let g = Drawing(), from = r.differs(from: was), out = Design.Lines.out, come = Design.Lines.come
        g.contentsScale = s
        g.set(f) { c in was.drawFirst(isAfter: false, in: c); if was.cut.isCut { was.drawDots(in: c) } }
        old?.removeFromSuperlayer()
        head.addSublayer(g)
        (old, stands) = (g, now + out + come)
        WordLayer.wipe(g, inset: 4, [(from, .infinity)], isOut: true, now, out)
        WordLayer.wipe(first, inset: 4, [(from, .infinity)], isOut: false, now + out, come)
        if r.cut.isCut { dots.appear(come, at: now + out) }
    }

    @MainActor func draw(_ r: Arriving.Row, x: Double, width: Double, scroll: Double, strength: Double) {
        guard let reply else { return }
        let out = Self.out, h = max(0, r.height), open = Black.part(r.open)
        frame = CGRect(x: x - out, y: r.y, width: width + 2 * out, height: h)
        bounds = CGRect(x: -out, y: 0, width: width + 2 * out, height: h)
        masksToBounds = true
        opacity = Float(strength)
        // Its edges are soft where the text goes on under them.
        let above = min(A.above, max(0, scroll))
        if above > 0.2, h > 1 {
            (ends.frame, ends.colors, ends.locations) = (bounds, [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 1)], [0, NSNumber(value: above / h)])
            if mask == nil { mask = ends }
        } else if mask != nil { mask = nil }
        // The first line is uncovered to its end.
        head.frame = CGRect(x: -4, y: -scroll - 2, width: width + 8, height: A.line + 4)
        head.bounds.origin = CGPoint(x: -4, y: -2)
        headEnd.lie(on: head, edge: h + scroll, clear: h + scroll - A.line, keeps: 4)
        // Behind the cut the letters come out from left to right, softly.
        (after.isHidden, dots.opacity) = (open <= 0, reply.cut.isCut ? Float(1 - Black.ease(open * 4)) : 0)
        if open > 0, open < 0.995 {
            let w = width + 8, to = Black.mix(Double(reply.cut.width), width + 16 + A.soft, Black.ease(open * 1.25)) + 4, a = NSNumber(value: Black.part((to - A.soft) / w)), b = NSNumber(value: Black.part(to / w))
            let on = CGColor(gray: 0, alpha: 1), off = CGColor(gray: 0, alpha: 0)
            side.frame = after.bounds
            (side.colors, side.locations) = reply.isTurned ? ([off, on], [NSNumber(value: 1 - b.doubleValue), NSNumber(value: 1 - a.doubleValue)]) : ([on, off], [a, b])
            if after.mask == nil { after.mask = side }
        } else if after.mask != nil { after.mask = nil }
        // The lines below, as many pictures as can be seen.
        let low = scroll + h
        rest.isHidden = h <= A.pitch + 0.2 || open <= 0
        // Until there is room for one of them it is no more than a hint.
        rest.opacity = Float(Black.ease((h - A.pitch) / A.line))
        rest.frame = CGRect(x: -4, y: A.line - scroll, width: width + 8, height: max(0, h - 4 * open - A.line + scroll + 4))
        rest.bounds.origin = CGPoint(x: -4, y: A.line)
        restEnd.lie(on: rest, edge: low, clear: low - Double(reply.full), keeps: 4)
        if rest.isHidden { tiles.show(from: 1, to: 0) } else { tiles.set(reply.all, width: width, scale: scale); tiles.show(from: scroll, to: low) }
        (line.frame, line.opacity) = (Self.mark.offsetBy(dx: 0, dy: -scroll), Float(Black.part((h - A.line) / 4)))
    }

    @MainActor var pictures: Int { tiles.count + 1 }
}

/// Something drawn once, in its own places.
final class Drawing: Bare {
    @MainActor private var paint: ((CGContext) -> Void)?
    @MainActor func set(_ f: CGRect, _ p: @escaping (CGContext) -> Void) {
        paint = p
        anchorPoint = .zero
        contentsFormat = .RGBA8Uint
        (position, bounds) = (f.origin, f)
        setNeedsDisplay()
    }
    override func draw(in c: CGContext) {
        nonisolated(unsafe) let me = self, c = c
        MainActor.assumeIsolated { me.paint?(c) }
    }
}
