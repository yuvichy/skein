import AppKit

/// How a result looks and lands: the line itself swells into a small dot there and flows back, in green that fades along the line into its grey. Where it
/// stands and which results are one comes from `Lines.results`.
@MainActor final class ResultMark {
    let layer = Bare()
    private let body = Bare(), scale: Double
    private var wasOn = false
    private var drawn: (low: Double, high: Double, isOld: Bool)?

    init(scale: Double) {
        self.scale = scale
        layer.addSublayer(body)
    }

    /// Half as thick as the line is `x` beside the middle: one soft bell on the line, without a place where it begins.
    static func half(_ x: Double, _ b: (rise: Double, wide: Double, reach: Double), _ thick: Double = Design.Lines.thick) -> Double { thick / 2 + b.rise * exp(-(x / b.wide) * (x / b.wide) / 2) }
    /// A landing, `t` seconds after it: the line swells and settles like a material that was pressed.
    static func spring(_ t: Double) -> Double { t <= 0 ? 0 : 1 - exp(-5.4 * t) * (cos(7.2 * t) + 0.75 * sin(7.2 * t)) }

    /// Called whenever the page is laid out. `isNew`: it was not there a moment ago; `isOn`: the pointer is on it, or the bar.
    func show(_ c: Picture.Result, isNew: Bool, isOn: Bool, isStill: Bool, _ now: Double, _ beat: Beat) {
        let k = Design.Result.self, b = c.isOld || c.isCommit ? k.small : k.bell, reach = k.bell.reach
        // Its green ends where its piece of the line does.
        let low = max(-reach, c.low - c.x), high = min(reach, c.high - c.x)
        if drawn.map({ abs($0.low - low) > 0.2 || abs($0.high - high) > 0.2 || $0.isOld != c.isOld }) ?? true {
            drawn = (low, high, c.isOld)
            let thick = c.isOld ? Design.Lines.pause.thick : Design.Lines.thick
            body.contents = image(b, low, high, thick, k.color)
            for l in [layer, body] { l.bounds = CGRect(x: 0, y: 0, width: 2 * reach, height: 8) }
            body.position = CGPoint(x: reach, y: 4)
        }
        if isOn != wasOn {
            wasOn = isOn
            let to = isOn ? CATransform3DMakeScale(k.longer, k.higher, 1) : CATransform3DIdentity, from = layer.presentation()?.transform ?? layer.transform
            layer.transform = to
            if !isStill {
                let a = CABasicAnimation(keyPath: "transform")
                (a.fromValue, a.toValue, a.duration, a.timingFunction) = (NSValue(caTransform3D: from), NSValue(caTransform3D: to), k.swells, CAMediaTimingFunction(name: .easeOut))
                layer.add(a, forKey: "swell")
            }
        }
        guard isNew, !isStill else { return }
        let times = (0 ... 30).map { k.landing * Double($0) / 30 }, line = Design.Lines.thick / 2
        body.glide("transform.scale.y", times.map { $0 == k.landing ? 1 : (line + b.rise * Self.spring($0)) / (line + b.rise) }, times.map { now + $0 }, beat, isSame: false, rate: .default)
        // At first it is wider, and gathers.
        body.glide("transform.scale.x", times.map { $0 == k.landing ? 1 : 1 + 0.6 * exp(-5 * $0) }, times.map { now + $0 }, beat, isSame: false, rate: .default)
        layer.appear(0.25, at: beat.media(now), to: 1)
    }

    private func image(_ b: (rise: Double, wide: Double, reach: Double), _ low: Double, _ high: Double, _ line: Double, _ color: Design.RGB) -> CGImage {
        let k = 2 * scale, reach = Design.Result.bell.reach, w = Int(2 * reach * k), h = Int(8 * k), thick = line / 2
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        for i in 0 ..< w {
            let x = (Double(i) + 0.5) / k - reach
            guard x > low, x < high, abs(x) < b.reach else { continue }
            // The green is full only in the crest, and round where its piece of the line is.
            let end = min(x - low, high - x), g = cos(.pi / 2 * x / b.reach), tall = end < thick ? (thick * thick - (thick - end) * (thick - end)).squareRoot() : Self.half(x, b, line)
            for j in 0 ..< h {
                let y = Double(j) / k - 4, part = max(0, min(y + 1 / k, tall) - max(y, -tall)) * k * g * g
                guard part > 0 else { continue }
                for (n, c) in [color.red, color.green, color.blue].enumerated() { bytes[(j * w + i) * 4 + n] = UInt8((c * part).rounded()) }
                bytes[(j * w + i) * 4 + 3] = UInt8((255 * part).rounded())
            }
        }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }
}
