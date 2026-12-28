import AppKit

/// The beads of one row: one layer for each shade, whose outline the render server moves. The app comes back when a step begins or ends, and else every `ahead` seconds.
@MainActor final class BeadLayer {
    let layer = Bare()
    private var shades: [Beads.Shade: CAShapeLayer] = [:]
    private var laid: [Beads] = [], until = 0.0
    private let scale: Double
    /// Close to each other at first, where something grows; between the later ones a bead strays less than a tenth of a point from its way.
    private static let steps = [0, 0.1, 0.2, 0.3, 0.45, 1, 2, 3.5, 5.5, 8, 11, 14]

    init(scale: Double) { self.scale = scale }

    func show(_ all: [Beads], _ now: Double, _ beat: Beat, isStill: Bool, lasts: Double = 1.5) {
        guard all != laid || !isStill && now + max(1.5, lasts) > until else { return }
        laid = all
        let isYoung = all.contains { $0.moved > now - 0.5 || $0.acts.contains { max($0.came ?? 0, $0.went ?? 0) > now - 0.5 } }
        // What drifts goes a third of a point in a tenth of a second, and nobody sees more pictures of that; what grows wants them.
        let times = isStill ? [now] : Self.steps.prefix(isYoung ? 9 : 12).map { now + $0 }, rate = isYoung ? CAFrameRateRange(minimum: 24, maximum: 30, preferred: 30) : CAFrameRateRange(minimum: 8, maximum: 15, preferred: 10)
        until = times.last!
        let still = isStill ? all.map { b in var b = b; for i in b.acts.indices { (b.acts[i].came, b.acts[i].went) = (nil, nil) }; return b } : all
        let looks = times.map { t in still.map { $0.at(t) } }
        for s in Beads.Shade.allCases {
            // Every picture has the same beads, or nothing could go from one to the next.
            let its = all.indices.flatMap { i in all[i].acts.indices.compactMap { j in looks[0][i][j].shade == s && looks.contains { $0[i][j].high > 0 } ? (i, j) : nil } }
            guard !its.isEmpty else { shades[s]?.removeFromSuperlayer(); shades[s] = nil; continue }
            let l = shades[s] ?? {
                let l = CAShapeLayer()
                (l.delegate, l.contentsScale) = (Still.one, scale)
                layer.addSublayer(l)
                shades[s] = l
                return l
            }()
            l.fillColor = Self.colour(s, isPurple: all[0].isPurple)
            l.glide("path", zip(times, looks).map { t, look in
                let p = CGMutablePath()
                for (i, j) in its { Self.pill(p, look[i][j], still[i].y(isStill ? .infinity : t)) }
                return p
            }, times, beat, isSame: isStill, rate: rate)
        }
    }

    private static func colour(_ s: Beads.Shade, isPurple: Bool) -> CGColor {
        let c = isPurple ? Design.Bead.purple[s]! : Design.Bead.plain[s]!
        return CGColor(srgbRed: c.red / 255, green: c.green / 255, blue: c.blue / 255, alpha: c.alpha)
    }

    /// Always of the same parts, whatever its size.
    private static func pill(_ p: CGMutablePath, _ b: Beads.Bead, _ y: Double) {
        let r = b.high / 2, k = r * 0.5523, a = b.from + r, z = max(a, b.to - r)
        p.move(to: CGPoint(x: a, y: y - r))
        p.addLine(to: CGPoint(x: z, y: y - r))
        p.addCurve(to: CGPoint(x: z + r, y: y), control1: CGPoint(x: z + k, y: y - r), control2: CGPoint(x: z + r, y: y - k))
        p.addCurve(to: CGPoint(x: z, y: y + r), control1: CGPoint(x: z + r, y: y + k), control2: CGPoint(x: z + k, y: y + r))
        p.addLine(to: CGPoint(x: a, y: y + r))
        p.addCurve(to: CGPoint(x: a - r, y: y), control1: CGPoint(x: a - k, y: y + r), control2: CGPoint(x: a - r, y: y + k))
        p.addCurve(to: CGPoint(x: a, y: y - r), control1: CGPoint(x: a - r, y: y - k), control2: CGPoint(x: a - k, y: y - r))
        p.closeSubpath()
    }
}
