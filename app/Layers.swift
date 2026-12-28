import AppKit

// The layers of the stage. None of them animates by itself.

/// A strength on its way, in a straight line.
struct Fade: Equatable {
    private var from: Double, to: Double, at = 0.0, length = Design.Time.fade
    init(_ x: Double) { (from, to) = (x, x) }
    mutating func go(_ to: Double, _ now: Double, _ length: Double = Design.Time.fade, jump: Bool = false) {
        if jump { self = Fade(to); return }
        guard to != self.to else { return }
        (from, self.to, at, self.length) = (self.at(now), to, now, length)
    }
    func at(_ now: Double) -> Double { from == to ? to : from + (to - from) * min(1, max(0, (now - at) / length)) }
    func rests(_ now: Double) -> Bool { from == to || now >= at + length }
}

class Bare: CALayer {
    override func action(forKey event: String) -> CAAction? { nil }
}

/// The same for layers of other classes.
final class Still: NSObject, CALayerDelegate {
    nonisolated(unsafe) static let one = Still()
    func action(for layer: CALayer, forKey event: String) -> CAAction? { NSNull() }
}

extension CALayer {
    var all: [CALayer] { [self] + (sublayers ?? []).flatMap(\.all) }
}

/// One line or paragraph. Drawn once, then only moved.
class PieceLayer: Bare {
    @MainActor private(set) var piece = Piece(key: "", frame: .zero)
    @MainActor fileprivate var look = Design.strip
    @MainActor var scale = Spring(1), alpha = Fade(1)
    @MainActor private var dx = Spring(0), dy = Spring(0)
    /// Around the text, for what sticks out of its box.
    private static let edge = 2.0

    @MainActor var shown: CGPoint { CGPoint(x: piece.frame.minX + dx.x, y: piece.frame.minY + dy.x) }
    @MainActor var rests: Bool { dx.rests && dy.rests && scale.rests }
    @MainActor var size: (points: Double, baseline: Double)? { piece.runs.first.map { let t = Design.type($0.face); return (t.size, t.baseline) } }

    @MainActor func show(_ p: Piece, _ look: Design.Look, _ size: CGSize? = nil) {
        let isSame = p.runs == piece.runs && p.kind == piece.kind && p.frame.size == piece.frame.size && look.ink == self.look.ink && look.second == self.look.second
        (piece, self.look) = (p, look)
        let s = size ?? p.frame.size, e = Self.edge
        let box = CGRect(x: -e, y: -e, width: s.width + 2 * e, height: s.height + 2 * e)
        if bounds != box {
            bounds = box
            // Position is where the text begins, and it grows out of that point.
            anchorPoint = CGPoint(x: e / box.width, y: e / box.height)
        }
        contentsFormat = .RGBA8Uint
        if !isSame || contents == nil { setNeedsDisplay() }
    }

    @MainActor func rest() { (dx, dy, scale) = (Spring(0), Spring(0), Spring(1)) }
    @MainActor func travel(x: Double, y: Double, scale s: Double) {
        dx.x = abs(x) > 0.3 ? x : 0; dy.x = abs(y) > 0.3 ? y : 0; scale.x = s
        if dx.x == 0 { dx.v = 0 }
        if dy.x == 0 { dy.v = 0 }
    }
    @MainActor func step(_ d: Double) { dx.step(d); dy.step(d); scale.step(d, near: 0.002, slow: 0.01) }
    @MainActor func draw(_ strength: Double) {
        position = shown
        opacity = Float(strength)
        setAffineTransform(scale.x == 1 ? .identity : CGAffineTransform(scaleX: scale.x, y: scale.x))
    }

    override func draw(in c: CGContext) {
        // Core Animation calls this on the main thread, but does not say so.
        nonisolated(unsafe) let me = self, c = c
        MainActor.assumeIsolated { me.paint(c) }
    }

    @MainActor private func paint(_ c: CGContext) {
        switch piece.kind {
        case .text: for r in piece.runs { Type.draw(r.set, r.face, look.color(r.ink), x: r.x, y: r.y, in: c) }
        case let .meter(part):
            let box = CGRect(origin: .zero, size: piece.frame.size), round = box.height / 2
            for (color, width) in [(look.track, box.width), (look.ink.withAlphaComponent(0.9), box.width * part)] where width > 0 {
                c.setFillColor(color.cgColor)
                c.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: max(width, box.height), height: box.height), cornerWidth: round, cornerHeight: round, transform: nil))
                c.fillPath()
            }
        case let .field(isUsed, hasBar): if let r = piece.runs.first { field(r, isUsed: isUsed, hasBar: hasBar, c) }
        case .spinner: break
        }
    }
}

/// Draws what a real text field shows in the app, for pictures.
extension PieceLayer {
    @MainActor fileprivate func field(_ r: Run, isUsed: Bool, hasBar: Bool, _ c: CGContext) {
        let line = Design.type(r.face).line, set = r.set, room = r.face == .page ? piece.frame.height : piece.frame.height - Design.Space.row + line, hidden = CGFloat(set.lines.count) * line - room
        // On the black a field has no rule: it has a surface or a line of its own.
        if !isUsed, !hasBar {
            c.setFillColor(look.rule.cgColor)
            c.fill(CGRect(x: 0, y: piece.frame.height - 3 - Design.hairline, width: piece.frame.width, height: Design.hairline))
        }
        c.saveGState()
        if isUsed, hidden > 0 { c.clip(to: CGRect(x: -2, y: r.y, width: r.width + 4, height: room)) }
        Type.draw(set, r.face, look.color(r.ink), x: r.x, y: r.y - max(0, hidden), in: c)
        if isUsed, hidden > 0 {
            // Its start fades out under the edge.
            c.setBlendMode(.destinationIn)
            let g = CGGradient(colorsSpace: nil, colors: [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 1)] as CFArray, locations: [0, 1])!
            c.drawLinearGradient(g, start: CGPoint(x: 0, y: r.y), end: CGPoint(x: 0, y: r.y + Design.fieldFade), options: [.drawsAfterEndLocation])
        }
        c.restoreGState()
        if isUsed {
            let x = r.ink == .ink ? set.lines.last?.width ?? 0 : 0
            c.setFillColor(look.ink.cgColor)
            c.fill(CGRect(x: r.x + x + 0.5, y: r.y + room - line + 2, width: 1, height: line - 4))
        }
    }
}

/// Claude's own sign beside something that works. The system turns it, so it costs the app nothing, and all of them
/// keep the same time.
final class SpinnerLayer: PieceLayer {
    @MainActor private lazy var wheel: Bare = {
        let wheel = Bare(), d = Design.spinnerSize
        wheel.frame = CGRect(x: 0, y: 0, width: d, height: d)
        for (i, strength) in Design.spinnerArms.enumerated() {
            let arm = Bare()
            arm.bounds = CGRect(x: 0, y: 0, width: Design.spinnerArm, height: d)
            arm.position = CGPoint(x: d / 2, y: d / 2)
            arm.cornerRadius = Design.spinnerArm / 2
            arm.opacity = Float(strength)
            arm.setAffineTransform(CGAffineTransform(rotationAngle: Double(i) * .pi / 3))
            arm.allowsEdgeAntialiasing = true
            wheel.addSublayer(arm)
        }
        addSublayer(wheel)
        return wheel
    }()

    @MainActor func dress(_ color: NSColor, reducedMotion: Bool) {
        for arm in wheel.sublayers ?? [] { arm.backgroundColor = color.cgColor }
        let turn = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        turn.values = (0 ..< 6).map { Double($0) * .pi / 3 }
        turn.calculationMode = .discrete
        turn.duration = reducedMotion ? Design.Time.turnReduced : Design.Time.turn
        turn.repeatCount = .infinity
        // Counted from the same moment everywhere, so that a new one does not start again.
        turn.beginTime = 0.001
        turn.isRemovedOnCompletion = false
        wheel.add(turn, forKey: "turn")
    }
}

/// The time of a countdown as thin ticks under the camera: those that are left are lit, the front one fully. As plain as it can be until
/// the new look is chosen.
final class RulerLayer: Bare {
    private var shown = -1
    @MainActor private lazy var ticks: [Bare] = (0 ..< Design.Ruler.ticks).map { n in
        let r = Design.Ruler.self, t = Bare(), height = n % r.each == 0 ? r.tall : r.short
        t.frame = CGRect(x: Double(n) * r.step, y: 0, width: Design.hairline, height: height)
        t.backgroundColor = NSColor.white.cgColor
        addSublayer(t)
        return t
    }
    @MainActor func show(_ part: Double) {
        let lit = Int((part * Double(Design.Ruler.ticks)).rounded(.up))
        guard lit != shown else { return }
        shown = lit
        for (n, t) in ticks.enumerated() { t.opacity = n < lit - 1 ? 0.7 : n == lit - 1 ? 1 : 0.3 }
    }
}

final class BlockLayer: Bare {
    @MainActor var block: Block?
    @MainActor var pieces: [String: PieceLayer] = [:]
    /// How much of it is still covered from below.
    @MainActor var clip = Spring(0)
    @MainActor private var dy = Spring(0)
    @MainActor var waits = 0.0

    @MainActor var shown: CGPoint { CGPoint(x: 0, y: (block?.frame.minY ?? 0) + dy.x) }
    @MainActor var rests: Bool { dy.rests && clip.rests }
    @MainActor func rest() { (dy, clip) = (Spring(0), Spring(0)) }
    /// How far it is from its place.
    @MainActor var away: Double { dy.x }
    /// It hangs at the pointer, over the others, until it is let go. Then it goes to its place.
    @MainActor private(set) var hangs = false
    @MainActor func hold(_ y: Double?) {
        if let y, let f = block?.frame { (hangs, zPosition, dy) = (true, 1, Spring(y - f.minY)) } else if hangs { hangs = false; dy.go(0) }
    }
    @MainActor func offset(x: Double, y: Double) { dy.x = abs(y) > 0.3 ? y : 0; if dy.x == 0 { dy.v = 0 } }
    @MainActor func step(_ d: Double, _ now: Double) {
        guard now >= waits else { return }
        let d = min(d, now - waits)
        dy.step(d); clip.step(d)
    }
    @MainActor func draw() {
        guard let f = block?.frame else { return }
        if !hangs, dy.rests { zPosition = 0 }
        let s = Design.Space.self
        anchorPoint = .zero
        bounds = CGRect(x: -s.view, y: -4, width: f.width + 2 * s.view, height: max(0, f.height + 4 - CGFloat(clip.x) + (clip.x > 0.05 ? 0 : 4)))
        position = CGPoint(x: -s.view, y: shown.y - 4)
        masksToBounds = clip.x > 0.05
    }
}

final class ColumnLayer: Bare {
    @MainActor var column = Column(x: 0, width: 0)
    @MainActor var blocks: [String: BlockLayer] = [:]
    @MainActor var scroll = Spring(0)
    @MainActor var lastView: CGFloat = 0
    @MainActor private lazy var fade: CAGradientLayer = { let g = CAGradientLayer(); g.delegate = Still.one; return g }()

    @MainActor func draw(top: CGFloat, view: CGFloat, _ side: Side) {
        let s = Design.Space.self, scrolls = column.reach > 0
        anchorPoint = .zero
        // A line above for what sticks out of the first one.
        bounds = CGRect(x: -s.view, y: scroll.x, width: column.width + 2 * s.view, height: view)
        position = CGPoint(x: column.x - s.view, y: top)
        masksToBounds = scrolls
        guard scrolls, view > 0 else { mask = nil; return }
        if mask == nil { mask = fade }
        let part = Double(Design.Sheet.fade / view), clear = NSColor.clear.cgColor, full = NSColor.black.cgColor
        fade.frame = bounds
        fade.colors = [scroll.x > 1 ? clear : full, full, full, scroll.x + 1 < Double(column.reach) ? clear : full]
        fade.locations = [0, NSNumber(value: part), NSNumber(value: 1 - part), 1]
    }
}
