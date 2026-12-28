import AppKit

/// What the app needs to know of a screen. `init(NSScreen)` is the only place that asks the system.
struct ScreenFacts: Equatable {
    var frame: CGRect
    /// The part without menu bar and Dock.
    var visible: CGRect
    /// Height of the camera housing, 0 without one, and the free parts of the menu bar beside it.
    var top: CGFloat
    var left: CGRect?
    var right: CGRect?
    var scale: CGFloat

    var notch: ClosedRange<CGFloat>? {
        guard top > 0, let left, let right, left.maxX < right.minX else { return nil }
        return left.maxX - frame.minX ... right.minX - frame.minX
    }
}

extension ScreenFacts {
    init(_ s: NSScreen) {
        self.init(frame: s.frame, visible: s.visibleFrame, top: s.safeAreaInsets.top, left: s.auxiliaryTopLeftArea, right: s.auxiliaryTopRightArea, scale: s.backingScaleFactor)
    }
}

/// Where strip and sheet stand. All in points from the top left corner of the app's window, whose own corner on the
/// screen is `origin`.
struct Place: Equatable {
    /// Of the window, from the screen's top left corner; and the screen's top left corner in the system's coordinates.
    var origin: CGFloat
    var corner: CGPoint
    var scale: CGFloat
    /// Left and right end of the camera housing; the same point on a screen without one.
    var camera: ClosedRange<CGFloat>
    var band: CGFloat
    /// The sheet's sides, its columns, and how far down it may reach.
    var sheet: ClosedRange<CGFloat>
    var left: Edges
    var right: Edges
    /// A sheet that opened by itself, and its column.
    var ownSheet: ClosedRange<CGFloat>
    var own: Edges
    var lowest: CGFloat
    var hasNotch: Bool

    struct Edges: Equatable { var x: CGFloat, width: CGFloat }
    var width: CGFloat { (sheet.upperBound + Design.Sheet.margin).rounded(.up) }
    /// The strip, and what hangs under it: one width in every state, as far on both sides of the camera.
    var black: ClosedRange<CGFloat> { let d = max(0, (Design.Strip.width - (camera.upperBound - camera.lowerBound)) / 2).rounded(.up); return camera.lowerBound - d ... camera.upperBound + d }
    /// Of the screen.
    var height: CGFloat { lowest + Design.Sheet.below }

    init(_ s: ScreenFacts) {
        let g = Design.Sheet.self
        let notch = s.notch
        // One middle for everything: the camera's, else the screen's; half a point is a whole pixel on most screens.
        func pixel(_ v: CGFloat) -> CGFloat { (v * s.scale).rounded() / s.scale }
        let middle = pixel(notch.map { ($0.lowerBound + $0.upperBound) / 2 } ?? s.frame.width / 2)
        // The strip is as high as the menu bar. A hidden menu bar has no height, then the notch tells it: the bar is one point higher.
        let menu = s.frame.maxY - s.visible.maxY
        band = menu > 0 ? menu : notch != nil ? s.top + 1 : Design.Strip.height
        let width = min(g.width, s.frame.width - 2 * g.beside)
        let from = pixel(min(max(middle - width / 2, g.beside), s.frame.width - g.beside - width)), x = from.rounded(.down), edge = from - x + g.margin
        // The window itself stands on whole points.
        origin = x - g.margin
        corner = CGPoint(x: s.frame.minX, y: s.frame.maxY)
        scale = s.scale
        camera = notch.map { $0.lowerBound - x + g.margin ... $0.upperBound - x + g.margin } ?? middle - x + g.margin ... middle - x + g.margin
        sheet = edge ... edge + width
        // On a small screen both columns give way in the same ratio.
        let text = width - 2 * g.side - g.gutter
        let rightWidth = (text * g.right / (g.left + g.right)).rounded()
        left = Edges(x: edge + g.side, width: text - rightWidth)
        right = Edges(x: edge + width - g.side - rightWidth, width: rightWidth)
        let narrow = min(Design.Own.width, width), start = pixel(max(edge, min((camera.lowerBound + camera.upperBound) / 2 - narrow / 2, edge + width - narrow)))
        ownSheet = start ... start + narrow
        own = Edges(x: start + Design.Own.side, width: narrow - 2 * Design.Own.side)
        lowest = s.frame.height - g.below
        hasNotch = notch != nil
    }

    /// The camera housing is where the strip belongs; without one it hangs in the menu bar of the main screen.
    static func choose(_ all: [ScreenFacts]) -> ScreenFacts? { all.first { $0.notch != nil } ?? all.first }

    /// In full screen a notch keeps its black band, which is where the strip stands. Another screen has the picture there.
    static func shows(_ s: ScreenFacts, isFullScreen: Bool) -> Bool { s.notch != nil || !isFullScreen && s.frame.maxY > s.visible.maxY }

    /// A rectangle of the window in the system's coordinates, which count from the bottom.
    func onScreen(_ r: CGRect) -> CGRect { CGRect(x: corner.x + origin + r.minX, y: corner.y - r.maxY, width: r.width, height: r.height) }
    func inWindow(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x - corner.x - origin, y: corner.y - p.y) }
}
