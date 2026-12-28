import AppKit

// A held Enter, the same on every sheet: no colour anywhere; the lower edge of the black gives way, and its lowest part
// turns into clear glass, full at the edge and softly back to black further up. This file is what the black does; the glass itself is the system's,
// laid under it by the window for as long as the hold lasts (window/Glass.swift, `GlazePane`).

/// Where the glass lies while Enter is held, in points of what draws it, from its upper left corner.
struct Glaze: Equatable {
    /// The lowest part of the black: as wide as it, from where it is pitch black down to its edge.
    var frame: CGRect
    /// Of the black's lower corners.
    var corner: Double
    /// The black itself, with its bend. The glass ends where it ends.
    var cut: CGPath
    /// The share of the black that turns into glass, counted up from `frame.maxY`, and how far the hold is: for what else fades with it.
    var reach = 0.0, strength = 0.0
    /// How high over the lower edge the lowest words end: down to there the black keeps most of itself, and under them it opens.
    var foot = 0.0

    func moved(by x: Double) -> Glaze {
        var t = CGAffineTransform(translationX: x, y: 0)
        return Glaze(frame: frame.offsetBy(dx: x, dy: 0), corner: corner, cut: cut.copy(using: &t) ?? cut, reach: reach, strength: strength, foot: foot)
    }

    /// How far up it reaches in a black that is `whole` high and hangs `high` below the strip.
    static func reach(_ high: Double, of whole: Double) -> Double { let h = Design.Hold.self; return max(0, min(max(h.reach, whole * h.share), high * h.part)) }
    /// How much of the black is left so far over its lower edge, at this strength of the hold: nothing at the rim, opening fast and softly under the
    /// lowest words, `level` of it where they end (`foot` over the edge), and all of it where the run ends. The same over the whole width.
    static func black(_ over: Double, reach: Double, strength: Double, foot: Double, level: Double = Design.Hold.level) -> Double {
        guard reach > 0 else { return 1 }
        func soft(_ x: Double) -> Double { let s = max(0, min(1, x)); return s * s * (3 - 2 * s) }
        let run = reach * Design.Hold.run, foot = max(1, min(foot, run * Design.Hold.low))
        let left = over < foot ? level * soft(over / foot) : level + (1 - level) * soft((over - foot) / max(1, run - foot))
        return 1 - strength * (1 - left)
    }
    /// How bright the ground is there over a white page, of 1: what the black and the dark in the glass let through.
    static func ground(_ over: Double, reach: Double, strength: Double, foot: Double) -> Double { (1 - black(over, reach: reach, strength: strength, foot: foot)) * (1 - Design.Hold.dark) }
}

/// The black gets clear towards its lower edge: a mask for whatever is black there.
final class Thaw: CAGradientLayer {
    @MainActor static let slope = (0 ... 28).map { Double($0) / 28 * Design.Hold.run }
    @MainActor private var drawn: [Double] = []

    /// Over a layer that is black between `left` and `right`, down to `bottom` in its own points. `strength`: 0 leaves it black, 1 is clear at the edge.
    @MainActor func lie(left: Double, right: Double, bottom: Double, reach: Double, strength: Double, foot: Double) {
        let top = min(-40, bottom - reach * Design.Hold.run - 40), low = bottom + 40, high = low - top
        let all = [left, right, bottom, reach, strength, foot]
        guard all != drawn else { return }
        drawn = all
        if delegate == nil { delegate = Still.one }
        frame = CGRect(x: left - 80, y: top, width: right - left + 160, height: high)
        colors = [CGColor(gray: 0, alpha: 1)] + Self.slope.map { CGColor(gray: 0, alpha: Glaze.black($0 * reach, reach: reach, strength: strength, foot: foot)) }.reversed() + [CGColor(gray: 0, alpha: 1 - strength)]
        locations = [0] + Self.slope.reversed().map { NSNumber(value: (bottom - $0 * reach - top) / high) } + [1]
    }
}

/// The light of a thick piece of glass along the lower edge of the black: a hint of a line on the edge itself, never a white outline, and a fainter one where its bent band ends,
/// the same all along and around both corners, a little brighter on the crest of the bend. Only while Enter is held, and only for a glass that is thick.
final class Slab: Bare {
    @MainActor private let fade = CAGradientLayer(), light = CAGradientLayer(), lines = Bare(), outer = CAShapeLayer(), inner = CAShapeLayer(), ends = CAGradientLayer()
    @MainActor private var drawn: [Double] = []

    /// `outline`: of the black, in the points of the layer this lies in.
    @MainActor func lie(_ outline: CGPath, left: Double, right: Double, bottom: Double, reach: Double, strength: Double) {
        let thick = Design.Hold.thickness, all = [left, right, bottom, reach, strength, Double(outline.boundingBoxOfPath.minY), Double(outline.currentPoint.y)]
        isHidden = thick <= 0 || strength <= 0.002
        guard !isHidden else { return }
        if light.superlayer == nil {
            for l in [fade, light, outer, inner, ends] as [CALayer] { l.delegate = Still.one }
            // The inner line has an end of its own: it goes up the sides beside the rim and is gone before the outer one.
            inner.mask = ends
            (ends.startPoint, ends.endPoint, ends.colors, ends.locations) = (CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1), [0, 0, 1, 1].map { CGColor(gray: 0, alpha: $0) }, [0, 0.45, 0.85, 1])
            addSublayer(light)
            (mask, light.mask) = (fade, lines)
            lines.addSublayer(inner); lines.addSublayer(outer)
            for (l, w, a) in [(outer, 1.0, 0.1), (inner, 1.0, 0.04)] { (l.fillColor, l.strokeColor, l.lineWidth) = (nil, CGColor(gray: 0, alpha: a), w) }
            (light.startPoint, light.endPoint) = (CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5))
            light.colors = [0.95, 0.82, 0.82, 1, 0.82, 0.82, 0.95].map { CGColor(gray: 1, alpha: $0) }
            light.locations = [0, 0.05, 0.32, 0.5, 0.68, 0.95, 1]
            (fade.startPoint, fade.endPoint) = (CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1))
            fade.colors = [0, 0, 1, 1].map { CGColor(gray: 0, alpha: $0) }
            fade.locations = [0, 0.15, 0.7, 1]
        }
        opacity = Float(strength)
        guard all != drawn else { return }
        drawn = all
        let high = reach + 2, box = CGRect(x: left - 2, y: bottom - reach, width: right - left + 4, height: high), band = Design.Hold.band * thick
        frame = box
        for l in [fade, light, lines, ends] { l.frame = CGRect(origin: .zero, size: box.size) }
        let mid = (left + right) / 2, narrow = max(0.1, 1 - 2 * band / max(1, right - left))
        var here = CGAffineTransform(translationX: -box.minX, y: -box.minY)
        // Inside the rim by the band all round: narrower about the middle, and higher.
        var up = CGAffineTransform(translationX: mid - box.minX, y: -box.minY - band).scaledBy(x: narrow, y: 1).translatedBy(x: -mid, y: 0)
        (outer.path, inner.path) = (outline.copy(using: &here), outline.copy(using: &up))
    }
}
