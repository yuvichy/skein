import Accelerate
import AppKit

// Draws the question in the middle (Plates.swift). Over an open page, that one steps back: a picture of it, out of focus and made once when the question
// comes, lies in its place, and the glass dissolves into black. With nothing open before, the page comes out of the notch out of focus already,
// and goes back like that.

@MainActor final class AskLayer {
    /// `veil` lies over the page, inside its edges; `root` on top of everything.
    let root = Bare(), veil = Bare()
    /// The page out of focus. It ends at the black as the page itself does, so that one draws its edge, too.
    let picture = Bare()
    private(set) var question: Query?
    private(set) var moving = Asking()
    /// With less motion nothing travels: it is there and gone, softly.
    var isStill = false
    /// The user wants more contrast, or nothing that shines through.
    var isPlain = false { didSet { if isPlain != oldValue { dress(); again() } } }
    var scale = 2.0
    var hidesField = false
    /// The page behind is only there for the question: nobody sees it sharp, neither when it comes nor when it goes.
    private(set) var isAlone = false
    /// How often the page behind was made soft. For tests.
    private(set) var softened = 0

    private let body = Bare(), block = Bare(), soft = Bare(), shade = Bare()
    private let half = Bare(), full = Bare(), cover = Bare(), dark = Bare(), pool = CAGradientLayer(), poolEnds = CAGradientLayer()
    private var words: [String: PieceLayer] = [:], used: Set<String> = [], boxes: [Bare] = [], plates: [String: PlateLayer] = [:], marks: [Bare] = []
    /// Everything but the foot. What is more than there is room for is scrolled in here.
    private let text = Bare(), textEnds = CAGradientLayer(), edge = Dusk()
    private let code = Bare(), codeEnds = CAGradientLayer(), tiles = Tiles(), thumb = Bare()
    private var set: PlateSet?, place: Place?, fade = Fade(1), needsSoft = false
    private var bar = 0
    /// The page when the question rests.
    private(set) var rest = CGRect.zero
    private(set) var look = Design.strip
    private var last: (Query, String?, Bool, CGFloat)?
    private typealias P = Design.Plates

    init() {
        for l in [pool, poolEnds, codeEnds, textEnds] { l.delegate = Still.one }
        for l in [cover, picture, dark, pool] as [CALayer] { veil.addSublayer(l) }
        for l in [half, full] { picture.addSublayer(l) }
        root.addSublayer(body)
        for l in [soft, block] { body.addSublayer(l) }
        block.addSublayer(text); text.addSublayer(code); code.addSublayer(tiles); block.addSublayer(thumb)
        (code.masksToBounds, body.masksToBounds, root.isHidden, veil.isHidden) = (true, true, true, true)
        (pool.startPoint, pool.endPoint, pool.mask) = (.zero, CGPoint(x: 1, y: 0), poolEnds)
        (cover.backgroundColor, dark.backgroundColor) = (.black, .black)
        (thumb.backgroundColor, thumb.cornerRadius) = (CGColor(srgbRed: 1, green: 1, blue: 1, alpha: Design.Arrive.thumb.ink), Design.Arrive.thumb.width / 2)
        dress()
    }

    private func dress() {
        let b = Design.Black.self
        look = Design.strip
        (look.ink, look.second, look.third, look.accent) = (b.one, isPlain ? b.plain.two : b.two, isPlain ? b.plain.three : b.three, isPlain ? b.one : P.name(of: 0.84))
        words.values.forEach { $0.removeFromSuperlayer() }
        words = [:]
    }
    private func again() { if let l = last, let place { show(l.0, bar: l.1, isShown: l.2, holdFrom: nil, in: place, over: l.3, at: 0, jump: true) } }

    var isShown: Bool { !moving.isEmpty }
    private var middle: Double { place.map { Double($0.camera.lowerBound + $0.camera.upperBound) / 2 } ?? 0 }

    // MARK: what is asked

    /// nil: it goes. `over`: how much room the page behind can have. `alone`: that one is only there for this, and goes with it.
    func show(_ new: Query?, bar key: String?, isShown: Bool, holdFrom: Double?, in place: Place, over room: CGFloat, alone: Bool = false, at now: Double, jump: Bool) {
        self.place = place
        guard let new else {
            guard !moving.isEmpty else { if !alone { isAlone = false }; return }
            // It goes as it stands there now, and that is not what came.
            soft.contents = nil
            if isStill { fade.go(0, now, Design.Black.fade, jump: jump) } else { moving.leave(jump: jump) }
            if jump { moving = Asking() }
            (question, last, isAlone) = (nil, nil, alone)
            return
        }
        if new.isDone {
            // What stood there is still there, with what was chosen.
            if moving.isEmpty { return }
            moving.done(isHere: new.isHere, jump: jump || isStill)
            question?.isDone = true
            return
        }
        let isNew = moving.id != new.id
        if moving.isEmpty { isAlone = alone; fade = Fade(isStill && !jump ? 0 : 1); (half.contents, full.contents) = (nil, nil) }
        fade.go(1, now, Design.Black.fade, jump: !isStill || jump)
        (question, last) = (new, (new, key, isShown, room))
        let rows = new.rows.indices.contains(new.at) ? new.rows[new.at] : []
        bar = rows.firstIndex { $0.stop.key == key } ?? rows.firstIndex(where: \.stop.isLead) ?? 0
        var set = PlateSet(new), hidden = set.command.map { Double($0.height) - set.view } ?? 0, window: Double?
        // Nothing gives way on a small screen: it is scrolled, and read before it can be answered.
        let most = Double(room) - 2 * P.keeps - P.foot
        if set.height(at: new.at) > most { set = PlateSet(new, isLong: true); (hidden, window) = (set.height(at: new.at) - most, most) }
        self.set = set
        moving.show(new, set.sizes, top: set.top, hidden: hidden, window: window, bar: bar, isShown: isShown, holdFrom: holdFrom, at: now, jump: jump || isStill)
        if isNew { needsSoft = !isStill && !jump }
        write(new, set)
    }

    /// Every word has a layer of its own that is drawn once.
    private func put(_ key: String, _ r: Run, in parent: CALayer, _ kind: Piece.Kind = .text, height: Double? = nil) {
        let l = words[key] ?? { let l = PieceLayer(); words[key] = l; return l }()
        l.contentsScale = scale
        if l.superlayer !== parent { parent.addSublayer(l) }
        used.insert(key)
        var run = r
        (run.x, run.y) = (0, 0)
        l.show(Piece(key: key, frame: CGRect(x: r.x, y: r.y, width: kind == .text ? min(r.width, r.set.width.rounded(.up) + 1) : r.width, height: height ?? Double(r.height)), kind: kind, runs: [run]), look)
        l.position = CGPoint(x: r.x, y: r.y)
    }

    private func write(_ q: Query, _ s: PlateSet) {
        used = []
        for (n, r) in s.first.enumerated() { put("f\(n)", r, in: text) }
        func right(_ t: String, _ ink: Ink, y: Double = 0, most: Double = P.width) -> Run { let w = min(most, Double(Type.width(t, .page)).rounded(.up) + 1); return Run(text: t, face: .page, ink: ink, x: P.width - w + 1, y: y, width: w) }
        let hint = q.foot(q.rows.indices.contains(q.at) && q.rows[q.at].indices.contains(bar) ? q.rows[q.at][bar].stop : nil)
        if !hint.isEmpty { put("hint", Run(text: hint, face: .page, ink: q.isArmed ? .ink : q.send != nil ? .second : .third, width: Double(Type.width(hint, .page)).rounded(.up) + 1), in: block) }
        while boxes.count < s.parts.count { let b = Bare(); boxes.append(b); text.addSublayer(b); let m = Bare(); m.backgroundColor = .white; marks.append(m); text.addSublayer(m) }
        code.isHidden = s.command == nil
        if let c = s.command { tiles.set(c, width: P.width, scale: scale) }
        var keys: Set<String> = []
        for (i, p) in s.parts.enumerated() {
            let h = q.heads[i]
            if let r = p.bold { put("b\(i)", r, in: text) }
            if let r = p.plain { put("p\(i)", r, in: text) }
            if let r = p.number { put("n\(i)", r, in: text) }
            if h.isSeveral { put("any\(i)", right(PlateSet.any, .third), in: text) }
            if q.heads.count > 1, let said = h.said { put("said\(i)", right(said, .ink, most: P.said), in: text) }
            for (j, a) in p.answers.enumerated() {
                let row = q.rows[i][j], isOn = i == q.at && j == bar || row.isTicked, key = "\(i).\(j)", l = plates[key] ?? PlateLayer()
                keys.insert(key)
                if l.superlayer == nil { boxes[i].addSublayer(l); plates[key] = l }
                var label = a.label
                if label.ink == .accent || isOn && label.ink == .third { label.ink = isOn ? (label.ink == .accent ? .ink : .second) : .accent }
                let isField = a.field != nil && row.stop.field?.isOptional != true
                put("a\(key)", label, in: l.words, isField ? .field(isUsed: row.isUsed, hasBar: true) : .text, height: isField ? a.field!.height : nil)
                for (n, r) in a.more.enumerated() {
                    var r = r
                    if isOn, r.ink == .third { r.ink = .second }
                    let isReason = a.field != nil && !isField && n == a.more.count - 1
                    put("m\(key).\(n)", r, in: l.words, isReason ? .field(isUsed: row.isUsed, hasBar: true) : .text, height: isReason ? a.field!.height : nil)
                }
            }
        }
        for (k, l) in plates where !keys.contains(k) { l.removeFromSuperlayer(); plates[k] = nil }
        if q.later != nil { put("later", Run(text: "Later", face: .page, ink: .second, width: 80), in: block) }
        if q.link != nil { put("link", Run(text: "Open Claude", face: .page, ink: .second, width: 120), in: block) }
        for (k, l) in words where !used.contains(k) { l.removeFromSuperlayer(); words[k] = nil }
    }

    // MARK: the page behind

    /// Takes the picture of the page before anything of it moves; `again`: once more, as it has changed behind the question. `f`: where it is, `from`: where what the layers stand in begins.
    func soften(_ page: [CALayer], in f: CGRect, from o: CGPoint = .zero, again: Bool = false) {
        guard !isPlain, half.contents == nil || again, f.width > 1, f.height > 1 else { return }
        softened += 1
        let all = Soft.pictures(of: page, in: f.offsetBy(dx: -o.x, dy: -o.y), by: [P.blur * 0.4, P.blur])
        for (l, i) in zip([half, full], all) { (l.contents, l.frame) = (i, f) }
    }
    /// How much weaker the page behind is than its words are (`Sight.behind`).
    var pale = 1.0
    /// How far the page's own words are gone.
    var covers: Double { isPlain ? away : Black.part(away * 2.5) }
    private var there: Double { moving.isEmpty ? 0 : isStill ? fade.at(at) : Black.part(moving.here) }
    private var away: Double { isAlone ? 1 : isStill ? there : Black.ease(there) }
    private var at = 0.0

    // MARK: time

    func step(_ d: Double, _ now: Double) -> Bool {
        at = now
        guard !moving.isEmpty else { return false }
        if isStill, question == nil, fade.rests(now) { moving = Asking() }
        return moving.step(d, now, isStill: isStill) || !fade.rests(now)
    }

    /// `page`: the open page behind, right now; `rest`: where it is going; `low`: down to where the black reaches, which grows under a held Enter.
    func draw(_ now: Double, page: CGRect, rest new: CGRect, low: Double = 0) {
        // What covers the page covers all of it.
        let all = CGRect(x: page.minX, y: page.minY, width: page.width, height: max(page.height, low - page.minY))
        // A page that is only there for the question goes back as it came, also when the words are gone.
        let goes = moving.isEmpty && isAlone && page.height > 0.5
        (root.isHidden, veil.isHidden) = (moving.isEmpty, moving.isEmpty && !goes)
        if goes { behind(1, all, block.frame); return }
        guard !moving.isEmpty, let set, place != nil else {
            words.values.forEach { $0.removeFromSuperlayer() }
            (words, half.contents, full.contents, soft.contents, isAlone) = ([:], nil, nil, nil, false)
            return
        }
        if question != nil || rest == .zero { rest = new }
        let high = moving.height, clear = isStill ? there : moving.clear * (question == nil ? Black.part(there * 1.2) : 1)
        // It rests on whole pixels, and is in the middle of the page on its way, too.
        let x = middle - P.width / 2, y = (Double(rest.midY) - (moving.target + P.foot) / 2).rounded() + (moving.target - high) / 2
        body.frame = page
        body.bounds.origin = body.frame.origin
        block.frame = CGRect(x: x, y: y, width: P.width, height: high + P.foot)
        behind(away, all, block.frame)
        lay(set)
        if needsSoft {
            needsSoft = false
            let f = block.frame.insetBy(dx: -40, dy: -24)
            for l in block.all { l.displayIfNeeded() }
            soft.contents = Soft.pictures(of: [block], in: f, by: [P.soft * 0.6]).first
            soft.bounds.size = f.size
        }
        // It comes into focus.
        let isSharp = clear >= 1 || soft.contents == nil
        edge.lie(on: body, edge: Double(page.maxY), clear: Double(page.maxY) - Double(block.frame.maxY), keeps: P.keeps)
        block.opacity = Float(isSharp ? clear : clear * clear)
        soft.isHidden = isSharp
        soft.opacity = Float(clear * (1 - clear))
        soft.position = CGPoint(x: block.frame.midX, y: y - 24 + soft.bounds.height / 2)
    }

    /// What stands at the foot at the right, in the block.
    private var foot: [(String, Stop?, CGRect)] {
        func size(_ t: String) -> Double { Double(Type.width(t, .page)).rounded(.up) }
        let y = moving.height + P.foot - P.line, link = words["link"] == nil ? 0 : size("Open Claude"), later = size("Later")
        return [("link", question?.link, CGRect(x: P.width - link, y: y, width: link, height: P.line)), ("later", question?.later, CGRect(x: P.width - later - (link > 0 ? link + P.keeps : 0), y: y, width: later, height: P.line))]
    }

    /// Nothing of the glass is seen any more: black lies between it and the picture of the page. For tests.
    var hidesGlass: Bool { !veil.isHidden && cover.opacity == 1 }

    private func behind(_ q: Double, _ page: CGRect, _ block: CGRect) {
        let s = Black.mix(1, P.strength * pale, q), a = Black.part(q * 2.5), b = Black.ease((q - 0.3) / 0.7)
        func ink(_ a: Double) -> CGColor { CGColor(srgbRed: 0, green: 0, blue: 0, alpha: a) }
        (half.opacity, full.opacity) = (Float(a * (1 - b) * s), Float(b * s))
        (cover.frame, dark.frame) = (page, page)
        cover.opacity = Float(q)
        dark.opacity = Float(P.dark * q)
        pool.isHidden = isPlain
        let p = P.pool, f = block.insetBy(dx: -p.x, dy: -p.y), w = Double(f.width), h = Double(f.height)
        (pool.frame, poolEnds.frame) = (f, CGRect(origin: .zero, size: f.size))
        pool.colors = [ink(0), ink(p.ink), ink(p.ink), ink(0)]
        pool.locations = [0, NSNumber(value: p.softX / w), NSNumber(value: 1 - p.softX / w), 1]
        poolEnds.colors = [ink(0), ink(1), ink(1), ink(0)]
        poolEnds.locations = [0, NSNumber(value: p.softY / h), NSNumber(value: 1 - p.softY / h), 1]
        pool.opacity = Float(q)
    }

    /// Everything in the block where it is now.
    private func lay(_ set: PlateSet) {
        let all = moving.parts, gone = 1 - P.dim * Black.out(moving.held), isForm = all.count > 1
        words["hint"]?.position = CGPoint(x: 0, y: moving.height + P.foot - P.line); words["hint"]?.opacity = Float(moving.left)
        for (k, _, f) in foot { words[k]?.position = f.origin; words[k]?.opacity = Float(moving.left * gone) }
        let far = 24.0, window = moving.window, shift = moving.shift
        text.frame = CGRect(x: -far, y: 0, width: P.width + 2 * far, height: moving.height)
        (text.bounds.origin, text.masksToBounds) = (CGPoint(x: -far, y: shift), window != nil)
        ends(text, textEnds, window == nil ? nil : shift, window ?? 0)
        if window == nil, set.command == nil { thumb.isHidden = true }
        if let window { slide(shift, window, y: 0) }
        for (i, b) in boxes.enumerated() {
            guard i < all.count, i < set.parts.count else { (b.isHidden, marks[i].isHidden) = (true, true); continue }
            let p = all[i], e = p.open, y = p.y + P.inside
            words["b\(i)"]?.position.y = y; words["b\(i)"]?.opacity = Float(isForm ? e : 1)
            words["p\(i)"]?.position.y = y; words["p\(i)"]?.opacity = Float((1 - e) * gone)
            words["n\(i)"]?.position.y = y; words["n\(i)"]?.opacity = Float(Black.mix(gone, 1, e))
            words["any\(i)"]?.position.y = y; words["any\(i)"]?.opacity = Float(e * moving.left)
            words["said\(i)"]?.position.y = y; words["said\(i)"]?.opacity = Float((1 - Black.ease(e * 1.6)) * gone)
            let m = P.mark
            (marks[i].isHidden, marks[i].cornerRadius, marks[i].opacity) = (false, m.width / 2, Float(e))
            marks[i].frame = CGRect(x: m.x, y: p.y + m.inset, width: m.width, height: p.head - 2 * m.inset)
            if set.command != nil {
                let view = set.view, at = window == nil ? moving.scroll.x : 0
                code.frame = CGRect(x: -2, y: y, width: P.width + 4, height: view)
                code.bounds.origin = CGPoint(x: -2, y: at)
                if let window { tiles.show(from: max(0, shift - y), to: min(view, shift + window - y)) } else { tiles.show(from: at, to: at + view); slide(at, view, y: y) }
                ends(code, codeEnds, window == nil && moving.reach > 0 ? at : nil, view)
            }
            b.isHidden = e < 0.02
            guard !b.isHidden else { continue }
            let more = e < 1 ? 2.0 : 12
            b.frame = CGRect(x: -far, y: p.y + p.head - more, width: P.width + 2 * far, height: p.box + 2 * more)
            b.bounds.origin = CGPoint(x: -far, y: p.y + p.head - more)
            (b.masksToBounds, b.opacity) = (e < 1, Float(Black.ease(e * 1.2)))
            for (j, a) in p.plates.enumerated() {
                guard let l = plates["\(i).\(j)"], j < set.parts[i].answers.count else { continue }
                l.draw(a, full: set.parts[i].answers[j].height, ticks: question?.heads.indices.contains(i) == true && question!.heads[i].isSeveral, isPlain: isPlain)
                if set.parts[i].answers[j].field != nil, hidesField, question?.rows[i][j].isUsed == true { hide(i, j) }
            }
        }
    }
    /// The words fade towards an edge that they run under. `at`: how far they are moved up; nil: all of it is there.
    private func ends(_ l: Bare, _ mask: CAGradientLayer, _ at: Double?, _ view: Double) {
        guard let at, moving.reach > 0 else { l.mask = nil; return }
        mask.frame = l.bounds
        mask.colors = [at > 0.5 ? 0.0 : 1, 1, 1, at < moving.reach - 0.5 ? 0.0 : 1].map { CGColor(gray: 0, alpha: $0) }
        mask.locations = [0, NSNumber(value: P.line / view), NSNumber(value: 1 - P.line / view), 1]
        l.mask = mask
    }
    /// Where in it that is, at the right.
    private func slide(_ at: Double, _ view: Double, y: Double) {
        let reach = moving.reach
        thumb.isHidden = reach <= 0
        guard reach > 0 else { return }
        let long = max(Design.Arrive.thumb.least, view * view / (view + reach))
        thumb.frame = CGRect(x: P.width + 4, y: y + (view - long) * Black.part(at / reach), width: Design.Arrive.thumb.width, height: long)
    }
    /// The real text field lies there.
    private func hide(_ i: Int, _ j: Int) {
        for (k, l) in words where k == "a\(i).\(j)" || k.hasPrefix("m\(i).\(j).") { if case .field(true, _) = l.piece.kind { l.opacity = 0 } }
    }

    // MARK: for the pointer, the keys and the tests

    /// Of the page behind, so that it has room for the question.
    var needs: Double { moving.target + P.foot + 2 * P.keeps }
    private func onBlock(_ f: CGRect) -> CGRect { f.offsetBy(dx: block.frame.minX, dy: block.frame.minY) }
    private func plate(_ i: Int, _ j: Int) -> CGRect? {
        guard moving.parts.indices.contains(i), moving.parts[i].plates.indices.contains(j) else { return nil }
        let p = moving.parts[i].plates[j]
        return onBlock(CGRect(x: 0, y: p.y - moving.shift, width: P.width, height: p.height))
    }
    private func head(_ i: Int) -> CGRect { let p = moving.parts[i]; return onBlock(CGRect(x: 0, y: p.y - moving.shift, width: P.width, height: p.head)) }
    private var hint: CGRect { onBlock(CGRect(x: 0, y: moving.height + P.foot - P.line, width: words["hint"].map { Double($0.piece.frame.width) } ?? 0, height: P.line)) }

    /// The stop under a point of the window.
    func stop(at p: CGPoint) -> String? {
        guard let q = question, !q.isDone, let set, moving.here > 0.5 else { return nil }
        if let s = foot.first(where: { $0.1 != nil && onBlock($0.2).insetBy(dx: -6, dy: -5).contains(p) })?.1 { return s.key }
        if let s = q.send, hint.insetBy(dx: -6, dy: -5).contains(p) { return s.key }
        guard onBlock(CGRect(x: 0, y: 0, width: P.width, height: moving.height)).contains(p) else { return nil }
        for i in set.parts.indices {
            if i == q.at { for j in q.rows[i].indices { if plate(i, j)?.contains(p) == true { return q.rows[i][j].stop.key } } } else if let s = q.heads[i].stop, head(i).contains(p) { return s.key }
        }
        return nil
    }

    /// Where the words of the field in use stand.
    var fieldFrame: CGRect? {
        guard let q = question, let set, q.rows.indices.contains(q.at), let j = q.rows[q.at].firstIndex(where: \.isUsed), let f = set.parts[q.at].answers[j].field, let p = plate(q.at, j) else { return nil }
        return CGRect(x: p.minX + P.side + f.minX, y: p.minY + f.minY, width: f.width, height: f.height)
    }

    func voices(_ spots: [Spot]) -> [Voice] {
        guard let q = question, let set, !q.isDone else { return [] }
        // What is out of sight stands at the edge it went under.
        func seen(_ f: CGRect) -> CGRect {
            let from = min(max(f.minY, block.frame.minY), block.frame.minY + moving.height)
            return CGRect(x: f.minX, y: from, width: f.width, height: max(0, min(f.maxY, block.frame.minY + moving.height) - from))
        }
        func press(_ s: Stop?) -> Voice.Press? { s.flatMap { s in spots.first { $0.stop.key == s.key }.map { .row($0.stop) } } }
        var out = [Voice(key: q.id, words: ([q.name, q.meta, q.place] + q.lines.map(\.text)).filter { !$0.isEmpty }.joined(separator: ", "), frame: seen(onBlock(CGRect(x: 0, y: -moving.shift, width: P.width, height: set.top))))]
        for i in set.parts.indices {
            let h = q.heads[i]
            out.append(Voice(key: "\(q.id):h\(i)", words: [h.text, h.isSeveral ? "Choose any" : "", h.said ?? ""].filter { !$0.isEmpty }.joined(separator: ", "), frame: seen(head(i)), press: press(h.stop)))
            guard i == q.at else { continue }
            for (j, r) in q.rows[i].enumerated() where !r.isUsed {
                guard let f = plate(i, j) else { continue }
                out.append(Voice(key: r.stop.key, words: [r.isTicked ? "Ticked" : "", r.label, r.draft ?? "", r.code ?? "", r.text ?? "", r.note ?? ""].filter { !$0.isEmpty }.joined(separator: ", "), frame: seen(f), press: press(r.stop)))
            }
        }
        if let s = q.send { out.append(Voice(key: s.key, words: "Send these", frame: hint, press: press(s))) }
        for (k, s, f) in foot { if let s { out.append(Voice(key: s.key, words: k == "link" ? "Open Claude" : "Later", frame: onBlock(f), press: press(s))) } }
        return out
    }

    func scroll(by d: Double) { moving.scroll(to: moving.scroll.x + d, jump: true) }
    func scroll(isUp: Bool) { moving.scroll(to: moving.scroll.to + (isUp ? -1 : 1) * max(P.line, (moving.window ?? set?.view ?? 0) - 2 * P.line), jump: isStill) }
    func scrollToBar() { moving.scrollToBar(jump: isStill) }
    /// How many pictures of a command there are.
    var pictures: Int { tiles.count }
    /// Every run of it as it stands, for pictures and tests.
    var runs: [String: Run] { words.compactMapValues { $0.piece.runs.first } }
}

/// One answer: a soft surface with its words.
final class PlateLayer: Bare {
    @MainActor let words = Bare()
    @MainActor private let shape = CAShapeLayer()
    private typealias P = Design.Plates

    @MainActor func draw(_ a: Asking.Plate, full: Double, ticks: Bool, isPlain: Bool) {
        if shape.superlayer == nil { shape.delegate = Still.one; addSublayer(shape); addSublayer(words); shape.lineWidth = 1 }
        let gx = -P.squeeze.x * a.press, gy = -P.squeeze.y * a.press, h = a.height, plain = isPlain ? 1.8 : 1
        isHidden = h < 3
        zPosition = a.isOn ? 1 : 0
        let f = CGRect(x: -gx, y: a.y - gy, width: P.width + 2 * gx, height: h + 2 * gy), path = Black.plate(f, P.corner, squeeze: a.press)
        let ink = (Black.mix(P.fill, P.lit, a.lit) + (ticks ? P.near * a.near * (1 - a.lit) : 0) + P.pressed * min(1, max(0, a.press))) * plain * a.strength * Black.part(h / 14)
        func white(_ a: Double) -> CGColor { CGColor(srgbRed: 1, green: 1, blue: 1, alpha: a) }
        (shape.path, shape.fillColor) = (path, white(ink))
        shape.strokeColor = ticks || isPlain ? white(P.stroke * Black.part(a.near) * a.strength) : nil
        words.frame = CGRect(x: P.side, y: a.y, width: P.width - P.side, height: h)
        words.bounds.origin = CGPoint(x: 0, y: h < full ? P.top * (1 - h / full) : 0)
        (words.masksToBounds, words.opacity) = (h < full - 0.1, Float(a.strength))
    }
}

/// A long text as pictures of which only those in sight exist.
final class Tiles: Bare {
    @MainActor private var tiles: [Int: Drawing] = [:], text = Passage.Text(), width = 0.0, scale = 2.0
    private static let high = Design.Arrive.tile

    @MainActor func set(_ t: Passage.Text, width: Double, scale: Double) {
        // The same words in the same place are the same picture.
        if t.lines.count == text.lines.count, t.height == text.height, zip(t.lines, text.lines).allSatisfy({ $0.ct === $1.ct }), scale == self.scale { return }
        (text, self.width, self.scale) = (t, width, scale)
        tiles.values.forEach { $0.removeFromSuperlayer() }
        tiles = [:]
    }
    @MainActor func show(from: Double, to: Double) {
        let a = Int(max(0, from) / Self.high), b = Int(max(0, min(to, Double(text.height))) / Self.high)
        for (n, t) in tiles where n < a || n > b || from > to { t.removeFromSuperlayer(); tiles[n] = nil }
        guard from <= to, a <= b, text.height > 0 else { return }
        for n in a ... b where tiles[n] == nil {
            let t = Drawing(), top = Double(n) * Self.high, all = text
            t.contentsScale = scale
            t.set(CGRect(x: -4, y: top, width: width + 8, height: Self.high)) { c in Passage.draw(all, top - 4 ... top + Self.high + 4, in: c) }
            addSublayer(t)
            tiles[n] = t
        }
    }
    @MainActor var count: Int { tiles.count }
}

/// Layers out of focus. A picture made once: one point is one pixel, as nobody sees more of it.
@MainActor enum Soft {
    static func pictures(of layers: [CALayer], in f: CGRect, by blurs: [Double]) -> [CGImage] {
        let w = Int(f.width.rounded(.up)), h = Int(f.height.rounded(.up)), row = w * 4
        guard w > 0, h > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return [] }
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        var bytes = [UInt8](repeating: 0, count: row * h)
        bytes.withUnsafeMutableBytes { b in
            guard let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: row, space: space, bitmapInfo: info) else { return }
            c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: 1, y: -1)
            c.translateBy(x: -f.minX, y: -f.minY)
            for l in layers {
                c.saveGState()
                let o = CGPoint(x: l.position.x - l.anchorPoint.x * l.bounds.width - l.bounds.minX, y: l.position.y - l.anchorPoint.y * l.bounds.height - l.bounds.minY)
                c.translateBy(x: o.x, y: o.y)
                l.render(in: c)
                c.restoreGState()
            }
        }
        return blurs.compactMap { s in
            let out = blur(bytes, w, h, s)
            return CGDataProvider(data: Data(out) as CFData).flatMap { CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row, space: space, bitmapInfo: CGBitmapInfo(rawValue: info), provider: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent) }
        }
    }

    /// Three boxes after each other are as good as the bell curve.
    static func blur(_ from: [UInt8], _ w: Int, _ h: Int, _ sigma: Double) -> [UInt8] {
        let k = UInt32(max(1, (sigma * 1.88 + 0.5).rounded())) | 1
        var a = from, b = [UInt8](repeating: 0, count: from.count)
        guard k > 1 else { return a }
        for _ in 0 ..< 3 {
            a.withUnsafeMutableBytes { x in b.withUnsafeMutableBytes { y in
                var s = vImage_Buffer(data: x.baseAddress, height: UInt(h), width: UInt(w), rowBytes: w * 4), d = vImage_Buffer(data: y.baseAddress, height: UInt(h), width: UInt(w), rowBytes: w * 4)
                var none: [UInt8] = [0, 0, 0, 0]
                vImageBoxConvolve_ARGB8888(&s, &d, nil, 0, 0, k, k, &none, vImage_Flags(kvImageBackgroundColorFill))
            } }
            swap(&a, &b)
        }
        return a
    }
}
