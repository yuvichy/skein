import AppKit

// The windows. One shows and never takes a click; two invisible ones lie exactly on strip and sheet and take the pointer.
// So the menu bar beside the strip and everything around the sheet stay free by construction, however the shadow falls.

class HubPanel: NSPanel {
    /// Nothing comes to the screen unless `main.swift` of the installed app says so. A test that forgot to ask for it once
    /// left its windows hanging under the notch while the user worked.
    static var staysHidden = true
    private(set) var isUp = false

    init(level: Int) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // Over the menu bar and its items, under their open menus.
        self.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3 + level)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isExcludedFromWindowsMenu = true
        animationBehavior = .none
        NotificationCenter.default.addObserver(self, selector: #selector(moved), name: NSWindow.didMoveNotification, object: self)
    }

    /// Where it belongs, and how often it was brought back there since it was last told.
    private var place: CGRect?, returns = 0
    func lie(on f: CGRect) {
        // Windows stand on whole points only; asked for half of one, the system would be asked again at every picture.
        let f = f.integral
        if place != f { (place, returns) = (f, 0) }
        if frame != f { setFrame(f, display: false) }
    }
    /// When the screens change macOS sometimes moves a window by itself, such as to under the menu bar. After CodeIsland
    /// (wxtsky/CodeIsland, PanelWindowController.windowDidMove, commit cf5b429, MIT, THIRD-PARTY.md).
    @objc private func moved() {
        guard let place, abs(frame.minX - place.minX) > 0.5 || abs(frame.minY - place.minY) > 0.5, returns < 20 else { return }
        returns += 1
        DispatchQueue.main.async { [weak self] in if let self, let place = self.place { self.lie(on: place) } }
    }
    /// Else the app in front keeps the keyboard.
    fileprivate(set) var hasKeys = false
    override var canBecomeKey: Bool { hasKeys }
    override var canBecomeMain: Bool { false }

    /// At the very top of the screen the pointer stands on the edge itself, which `contains` does not count.
    func has(_ p: CGPoint) -> Bool { isUp && frame.insetBy(dx: 0, dy: -1).contains(p) }

    /// Shows it without making this app the active one.
    func up() { isUp = true; if !Self.staysHidden { orderFrontRegardless() } }
    func down() { isUp = false; orderOut(nil) }
    // The system would push a window down from under the menu bar.
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }
}

/// Shows the stage, with the system's blur under the old sheet and the glass under the window of the main page.
final class StagePanel: HubPanel {
    private let host = Host(), blur = NSVisualEffectView()
    /// Made here, when the app starts: the first one costs four pictures.
    let glass: GlassPane
    private var masks: [Int: NSImage] = [:]
    private weak var stage: Stage?

    init(_ stage: Stage, glass: GlassPane = GlassPane()) {
        (self.glass, self.stage) = (glass, stage)
        super.init(level: 0)
        ignoresMouseEvents = true
        let box = NSView()
        contentView = box
        (blur.blendingMode, blur.state, blur.isHidden) = (.behindWindow, .active, true)
        // The layer first: so it stays the app's own, and the system only sets its size.
        host.layer = stage.root
        host.wantsLayer = true
        host.autoresizingMask = [.width, .height]
        box.addSubview(blur)
        // The window grows downwards, and the glass keeps its distance from the top.
        glass.view.autoresizingMask = [.minYMargin]
        box.addSubview(glass.view)
        box.addSubview(host)
        dress(stage)
        stage.panel.onGlass = { [weak self, weak stage] frame, corner in
            guard let self, let stage, let height = self.contentView?.bounds.height else { return }
            self.glass.lie(on: frame.isEmpty ? frame : frame.offsetBy(dx: stage.panel.root.position.x, dy: 0), corner: corner, under: height)
        }
        // Glass under the black's lower edge while Enter is held, on a Mac that has it.
        if GlassPane.system != nil { stage.onGlaze = { [weak self] in self?.glaze($0) } }
        // It only shows. The two windows over it speak.
        setAccessibilityHidden(true)
    }

    /// The glass of a held Enter. nil outside of a hold.
    private(set) var glazed: GlazePane?
    private func glaze(_ g: Glaze?) {
        glass.thin(g)
        guard let g, !glass.isOpaque, let box = contentView else { glazed?.view.removeFromSuperview(); glazed = nil; return }
        if glazed == nil, let new = GlazePane() { glazed = new; new.view.autoresizingMask = [.minYMargin]; box.addSubview(new.view, positioned: .below, relativeTo: host) }
        glazed?.lie(on: g, under: box.bounds.height)
    }

    /// PRIVATE, seen on macOS 26.3: glass asks its window whether to look alive, and in a panel that never has the keyboard it is flat grey otherwise. If a
    /// system stops asking, the glass is flat again and nothing else changes.
    @objc(_hasActiveAppearance) func hasActiveLook() -> Bool { true }

    func dress(_ stage: Stage) {
        blur.material = .hudWindow
        blur.appearance = NSAppearance(named: stage.material == .light ? .aqua : .darkAqua)
        let isGlass = Design.look(stage.material).isGlass
        stage.onSheet = !isGlass ? nil : { [weak self] sheet, corner in
            if let self { self.lay(self.blur, on: sheet, corner) }
        }
        if !isGlass { blur.isHidden = true }
        see()
    }

    /// How much is seen through the window, and whether anything is: with "Reduce transparency" it is dark by itself.
    func see(_ sight: Sight? = nil, isOpaque: Bool? = nil) {
        if let sight, glass.sight != sight { glass.sight = sight }
        if let isOpaque, glass.isOpaque != isOpaque { glass.isOpaque = isOpaque }
        stage?.panel.sight = glass.sight
        if let stage, stage.panel.pane != glass.kind { stage.panel.pane = glass.kind }
    }

    /// `frame` counts from the top of the screen. An empty one: away.
    private func lay(_ v: NSVisualEffectView, on frame: CGRect, _ corner: Double) {
        guard let height = contentView?.bounds.height else { return }
        v.isHidden = frame.isEmpty
        if frame.isEmpty { return }
        v.frame = CGRect(x: frame.minX, y: height - frame.maxY, width: frame.width, height: frame.height)
        v.maskImage = mask(Int(corner.rounded()))
    }

    private func mask(_ r: Int) -> NSImage {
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

/// Counts from the top, as the stage does.
private final class Host: NSView { override var isFlipped: Bool { true } }

/// Takes the pointer for one area and says where it is.
final class TouchPanel: HubPanel {
    /// press: the button goes down, click: it was let go. grab: pressed here and moved on. carry and drop follow, wherever the pointer goes.
    enum Touch { case enter, leave, move(CGPoint), press(CGPoint), click(CGPoint), grab(CGPoint), carry(CGPoint), drop(CGPoint), menu(NSEvent), wheel(CGPoint, CGFloat) }
    private(set) var field: Writing?
    /// Every key comes here first, so nothing in the window can swallow Return. True: it goes no further.
    var key: (NSEvent) -> Bool = { _ in false }
    /// What VoiceOver reads here, its places on the screen, and what a press does.
    var voices: () -> [Voice] = { [] }, onScreen: (CGRect) -> CGRect = { $0 }, press: (Voice.Press) -> Void = { _ in }

    init(_ tell: @escaping (Touch) -> Void) {
        super.init(level: 1)
        // As good as invisible. A window without any colour would let clicks through.
        backgroundColor = NSColor(white: 0, alpha: 0.01)
        ignoresMouseEvents = false
        contentView = TouchView(tell)
    }

    /// Takes the keyboard. The app in front stays in front.
    func takeKeys() { hasKeys = true; if !Self.staysHidden { makeKey() } }
    /// Gives it back. The system does that only when a window goes, so it goes and comes back in the same moment.
    func giveKeys() { hasKeys = false; if isUp { down(); up() } }
    /// Somebody else has it.
    func lostKeys() { hasKeys = false }
    override func down() { hasKeys = false; super.down() }

    // From popup.js, the pop-up before this app.
    override func sendEvent(_ e: NSEvent) { if ![.keyDown, .keyUp, .flagsChanged].contains(e.type) || !key(e) { super.sendEvent(e) } }

    /// Puts a text field into the window, which has the keyboard.
    func begin(_ f: Writing, on frame: CGRect, _ words: String, label: String) {
        end()
        field = f
        contentView?.addSubview(f)
        f.lie(on: frame)
        f.begin(words, label: label)
    }
    func end() {
        guard let f = field else { return }
        field = nil
        makeFirstResponder(nil)
        f.removeFromSuperview()
    }

    /// The words or their places are others now. Costs nothing as long as nobody asked for them.
    func speak() { (contentView as? TouchView)?.speak() }

    private final class Line: NSAccessibilityElement {
        var press: (() -> Void)?
        override func accessibilityPerformPress() -> Bool { press?(); return press != nil }
    }

    private final class TouchView: NSView {
        private var lines: [String: Line] = [:], said: [Voice] = []

        /// A line stays the same element as long as it is there, so that VoiceOver does not lose its place.
        override func accessibilityChildren() -> [Any]? {
            guard let panel = window as? TouchPanel else { return super.accessibilityChildren() }
            said = panel.voices()
            var next: [String: Line] = [:]
            let all = said.map { v -> Line in
                let l = lines[v.key] ?? Line()
                next[v.key] = l
                l.setAccessibilityParent(self)
                l.setAccessibilityFrame(panel.onScreen(v.frame))
                l.setAccessibilityRole(v.press == nil ? .staticText : .button)
                if v.press == nil { l.setAccessibilityValue(v.words) } else { l.setAccessibilityLabel(v.words) }
                if case let .row(s)? = v.press { l.setAccessibilityHelp(s.says) }
                l.press = v.press.map { p in { [weak panel] in panel?.press(p) } }
                return l
            }
            lines = next
            return all + (super.accessibilityChildren() ?? [])
        }

        func speak() {
            guard !lines.isEmpty, let panel = window as? TouchPanel, panel.voices() != said else { return }
            _ = accessibilityChildren()
            NSAccessibility.post(element: self, notification: .layoutChanged)
        }

        let tell: (Touch) -> Void
        init(_ tell: @escaping (Touch) -> Void) { self.tell = tell; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }

        override func updateTrackingAreas() {
            for a in trackingAreas { removeTrackingArea(a) }
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited, .mouseMoved], owner: self))
            super.updateTrackingAreas()
        }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseEntered(with event: NSEvent) { tell(.enter) }
        override func mouseExited(with event: NSEvent) { tell(.leave) }
        // The system also reports a move when only a window came under a resting pointer.
        override func mouseMoved(with event: NSEvent) { if event.deltaX != 0 || event.deltaY != 0 { tell(.move(NSEvent.mouseLocation)) } }
        private var pressed = CGPoint.zero, drags = false
        override func mouseDown(with event: NSEvent) { (pressed, drags) = (NSEvent.mouseLocation, false); tell(.press(pressed)) }
        override func mouseDragged(with event: NSEvent) {
            let p = NSEvent.mouseLocation
            // Pressed here and let go somewhere else is no click.
            if !drags, hypot(p.x - pressed.x, p.y - pressed.y) >= 6 { drags = true; tell(.grab(pressed)) }
            if drags { tell(.carry(p)) }
        }
        override func mouseUp(with event: NSEvent) { tell(drags ? .drop(NSEvent.mouseLocation) : .click(NSEvent.mouseLocation)) }
        override func rightMouseDown(with event: NSEvent) { tell(.menu(event)) }
        override func scrollWheel(with event: NSEvent) {
            tell(.wheel(NSEvent.mouseLocation, event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 20))
        }
    }
}
