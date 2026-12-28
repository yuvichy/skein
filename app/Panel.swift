import AppKit

// The panel: pitch black that flows out of the notch, and a dark window set into it. Black, window and everything on them are layers of one
// tree; the lines move by themselves (Glow.swift), so between two looks at the records nothing is computed here.

/// What the panel shows.
struct PanelPage: Equatable {
    var input: PageInput
    var rows: Rows
    /// The key of the row that has the bar.
    var bar: String?
    var isWide: Bool { input.isWide }
    /// What stands beside the camera and stays there.
    var strip: Lines.Strip?
}

/// What the dark window is made of: dark by itself, the system's blur with our tint on it, or Liquid Glass, which has its own rim and its black inside.
enum Pane: String { case solid, blur, glass }

@MainActor final class Panel {
    let root = Bare()
    var reducedMotion = false
    /// Where the dark window is, for what the system lays behind it.
    var onGlass: ((CGRect, Double) -> Void)?
    /// How much is seen through it.
    var sight = Sight.start { didSet {
        // The app says it with every news.
        guard sight != oldValue else { return }
        for (id, its) in stands where its.isQuiet { for (key, l) in texts where Self.isIts(key, id) { l.opacity = Float(dim(key)) } }
    } }
    /// How bright these words of a quiet chat are.
    private func dim(_ key: String) -> Double { let q = sight.quiet; return key.hasSuffix("/name") ? q.name : key.hasSuffix("/time") ? q.time : q.words }
    var pane = Pane.solid { didSet {
        glass.backgroundColor = [.solid: Design.Panel.solid.cgColor, .blur: Design.Panel.tint.cgColor][pane]
        windowRim.opacity = pane == .glass ? 0 : 1
        if let d = drawn { draw(d.0, d.1, d.2, form: d.3) }
    } }
    private(set) var drawn: (left: Double, right: Double, bottom: Double, form: Double, outline: CGPath)?
    /// The dark window as it is drawn right now, in points of the panel. nil: there is none.
    private(set) var window: (frame: CGRect, corner: Double)?

    private let shadow = Bare(), hole = CAShapeLayer(), glass = Bare(), black = CAShapeLayer(), rim = CAShapeLayer(), windowRim = CAShapeLayer()
    /// Under a held Enter: how far the lower edge gives way in its middle, and how far its lowest part is clear, for the glass that lies under it then.
    var gives = 0.0, thaws = 0.0
    private let thaw = (Thaw(), Thaw(), Thaw()), overBox = Bare(), slab = Slab()
    /// Where that glass lies right now.
    private(set) var glaze: Glaze?
    /// "Open Claude" answers the key at once: lit while Enter is held, and "Release" when it is long enough.
    /// Held on a row it names that row's chat, cut at a word if the name is long.
    private var leads = (isHeld: false, isArmed: false, to: String?.none)
    func lead(isHeld: Bool, isArmed: Bool, to: String? = nil) {
        let to = isHeld ? to.map { Phrase.fit($0, Self.name) } : nil
        guard (isHeld, isArmed, to) != leads else { return }
        leads = (isHeld, isArmed, to)
        if let l = texts[Self.open] { l.show(led(l.word), at: 0, changes: false) }
    }
    private static let open = "open", name = 190.0
    /// What stands there, and whether it is lit. For tests.
    var says: String? { texts[Self.open]?.word.text }
    var isLit: Bool { texts[Self.open]?.word.tone == .one }
    private func led(_ w: Word) -> Word {
        guard w.key == Self.open else { return w }
        var w = w
        let to = leads.to.flatMap { $0.isEmpty ? nil : $0 }
        (w.text, w.tone) = (to.map { (leads.isArmed ? "Release to open " : "Open ") + $0 } ?? (leads.isArmed ? "Release" : "Open Claude"), leads.isHeld ? .one : .two)
        return w
    }
    /// Cut to the black, and to the window.
    private let body = Bare(), view = Bare()
    /// What lies over the page and under its rim, cut to the black: the dark behind a question.
    let over = Bare()
    private let overCut = CAShapeLayer()
    /// The picture of the page behind a question, where in it the panel begins, and between which heights of the black it comes: from where the words of the closed
    /// line are gone to where the question rests.
    var behind: (layer: CALayer, at: Double, from: Double, low: Double)?
    /// How far the page is gone behind a question.
    var covers = 0.0
    private let times = Bare(), lines = Bare(), beads = Bare(), results = Bare(), lights = Bare(), dots = Bare(), words = Bare()
    /// From when on the longer times have room, where a bar stood.
    private var clears = 0.0
    private var needs: [String: Bare] = [:], gauges: [String: GaugeLayer] = [:], wides: [String: Double] = [:], edge: Double?, strands: [String: LineLayer] = [:], strung: [String: BeadLayer] = [:], rings: [String: CAShapeLayer] = [:], marks: [String: ResultMark] = [:], texts: [String: WordLayer] = [:], under: (key: String, layer: Bare)?, leaving: [(CALayer, Double)] = []
    private(set) var page: PanelPage?
    /// Where the row of each chat was, and whether it was quiet.
    private var turn = Moves()
    private var stands: [String: (y: Double, isQuiet: Bool)] = [:]
    private var beat: Beat?, changes = Changes(), rhythms: [String: [PageInput.Span]] = [:], acts: [String: (new: [PageInput.Act], told: [PageInput.Act])] = [:]
    /// Of what moves; with less motion it stays as it was when something last happened.
    private var stood: (PageInput, Double)?
    private var scale = 2.0
    private var glimmers = Glimmers()
    /// When it wants to be shown again, in the time of the layers.
    private(set) var next: Double?
    /// What the lines were drawn from, and what was drawn.
    private var drew: (input: PageInput, picture: Picture)?
    /// How often the lines were drawn. For tests.
    private(set) var draws = 0

    typealias P = Design.Panel

    init() {
        for l in [hole, black, rim, windowRim, overCut] { l.delegate = Still.one }
        for l in [shadow, glass, black, body, view, rim, windowRim] as [CALayer] { root.addSublayer(l) }
        root.addSublayer(slab)
        // The light runs below the results, so that their green stays.
        for l in [times, lines, beads, lights, results, dots] { view.addSublayer(l) }
        root.addSublayer(words)
        for l in [overBox, rim] as [CALayer] { root.addSublayer(l) }
        overBox.addSublayer(over)
        (overBox.mask, over.isHidden) = (overCut, true)
        (black.fillColor, black.fillRule, hole.fillRule) = (.black, .evenOdd, .evenOdd)
        (rim.fillColor, rim.strokeColor, rim.lineWidth) = (nil, CGColor(srgbRed: 1, green: 1, blue: 1, alpha: P.rim), Design.hairline)
        (windowRim.fillColor, windowRim.strokeColor, windowRim.lineWidth) = (nil, CGColor(srgbRed: 1, green: 1, blue: 1, alpha: P.windowRim), 1)
        (shadow.shadowColor, shadow.shadowRadius, shadow.shadowOffset, shadow.shadowOpacity) = (.black, P.shadowBlur, CGSize(width: 0, height: P.shadowDown), Float(P.shadow))
        shadow.mask = hole
        glass.backgroundColor = P.solid.cgColor
        (body.masksToBounds, view.masksToBounds, words.masksToBounds) = (true, true, true)
        for m in [dusks.0, dusks.1, dusks.2] { m.contentsScale = 2; m.contentsCenter = CGRect(x: 0.5 - 0.001, y: 0.5 - 0.001, width: 0.002, height: 0.002) }
        dusks.2.contentsScale = 2 * P.dusk / P.duskBehind
        root.isHidden = true
    }

    // MARK: the black

    /// The panel on its way: its sides and lower edge in points of itself (at rest 0, 868, 324), and how much of its form it already has: 0 is the closed strip.
    func draw(_ l: Double, _ r: Double, _ bottom: Double, form: Double) {
        // Under a held Enter the black grows downwards with the bend: room for the glass.
        let grown = Design.Hold.grow * min(1, gives / Design.Hold.dent), bottom = bottom + grown, foot = Design.Arrive.low + grown
        let isWide = page?.isWide ?? false, corner = min(Pace.mix(Design.Strip.corner, P.corner, form), bottom / 2), ear = Pace.mix(Design.Strip.ear, P.ear, form)
        let bump = gives > 0.02 ? Black.Bump(at: (l + r) / 2, half: (r - l) * Design.Hold.dentWide, by: gives) : nil
        let outline = Self.outline(l, r, bottom, corner, ear, bump: bump, isClosed: true)
        drawn = (l, r, bottom, form, outline)
        // The window keeps its place and its black edge while the panel grows over it.
        // On whole pixels, as the system lays the glass: else the two edges are apart by a part of a pixel while they move.
        func whole(_ v: Double) -> Double { (v * scale).rounded() / scale }
        let left = whole(max(l + P.edge, isWide ? P.windowWide : P.window)), frame = CGRect(x: left, y: P.windowTop, width: max(0, whole(min(r, P.width) - P.edge) - left), height: max(0, whole(bottom - P.edge) - P.windowTop))
        // Its corners follow the black's own, so that the black edge is equally wide all round; smaller only while there is no room for them.
        let hasWindow = frame.width > 4 && frame.height > 4, round = min(P.windowCorner, frame.height / 2 / 1.528665, frame.width / 2 / 1.528665)
        let cut = CGMutablePath()
        cut.addPath(outline)
        // The same outline as the glass has, edge on edge: its thin bright rim is the window's rim.
        let window = Self.window(frame, round)
        if hasWindow { cut.addPath(window) }
        black.path = cut
        rim.path = Self.outline(l, r, bottom, corner, ear, bump: bump, isClosed: false)
        rim.opacity = Float(form)
        shadow.shadowPath = outline
        shadow.opacity = Float(form)
        let around = CGMutablePath()
        around.addRect(CGRect(x: l - 120, y: -120, width: r - l + 240, height: bottom + 260))
        around.addPath(outline)
        hole.path = around
        // The black covers its corners.
        (glass.isHidden, glass.frame, windowRim.isHidden, windowRim.path) = (!hasWindow, frame, !hasWindow, window)
        for (x, f) in [(body, CGRect(x: l, y: 0, width: max(0, r - l), height: bottom)), (words, CGRect(x: l, y: 0, width: max(0, r - l), height: max(0, bottom - 1))), (view, hasWindow ? frame : .zero)] { x.bounds = f; x.position = CGPoint(x: f.midX, y: f.midY) }
        // While it moves, what stands at an edge comes out of the dark softly. How far an edge is from where it rests is how much of the slope lies inside, so that nothing jumps at the end.
        let rest = [l, P.width - r, P.height - bottom].map { P.dusk - min(P.dusk, max(0, $0)) }
        for (x, m) in [(words, dusks.0), (view, dusks.1)] {
            // The words in the window end at its edge.
            let rest = x === view ? rest : [rest[0], rest[1] - min(P.edge, max(0, P.width - r)), rest[2] - min(P.edge, max(0, P.height - bottom))]
            guard rest.contains(where: { $0 < P.dusk }), x.bounds.width > 0 else { x.mask = nil; continue }
            m.contents = Self.dusk
            m.frame = CGRect(x: x.bounds.minX - rest[0], y: x.bounds.minY - P.dusk, width: x.bounds.width + rest[0] + rest[1], height: x.bounds.height + P.dusk + rest[2])
            x.mask = m
        }
        if let behind {
            // What stands there for the page behind a question goes with it, and is gone before the words of the closed line come. It is large and out of focus, and
            // the edge passes up to 35 points within a 120th of a second: over as few as the words have, and with their steeper slope, it would flicker.
            let deep = P.duskBehind, rest = [l, P.width - r, behind.low - bottom].map { deep - min(deep, max(0, $0)) }
            dusks.2.contents = Self.even
            dusks.2.frame = CGRect(x: behind.at + l - rest[0], y: -deep, width: max(0, r - l) + rest[0] + rest[1], height: bottom + deep + rest[2])
            behind.layer.mask = rest.contains { $0 < deep } ? dusks.2 : nil
            behind.layer.opacity = Float(Black.part((bottom - behind.from) / (2 * deep)))
        }
        // The closed line has its words where the top line comes: these go first.
        words.opacity = Float(Black.part((form - Self.after) / (1 - Self.after)) * (1 - covers))
        view.opacity = Float(1 - covers)
        overCut.path = outline
        // Black and what lies dark over the page get clear at the lower edge; a window that reaches down there stays as it is.
        let reach = Glaze.reach(bottom, of: bottom), run = min(bottom, reach * Design.Hold.run)
        if thaws > 0.002, reach > 1, !root.isHidden {
            for t in [thaw.0, thaw.1, thaw.2] { t.lie(left: l, right: r, bottom: bottom, reach: reach, strength: thaws, foot: foot) }
            // The marks of the times mean nothing while Enter is held: their words go, and the lower ends of their lines with the black.
            if glaze == nil { (black.mask, over.mask, times.mask) = (thaw.0, thaw.1, thaw.2) }
            for (k, l) in texts where k.hasPrefix("tick") { l.opacity = Float(1 - thaws) }
            slab.lie(outline, left: l, right: r, bottom: bottom, reach: reach, strength: thaws)
            // The window fades with the black around it (`GlassPane.thin`), so the glass lies under all of it.
            glaze = Glaze(frame: CGRect(x: l, y: bottom - run, width: max(0, r - l), height: run), corner: corner, cut: outline, reach: reach, strength: thaws, foot: foot)
        } else if glaze != nil { (glaze, black.mask, over.mask, times.mask, slab.isHidden) = (nil, nil, nil, nil, true); for (k, l) in texts where k.hasPrefix("tick") { l.opacity = 1 } }
        self.window = hasWindow && !root.isHidden ? (frame, round) : nil
        onGlass?(self.window?.frame ?? .zero, round)
    }

    /// A square with soft edges, of which only the middle is stretched.
    let dusks = (Bare(), Bare(), Bare())
    private static let dusk = soft(Black.ease), even = soft(Black.part)
    private static func soft(_ way: (Double) -> Double) -> CGImage? {
        let n = Int(2 * P.dusk) * 2 + 2, c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        func light(_ i: Int) -> Double { way((Double(min(i, n - 1 - i)) + 0.5) / (2 * P.dusk)) }
        guard let c, let bytes = c.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        for y in 0 ..< n { for x in 0 ..< n { bytes[y * c.bytesPerRow + x * 4 + 3] = UInt8((255 * light(x) * light(y)).rounded()) } }
        return c.makeImage()
    }

    /// So much of its form it has before its words begin to come.
    static let after = 0.3
    /// How bright its words are. For tests.
    var lit: Double { Double(words.opacity) }

    /// Out of the screen's edge with an ear at each side, and round corners that begin slowly, as the Mac's own.
    static func outline(_ x: Double, _ y: Double, _ h: Double, _ r: Double, _ k: Double, bump: Black.Bump? = nil, isClosed: Bool) -> CGPath {
        let p = CGMutablePath(), k = min(k, h / 2), e = min(1.528665 * r, h - k), r = e / 1.528665
        func at(_ a: Double, _ b: Double) -> CGPoint { CGPoint(x: a, y: b) }
        p.move(to: at(x - k, 0))
        p.addCurve(to: at(x, k), control1: at(x - k * 0.4, 0), control2: at(x, k * 0.4))
        p.addLine(to: at(x, h - e))
        p.addCurve(to: at(x + 0.07491 * r, h - 0.63149 * r), control1: at(x, h - 1.08849 * r), control2: at(x, h - 0.86841 * r))
        p.addCurve(to: at(x + 0.63149 * r, h - 0.07491 * r), control1: at(x + 0.16906 * r, h - 0.37282 * r), control2: at(x + 0.37282 * r, h - 0.16906 * r))
        p.addCurve(to: at(x + e, h), control1: at(x + 0.86841 * r, h), control2: at(x + 1.08849 * r, h))
        // Under a held Enter the lower edge gives way in its middle, as that of what came does (`Black.draw`).
        if let u = bump, y - x - 2 * e > 16 {
            let half = min(u.half, (y - x) / 2 - e - 1)
            func q(_ o: Double, _ m: Double) -> CGPoint { at(u.at + o * half, h - u.by * m) }
            p.addLine(to: q(-1, 0))
            p.addCurve(to: q(0, 1), control1: q(-0.5, 0), control2: q(-0.45, 1))
            p.addCurve(to: q(1, 0), control1: q(0.45, 1), control2: q(0.5, 0))
        }
        p.addLine(to: at(y - e, h))
        p.addCurve(to: at(y - 0.63149 * r, h - 0.07491 * r), control1: at(y - 1.08849 * r, h), control2: at(y - 0.86841 * r, h))
        p.addCurve(to: at(y - 0.07491 * r, h - 0.63149 * r), control1: at(y - 0.37282 * r, h - 0.16906 * r), control2: at(y - 0.16906 * r, h - 0.37282 * r))
        p.addCurve(to: at(y, h - e), control1: at(y, h - 0.86841 * r), control2: at(y, h - 1.08849 * r))
        p.addLine(to: at(y, k))
        p.addCurve(to: at(y + k, 0), control1: at(y, k * 0.4), control2: at(y + k * 0.4, 0))
        if isClosed { p.closeSubpath() }
        return p
    }

    /// The window: a rectangle with the Mac's own corners, which begin slowly, as the glass has them. `r` is cut down to what the sides have room for.
    static func window(_ f: CGRect, _ r: Double) -> CGPath {
        let p = CGMutablePath(), e = min(1.528665 * r, f.width / 2, f.height / 2), r = e / 1.528665
        // From `e` before the corner on the side that comes in (`a` points back along it) to `e` behind it on the side that goes out (along `b`).
        func turn(_ c: CGPoint, _ a: CGPoint, _ b: CGPoint) {
            func at(_ i: Double, _ o: Double) -> CGPoint { CGPoint(x: c.x + (a.x * i + b.x * o) * r, y: c.y + (a.y * i + b.y * o) * r) }
            p.addLine(to: at(1.528665, 0))
            p.addCurve(to: at(0.63149, 0.07491), control1: at(1.08849, 0), control2: at(0.86841, 0))
            p.addCurve(to: at(0.07491, 0.63149), control1: at(0.37282, 0.16906), control2: at(0.16906, 0.37282))
            p.addCurve(to: at(0, 1.528665), control1: at(0, 0.86841), control2: at(0, 1.08849))
        }
        p.move(to: CGPoint(x: f.minX + e, y: f.minY))
        turn(CGPoint(x: f.maxX, y: f.minY), CGPoint(x: -1, y: 0), CGPoint(x: 0, y: 1))
        turn(CGPoint(x: f.maxX, y: f.maxY), CGPoint(x: 0, y: -1), CGPoint(x: -1, y: 0))
        turn(CGPoint(x: f.minX, y: f.maxY), CGPoint(x: 1, y: 0), CGPoint(x: 0, y: -1))
        turn(CGPoint(x: f.minX, y: f.minY), CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 0))
        p.closeSubpath()
        return p
    }

    // MARK: the page

    /// Its lines and words where they stand at rest, for a picture of them.
    var pictured: [CALayer] {
        let was = covers
        covers = 0
        draw(0, P.width, P.height, form: 1)
        covers = was
        let all = [view, words]
        for l in all.flatMap(\.all) { l.displayIfNeeded() }
        return all
    }

    func change(scale s: Double) { scale = s; clear(); for l in root.all { l.contentsScale = s } }

    /// `media`: now, in the time of the layers.
    func show(_ new: PanelPage, at media: Double) {
        let isFresh = page == nil || page?.isWide != new.isWide, input = new.input
        if isFresh { clear() }
        root.isHidden = false
        // Only the pointer, a key or the time went on: the lines go on as they were laid. When these come to their end and nothing has happened meanwhile, the next ones go further.
        var same = page?.input
        same?.now = input.now
        let isSame = !isFresh && same == input && page?.rows == new.rows, last = isSame && media < laidUntil ? drew : nil
        // One clock for the whole time the page is open; only a Mac that slept or was set anew gets another.
        if beat == nil || last == nil && abs(input.now - media - beat!.offset) > 0.5 { beat = Beat(offset: input.now - media) }
        let beat = beat!, now = media + beat.offset
        page = new
        leaving.removeAll { l, until in if now >= until { l.removeFromSuperlayer() }; return now >= until }

        let moves = !isFresh && !reducedMotion
        turn = moves && last == nil ? Moves(from: stands, to: new.places, at: media) : Moves()
        var its = last?.input ?? told(input, now, isFresh)
        its.now = input.now
        var lines = Lines(its, rows: new.rows, isWide: new.isWide, bar: new.bar)
        lines.scale = scale
        if let s = new.strip { lines.strip = s }
        rule(lines, moves ? media : nil)
        let picture = last?.picture ?? draw(lines, now, beat, isFresh, isFar: isSame)
        if last == nil { drew = (lines.input, picture) } else { for r in picture.results { marks[r.id]?.show(r, isNew: false, isOn: lines.isOn(r), isStill: reducedMotion, now, beat) } }
        let aside = Aside(input, bar: new.bar)
        // When the edge of the bars moves, all words make room at once.
        let isMoved = edge != nil && edge != lines.edge, seen = changes.look(lines.words, at: now, isFresh: isFresh || reducedMotion || isMoved)
        (edge, clears) = (lines.edge, isMoved ? media + Design.Lines.out + P.makesRoom : 0)
        write(seen + aside.words, now, beat, isFresh)
        fill(lines, seen, now, beat, moves: moves)
        light(aside.lit, now, beat)
        rest(new, media, moves: moves)
        if !reducedMotion {
            // A chat that waits for its agents does not write: its words rest.
            let rests = Set(input.chats.filter { $0.kids.contains(where: Rows.isOut) }.map(\.id))
            let works = Set(picture.strands.filter { s in s.kind != .purple && s.dot != nil && (!rests.contains(s.id) || Pace.level(s.streams.last?.writes ?? [], now) > 0.5) }.map { $0.id + "/step" }).union(lines.atWork)
            for (key, l) in texts.sorted(by: { $0.key < $1.key }) { l.glimmer(from: works.contains(key) ? glimmers.start(key) : nil, at: media) }
        }
        // Only a step that counts its seconds needs somebody each second.
        next = min(laidUntil, seen.contains { $0.key.hasSuffix("/clock") } ? media + 1 : .infinity, changes.next.map { $0 - beat.offset } ?? .infinity)
    }

    /// The panel is shut: nothing is left that could move.
    func clear() {
        under?.layer.removeFromSuperlayer()
        for l in [times, lines, beads, results, lights, dots, words] { l.sublayers?.forEach { $0.removeFromSuperlayer() } }
        (needs, gauges, wides, edge) = ([:], [:], [:], nil)
        (strands, strung, rings, marks, texts, leaving, acts, under) = ([:], [:], [:], [:], [:], [], [:], nil)
        drew = nil
        (page, beat, next, stood, rhythms, changes, glimmers) = (nil, nil, nil, nil, [:], Changes(), Glimmers())
        (stands, turn) = ([:], Moves())
        root.isHidden = true
        window = nil
        if glaze != nil { (glaze, black.mask, over.mask, times.mask, slab.isHidden) = (nil, nil, nil, nil, true); for (k, l) in texts where k.hasPrefix("tick") { l.opacity = 1 } }
        onGlass?(.zero, 0)
    }

    /// The rhythm of each line as it was seen: what is learned late does not change light that is already on its way.
    private func told(_ p: PageInput, _ now: Double, _ isFresh: Bool) -> PageInput {
        var p = p, seen: [String: [PageInput.Span]] = [:], done: [String: (new: [PageInput.Act], told: [PageInput.Act])] = [:]
        func did(_ id: String, _ new: [PageInput.Act]) -> [PageInput.Act] {
            let its = acts[id], all = its?.new == new ? its!.told : isFresh || reducedMotion ? new : PageInput.Act.told(its?.told ?? [], new, at: now)
            done[id] = (new, all)
            return all
        }
        func heard(_ id: String, _ new: [PageInput.Span]) -> [PageInput.Span] {
            let all = rhythms[id].map { $0 == new ? $0 : Pace.joined($0, new, at: now) } ?? new
            seen[id] = all
            return all
        }
        for i in p.chats.indices {
            let id = p.chats[i].id
            p.chats[i].rhythm.writes = heard(id, p.chats[i].rhythm.writes)
            p.chats[i].acts = did(id, p.chats[i].acts)
            for k in p.chats[i].kids.indices {
                let kid = id + "." + p.chats[i].kids[k].id
                p.chats[i].kids[k].rhythm.writes = heard(kid, p.chats[i].kids[k].rhythm.writes)
                p.chats[i].kids[k].acts = did(kid, p.chats[i].kids[k].acts)
                for a in p.chats[i].kids[k].agents.indices {
                    let x = p.chats[i].kids[k].agents[a], id = kid + "." + x.id
                    (p.chats[i].kids[k].agents[a].rhythm.writes, p.chats[i].kids[k].agents[a].acts) = (heard(id, x.rhythm.writes), did(id, x.acts))
                }
            }
        }
        (rhythms, acts) = (seen, done)
        return p
    }

    /// What stands behind the lines and does not move: the upright lines of the times. And the marks of the chats that need the user.
    private func rule(_ page: Lines, _ media: Double?) {
        typealias U = Design.Lines
        let ups = page.uprights
        if times.sublayers?.count ?? 0 != ups.count {
            times.sublayers?.forEach { $0.removeFromSuperlayer() }
            for x in ups {
                let l = CAGradientLayer(), top = page.origin.y + U.upright.top, high = U.upright.bottom - U.upright.top, soft = U.upright.fade / high, light = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: U.upright.light), none = light.copy(alpha: 0)!
                (l.delegate, l.contentsScale, l.colors, l.locations) = (Still.one, scale, [none, light, light, none], [0, soft, 1 - soft / 2, 1].map { NSNumber(value: $0) })
                l.frame = CGRect(x: ((x - U.upright.wide / 2) * scale).rounded() / scale, y: top, width: U.upright.wide, height: high)
                times.addSublayer(l)
            }
        }
        let marks = page.marks
        for m in marks {
            let l = needs[m.id] ?? Bare()
            if needs[m.id] == nil { needs[m.id] = l; (l.backgroundColor, l.cornerRadius) = (.white, m.frame.width / 2); dots.addSublayer(l); if let media { come(l, media) } }
            l.frame = m.frame
        }
        for (id, l) in needs where !marks.contains(where: { $0.id == id }) { l.removeFromSuperlayer(); needs[id] = nil }
    }

    /// How full the memories are. As a figure a bar waits until the words that are to be seen now have made room for it.
    private func fill(_ page: Lines, _ seen: [Word], _ now: Double, _ beat: Beat, moves: Bool) {
        let media = beat.media(now), all = page.gauges.filter { g in seen.allSatisfy { $0.key != g.id + "/step" || $0.x + $0.width + Design.Lines.air <= g.x } }
        for g in all {
            // Right after a summary nobody knows how full it is. Then the bar comes back as it was, and goes to where it is now.
            // A new one comes when the others have gone to where it stands.
            let isNew = gauges[g.id] == nil, l = gauges[g.id] ?? GaugeLayer()
            wides[g.id] = l.show(g, from: isNew ? wides[g.id] : l.wide, at: isNew ? media + Design.Lines.out : media, moves: moves)
            if isNew { gauges[g.id] = l; dots.addSublayer(l.layer); if moves { come(l.layer, max(media + Design.Lines.out, clears)) } }
        }
        for (id, l) in gauges where !all.contains(where: { $0.id == id }) { leave(l.layer, now, beat); gauges[id] = nil }
    }

    /// So far everything goes on by itself.
    private var laidUntil = 0.0
    private func draw(_ page: Lines, _ now: Double, _ beat: Beat, _ isFresh: Bool, isFar: Bool) -> Picture {
        draws += 1
        var t = now
        if reducedMotion {
            // Lines stand where they stood until something happens.
            var still = page.input
            still.now = 0
            if let s = stood, s.0 == still { t = s.1 } else { stood = (still, now) }
        }
        let first = page.picture(at: t), isBusy = first.isBusy && !reducedMotion
        let times = reducedMotion ? [t] : isBusy ? (0 ... 16).map { t + 0.05 * Double($0) } + [t + 2.2] : (isFar ? [0, 1, 2.2, 5, 9, 14] : [0, 2.2]).map { t + $0 }
        var lasts = isBusy ? 1.0 : isFar ? 11 : 2
        let all = [first] + times.dropFirst().map { page.picture(at: $0) }
        let ways = all.map { Dictionary($0.strands.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }

        for s in first.strands {
            let its = ways.compactMap { $0[s.id] }, l = strands[s.id] ?? LineLayer(scale: scale), isNew = strands[s.id] == nil
            if isNew {
                strands[s.id] = l
                lines.addSublayer(l.base); if s.kind == .chat { lights.addSublayer(l.light) }; dots.addSublayer(l.dot)
            }
            l.show(its.count == times.count ? its : [s], its.count == times.count ? times : [t], beat, isStill: reducedMotion, isBusy: isBusy, left: page.origin.x, lasts: lasts)
            if l.isStuck { lasts = min(lasts, 2) }
            if isNew, !isFresh, !reducedMotion, !isBusy || turn.until > 0 { for x in isBusy || turn.until > 0 ? [l.base, l.light, l.dot] : [l.base] { come(x, beat.media(now)) } }
        }
        for (id, l) in strands where ways[0][id] == nil { for x in [l.base, l.light, l.dot] { leave(x, now, beat) }; strands[id] = nil }

        for (id, its) in first.beads where its.contains(where: { !$0.acts.isEmpty }) {
            let l = strung[id] ?? BeadLayer(scale: scale)
            if strung[id] == nil { strung[id] = l; beads.addSublayer(l.layer); if turn.until > 0 { come(l.layer, beat.media(now)) } }
            l.show(its, t, beat, isStill: reducedMotion, lasts: lasts)
        }
        for (id, l) in strung where first.beads[id]?.contains(where: { !$0.acts.isEmpty }) != true { leave(l.layer, now, beat); strung[id] = nil }

        let ends = all.map { Dictionary($0.rings.map { ($0.id, $0.at) }, uniquingKeysWith: { a, _ in a }) }
        for r in first.rings {
            let l = rings[r.id] ?? {
                let l = CAShapeLayer(), e = Design.Lines.dots.agent
                l.delegate = Still.one
                (l.fillColor, l.contentsScale) = (CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.6), scale)
                l.path = CGPath(ellipseIn: CGRect(x: -e, y: -e, width: 2 * e, height: 2 * e), transform: nil)
                dots.addSublayer(l)
                if !isFresh, !reducedMotion { come(l, beat.media(now)) }
                rings[r.id] = l
                return l
            }()
            let at = ends.compactMap { $0[r.id] }
            l.glide("position", at.map { NSValue(point: $0) }, times, beat, isSame: at.count != times.count || abs(at[0].x - at.last!.x) < 0.02)
        }
        for (id, l) in rings where ends[0][id] == nil { leave(l, now, beat); rings[id] = nil }

        let laid = all.map { Dictionary($0.results.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }
        for c in first.results {
            let isNew = marks[c.id] == nil, m = marks[c.id] ?? ResultMark(scale: scale)
            if isNew { marks[c.id] = m; results.addSublayer(m.layer) }
            m.show(c, isNew: isNew && !isFresh, isOn: page.isOn(c), isStill: reducedMotion, now, beat)
            let at = laid.compactMap { $0[c.id] }.map { CGPoint(x: $0.x, y: $0.y) }
            m.layer.glide("position", at.map { NSValue(point: $0) }, times, beat, isSame: at.count != times.count || abs(at[0].x - at.last!.x) < 0.02)
        }
        for (id, l) in marks where laid[0][id] == nil { leave(l.layer, now, beat); marks[id] = nil }
        laidUntil = beat.media(now) + lasts
        return first
    }

    private func leave(_ l: CALayer, _ now: Double, _ beat: Beat, _ length: Double = Design.Lines.out) {
        guard l.superlayer != nil else { return }
        if reducedMotion { l.removeFromSuperlayer(); return }
        l.appear(length, at: beat.media(now), from: l.presentation()?.opacity ?? l.opacity, to: 0)
        // The light of a dot goes on by itself, and would show it again.
        l.removeAnimation(forKey: "opacity")
        leaving.append((l, now + length + 0.1))
    }

    /// Something new comes softly, and only when its place is free.
    private func come(_ l: CALayer, _ media: Double) {
        turn.new.insert(ObjectIdentifier(l))
        l.appear(Design.Lines.come, at: max(media, turn.until), from: 0, to: l.opacity)
    }

    // MARK: words

    private func write(_ all: [Word], _ now: Double, _ beat: Beat, _ isFresh: Bool) {
        let moves = !isFresh && !reducedMotion
        for l in texts.values { l.tidy(beat.media(now)) }
        var seen: Set<String> = []
        for w in all.map(led) where !w.text.isEmpty && seen.insert(w.key).inserted {
            let isNew = texts[w.key] == nil, l = texts[w.key] ?? WordLayer(scale: scale)
            if isNew { texts[w.key] = l; words.addSublayer(l) }
            // On the left a name goes with its words.
            let was = l.presentation()?.position ?? l.position, isLeft = w.x <= P.side + P.left && w.y > P.figures, media = beat.media(now), free = max(turn.until, w.key.hasSuffix("/time") ? clears : 0, w.after.flatMap { texts[$0]?.stands } ?? 0)
            l.show(w, at: media, changes: !isNew && moves && !isLeft, shift: turn.shifts.first { Self.isIts(w.key, $0.key) }?.value ?? 0, after: free)
            if !isNew, moves, isLeft, was.y != l.position.y { l.slide(from: was, at: media) }
            if isNew, moves { l.come(at: isLeft ? media : max(media + Design.Lines.out, free)) }
        }
        for (key, l) in texts where !seen.contains(key) {
            leave(l, now, beat, l.word.x <= P.side + P.left && l.word.y > P.figures ? P.lights : Design.Lines.out)
            texts[key] = nil
        }
    }

    /// Whether this is something of the row with this id.
    private static func isIts(_ key: String, _ id: String) -> Bool { key.hasPrefix(id) && key.dropFirst(id.count).first.map { "/:.@".contains($0) } ?? true }

    /// Quiet chats are a little dimmer, and a chat that began or ended goes to its place as a whole.
    private func rest(_ page: PanelPage, _ media: Double, moves: Bool) {
        let quiet = Set(page.input.chats.filter(\.isDone).flatMap { [$0.id] + $0.steps.map(\.id) }), at = Dictionary(page.places.map { ($0.id, (y: $0.y, isQuiet: quiet.contains($0.id))) }, uniquingKeysWith: { a, _ in a })
        for (id, new) in at {
            let old = stands[id], isIts = { Self.isIts($0, id) }, q = P.quiet
            guard new.isQuiet || old?.isQuiet == true || old != nil && old!.y != new.y else { continue }
            var its: [(CALayer, Double)] = strands.filter { isIts($0.key) }.map { ($0.value.base, q.line) } + strung.filter { isIts($0.key) }.map { ($0.value.layer, q.line) }
            its += rings.filter { isIts($0.key) }.map { ($0.value, q.line) } + marks.filter { isIts($0.key) }.map { ($0.value.layer, q.line) }
            its += [gauges[id]].compactMap { $0 }.map { ($0.layer, q.line) } + texts.filter { isIts($0.key) }.map { ($0.value, dim($0.key)) }
            for (l, dim) in its {
                let to = Float(new.isQuiet ? dim : 1)
                if l.opacity != to {
                    if moves, let old, old.isQuiet != new.isQuiet, !turn.hops.contains(id), (l as? WordLayer)?.stands ?? 0 <= media { l.appear(P.quiets, at: media, from: l.presentation()?.opacity ?? l.opacity, to: to) } else {
                        l.opacity = to
                        if let a = l.animation(forKey: "appear")?.copy() as? CABasicAnimation, a.toValue as? Float == 1 { a.toValue = to; l.add(a, forKey: "appear") }
                    }
                }
            }
            let light = strands.filter { isIts($0.key) }.flatMap { [$0.value.light, $0.value.dot] } + [needs[id]].compactMap { $0 }
            if let old, turn.hops.contains(id) {
                // The words do it by themselves.
                for l in its.map(\.0) + light where !(l is WordLayer) && !turn.new.contains(ObjectIdentifier(l)) { l.hop(from: old.y - new.y, at: media, until: turn.until) }
            } else if let shift = turn.shifts[id] {
                // What is on its way out goes along.
                let gone = texts.filter { isIts($0.key) }.compactMap(\.value.old) + leaving.compactMap { $0.0 as? WordLayer }.filter { isIts($0.word.key) }
                for l in gone { l.position.y += shift }
                for l in its.map(\.0) + light + gone {
                    let far = l.presentation()?.value(forKeyPath: "transform.translation.y") as? Double ?? 0
                    l.slide("transform.translation.y", from: NSNumber(value: far - shift), to: NSNumber(value: 0), over: P.goes, at: media + Design.Lines.out)
                }
            }
        }
        stands = at
    }

    /// The surface under the chat at the left that has the bar.
    private func light(_ f: (key: String, frame: CGRect)?, _ now: Double, _ beat: Beat) {
        if let old = under, old.key != f?.key { leave(old.layer, now, beat, P.lights); under = nil }
        guard let f else { return }
        let l = under?.layer ?? Bare()
        if under == nil {
            (l.backgroundColor, l.cornerRadius, l.cornerCurve) = (CGColor(gray: 1, alpha: Design.Plates.lit), Design.Plates.corner, .continuous)
            root.insertSublayer(l, below: words)
            if !reducedMotion { l.appear(P.lights, at: beat.media(now)) }
        }
        l.frame = f.frame
        under = (f.key, l)
    }

    // MARK: for tests and measurements

    var shownRings: [String: CALayer] { rings }
    var shownBars: [String: GaugeLayer] { gauges }
    /// All words, also those that are on their way out.
    var wordLayers: [WordLayer] { let its = Array(texts.values) + leaving.compactMap { $0.0 as? WordLayer }; return its + its.compactMap(\.old) }
    var shown: [Word] { texts.values.map(\.word).sorted { ($0.y, $0.x) < ($1.y, $1.x) } }
    /// How much of its own strength a word has: less in a quiet row.
    func light(of w: Word) -> Double { Double(texts[w.key]?.opacity ?? 1) }
    /// For a picture of the ground alone, as it lies behind the words.
    var hidesWords: Bool { get { words.isHidden } set { words.isHidden = newValue } }
    /// How many layers move by themselves.
    var moving: Int { root.all.filter { !($0.animationKeys() ?? []).isEmpty }.count }
}

/// How full a memory is. When that changes, also after a summary, the bar goes there softly.
@MainActor final class GaugeLayer {
    let layer = Bare(), fill = Bare()
    init() {
        let k = Design.Lines.gauge
        layer.addSublayer(fill)
        (layer.backgroundColor, layer.cornerRadius, fill.cornerRadius, fill.anchorPoint) = (Self.grey(k.track), k.high / 2, k.high / 2, .zero)
        layer.bounds.size = CGSize(width: k.long, height: k.high)
    }
    private static func grey(_ a: Double) -> CGColor { CGColor(srgbRed: 235 / 255, green: 235 / 255, blue: 245 / 255, alpha: a) }
    /// How far it is filled, as it is to be seen now.
    var wide: Double { Double((fill.presentation() ?? fill).bounds.width) }
    /// `from`: how far it was filled before. nil: nothing to go from. Says how far it is now.
    func show(_ g: Lines.Gauge, from old: Double?, at media: Double, moves: Bool) -> Double {
        let k = Design.Lines.gauge, wide = max(k.high, k.long * g.share), isSame = fill.bounds.width == wide, was = layer.position.x, seen = layer.presentation()?.position.x ?? was
        (layer.position, fill.bounds.size) = (CGPoint(x: g.x + k.long / 2, y: g.y), CGSize(width: wide, height: k.high))
        fill.backgroundColor = Self.grey(Pace.mix(0.8, 0.95, g.share))
        guard moves else { return wide }
        if !isSame, let old, old != wide { fill.slide("bounds.size.width", from: NSNumber(value: old), to: NSNumber(value: wide), over: k.goes, at: media) }
        // To another edge only when the words are gone from there.
        if was > 0, was != layer.position.x { layer.slide("position.x", from: NSNumber(value: Double(seen)), to: NSNumber(value: Double(layer.position.x)), at: media + Design.Lines.out) }
        return wide
    }
}

extension PanelPage {
    /// Where everything stands that goes to another place as a whole: the chats, and each step of the one that is spread out, as a new one moves the others down.
    var places: [Rows.Place] {
        rows.chats.flatMap { c -> [Rows.Place] in
            let did = input.chats.first { $0.id == c.id }?.steps ?? []
            return [c] + c.rows.enumerated().compactMap { n, row in if case let .step(i) = row, did.indices.contains(i) { Rows.Place(id: did[i].id, y: c.at(n), lines: 1) } else { nil } }
        }
    }
}

/// How chats change their places in one look. First what goes is gone, then the others slide to their new places, and then comes what is new: nothing passes over anything.
struct Moves {
    /// How far each one slides.
    private(set) var shifts: [String: Double] = [:]
    /// Those that would have to pass others. They go out where they were and come in where they will be.
    private(set) var hops: Set<String> = []
    /// From when on all places are free, in the time of the layers. 0: nothing changes its place.
    private(set) var until = 0.0
    /// What came with this look.
    var new: Set<ObjectIdentifier> = []

    init() {}
    init(from old: [String: (y: Double, isQuiet: Bool)], to new: [Rows.Place], at media: Double) {
        var stay = new.filter { old[$0.id] != nil }
        func passes(_ i: Int) -> Int { stay.indices.count { ($0 < i) != (old[stay[$0].id]!.y < old[stay[i].id]!.y) && $0 != i } }
        while let i = stay.indices.max(by: { (passes($0), -stay[$0].rows.count) < (passes($1), -stay[$1].rows.count) }), passes(i) > 0 { hops.insert(stay.remove(at: i).id) }
        for p in stay where old[p.id]!.y != p.y { shifts[p.id] = p.y - old[p.id]!.y }
        // A chat that came or went without moving another one needs no time for that.
        if !shifts.isEmpty || !hops.isEmpty { until = media + Design.Lines.out + (shifts.isEmpty ? 0 : Design.Panel.goes) }
    }
}
private extension CALayer {
    /// Goes out where it was, so far from its place now, and comes in here.
    @MainActor func hop(from far: Double, at media: Double, until: Double) {
        let out = Design.Lines.out, whole = until - media + Design.Lines.come, y = CAKeyframeAnimation(keyPath: "transform.translation.y"), light = CAKeyframeAnimation(keyPath: "opacity")
        (y.values, y.keyTimes, y.calculationMode) = ([far, 0], [0, NSNumber(value: out / whole), 1], .discrete)
        (light.values, light.keyTimes) = ([presentation()?.opacity ?? opacity, 0, 0, opacity], [0, out, until - media, whole].map { NSNumber(value: $0 / whole) })
        for (a, key) in [(y, "transform.translation.y"), (light, "hop")] { (a.beginTime, a.duration) = (media, whole); add(a, forKey: key) }
    }
}

/// Words, drawn once. When they change, those that differ go out completely, and only then the new ones come in; what stands before them stays.
final class WordLayer: Bare {
    @MainActor private(set) var word = Word(key: "", group: "", text: "", x: 0, y: 0)
    @MainActor private(set) var old: WordLayer?, busyUntil: Double?
    /// When its words stand there completely, in the time of the layers. What stands behind them waits until then.
    @MainActor private(set) var stands = 0.0
    /// How wide the soft edge of a change is: about three letters.
    static let edge = 20.0

    @MainActor init(scale: Double) { super.init(); contentsScale = scale; anchorPoint = .zero; contentsFormat = .RGBA8Uint }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { nil }

    /// `shift`: how far its whole row goes down or up, which is a movement of its own. `free`: from when on its place is free.
    @MainActor func show(_ w: Word, at media: Double, changes: Bool, shift: Double = 0, after free: Double = 0) {
        guard w != word else { return }
        let before = word
        word = w
        let wide = w.width, x = w.isRight ? w.x - wide : w.x, isSame = before.text == w.text && before.face == w.face
        let from = x.rounded(.down) - 2, there = before.isRight ? before.x - before.width : before.x
        let ticks = w.after != nil || w.key.hasSuffix("/time"), isLonger = ticks && w.text.hasSuffix("ago") != before.text.hasSuffix("ago"), isThere = !isLonger && abs(ticks && w.isRight == before.isRight ? w.x - before.x : x - there) < 0.5 && abs(w.y - before.y - shift) < 0.5
        position = CGPoint(x: from, y: w.y - 2)
        bounds = CGRect(x: 0, y: 0, width: (wide + 6).rounded(.up), height: Design.type(w.face).line + 4)
        inset = x - from
        if changes, !isThere { hop(before, at: media, after: free) } else if changes, !isSame, !ticks, isOut(media) { swap(before, w, at: media) }
        // The light went with the old words, if they are still to be seen.
        if !isSame { bright?.removeFromSuperlayer(); bright = nil }
        if !isSame || before.tone != w.tone || before.x != w.x { setNeedsDisplay() }
    }
    @MainActor private var inset = 2.0

    /// A change that is over leaves nothing behind.
    @MainActor func tidy(_ media: Double) {
        if let until = bright?.busyUntil, media > until { bright?.removeFromSuperlayer(); bright = nil }
        guard let t = busyUntil, media > t else { return }
        old?.removeFromSuperlayer()
        (old, mask, busyUntil) = (nil, nil, nil)
    }

    @MainActor private(set) var bright: WordLayer?
    /// While its row works, a soft light runs through the words again and again: the same words once more over them, brighter, seen through a gradient that the
    /// render server moves. `start` is a moment at which it sets out; without one the light goes out softly.
    @MainActor func glimmer(from start: Double?, at media: Double) {
        typealias G = Design.Glimmer
        guard let start else {
            guard let b = bright, b.busyUntil == nil else { return }
            b.appear(0.3, at: media, from: 1, to: 0)
            b.busyUntil = media + 0.3
            return
        }
        guard bright == nil || bright!.busyUntil != nil else { return }
        bright?.removeFromSuperlayer()
        let b = WordLayer(scale: contentsScale), m = CAGradientLayer(), a = CABasicAnimation(keyPath: "position.x")
        var w = word
        w.tone = Tone(strength: word.tone == .two ? G.chat : G.agent)
        b.show(w, at: media, changes: false)
        b.position = .zero
        m.delegate = Still.one
        m.frame = CGRect(x: -2 * G.slope, y: 0, width: 2 * G.slope, height: b.bounds.height)
        (m.startPoint, m.endPoint) = (.zero, CGPoint(x: 1, y: 0))
        m.colors = (0 ... 12).map { CGColor(gray: 0, alpha: (1 - cos(2 * .pi * Double($0) / 12)) / 2) }
        (a.fromValue, a.toValue, a.beginTime, a.duration, a.repeatCount) = (-G.slope, G.speed * G.period - G.slope, start, G.period, .infinity)
        a.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 30, preferred: 30)
        m.add(a, forKey: "run")
        b.mask = m
        addSublayer(b)
        bright = b
    }

    /// These words once more, as they were, on their way out: this layer's own picture is about to be drawn over. The light goes with the words it runs through.
    @MainActor private func ghost(_ a: Word) -> WordLayer {
        old?.removeFromSuperlayer()
        let g = WordLayer(scale: contentsScale)
        g.show(a, at: 0, changes: false)
        g.opacity = 0
        superlayer?.addSublayer(g)
        if let b = bright { g.addSublayer(b); bright = nil }
        // On the way to another place it goes along.
        if let a = animation(forKey: "transform.translation.y") { g.add(a, forKey: "transform.translation.y") }
        old = g
        return g
    }
    /// Other words in the same place: first the old ones back to where the difference begins, then the new ones from there on. What stays belongs to the new words from
    /// the first picture on, and the old ones show only what goes: nothing is handed over. (Core Animation does not draw the still parts of a mask when a layer
    /// held at no light comes back: of "17 agents" only a lone "6" was to be seen.)
    @MainActor private func swap(_ a: Word, _ b: Word, at media: Double) {
        let light = presentation()?.opacity ?? opacity, g = ghost(a), gone = Design.Lines.out, come = Design.Lines.come, gaps = Self.gaps(a, b)
        (stands, busyUntil) = (media + gone + come, media + gone + come + 0.1)
        g.opacity = light
        Self.wipe(g, inset: g.inset, gaps, isOut: true, media, gone)
        Self.wipe(self, inset: inset, gaps, isOut: false, media + gone, come)
    }
    /// Whether anything of it is to be seen already. What is still to come simply comes with other words.
    @MainActor private func isOut(_ media: Double) -> Bool { media > stands - Design.Lines.come }
    /// The same or other words in another place: they go out there and come in here, when it is free.
    @MainActor private func hop(_ a: Word, at media: Double, after free: Double) {
        let light = presentation()?.opacity ?? opacity
        if isOut(media) { ghost(a).appear(Design.Lines.out, at: media, from: light, to: 0) }
        mask = nil
        come(at: max(media + Design.Lines.out, free))
    }
    @MainActor func come(at start: Double) {
        appear(Design.Lines.come, at: start, from: 0, to: opacity)
        (stands, busyUntil) = (start + Design.Lines.come, start + Design.Lines.come + 0.1)
    }

    /// Where two texts differ, from the left edge on. Of a count only its figures; else everything from the first other word on.
    @MainActor private static func gaps(_ a: Word, _ b: Word) -> [(from: Double, to: Double)] {
        let p = a.text.split(separator: " ", omittingEmptySubsequences: false).map(Array.init), q = b.text.split(separator: " ", omittingEmptySubsequences: false).map(Array.init)
        let isCount = a.face == b.face && p.count == q.count && zip(p, q).allSatisfy { x, y in x.count == y.count && zip(x, y).allSatisfy { $0 == $1 || $0.isNumber && $1.isNumber } }
        guard isCount else {
            let n = zip(p, q).prefix { $0 == $1 }.count, long = [a.text, b.text].sorted { $0.count < $1.count }
            // "2 chats" stays when ", 5 agents" comes behind it.
            if a.face == b.face, !long[0].isEmpty, long[1].hasPrefix(long[0] + ",") { return [(Type.width(long[0], a.face), .infinity)] }
            return [(n == 0 || a.face != b.face ? 0 : Type.width(String(p.prefix(n).joined(separator: " ")) + " a", a.face) - Type.width("a", a.face), .infinity)]
        }
        var out: [(from: Double, to: Double)] = [], at = 0
        for (x, y) in zip(p, q) {
            if let i = zip(x, y).map({ $0 != $1 }).firstIndex(of: true), let j = zip(x, y).map({ $0 != $1 }).lastIndex(of: true) {
                out.append((Type.width(String(a.text.prefix(at + i)), a.face), Type.width(String(a.text.prefix(at + j + 1)), a.face)))
            }
            at += x.count + 1
        }
        return out
    }

    /// Draws a soft edge over each gap: backwards the words go out, forwards they come in, beside all that stays.
    @MainActor static func wipe(_ l: Bare, inset: Double, _ gaps: [(from: Double, to: Double)], isOut: Bool, _ at: Double, _ length: Double) {
        let m = Bare(), high = l.bounds.height
        var x = 0.0
        func keep(to end: Double) { guard !isOut else { return }; let k = Bare(); k.backgroundColor = .black; k.frame = CGRect(x: x, y: 0, width: max(0, end - x), height: high); m.addSublayer(k) }
        for gap in gaps {
            let from = inset + gap.from, to = min(inset + gap.to, l.bounds.width), wide = max(0, to - from), hole = Bare(), strip = CAGradientLayer(), a = CABasicAnimation(keyPath: "position.x")
            keep(to: from)
            x = to
            hole.masksToBounds = true
            hole.frame = CGRect(x: from, y: 0, width: wide, height: high)
            (strip.delegate, strip.anchorPoint, strip.bounds) = (Still.one, .zero, CGRect(x: 0, y: 0, width: wide + Self.edge, height: high))
            (strip.startPoint, strip.endPoint, strip.colors) = (.zero, CGPoint(x: 1, y: 0), [1, 1, 0].map { CGColor(gray: 0, alpha: $0) })
            strip.locations = [0, NSNumber(value: wide / (wide + Self.edge)), 1]
            let open = 0.0, shut = -(wide + Self.edge)
            strip.position = CGPoint(x: isOut ? shut : open, y: 0)
            (a.fromValue, a.toValue, a.duration, a.beginTime, a.fillMode, a.timingFunction) = (isOut ? open : shut, isOut ? shut : open, length, at, .both, CAMediaTimingFunction(controlPoints: 0.45, 0, 0.35, 1))
            strip.add(a, forKey: "wipe")
            hole.addSublayer(strip)
            m.addSublayer(hole)
        }
        if x < l.bounds.width { keep(to: l.bounds.width) }
        m.position = l.bounds.origin
        l.mask = m
    }

    override func draw(in c: CGContext) {
        nonisolated(unsafe) let me = self, c = c
        MainActor.assumeIsolated {
            let w = me.word, k = w.tone
            let color = k.isWhite ? NSColor(srgbRed: 1, green: 1, blue: 1, alpha: k.strength) : NSColor(srgbRed: 235 / 255, green: 235 / 255, blue: 245 / 255, alpha: k.strength)
            Type.draw(Type.set(w.text, w.face, width: .greatestFiniteMagnitude, most: 1), w.face, color, x: me.inset, y: 2, in: c)
        }
    }
}
