import AppKit
import HubCore

// The glass of the main page: where it lies, when it is away, and what stands in for it. Nothing comes to the screen.

private let now = 1_000_000.0
@MainActor private func page(_ stage: Stage, at t: Double, jump: Bool) {
    let chat = PageInput.Chat(id: "a", name: "Garden", rounds: [.init(from: now - 1200, to: nil)], step: .init(words: "Plans the spring beds", since: nil), memory: 241_000, whole: 370_000, rhythm: .init(writes: [.init(from: now - 9, to: nil)]), kids: [])
    let p = PageInput(now: now, done: 4, limit: .init(name: "Week", used: 59, then: "gone by Sunday"), chats: [chat], said: [.init(id: "w", name: "Compost", words: "It is warm inside.", at: now - 300, isNew: true, key: "w")])
    var rows = Rows()
    rows.look(p) { Lines.said($0, p, isWide: false) }
    stage.show(Scene(strip: StripWords(words: ""), sheet: Layout(p, rows: rows, [:], bar: nil, at: stage.place), bar: nil), at: t, jump: jump)
}
@MainActor private func shut(_ stage: Stage, at t: Double) { stage.show(Scene(strip: StripWords(words: ""), sheet: nil, bar: nil), at: t, jump: false) }

/// The stage in its window, which stays away from the screen.
@MainActor private func window(_ pane: GlassPane) -> (Stage, StagePanel) {
    HubPanel.staysHidden = true
    let stage = Stage(place: Place(Render.macBook), material: .blend), w = StagePanel(stage, glass: pane)
    w.lie(on: CGRect(x: 0, y: 500, width: stage.place.width, height: 482))
    return (stage, w)
}

/// The pane lies exactly where the panel draws its window, or is away with it. How many moments had a window, and how many sizes it had.
@MainActor private func follows(_ stage: Stage, _ w: StagePanel, from: Double, to: Double, line: Int = #line) -> (there: Int, sizes: Int) {
    var there = 0, sizes: Set<Double> = []
    for i in 0 ... Int((to - from) * 120) {
        stage.tick(from + Double(i) / 120)
        let pane = w.glass, high = w.contentView!.bounds.height
        guard let its = stage.panel.window else { check(pane.view.isHidden && pane.frame == nil, "glass without a window at \(i)", line: line); continue }
        there += 1
        sizes.insert(its.frame.height)
        let on = its.frame.offsetBy(dx: stage.panel.root.position.x, dy: 0)
        check(!pane.view.isHidden, "no glass at \(i)", line: line)
        let want = CGRect(x: on.minX, y: high - on.maxY, width: on.width, height: on.height), has = pane.view.frame
        check(abs(has.minX - want.minX) + abs(has.minY - want.minY) + abs(has.maxX - want.maxX) + abs(has.maxY - want.maxY) < 0.001, "\(has) is not \(want) at \(i)", line: line)
        if pane.kind == .glass { check((pane.glass.value(forKey: "cornerRadius") as? Double) == its.corner, "corner at \(i)", line: line) }
    }
    return (there, sizes.count)
}

/// Points along a path, its curves in sixteen steps.
private func points(_ path: CGPath) -> [CGPoint] {
    var out: [CGPoint] = [], last = CGPoint.zero
    path.applyWithBlock { e in
        let p = e.pointee.points
        switch e.pointee.type {
        case .moveToPoint, .addLineToPoint: last = p[0]; out.append(last)
        case .addCurveToPoint:
            for i in 1 ... 16 {
                let t = Double(i) / 16, u = 1 - t, a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
                out.append(CGPoint(x: a * last.x + b * p[0].x + c * p[1].x + d * p[2].x, y: a * last.y + b * p[0].y + c * p[1].y + d * p[2].y))
            }
            last = p[2]
        default: break
        }
    }
    return out
}

@MainActor let glassTests: [Test] = [
    ("glass: its rectangle is the window's at every moment of opening and closing, and it is away without a window", {
        let (stage, w) = window(GlassPane(.middle, isOpaque: false))
        same(stage.panel.pane, GlassPane.system == nil ? .blur : .glass)
        check(w.glass.view.isHidden && w.glass.view.superview === w.contentView)
        // Under the app's own layers, so that words and lines lie on it.
        check(w.contentView!.subviews.firstIndex(of: w.glass.view)! < w.contentView!.subviews.count - 1)
        page(stage, at: 1, jump: false)
        let opening = follows(stage, w, from: 1, to: 3)
        check(opening.there > 100 && opening.sizes > 10, "\(opening)")
        same(stage.panel.window?.frame, CGRect(x: 344, y: 34, width: 516, height: 282))
        // The bright line that the system draws along its glass lies under the black, on all four sides.
        if GlassPane.system != nil { same(w.glass.glass.frame, w.glass.view.bounds.insetBy(dx: -2, dy: -2)) }
        // The window of the app gets another height while the page is open.
        w.lie(on: CGRect(x: 0, y: 300, width: stage.place.width, height: 682))
        w.contentView!.layoutSubtreeIfNeeded()
        same(follows(stage, w, from: 3, to: 3.1).there, 13)
        shut(stage, at: 3.2)
        let closing = follows(stage, w, from: 3.2, to: 6)
        check(closing.there > 5 && closing.sizes > 5, "\(closing)")
        check(stage.panel.window == nil && w.glass.view.isHidden && w.glass.frame == nil)
    }),
    ("glass: without the system's class it is the blur, and with less transparency the window is dark by itself", {
        // No class at all, and one that lacks what is set.
        for type in [nil, NSView.self] as [NSView.Type?] {
            let (stage, w) = window(GlassPane(.middle, type: type, isOpaque: false))
            check(w.glass.glass is NSVisualEffectView)
            same(stage.panel.pane, .blur)
            page(stage, at: 1, jump: false)
            check(follows(stage, w, from: 1, to: 3).there > 100)
            check((w.glass.glass as! NSVisualEffectView).maskImage != nil)
        }
        let (stage, w) = window(GlassPane(.middle, isOpaque: true))
        same(stage.panel.pane, .solid)
        page(stage, at: 1, jump: false)
        for i in 0 ... 240 { stage.tick(1 + Double(i) / 120); check(w.glass.view.isHidden) }
        check(stage.panel.window != nil)
        // Switched off and on again while the page is open.
        w.see(isOpaque: false)
        same(stage.panel.pane, GlassPane.system == nil ? .blur : .glass)
        same(follows(stage, w, from: 3, to: 3.1).there, 13)
        w.see(isOpaque: true)
        check(w.glass.view.isHidden && stage.panel.pane == .solid && stage.panel.window != nil)
    }),
    ("glass: the black edge is equally wide all round the window's corner", {
        typealias P = Design.Panel
        same(P.windowCorner, P.corner - P.edge)
        let outer = points(Panel.outline(0, P.width, P.height, P.corner, P.ear, isClosed: true)).filter { $0.y > P.height - 60 && $0.x > P.width - 60 }
        let inner = points(Panel.window(CGRect(x: P.window, y: P.windowTop, width: P.width - P.edge - P.window, height: P.height - P.edge - P.windowTop), P.windowCorner)).filter { $0.y > P.height - 40 && $0.x > P.width - 40 }
        check(inner.count > 40 && outer.count > 40)
        for p in inner {
            let d = outer.map { hypot($0.x - p.x, $0.y - p.y) }.min()!
            check(abs(d - P.edge) < 0.35, "\(d) at \(p)")
        }
    }),
    ("glass: in the picture it is the system's own, edge on edge with the black", {
        guard GlassPane.system != nil else { print("skipped, no glass on this system: \(current)"); return }
        let white = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)!
        white.setFillColor(.white); white.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        let stage = Stage(place: Place(Render.macBook), material: .blend), cam = Camera(size: Render.macBook.frame.size, scale: 2, backdrop: white.makeImage())!
        stage.reducedMotion = true
        cam.look(at: stage)
        cam.glass(of: stage, GlassPane(.middle, isOpaque: false))
        page(stage, at: 1, jump: false)
        // Half open, and at rest.
        for t in [1.25, 1.4, 4.0] {
            for i in 0 ... Int((t - 1) * 120) { stage.tick(1 + Double(i) / 120) }
            guard let its = stage.panel.window else { check(t < 1.3, "no window at \(t)"); continue }
            stage.panel.hidesWords = true
            let x = stage.place.origin + stage.panelAt, f = its.frame.offsetBy(dx: x, dy: 0), rep = NSBitmapImageRep(cgImage: cam.shoot(at: t)!)
            func light(_ px: Double, _ py: Double) -> Double { Double(rep.colorAt(x: Int(px * 2), y: Int(py * 2))!.brightnessComponent) }
            // White lies behind, and the glass is dark; flat grey would be the stand-in of a window that is not active.
            check(light(f.midX, f.maxY - 20) < 0.3, "the glass lets \(light(f.midX, f.maxY - 20)) through at \(t)")
            // Nowhere along its edge the ground itself: no gap, no square corner. The rim is brightest in the corners, 0.51 over white.
            var most = 0.0
            for py in stride(from: f.minY - 1, through: f.maxY + 1, by: 0.5) { for px in stride(from: f.minX - 1, through: f.maxX + 1, by: 0.5) where px < f.minX + 5 || px > f.maxX - 5 || py < f.minY + 5 || py > f.maxY - 5 { most = max(most, light(px, py)) } }
            check(most < 0.62, "ground of \(most) shows at the edge at \(t)")
            // And the rim is there: brighter than the glass inside.
            check(most > light(f.midX, f.maxY - 20) + 0.05, "no rim at \(t): \(most)")
            guard t == 4 else { continue }
            // The glass has a shadow of its own. If it reached out of the black, the page would be darker at the right, where the glass is near its edge.
            for y in [100.0, 200, 280] { for d in [1.0, 5, 10, 20, 30, 40] {
                let (l, r) = (light(x - d, y), light(x + Design.Panel.width + d - 0.5, y))
                check(abs(l - r) < 0.012 && l < 0.995, "the shadow \(d) from the page at \(y): \(l) left, \(r) right")
            } }
        }
    }),
    ("glass: letters behind it stay letters, and what is read on it has 4.5 to 1 over white and over letters", {
        guard GlassPane.system != nil else { print("skipped, no glass on this system: \(current)"); return }
        // Bars as thick and as far apart as the strokes of a page's text, 2 points of 6, and a white field below them.
        let size = Render.macBook.frame.size, c = CGContext(data: nil, width: Int(size.width) * 2, height: Int(size.height) * 2, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)!
        c.setFillColor(.white); c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height)); c.setFillColor(.black)
        for x in stride(from: 0, to: c.width, by: 12) { c.fill(CGRect(x: x, y: c.height - 400, width: 4, height: 400)) }
        func lum(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        for sight in Sight.allCases {
            let stage = Stage(place: Place(Render.macBook), material: .blend), cam = Camera(size: size, scale: 2, backdrop: c.makeImage())!
            stage.reducedMotion = true
            cam.look(at: stage); cam.glass(of: stage, GlassPane(sight, isOpaque: false)); page(stage, at: 1, jump: false)
            for i in 0 ... 360 { stage.tick(1 + Double(i) / 120) }
            stage.panel.hidesWords = true
            let f = stage.panel.window!.frame.offsetBy(dx: stage.place.origin + stage.panelAt, dy: 0), rep = NSBitmapImageRep(cgImage: cam.shoot(at: 4)!)
            func light(_ x: Double, _ y: Double) -> Double { Double(rep.colorAt(x: Int(x * 2), y: Int(y * 2))!.brightnessComponent) }
            // So fine a pattern keeps a part of its difference, about a quarter; the regular glass would leave none.
            let bars = stride(from: f.midX, to: f.midX + 60, by: 0.5).map { light($0, 170) }, field = light(f.midX, f.maxY - 40)
            check(bars.max()! - bars.min()! > 0.15 * field, "\(sight): \(bars.max()! - bars.min()!) of \(field)"); check(field > 0.1, "\(sight): \(field) is black")
            // The brightest that lies behind the words, except the rim.
            let ground = max(bars.max()!, field), q = sight.quiet
            for (tone, dim) in [(Tone.one, q.name), (.two, q.words), (.three, q.time)] {
                let ink = ground + ((tone.isWhite ? 1 : 235.0 / 255) - ground) * tone.strength * dim, ratio = (lum(ink) + 0.05) / (lum(ground) + 0.05)
                check(ratio >= 4.5, "\(sight): \(ratio) on \(ground)")
            }
        }
    }),
    ("glass: behind a question nothing of it is left, and it goes and comes back without a jump, also while the panel opens", {
        guard GlassPane.system != nil else { print("skipped, no glass on this system: \(current)"); return }
        typealias S = Scenes
        let orange = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)!
        orange.setFillColor(CGColor(srgbRed: 1, green: 0.55, blue: 0, alpha: 1)); orange.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        for (starts, asks, isStill) in [("calm", 2.0, false), ("closed-quiet", 2.12, false), ("calm", 2.0, true)] {
            let m = Render.model(starts, material: .blend, isStill: isStill, isOld: false)!, cam = Camera(size: Render.macBook.frame.size, scale: 1, backdrop: orange.makeImage())!
            m.feed = Feed.init
            // While the window grows, a word under the measured point would look like a jump.
            m.stage.panel.hidesWords = true
            cam.look(at: m.stage); cam.glass(of: m.stage, GlassPane(.middle, isOpaque: false))
            /// How much of the ground's colour is seen where the window is, at most and in the middle of what is free at its right.
            @MainActor func tint(_ t: Double) -> (most: Double, there: Double) {
                m.run(to: t)
                guard let its = m.stage.panel.window?.frame, let image = cam.shoot(its.offsetBy(dx: m.stage.place.origin + m.stage.panelAt, dy: 0).insetBy(dx: 1, dy: 1), at: t), let data = image.dataProvider?.data as Data? else { return (0, 0) }
                var most = 0.0, there = 0.0
                for y in 0 ..< image.height { for x in 0 ..< image.width {
                    let i = y * image.bytesPerRow + x * 4, d = Double(data[i + 2]) - Double(data[i])
                    most = max(most, d)
                    if x == image.width - 60, y == image.height - 40 { there = d }
                } }
                return (most, there)
            }
            m.run(to: 2)
            if starts != "calm" { m.canShow = false; m.send(.shortcut, at: 2) }
            let before = starts == "calm" ? tint(2).there : 0
            if starts == "calm" { check(before > 20, "\(before)") }
            m.run(to: asks); m.canShow = true
            (m.state, m.asks) = (S.state(chats: [S.chat(S.question, asks: S.askFour), S.finished, S.working]), [S.askFour])
            m.send(.time, at: asks)
            var last = tint(asks).there, t = asks, steps: [Double] = []
            while t < asks + 1.4 { t += 1 / 60; let now = tint(t).there; steps.append(now - last); last = now }
            check(steps.allSatisfy { abs($0) < 14 }, "\(starts): it jumps, \(steps.map { Int($0) })")
            m.send(.keys, at: t); t += 1
            let rests = tint(t); check(m.stage.asking.isShown && rests.most <= 2, "\(starts): \(rests.most) of the ground behind a question")
            // Answered in Claude: the page is itself again.
            (m.state, m.asks) = (S.state(chats: [S.finished, S.working]), []); m.refresh(at: t)
            last = 0; steps = []
            let end = t + 2; while t < end { t += 1 / 60; let now = tint(t).there; steps.append(now - last); last = now }
            check(steps.allSatisfy { abs($0) < 14 }, "\(starts): it jumps back, \(steps.map { Int($0) })")
            if starts == "calm" { near(last, before, 3) }
        }
    }),
]
