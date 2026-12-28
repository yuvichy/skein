import Foundation

// What a line says besides that it runs: every step is a bead on it, as long as it lasted. Pure: the same steps at the same time give the same beads, and between two
// moments close to each other nothing jumps, so the render server can move them from one to the next.

/// The beads of one line, right of the fold; left of it a point holds minutes.
struct Beads: Equatable {
    enum Shade: CaseIterable { case write, run, read }
    struct Bead: Equatable { var shade: Shade, from: Double, to: Double, high: Double }

    /// In the order in which they began.
    var acts: [PageInput.Act]
    var isPurple = false
    /// `was`, `moved`: its line closes up from there since then.
    var y: Double, was: Double? = nil, moved = -Double.infinity, high: Double
    /// The line's end, and how far before it the running step and the finished ones stop.
    var end: Double, running: Double, clear: Double
    /// Nothing stands left of this; nor so many points after the moment at which the line began.
    var low: Double, since: Double, lead: Double
    /// When the line ended, if it did.
    var stopped: Double?
    /// Results have their place to themselves.
    var avoids: [Double] = []
    var commits: [Double] = []
    /// Where an agent or a command left the line: the fork is the mark of the step that started it.
    var forks: [Double] = []
    /// How wide the half hour is.
    var wide: Double

    private func at(_ s: Double, _ t: Double) -> Double { end - Lines.away(t - s, wide) }

    func y(_ t: Double) -> Double { Pace.mix(was ?? y, y, Pace.ease((t - moved) / Design.Lines.threads.closes)) }

    /// One for each step, in their order; what is not seen has no height. Where there is no room for two, the one that lasted longer or changed something stays:
    /// that never turns round, so a new step moves its neighbours at most, and never the whole row.
    func at(_ t: Double) -> [Bead] {
        typealias D = Design.Bead
        let stop = stopped.map { min(end, at($0, t)) - clear }, last = stop ?? end - clear, head = stop ?? end - running
        let begin = min(at(since, t), end) + lead, low = max(low, begin)
        // What has its place already, and how firmly.
        var taken = avoids.filter { $0 <= t }.map { s in let x = min(at(s, t), end - 2.7 - Design.Result.clear - Design.Result.half); return (from: x - D.away, to: x + D.away, k: 1.0) }
        taken += commits.filter { $0 <= t }.map { s in let x = at(s, t); return (from: x - D.away / 2, to: x + D.away / 2, k: 1.0) }
        var out = acts.map { x in
            // Unseen it waits where it belongs, so that it comes there and not from somewhere else.
            let c = max(low, min((min(at(x.from, t), head) + min(x.to.map { at(max($0, x.from), t) } ?? head, head)) / 2, head - high / 2))
            return Bead(shade: shade(x), from: c, to: c, high: 0)
        }
        for i in acts.indices.sorted(by: { (rank(acts[$0], t), acts[$0].from, $0) > (rank(acts[$1], t), acts[$1].from, $1) }) {
            let x = acts[i]
            // What failed left nothing: the line is plain there, and the words count it.
            guard x.from <= t, !x.failed || x.to == nil, !forks.contains(where: { abs($0 - x.from) <= 2 }) else { continue }
            // What it saved is a green bead; that is its mark.
            let saved = isCommit(x) ? x.went.map { 1 - Pace.ease((t - $0) / D.grows) } ?? 0 : 1
            // Where it is in time. The running one reaches the dot; when it is over it lets go of it.
            let over = x.to.map { max($0, x.from) }.flatMap { $0 <= t ? $0 : nil }
            let to = over.map { Pace.mix(head, min(at($0, t), last), Pace.ease((t - (x.went ?? $0)) / D.lets)) } ?? head
            guard to + high / 2 > max(self.low, begin - 0.9) else { continue }
            let from = min(at(x.from, t), to), middle = (from + to) / 2, most = over == nil ? head : max(last, to)
            // No shorter than it is high.
            var b = min(max(to, middle + high / 2), most), a = min(from, middle - high / 2, b - high), k = (x.came.map { Pace.ease((t - $0) / D.grows) } ?? 1) * saved
            if a < begin {
                // What began with the line stands at its beginning.
                a = begin
                if b < begin + high { k *= (1 - Pace.ease((begin - b) / 0.9)) * min(1, max(0, (most - begin - high) / 2)); b = begin + high }
            }
            if a < low {
                // What leaves over the fold gets smaller.
                a = low
                if b - low < high { k *= max(0, (b - low) / high); b = (low + b + high) / 2; a = b - high }
            }
            let (a0, b0) = (a, b)
            for q in taken where q.from < b0 && q.to > a0 {
                // It gives way to the side where more of it is, and while one passes the other to both, or it would jump.
                let right = Pace.ease((q.from + q.to - a0 - b0) / 2.4 + 0.5)
                (a, b) = (max(a, Pace.mix(a0, max(a0, q.to), q.k * (1 - right))), min(b, Pace.mix(b0, min(b0, q.from), q.k * right)))
            }
            if b - a < high {
                // It moves aside a little, and before it has gone far both are one.
                let less = high - (b - a), side = ((a - a0) - (b0 - b)) / max(1e-9, (a - a0) + (b0 - b)), c = (a + b) / 2 + less / 2 * side
                k *= 1 - Pace.ease((less - 0.3) / 0.9)
                (a, b) = (c - high / 2, c + high / 2)
            }
            // Beside a fork there is no dot; what lasts longer runs on through it.
            let long = Pace.ease((b - a - 2 * high) / high)
            for f in forks where long < 1 && f <= t { k *= max(long, Pace.ease((max(a - at(f, t), at(f, t) - b) - D.fork + 1))) }
            guard k > 0.01 else { continue }
            taken.append((a - D.gap, b + D.gap, k))
            // Round, and as it comes and goes it is a smaller one.
            let less = high / 2 * (1 - k)
            (out[i].from, out[i].to, out[i].high) = (a + less, b - less, high * k)
        }
        return isPurple ? joined(out, head) : out
    }

    /// Softly around the limit, so that nothing jumps as they come closer to each other.
    private func joined(_ all: [Bead], _ head: Double) -> [Bead] {
        var out = all, before = 0.0
        func near(_ x: Double) -> Double { 1 - Pace.ease(x - Design.Bead.joins + 0.5) }
        let its = all.indices.filter { all[$0].high > 0 }.sorted { all[$0].from < all[$1].from }
        for (n, i) in its.enumerated() {
            let next = n + 1 < its.count ? its[n + 1] : nil, gap = next.map { all[$0].from - all[i].to } ?? .infinity, close = near(gap) * (next.map { min(all[$0].high, all[i].high) / high } ?? 0)
            if let next, gap > 0 { out[i].to = Pace.mix(all[i].to, all[next].from, close) }
            // A round one stands in its middle, one that runs at the dot.
            let less = max(0, all[i].to - all[i].from - all[i].high) * near(all[i].to - all[i].from) * (1 - max(close, before)), atDot = all[i].to >= head - 0.01
            out[i].from += atDot ? less : less / 2
            if !atDot { out[i].to -= less / 2 }
            before = close
        }
        return out
    }

    /// In seconds: how long it lasted, and what it did counts as some more.
    private func rank(_ x: PageInput.Act, _ t: Double) -> Double {
        guard let to = x.to, to <= t else { return .infinity }
        return to - x.from + (x.kind == .write ? 8 : x.kind == .run ? 2 : 0)
    }

    private func isCommit(_ x: PageInput.Act) -> Bool { x.to.map { to in commits.contains { $0 >= x.from - 0.5 && $0 <= to + 1.5 } } ?? false }
    private func shade(_ x: PageInput.Act) -> Shade {
        switch x.kind { case .write: .write; case .run: .run; case .read, .ask: .read }
    }
}

extension PageInput.Act {
    /// The steps as they are now, with when each was first seen, and when it was first seen to be over: what is learned late still comes softly.
    static func told(_ old: [PageInput.Act], _ new: [PageInput.Act], at now: Double) -> [PageInput.Act] {
        var j = 0
        return new.map { x in
            var x = x
            while j < old.count, old[j].from < x.from { j += 1 }
            if j < old.count, old[j].from == x.from {
                (x.came, x.went) = (old[j].came, x.to == nil ? nil : old[j].to == nil ? now : old[j].went)
                j += 1
            } else { x.came = now }
            return x
        }
    }
}
