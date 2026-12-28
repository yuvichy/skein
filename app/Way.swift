import Foundation

/// The way of a line: straight parts and bends, one after the other. Its light is a function of the points travelled on it, so a pack
/// keeps its length through a bend and runs down it instead of lighting it all at once.
struct Way: Equatable {
    /// `angle`: where the way goes there, 0 to the right and a quarter turn down; `far`: how far it is from the part's beginning.
    struct Node: Equatable { var at: CGPoint, angle: Double, far: Double }
    enum Part: Equatable {
        case flat(from: Double, to: Double, y: Double)
        case bend([Node])
        var start: CGPoint { switch self { case let .flat(a, _, y): CGPoint(x: a, y: y); case let .bend(n): n[0].at } }
        var end: CGPoint { switch self { case let .flat(_, b, y): CGPoint(x: b, y: y); case let .bend(n): n.last!.at } }
        /// Points along it, each with how far it is from the part's beginning.
        var points: [(at: CGPoint, far: Double)] {
            switch self {
            case let .flat(a, b, y): [(CGPoint(x: a, y: y), 0), (CGPoint(x: b, y: y), b - a)]
            case let .bend(n): n.map { ($0.at, $0.far) }
            }
        }
        var length: Double { switch self { case let .flat(a, b, _): b - a; case let .bend(n): n.last!.far } }
    }
    var parts: [Part] = []
    var length: Double { parts.reduce(0) { $0 + $1.length } }
    var end: CGPoint? { parts.last?.end }

    /// One turn: how far it has turned at `u` of its length. It begins and ends without a jump, and between it is a piece of a circle.
    private static func turned(_ u: Double) -> Double {
        let f = 0.25, k = 1 / (1 - f)
        return u < f ? k * u * u / 2 / f : u > 1 - f ? 1 - k * (1 - u) * (1 - u) / 2 / f : k * (u - f / 2)
    }
    /// How far a turn of the length 1 goes on and down, for every angle up to a quarter turn.
    private static let turns: [(on: Double, down: Double)] = (0 ... 90).map { a in
        let all = (0 ..< 200).map { Double(a) * .pi / 180 * turned((Double($0) + 0.5) / 200) }
        return (all.reduce(0) { $0 + cos($1) } / 200, all.reduce(0) { $0 + sin($1) } / 200)
    }
    private static func turn(_ angle: Double) -> (on: Double, down: Double) {
        let a = min(max(angle * 180 / .pi, 0), 90), i = min(Int(a), 89), k = a - Double(i)
        return (Pace.mix(turns[i].on, turns[i + 1].on, k), Pace.mix(turns[i].down, turns[i + 1].down, k))
    }

    /// From one level to another: it leaves the first one softly, goes down, and comes softly onto the second, without an edge anywhere. However deep it goes, its two turns are as round
    /// as those of all others, and what is left of its width it goes aside on the whole way down. `back`: the same in a mirror, for what comes back to a line.
    static func bend(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, back: Bool = false) -> Part {
        typealias B = Design.Lines.Bend
        let w = max(x1 - x0, 0.01), h = abs(y1 - y0), quarter = Self.turns[90].on, n = 12
        // `aside`: so far it goes on beside its two turns.
        let turns = min(2 * B.turn, max(min(w, B.least), w - B.lean)), share = max(1 - B.turn / B.least, 1 - B.turn / turns)
        var angle = Double.pi / 2, long = w / quarter, wall = 0.0, aside = 0.0
        if h <= w {
            var low = 0.0
            for _ in 0 ..< 30 { let a = (low + angle) / 2, t = turn(a); if t.down * w < h * t.on { low = a } else { angle = a } }
            long = w / turn(angle).on
        } else {
            // A quarter turn goes as far down as on.
            long = Pace.mix(long, min(long, turns / quarter), min(1, (h / w - 1) / 0.35))
            (wall, aside) = (h - long * quarter, w - long * quarter)
        }
        let first = long * share
        var at = [CGPoint.zero], angles = [0.0], last = 0.0
        func go(_ far: Double, _ angle: Double) {
            // A piece of a circle between two points: its chord goes where it goes in the middle.
            let l = at.last!, d = far - last, m = (angle + angles.last!) / 2
            at.append(CGPoint(x: l.x + d * cos(m), y: l.y + d * sin(m))); angles.append(angle); last = far
        }
        for i in 1 ... n { go(first * Double(i) / Double(n), angle * turned(Double(i) / Double(n))) }
        if wall > 0 { for i in 1 ... n { go(first + wall * Double(i) / Double(n), angle) } }
        for i in 1 ... n { go(first + wall + (long - first) * Double(i) / Double(n), angle * (1 - turned(Double(i) / Double(n)))) }
        // What the short pieces lack to the end is far less than a pixel.
        let end = at.last!, kx = (w - aside) / end.x, ky = h > 0 ? h / max(1e-9, end.y) : 0
        for i in at.indices {
            let t = min(1, max(0, at[i].y / max(1e-9, end.y))), slope = h > 0 ? aside * 6 * t * (1 - t) / h : 0
            at[i] = CGPoint(x: kx * at[i].x + aside * t * t * (3 - 2 * t), y: ky * at[i].y)
            angles[i] = atan2(sin(angles[i]), cos(angles[i]) + slope * sin(angles[i]))
        }
        if back { at = at.reversed().map { CGPoint(x: w - $0.x, y: h - $0.y) }; angles.reverse() }
        let down = y1 >= y0 ? 1.0 : -1
        var out: [Node] = []
        for (p, a) in zip(at, angles) {
            let q = CGPoint(x: x0 + p.x, y: y0 + down * p.y)
            out.append(Node(at: q, angle: down * a, far: out.last.map { $0.far + hypot(q.x - $0.at.x, q.y - $0.at.y) } ?? 0))
        }
        return .bend(out)
    }

    /// A strand leaves a line at `x0` and runs beside it to `x1`. `up`: it is back, and its end closes into the line as this goes to 1, both bends alike.
    /// One that has just left has its whole bend at once.
    static func strand(_ x0: Double, _ y0: Double, _ y1: Double, _ x1: Double, bend: Double = Design.Lines.Bend.wide, up: Double? = nil) -> Way {
        guard let up else {
            let from = min(x0, x1 - bend)
            return Way(parts: [Self.bend(from, y0, from + bend, y1), .flat(from: from + bend, to: x1, y: y1)])
        }
        let b = min(bend, max(0.1, (x1 - x0) / 2))
        return Way(parts: [Self.bend(x0, y0, x0 + b, y1), .flat(from: x0 + b, to: x1 - b, y: y1), Self.bend(x1 - b, y1, x1, Pace.mix(y1, y0, up), back: true)])
    }
}
