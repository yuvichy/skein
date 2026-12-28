import AppKit

// The windows of the edge that answers the pointer (Swell.swift): one on every screen, under the strip's own and under open menus. They only
// show; a click goes through them. Nothing runs before the pointer is so near that something can be seen.

@MainActor final class SwellPanels {
    /// The black that hangs on this screen now, and whether it may answer: an open sheet does not.
    typealias Black = (body: Swell.Body, answers: Bool)
    private let black: (ScreenFacts) -> Black
    private(set) var all: [SwellPanel] = []
    /// Tests have their own.
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }

    init(_ black: @escaping (ScreenFacts) -> Black) { self.black = black }

    /// On these screens and no others. `isStill`: reduced motion, the haze without the swell. None: it is off, or nobody can see it.
    func show(on screens: [ScreenFacts], isStill: Bool) {
        for p in all where !screens.contains(where: { p.isOn($0) }) { p.end() }
        all = screens.map { s in all.first { $0.isOn(s) } ?? SwellPanel(s, { [weak self] in self?.pointer() ?? .zero }, { [weak self] s in self?.black(s) ?? (Swell.Body(s), false) }) }
        for p in all { p.isStill = isStill; if !p.isUp { p.up() } }
        look()
    }
    /// The strip changed, a sheet opened or closed, or the pointer moved.
    func look() { for p in all { p.look() } }
}

final class SwellPanel: HubPanel {
    private let facts: ScreenFacts, pointer: () -> CGPoint, black: (ScreenFacts) -> SwellPanels.Black
    let stage: SwellStage
    fileprivate(set) var isStill = false
    private var link: CADisplayLink?, last: Double?
    var isRunning: Bool { link != nil }

    fileprivate init(_ s: ScreenFacts, _ pointer: @escaping () -> CGPoint, _ black: @escaping (ScreenFacts) -> SwellPanels.Black) {
        (facts, self.pointer, self.black, stage) = (s, pointer, black, SwellStage(scale: s.scale))
        super.init(level: -1)
        // It hears the pointer all the same. In use in Electron (setIgnoreMouseEvents with forward).
        ignoresMouseEvents = true
        acceptsMouseMovedEvents = true
        // As in the stage's window: the layer is the app's own, and the system only sets its size.
        let box = NSView(), hearing = Hearing(stage.layer) { [weak self] in self?.moved() }
        hearing.autoresizingMask = [.width, .height]
        contentView = box
        box.addSubview(hearing)
        setAccessibilityHidden(true)
    }

    fileprivate func isOn(_ s: ScreenFacts) -> Bool { s.frame == facts.frame && s.scale == facts.scale }

    /// From the screen's upper left corner; nil when the pointer is on another screen.
    private var place: CGPoint? {
        let p = pointer(), f = facts.frame
        // At the very top the pointer stands on the edge itself.
        return f.insetBy(dx: 0, dy: -1).contains(p) ? CGPoint(x: p.x - f.minX, y: max(0, f.maxY - p.y)) : nil
    }

    /// The pointer moved in this window, which can be far from the black. While something moves it is asked for at each picture anyway.
    private func moved() {
        guard link == nil, let p = place, p != seenAt else { return }
        seenAt = p
        look()
    }
    private var seenAt: CGPoint?

    fileprivate func look() {
        guard isUp else { return }
        let (body, answers) = black(facts)
        if link == nil { lie(over: body) }
        guard link == nil, !stage.isFlush || answers && place.map(body.field.contains) == true, let view = contentView else { return }
        last = nil
        link = view.displayLink(target: self, selector: #selector(turn))
        let rate = Float(Design.Swell.rate)
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: rate / 2, maximum: rate, preferred: rate)
        link?.add(to: .main, forMode: .common)
    }

    /// It is as large as the field in which the pointer counts, and stays where it is while something moves.
    private func lie(over b: Swell.Body) {
        let f = facts.frame, field = b.field.integral.intersection(CGRect(origin: .zero, size: f.size))
        lie(on: CGRect(x: f.minX + field.minX, y: f.maxY - field.maxY, width: field.width, height: field.height))
        put()
    }
    private func put() { if let c = stage.canvas { stage.layer.position = CGPoint(x: facts.frame.minX + c.frame.minX - frame.minX, y: 0) } }

    @objc private func turn(_ l: CADisplayLink) {
        if tick(l.targetTimestamp) { return }
        link?.invalidate()
        link = nil
        // The strip may have another width than when it began.
        lie(over: black(facts).body)
    }

    /// One picture. False when all rests.
    @discardableResult func tick(_ now: Double) -> Bool {
        let (body, answers) = black(facts), t = min(max(0, now - (last ?? now - 1 / Design.Swell.rate)), 0.05)
        let isWider = stage.swell.map { $0.body != body } ?? false
        last = now
        defer { put() }
        return stage.tick(t, body, pointer: answers ? place : nil, opens: !answers, isStill: isStill) || isWider
    }

    fileprivate func end() {
        link?.invalidate()
        link = nil
        down()
    }

    /// Hears when the pointer comes, moves there and leaves, also while something is dragged.
    private final class Hearing: NSView {
        private let heard: () -> Void
        init(_ layer: CALayer, _ heard: @escaping () -> Void) {
            self.heard = heard
            super.init(frame: .zero)
            let root = Bare()
            root.isGeometryFlipped = true
            root.addSublayer(layer)
            self.layer = root
            wantsLayer = true
        }
        required init?(coder: NSCoder) { nil }
        override var isFlipped: Bool { true }
        override func updateTrackingAreas() {
            for a in trackingAreas { removeTrackingArea(a) }
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited, .mouseMoved, .enabledDuringMouseDrag], owner: self))
            super.updateTrackingAreas()
        }
        override func mouseEntered(with event: NSEvent) { heard() }
        override func mouseExited(with event: NSEvent) { heard() }
        override func mouseMoved(with event: NSEvent) { heard() }
    }
}
