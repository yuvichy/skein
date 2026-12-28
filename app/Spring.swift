import Foundation

/// A value on its way to `to`. Solved exactly for every time step, so it moves the same at 60 and 120 pictures a second,
/// and it keeps its speed when `to` changes on the way.
struct Spring: Equatable {
    var x: Double
    var v = 0.0
    var to: Double
    var motion = Design.Motion.settle

    init(_ x: Double) { (self.x, to) = (x, x) }

    var rests: Bool { x == to && v == 0 }

    /// Reduced motion: it is there at once.
    mutating func go(_ to: Double, _ motion: Design.Motion = .settle, jump: Bool = false) {
        (self.to, self.motion) = (to, motion)
        if jump { (x, v) = (to, 0) }
    }

    mutating func step(_ t: Double, near: Double = 0.04, slow: Double = 0.6) {
        guard !rests, t > 0 else { return }
        let w = 2 * Double.pi / motion.response, z = motion.damping, y = x - to
        if z < 1 {
            let d = w * (1 - z * z).squareRoot(), e = exp(-z * w * t), c = cos(d * t), s = sin(d * t)
            x = to + e * (y * c + (v + z * w * y) / d * s)
            v = e * (v * c - (z * w * v + w * w * y) / d * s)
        } else {
            let b = v + w * y, e = exp(-w * t)
            x = to + (y + b * t) * e
            v = (v - w * b * t) * e
        }
        if abs(x - to) < near, abs(v) < slow { (x, v) = (to, 0) }
    }
}
