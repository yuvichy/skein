import AppKit

// The window on the right of the main page is Apple's Liquid Glass (macOS 26): `NSGlassEffectView`, a public class for which the 15.2 SDK has no header, so
// it is found by its name and set by its public keys.
// When the app is built with an SDK that knows the class, the lookup by name can go.

/// The one pane of glass. It costs 32 ms to make, so it is made when the app starts, and then only moved.
@MainActor final class GlassPane {
    static let system = NSClassFromString("NSGlassEffectView") as? NSView.Type
    /// The window. The glass lies in it and ends with it: its own shadow would reach out of the black at the right, where the edge is near, and at no other side.
    let view = NSView()
    let glass: NSView
    /// The system draws a bright line along the edge of its glass. The glass reaches so far under the black around the window, and the window's own
    /// outline in that black (Panel.swift) cuts the line away; what bends beside it stays.
    static let over = 2.0
    private let made: Pane, dark = NSView()
    /// "Reduce transparency" is on: the window is dark by itself, as the system's own glass is then.
    var isOpaque: Bool { didSet { if isOpaque { view.isHidden = true } } }
    var kind: Pane { isOpaque ? .solid : made }
    var sight: Sight { didSet { dark.layer?.backgroundColor = CGColor(gray: 0, alpha: sight.black) } }
    /// Where it lies, counted from the top of what holds it. nil: there is no window.
    private(set) var frame: CGRect?

    /// `type`: the system's glass, if it has one.
    init(_ sight: Sight = .start, type: NSView.Type? = GlassPane.system, isOpaque: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency) {
        (self.sight, self.isOpaque) = (sight, isOpaque)
        dark.wantsLayer = true
        // Never `tintColor`: macOS 27 is reported to draw a dark tint as a solid fill.
        dark.layer?.backgroundColor = CGColor(gray: 0, alpha: sight.black)
        if let type, ["setCornerRadius:", "setStyle:", "setContentView:"].allSatisfy({ type.instancesRespond(to: NSSelectorFromString($0)) }) {
            (glass, made) = (type.init(frame: .zero), .glass)
            // Clear: letters behind it stay letters. Regular (0), which Apple means for text, frosts them; here our own black keeps the words readable.
            glass.setValue(1, forKey: "style")
            glass.setValue(dark, forKey: "contentView")
        } else {
            let blur = NSVisualEffectView()
            (blur.material, blur.blendingMode, blur.state) = (.hudWindow, .behindWindow, .active)
            (glass, made) = (blur, .blur)
        }
        // The window in the main page is dark on every Mac.
        view.appearance = NSAppearance(named: .darkAqua)
        (view.wantsLayer, view.clipsToBounds, view.isHidden) = (true, true, true)
        view.addSubview(glass)
    }

    /// `frame` counts from the top of a view that is `height` high. An empty one: away.
    func lie(on frame: CGRect, corner: Double, under height: Double) {
        let isThere = !frame.isEmpty && !isOpaque
        self.frame = isThere ? frame : nil
        if view.isHidden == isThere { view.isHidden = !isThere }
        guard isThere else { return }
        let f = CGRect(x: frame.minX, y: height - frame.maxY, width: frame.width, height: frame.height)
        let isOther = view.frame != f || corner != round
        let over = made == .glass ? Self.over : 0
        if view.frame != f { view.frame = f; glass.frame = CGRect(origin: .zero, size: f.size).insetBy(dx: -over, dy: -over) }
        if made == .glass {
            if corner != round {
                round = corner
                glass.setValue(corner + over, forKey: "cornerRadius")
                dark.layer?.cornerRadius = corner + over
            }
            // The glass lays itself out late otherwise, a picture behind the black around it.
            if isOther { view.layoutSubtreeIfNeeded() }
        } else if corner != round {
            round = corner
            (glass as? NSVisualEffectView)?.maskImage = Self.mask(Int(corner.rounded()))
        }
    }
    private var round = -1.0

    /// Under a held Enter the window thins out towards the lower edge as the black around it does (`Glaze`), so that both are one glass. nil: as it is.
    func thin(_ g: Glaze?) {
        guard let g, let f = frame, g.strength > 0.002, made == .glass else { if view.layer?.mask != nil { view.layer?.mask = nil }; return }
        let m = fade ?? CAGradientLayer()
        if fade == nil { fade = m; m.delegate = Still.one }
        // The view counts from its lower edge.
        m.frame = CGRect(origin: .zero, size: f.size)
        (m.startPoint, m.endPoint) = (CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1))
        let under = g.frame.maxY - f.maxY
        // The window keeps its whole tint down to where its words end, and is gone at its own lower edge.
        let high = max(1, min(f.height, g.foot - under)), steps = (0 ... 24).map { Double($0) / 24 * high }
        m.colors = steps.map { CGColor(gray: 0, alpha: 1 - g.strength * (1 - Black.ease($0 / high))) } + [CGColor(gray: 0, alpha: 1)]
        m.locations = steps.map { NSNumber(value: $0 / f.height) } + [1]
        if view.layer?.mask !== m { view.layer?.mask = m }
    }
    private var fade: CAGradientLayer?

    private static var masks: [Int: NSImage] = [:]
    private static func mask(_ r: Int) -> NSImage {
        if let m = masks[r] { return m }
        let side = CGFloat(2 * r + 1), c = CGFloat(r)
        let image = NSImage(size: CGSize(width: side, height: side), flipped: false) { box in
            NSBezierPath(roundedRect: box, xRadius: c, yRadius: c).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: c, left: c, bottom: c, right: c)
        image.resizingMode = .stretch
        masks[r] = image
        return image
    }
}

/// The glass under the lower edge of the black while Enter is held (Glaze.swift): the system's clear glass, cut to the black with its bend. It is made
/// when a hold begins and taken away when that is over; nothing of it is there at any other time.
@MainActor final class GlazePane {
    /// Counts from the top, as the stage does, so that the black's own outline cuts it.
    private final class Box: NSView { override var isFlipped: Bool { true } }
    let view: NSView = Box()
    let glass: NSView
    private let dark = NSView(), cut = CAShapeLayer()
    private var lies: Glaze?
    private static let setPath = NSSelectorFromString("_setPath:")
    /// The glass begins higher up, under the pitch black: its upper rim is never seen, and a larger piece has the deeper edge.
    private let tall = 80.0

    /// nil: this Mac has no such glass, and the black stays black.
    init?(type: NSView.Type? = GlassPane.system) {
        guard let type, ["setCornerRadius:", "setStyle:", "setContentView:"].allSatisfy({ type.instancesRespond(to: NSSelectorFromString($0)) }) else { return nil }
        glass = type.init(frame: .zero)
        dark.wantsLayer = true
        dark.layer?.backgroundColor = CGColor(gray: 0, alpha: Design.Hold.dark)
        // Clear, as the window of the main page.
        glass.setValue(1, forKey: "style")
        glass.setValue(dark, forKey: "contentView")
        // A slab: the system's own thicker piece, with a rim that has a width. Not in the headers, so only where it is there.
        if Design.Hold.thickness > 0.5, type.instancesRespond(to: NSSelectorFromString("set_variant:")) { glass.setValue(11, forKey: "_variant") }
        view.appearance = NSAppearance(named: .darkAqua)
        view.wantsLayer = true
        cut.delegate = Still.one
        cut.fillRule = .evenOdd
        view.addSubview(glass)
    }

    /// `g` counts from the top of a view that is `height` high.
    func lie(on g: Glaze, under height: Double) {
        guard g != lies else { return }
        let f = CGRect(x: g.frame.minX, y: height - g.frame.maxY, width: g.frame.width, height: g.frame.height)
        if view.frame != f { view.frame = f; glass.frame = CGRect(x: 0, y: -tall, width: f.width, height: f.height + tall) }
        if g.corner != lies?.corner { glass.setValue(g.corner, forKey: "cornerRadius"); dark.layer?.cornerRadius = g.corner }
        var t = CGAffineTransform(translationX: -g.frame.minX, y: -g.frame.minY)
        cut.path = g.cut.copy(using: &t)
        if view.layer?.mask !== cut { view.layer?.mask = cut }
        // The glass itself has the black's outline, so that its rim and what it bends follow the bend. Not in the headers, so only where it is there.
        if glass.responds(to: Self.setPath), let low = Optional(g.cut.intersection(CGPath(rect: CGRect(x: g.frame.minX - 1, y: g.frame.minY - tall, width: g.frame.width + 2, height: g.frame.height + tall + 1), transform: nil))) {
            var up = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: -g.frame.minX, ty: g.frame.maxY)
            let grow = Design.Hold.over
            let wide = grow > 0 ? low.union(low.copy(strokingWithWidth: 2 * grow, lineCap: .round, lineJoin: .round, miterLimit: 1)) : low
            glass.perform(Self.setPath, with: wide.copy(using: &up))
        }
        lies = g
        // As the window's glass: else it lays itself out a picture late.
        view.layoutSubtreeIfNeeded()
    }
}
