import AppKit

// The black edge that answers the pointer: its form, its picture, its windows.

private typealias W = Design.Swell
private let frame = 1.0 / 60
private let notch = Swell.Body(left: 663, right: 848, bottom: 32, corner: 10), strip = Swell.Body(left: 580, right: 1004, bottom: 33, corner: 10, ear: 6)
private let flat = Swell.Body(left: 1187.5, right: 1372.5, bottom: 0, corner: 0)
private let monitor = ScreenFacts(frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440), visible: CGRect(x: 1512, y: 0, width: 2560, height: 1416), top: 0, left: nil, right: nil, scale: 1)

/// With the pointer at one place until it rests.
private func rested(_ b: Swell.Body, _ p: CGPoint) -> Swell {
    var s = Swell(b), n = 0
    while s.tick(frame, to: p), n < 1000 { n += 1 }
    check(n < 400, "it never rests")
    return s
}
/// How far the edge has come out at this place of the way.
private func out(_ s: Swell, _ x: Double, _ y: Double) -> Double {
    let n = s.way.nearest(x, y), at = [n.strip, n.edge].compactMap { $0 }.min { $0.far < $1.far }!.at / s.step, i = Int(at), t = at - Double(i)
    return Double(s.height[i]) * (1 - t) + Double(s.height[min(i + 1, s.height.count - 1)]) * t
}

private struct Pixels {
    let bytes: [UInt8], width: Int, height: Int
    init(_ i: CGImage) {
        (width, height) = (i.width, i.height)
        var b = [UInt8](repeating: 0, count: i.width * i.height * 4)
        CGContext(data: &b, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            .draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
        bytes = b
    }
    subscript(x: Int, y: Int) -> SIMD4<Int> { let i = (y * width + x) * 4; return SIMD4(Int(bytes[i]), Int(bytes[i + 1]), Int(bytes[i + 2]), Int(bytes[i + 3])) }
}

/// Every window of the app without anything on the screen, on made-up screens with a made-up pointer.
@MainActor private func panels(_ screens: [ScreenFacts], at: @escaping () -> CGPoint) -> SwellPanels {
    HubPanel.staysHidden = true
    NSApplication.shared.setActivationPolicy(.prohibited)
    let p = SwellPanels { (Swell.Body($0), true) }
    p.pointer = at
    p.show(on: screens, isStill: false)
    return p
}

@MainActor let swellTests: [Test] = [
    ("edge: the edge swells as drawn: so high, so wide, flush at both ends", {
        let s = rested(notch, CGPoint(x: 755, y: 32))
        near(out(s, 755, 32), W.height, 0.01)
        near(out(s, 755 + W.width, 32), W.height * exp(-0.5), 0.02)
        near(out(s, 755 - W.width, 32), W.height * exp(-0.5), 0.02)
        for b in [notch, strip, flat] {
            for x in [b.left - 190, b.left - 60, b.left, (b.left + b.right) / 2, b.right + 120] {
                let s = rested(b, CGPoint(x: x, y: 5)), top = s.height.max()!
                check(s.height.first == 0 && s.height.last == 0 && s.height[1] < 0.001 && top <= Float(W.height), "\(x): \(s.height.first!) \(top)")
                // Less and less along the edge of the screen.
                for d in [200.0, 230] { near(rested(b, CGPoint(x: b.left - d, y: 0)).height.max().map(Double.init)!, 0, 0.25) }
            }
        }
        // No step anywhere: a point is never further out than its neighbour by more than the bell is steep.
        let c = rested(strip, CGPoint(x: 580, y: 12))
        for i in 1 ..< c.height.count { check(abs(c.height[i] - c.height[i - 1]) < 0.08, "\(i): \(c.height[i - 1]) \(c.height[i])") }
        // Half of it at 15 points, nothing at 60.
        near(Swell.amount(0), 1); near(Swell.amount(15), 0.5); near(Swell.amount(60), 0, 0); check(Swell.amount(45) < 0.06)
    }),
    ("edge: it moves as in the drawing, and never swings", {
        // The heights that the drawing itself says on the path of its film (window.seek in solid.html, version 2).
        var s = Swell(notch), t = 0.0
        for (at, high) in [(1.2, 0.572), (2.55, 1.377), (4.4, 0.950), (5.4, 0.442)] {
            while t < at - 1e-6 { s.tick(frame, to: Near.at(t, Near.notch)); t += frame }
            near(Double(s.height.max()!), high, 0.03)
        }
        var r = Swell(notch), last: Float = 0, n = 0
        while r.tick(frame, to: CGPoint(x: 755, y: 32)) { let h = r.height.max()!; check(h >= last && h <= Float(W.height), "\(last) to \(h)"); last = h; n += 1; if n == 14 { check((0.6 ... 0.9).contains(h / Float(W.height)), "after a quarter second: \(h)") } }
        n = 0
        while r.tick(frame, to: nil) { let h = r.height.max()!; check(h <= last && r.height.min()! >= 0, "\(last) to \(h)"); last = h; n += 1 }
        check(r.isFlush && r.height.allSatisfy { $0 == 0 } && r.speed.allSatisfy { $0 == 0 } && (30 ... 150).contains(n), "\(n)")
        check(!r.tick(frame, to: nil) && !r.tick(frame, to: CGPoint(x: 755, y: 400)))
        // The same way at 30, 60 and 120 pictures a second.
        let ways = [30.0, 60, 120].map { f -> Double in var s = Swell(notch); for _ in 0 ..< Int(f / 2) { s.tick(1 / f, to: CGPoint(x: 700, y: 34)) }; return Double(s.height.max()!) }
        near(ways[0], ways[2], 0.001); near(ways[1], ways[2], 0.001)
    }),
    ("edge: the colours follow softly: none flashes up when the pointer goes at once, and none turns cool under an opening sheet", {
        for opens in [false, true] {
            var s = Swell(strip), cool: Float = 0
            for _ in 0 ..< 60 { s.tick(frame, to: CGPoint(x: 760, y: 33)) }
            cool = s.cool.max()!
            for n in 0 ..< 60 {
                let (warm, was) = (s.warm, s.cool)
                s.tick(frame, to: nil, opens: opens)
                for i in warm.indices { check(abs(s.warm[i] - warm[i]) < 0.12 && abs(s.cool[i] - was[i]) < 0.18, "\(n): \(warm[i]) to \(s.warm[i]), \(was[i]) to \(s.cool[i])") }
                if opens { check(s.cool.max()! <= max(cool, 0.08), "\(s.cool.max()!)") }
            }
            check(!opens || s.warm.max()! < 0.1)
        }
    }),
    ("edge: a pointer that jumps across the screen: the old place sinks while the new one rises", {
        for b in [strip, flat] {
            var s = Swell(b), last = s.height
            let places: [CGPoint?] = [CGPoint(x: b.left - 100, y: 2), CGPoint(x: b.right + 100, y: 2), CGPoint(x: 5, y: 900), nil, CGPoint(x: b.left, y: 1), CGPoint(x: b.right - 5, y: b.bottom), CGPoint(x: -4000, y: 0)]
            for n in 0 ..< 400 {
                // At last a new place with every picture.
                let t = n % 7 == 3 ? 0.05 : frame
                s.tick(t, to: places[(n < 300 ? n / 20 : n) % places.count])
                // No faster than a point rises that the pointer touches.
                for i in last.indices { check(abs(s.height[i] - last[i]) < Float(7.5 * t) && s.height[i] >= 0 && s.height[i] <= Float(W.height), "\(n), \(i): \(last[i]) to \(s.height[i])") }
                check(s.height.first == 0 && s.height.last == 0)
                last = s.height
            }
            var n = 0
            while s.tick(frame, to: nil) { n += 1 }
            check(s.isFlush && n < 150)
        }
    }),
    ("edge: the strip gets another width while the edge is out: it stays out where it was", {
        var s = rested(strip, CGPoint(x: 700, y: 34))
        let before = [620.0, 700, 760, 860].map { out(s, $0, 33) }
        var b = strip
        b.left = 556.5; b.right = 1010
        s.change(b)
        for (x, h) in zip([620.0, 700, 760, 860], before) { near(out(s, x, 33), h, 0.01) }
        check(s.height.first == 0 && s.height.last == 0 && !s.isFlush && s.body == b)
        var empty = Swell(strip)
        empty.change(b)
        check(empty.isFlush && empty.body == b)
    }),
    ("edge: the picture: no gap to the strip's own edge, one hard edge, at 1x and 2x, over white", {
        let model = Render.model("closed-working", material: .blend)!
        model.run(to: 3)
        let b = model.stage.black, m = (b.left + b.right) / 2
        for scale in [1.0, 2] {
            guard let white = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            white.setFillColor(.white); white.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
            guard let camera = Camera(size: CGSize(width: 1512, height: 80), scale: scale, backdrop: white.makeImage()) else { check(false); return }
            let edge = SwellStage(scale: scale), k = Int(scale)
            camera.look(at: edge)
            camera.look(at: model.stage)
            let before = Pixels(camera.shoot()!)
            for p in [CGPoint(x: m, y: 34), CGPoint(x: b.left - 2, y: 16), CGPoint(x: b.right + 40, y: 1)] {
                var n = 0
                while edge.tick(frame, b, pointer: p), n < 600 { n += 1 }
                let i = Pixels(camera.shoot()!), s = edge.swell!
                /// Black without a hole up to where the swell ends, and then no more.
                func run(_ what: String, _ all: [SIMD4<Int>], _ far: Double) {
                    let dark = all.map { 1 - Double($0.max(axes: 3)) / 255 }
                    let whole = dark.prefix { $0 > 0.98 }.count
                    check(abs(Double(whole) - far * scale) <= 1.01, "\(scale)x, pointer \(p), \(what): \(whole) for \(far * scale), \(all.prefix(4))")
                    check(dark.dropFirst(whole + 1).allSatisfy { $0 < 0.5 }, "\(scale)x \(what): black again behind \(dark)")
                }
                for x in stride(from: b.left + 12, to: b.right - 12, by: 7) { run("below \(x)", (0 ..< 14 * k).map { i[Int(x * scale), 30 * k + $0] }, 3 + out(s, x, b.bottom)) }
                for y in stride(from: 8.0, to: 22, by: 3) {
                    run("left \(y)", (0 ..< 14 * k).map { i[Int((b.left + 3) * scale) - 1 - $0, Int(y * scale)] }, 3 + out(s, b.left - 0.01, y))
                    run("right \(y)", (0 ..< 14 * k).map { i[Int((b.right - 3) * scale) + $0, Int(y * scale)] }, 3 + out(s, b.right + 0.01, y))
                }
                for x in [b.left - 150, b.left - 80, b.left - 20, b.right + 20, b.right + 90] { run("above \(x)", (0 ..< 8 * k).map { i[Int(x * scale), $0] }, out(s, x, 0)) }
                // The words on the strip are as they were.
                for y in stride(from: 7 * k, to: 26 * k, by: 1) { for x in stride(from: Int((b.left + 40) * scale), to: Int((b.right - 8) * scale), by: 3) where i[x, y] != before[x, y] { check(false, "the strip itself changed at \(x), \(y)") } }
            }
            var n = 0
            while edge.tick(frame, b, pointer: nil), n < 600 { n += 1 }
            check(edge.picture == nil && Pixels(camera.shoot()!).bytes.elementsEqual(before.bytes) == true || edge.layer.isHidden)
            for l in [camera.shoot()!] { let i = Pixels(l); check((0 ..< i.width).allSatisfy { x in x > Int((b.left - 8) * scale) && x < Int((b.right + 8) * scale) || i[x, 0].x == 255 }, "something stays at the upper edge") }
        }
    }),
    ("edge: the picture alone: colour only outside the black, light held back and never more given, and a menu's words stay clear", {
        for (b, scale) in [(notch, 2.0), (strip, 2), (strip, 1), (flat, 1), (flat, 2)] {
            let edge = SwellStage(scale: scale)
            check(edge.picture == nil)
            var most = 0, warm = 0, cool = 0, words = 0
            for n in 0 ..< 240 {
                // Along everything that answers and back.
                let x = b.left - 150 + (b.right - b.left + 300) * (0.5 - 0.5 * cos(Double(n) / 240 * 2 * .pi))
                edge.tick(frame, b, pointer: CGPoint(x: x, y: b.isFlat || x < b.left || x > b.right ? 4 : 36))
                guard n % 8 == 7, let p = edge.picture else { continue }
                let i = Pixels(p), at = edge.canvas!.frame
                for row in 0 ..< i.height { for column in 0 ..< i.width {
                    let c = i[column, row], x = at.minX + (Double(column) + 0.5) / scale, y = (Double(row) + 0.5) / scale
                    guard c != .zero else { continue }
                    let far = b.distance(CGPoint(x: x, y: y))
                    if c.x > c.w || c.y > c.w || c.z > c.w { check(false, "more light than strength: \(c)") }
                    if far < -0.5 / scale { if c != SIMD4(0, 0, 0, 255) { check(false, "colour in the black at \(x), \(y): \(c)") } }
                    if far > W.height + W.ends { check(false, "it reaches \(far)") }
                    if far > W.height + 1 { most = max(most, c.w); warm = max(warm, c.x - c.z); cool = max(cool, c.z - c.x) }
                    if y > 10, y < 23, x < b.left - 20 || x > b.right + 20 { words = max(words, c.w) }
                } }
            }
            check(most < 200 && warm > 40 && cool > 40, "\(b.isFlat) \(scale): \(most) \(warm) \(cool)")
            // The names of the menus begin 10 points below the edge.
            check(words < 26, "over the menus \(words) of 255")
            // Where the pointer rests nothing but a breath is left there.
            while edge.tick(frame, b, pointer: CGPoint(x: b.left - 60, y: 14)) {}
            if let p = edge.picture { let i = Pixels(p); var rests = 0; for row in Int(10 * scale) ..< min(i.height, Int(23 * scale)) { for column in 0 ..< Int(170 * scale) { rests = max(rests, i[column, row].w) } }; check(rests < 6, "\(rests)") } else { check(false, "nothing is out") }
        }
    }),
    ("edge: a monitor without a notch: nothing black at rest, and the same place in the middle", {
        let b = Swell.Body(monitor)
        check(b.isFlat && b.left == 1187.5 && b.right == 1372.5, "\(b)")
        same(Swell.Body(Render.macBook), notch)
        let edge = SwellStage(scale: 1)
        edge.tick(frame, b, pointer: nil)
        check(edge.picture == nil && edge.layer.isHidden)
        while edge.tick(frame, b, pointer: CGPoint(x: 1280, y: 0)) {}
        let i = Pixels(edge.picture!), at = edge.canvas!.frame
        same(i[Int(1280 - at.minX), 0].w, 255); check((120 ... 150).contains(i[Int(1280 - at.minX), 1].w), "a point and a half: \(i[Int(1280 - at.minX), 1])")
        same(i[0, 0].w, 0); same(i[i.width - 1, 0].w, 0)
        while edge.tick(frame, b, pointer: nil) {}
        check(edge.picture == nil && edge.layer.isHidden)
    }),
    ("edge: reduced motion: the haze without the swell", {
        let still = SwellStage(scale: 2), moves = SwellStage(scale: 2)
        for n in 0 ..< 60 { let p = CGPoint(x: 700 + Double(n), y: 35); still.tick(frame, notch, pointer: p, isStill: true); moves.tick(frame, notch, pointer: p) }
        let a = Pixels(still.picture!), b = Pixels(moves.picture!), at = still.canvas!.frame
        var haze = 0, black = 0
        for row in 65 ..< a.height { for column in 0 ..< a.width { haze = max(haze, a[column, row].w); black = max(black, b[column, row].w) } }
        check(haze > 40 && haze < 200 && black == 255, "\(haze) \(black)")
        check((0 ..< a.width).allSatisfy { x in let c = at.minX + Double(x) / 2; return c > 660 && c < 851 || a[x, 0].w < 200 })
    }),
    ("edge: from the swell into the opening sheet nothing jumps", {
        let m = Render.model("closed-working", material: .blend)!
        m.run(to: 3)
        let edge = SwellStage(scale: 2), x = 760.0
        for _ in 0 ..< 90 { edge.tick(frame, m.stage.black, pointer: CGPoint(x: x, y: 30)) }
        near(out(edge.swell!, x, m.stage.black.bottom), W.height, 0.03)
        // The pointer has rested on the strip: it opens.
        var t = 3.0, last = m.stage.black.bottom + out(edge.swell!, x, m.stage.black.bottom), lastOut = W.height, sheet = 0.0, opens = 0.0
        m.send(.enter, at: t)
        while t < 5 {
            t += frame / 2
            m.run(to: t)
            if m.stage.hasSheet, opens == 0 { opens = t }
            if Int((t * 120).rounded()) % 2 == 0 { edge.tick(frame, m.stage.black, pointer: m.stage.hasSheet ? nil : CGPoint(x: x, y: 30), opens: m.stage.hasSheet) }
            let high = out(edge.swell!, x, m.stage.black.bottom), below = max(m.stage.black.bottom + high, m.stage.moment.sheet.maxY)
            // Later the sheet swings a little by itself, far below.
            check(below >= last - 0.05 || opens > 0 && t > opens + 0.3, "the black goes back from \(last) to \(below), \(t - opens) s after it began to open")
            check(below - last <= max(0.05, m.stage.moment.sheet.height - sheet + 0.05), "a jump from \(last) to \(below)")
            check(abs(high - lastOut) < 0.08, "\(lastOut) to \(high)")
            (last, lastOut, sheet) = (below, high, m.stage.moment.sheet.height)
        }
        near(opens, 3 + Design.Time.rest, 0.03)
        check(edge.isFlush && edge.layer.isHidden, "it is still out under the open sheet")
    }),
    ("edge: the windows: they never take a click, lie under open menus, and nothing runs while the pointer is far", {
        var p = CGPoint(x: 300, y: 300)
        let all = panels([Render.macBook, monitor]) { p }
        same(all.all.count, 2)
        for w in all.all {
            check(w.ignoresMouseEvents && !w.canBecomeKey && !w.canBecomeMain && !w.isVisible && w.isUp && w.contentView?.acceptsFirstMouse(for: nil) == false)
            check(w.level.rawValue > NSWindow.Level.statusBar.rawValue && w.level.rawValue < NSWindow.Level.popUpMenu.rawValue && w.level.rawValue < StagePanel(Render.model("closed", material: .blend)!.stage).level.rawValue)
            check(!w.isRunning && w.stage.canvas == nil, "something runs")
        }
        // As large as the place where the pointer counts, at the very top of its own screen.
        same(all.all[0].frame, CGRect(x: 663 - 284, y: 982 - 92, width: 185 + 2 * 284, height: 92))
        same(all.all[1].frame, CGRect(x: 1512 + 903, y: 1380, width: 754, height: 60))
        // Everywhere else on both screens nothing begins.
        for q in [CGPoint(x: 370, y: 981), CGPoint(x: 755, y: 885), CGPoint(x: 1200, y: 982), CGPoint(x: 1511, y: 500), CGPoint(x: 1520, y: 1439), CGPoint(x: 2792, y: 1370), CGPoint(x: 755, y: 1100), CGPoint(x: -50, y: 970)] {
            p = q; all.look()
            check(!all.all[0].isRunning && !all.all[1].isRunning, "\(q)")
        }
        p = CGPoint(x: 755, y: 945); all.look()
        check(all.all[0].isRunning && !all.all[1].isRunning)
        p = CGPoint(x: 2792, y: 1440); all.look()          // on the very edge
        check(all.all[1].isRunning)
        all.show(on: [], isStill: false)
        check(all.all.isEmpty)
    }),
    ("edge: the window shows it at its place, the right way up, on both screens", {
        for (s, p, scale) in [(Render.macBook, CGPoint(x: 700, y: 947), 2.0), (monitor, CGPoint(x: 1512 + 1230, y: 1437), 1)] {
            let all = panels([s]) { p }, w = all.all[0], size = CGSize(width: s.frame.width, height: 100)
            var t = 0.0
            while t < 0.4 { t += frame; w.tick(t) }
            guard let content = w.contentView, let one = Camera(size: size, scale: scale, backdrop: nil), let two = Camera(size: size, scale: scale, backdrop: nil) else { check(false); return }
            // The window makes its tree of layers a moment later.
            turn(0.1)
            content.layoutSubtreeIfNeeded()
            var up: CALayer = w.stage.layer
            while let above = up.superlayer { up = above }
            one.look(atWindow: up, w.frame.size, at: CGPoint(x: w.frame.minX - s.frame.minX, y: 0))
            let a = Pixels(one.shoot()!)
            let plain = SwellStage(scale: scale)
            t = 0
            while t < 0.4 { t += frame; plain.tick(frame, Swell.Body(s), pointer: CGPoint(x: p.x - s.frame.minX, y: s.frame.maxY - p.y)) }
            two.look(at: plain)
            let b = Pixels(two.shoot()!), rest = Pixels(Camera(size: size, scale: scale, backdrop: nil)!.shoot()!)
            if let to = ProcessInfo.processInfo.environment["HUB_SHOTS"] { try Camera.save(one.shoot(), to + "/edge-window-\(Int(scale)).png"); try Camera.save(two.shoot(), to + "/edge-plain-\(Int(scale)).png") }
            check(zip(a.bytes, b.bytes).allSatisfy { abs(Int($0) - Int($1)) <= 2 }, "the window shows something else")
            check(zip(b.bytes, rest.bytes).filter { $0 != $1 }.count > 2000, "nothing is out")
            all.show(on: [], isStill: false)
        }
    }),
    ("edge: two monitors: only the one with the pointer comes out, and one that is unplugged takes its edge along", {
        var p = CGPoint(x: 1512 + 1280, y: 1438), t = 10.0
        let all = panels([Render.macBook, monitor]) { p }, (mac, far) = (all.all[0], all.all[1])
        @MainActor func run(_ s: Double) { for _ in 0 ..< Int(s * 60) { t += frame; for w in all.all { w.tick(t) } } }
        run(1)
        check(mac.stage.isFlush && !far.stage.isFlush && far.stage.picture != nil)
        // Over to the other screen in one step.
        p = CGPoint(x: 700, y: 946)
        run(0.3)
        check(!mac.stage.isFlush && !far.stage.isFlush)
        run(2)
        check(!mac.stage.isFlush && far.stage.isFlush && far.stage.picture == nil)
        p = CGPoint(x: 1512 + 1280, y: 1438)
        all.look()
        run(0.5)
        check(far.isRunning && !far.stage.isFlush)
        all.show(on: [Render.macBook], isStill: false)
        check(all.all.count == 1 && all.all[0] === mac && !far.isRunning && !far.isUp, "the window of a screen that is gone goes on")
        run(3)
        check(mac.stage.isFlush)
        // Plugged in again it begins at rest.
        all.show(on: [Render.macBook, monitor], isStill: false)
        check(all.all.count == 2 && all.all[0] === mac && all.all[1] !== far && all.all[1].stage.isFlush)
        // Another resolution is another edge.
        var other = Render.macBook
        (other.scale, other.frame.size.width) = (1, 1800)
        all.show(on: [other], isStill: true)
        check(all.all.count == 1 && all.all[0] !== mac && !mac.isUp && all.all[0].isStill)
        all.show(on: [], isStill: false)
    }),
    ("edge: in the app: on every screen, not over an open sheet, not in sleep, not during a film, not when it is turned off", {
        HubPanel.staysHidden = true
        NSApplication.shared.setActivationPolicy(.prohibited)
        let y = Yard(listens: false), app = App(home: y.home, isReal: false)
        var screens = [Render.macBook, monitor], isLocked = false, ahead = Ahead(), p = CGPoint(x: 100, y: 100)
        app.facts = { screens }
        app.isLocked = { isLocked }
        app.ahead = { ahead }
        app.swells.pointer = { p }
        let desk = App.ofTests
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        turn(5) { app.model != nil }
        guard let m = app.model else { check(false, "no state"); return }
        @MainActor func edges() -> [SwellPanel] { app.swells.all }
        turn(1)
        same(edges().count, 2)
        check(edges().allSatisfy { !$0.isRunning })
        // On the screen of the strip it is the strip that swells, elsewhere the middle of the edge.
        let black = m.stage.black
        check(black.left < 650 && black.right >= 860 && black.bottom == 33 && edges()[0].frame.minX == (black.left - 284).rounded(.down), "\(black) \(edges()[0].frame)")
        var t = CACurrentMediaTime()
        @MainActor func run(_ s: Double) { for _ in 0 ..< Int(s * 60) { t += frame; for w in edges() { w.tick(t) } } }
        p = CGPoint(x: 700, y: 946)
        app.swells.look()
        check(edges()[0].isRunning && !edges()[1].isRunning)
        run(1)
        check(!edges()[0].stage.isFlush && edges()[0].stage.swell?.body == m.stage.black)
        // The sheet opens over it, and while it is open nothing answers.
        HotKeys.send(.shortcut, isDown: true); HotKeys.send(.shortcut, isDown: false)
        check(m.machine.isOpen && m.stage.hasSheet)
        run(2.5)
        check(edges()[0].stage.isFlush, "it answers under an open sheet")
        HotKeys.send(.shortcut, isDown: true); HotKeys.send(.shortcut, isDown: false)
        for i in 1 ... 120 { m.stage.tick(CACurrentMediaTime() + Double(i) / 60) }
        run(1)
        check(!m.stage.hasSheet && !edges()[0].stage.isFlush)
        // The lid, or the screen goes to sleep, in the middle of it.
        let was = edges()[0]
        desk.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        check(edges().isEmpty && !was.isRunning && !was.isUp)
        app.swells.look()
        desk.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        check(edges().count == 2 && edges()[0] !== was && edges().allSatisfy { $0.stage.isFlush })
        run(1)
        check(!edges()[0].stage.isFlush, "it does not answer after sleep")
        // The strip's screen goes while it is out: the strip moves to the monitor, and its edge with it.
        screens = [monitor]
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        same(edges().count, 1)
        run(1)
        check(edges()[0].stage.isFlush && abs((m.stage.black.left + m.stage.black.right) / 2 - 1280) < 150 && edges()[0].stage.swell?.body.isFlat == false, "\(m.stage.black)")
        screens = []
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        check(edges().isEmpty)
        screens = [Render.macBook]
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        same(edges().count, 1)
        isLocked = true
        desk.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        check(edges().isEmpty, "over a locked screen")
        isLocked = false
        ahead = Ahead(fills: true, keepsAwake: true)
        desk.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        check(m.machine.isQuiet && edges().isEmpty, "during a film")
        ahead = Ahead()
        desk.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        same(edges().count, 1)
        // Off, and on again, while the app runs.
        try Settings.set(.edgeAnswers, false, home: y.home)
        check(turn(6) { edges().isEmpty }, "it is still there after it was turned off")
        p = CGPoint(x: 700, y: 950)
        app.swells.look()
        check(edges().isEmpty)
        try Settings.set(.edgeAnswers, true, home: y.home)
        check(turn(6) { edges().count == 1 })
        withExtendedLifetime(app) {}
    }),
]

private extension SIMD4 where Scalar == Int { func max(axes: Int) -> Int { (0 ..< axes).map { self[$0] }.max()! } }
