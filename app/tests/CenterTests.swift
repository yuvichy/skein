import AppKit
import HubCore

// "Always center it": whatever is drawn reaches as far to the left of the camera as to the right, at rest and at every moment of a movement. Measured
// on the picture, on a screen of every kind.

private typealias S = Scenes
private typealias A = Design.Arrive

/// What a camera sees over white, on a screen of any size.
@MainActor private final class Gaze {
    let m: Model, camera: Camera, screen: ScreenFacts
    var middle: Double { Double(m.place.camera.lowerBound + m.place.camera.upperBound) / 2 }
    init(_ m: Model, _ screen: ScreenFacts, ground: NSColor = .white, hidesWords: Bool = true, high: CGFloat? = nil) {
        (self.m, self.screen) = (m, screen)
        let c = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.setFillColor(ground.cgColor); c.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        camera = Camera(size: CGSize(width: screen.frame.width, height: high ?? screen.frame.height), scale: screen.scale, backdrop: c.makeImage()!)!
        camera.look(at: m.stage)
        // On its way the edge runs over the words, which are as bright as the ground.
        m.stage.panel.hidesWords = hidesWords
    }
    /// The brightest point in the last two points of the black above its lower edge, and below that edge as far as anything could reach.
    func light() -> (inside: Int, below: Int, low: Double) {
        let scale = Double(screen.scale), at = Double(m.place.origin) + m.stage.panelAt
        guard let b = m.stage.panel.drawn, b.bottom > 50 else { return (0, 0, 0) }
        let low = b.bottom
        guard let image = camera.shoot(CGRect(origin: .zero, size: screen.frame.size)) else { return (255, 255, low) }
        let data = image.dataProvider!.data! as Data, long = image.bytesPerRow, x = Int((at + b.left + 48) * scale) ..< Int((at + b.right - 48) * scale)
        // Under a held Enter the edge bends up in the middle: every column has its own edge then.
        let gives = m.stage.panel.gives, edges = x.map { gives > 0.02 ? edge(b.outline, (Double($0) + 0.5) / scale - at, low, gives) : low }
        func most(_ rows: (Double) -> (Double, Double)) -> Int {
            var out = 0
            for (i, e) in zip(x, edges) {
                let (from, to) = rows(e)
                for y in Int((from * scale).rounded(.up)) ..< min(image.height, Int(to * scale)) { out = max(out, Int(data[data.startIndex + y * long + i * 4 + 1])) }
            }
            return out
        }
        // The edge itself has a thin line of light, as wide as a pixel; at the round corners it rises.
        return (most { ($0 - 2.5, $0 - 0.75) }, most { ($0 + 0.75, low + 60) }, low)
    }
    /// How low the black reaches at `x`.
    private func edge(_ p: CGPath, _ x: Double, _ low: Double, _ gives: Double) -> Double {
        var (a, b) = (low - 2 * gives - 1, low + 1)
        for _ in 0 ..< 7 { let y = (a + b) / 2; if p.contains(CGPoint(x: x, y: y)) { a = y } else { b = y } }
        return (a + b) / 2
    }
    /// What `light` says when something bright lies `over` the edge at this place of the panel's width, from 0 to 1; under the edge if it is below 0.
    func light(with over: Double, at part: Double) -> (inside: Int, below: Int, low: Double) {
        let b = m.stage.panel.drawn!, x = b.left + (b.right - b.left) * part, spot = CALayer()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        (spot.backgroundColor, spot.zPosition, spot.frame) = (.white, 100, CGRect(x: x - 4, y: edge(b.outline, x, b.bottom, m.stage.panel.gives) - over - 0.5, width: 8, height: 1))
        m.stage.panel.root.addSublayer(spot)
        CATransaction.commit()
        defer { spot.removeFromSuperlayer() }
        return light()
    }
    /// The sheet as it is now, down to `low`, with some room at its sides.
    func picture(to low: Double) -> Shot {
        let f = CGRect(x: ((Double(m.place.origin) + m.stage.panelAt) - 20).rounded(.down), y: 0, width: 920, height: min(Double(camera.size.height), low + 20).rounded())
        return Shot(camera.shoot(f)!, Double(screen.scale), Double(m.place.origin) - Double(f.minX))
    }
    /// How far the middle of the black lies from the camera's, at its worst height, and how low the black reaches.
    func off() -> (Double, low: Double) {
        let image = camera.shoot(CGRect(origin: .zero, size: screen.frame.size))!, data = image.dataProvider!.data! as Data, long = image.bytesPerRow, scale = Double(screen.scale)
        var worst = 0.0, low = 0.0
        for y in stride(from: 1.0, to: Double(screen.frame.height) - 1, by: 4) {
            let row = data.startIndex + Int(y * scale) * long
            func light(_ i: Int) -> Double { Double(data[row + i * 4 + 1]) }
            var a = 0, b = image.width - 1
            while a < image.width, light(a) >= 100 { a += 1 }
            while b > a, light(b) >= 100 { b -= 1 }
            guard a < b, a > 0, b < image.width - 1 else { break }
            low = y
            // Under the round corners the edge lies almost flat, and nothing says how far it reaches.
            guard light(a - 1) - light(a) > 60, light(b + 1) - light(b) > 60 else { continue }
            // Finer than a pixel: how far between the last light one and the first dark one the edge lies.
            let left = Double(a) - (100 - light(a)) / (light(a - 1) - light(a)), right = Double(b) + (100 - light(b)) / (light(b + 1) - light(b))
            let its = (left + right + 1) / 2 / scale - Double(m.place.origin) - middle
            if abs(its) > abs(worst) { worst = its }
        }
        return (worst, low)
    }
}

private let monitor = ScreenFacts(frame: CGRect(x: -200, y: 300, width: 1920, height: 1080), visible: CGRect(x: -200, y: 300, width: 1920, height: 1055), top: 0, left: nil, right: nil, scale: 1)

private struct Shot {
    let data: CFData, bytes: UnsafePointer<UInt8>, long: Int, scale: Double, origin: Double
    init(_ i: CGImage, _ scale: Double, _ origin: Double) { data = i.dataProvider!.data!; (bytes, long, self.scale, self.origin) = (CFDataGetBytePtr(data), i.bytesPerRow, scale, origin) }
    func light(_ x: Int, _ y: Int) -> Int { Int(bytes[y * long + x * 4 + 1]) }
    private func columns(_ x: ClosedRange<Double>) -> Range<Int> { Int((origin + x.lowerBound) * scale) ..< Int((origin + x.upperBound) * scale) }
    func most(_ x: ClosedRange<Double>, _ y: Int) -> Int {
        let r = columns(x), row = bytes + y * long
        var out: UInt8 = 0, i = r.lowerBound * 4 + 1
        while i < r.upperBound * 4 { if row[i] > out { out = row[i] }; i += 4 }
        return Int(out)
    }
    /// The largest difference to another picture, down to `low`. Nothing in it is sharp, so every other point is enough.
    func change(_ o: Shot, _ x: ClosedRange<Double>, to low: Double) -> Int {
        let r = columns(x), end = max(0, Int(low * scale))
        var out = 0, y = 0
        while y < end {
            let a = bytes + y * long, b = o.bytes + y * long
            var i = r.lowerBound * 4 + 1
            while i < r.upperBound * 4 { let d = Int(a[i]) - Int(b[i]); if d > out { out = d } else if -d > out { out = -d }; i += 8 }
            y += 2
        }
        return out
    }
}
/// Ten moments of a movement. How many different heights it had.
@MainActor private func moves(_ s: Gaze, _ what: String, from: Double, for long: Double) -> Int {
    var lows: Set<Double> = []
    for i in 1 ... 10 {
        s.m.run(to: from + long * Double(i) / 10)
        let (off, low) = s.off()
        lows.insert(low)
        check(abs(off) <= 0.06, "\(what), moment \(i): \(off) beside the camera")
    }
    return lows.count
}

/// Light words on black, at four pixels a point, measured by their ink. All in points of the screen.
@MainActor private struct Inked {
    let data: Data, long: Int, wide: Int, high: Int, scale = 4.0, m: Model
    init(_ name: String, at t: Double? = nil) {
        m = Render.model(name, material: .blend, scale: 4)!
        if let t { m.run(to: t) } else { m.run(to: m.lastRun + 4) }
        let g = Gaze(m, { var s = Render.macBook; s.scale = 4; return s }()); m.stage.panel.hidesWords = false
        let i = g.camera.shoot(CGRect(origin: .zero, size: g.screen.frame.size))!
        (data, long, wide, high) = (i.dataProvider!.data! as Data, i.bytesPerRow, i.width, i.height)
    }
    func light(_ x: Int, _ y: Int) -> Int { Int(data[data.startIndex + y * long + x * 4 + 1]) }
    var origin: Double { Double(m.place.origin) }
    var left: Double { origin + Double(m.place.black.lowerBound) }
    var right: Double { origin + Double(m.place.black.upperBound) }
    /// The lower edge of the black, in the middle: under it all is white.
    func edge() -> Double {
        let x = Int((left + right) / 2 * scale)
        for y in 0 ..< high - 60 where (0 ..< 60).allSatisfy({ n in light(x, y + n) > 60 }) { return Double(y) / scale }
        return 0
    }
    /// The ink between these two heights and sides: left, right, top, bottom.
    func ink(_ x: ClosedRange<Double>, _ y: ClosedRange<Double>) -> CGRect? {
        var a = Int.max, b = -1, c = Int.max, d = -1
        let rows = Int(y.lowerBound * scale) ..< Int(y.upperBound * scale), columns = Int(x.lowerBound * scale) ..< Int(x.upperBound * scale)
        for j in rows { for i in columns where light(i, j) > 75 { a = min(a, i); b = max(b, i); c = min(c, j); d = max(d, j) } }
        return b < 0 ? nil : CGRect(x: Double(a) / scale, y: Double(c) / scale, width: Double(b + 1 - a) / scale, height: Double(d + 1 - c) / scale)
    }
}

@MainActor private func softEdges() {
    let screen = Render.macBook, dark = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1), deep = 24.0, frame = 1.0 / 120
    /// How far a row over the edge is brighter than a white letter may be there.
    @MainActor func over(_ s: Shot, _ x: ClosedRange<Double>, edge: Double, from: Double = 1.5, top: Double = 0) -> (by: Int, at: Double) {
        var out = (by: -255, at: 0.0)
        for y in Int((max(top, edge - deep) * s.scale).rounded(.up)) ..< Int((edge - from) * s.scale) {
            let at = edge - (Double(y) + 0.5) / s.scale, more = s.most(x, y) - Int(255 * Black.ease(at / deep))
            if more > out.by { out = (more, at) }
        }
        return out
    }
    for (name, asks) in [("question", S.askFour), ("long", S.askLong), ("permission", S.makes), ("form", S.askForm)] {
        // What lies behind is the same page for all of them; the long one is the highest.
        for hidesText in name == "question" || name == "long" ? [false, true] : [false] {
            let m = Render.model("closed-quiet", material: .blend, screen: screen, isOld: false)!, g = Gaze(m, screen, ground: dark, hidesWords: false, high: 460)
            m.run(to: 1); m.canShow = true
            var worst = (by: -255, at: 0.0, when: ""), jump = (by: 0, when: ""), last: (Shot, CGRect)?, heights: Set<Double> = [], bends = 0.0
            for (way, from) in [("opens", 1.0), ("closes", 4.0)] {
                var isOver = false
                if way == "opens" { (m.state, m.asks) = (S.state(chats: [S.chat(S.question, asks: asks)]), [asks]); m.send(.time, at: from) } else {
                    // By his own answer, or because it was given elsewhere.
                    if name == "question" { m.send(.keys, at: from - 0.5); m.send(.key(.press), at: from)
                        // While Enter is held the black grows downwards: what lies behind is as dark down there.
                        for i in 1 ... 7 {
                            m.run(to: from + Double(i) / 10)
                            guard !hidesText, let b = m.stage.panel.drawn else { continue }
                            let x = m.stage.panelAt, gives = m.stage.panel.gives, w = over(g.picture(to: b.bottom), x + b.left + 36...x + b.right - 36, edge: b.bottom, from: gives + 1.5)
                            if w.by > worst.by { worst = (w.by, w.at, "held \(i), edge \(b.bottom)") }
                        }
                        m.send(.release, at: from + 0.7)
                    }
                    m.asks = []; m.state = S.state(chats: [S.working]); m.refresh(at: from + 0.7)
                }
                last = nil
                var before = 0.0, rests = 0
                for i in 1 ... 400 where !isOver {
                    m.run(to: from + (way == "closes" ? 0.7 : 0) + Double(i) * frame)
                    // It stands: before it closes, what was answered is shown for a moment.
                    let low = m.stage.panel.drawn?.bottom ?? 0
                    (rests, before) = (abs(low - before) < 0.02 ? rests + 1 : 0, low)
                    if rests > 24 { if way == "opens", low > 60 { break }; continue }
                    guard let b = m.stage.panel.drawn, m.stage.panel.page != nil else { if last != nil, let p = last { let s = g.picture(to: Double(p.1.maxY)), c = s.change(p.0, Double(p.1.minX)...Double(p.1.maxX), to: Double(p.1.maxY)); if hidesText, c > jump.by { jump = (c, "\(way) \(i), at the end") } }; isOver = way == "closes"; continue }
                    let at = m.stage.panelAt
                    heights.insert(b.bottom)
                    // Clear of the round corners, which have their thin line of light. Alone, without the words on it and beside the camera, or as it is.
                    if hidesText { for l in m.stage.root.sublayers ?? [] where l !== m.stage.panel.root { l.isHidden = true } }
                    // After a held Enter the edge still bends up by `gives` in its middle, with its thin line of light: that is no word and nothing that lies
                    // behind, so it is looked at from there on. What stands beside the bend is seen by "no word is ever outside the black".
                    let gives = m.stage.panel.gives; bends = max(bends, gives)
                    let s = g.picture(to: b.bottom), f = CGRect(x: at + b.left + 36, y: 0, width: b.right - b.left - 72, height: b.bottom - gives - 1.5)
                    if hidesText {
                        if let l = last { let c = s.change(l.0, Double(max(f.minX, l.1.minX))...Double(min(f.maxX, l.1.maxX)), to: Double(min(f.maxY, l.1.maxY))); if c > jump.by { jump = (c, "\(way) \(i), edge \(b.bottom)") } }
                        last = (s, f)
                    } else if b.bottom > 40 {
                        // The words of the closed line stand in their place, and are lit when the edge comes back to them.
                        let w = over(s, Double(f.minX)...Double(f.maxX), edge: b.bottom, from: gives + 1.5, top: 27)
                        if w.by > worst.by { worst = (w.by, w.at, "\(way) \(i), edge \(b.bottom)") }
                    }
                }
            }
            check(heights.count > 60 && worst.by <= 12, "\(name): \(heights.count) heights, \(worst.by) too bright \(worst.at) over the edge, \(worst.when)")
            check(name == "question" ? bends > 3 && bends < 4 : bends == 0, "\(name) bends by \(bends)")
            check(jump.by <= 12, "\(name): what lies behind changes by \(jump.by) at once, \(jump.when)")
        }
    }
    // A reply: its own words end where its foot begins, and that place moves with the edge.
    for name in ["arrive-line", "arrive-three", "arrive-tall"] {
        let m = Render.model("closed-quiet", material: .blend, screen: screen, isOld: false)!, g = Gaze(m, screen, ground: dark, high: 720), a = m.stage.arrival
        m.canShow = true; m.startsFresh(); m.refresh(at: 0)
        var worst = (by: -255, at: 0.0, when: ""), heights: Set<Double> = []
        var c = name == "arrive-tall" ? S.saga : S.scout; c.opens = Opens(now: true, because: "", at: S.clock.now + 1)
        let others: [Chat] = name == "arrive-three" ? [S.panes, S.maps].map { var o = $0; o.opens = Opens(now: true, because: "", at: S.clock.now + 2); return o } : []
        m.state = S.state(chats: [S.working, c] + others); m.refresh(at: 0.1); m.changed?()
        for (way, from) in [("comes", 0.1), ("opens", 2.0), ("goes", 5.0)] {
            if way == "opens" { S.point(m, 0, at: from, for: 0) }
            if way == "goes" { m.state = S.state(chats: [S.working]); m.hush(true, at: from) }
            for i in 1 ... 110 {
                m.run(to: from + Double(i) * frame)
                guard !a.moving.isEmpty else { continue }
                let (rows, low) = a.moving.rows, s = g.picture(to: a.moving.low), left = Double(m.place.black.lowerBound) + 14, right = Double(m.place.black.upperBound) - 14, x = left...right
                heights.insert(low)
                @MainActor func look(_ edge: Double, _ from: Double, _ top: Double, _ what: String) {
                    guard edge - from - max(44, top) > 2 else { return }
                    let w = over(s, x, edge: edge, from: from, top: max(44, top)); if w.by > worst.by { worst = (w.by, w.at, "\(way) \(i), \(what) \(edge)") }
                }
                // On its way back the edge bends by up to four points, with its thin line of light. As far from where it rests as the words need to keep clear of it.
                if a.moving.low - low > 6 { look(low, 6, 0, "the black's edge") }
                for r in rows {
                    let full = a.moving.lines.first { $0.key == r.key }!.full, end = r.y + r.height
                    if r.height < A.line, end < low - 6 { look(min(end, low), 0, r.y, "a line's edge") }
                    // Its first line is there already.
                    if r.open > 0, full - r.scroll - (r.height - 4) > 3, end < low - 6 { look(end, 0, r.y + A.line + 1, "a reply's edge") }
                }
            }
        }
        check(heights.count > 40 && worst.by <= 12, "\(name): \(worst.by) too bright \(worst.at) over the edge, \(worst.when)")
    }
}

@MainActor let centerTests: [Test] = [
    ("measures: the room under what came, one edge at the right, the mark, and the dashes of a list", {
        let side = Design.Strip.toEnd
        // The last line stands 16 over the edge, by the feet of its letters: of the last one, the "g" in "4m ago" reaches lower.
        for name in ["arrive-line", "arrive-three"] {
            let p = Inked(name), end = p.edge(), last = p.ink(p.right - 20 ... p.right - 12, end - 26 ... end - 9)!
            near(end - last.maxY, 16, 0.6)
            // Its time ends where "Week 59%" does, whatever the last letter is.
            var ends: [Double] = []
            for y in stride(from: end - 28, through: 34, by: -20) { if let i = p.ink(p.right - 34 ... p.right - 12, y ... y + 20) { ends.append(i.maxX) } }
            ends.append(p.ink(p.right - 60 ... p.right - 8, 8 ... 28)!.maxX)
            check(ends.count == (name == "arrive-line" ? 2 : 4), "\(ends)"); check(ends.allSatisfy { abs($0 - (p.right - side)) <= 0.3 }, "\(ends) and not \(p.right - side)")
        }
        // "Open Claude" under a whole reply: as high over the edge as on the main page, and at the same right edge.
        for name in ["arrive-open", "arrive-tall"] {
            let p = Inked(name), end = p.edge(), foot = p.ink(p.right - 48 ... p.right - 8, end - 40 ... end - 8)!
            near(end - foot.maxY, Design.Panel.height - Design.Panel.open - 12, 0.6); near(foot.maxX, p.right - side, 0.3)
        }
        let page = Inked("history-12"), low = page.edge(), x = page.origin + page.m.stage.panelAt + Design.Panel.width
        near(low - page.ink(x - 56 ... x - 14, low - 34 ... low - 14)!.maxY, Design.Panel.height - Design.Panel.open - 12, 0.6)
        // What needs the user: the white line keeps 6 from the black's edge.
        let p = Inked("closed-one"), mark = p.ink(p.left + 2 ... p.left + 11, 12 ... 18)
        near(mark.map { Double($0.minX) } ?? 0, p.left + 6, 0.3)
        // Dashes, numbers and text begin on one line.
        let list = Passage(name: "Kiln", text: "Words\n\n- First\n- Second\n\n1. One\n2. Two", width: 412).all
        check(list.strokes.count == 2 && list.strokes.allSatisfy { abs($0.frame.minX - 0.4) < 0.01 }, "\(list.strokes)")
        let marks = list.lines.filter { $0.width < 12 }; check(marks.count == 2 && marks.allSatisfy { $0.at.x == 0 })
    }),
    ("centred: closed, opening, open, closing, and what comes by itself, on every screen", {
        for (kind, screen) in [("1512", Render.macBook), ("1280", Render.macBook(1280, 832)), ("1920", Render.macBook(1920, 1200)), ("no notch", monitor)] {
            // The camera is where the screen says, and its middle elsewhere.
            let p = Place(screen), real = screen.notch.map { Double($0.lowerBound + $0.upperBound) / 2 } ?? Double(screen.frame.width) / 2
            near(Double(p.onScreen(CGRect(x: p.camera.lowerBound, y: 0, width: p.camera.upperBound - p.camera.lowerBound, height: 1)).midX - screen.frame.minX), real, 0.01)
            for name in ["closed-working", "closed-quiet", "closed-one", "count", "count-later"] {
                let s = Gaze(Render.model(name, material: .blend, screen: screen, scale: Double(screen.scale))!, screen)
                s.m.run(to: 3)
                let (off, low) = s.off()
                check(abs(off) <= 0.06 && low > 20, "\(name) on \(kind): \(off) beside the camera")
            }
            for isStill in [false, true] {
                // The page opens and closes: full, with chats that need the user, and with nothing to show.
                for (what, state) in [("full", Scenes.history(12)), ("needs", Scenes.mixed), ("first", Scenes.untouched)] {
                    let page = Gaze(Render.model("closed-quiet", material: .blend, screen: screen, isStill: isStill, scale: Double(screen.scale))!, screen)
                    page.m.state = state; page.m.send(.time, at: 1); page.m.run(to: 2)
                    let shut = page.off()
                    check(abs(shut.0) <= 0.06 && shut.low > 20 && shut.low < 60, "closed, \(what) on \(kind): \(shut.0) beside the camera, \(shut.low) high")
                    page.m.send(.shortcut, at: 2)
                    let up = moves(page, "page opens, \(what) on \(kind)", from: 2, for: 0.6)
                    page.m.run(to: 4)
                    let open = page.off()
                    check(abs(open.0) <= 0.06 && open.low > 300, "page open, \(what) on \(kind): \(open.0) beside the camera, \(open.low) high")
                    page.m.send(.shortcut, at: 4)
                    let down = moves(page, "page closes, \(what) on \(kind)", from: 4, for: 0.6)
                    check(isStill || up > 3 && down > 3, "\(up) and \(down) heights, \(what) on \(kind)")
                }
                // Lines come, one is opened, and a question comes and goes.
                for name in ["arrive-three", "arrive-open", "arrive-tall", "ask-coming", "ask-four-over", "ask-form", "ask-gone", "ask-huge"] {
                    let s = Gaze(Render.model(name, material: .blend, screen: screen, isStill: isStill, scale: Double(screen.scale))!, screen), from = s.m.lastRun
                    _ = moves(s, "\(name) on \(kind)", from: from, for: 0.8)
                    s.m.run(to: from + 4)
                    let (off, low) = s.off()
                    check(abs(off) <= 0.06 && low > 20, "\(name) at rest on \(kind): \(off) beside the camera")
                }
            }
        }
    }),
    ("no word is ever outside the black: a question is gone before the edge passes it, however it goes, and comes behind the edge", {
        let screen = Render.macBook
        for name in ["own-allowed", "ask-gone", "ask-two", "ask-long", "ask-form", "ask-perm3"] {
            for way in name.hasPrefix("own") || name == "ask-gone" ? [""] : ["answered", "film"] {
                let s = Gaze(Render.model(name, material: .blend, screen: screen, scale: 2)!, screen, ground: NSColor(srgbRed: 0.2, green: 0.2, blue: 0.2, alpha: 1), hidesWords: false), rests = way.isEmpty ? 0 : 2.0, from = s.m.lastRun + rests
                s.m.run(to: from)
                // What would stand on the bent edge or right under it is seen, in the middle of the bend and beside it.
                if name == "ask-gone" { for part in [0.5, 0.35, 0.1] { let (a, b) = (s.light(with: 1.5, at: part), s.light(with: -1.5, at: part)); check(a.inside > 200 && a.below <= 52 && b.below > 200 && b.inside < 48, "at \(part): \(a) \(b)") } }
                if way == "answered" { s.m.asks = []; s.m.state = S.state(chats: [S.working]); s.m.refresh(at: from) }
                if way == "film" { s.m.hush(true, at: from) }
                // The page behind it is out of focus, never brighter than 40 there, and cut by the black's outline.
                var inside = 0, below = 0, lows: Set<Double> = [], gives = 0.0
                for i in 0 ... 60 {
                    s.m.run(to: from + Double(i) / 60)
                    let l = s.light(); if l.low > 0 { lows.insert(l.low) }
                    gives = max(gives, s.m.stage.panel.gives)
                    (inside, below) = (max(inside, l.inside), max(below, l.below))
                }
                check(lows.count > 3 && inside < 48 && below <= 52, "\(name), \(way): \(inside) in the last two points, \(below) below, \(lows.count) heights")
                // The edge bends only under a held Enter, and never because a question goes.
                if name != "ask-gone" { same(gives, 0) } else { check(gives > 3, "\(gives)") }
            }
        }
    }),
    ("what stands at a moving edge comes out of the dark over the same 24 points on every sheet, and what lies blurred behind goes with it", softEdges),
    ("closed line: its words stay in their place, at every moment while the page opens and shuts, and the page writes beside them", {
        for (used, isStill) in [(5.0, false), (59, false), (100, false), (59, true)] {
            let place = Place(Render.macBook), stage = Stage(place: place, material: .blend)
            stage.reducedMotion = isStill
            let p = PageInput(now: 1000, done: 1, limit: .init(name: "Week", used: used, then: "gone by 5 AM"),
                              chats: ["a", "b"].map { .init(id: $0, name: "Garden \($0)", rounds: [.init(from: 800, to: nil)], kids: [.init(id: "k", name: "Reads", time: .init(from: 900, to: nil))]) })
            var rows = Rows(); rows.look(p, spreads: true) { _ in 1 }
            let shut = Scene(strip: Lines.strip(p), sheet: nil, bar: nil), open = Scene(strip: Lines.strip(p), sheet: Layout(p, rows: rows, [:], bar: nil, at: place), bar: nil)
            stage.show(shut, at: 1, jump: true); stage.tick(1)
            @MainActor func seen() -> [String] { stage.stripRuns.map { "\($0.0.text) \($0.1.x + $0.0.x) \($0.1.y)" } }
            let first = seen(); same(stage.stripRuns.map(\.0.text).sorted(), ["2 chats, 2 agents", "Week \(Int(used))%"])
            // On the black, as far from its ends as its words always are.
            near(stage.stripRuns.first { $0.0.text.hasPrefix("2") }!.1.x, Double(place.black.lowerBound) + 14)
            for (from, scene) in [(2.0, open), (4, shut)] {
                stage.show(scene, at: from)
                for i in 0 ... 60 { stage.tick(from + Double(i) / 60); same(stage.stripLit, 1); same(seen(), first) }
                guard scene == open else { continue }
                let page = stage.panel.shown, week = stage.stripRuns.first { $0.0.text.hasPrefix("Week") }!
                same(page.filter { $0.key.hasPrefix("top.") }.map(\.text), ["1 done today", ", gone by 5 AM"]); check(!page.contains { $0.text.contains("Week") || $0.text.contains("2 chats") })
                // Right behind the week, in the same line.
                let then = page.first { $0.key == "top.then" }!, end = week.1.x + week.0.x + Type.width(week.0.text, .page); near(then.x + stage.panelAt, end); near(then.y, week.1.y)
            }
        }
    }),
    ("closed line: when a count finds no room its agents go first, and \"2 chats\" stays where it is when they come", {
        let place = Place(Render.macBook), stage = Stage(place: place, material: .blend)
        @MainActor func says(_ words: String, _ t: Double) -> String { stage.show(Scene(strip: StripWords(words: words, figure: "Week 5%"), sheet: nil, bar: nil), at: t, jump: t < 2); stage.tick(t); return stage.stripRuns.first { !$0.0.text.hasPrefix("Week") }!.0.text }
        same(says("2 chats", 1), "2 chats"); same(says("2 chats, 5 agents", 3), "2 chats, 5 agents")
        same(says("12345 chats, 12345 agents", 5), "12345 chats")
        // Of the words that change only the new ones come: what stood there is kept from the first picture on.
        let l = WordLayer(scale: 2), view = CALayer(); view.addSublayer(l)
        var w = Word(key: "words", group: "words", text: "2 chats", x: 100, y: 0)
        for (n, text) in ["2 chats, 5 agents", "2 chats"].enumerated() {
            l.show(w, at: 1, changes: false); w.text = text; l.show(w, at: 5 + Double(n) * 5, changes: true)
            check(l.mask?.sublayers?.contains { $0.sublayers == nil && $0.frame.minX <= 0 && abs($0.frame.maxX - 2 - Type.width("2 chats", .page)) < 0.6 } == true, text)
        }
    }),
    ("centred: the edge that answers the pointer hangs around the same middle, its windows as well", {
        for screen in [Render.macBook, Render.macBook(1280, 832), Render.macBook(1920, 1200), monitor] {
            for (name, opens) in [("closed-working", false), ("closed-quiet", false), ("history-12", true)] {
                let m = Render.model(name, material: .blend, screen: screen, scale: Double(screen.scale))!
                m.run(to: 3)
                let middle = Double(screen.frame.minX + m.place.origin) + Double(m.place.camera.lowerBound + m.place.camera.upperBound) / 2, panels = SwellPanels { _ in (m.stage.black, !opens) }
                // Straight below the camera, so that both sides answer alike.
                panels.pointer = { CGPoint(x: middle, y: Double(screen.frame.maxY) - m.stage.black.bottom - 6) }
                panels.show(on: [screen], isStill: false)
                guard let p = panels.all.first else { check(false, "no window"); continue }
                near(Double(p.frame.midX), middle, 0.5)
                for i in 1 ... 40 { p.tick(Double(i) / 60) }
                near(Double(p.frame.midX), middle, 0.5)
                guard let picture = p.stage.picture, let canvas = p.stage.canvas, let data = picture.dataProvider?.data as Data? else { check(opens, "\(name) shows nothing"); panels.show(on: [], isStill: false); continue }
                // The picture has some empty columns at its right, for the graphics chip.
                let half = (middle - Double(screen.frame.minX) - Double(canvas.frame.minX)) * Double(screen.scale)
                // As much light on the left as on the right.
                var left = 0.0, right = 0.0
                for y in 0 ..< picture.height { for x in 0 ..< picture.width { let a = Double(data[data.startIndex + y * picture.bytesPerRow + x * 4 + 3]); if Double(x) + 0.5 < half { left += a } else { right += a } } }
                check(left + right > 0 && abs(left - right) < 0.02 * (left + right), "\(left) and \(right) in \(name)")
                panels.show(on: [], isStill: false)
            }
        }
    }),
    ("the film's strip counts the agents that its page shows, before, while it is open and after", {
        func kid(_ id: String, to: Double? = nil) -> PageInput.Kid { .init(id: id, name: "Reads", time: .init(from: 900, to: to)) }
        func page(_ now: Double, back: Bool) -> PageInput {
            func chat(_ id: String, _ name: String, _ kids: [PageInput.Kid]) -> PageInput.Chat { .init(id: id, name: name, rounds: [.init(from: 800, to: nil)], kids: kids) }
            return PageInput(now: now, chats: [chat("g", "Garden plan", []), chat("s", "Claude setup", (0 ..< 3).map { kid("a\($0)") }), chat("r", "Research site", (0 ..< 13).map { kid("b\($0)") }),
                                               chat("t", "Tool scout", [kid("c", to: back ? now : nil)])])
        }
        let pages = [page(1000, back: false), page(1005, back: true)], (m, run) = Story.play(pages, on: Render.macBook)
        var f = 0
        for (until, says) in [(3.0, "4 chats, 17 agents"), (6, "4 chats, 16 agents"), (14.5, "4 chats, 16 agents")] {
            while Double(f) / 60 < until { run(Double(f) / 60); f += 1 }
            same(m.scene?.strip.words, says)
            same(Lines.strip(pages.last { $0.now <= 1000 + until }!).words, says)
        }
        check(!m.stage.hasSheet, "the page has closed")
    }),
]
