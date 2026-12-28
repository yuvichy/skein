import AppKit
@testable import HubCore

private let step = 1.0 / 120
@MainActor private func closed(_ s: HubState = Scenes.state()) -> Model {
    let m = Model(place: Place(Render.macBook), material: .blend, clock: { Scenes.clock })
    (m.state, m.yesterday, m.canShow) = (s, Scenes.yesterday, false)
    m.send(.time, at: 0)
    m.run(to: 1)
    return m
}
/// Every picture between two moments.
@MainActor private func film(_ m: Model, _ from: Double, _ to: Double, _ look: (Double) -> Void) { var t = from; while t < to { t += step; m.run(to: t); look(t) } }

@MainActor let stageTests: [Test] = [
    ("opening: shoulders first, then down, and it arrives", {
        let m = closed(), strip = m.stage.moment.strip, all = m.stage.place
        m.send(.shortcut, at: 1)
        var low = 0, last = 0.0, top = 0.0, comes = 0.0
        film(m, 1, 2) { t in
            let s = m.stage.moment.sheet
            if s.height < 10 { low += 1 }
            if s.height > 21, comes == 0 { comes = t; check(s.minX < strip.lowerBound - 80, "it comes down before the shoulders are out: \(s.minX)") }
            check(s.minX >= all.sheet.lowerBound - 0.5 && s.maxX <= all.sheet.upperBound + 0.5)
            check(s.height >= last - 6, "the sheet goes back up")
            (last, top) = (s.height, max(top, s.height))
            for (k, l) in m.stage.linesNow { check(l.alpha == 1 && l.scale == 1, "\(k) fades while the sheet opens") }
        }
        check(low <= 6, "\(low) pictures under 10 high")   // a twentieth of a second, as in the mockup
        same(m.stage.moment.sheet, CGRect(x: all.sheet.lowerBound, y: all.band, width: 1040, height: m.scene!.sheet!.height))
        check(top < m.scene!.sheet!.height * 1.02, "it swings \(top)")
        check(!m.stage.tick(3), "nothing may run while all rests")
    }),
    ("the text stands still while the sheet opens and closes", {
        let m = closed()
        m.send(.shortcut, at: 1)
        m.run(to: 1 + step)
        let at = m.stage.linesNow.mapValues(\.at)
        check(at.count > 30)
        film(m, 1 + step, 2) { _ in same(m.stage.linesNow.mapValues(\.at), at) }
        m.send(.shortcut, at: 2)
        var last = m.stage.moment.sheet.height, widthAtHalf = 0.0
        let full = last
        film(m, 2, 3) { _ in
            let s = m.stage.moment
            check(s.sheet.height <= last)
            last = s.sheet.height
            if last > full * 0.52 { widthAtHalf = s.sheet.width }
            if !m.stage.linesNow.isEmpty { same(m.stage.linesNow.mapValues(\.at), at); check(m.stage.linesNow.values.allSatisfy { $0.alpha == 1 }) }
            if last > 5 { near(s.barAlpha, 1, 0.001) }
        }
        same(widthAtHalf, 1040)      // the shoulders wait for the lower edge
        same(last, 0)
        check(m.stage.linesNow.isEmpty && !m.stage.hasSheet && !m.stage.tick(4))
    }),
    ("turned round on the way it does not jump", {
        let m = closed()
        m.send(.shortcut, at: 1)
        m.run(to: 1.2)
        var last = m.stage.moment.sheet
        m.send(.shortcut, at: 1.2)
        film(m, 1.2, 1.3) { _ in let s = m.stage.moment.sheet; check(abs(s.height - last.height) < 60 && abs(s.width - last.width) < 130, "\(last) to \(s)"); last = s }
        m.send(.shortcut, at: 1.3)
        film(m, 1.3, 2.5) { _ in let s = m.stage.moment.sheet; check(abs(s.height - last.height) < 60 && abs(s.width - last.width) < 130, "\(last) to \(s)"); last = s }
        same(last.height, m.scene!.sheet!.height)
    }),
    ("the bar glides to a neighbour of the same thing and is set down elsewhere", {
        let m = Render.model("idea", material: .blend)!
        m.run(to: 3)
        @MainActor func y(_ k: String) -> Double { Double(m.scene!.sheet!.spot(k)!.bar.minY) }
        let i = m.scene!.sheet!.spots.filter { $0.stop.item == "i:kite" }.map(\.stop.key)
        check(i.count == 4, "\(i)")
        m.send(.key(.down), at: 3)       // to the row below
        m.run(to: 3 + step)
        check(m.stage.moment.bar.minY > y(i[1]) && m.stage.moment.bar.minY < y(i[2]), "it does not glide")
        m.run(to: 4)
        m.send(.key(.down), at: 4)
        m.run(to: 5)
        m.send(.key(.down), at: 5)       // to the next idea
        m.run(to: 5 + step)
        near(m.stage.moment.bar.minY, y(m.machine.bar!), 0.01)
        same(m.stage.moment.barAlpha, 1)
        // Nine Downs, 30 ms apart: the bar is where the keys are.
        let n = Render.model("eight", material: .blend)!
        n.run(to: 3)
        var t = 3.0
        for _ in 0 ..< 9 {
            n.send(.key(.down), at: t)
            film(n, t, t + 0.03) { _ in
                let s = n.scene!.sheet!.spot(n.machine.bar)!
                near(n.stage.moment.bar.minY + n.stage.scrolled(s.side), s.bar.minY, 30)
                same(n.stage.moment.barAlpha, 1)
            }
            t += 0.03
        }
    }),
    ("unfolding: what stays travels at full strength, and the bar comes when all has arrived", {
        let m = Render.model("hub", material: .blend)!
        m.run(to: 2)
        m.setBar("i:kite:t")
        m.run(to: 3)
        same(m.machine.bar, "i:kite:t")
        let before = m.stage.linesNow
        m.send(.key(.press), at: 3); m.send(.release, at: 3)
        same(m.machine.open, "i:kite")
        var last = before["i:clock:t"]!.at.y
        film(m, 3, 4) { t in
            let now = m.stage.linesNow
            for (k, l) in now where before[k] != nil && !k.hasSuffix(":says") { check(l.alpha == 1 || k.hasPrefix("i:kite"), "\(k) is at \(l.alpha)") }
            let y = now["i:clock:t"]!.at.y
            check(y >= last - 0.01 && y - last < 40, "at \(t): \(last) to \(y)")
            last = y
            if m.stage.moment.barAlpha > 0, t > 3.13 { near(m.stage.moment.bar.minY, m.scene!.sheet!.spot(m.machine.bar)!.bar.minY, 0.01) }
        }
        near(m.stage.moment.barAlpha, 1, 0.001)
        near(last, m.scene!.sheet![.right].blocks.first { $0.key == "i:clock" }!.frame.minY + m.scene!.sheet![.right].blocks.first { $0.key == "i:clock" }!.pieces.first { $0.key == "i:clock:t" }!.frame.minY, 0.01)
    }),
    ("reduced motion: there at once", {
        let m = closed()
        m.stage.reducedMotion = true
        m.send(.shortcut, at: 1)
        same(m.stage.moment.sheet.height, m.scene!.sheet!.height)
        m.run(to: 1.4)
        check(!m.stage.tick(1.5))
        m.send(.key(.down), at: 1.5)
        same(m.stage.moment.bar.minY, m.scene!.sheet!.spot(m.machine.bar)!.bar.minY)
        m.send(.shortcut, at: 1.6)
        same(m.stage.moment.sheet.height, 0)
    }),
    ("a long column scrolls with the bar, and its end can be reached", {
        let small = Render.macBook(1147, 665)
        let m = Render.model("eight", material: .blend, screen: small)!
        m.run(to: 2)
        let reach = m.scene!.sheet!.left.reach
        check(reach > 0)
        var t = 2.0
        for _ in 0 ..< 20 {
            m.send(.key(.down), at: t); t += 0.4; m.run(to: t)
            let s = m.scene!.sheet!.spot(m.machine.bar)!, y = s.bar.minY - m.stage.scrolled(s.side)
            check(y >= 0 && y + 24 <= m.scene!.sheet!.view, "the bar is out of sight at \(y)")
        }
        near(m.stage.scrolled(.left), reach, 0.1)
    }),
    ("pictures are the same at 60 and at 120 a second", {
        var a = Spring(0), b = Spring(0)
        a.go(100, .open); b.go(100, .open)
        for _ in 0 ..< 6 { a.step(1 / 60) }
        for _ in 0 ..< 12 { b.step(1 / 120) }
        near(a.x, b.x, 1e-9); near(a.v, b.v, 1e-6)
    }),
    ("the strip in a new place after another screen", {
        let m = closed()
        m.send(.shortcut, at: 1); m.run(to: 2)
        let outside = Place(ScreenFacts(frame: CGRect(x: 0, y: 0, width: 2560, height: 1440), visible: CGRect(x: 0, y: 0, width: 2560, height: 1415), top: 0, left: nil, right: nil, scale: 1))
        m.change(place: outside, at: 2)
        m.run(to: 2.5)
        same(m.stage.moment.sheet.minX, outside.sheet.lowerBound)
        same(m.stage.moment.sheet.minY, 25)
        same(m.stage.root.all.filter { $0.contentsScale != 1 }.count, 0)
    }),
    ("contrast in the picture itself: text on ground and on the bar", {
        for material in Material.allCases {
            let m = Render.model("hub", material: material)!, cam = Camera(size: Render.macBook.frame.size, scale: 2, backdrop: nil)!
            cam.look(at: m.stage)
            m.run(to: 3)
            let rep = NSBitmapImageRep(cgImage: cam.shoot()!)
            func light(_ c: NSColor) -> Double { let l = [c.redComponent, c.greenComponent, c.blueComponent].map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }; return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2] }
            for l in Render.measures(m) {
                let x = number(l["x"]), base = number(l["baseline"]), w = number(l["width"])
                // The strongest pixel against the most common one in the line's box.
                var all: [Double] = []
                for px in stride(from: Int(x * 2), to: Int((x + min(w, 60)) * 2), by: 1) { for py in Int((base - 9) * 2) ..< Int((base + 1) * 2) { all.append(light(rep.colorAt(x: px, y: py)!)) } }
                let s = all.sorted(), dark = s[0], bright = s.last!, ground = material == .light && base > 33 ? s[s.count * 3 / 4] : s[s.count / 4]
                let far = abs(bright - ground) > abs(ground - dark) ? bright : dark
                let ratio = (max(far, ground) + 0.05) / (min(far, ground) + 0.05)
                check(ratio >= 4.5, "\(material) \(l["text"]!): \(ratio)")
            }
        }
    }),
]

/// How much of the strip's lower left corner is black, picture by picture.
@MainActor private func corner(_ m: Model, _ from: Double, _ to: Double) -> [Double] {
    let cam = Camera(size: Render.macBook.frame.size, scale: 2, backdrop: nil)!, p = m.stage.place
    cam.look(at: m.stage)
    let box = CGRect(x: p.origin + m.stage.moment.strip.lowerBound - 2, y: p.band - 12, width: 12, height: 14)
    var out: [Double] = []
    film(m, from, to) { _ in
        let rep = NSBitmapImageRep(cgImage: cam.shoot(box)!)
        var dark = 0.0
        for x in 0 ..< rep.pixelsWide { for y in 0 ..< rep.pixelsHigh { dark += 1 - min(1, Double(rep.colorAt(x: x, y: y)!.blueComponent) / 0.16) } }
        out.append(dark / Double(rep.pixelsWide * rep.pixelsHigh))
    }
    return out
}
@MainActor let cornerTests: [Test] = [
    ("the strip's corners get round little by little when the sheet goes", {
        let m = closed()
        m.send(.shortcut, at: 1); m.run(to: 2)
        m.send(.shortcut, at: 2)
        let all = corner(m, 2.15, 2.6)
        check(all.first! > 0.9 && all.last! < 0.75, "\(all.first!) to \(all.last!)")
        let most = zip(all, all.dropFirst()).map { abs($0 - $1) }.max()!
        // The higher the sheet, the faster it is at the end.
        check(most < 0.07, "a jump of \(most): \(all.map { ($0 * 100).rounded() })")
    }),
]
