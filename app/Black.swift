import AppKit

// The outline of the black that comes out of the notch, and of the soft plates on it. One curve for every corner, the panel's own,
// so nothing has a kink; an edge can swell or give way softly. From the mockups' own drawing (build/moments/moments.js). Pure.

enum Black {
    /// A soft swelling of an edge: where along it from its beginning, half its width, how far it stands out, and to where.
    struct Bump: Equatable { var at: Double, half: Double, by: Double, down = 1.0 }
    private struct Corner { var x: Double, y: Double, r = 0.0, bump: Bump? = nil }

    /// Out of the screen's upper edge, straight down on both sides: what stands beside the camera and what hangs under it are one piece.
    static func outline(_ l: Double, _ r: Double, bottom: Double, corner: Double, ear: Double, bump: Bump? = nil, isClosed: Bool = true) -> CGPath {
        let round = min(corner, bottom / 2, (r - l) / 4)
        let p = CGMutablePath()
        p.move(to: CGPoint(x: l - ear, y: 0))
        p.addCurve(to: CGPoint(x: l, y: ear), control1: CGPoint(x: l - ear * 0.4, y: 0), control2: CGPoint(x: l, y: ear * 0.4))
        draw([Corner(x: l, y: ear), Corner(x: l, y: bottom, r: round, bump: bump), Corner(x: r, y: bottom, r: round), Corner(x: r, y: ear)], isClosed: false, isPlain: false, p)
        p.addCurve(to: CGPoint(x: r + ear, y: 0), control1: CGPoint(x: r, y: ear * 0.4), control2: CGPoint(x: r + ear * 0.4, y: 0))
        if isClosed { p.closeSubpath() }
        return p
    }

    /// A rounded box. `squeeze`: under a held Enter it gives way in its middle, above and below.
    static func plate(_ f: CGRect, _ corner: Double, squeeze: Double = 0) -> CGPath {
        let r = max(0, min(corner, f.width / 2, f.height / 2)), p = CGMutablePath(), x = Double(f.minX), y = Double(f.minY), w = Double(f.width), h = Double(f.height)
        let bump = squeeze > 0.01 ? Bump(at: w / 2, half: w * 0.4, by: 1.25 * squeeze) : nil
        var under = bump
        under?.down = -1
        draw([Corner(x: x, y: y, r: r, bump: bump), Corner(x: x + w, y: y, r: r), Corner(x: x + w, y: y + h, r: r, bump: under), Corner(x: x, y: y + h, r: r)], isClosed: true, isPlain: true, p)
        return p
    }

    /// How far from the corner a curve of this radius begins.
    private static let long = 1.528665

    private static func draw(_ all: [Corner], isClosed: Bool, isPlain: Bool, _ p: CGMutablePath) {
        let n = all.count, k = isPlain ? 1 : long
        func isEnd(_ i: Int) -> Bool { !isClosed && (i == 0 || i == n - 1) }
        func far(_ a: Corner, _ b: Corner) -> Double { ((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot() }
        let reach = all.indices.map { i -> Double in
            guard !isEnd(i), all[i].r > 0 else { return 0 }
            let ia = (i - 1 + n) % n, ic = (i + 1) % n
            return max(0, min(k * all[i].r, far(all[ia], all[i]) * (isEnd(ia) || all[ia].r == 0 ? 1 : 0.5), far(all[i], all[ic]) * (isEnd(ic) || all[ic].r == 0 ? 1 : 0.5)))
        }
        var at = CGPoint.zero, off = 0.0
        /// From where the pen is, with a swelling if the edge has one.
        func edge(to b: CGPoint, _ bump: Bump?) {
            let dx = b.x - at.x, dy = b.y - at.y, l = (dx * dx + dy * dy).squareRoot()
            if let u = bump, abs(u.by) > 0.02, l > 8 {
                let ux = dx / l, uy = dy / l, half = min(u.half, l / 2 - 0.5), s = min(max(u.at - off, half + 0.5), l - half - 0.5), from = at
                func q(_ o: Double, _ m: Double) -> CGPoint { CGPoint(x: from.x + ux * (s + o * half), y: from.y + uy * (s + o * half) + u.down * u.by * m) }
                p.addLine(to: q(-1, 0))
                p.addCurve(to: q(0, 1), control1: q(-0.5, 0), control2: q(-0.45, 1))
                p.addCurve(to: q(1, 0), control1: q(0.45, 1), control2: q(0.5, 0))
            }
            p.addLine(to: b)
            at = b
        }
        for step in 0 ..< n + (isClosed ? 1 : 0) {
            let i = step % n, c = all[i], a = all[(i - 1 + n) % n], b = all[(i + 1) % n], here = CGPoint(x: c.x, y: c.y)
            guard reach[i] > 0 else {
                if step == 0 { if isClosed { p.move(to: here) } else { p.addLine(to: here) }; at = here } else { edge(to: here, a.bump) }
                off = 0
                continue
            }
            let l1 = far(a, c), l2 = far(c, b), ax = (c.x - a.x) / l1, ay = (c.y - a.y) / l1, bx = (b.x - c.x) / l2, by = (b.y - c.y) / l2, r = reach[i] / k
            func q(_ u: Double, _ v: Double) -> CGPoint { CGPoint(x: c.x - ax * u * r + bx * v * r, y: c.y - ay * u * r + by * v * r) }
            let from = CGPoint(x: c.x - ax * reach[i], y: c.y - ay * reach[i])
            if step == 0 { p.move(to: from); at = from } else { edge(to: from, a.bump) }
            if step == n { break }
            if isPlain { p.addQuadCurve(to: q(0, 1), control: here) } else {
                p.addCurve(to: q(0.63149, 0.07491), control1: q(1.08849, 0), control2: q(0.86841, 0))
                p.addCurve(to: q(0.07491, 0.63149), control1: q(0.37282, 0.16906), control2: q(0.16906, 0.37282))
                p.addCurve(to: q(0, long), control1: q(0, 0.86841), control2: q(0, 1.08849))
            }
            at = CGPoint(x: c.x + bx * reach[i], y: c.y + by * reach[i])
            off = reach[i]
        }
        if isClosed { p.closeSubpath() }
    }

    // MARK: ways of a value

    static func part(_ x: Double) -> Double { min(1, max(0, x)) }
    /// Begins and ends softly.
    static func ease(_ x: Double) -> Double { let p = part(x); return p * p * (3 - 2 * p) }
    /// Begins at full speed.
    static func out(_ x: Double) -> Double { let p = 1 - part(x); return 1 - p * p }
    static func mix(_ a: Double, _ b: Double, _ p: Double) -> Double { a + (b - a) * p }
}

/// The black that hangs out of the notch, with its shadow and a thin light at its edge. What stands on it lies over this layer.
final class BlackLayer: Bare {
    @MainActor private let shadow = Bare(), black = CAShapeLayer(), rim = CAShapeLayer(), thaw = Thaw(), hole = CAShapeLayer(), slab = Slab()
    /// Where glass lies under its lower edge right now, under a held Enter.
    @MainActor private(set) var glaze: Glaze?

    /// Between its two sides, down to `bottom`. `band`: how high it is when nothing hangs under it. `bump`: how the lower edge gives way.
    /// `thaw`: how far its lowest part is clear, for the glass that lies under it then.
    @MainActor func draw(_ ends: (Double, Double), band: Double, bottom h: Double, bump: Black.Bump? = nil, thaw strength: Double = 0, foot: Double = 0, isPlain: Bool) {
        let b = Design.Black.self
        if black.superlayer == nil {
            for l in [black, rim] { l.delegate = Still.one }
            for l in [shadow, black, rim, slab] as [CALayer] { addSublayer(l) }
            (black.fillColor, rim.fillColor, rim.lineWidth, shadow.shadowColor) = (.black, nil, Design.hairline, .black)
        }
        let corner = Black.mix(Design.Strip.corner, b.corner, Black.part((h - band) / 60)), ear = Black.mix(Design.Strip.ear, b.ear, Black.ease((h - 110) / 90))
        func outline(_ isClosed: Bool) -> CGPath { Black.outline(ends.0, ends.1, bottom: h, corner: corner, ear: ear, bump: bump, isClosed: isClosed) }
        let path = outline(true), grown = Black.part((h - band) / 26), deep = Black.part((h - band) / 160)
        (black.path, rim.path, shadow.shadowPath) = (path, outline(false), path)
        (rim.strokeColor, rim.opacity) = (CGColor(srgbRed: 1, green: 1, blue: 1, alpha: isPlain ? b.rimPlain : b.rim), Float(grown))
        (shadow.shadowOpacity, shadow.shadowRadius) = (Float(b.shadow * grown), Black.mix(b.shadowBlur.0, b.shadowBlur.1, deep))
        shadow.shadowOffset = CGSize(width: 0, height: Black.mix(b.shadowDown.0, b.shadowDown.1, deep))
        let reach = Glaze.reach(h - band, of: h)
        guard strength > 0.002, reach > 1 else {
            if glaze != nil { (glaze, black.mask, shadow.mask, slab.isHidden) = (nil, nil, nil, true) }
            return
        }
        thaw.lie(left: ends.0, right: ends.1, bottom: h, reach: reach, strength: strength, foot: foot)
        // Its shadow lies under it as well, and would be seen through the glass.
        let around = CGMutablePath()
        around.addRect(CGRect(x: ends.0 - 120, y: -40, width: ends.1 - ends.0 + 240, height: h + 160))
        around.addPath(path)
        (hole.fillRule, hole.path) = (.evenOdd, around)
        if glaze == nil { hole.delegate = Still.one; (black.mask, shadow.mask) = (thaw, hole) }
        slab.lie(path, left: ends.0, right: ends.1, bottom: h, reach: reach, strength: strength)
        let run = min(h, reach * Design.Hold.run)
        glaze = Glaze(frame: CGRect(x: ends.0, y: h - run, width: ends.1 - ends.0, height: run), corner: corner, cut: path, reach: reach, strength: strength, foot: foot)
    }
}

/// The soft edge of the black: over the last `Design.Panel.dusk` points before it whatever stands on it comes out of the dark, on every sheet alike.
final class Dusk: CAGradientLayer {
    @MainActor private static let deep = Design.Panel.dusk
    @MainActor private static let slope = (0 ... 12).map { Double($0) / 12 }

    /// Over `l`, whose words are cut at `edge`. `clear`: how far their end stands over it now, below 0 under it; `keeps`: how far when all rests, and then nothing is
    /// dimmed. What comes nearer than that has the whole slope over it before it touches the edge.
    @MainActor func lie(on l: CALayer, edge: Double, clear: Double, keeps: Double) {
        guard clear < keeps, edge > Double(l.bounds.minY) else { if l.mask === self { l.mask = nil }; return }
        let inside = Black.mix(min(keeps, Self.deep), Self.deep, Black.part((keeps - clear) * 2 / keeps)), top = min(Double(l.bounds.minY), edge - Self.deep), end = edge + Self.deep - inside
        if colors == nil { delegate = Still.one; colors = Self.slope.reversed().map { CGColor(gray: 0, alpha: Black.ease($0)) } }
        frame = CGRect(x: Double(l.bounds.minX), y: top, width: Double(l.bounds.width), height: end - top)
        locations = Self.slope.map { NSNumber(value: 1 - Self.deep * (1 - $0) / (end - top)) }
        if l.mask !== self { l.mask = self }
    }
}
