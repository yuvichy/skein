import AppKit
import IOSurface

/// The picture of a swell: only what is added to the black that stands there. Inside the strip it is black as well, so that no gap can show,
/// and outside it is empty as soon as nothing is out. The colours are light held back and light given, so it needs to know nothing of what
/// lies behind and records nothing.
struct SwellCanvas {
    /// In points of the screen, on whole pixels.
    let frame: CGRect
    /// `width`: also the length of a line in memory.
    let scale: Double, width: Int, height: Int
    private let way: Swell.Way
    /// Everything about one pixel that does not change while the strip stays as it is.
    private struct Pixel {
        var at: Int32
        /// Where on the way it is nearest to the strip and to the edge of the screen beside it, in half points; -1: it is not near it. And how far.
        var onStrip: Int32 = -1, onEdge: Int32 = -1
        var strip: Float = 0, edge: Float = 0
        /// How much nearer the black is in the small ears of the strip; and 1 by the part of the pixel that is not black at rest.
        var ear: Float, free: Float
    }
    private let pixels: [Pixel]
    /// The pixels of each half point begin here: first those with two places, then the others from near to far.
    private let begins: [Int]
    /// Which points of the swell each half point lies between.
    private let between: [(point: Int, part: Float)]

    /// Both skirts, by distance: warm, cool.
    private static let fine: Float = 64
    private static let skirts: [SIMD2<Float>] = (0 ... Int(Design.Swell.ends * 64)).map { n in
        let d = Design.Swell.self, e = Double(n) / 64
        return e >= d.ends - 1 / 64 ? .zero : SIMD2(Float(exp(-e * e / (2 * d.warm * d.warm))), Float(exp(-e * e / (2 * d.cool * d.cool))))
    }
    /// From this distance on a haze of so many 255ths is less than half a one.
    private static let sees: [Float] = (0 ... 256).map { n in n == 0 ? 0 : Float(min(Design.Swell.ends, Design.Swell.warm * (2 * log(Double(n) * 2)).squareRoot())) }

    init(_ swell: Swell, scale: Double) {
        let b = swell.body, d = Design.Swell.self, far = d.height + d.ends, way = swell.way
        (self.way, self.scale) = (way, scale)
        let left = (b.left - d.beside).rounded(.down), right = (b.right + d.beside).rounded(.up)
        // Lines of 128 bytes, as every graphics chip takes them.
        (width, height) = ((Int((right - left) * scale) + 31) / 32 * 32, Int(((b.bottom + far) * scale).rounded(.up)))
        frame = CGRect(x: left, y: 0, width: Double(width) / scale, height: Double(height) / scale)
        let halves = Int((way.length * 2).rounded(.up)) + 1, points = swell.height.count
        between = (0 ..< halves).map { n in let at = Double(n) / 2 / swell.step, i = min(Int(at), points - 2); return (i, Float(min(at - Double(i), 1))) }
        var all: [Pixel] = [], begins = Array(repeating: 0, count: halves + 1)
        all.reserveCapacity(width * height)
        for row in 0 ..< height {
            for column in 0 ..< width {
                let x = left + (Double(column) + 0.5) / scale, y = (Double(row) + 0.5) / scale, (strip, edge) = way.nearest(x, y)
                let near = min(strip?.far ?? .infinity, edge?.far ?? .infinity)
                guard near < far, near > -2 else { continue }
                var ear = 0.0
                let beside = max(b.left - x, x - b.right)
                if beside > 0, beside < b.ear, y < b.ear { ear = near - (b.ear - hypot(b.ear - beside, b.ear - y)) }
                let rest = min(max(0.5 - (near - ear) * scale, 0), 1)
                var p = Pixel(at: Int32(row * width + column), ear: Float(ear), free: Float(1 / max(1 - rest, 0.02)))
                if let strip, strip.far < far { (p.onStrip, p.strip) = (Int32((strip.at * 2).rounded()), Float(strip.far)) }
                if let edge, edge.far < far { (p.onEdge, p.edge) = (Int32((edge.at * 2).rounded()), Float(edge.far)) }
                // The first place is always taken.
                if p.onStrip < 0 { (p.onStrip, p.strip, p.onEdge) = (p.onEdge, p.edge, -1) }
                all.append(p)
                begins[Int(p.onStrip) + 1] += 1
            }
        }
        for n in 0 ..< halves { begins[n + 1] += begins[n] }
        var next = begins, sorted = all
        for p in all { sorted[next[Int(p.onStrip)]] = p; next[Int(p.onStrip)] += 1 }
        func order(_ p: Pixel) -> Float { p.onEdge >= 0 ? -100 : p.strip }
        for n in 0 ..< halves { sorted[begins[n] ..< begins[n + 1]].sort { order($0) < order($1) } }
        (pixels, self.begins) = (sorted, begins)
    }

    func fits(_ s: Swell) -> Bool { s.way == way }

    /// The half points between which something is out, with room for a corner, where a pixel has two of them.
    func active(_ s: Swell) -> Range<Int>? {
        guard !s.isFlush, let a = s.height.firstIndex(where: { $0 > 0.001 }), let b = s.height.lastIndex(where: { $0 > 0.001 }) else { return nil }
        let room = 2 * (Design.Swell.height + Design.Swell.ends)
        return max(0, Int((Double(a) * s.step - room) * 2) - 2) ..< min(between.count, Int((Double(b) * s.step + room) * 2) + 3)
    }

    /// Draws the pixels of these half points, premultiplied, blue first. `isStill`: the haze without the swell.
    func draw(_ s: Swell, _ part: Range<Int>, isStill: Bool = false, into out: UnsafeMutablePointer<UInt32>) {
        let scale = Float(scale), light = Float(Design.Swell.light) * 255, lift: Float = isStill ? 0 : 1, inside = -0.5 / scale
        // Height, warm, cool: once along the edge, and not for every pixel.
        let edge = between.map { (i, t) -> SIMD4<Float> in
            let a = SIMD4(s.height[i] * lift, s.warm[i], s.cool[i], 0), b = SIMD4(s.height[i + 1] * lift, s.warm[i + 1], s.cool[i + 1], 0)
            return a + (b - a) * t
        }
        edge.withUnsafeBufferPointer { edge in Self.skirts.withUnsafeBufferPointer { skirts in pixels.withUnsafeBufferPointer { pixels in
            let last = Int32(skirts.count - 1)
            for half in part {
                let a = edge[half], ends = begins[half + 1], sees = a.x + 1 + Self.sees[Int(min(max(a.y, a.z) * 255 + 1, 256))]
                for n in begins[half] ..< ends {
                    let p = pixels[n]
                    var e = p.strip - a.x
                    if e - p.ear <= inside { out[Int(p.at)] = 0xFF00_0000; continue }
                    if p.onEdge < 0, p.strip > sees {
                        for rest in n ..< ends { out[Int(pixels[rest].at)] = 0 }
                        break
                    }
                    var skirt = skirts[Int(min(Int32(max(e, 0) * Self.fine), last))], warm = a.y * skirt.x, cool = a.z * skirt.y
                    if p.onEdge >= 0 {
                        // In the corner between strip and screen edge both hazes meet. Added up they would make a spot there.
                        let b = edge[Int(p.onEdge)], f = p.edge - b.x
                        skirt = skirts[Int(min(Int32(max(f, 0) * Self.fine), last))]
                        let w = b.y * skirt.x, c = b.z * skirt.y
                        e = min(e, f)
                        warm = (warm * warm * warm * warm + w * w * w * w).squareRoot().squareRoot()
                        cool = (cool * cool * cool * cool + c * c * c * c).squareRoot().squareRoot()
                    }
                    let black = min(max(0.5 - (e - p.ear) * scale, 0), 1), mine = max(0, 1 - (1 - black) * p.free), open = 1 - mine
                    // What blue loses is seen as warm, what red loses as cool; green lies between them.
                    let most = max(warm, cool), give = light * open
                    // Added to 2^23 a number stands rounded in the last bits.
                    let c = SIMD4<Float>(give * (most - warm), give * (most - 0.5 * (warm + cool)), give * (most - cool), (mine + open * most) * 255) + 8_388_608
                    let bits = unsafeBitCast(c, to: SIMD4<UInt32>.self) & 255
                    out[Int(p.at)] = bits.w << 24 | bits.z << 16 | bits.y << 8 | bits.x
                }
            }
        } } }
    }

    /// Empties them again.
    func clear(_ part: Range<Int>, _ out: UnsafeMutablePointer<UInt32>) {
        pixels.withUnsafeBufferPointer { for n in begins[part.lowerBound] ..< begins[part.upperBound] { out[Int($0[n].at)] = 0 } }
    }
}

/// Swell and picture together, as a layer without a window: for the app, for pictures and for tests.
@MainActor final class SwellStage {
    /// In points of the screen from its upper left corner, for a parent that counts from the top.
    let layer = Bare()
    private(set) var swell: Swell?
    private(set) var canvas: SwellCanvas?
    private let scale: Double
    /// The system may still show one, so the next picture goes into another.
    private var pages: [(surface: IOSurface, drawn: Range<Int>?)] = [], page = 0
    var isFlush: Bool { swell?.isFlush ?? true }

    init(scale: Double) {
        self.scale = scale
        layer.anchorPoint = .zero
        layer.contentsScale = scale
        layer.isHidden = true
    }

    /// Moves everything on by `t` seconds. False when all rests. Without a pointer it goes back, `opens`: under a sheet.
    @discardableResult func tick(_ t: Double, _ body: Swell.Body, pointer: CGPoint?, opens: Bool = false, isStill: Bool = false) -> Bool {
        if swell == nil { swell = Swell(body) } else if swell!.body != body { swell!.change(body) }
        let moves = swell!.tick(t, to: pointer, opens: opens)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        show(isStill)
        CATransaction.commit()
        return moves
    }

    private func show(_ isStill: Bool) {
        guard let swell, !swell.isFlush else {
            if !layer.isHidden { (layer.isHidden, layer.contents) = (true, nil) }
            return
        }
        if canvas == nil || canvas!.scale != scale || !canvas!.fits(swell) {
            let new = SwellCanvas(swell, scale: scale)
            if canvas?.width != new.width || canvas?.height != new.height { pages = [] } else { for i in pages.indices { empty(i) } }
            canvas = new
        }
        guard let canvas, let points = canvas.active(swell) else { return }
        if pages.isEmpty { pages = (0 ..< 3).compactMap { _ in Self.surface(canvas.width, canvas.height) }.map { ($0, nil) } }
        guard !pages.isEmpty else { return }
        page = (1 ... pages.count).map { (page + $0) % pages.count }.first { !pages[$0].surface.isInUse } ?? (page + 1) % pages.count
        let s = pages[page].surface
        s.lock(options: [], seed: nil)
        let out = s.baseAddress.assumingMemoryBound(to: UInt32.self)
        if let old = pages[page].drawn {
            canvas.clear(old.lowerBound ..< max(old.lowerBound, min(old.upperBound, points.lowerBound)), out)
            canvas.clear(min(old.upperBound, max(old.lowerBound, points.upperBound)) ..< old.upperBound, out)
        }
        canvas.draw(swell, points, isStill: isStill, into: out)
        s.unlock(options: [], seed: nil)
        pages[page].drawn = points
        layer.frame = canvas.frame
        layer.contents = s
        layer.isHidden = false
    }

    /// What the layer shows now, for tests and pictures.
    var picture: CGImage? {
        guard !layer.isHidden, let s = layer.contents as? IOSurface else { return nil }
        s.lock(options: .readOnly, seed: nil)
        defer { s.unlock(options: .readOnly, seed: nil) }
        let data = Data(bytes: s.baseAddress, count: s.bytesPerRow * s.height)
        return CGImage(width: s.width, height: s.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: s.bytesPerRow, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: CGDataProvider(data: data as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    private func empty(_ i: Int) {
        let s = pages[i].surface
        s.lock(options: [], seed: nil)
        memset(s.baseAddress, 0, s.allocationSize)
        s.unlock(options: [], seed: nil)
        pages[i].drawn = nil
    }

    private static func surface(_ w: Int, _ h: Int) -> IOSurface? {
        let s = IOSurface(properties: [.width: w, .height: h, .bytesPerElement: 4, .bytesPerRow: 4 * w, .pixelFormat: 0x4247_5241])   // BGRA
        guard let s, s.bytesPerRow == 4 * w else { return nil }
        if let space = CGColorSpace(name: CGColorSpace.sRGB)?.copyPropertyList() { IOSurfaceSetValue(s, "IOSurfaceColorSpace" as CFString, space) }
        return s
    }
}
