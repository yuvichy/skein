import AppKit
import CoreImage
import HubCore
import Metal

// Pictures of the real layers without a screen: Core Animation's own renderer draws the same tree that the window shows
// into a texture. The glass of the main page is the system's own, drawn by the same renderer over the backdrop picture; its window is
// never on the screen. Only the blur behind the old sheet is a stand-in made from the backdrop.

/// The glass asks its window how to look. This one cannot come to the screen.
private final class Unseen: NSPanel {
    @objc(_hasActiveAppearance) func hasActiveLook() -> Bool { true }
    override func orderFront(_ sender: Any?) {}
    override func orderFrontRegardless() {}
    override func makeKeyAndOrderFront(_ sender: Any?) {}
    override func order(_ place: NSWindow.OrderingMode, relativeTo other: Int) {}
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor final class Camera {
    let size: CGSize, scale: CGFloat
    private let device: MTLDevice, texture: MTLTexture, renderer: CARenderer, queue: MTLCommandQueue
    private let top = Bare(), ground = Bare(), panes = Bare(), world = Bare(), behind = Bare(), blurred = Bare()
    private var unseen: Unseen?
    /// The glass of a held Enter, as the app's window makes it: for the hold only.
    private var glazed: GlazePane?
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    /// `size`: of the screen in points. `backdrop`: what lies behind strip and sheet.
    init?(size: CGSize, scale: CGFloat, backdrop: CGImage?) {
        let w = Int(size.width * scale), h = Int(size.height * scale)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        (d.usage, d.storageMode) = ([.renderTarget, .shaderRead], .shared)
        guard let device = MTLCreateSystemDefaultDevice(), let texture = device.makeTexture(descriptor: d), let queue = device.makeCommandQueue() else { return nil }
        (self.size, self.scale, self.device, self.texture, self.queue) = (size, scale, device, texture, queue)
        renderer = CARenderer(mtlTexture: texture, options: [kCARendererColorSpace: Self.space, kCARendererMetalCommandQueue: queue])
        top.frame = CGRect(x: 0, y: 0, width: w, height: h)
        // The ground, then what the system lays on it, then the app's own layers: as on the screen.
        for l in [ground, panes, world] {
            l.anchorPoint = .zero
            l.bounds = CGRect(origin: .zero, size: size)
            l.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
            top.addSublayer(l)
        }
        (ground.isGeometryFlipped, world.isGeometryFlipped) = (true, true)
        behind.frame = world.bounds
        behind.backgroundColor = CGColor(srgbRed: 0.09, green: 0.12, blue: 0.16, alpha: 1)
        behind.contents = backdrop
        ground.addSublayer(behind)
        ground.addSublayer(blurred)
        blurred.masksToBounds = true
        blurred.cornerCurve = Design.Sheet.corners
        renderer.layer = top
        renderer.bounds = top.frame
    }

    func look(at stage: Stage) {
        stage.root.anchorPoint = .zero
        stage.root.position = CGPoint(x: stage.place.origin, y: 0)
        stage.root.bounds = CGRect(x: 0, y: 0, width: stage.place.width, height: size.height)
        // The world is flipped already.
        stage.root.isGeometryFlipped = false
        world.addSublayer(stage.root)
        guard stage.material != .blend else { return }
        blurred.contents = blur(behind.contents as! CGImage?, stage.material)
        stage.onSheet = { [blurred, size, x = stage.place.origin] r, corner in
            blurred.frame = r.offsetBy(dx: x, dy: 0)
            blurred.cornerRadius = corner
            blurred.contentsRect = CGRect(x: (r.minX + x) / size.width, y: r.minY / size.height, width: r.width / size.width, height: r.height / size.height)
        }
        stage.tick(0)
    }

    /// The edge that answers the pointer, under strip and sheet as in the app.
    func look(at swell: SwellStage) { world.insertSublayer(swell.layer, above: blurred) }

    /// The layers of a real window, which count from the bottom, with its upper left corner at `at`.
    func look(atWindow layer: CALayer, _ size: CGSize, at: CGPoint) {
        let box = Bare()
        box.anchorPoint = .zero
        box.bounds = CGRect(origin: .zero, size: size)
        box.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
        box.position = CGPoint(x: at.x * scale, y: (self.size.height - at.y - size.height) * scale)
        layer.removeFromSuperlayer()
        box.addSublayer(layer)
        top.addSublayer(box)
    }

    /// As the mockup does it: blur 44, more colour, darker under the black glass.
    private func blur(_ image: CGImage?, _ m: Material) -> CGImage? {
        guard let image else { return nil }
        let i = CIImage(cgImage: image), k = Double(image.width) / size.width
        let out = i.clampedToExtent().applyingGaussianBlur(sigma: 44 * k).cropped(to: i.extent)
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: m == .glass ? 1.6 : 1.4])
            .applyingFilter("CIColorMatrix", parameters: m == .glass ? ["inputRVector": CIVector(x: 0.42, y: 0, z: 0), "inputGVector": CIVector(x: 0, y: 0.42, z: 0), "inputBVector": CIVector(x: 0, y: 0, z: 0.42)] : [:])
        return CIContext(options: [.workingColorSpace: NSNull()]).createCGImage(out, from: i.extent, format: .RGBA8, colorSpace: Self.space)
    }

    /// The window of the main page as the app has it: the system's glass, or its blur, over the ground of this picture.
    func glass(of stage: Stage, _ pane: GlassPane) {
        (stage.panel.pane, stage.panel.sight) = (pane.kind, pane.sight)
        guard pane.kind != .solid else { return }
        let window = Unseen(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        (window.isOpaque, window.backgroundColor, window.appearance) = (false, .clear, NSAppearance(named: .darkAqua))
        let box = NSView(frame: CGRect(origin: .zero, size: size))
        box.wantsLayer = true
        // On the screen the window server blurs what is behind the window. Here the ground is in the same tree.
        (pane.glass as? NSVisualEffectView)?.blendingMode = .withinWindow
        box.addSubview(pane.view)
        // The glass of a held Enter. The app makes it when the hold begins; here it is made with the window's, since a glass builds its layers in a turn
        // of the run loop, and a second turn in the middle of a scene takes the dark out of the window's.
        glazed = GlazePane()
        if let g = glazed {
            box.addSubview(g.view)
            g.lie(on: Glaze(frame: CGRect(x: 0, y: 120, width: 200, height: 22), corner: 10, cut: CGPath(rect: CGRect(x: 0, y: 120, width: 200, height: 22), transform: nil)), under: size.height)
        }
        window.contentView = box
        unseen = window
        let x = stage.place.origin + stage.panelAt
        stage.panel.onGlass = { [size] r, corner in pane.lie(on: r.isEmpty ? r : r.offsetBy(dx: x, dy: 0), corner: corner, under: size.height) }
        // The glass builds its layers in the next turn, and only while it is to be seen.
        pane.lie(on: CGRect(x: 0, y: 0, width: 200, height: 100), corner: Design.Panel.windowCorner, under: size.height)
        box.layoutSubtreeIfNeeded()
        box.display()
        RunLoop.main.run(until: Date() + 0.3)
        // A scene without the main page never says where the glass lies: it would stay in the corner.
        pane.lie(on: .zero, corner: 0, under: size.height)
        glazed?.view.isHidden = true
        stage.tick(0)
        if let l = box.layer { l.removeFromSuperlayer(); panes.addSublayer(l) }
        let origin = stage.place.origin
        stage.onGlaze = { [weak self, size] g in
            pane.thin(g.map { $0.moved(by: origin) })
            guard let hold = self?.glazed else { return }
            hold.view.isHidden = g == nil
            if let g { hold.lie(on: g.moved(by: origin), under: size.height) }
        }
    }

    /// Draws only what changed, as the system does, and keeps nothing.
    func draw(at time: Double) {
        renderer.beginFrame(atTime: time, timeStamp: nil)
        renderer.render()
        renderer.endFrame()
    }

    /// `at`: the time that the layers have; else now.
    func shoot(_ part: CGRect? = nil, at time: Double? = nil) -> CGImage? {
        unseen?.contentView?.layoutSubtreeIfNeeded()
        for l in top.all { l.displayIfNeeded() }
        CATransaction.flush()
        for _ in 0 ..< 2 {
            renderer.beginFrame(atTime: time ?? CACurrentMediaTime(), timeStamp: nil)
            renderer.addUpdate(renderer.bounds)
            renderer.render()
            renderer.endFrame()
        }
        let done = queue.makeCommandBuffer()!
        done.commit()
        done.waitUntilCompleted()
        let w = texture.width, h = texture.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        texture.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        // The renderer counts rows from the bottom.
        var turned = [UInt8](repeating: 0, count: bytes.count)
        for y in 0 ..< h { turned.replaceSubrange(y * w * 4 ..< (y + 1) * w * 4, with: bytes[(h - 1 - y) * w * 4 ..< (h - y) * w * 4]) }
        let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: Self.space,
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                            provider: CGDataProvider(data: Data(turned) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        guard let part else { return image }
        return image?.cropping(to: part.applying(CGAffineTransform(scaleX: scale, y: scale)))
    }

    static func save(_ image: CGImage?, _ path: String) throws {
        guard let image, let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: URL(fileURLWithPath: path))
    }
}

/// `--render SCENE OUT.png [--material M] [--bar KEY] [--at SECONDS] [--close SECONDS] [--hold PRESS[-RELEASE]] [--screen W,H] [--scale 1] [--reduced] [--plain] [--backdrop PNG] [--sight deep|middle|clear] [--measures JSON] [--content JSON] [--crop X,Y,W,H]`
/// `--hold`: Return goes down and is let go at these milliseconds of the scene's time, on whatever sheet stands there; without the second it stays down.
@MainActor enum Render {
    /// "4000-4650,7000": when Return goes down and when it is let go, in seconds.
    static func holds(_ s: String?) -> [(press: Double, release: Double?)] {
        (s ?? "").split(separator: ",").compactMap { h in
            let t = h.split(separator: "-").compactMap { Double($0) }.map { $0 / 1000 }
            return t.isEmpty ? nil : (t[0], t.count > 1 ? t[1] : nil)
        }
    }
    /// What the keyboard does for a hold, each at its second. The sheet gets the keys just before, as when nobody types.
    static func keys(_ m: Model, _ holds: [(press: Double, release: Double?)]) -> [(Double, () -> Void)] {
        holds.flatMap { h -> [(Double, () -> Void)] in
            [(h.press - 0.05, { if m.machine.wantsKeys || m.machine.wantsReturn { m.send(.keys, at: h.press - 0.05) } }), (h.press, { m.held = { .alone }; m.send(.key(.press), at: h.press) })]
                + (h.release.map { r in [(r, { m.held = { .up }; m.send(.release, at: r) })] } ?? [])
        }
    }

    /// The user's own screen, as NSScreen describes it.
    static let macBook = ScreenFacts(frame: CGRect(x: 0, y: 0, width: 1512, height: 982), visible: CGRect(x: 0, y: 0, width: 1512, height: 949), top: 32,
                                     left: CGRect(x: 0, y: 950, width: 663, height: 32), right: CGRect(x: 848, y: 950, width: 664, height: 32), scale: 2)

    /// The same screen at another resolution: the notch keeps its size in points of the menu bar, in the middle.
    static func macBook(_ w: Double, _ h: Double) -> ScreenFacts {
        let l = ((w - 185) / 2).rounded(.down)
        return ScreenFacts(frame: CGRect(x: 0, y: 0, width: w, height: h), visible: CGRect(x: 0, y: 0, width: w, height: h - 33), top: 32,
                           left: CGRect(x: 0, y: h - 32, width: l, height: 32), right: CGRect(x: l + 185, y: h - 32, width: w - l - 185, height: 32), scale: 2)
    }

    /// A model with an invented state, opened and at rest, or at a moment after opening.
    static func model(_ name: String, material: Material, screen: ScreenFacts = macBook, isStill: Bool = false, isPlain: Bool = false, scale: Double = 2, isOld: Bool? = nil) -> Model? {
        if name == "real" { return real(material, screen) }
        guard let s = Scenes.all.first(where: { $0.name == name }) else { return nil }
        var screen = screen
        screen.scale = scale
        let m = Model(place: Place(screen), material: material, clock: { Scenes.clock })
        (m.stage.reducedMotion, m.stage.isPlain) = (isStill, isPlain)
        (m.yesterday, m.state, m.asks, m.replies, m.withUser, m.acts) = (Scenes.yesterday, s.state, s.asks, s.replies, s.withUser, Scenes.acts)
        m.limits = Limits(countdown: 120, share: 5)
        if !(isOld ?? s.isOld) { m.feed = Feed.init }
        // In a sheet that opens by itself everything is news, and else nothing.
        m.canShow = s.isOwn || s.isSeen
        for n in s.notices { m.add(n, at: 0) }
        m.send(.time, at: 0)
        if !s.isClosed, !s.isOwn { m.send(.shortcut, at: 0) }
        if let open = s.open { m.run(to: 1); m.unfold(open, at: 1) }
        s.then?(m)
        return m
    }

    /// The user's own chats and ideas, only read. Such a picture never goes into the repo.
    private static func real(_ material: Material, _ screen: ScreenFacts) -> Model {
        let m = Model(place: Place(screen), material: material, clock: { Clock(now: Date()) })
        let hub = Hub(home: NSHomeDirectory())
        hub.waitsForEarlier = true
        m.state = hub.read()
        m.feed = Feed.init
        m.canShow = false
        m.send(.time, at: 0)
        m.send(.shortcut, at: 0)
        return m
    }

    static func main(_ a: [String]) throws {
        func option(_ n: String) -> String? { a.firstIndex(of: n).flatMap { $0 + 1 < a.count ? a[$0 + 1] : nil } }
        guard a.first != "real" || a.count > 1 && a[1].hasPrefix("/tmp/") else { print("a picture of the real state goes to /tmp only"); exit(2) }
        let backdrop = option("--backdrop").flatMap { NSImage(contentsOfFile: $0)?.cgImage(forProposedRect: nil, context: nil, hints: nil) }
        let material = option("--material").flatMap(Material.init) ?? .blend
        func numbers(_ n: String) -> [Double]? { option(n)?.split(separator: ",").compactMap { Double($0) } }
        let screen = numbers("--screen").map { macBook($0[0], $0[1]) } ?? macBook
        let scale = option("--scale").flatMap(Double.init) ?? 2
        guard a.count >= 2, let m = model(a[0], material: material, screen: screen, isStill: a.contains("--reduced"), isPlain: a.contains("--plain"), scale: scale), let camera = Camera(size: screen.frame.size, scale: scale, backdrop: backdrop) else {
            FileHandle.standardError.write(Data("scenes: \(Scenes.all.map(\.name).joined(separator: " ")) real\n".utf8))
            exit(2)
        }
        camera.look(at: m.stage)
        // The main page has the system's real glass for its window.
        if m.feed != nil { camera.glass(of: m.stage, GlassPane(option("--sight").flatMap(Sight.init) ?? .start, isOpaque: false)) }
        let at = option("--at").flatMap(Double.init) ?? 3
        if let close = option("--close").flatMap(Double.init) { m.run(to: close); m.send(.shortcut, at: close) }
        for (t, key) in keys(m, holds(option("--hold"))) where t <= at { m.run(to: t); key() }
        m.run(to: at)
        if let bar = option("--bar") { m.setBar(bar); m.run(to: 5) }
        let crop = numbers("--crop")
        try Camera.save(camera.shoot(crop.map { CGRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) }), a[1])
        if let path = option("--measures") { try JSONSerialization.data(withJSONObject: measures(m), options: [.prettyPrinted, .sortedKeys]).write(to: URL(fileURLWithPath: path)) }
        // A closed strip takes its words from the same chats, so the page is wanted too.
        if m.words == nil { m.send(.shortcut, at: 9) }
        if let path = option("--content"), let page = m.content { try JSONSerialization.data(withJSONObject: Content.json(page, strip: m.scene?.strip)).write(to: URL(fileURLWithPath: path)) }
    }

    /// Every line of text as it stands: words, left edge, baseline, width, size, weight, colour. Points on the screen.
    static func measures(_ m: Model) -> [[String: Any]] {
        var out: [[String: Any]] = []
        let p = m.place, look = Design.look(m.stage.material)
        func add(_ r: Run, x: CGFloat, y: CGFloat, _ look: Design.Look) {
            let t = Design.type(r.face)
            for (i, l) in r.set.lines.enumerated() {
                let c = look.color(r.ink)
                out.append(["text": l.text, "x": x + r.x + p.origin, "baseline": y + r.y + CGFloat(i) * t.line + t.baseline, "width": l.width, "size": t.size,
                            "weight": [NSFont.Weight.regular: 400, .medium: 500, .semibold: 600][t.weight]!,
                            "color": [c.redComponent, c.greenComponent, c.blueComponent].map { Int(($0 * 255).rounded()) }])
            }
        }
        for (run, at) in m.stage.stripRuns { add(run, x: at.x, y: at.y, Design.strip) }
        if let sheet = m.scene?.sheet {
            let top = p.band + look.gap + Design.Sheet.top
            for side in Side.allCases {
                let c = sheet[side], scroll = m.stage.scrolled(side)
                for b in c.blocks { for piece in b.pieces { for r in piece.runs { add(r, x: c.x + piece.frame.minX, y: top - scroll + b.frame.minY + piece.frame.minY, look) } } }
            }
        }
        return out
    }
}
