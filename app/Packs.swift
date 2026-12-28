import Foundation

// The light that runs through a line at work: soft packs, each line with a pace of its own, so that nothing marches in step.
// All of it is a function of the line's name and the time, so any moment can be drawn and nothing has to be remembered.

enum Pace {
    /// A lot from a name: two names that differ in one letter get lots that have nothing in common.
    static func lot(_ id: String, _ n: Int) -> Double {
        var h = UInt32(2166136261) ^ (UInt32(truncatingIfNeeded: n) &* 0x9E3779B1)
        for c in id.utf16 { h = (h ^ UInt32(c)) &* 16777619 }
        h ^= h >> 15; h = h &* 0x2C1B3C6D; h ^= h >> 12; h = h &* 0x297A2D39; h ^= h >> 15
        return Double(h) / 4294967296
    }

    static func ease(_ p: Double) -> Double { p <= 0 ? 0 : p >= 1 ? 1 : p < 0.5 ? 4 * p * p * p : 1 - pow(-2 * p + 2, 3) / 2 }
    static func mix(_ a: Double, _ b: Double, _ p: Double) -> Double { a + (b - a) * p }

    /// How much a line writes at `t`, 0 to 1: it follows the truth softly, up within a quarter of a second, down over one and a half.
    static func level(_ writes: [PageInput.Span], _ t: Double) -> Double {
        var end = 0.0, last: Double?
        for w in writes {
            if w.from > t { break }
            let start = last.map { end * exp(-max(0, w.from - $0) / 1.5) } ?? 0, to = min(t, w.to ?? .infinity)
            end = 1 - (1 - start) * exp(-max(0, to - w.from) / 0.25)
            last = to
        }
        return last.map { end * exp(-(t - $0) / 1.5) } ?? 0
    }

    /// What is learned late does not change what is already on its way: until `now` the old rhythm holds.
    static func joined(_ old: [PageInput.Span], _ new: [PageInput.Span], at now: Double) -> [PageInput.Span] {
        var out = old.filter { $0.from < now }.map { PageInput.Span(from: $0.from, to: min($0.to ?? now, now)) }
        for s in new where (s.to ?? .infinity) > now {
            if let l = out.last, l.to == now, s.from <= now { out[out.count - 1].to = s.to } else { out.append(.init(from: max(s.from, now), to: s.to)) }
        }
        return Array(out.suffix(40))
    }
}

/// The packs of one line, or of one agent in a line that several shared.
struct Stream: Equatable {
    var id: String
    /// Lines beside each other have lanes that differ by 2, and with them speeds that differ by at least 6.5 points a second.
    var lane: Int
    var writes: [PageInput.Span]
    var from: Double, until: Double?
    /// How long its way is, in points.
    var length: Double
    var dense = 1.0

    /// It runs as the other one does, whatever has become of its length.
    func isSame(as x: Stream) -> Bool { var x = x; x.length = length; return x == self }

    struct Pack: Equatable { var at: Double, length: Double, strength: Double }

    var speed: Double { [16.0, 20, 24, 28, 32][((lane % 5) + 5) % 5] * (1 + 0.05 * (Pace.lot(id, 5) - 0.5)) }

    /// Those to be seen between two moments. `at` is where one is at the time 0, counted along the line from its beginning; from there they
    /// only move on with `speed`. One sets out three of its lengths before the line begins, so that none is born in sight.
    func packs(_ t0: Double, _ t1: Double) -> [Pack] {
        var out: [Pack] = []
        let v = speed, look = length / v + 4
        for calm in [false, true] {
            // Two kinds: of a line that writes, and calmer ones, a little fainter and further apart, of a line that runs a tool or whose agents work.
            let id = calm ? id + "~" : id
            // Never further apart than a line can show, so a line at work is never without one. Nothing here may hang on the length of the line: that
            // grows, and all packs would jump.
            let gap = min((26 + 18 * Pace.lot(id, 3)) / dense * (calm ? 1.3 : 1), 48), s = gap / v, phase = Pace.lot(id, 4) * s
            let first = ((max(t0 - look, from) - phase) / s).rounded(.down) - 1, last = ((min(t1, until ?? t1) - phase) / s).rounded(.down)
            guard first <= last, last - first < 5000 else { continue }
            for k in stride(from: first, through: last, by: 1) {
                let n = Int(k)
                if gap <= 34, Pace.lot(id, n &+ 900) < 0.16 { continue }
                let t = phase + k * s + Pace.lot(id, n &+ 300) * 0.5 * s
                if t < from || t > until ?? .infinity || (Pace.level(writes, t) < 0.5) != calm { continue }
                let l = 2.6 + 4 * Pace.lot(id, n &+ 500)
                out.append(Pack(at: -t * v - 3.2 * l, length: l, strength: (0.72 + 0.28 * Pace.lot(id, n &+ 700)) * (calm ? 0.9 : 1)))
            }
        }
        return out
    }

    /// How bright the packs are at `u`, a place that moves with them.
    static func light(_ packs: [Pack], _ u: Double) -> Double {
        var sum = 0.0
        for p in packs {
            let x = (u - p.at) / (p.length * (u < p.at ? 1.25 : 0.8))
            if abs(x) < 4 { sum += p.strength * exp(-x * x / 2) }
        }
        return min(1, sum)
    }

    /// The dot at the end takes each pack that arrives and lets it fade; while its line waits it breathes. Its brightness, as a part of the whole.
    func dot(_ packs: [Pack], _ t: Double, isStill: Bool) -> Double {
        if isStill { return 0.7 }
        let level = Pace.level(writes, t), period = (2.2 + 0.9 * Pace.lot(id, 1)) * 1.6
        let breath = 1 - 0.6 * (1 + cos(2 * .pi * (t / period + Pace.lot(id, 2)))) / 2
        var glow = 0.0
        for p in packs {
            let d = p.at + speed * t - length
            if d > -30, d < 200 { glow += p.strength * (d < 0 ? exp(-d * d / (1.28 * p.length * p.length)) : exp(-d / 22)) }
        }
        glow = min(1, glow)
        return min(1, Pace.mix(0.5 * (0.72 + 0.28 * breath), 0.7, level) + 0.65 * glow)
    }
}
