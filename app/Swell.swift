import Foundation

// The black edge answers a pointer that comes near.
// The strip and the edge of the screen beside it are one body. It comes out a little and very wide, and goes back without a swing. Its
// edge is a row of points, each a damped spring of its own. This file only counts; SwellCanvas.swift makes the picture.

struct Swell {
    /// The black at the upper edge of a screen, in points from the screen's upper left corner. Without a height it is that edge alone.
    struct Body: Equatable {
        var left, right, bottom, corner, ear: Double

        init(left: Double, right: Double, bottom: Double, corner: Double, ear: Double = 0) {
            (self.left, self.right, self.bottom, self.corner, self.ear) = (left, right, bottom, min(corner, bottom), ear)
        }
        /// What a screen has of its own: its notch, or the same width in the middle of its edge.
        init(_ s: ScreenFacts) {
            if let n = s.notch { self.init(left: n.lowerBound, right: n.upperBound, bottom: s.top, corner: Design.Strip.corner) } else {
                let middle = (s.frame.width / 2).rounded(), half = Design.Swell.middle / 2
                self.init(left: middle - half, right: middle + half, bottom: 0, corner: 0)
            }
        }
        var isFlat: Bool { bottom <= 0 }

        /// From the strip alone, less than nothing inside of it.
        fileprivate func toStrip(_ x: Double, _ y: Double) -> Double {
            let a = abs(x - (left + right) / 2) - (right - left) / 2 + corner, b = y - bottom + corner
            return hypot(max(a, 0), max(b, 0)) + min(max(a, b), 0) - corner
        }
        /// From the black, wherever it is nearest.
        func distance(_ p: CGPoint) -> Double { isFlat ? p.y : min(toStrip(p.x, p.y), p.y) }
        /// Here a pointer can move something that can be seen.
        var field: CGRect {
            let side = Design.Swell.beside + 1.5 * Design.Swell.width
            return CGRect(x: left - side, y: 0, width: right - left + 2 * side, height: bottom + Design.Swell.reach)
        }
    }

    /// The way along the edge: the screen's, down the strip's side, round its corner, along below, and the same up again.
    struct Way: Equatable {
        let body: Body, side: Double, arc: Double, length: Double
        static let top = Design.Swell.beside

        init(_ b: Body) {
            (body, side, arc) = (b, b.bottom - b.corner, b.corner * .pi / 2)
            length = 2 * (Self.top + side + arc) + b.right - b.left - 2 * b.corner
        }

        /// The place after `s` points of the way, and how much it answers.
        func place(_ s: Double) -> (x: Double, y: Double, gain: Double) {
            let isRight = s > length / 2, t = (isRight ? length - s : s) - Self.top, b = body
            var x = b.left + t, y = 0.0
            if t >= 0 {
                if t <= side { (x, y) = (b.left, t) } else if t <= side + arc {
                    let a = (t - side) / b.corner
                    (x, y) = (b.left + b.corner * (1 - cos(a)), side + b.corner * sin(a))
                } else { (x, y) = (b.left + b.corner + t - side - arc, b.bottom) }
            }
            return (isRight ? b.left + b.right - x : x, y, t < 0 ? 1 - smooth(0, Self.top, -t) : 1)
        }

        /// How far a place is from the strip and where on the way it is nearest; and the same for the screen's edge beside the strip.
        func nearest(_ x: Double, _ y: Double) -> (strip: (far: Double, at: Double)?, edge: (far: Double, at: Double)?) {
            let b = body, isRight = x > (b.left + b.right) / 2, inside = isRight ? b.right - x : x - b.left
            func at(_ s: Double) -> Double { isRight ? length - s : s }
            let edge = inside < 0 && -inside <= Self.top ? (y, at(Self.top + inside)) : nil
            if b.isFlat { return (inside < 0 ? nil : (y, at(Self.top + inside)), edge) }
            let p = b.corner - inside, q = y - side, t = p > 0 && q > 0 ? side + b.corner * atan2(q, p) : p > q ? min(max(y, 0), side) : side + arc + inside - b.corner
            return ((b.toStrip(x, y), at(Self.top + t)), edge)
        }
    }

    private(set) var way: Way
    /// Between two points of the row.
    private(set) var step: Double
    private var x: [Float], y: [Float], gain: [Float]
    /// How far each point has come out, and how fast it moves.
    private(set) var height: [Float], speed: [Float]
    /// What the colours follow, a moment behind the speed: 1 comes out fast, -1 goes back fast.
    private var pace: [Float]
    /// How much light the haze holds back beside each point, warm and cool.
    private(set) var warm: [Float], cool: [Float]
    var body: Body { way.body }

    init(_ body: Body) {
        way = Way(body)
        let n = max(2, Int((way.length / Design.Swell.apart).rounded()) + 1), step = way.length / Double(n - 1), all = (0 ..< n).map { [way] in way.place(Double($0) * step) }
        self.step = step
        (x, y, gain) = (all.map { Float($0.x) }, all.map { Float($0.y) }, all.map { Float($0.gain) })
        height = Array(repeating: 0, count: n)
        (speed, pace, warm, cool) = (height, height, height, height)
    }

    /// The strip has another width now. What is out stays out at the same place of the screen.
    mutating func change(_ body: Body) {
        guard body != self.body else { return }
        let old = self
        self = Swell(body)
        guard !old.isFlush else { return }
        isFlush = false
        for i in x.indices {
            var best = Float.infinity
            for j in 0 ..< old.x.count - 1 {
                let ax = old.x[j], ay = old.y[j], bx = old.x[j + 1] - ax, by = old.y[j + 1] - ay
                let t = min(max(((x[i] - ax) * bx + (y[i] - ay) * by) / max(bx * bx + by * by, 1e-9), 0), 1)
                let dx = x[i] - ax - t * bx, dy = y[i] - ay - t * by, far = dx * dx + dy * dy
                if far < best {
                    best = far
                    height[i] = old.height[j] + t * (old.height[j + 1] - old.height[j])
                    speed[i] = old.speed[j] + t * (old.speed[j + 1] - old.speed[j])
                    pace[i] = old.pace[j] + t * (old.pace[j + 1] - old.pace[j])
                }
            }
            // The edge further away than any point was: nothing had come out there.
            if gain[i] == 0 { (height[i], speed[i], pace[i]) = (0, 0, 0) }
        }
        tint()
    }

    /// Nothing is out and nothing moves.
    private(set) var isFlush = true

    static func amount(_ far: Double) -> Double {
        let d = Design.Swell.self
        return 1 / (1 + (far / d.half) * (far / d.half)) * (1 - smooth(d.reach / 2, d.reach, far))
    }

    /// The exact way of a damped spring that needs no swing, over a time `t`.
    private struct Move {
        let hh, hv, vh, vv: Float
        init(_ period: Double, _ t: Double) {
            let w = 2 * Double.pi / period, z = Design.Swell.damping, s = (z * z - 1).squareRoot()
            let a = -w * (z - s), b = -w * (z + s), ea = exp(a * t), eb = exp(b * t), d = a - b
            (hh, hv, vh, vv) = (Float((a * eb - b * ea) / d), Float((ea - eb) / d), Float(a * b * (eb - ea) / d), Float((a * ea - b * eb) / d))
        }
    }

    /// Goes on by `t` seconds towards the pointer, or back when there is none. False: all of it rests, flush or out. `opens`: a sheet comes out
    /// of the strip and takes the edge along, so nothing turns cool.
    @discardableResult mutating func tick(_ t: Double, to p: CGPoint?, opens: Bool = false) -> Bool {
        let d = Design.Swell.self, far = p.map(body.distance) ?? .infinity
        let full = p == nil ? 0 : Float(d.height * Self.amount(max(far, 0))), px = Float(p?.x ?? 0), py = Float(p?.y ?? 0)
        if full == 0, isFlush { return false }
        let near = full > 0 ? Float(far * far) : 0, k = Float(-1 / (2 * d.width * d.width)), up = Move(d.rise, t), down = Move(d.fall, t), follows = Float(1 - exp(-t / d.turn))
        let slow = Float(d.speed * d.height)
        var left: Float = 0, fastest: Float = 0
        for i in height.indices {
            let dx = x[i] - px, dy = y[i] - py, to = full > 0 ? full * gain[i] * exp(max(dx * dx + dy * dy - near, 0) * k) : 0
            let m = to > height[i] ? up : down, h = height[i] - to, v = speed[i]
            height[i] = max(0, to + m.hh * h + m.hv * v)
            speed[i] = m.vh * h + m.vv * v
            let now = opens ? max(speed[i], 0) : speed[i]
            pace[i] += (now / (now * now + slow * slow).squareRoot() - pace[i]) * follows
            left = max(left, abs(height[i] - to)); fastest = max(fastest, abs(speed[i]), abs(pace[i]))
        }
        // Less than a hundredth of a pixel.
        let moves = left > 0.002 || fastest > 0.01
        isFlush = !moves && full < 0.002
        if isFlush { for i in height.indices { (height[i], speed[i], pace[i]) = (0, 0, 0) } }
        tint()
        return moves
    }

    /// The colours come from the movement: warm runs ahead where the edge comes out, cool stays behind where it goes back. At rest a little
    /// warm stays; both together would lie under the strip like a grey shadow.
    private mutating func tint() {
        let d = Design.Swell.self, full = Float(1 / d.height), a = Float(d.strength), rests = Float(d.rests), more = Float(d.coolMore)
        for i in height.indices {
            let part = min(height[i] * full, 1), t = pace[i], e = (t * t + 0.02).squareRoot()
            warm[i] = a * part * (rests + (1 - rests) * 0.5 * (e + t))
            cool[i] = a * more * part * 0.5 * (e - t)
        }
    }
}

private func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = min(max((x - a) / (b - a), 0), 1)
    return t * t * (3 - 2 * t)
}
