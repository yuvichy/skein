import AppKit

// Draws and moves strip and sheet. Real layers in the coordinates of `Place`; the time
// comes from outside, so that a picture at any moment can be made without a screen. Nothing runs while all rests.

/// Everything the stage needs for one state of the app.
struct Scene: Equatable {
    var strip: StripWords
    /// nil: closed.
    var sheet: Layout?
    var bar: String?
    /// The bar is not ready yet.
    var isDead = false
    var holdFrom: Double?
    /// Return was held long enough.
    var isArmed = false
    /// The chat that a held Return leads to, by its name; nil: to the Claude app as it is.
    var leadsTo: String?
    /// A block of the right column hangs at the pointer, with its upper edge here.
    struct Lift: Equatable { var block: String, y: Double }
    var lift: Lift?
    /// The page that opens behind a question if none is open.
    var behind: Layout?
    /// The sheet with columns. What came and what is asked draw themselves.
    var plain: Layout? { sheet?.stack == nil && sheet?.question == nil ? sheet : nil }
    /// The user moves this item, so the bar goes with it.
    var carries: String?
}

@MainActor final class Stage {
    let root = Bare()
    private(set) var place: Place
    private(set) var material: Material
    var reducedMotion = false { didSet { (panel.reducedMotion, arrival.isStill, asking.isStill) = (reducedMotion, reducedMotion, reducedMotion) } }
    /// The user wants more contrast, or nothing that shines through.
    var isPlain = false { didSet { (arrival.isPlain, asking.isPlain) = (isPlain, isPlain) } }
    /// The main page, black and dark window in one.
    let panel = Panel()
    /// From the panel's left edge on, and how much of its form it has.
    var panelAt: Double { (place.sheet.lowerBound + place.sheet.upperBound) / 2 - Design.Panel.width / 2 }
    /// What came, under the strip.
    let arrival = ArriveLayer()
    /// What is asked, in the middle.
    let asking = AskLayer()
    /// Where the sheet is right now, for the blurred view behind it.
    var onSheet: ((CGRect, CGFloat) -> Void)?
    /// Where glass lies under the lower edge of the black while Enter is held; nil: the hold is over, and it is taken away. Whoever sets this has such glass.
    var onGlaze: ((Glaze?) -> Void)?
    private(set) var glaze: Glaze?
    /// The hold on the main page and on a question over it, and how far the page's edge gives way under it.
    private var grip = Grip(), gives = Spring(0)
    /// How strongly Enter is held on the main page, for tests.
    var held: Double { grip.held }

    private var look: Design.Look { Design.look(material) }
    private var scene: Scene?
    /// The open page that lies behind a question. It stays as it was, and afterwards it goes on from there.
    private var under: Scene?
    private var page: Scene? { under ?? scene }
    private(set) var now = 0.0

    // The sheet: shadow and edge around a clipped body.
    private let shadow = Bare(), hole = CAShapeLayer(), edge = Bare(), body = Bare(), ground = CAGradientLayer(), topLight = Bare(), paper = CAGradientLayer()
    private let bar = Bare(), holdLine = Bare()
    private var columns: [Side: ColumnLayer] = [:]
    // The strip: black, with its words at its left side.
    private let neck = CAShapeLayer(), window = Bare(), title = PieceLayer(), words = WordLayer(scale: 2), figure = PieceLayer(), stripMark = Bare(), ruler = RulerLayer()
    /// How much higher the strip is for the ruler.
    private var deep = Spring(0)

    /// The sheet's middle, its width and its height. Its left side follows from the first two, so that both sides are equally far from the middle at every moment.
    private var middle = Spring(0), w = Spring(0), h = Spring(0)
    private var x: (x: Double, to: Double) { (middle.x - w.x / 2, middle.to - w.to / 2) }
    private func sides(_ s: ClosedRange<CGFloat>, jump: Bool = false) { middle.go((s.lowerBound + s.upperBound) / 2, jump: jump); w.go(s.upperBound - s.lowerBound, jump: jump) }
    /// Waiting for the shoulders before the sheet comes down; waiting for the sheet before they go back.
    private var opensTo: Double?, closesFrom: Double?

    private var barAt = (side: Side.left, x: Spring(0), y: Spring(0), height: Spring(Design.Space.barHeight))
    /// It moves with the block it lies on.
    private var barRides = false
    private var barItem: String?, barShows = false, barComesAt: Double?, barFadedAt = -1.0
    private var barAlpha = Fade(0), saysAlpha = Fade(1), swap = Fade(1)
    private var holdBack: (from: Double, at: Double)?
    private var shrinks: (to: Double, at: Double)?
    private var ghosts: [(layer: CALayer, from: Double)] = []

    /// The sheet's upper edge.
    private var top: CGFloat { place.band + look.gap }

    init(place: Place, material: Material) {
        (self.place, self.material) = (place, material)
        root.isGeometryFlipped = true
        for x in [shadow, edge, body] { root.addSublayer(x) }
        root.addSublayer(neck)
        root.addSublayer(panel.root)
        panel.change(scale: place.scale)
        root.addSublayer(arrival.root)
        root.addSublayer(asking.root)
        (arrival.scale, asking.scale) = (place.scale, place.scale)
        root.addSublayer(window)
        root.addSublayer(ruler)
        ruler.isHidden = true
        for x in [ground, topLight, paper] as [CALayer] { body.addSublayer(x) }
        for x in [title, words, stripMark, figure] { window.addSublayer(x) }
        (stripMark.backgroundColor, stripMark.cornerRadius) = (.white, RowLayer.mark.width / 2)
        body.addSublayer(asking.veil)
        asking.veil.zPosition = 2
        body.masksToBounds = true
        window.masksToBounds = true
        neck.fillColor = NSColor.black.cgColor
        shadow.shadowColor = .black
        shadow.shadowRadius = Design.shadowBlur
        shadow.shadowOffset = CGSize(width: 0, height: Design.shadowDown)
        hole.fillRule = .evenOdd
        edge.borderWidth = Design.hairline
        edge.cornerCurve = Design.Sheet.corners
        body.cornerCurve = Design.Sheet.corners
        bar.cornerRadius = Design.Space.barCorner
        bar.addSublayer(holdLine)
        holdLine.cornerRadius = Design.holdLine / 2
        (paper.startPoint, paper.endPoint) = (.zero, CGPoint(x: 1, y: 0))
        for x in [neck, hole, ground, paper] { x.delegate = Still.one }
        dress()
    }

    func change(place: Place? = nil, material: Material? = nil) {
        if let place { self.place = place }
        if let material { self.material = material }
        panel.change(scale: self.place.scale)
        Type.forget()
        (arrival.scale, asking.scale) = (self.place.scale, self.place.scale)
        dress()
        // A page that is only there for the question comes with it.
        let old = scene, page = asking.isAlone ? nil : under
        (scene, under) = (nil, nil)
        columns.values.forEach { $0.removeFromSuperlayer() }
        columns = [:]
        if let page { show(page, at: now, jump: true) }
        if let old { show(old, at: now, jump: true) }
    }

    private func dress() {
        let c = look
        shadow.shadowOpacity = Float(c.shadow)
        shadow.mask = c.isGlass ? hole : nil
        edge.borderColor = c.edge.cgColor
        if c.ground.count > 1 { ground.colors = [c.ground[0], c.ground[0], c.ground[1]].map(\.cgColor) } else { (ground.colors, ground.backgroundColor) = (nil, c.ground[0].cgColor) }
        if c.ground.count > 1 { ground.backgroundColor = nil }
        paper.isHidden = c.paper == nil
        if let p = c.paper { paper.colors = [p.cgColor, p.withAlphaComponent(0).cgColor] }
        topLight.backgroundColor = c.topLight?.cgColor
        bar.backgroundColor = c.bar.cgColor
        holdLine.backgroundColor = c.ink.withAlphaComponent(0.9).cgColor
        for s in root.all where s.contentsScale != place.scale { s.contentsScale = place.scale }
    }

    // MARK: a new scene

    /// Goes from what is on the screen to `new`. `jump`: at once, for a first picture or a changed screen.
    func show(_ new: Scene, at time: Double, jump: Bool = false) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        step(time)
        let was = scene, jump = jump || reducedMotion, question = new.sheet?.question
        // A hold on the main page, or on what is asked over it. What came has its own (`Arriving`).
        grip.set(new.sheet != nil && new.sheet?.stack == nil ? new.holdFrom : nil, at: now)
        panel.lead(isHeld: new.holdFrom != nil && new.plain != nil, isArmed: new.isArmed && new.plain != nil, to: new.plain != nil ? new.leadsTo : nil)
        if question != nil, under == nil, was?.plain != nil { under = was; under?.holdFrom = nil }
        let old = under ?? was
        scene = new
        // The page for a question that comes over nothing; and another one when the screen has changed meanwhile.
        let isFirst = under == nil && old?.plain == nil, opens = question != nil && (isFirst || asking.isAlone && was?.behind != new.behind) ? new.behind : nil
        if let opens { under = Scene(strip: new.strip, sheet: opens) }
        showStrip(new, was, jump)
        asking.show(question, bar: new.bar, isShown: new.bar != nil, holdFrom: new.holdFrom, in: place, over: place.lowest - top, alone: question == nil ? new.plain == nil : opens != nil, at: now, jump: jump && !reducedMotion)
        if question != nil, let sheet = under?.plain {
            // The page gives the question the room it needs.
            let high = max(sheet.height, min(place.lowest - top, asking.needs))
            if opens != nil { _ = put(sheet, afresh: true); go(to: sheet.span, high, isOpening: true, jump: jump || !isFirst) }
            soften(sheet, CGRect(x: x.to, y: top, width: w.to, height: high), again: opens != nil && !isFirst)
            if opensTo != nil { opensTo = high } else { h.go(high, jump: jump) }
            draw()
            return
        }
        // Behind the question the page has changed: it stands there anew before it can be seen.
        let isNews = under != nil && asking.isShown && new.plain != nil && under?.plain != new.plain, scrolls = columns.mapValues(\.scroll.x)
        under = nil
        let stack = new.sheet?.stack
        arrival.show(stack, holdFrom: stack == nil ? nil : new.holdFrom, in: place, at: now, jump: jump && !reducedMotion)
        guard let sheet = new.plain else {
            if old?.plain != nil {
                (opensTo, shrinks) = (nil, nil)
                if jump { h.go(0, jump: true) } else if closesFrom == nil { closesFrom = h.x; h.go(0) }
                // The lower edge covers the bar like the text.
                barComesAt = nil
                if jump { drop() }
            }
            let strip = place.black
            if h.x <= 0 || jump { sides(strip, jump: true) }
            holdBack = nil
            hold(0)
            draw()
            return
        }
        let isOpening = old?.plain == nil
        // From a small sheet to the whole hub its edges travel, and the lines stand at their new places at once.
        // Only Enter went down or up: the page is the same, and nothing of it is made anew, unless something on it is due by itself.
        let isSame = sheet.page != nil && panel.page != nil && old?.plain == sheet && !isOpening && !isNews && !jump && now < panel.next ?? .infinity
        let didMove = isSame ? false : put(sheet, afresh: isOpening || columns.isEmpty || jump || old?.plain?.isOwn != sheet.isOwn || isNews)
        if isNews {
            for (s, c) in columns { c.scroll = Spring(min(scrolls[s] ?? 0, c.column.reach)) }
            soften(sheet, CGRect(x: x.x, y: top, width: w.x, height: sheet.height), again: true)
        }
        if !go(to: sheet.span, sheet.height, isOpening: isOpening, jump: jump) {
            if opensTo != nil { opensTo = sheet.height } else if !jump, !ghosts.isEmpty, sheet.height < h.to {
                // Lines that leave are gone before their room is.
                shrinks = (to: Double(sheet.height), at: now + Design.Time.gone)
            } else { shrinks = nil; h.go(sheet.height, jump: jump) }
        }
        for b in columns[.right]?.blocks.values.map({ $0 }) ?? [] { b.hold(b.block?.key == new.lift?.block ? new.lift?.y : nil) }
        moveBar(new, isOpening: isOpening || isNews, didMove: didMove, jump: jump)
        // The dead time shows only when the bar came or moved by itself.
        saysAlpha.go(new.isDead ? 0 : 1, now, jump: jump || !(old?.isDead ?? false))
        if old?.holdFrom != nil, new.holdFrom == nil { holdBack = (holdPart(old!.holdFrom!), now) }
        draw()
    }

    /// Its sides travel there. Opening out of the strip, its height follows them by itself; else that is still to be done.
    @discardableResult private func go(to span: ClosedRange<CGFloat>, _ height: Double, isOpening: Bool, jump: Bool) -> Bool {
        let strip = place.black, isOut = isOpening && !jump
        if isOut {
            closesFrom = nil
            if h.x <= 0 { sides(strip, jump: true) }
            if h.x < Design.sill { h.go(Design.sill) }
            opensTo = height
        }
        sides(span, jump: jump)
        return isOut
    }

    private var stripY: CGFloat { ((place.band - Design.type(.page).line) / 2).rounded(.down) }

    /// Its columns, or the main page.
    private func put(_ sheet: Layout, afresh: Bool) -> Bool {
        if var page = sheet.page, let s = scene?.strip {
            drop()
            // What a question took away for a moment is counted as it was.
            if s.title + s.words != "" { page.strip = .init(words: s, y: stripY, camera: Double(place.camera.upperBound - place.camera.lowerBound) / 2) }
            panel.show(page, at: now)
        } else { panel.clear() }
        let host = sheet.page == nil ? body : panel.over, veil = asking.veil
        if veil.superlayer !== host { host.addSublayer(veil); veil.position = CGPoint(x: sheet.page == nil ? 0 : -panelAt, y: 0) }
        panel.behind = sheet.page == nil ? nil : (asking.picture, panelAt, place.band + Design.Panel.grown * Panel.after, 0)
        if sheet.page == nil { (asking.picture.mask, asking.picture.opacity) = (nil, 1) }
        return fill(sheet, afresh: afresh)
    }

    /// A picture of the page out of focus, where it is when it is at rest.
    private func soften(_ sheet: Layout, _ f: CGRect, again: Bool) {
        if sheet.page == nil { asking.soften(page(sheet), in: f, again: again) } else {
            asking.pale = panel.sight.behind
            asking.soften(panel.pictured, in: CGRect(x: panelAt, y: 0, width: Design.Panel.width, height: Design.Panel.height), from: CGPoint(x: panelAt, y: 0), again: again)
        }
    }

    /// The words of the page, for a picture of them.
    private func page(_ sheet: Layout) -> [CALayer] {
        for (side, c) in columns { c.draw(top: top + Design.Sheet.top, view: sheet.view, side) }
        for c in columns.values { for b in c.blocks.values { b.draw(); for p in b.pieces.values { p.draw(p.alpha.at(now)) } } }
        for c in columns.values { for l in c.all { l.displayIfNeeded() } }
        return Array(columns.values)
    }

    // MARK: strip

    private func showStrip(_ new: Scene, _ old: Scene?, _ jump: Bool) {
        let s = Design.Strip.self, was = old?.strip, asks = new.sheet?.question != nil, new = new.strip, line = Design.type(.page).line
        // What stood there goes with a question and comes back with the light.
        if asks { says.go(0, now, Design.Time.words, jump: jump || was == nil) } else {
            let face: Face = new.needs ? .pageName : .page, ink = new.isQuiet ? Ink.second : .ink, room = place.camera.lowerBound - s.toCamera - place.black.lowerBound - s.toEnd
            // The name gives way, never what is said of it.
            // Of a count the agents go first.
            let what = new.title.isEmpty && Type.width(new.rest, face) > room ? String(new.rest.prefix { $0 != "," }) : new.rest, ww = Type.width(what, face).rounded(.up)
            let name = Run(text: new.title, face: face, ink: ink, width: max(0, min(Type.width(new.title, face).rounded(.up), room - ww)), cut: .word), tw = new.title.isEmpty ? 0 : name.set.width
            let time = new.figure ?? "", behind = new.after.isEmpty ? "" : " " + new.after
            let f = [Run(text: time, face: .page, ink: new.ruler != nil ? .ink : .second, width: 100), Run(text: behind, face: .page, ink: .second, x: Type.width(time, .page), width: 100)].filter { !$0.text.isEmpty }
            title.show(Piece(key: "title", frame: .zero, runs: tw == 0 ? [] : [name]), Design.strip, CGSize(width: tw.rounded(.up), height: line))
            // As on the page only what differs changes: of "17 agents" the figures.
            words.tidy(now)
            words.show(Word(key: "words", group: "words", text: what, face: face, tone: new.isQuiet ? .strip : .one, x: place.black.lowerBound + s.toEnd + tw, y: stripY), at: now, changes: !jump && was != nil && says.at(now) == 1)
            // Its ink ends where that of the times below it does.
            let wide = (Type.width(time, .page) + Type.width(behind, .page)).rounded(.up), ends = behind.isEmpty ? Type.inkEnd(time, .page) : Type.width(time, .page) + Type.inkEnd(behind, .page)
            figure.show(Piece(key: "figure", frame: .zero, runs: f.map { r in var r = r; r.x += wide - ends; return r }), Design.strip, CGSize(width: wide + 1, height: line))
            (figureWide, stripMark.isHidden) = (wide, !new.needs)
            if let was, !jump, was.title != new.title || was.needs != new.needs, says.at(now) == 1 { swap = Fade(0); swap.go(1, now, Design.Time.words) }
            says.go(1, now, Design.Time.words, jump: jump || was == nil)
        }
        ruler.isHidden = new.ruler == nil
        if let part = new.ruler {
            ruler.position = CGPoint(x: Double(place.camera.lowerBound + place.camera.upperBound) / 2 - Double(Design.Ruler.ticks) * Design.Ruler.step / 2, y: place.band - Design.Ruler.up)
            ruler.show(part)
        }
        deep.go(new.ruler == nil ? 0 : Design.Ruler.deep, jump: jump || was == nil)
    }
    /// How wide the figure is.
    private var figureWide = 0.0
    /// How far it can be read: nothing of it while a question stands there.
    private var says = Fade(1)

    // MARK: the sheet's lines

    /// Puts a layout in place. What stays travels from where it was; what leaves is gone first; a block that grew uncovers its
    /// new lines with its lower edge. Returns whether anything moves.
    private func fill(_ sheet: Layout, afresh: Bool) -> Bool {
        var moves = false
        var gone = false
        if afresh { drop() }
        // First what leaves, so that everything else knows whether it has to wait.
        for side in Side.allCases {
            guard let c = columns[side] else { continue }
            let keys = Set(sheet[side].blocks.flatMap { b in b.pieces.map(\.key) })
            for b in c.blocks.values {
                for (key, p) in b.pieces where !keys.contains(key) {
                    b.pieces[key] = nil
                    if p.piece.isSays { p.removeFromSuperlayer(); continue }
                    // It fades where it is, in the column, so that a block that shrinks does not cut it.
                    let at = b.convert(p.position, to: c)
                    p.removeFromSuperlayer()
                    c.addSublayer(p)
                    p.position = at
                    ghosts.append((p, now))
                    gone = true
                }
            }
        }
        let wait = gone ? now + Design.Time.gone : now
        moves = gone
        for side in Side.allCases {
            let column = sheet[side]
            let c = columns[side] ?? ColumnLayer()
            if c.superlayer == nil { body.addSublayer(c); columns[side] = c }
            c.column = column
            c.scroll.go(min(c.scroll.to, column.reach), jump: afresh)
            for (key, b) in c.blocks where !column.blocks.contains(where: { $0.key == key }) { b.removeFromSuperlayer(); c.blocks[key] = nil }
            for block in column.blocks {
                let isNew = c.blocks[block.key] == nil
                let b = c.blocks[block.key] ?? BlockLayer()
                let was = isNew ? nil : (at: b.shown, height: b.block!.frame.height - b.clip.x)
                if isNew { c.addSublayer(b); c.blocks[block.key] = b }
                b.block = block
                if afresh { b.rest() } else {
                    b.waits = wait
                    b.clip = Spring(max(0, block.frame.height - (was?.height ?? 0)))
                    b.clip.go(0)
                    if let was { b.offset(x: 0, y: was.at.y - block.frame.minY) }
                    if !b.rests { moves = true }
                }
                for piece in block.pieces {
                    if let p = b.pieces[piece.key] {
                        // An answered row becomes a line: its words stand higher in that.
                        let sinks = (p.piece.runs.first?.y ?? 0) - (piece.runs.first?.y ?? 0)
                        let from = CGPoint(x: p.shown.x, y: p.shown.y + (was?.at.y ?? 0) + sinks), size = p.size
                        p.show(piece, look)
                        guard !afresh, !piece.isSays else { p.rest(); continue }
                        // A statement that becomes the lead grows out of its own first letter, on its baseline.
                        let s = size.flatMap { a in p.size.map { a.points / $0.points } } ?? 1
                        let rise = size.flatMap { a in p.size.map { a.baseline * p.scale.x - $0.baseline * s * p.scale.x } } ?? 0
                        p.travel(x: from.x - piece.frame.minX, y: from.y + rise - piece.frame.minY - b.shown.y, scale: s * p.scale.x)
                        if !p.rests { moves = true }
                    } else {
                        let p = piece.kind == .spinner ? SpinnerLayer() : PieceLayer()
                        p.contentsScale = place.scale
                        b.addSublayer(p)
                        b.pieces[piece.key] = p
                        p.show(piece, look)
                        (p as? SpinnerLayer)?.dress(look.second, reducedMotion: reducedMotion)
                        // New lines under the old ones are uncovered; others appear when the rest has arrived.
                        let isUncovered = afresh || piece.isSays || piece.frame.minY >= (was?.height ?? 0) - 0.5
                        p.alpha = Fade(isUncovered ? 1 : 0)
                        if !isUncovered { p.alpha.go(1, wait + Design.Time.arrive - 0.02) }
                    }
                }
            }
        }
        return moves
    }

    /// Takes the lines away.
    private func drop() {
        columns.values.forEach { $0.removeFromSuperlayer() }
        columns = [:]
        ghosts = []
        bar.removeFromSuperlayer()
        (barShows, barItem, barComesAt) = (false, nil, nil)
        barAlpha = Fade(0)
    }

    // MARK: bar

    /// One in the whole sheet. It glides only at full strength to a neighbouring row of the same thing; to another thing it is
    /// set down at once. After lines moved by themselves it goes out and comes back when they have arrived.
    private func moveBar(_ s: Scene, isOpening: Bool, didMove: Bool, jump: Bool) {
        guard let sheet = s.plain, let spot = sheet.spot(s.bar) else {
            if barShows { barFadedAt = now; barAlpha.go(0, now, jump: jump) }
            (barShows, barComesAt, barItem) = (false, nil, nil)
            return
        }
        let strength = s.isDead ? Design.deadBar : 1
        see(spot, in: sheet, jump: isOpening || jump)
        let isNeighbour = barShows && barItem == spot.stop.item && barAt.side == spot.side && (abs(barAt.y.x - spot.bar.maxY) <= 6 || abs(barAt.y.x + barAt.height.x - spot.bar.minY) <= 6 || barAt.y.to == spot.bar.minY)
        let stays = barItem == spot.stop.item && barAt.side == spot.side && barAt.y.to == spot.bar.minY
        let isCarried = s.lift?.block == spot.stop.item, ridesNow = isCarried || s.carries == spot.stop.item
        if barItem != spot.stop.item { barRides = false }
        if barShows || isCarried, ridesNow, barItem == spot.stop.item {
            // It is fixed to the block, and as large as the block while that hangs at the pointer.
            barRides = true
            put(spot, glides: false)
            if isCarried, let b = sheet[spot.side].blocks.first(where: { $0.key == spot.stop.item }) { barAt.height = Spring(b.frame.height + Design.Space.barHeight - Design.Space.line) }
            (barShows, barComesAt) = (true, nil)
            barAlpha.go(1, now, jump: true)
        } else if barShows, !didMove || stays {
            put(spot, glides: isNeighbour && !jump)
            barAlpha.go(strength, now, jump: jump)
        } else if jump || isOpening {
            put(spot, glides: false)
            barAlpha = Fade(strength)
            (barShows, barComesAt) = (true, nil)
        } else {
            if barShows { (barShows, barFadedAt, barRides) = (false, now, false); barAlpha.go(0, now) }
            barComesAt = max(didMove ? now + Design.Time.gone + Design.Time.arrive : now, barFadedAt + Design.Time.fade)
        }
        barItem = spot.stop.item
    }

    private var barBlock: BlockLayer? { barRides ? barItem.flatMap { columns[barAt.side]?.blocks[$0] } : nil }

    private func put(_ spot: Spot, glides: Bool) {
        if let c = columns[spot.side], bar.superlayer !== c { c.insertSublayer(bar, at: 0) }
        barAt.side = spot.side
        barAt.x.go(spot.bar.minX, jump: true)
        barAt.y.go(spot.bar.minY, jump: !glides)
        barAt.height.go(spot.bar.height, jump: !glides && !barRides)
        bar.bounds.size.width = spot.bar.width
    }

    /// Brings the bar into view, with all of its item if there is room.
    private func see(_ spot: Spot, in sheet: Layout, jump: Bool) {
        guard let c = columns[spot.side], c.column.reach > 0 else { return }
        let room = Design.Space.view, view = sheet.view
        var to = c.scroll.to
        for part in [spot.item, spot.bar.minY ... spot.bar.maxY] where part.upperBound - part.lowerBound < view - 2 * room {
            to = max(to, part.upperBound + room - view)
            to = min(to, part.lowerBound - room)
        }
        c.scroll.go(min(max(0, to), c.column.reach), jump: jump)
    }

    /// Wheel and fingers move the column at once.
    func scroll(_ side: Side, by d: CGFloat) {
        if scene?.sheet?.stack != nil { arrival.scroll(by: d, at: now); draw(); return }
        if scene?.sheet?.question != nil { asking.scroll(by: d); draw(); return }
        if panel.page != nil { return }
        guard let c = columns[side] else { return }
        c.scroll.go(min(max(0, c.scroll.x + d), c.column.reach), jump: true)
        draw()
    }
    /// By most of what can be seen, so that the eye finds the place again.
    func scroll(_ side: Side, isUp: Bool) {
        if scene?.sheet?.stack != nil { arrival.scroll(isUp: isUp, at: now); return }
        if scene?.sheet?.question != nil { asking.scroll(isUp: isUp); return }
        guard let c = columns[side], let view = scene?.sheet?.view else { return }
        c.scroll.go(min(max(0, c.scroll.to + (isUp ? -1 : 1) * (view - 2 * Design.Sheet.fade - Design.Space.line)), c.column.reach), jump: reducedMotion)
    }
    func scrollToEnd(_ side: Side, isTop: Bool) {
        guard let c = columns[side] else { return }
        c.scroll.go(isTop ? 0 : c.column.reach, jump: reducedMotion)
    }

    private func holdPart(_ from: Double) -> Double {
        let t = Design.Time.self
        return min(1, max(0, (now - from - t.holdFrom) / (t.hold - t.holdFrom)))
    }
    private func hold(_ part: Double) {
        let side = Design.Space.bar, w = bar.bounds.width - 2 * side
        holdLine.frame = CGRect(x: side, y: bar.bounds.height - 2 - Design.holdLine, width: max(0, w * part), height: Design.holdLine)
        holdLine.isHidden = part <= 0
    }

    // MARK: time

    /// Moves everything on to `time`. False when all rests.
    /// For tests: how many pictures there were.
    private(set) var pictures = 0
    @discardableResult func tick(_ time: Double) -> Bool {
        pictures += 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let moves = step(time)
        draw()
        return moves
    }

    @discardableResult private func step(_ time: Double) -> Bool {
        let d = min(0.05, max(0, time - now))
        now = max(now, time)
        middle.step(d); w.step(d); h.step(d); deep.step(d)
        // Let go early it is black again at once; released when long enough, the glass goes with the page.
        let wasHeld = grip.held, stays = page?.sheet != nil
        grip.step(d, now, falls: stays)
        if !stays, h.x <= 0.5 { grip = Grip() }
        let d_ = Design.Hold.self
        gives.go(stays && !reducedMotion ? d_.dent * Black.out(grip.held) + (grip.held >= 1 ? d_.dentArmed : 0) : 0, .press, jump: reducedMotion)
        gives.step(d, near: 0.02, slow: 0.1)
        // Opening: the shoulders spread, and on their way the sheet comes down, so its corner travels on a diagonal.
        if let to = opensTo, abs(x.x - x.to) <= max(2, abs(x.to - place.black.lowerBound) * Design.shoulders) { opensTo = nil; h.go(to, .open) }
        if let s = shrinks, now >= s.at { shrinks = nil; h.go(s.to) }
        // Closing is the mirror: the lower edge covers the text, then the shoulders go back.
        if let from = closesFrom, h.x <= from * Design.shouldersBack { closesFrom = nil; sides(place.black) }
        if h.x <= 0.5, page?.plain == nil { if !columns.isEmpty { drop() }; if panel.page != nil { panel.clear() } }
        barAt.y.step(d); barAt.height.step(d)
        if let t = barComesAt, now >= t, let s = page, let spot = s.plain?.spot(s.bar) {
            barComesAt = nil
            put(spot, glides: false)
            barShows = true
            barAlpha.go(s.isDead ? Design.deadBar : 1, now)
        }
        var moves = !middle.rests || !w.rests || !h.rests || !deep.rests || opensTo != nil || closesFrom != nil
            || !barAt.y.rests || !barAt.height.rests || shrinks != nil || barComesAt != nil || page?.holdFrom != nil && page?.plain != nil || holdBack != nil
            || grip.held != wasHeld || grip.isHeld && grip.held < 1 || !gives.rests
        if arrival.step(d, now) { moves = true }
        if asking.step(d, now) { moves = true }
        for f in [barAlpha, saysAlpha, swap] where !f.rests(now) { moves = true }
        for c in columns.values {
            c.scroll.step(d)
            if !c.scroll.rests { moves = true }
            for b in c.blocks.values {
                b.step(d, now)
                if !b.rests { moves = true }
                for p in b.pieces.values {
                    if now >= b.waits { p.step(min(d, now - b.waits)) }
                    if !p.rests || !p.alpha.rests(now) { moves = true }
                }
            }
        }
        ghosts.removeAll { g in
            let isGone = now >= g.from + Design.Time.gone
            if isGone { g.layer.removeFromSuperlayer() }
            return isGone
        }
        return moves || !ghosts.isEmpty
    }

    private func draw() {
        let height = max(0, h.x), isOut = height > 0.5, g = Design.Sheet.self
        let sheet = CGRect(x: x.x, y: top, width: max(0, w.x), height: height)
        let corner = min(g.corner, height / 2)
        for a in [shadow, edge, body] { a.isHidden = !isOut }
        if let s = page?.plain { paper.isHidden = look.paper == nil || s.isOwn }
        let hasPanel = panel.page != nil, grown = min(1, height / Design.Panel.grown)
        if hasPanel {
            for a in [shadow, edge, body, neck] as [CALayer] { a.isHidden = true }
            // It is the strip that grows: at first as wide and as round as that, and at its full form after a sixth of the way.
            panel.root.position = CGPoint(x: panelAt, y: 0)
            panel.covers = asking.covers
            panel.behind?.low = Double(max(asking.rest.maxY, pageFrame.maxY))
            (panel.gives, panel.thaws) = (gives.x, onGlaze != nil && !isPlain ? Black.ease(grip.held) * Black.part(height / 120) : 0)
            panel.draw(x.x - panelAt, x.x + w.x - panelAt, place.band + height, form: grown)
        } else { neck.isHidden = false }
        if isOut, !hasPanel {
            body.bounds = sheet
            body.position = CGPoint(x: sheet.midX, y: sheet.midY)
            body.cornerRadius = corner
            let thin = Design.hairline
            edge.frame = sheet.insetBy(dx: -thin, dy: -thin)
            edge.cornerRadius = corner + thin
            shadow.frame = sheet
            let box = CGRect(origin: .zero, size: sheet.size), path = CGPath(roundedRect: box, cornerWidth: corner, cornerHeight: corner, transform: nil)
            shadow.shadowPath = path
            if shadow.mask != nil {
                let p = CGMutablePath()
                p.addRect(box.insetBy(dx: -200, dy: -200))
                p.addPath(path)
                hole.path = p
            }
            ground.frame = sheet
            ground.locations = [0, NSNumber(value: min(1, Design.blackFor / height)), 1]
            topLight.frame = CGRect(x: sheet.minX, y: sheet.minY, width: sheet.width, height: 1)
            // Under the left column, thinning out across the gutter.
            let left = place.sheet.lowerBound, end = place.right.x
            paper.frame = CGRect(x: left, y: top, width: end - left, height: place.lowest)
            paper.locations = [NSNumber(value: 1 - g.gutter / (end - left)), 1]
        }
        if !hasPanel { onSheet?(isOut ? sheet : .zero, corner) }

        for (side, c) in columns { c.draw(top: top + g.top, view: page?.plain?.view ?? c.lastView, side); c.lastView = page?.plain?.view ?? c.lastView; c.opacity = Float(1 - asking.covers) }
        for c in columns.values { for b in c.blocks.values { b.draw(); for p in b.pieces.values {
            if case .field(true, _) = p.piece.kind, hidesField { p.draw(0) } else { p.draw(p.piece.isSays ? saysAlpha.at(now) : p.alpha.at(now)) }
        } } }
        for g in ghosts { g.layer.opacity = Float(max(0, 1 - (now - g.from) / Design.Time.gone)) }
        bar.bounds.size.height = barAt.height.x
        let under = barBlock, isLoose = under.map { $0.hangs || !$0.rests } ?? false
        bar.position = CGPoint(x: barAt.x.x + bar.bounds.width / 2, y: barAt.y.x + bar.bounds.height / 2 + (under?.away ?? 0))
        // Over the others, so nothing may shine through.
        bar.backgroundColor = (isLoose && under!.zPosition > 0 ? look.plate : look.bar).cgColor
        bar.zPosition = isLoose && under!.zPosition > 0 ? 0.5 : 0
        bar.opacity = Float(barAlpha.at(now))
        if let from = page?.holdFrom, page?.plain != nil { hold(holdPart(from)) } else if let b = holdBack {
            let part = b.from * (1 - (now - b.at) / Design.Time.holdBack)
            hold(part)
            if part <= 0 { holdBack = nil }
        }

        // The strip is the neck for as long as a sheet hangs under it. Where it meets the sheet it widens.
        let hasNeck = isOut && look.gap == 0, isBlend = hasNeck && look.topLight == nil
        let a = place.black.lowerBound, b = place.black.upperBound, shoulder = max(0, min(a - x.x, x.x + w.x - b) - corner)
        // The last of the body melts into the strip: its fillets turn into the strip's own round corners little by little.
        let round = Design.Strip.corner, body = isOut ? min(1, height / round) : 0.0
        let turn = !hasNeck ? -round : (isBlend ? min(g.fillet, Double(shoulder)) : 0) * body - round * (1 - body)
        neck.path = Self.strip(a, b, place.band + (!hasNeck ? deep.x : !isBlend ? 1 : height * max(0, -turn / round)), corner: max(0, -turn), fillet: max(0, turn))
        for a in [self.body, edge] { a.opacity = Float(body) }
        shadow.opacity = Float(body)
        arrival.thaws = onGlaze != nil
        arrival.draw(now)
        let glass = arrival.glaze ?? (hasPanel ? panel.glaze?.moved(by: panelAt) : nil)
        if glass != glaze { glaze = glass; onGlaze?(glass) }
        // The main page begins at the screen's edge.
        asking.draw(now, page: hasPanel ? CGRect(x: x.x, y: 0, width: max(0, w.x), height: isOut ? place.band + height : 0) : sheet, rest: pageFrame, low: hasPanel && isOut ? panel.drawn?.bottom ?? 0 : 0)
        panel.over.isHidden = !hasPanel || asking.veil.isHidden
        // Its words begin and end where those of what hangs under it do.
        let black = place.black, y = stripY, m = RowLayer.mark, first = black.lowerBound + Design.Strip.toEnd
        window.frame = CGRect(x: black.lowerBound, y: 0, width: black.upperBound - black.lowerBound, height: place.band)
        window.bounds.origin.x = black.lowerBound
        title.position = CGPoint(x: first, y: y)
        figure.position = CGPoint(x: black.upperBound - Design.Strip.toEnd - figureWide, y: y)
        stripMark.frame = CGRect(x: first + m.minX, y: y + m.minY, width: m.width, height: m.height)
        let read = Float(says.at(now)), seen = read * Float(swap.at(now))
        (words.opacity, title.opacity, figure.opacity, stripMark.opacity) = (read, seen, read, seen)
        ruler.opacity = read
        // It stays while the page is open, whose own words stand beside it.
    }

    /// Black hardware: round corners below, and small ears where it leaves the screen's edge. As a neck it has fillets instead.
    private static func strip(_ l: CGFloat, _ r: CGFloat, _ h: CGFloat, corner: CGFloat, fillet: CGFloat) -> CGPath {
        let p = CGMutablePath(), e = Design.Strip.ear
        p.move(to: CGPoint(x: l - e, y: 0))
        p.addLine(to: CGPoint(x: r + e, y: 0))
        p.addArc(tangent1End: CGPoint(x: r, y: 0), tangent2End: CGPoint(x: r, y: e), radius: e)
        if fillet > 0 {
            p.addArc(tangent1End: CGPoint(x: r, y: h), tangent2End: CGPoint(x: r + fillet, y: h), radius: fillet)
            p.addLine(to: CGPoint(x: l - fillet, y: h))
            p.addArc(tangent1End: CGPoint(x: l, y: h), tangent2End: CGPoint(x: l, y: h - fillet), radius: fillet)
        } else {
            p.addArc(tangent1End: CGPoint(x: r, y: h), tangent2End: CGPoint(x: l, y: h), radius: corner)
            p.addArc(tangent1End: CGPoint(x: l, y: h), tangent2End: CGPoint(x: l, y: 0), radius: corner)
        }
        p.addArc(tangent1End: CGPoint(x: l, y: 0), tangent2End: CGPoint(x: l - e, y: 0), radius: e)
        p.closeSubpath()
        return p
    }

    // MARK: where things are going, for the pointer

    /// How bright the words of the closed line are. For tests.
    var stripLit: Double { Double(window.opacity) }

    /// The black under the camera as it is now, for the edge that answers the pointer (Swell.swift).
    var black: Swell.Body {
        Swell.Body(left: place.origin + place.black.lowerBound, right: place.origin + place.black.upperBound, bottom: place.band + deep.x, corner: Design.Strip.corner, ear: Design.Strip.ear)
    }
    var stripEnds: ClosedRange<CGFloat> { CGFloat(place.black.lowerBound) ... CGFloat(place.black.upperBound) }
    var sheetFrame: CGRect? {
        if scene?.sheet?.question != nil { return pageFrame }
        return scene?.sheet?.stack != nil ? arrival.frame : scene?.sheet.map { CGRect(x: $0.span.lowerBound, y: top, width: $0.span.upperBound - $0.span.lowerBound, height: $0.height) }
    }
    /// Of the open page behind a question.
    var pageFrame: CGRect { CGRect(x: x.to, y: top, width: w.to, height: opensTo ?? h.to) }
    /// Where the words of the field in use stand right now. In the app a real text field lies there, and the stage leaves its
    /// own drawing of them away.
    var fieldFrame: CGRect? {
        if scene?.sheet?.stack != nil { return arrival.fieldFrame }
        if scene?.sheet?.question != nil { return asking.fieldFrame }
        guard let sheet = scene?.sheet else { return nil }
        for (side, c) in columns { for b in c.blocks.values { for p in b.pieces.values {
            guard case .field(true, _) = p.piece.kind, let r = p.piece.runs.first else { continue }
            return CGRect(x: sheet[side].x + p.shown.x + r.x, y: top + Design.Sheet.top - c.scroll.x + b.shown.y + p.shown.y + r.y, width: r.width, height: p.piece.frame.height - Design.Space.row + Design.Space.line)
        } } }
        return nil
    }
    /// Words that are written on the black are as small as the others there.
    var fieldFace: Face { scene?.sheet?.stack != nil || scene?.sheet?.question != nil ? .page : .text }
    var fieldLook: Design.Look { scene?.sheet?.stack != nil ? arrival.look : scene?.sheet?.question != nil ? asking.look : look }
    var hidesField = false { didSet { (arrival.hidesField, asking.hidesField) = (hidesField, hidesField) } }
    /// A sheet is still to be seen, also on its way back.
    /// How far down anything of it reaches, or will in a moment.
    var deepest: Double { max(top + max(h.x, h.to, opensTo ?? 0), arrival.isShown ? max(arrival.moving.height, arrival.moving.target, Double(arrival.frame?.maxY ?? 0)) : 0) }
    var hasSheet: Bool { scene?.sheet != nil || h.x > 0 || arrival.isShown || asking.isShown }

    // MARK: for tests and pictures

    struct Moment: Equatable { var sheet: CGRect, strip: ClosedRange<Double>, bar: CGRect, barAlpha: Double, first: Double, says: Double }
    var moment: Moment {
        Moment(sheet: CGRect(x: x.x, y: top, width: w.x, height: h.x), strip: Double(place.black.lowerBound) ... Double(place.black.upperBound),
               bar: CGRect(x: barAt.x.x, y: barAt.y.x + (barBlock?.away ?? 0) - (columns[barAt.side]?.scroll.x ?? 0), width: bar.bounds.width, height: bar.bounds.height), barAlpha: barAlpha.at(now), first: title.position.x, says: says.at(now))
    }
    /// Where the lines are now, from the sheet's first line.
    var linesNow: [String: (at: CGPoint, scale: Double, alpha: Double)] {
        var out: [String: (at: CGPoint, scale: Double, alpha: Double)] = [:]
        for c in columns.values { for b in c.blocks.values { for (k, p) in b.pieces { out[k] = (CGPoint(x: p.shown.x, y: p.shown.y + b.shown.y - c.scroll.x), p.scale.x, p.alpha.at(now)) } } }
        return out
    }
    var stripRuns: [(Run, CGPoint)] {
        let w = words.word, said = Run(text: w.text, face: w.face, ink: w.tone.isWhite ? .ink : .second, width: 400)
        return [title, figure].flatMap { l in l.piece.runs.map { ($0, l.position) } } + (w.text.isEmpty ? [] : [(said, CGPoint(x: w.x, y: w.y))])
    }
    func scrolled(_ side: Side) -> CGFloat { columns[side]?.scroll.x ?? 0 }
    /// What of a column can be read: not what is cut off or fades at an end.
    func sight(_ side: Side) -> ClosedRange<CGFloat>? {
        // On the panel a command stands there whole or cannot be allowed.
        if scene?.sheet?.page != nil { return -1e6 ... 1e6 }
        guard let c = columns[side], let view = page?.plain?.view else { return nil }
        let from = c.scroll.x, to = from + view, fade = Design.Sheet.fade
        let low = from > 1 ? from + fade : from, high = from + 1 < c.column.reach ? to - fade : to
        return low ... max(low, high)
    }
}
