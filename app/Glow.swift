import AppKit

// One line of the page as layers. The packs of a line all move with its own speed, so its light is one thin picture that is pushed along:
// the render server does that alone, and the app only comes back once in a while with the next picture. Through a bend
// the picture is pushed in several short pieces, each along or down, so that the light follows the way.

/// A picture along a line: `from` is its first point, and two pixels make one point.
@MainActor struct Strip {
    let image: CGImage, from: Double, length: Double

    /// `rows`: how much of each row of pixels the line covers; `ends`: the same where that is not alike all along.
    init(_ from: Double, _ to: Double, rows: [Double] = [1], ends: ((Double) -> [Double])? = nil, _ color: (Double) -> (red: Double, green: Double, blue: Double, alpha: Double)) {
        let n = max(2, min(16000, Int(((to - from) * 2).rounded(.up)))), w = n * 4
        var bytes = [UInt8](repeating: 0, count: w * rows.count)
        for i in 0 ..< n {
            let c = color(from + (Double(i) + 0.5) / 2)
            guard c.alpha > 0 else { continue }
            for (r, part) in (ends?(from + (Double(i) + 0.5) / 2) ?? rows).enumerated() where part > 0 {
                let a = min(1, c.alpha) * part, at = r * w + i * 4
                for (k, x) in [c.red, c.green, c.blue].enumerated() { bytes[at + k] = UInt8((min(255, max(0, x)) * a).rounded()) }
                bytes[at + 3] = UInt8((a * 255).rounded())
            }
        }
        image = CGImage(width: n, height: rows.count, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                        provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
        (self.from, length) = (from, Double(n) / 2)
    }
}

/// The clock of the layers and that of the records: `media` = `time` - `offset`.
struct Beat: Equatable {
    var offset: Double
    func media(_ t: Double) -> Double { max(0.001, t - offset) }
}

@MainActor extension CALayer {
    /// Takes these values at these times, in straight lines between them. If they are all the same nothing runs.
    func glide(_ key: String, _ values: [Any], _ times: [Double], _ beat: Beat, isSame: Bool, rate: CAFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 30, preferred: 30)) {
        setValue(values.last!, forKeyPath: key)
        guard !isSame, let a = times.first, let b = times.last, b > a else { removeAnimation(forKey: key); return }
        let move = CAKeyframeAnimation(keyPath: key)
        move.values = values
        move.keyTimes = times.map { NSNumber(value: ($0 - a) / (b - a)) }
        move.calculationMode = .linear
        (move.beginTime, move.duration, move.fillMode, move.isRemovedOnCompletion) = (beat.media(a), b - a, .both, false)
        // Soft light at 16 to 32 points a second goes a pixel or two in each picture; more of them nobody sees, and the window server pays for each.
        move.preferredFrameRateRange = rate
        add(move, forKey: key)
    }
    func appear(_ length: Double, at media: Double, from a: Float = 0, to b: Float = 1) {
        let f = CABasicAnimation(keyPath: "opacity")
        (f.fromValue, f.toValue, f.duration, f.beginTime, f.fillMode) = (a, b, length, media, .backwards)
        opacity = b
        add(f, forKey: "appear")
    }
}

/// A piece of a way on which the light runs straight along or straight down. All pieces of a bend together cover it once.
struct Tile: Equatable {
    /// Where on its axis it begins and ends, and which points of the way these are.
    var isDown: Bool, from: Double, to: Double, a: Double, b: Double
    /// Its width across.
    var low: Double, high: Double

    /// `under`: nothing of a bend that leaves or closes into a line is drawn above this. `fine`: in more pieces, for a line that is thick enough to show them.
    /// `isPlain`: the light runs along everywhere, for a bend that is only growing.
    static func of(_ way: Way, under: Double?, fine: Bool, isPlain: Bool = false) -> [[Tile]] {
        var at = 0.0, out: [[Tile]] = []
        for (n, part) in way.parts.enumerated() {
            defer { at += part.length }
            guard case .bend = part else {
                let isLast = n == way.parts.count - 1
                out.append([Tile(isDown: false, from: part.start.x - (n == 0 ? 2 : 0), to: part.end.x + (isLast ? 2 : 0), a: at - (n == 0 ? 2 : 0), b: at + part.length + (isLast ? 2 : 0), low: part.start.y - 3, high: part.start.y + 3)])
                continue
            }
            let p = part.points, m = p.count - 1
            let steep = isPlain ? [] : (1 ... m).filter { abs(p[$0].at.y - p[$0 - 1].at.y) > abs(p[$0].at.x - p[$0 - 1].at.x) }
            let isUp = p[m].at.y < p[0].at.y
            let first = steep.first.map { $0 - 1 } ?? m, last = steep.last ?? m
            var tiles: [Tile] = []
            /// From point i to j in n steps.
            func run(_ i: Int, _ j: Int, _ n: Int, isDown: Bool, _ low: Double, _ high: Double, before: Double, after: Double) {
                guard j > i else { return }
                let steps = Array(Set((0 ... n).map { i + (j - i) * $0 / n })).sorted()
                for (k, l) in zip(steps, steps.dropFirst()) {
                    var a = isDown ? p[k].at.y : p[k].at.x, b = isDown ? p[l].at.y : p[l].at.x, fa = at + p[k].far, fb = at + p[l].far
                    let slope = (fb - fa) / max(1e-6, abs(b - a)), sign = b < a ? -1.0 : 1.0
                    if k == i { a -= sign * before; fa -= slope * before }
                    if l == j { b += sign * after; fb += slope * after }
                    if abs(b - a) > 1e-4 { tiles.append(Tile(isDown: isDown, from: a, to: b, a: fa, b: fb, low: low, high: high)) }
                }
            }
            let x0 = p[0].at.x - 3, x1 = p[m].at.x + 3
            // Above and below the steep part the light runs along; what reaches over is clear of the line itself.
            // What closes into a line again stops at its edge, as it began there.
            let top = max(min(p[0].at.y, p[m].at.y) - 3, isUp ? under ?? -.infinity : -.infinity), bottom = max(p[0].at.y, p[m].at.y) + 3
            let begins = n == 0 ? under ?? top : top
            if steep.isEmpty { run(0, m, fine ? 3 : 2, isDown: false, n == 0 ? begins : top, bottom, before: n == 0 ? 2 : 0, after: 0) } else {
                let ya = p[first].at.y, yb = p[last].at.y
                run(0, first, fine ? 2 : 1, isDown: false, isUp ? ya : begins, isUp ? bottom : ya, before: n == 0 ? 2 : 0, after: 6)
                run(first, last, fine ? 3 : 1, isDown: true, x0, x1, before: 0, after: 0)
                run(last, m, fine ? 3 : 1, isDown: false, isUp ? top : yb, isUp ? yb : bottom, before: 6, after: 0)
            }
            out.append(tiles)
        }
        return out
    }
    var frame: CGRect {
        let (a, b) = (min(from, to), max(from, to))
        return isDown ? CGRect(x: low, y: a, width: high - low, height: b - a) : CGRect(x: a, y: low, width: b - a, height: max(0, high - low))
    }
}

/// Pushes one strip through the tiles of a way.
@MainActor private final class Pusher {
    private var layers: [Bare] = []

    /// `speed`: how fast the strip moves along the way. `tiles`: those of the way at each of `times`, and between these the light runs on by itself.
    func lay(_ strip: Strip, _ tiles: [[Tile]], _ times: [Double], speed: Double, until: Double, _ beat: Beat, in root: CALayer) {
        let n = tiles[0].count
        while layers.count < n { let l = Bare(); l.edgeAntialiasingMask = []; l.anchorPoint = CGPoint(x: 0.5, y: 0.5); layers.append(l); root.addSublayer(l) }
        while layers.count > n { layers.removeLast().removeFromSuperlayer() }
        for (i, l) in layers.enumerated() {
            let its = tiles.map { $0[i] }, t = its[0], isStill = its.allSatisfy { $0 == t }
            l.contents = strip.image
            l.setAffineTransform(t.isDown ? CGAffineTransform(rotationAngle: t.to > t.from ? .pi / 2 : -.pi / 2) : .identity)
            func size(_ t: Tile) -> CGRect { CGRect(x: 0, y: 0, width: abs(t.to - t.from), height: max(0, t.high - t.low)) }
            func part(_ t: Tile, _ at: Double) -> CGRect { CGRect(x: (t.a - speed * at - strip.from) / strip.length, y: 0, width: (t.b - t.a) / strip.length, height: 1) }
            l.glide("bounds", its.map { NSValue(rect: size($0)) }, times, beat, isSame: isStill)
            l.glide("position", its.map { NSValue(point: CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }, times, beat, isSame: isStill)
            if isStill { l.glide("contentsRect", [part(t, times[0]), part(t, until)].map { NSValue(rect: $0) }, [times[0], until], beat, isSame: speed == 0) }
            else { l.glide("contentsRect", zip(its, times).map { NSValue(rect: part($0, $1)) }, times, beat, isSame: false) }
        }
    }
    func remove() { layers.forEach { $0.removeFromSuperlayer() }; layers = [] }
}

/// A line with its light and its dot.
@MainActor final class LineLayer {
    /// The line at rest, and over the marks on it the light. Only a chat's line has marks, the others keep both in one.
    let base = Bare(), light = Bare(), dot = Bare()
    private let shape = CAShapeLayer(), rise = CAGradientLayer()
    private let ground = Pusher()
    private var runners: [String: Pusher] = [:]
    private var laid: Strand?, until = 0.0, moves = false
    private let scale: Double
    /// So long the light runs on by itself.
    private static let ahead = 24.0

    init(scale: Double) {
        self.scale = scale
        for l in [shape, rise] as [CALayer] { l.delegate = Still.one; l.contentsScale = scale }
        (shape.fillColor, shape.strokeColor, shape.lineCap, shape.lineJoin) = (nil, .white, .round, .round)
        (rise.startPoint, rise.endPoint, rise.colors) = (.zero, CGPoint(x: 1, y: 0), [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 1)])
        for l in [base, light, dot] { l.contentsScale = scale }
        dot.allowsEdgeAntialiasing = true
    }

    private static func width(_ k: Strand.Kind) -> Double { let l = Design.Lines.self; return switch k { case .past, .chat: l.thick; case .pause: l.pause.thick; case .agent: l.thin; default: l.thread } }

    /// It moves, and nobody knows its way to the end: it stands until it is laid anew.
    private(set) var isStuck = false

    /// `all`: the line at each of `times`; the first is now. `lasts`: so long nobody comes back.
    func show(_ all: [Strand], _ times: [Double], _ beat: Beat, isStill: Bool, isBusy: Bool, left: Double, lasts: Double) {
        let s = all[0], now = times[0], allTimes = times
        // What goes on as it was laid out needs nothing.
        if let laid, !isBusy, !moves, now + lasts + 1 < until, laid.isLike(s) { return }
        // What is older than some minutes moves so slowly that it can be set anew now and then.
        moves = !isStill && Self.far(s.way, all.last!.way) > 0.13
        var ways = moves || isBusy && !isStill ? all : [s], times = ways.count > 1 ? times : [now]
        if ways.contains(where: { $0.way.parts.count != s.way.parts.count }) { (ways, times) = ([s], [now]) }
        isStuck = moves && ways.count == 1
        until = ways.count > 1 ? times.last! + 3 : now + Self.ahead
        laid = s
        let length = ways.map { $0.way.length }.max()!, isFlat = s.kind == .chat || s.kind == .past || s.kind == .pause, isPurple = s.kind == .purple
        let y = s.way.parts[0].start.y, thick = Self.width(s.kind)

        // Straight lines have their edges in the picture, bent ones get them from their shape.
        var tiles = ways.map { Tile.of($0.way, under: $0.under, fine: s.kind == .agent).flatMap { $0 } }
        // From one picture to the next every tile has to be the same piece.
        if tiles.contains(where: { $0.map(\.isDown) != tiles[0].map(\.isDown) }) { tiles = ways.map { Tile.of($0.way, under: $0.under, fine: s.kind == .agent, isPlain: true).flatMap { $0 } } }
        var rows = [1.0], cover: (Double) -> [Double] = { _ in [1] }
        if isFlat {
            let top = (y - 3).rounded(.down)
            cover = { [scale] half in (0 ..< Int(6 * scale)).map { r in let a = top + Double(r) / scale; return max(0, min(a + 1 / scale, y + half) - max(a, y - half)) * scale } }
            rows = cover(thick / 2)
            tiles = tiles.map { $0.map { var t = $0; (t.low, t.high) = (top, top + 6); return t } }
        }
        let x0 = s.way.parts[0].start.x, r = thick / 2
        func along(_ d: Double) -> Double {
            // Out of the past it comes softly, and what leaves a chat's line there as softly as that.
            return min(1, max(0, (x0 + d - left) / Design.Lines.fade))
        }
        /// Round ends; a dot covers the other end of a chat's line.
        let full = rows, edge = cover
        let ends: ((Double) -> [Double])? = !isFlat ? nil : { d in
            // A pause goes on under the round ends beside it, and is gone where these are whole.
            if s.kind == .pause { let k = min(1, max(0, 1 + min(d, length - d) / r)); return full.map { $0 * k } }
            let e = s.kind == .past ? min(d, length - d) : d
            return e < 0 ? edge(0) : e < r ? edge((r * r - (r - e) * (r - e)).squareRoot()) : full
        }
        let plain = (red: 255.0, green: 255.0, blue: 255.0)
        ground.lay(Strip(-4, length + 4, rows: rows, ends: ends) { d in
            var a = s.levels.first?.light ?? 0
            for l in s.levels.dropFirst() { a = Pace.mix(a, l.light, Pace.ease((d - l.from) / 10)) }
            let c = isPurple ? Self.colour(0, at: d) : plain
            return (c.red, c.green, c.blue, a * along(d))
        }, tiles, times, speed: 0, until: until, beat, in: base)

        let part = isPurple ? 1.038 : s.kind == .chat ? 1 : 0.54 / 0.56, from = times[0], to = until
        var seen: Set<String> = []
        if !isStill { for stream in s.streams {
            let packs = stream.packs(from, to), v = stream.speed
            guard packs.contains(where: { $0.at + v * to + 4 * $0.length > 0 && $0.at + v * from - 5 * $0.length < length }) else { continue }
            seen.insert(stream.id)
            let runner = runners[stream.id] ?? Pusher()
            runners[stream.id] = runner
            runner.lay(Strip(-8 - v * to, length + 8 - v * from, rows: rows) { u in
                let l = Stream.light(packs, u)
                guard l > 0.002 else { return (0, 0, 0, 0) }
                let c = isPurple ? Self.colour(l) : plain
                return (c.red, c.green, c.blue, l * part)
            }, tiles, times, speed: v, until: until, beat, in: s.kind == .chat ? light : base)
        } }
        for (id, r) in runners where !seen.contains(id) { r.remove(); runners[id] = nil }

        // Only as large as the line, since a masked layer is drawn by itself first.
        let xs = ways.flatMap { [$0.way.parts[0].start.x, $0.way.end!.x] }, ys = ways.flatMap { $0.way.parts.flatMap { [$0.start.y, $0.end.y] } }
        var box = CGRect(x: (xs.min()! - 4).rounded(.down), y: (ys.min()! - 3).rounded(.down), width: (xs.max()! - xs.min()!).rounded(.up) + 9, height: (ys.max()! - ys.min()!).rounded(.up) + 7)
        // The dot is not quite white: no line may show through it.
        if isFlat, let d = s.dot { box.size.width = d.at.x - 0.8 * d.radius - box.minX }
        for l in [base, light] { l.anchorPoint = .zero; l.bounds = box; l.position = box.origin }
        if isFlat {
            (base.masksToBounds, light.masksToBounds) = (true, true)
            if s.kind == .chat {
                light.mask = rise
                rise.frame = box
                let a = (max(x0, left) - box.minX) / box.width
                rise.locations = [NSNumber(value: a), NSNumber(value: a + 10 / box.width)]
            }
        } else {
            base.mask = shape
            shape.frame = box; shape.bounds = box
            shape.lineWidth = thick
            shape.glide("path", ways.map { Self.path($0.way) }, times, beat, isSame: ways.count == 1)
        }
        dress(s, all, allTimes, isStill: isStill, isBusy: isBusy, beat, from)
    }

    /// How a purple line looks where a pack shines with `l`, so that both together are as bright as the two were in the drawing.
    private static func colour(_ l: Double, at d: Double = 99) -> (red: Double, green: Double, blue: Double) {
        let p = Design.purple, h = Design.hot, white = 1 - Pace.ease(d / 10), k = l > 0 ? 0.7225 * (0.22 + 0.81 * l) : 0
        func mix(_ p: Double, _ h: Double) -> Double { Pace.mix(p + (h - p) * k, 255, white) }
        return (mix(p.red, h.red), mix(p.green, h.green), mix(p.blue, h.blue))
    }

    private static func path(_ w: Way) -> CGPath {
        let p = CGMutablePath()
        p.move(to: w.parts[0].start)
        for x in w.parts { switch x { case let .flat(_, b, y): p.addLine(to: CGPoint(x: b, y: y)); case let .bend(n):
            for (a, b) in zip(n, n.dropFirst()) {
                let d = (b.far - a.far) / 3
                p.addCurve(to: b.at, control1: CGPoint(x: a.at.x + d * cos(a.angle), y: a.at.y + d * sin(a.angle)), control2: CGPoint(x: b.at.x - d * cos(b.angle), y: b.at.y - d * sin(b.angle)))
            }
        } }
        return p
    }
    fileprivate static func far(_ a: Way, _ b: Way) -> Double {
        zip(a.parts, b.parts).map { p, q in max(abs(p.start.x - q.start.x), abs(p.end.x - q.end.x), abs(p.start.y - q.start.y), abs(p.end.y - q.end.y)) }.max() ?? 0
    }

    private func dress(_ s: Strand, _ all: [Strand], _ moments: [Double], isStill: Bool, isBusy: Bool, _ beat: Beat, _ now: Double) {
        guard let d = s.dot else { dot.isHidden = true; dot.removeAllAnimations(); return }
        dot.isHidden = false
        let colour = s.kind == .purple ? NSColor(srgbRed: Design.purple.red / 255, green: Design.purple.green / 255, blue: Design.purple.blue / 255, alpha: 1).cgColor : .white
        (dot.backgroundColor, dot.borderColor, dot.borderWidth) = (d.isOpen ? nil : colour, colour, d.isOpen ? Design.Lines.ring : 0)
        dot.cornerRadius = d.radius
        // One that goes out before the last of these moments fades where it was last.
        var last = d
        let dots = all.map { s in last = s.dot ?? .init(at: last.at, radius: last.radius, light: 0); return last }
        let goes = isBusy && !isStill && dots.count == moments.count && dots.contains { hypot($0.at.x - d.at.x, $0.at.y - d.at.y) > 0.02 }
        let sizes = dots.map { CGRect(x: 0, y: 0, width: 2 * $0.radius, height: 2 * $0.radius + $0.high) }
        if goes, sizes.contains(where: { $0 != sizes[0] }) { dot.glide("bounds", sizes.map { NSValue(rect: $0) }, moments, beat, isSame: false) } else { dot.removeAnimation(forKey: "bounds"); dot.bounds = sizes[0] }
        if goes { dot.glide("position", dots.map { NSValue(point: $0.at) }, moments, beat, isSame: false) } else { dot.removeAnimation(forKey: "position"); dot.position = d.at }
        guard let stream = s.streams.last else { dot.opacity = Float(d.light * 0.7); return }
        if isStill { dot.removeAllAnimations(); dot.opacity = Float(stream.dot([], now, isStill: true) * d.light); return }
        let to = isBusy ? now + 2.2 : until, n = max(2, Int((to - now) * 12)), packs = s.streams.flatMap { x in x.packs(now, to).map { (x, $0) } }
        var times: [Double] = [], lights: [Any] = []
        for i in 0 ... n {
            let t = now + (to - now) * Double(i) / Double(n), look = stream.dot(packs.filter { $0.0.id == stream.id }.map(\.1), t, isStill: false)
            // While it comes or goes its strength follows the line's.
            let light = isBusy ? dots[moments.lastIndex { $0 <= t } ?? 0].light : d.light
            times.append(t); lights.append(look * light)
        }
        dot.glide("opacity", lights, times, beat, isSame: false)
    }

    func leave() { for l in [base, light, dot] { l.removeFromSuperlayer() } }
}

private extension Strand {
    /// It has not moved so far that anybody could see it.
    @MainActor func isLike(_ s: Strand) -> Bool {
        kind == s.kind && (dot == nil) == (s.dot == nil) && dot?.light == s.dot?.light && dot?.radius == s.dot?.radius && abs((dot?.high ?? 0) - (s.dot?.high ?? 0)) < 0.1 && levels.count == s.levels.count && streams.count == s.streams.count
            && zip(levels, s.levels).allSatisfy { $0.light == $1.light && abs($0.from - $1.from) < 0.5 } && zip(streams, s.streams).allSatisfy { $0.isSame(as: $1) }
            && way.parts.count == s.way.parts.count && LineLayer.far(way, s.way) < 0.12
    }
}
