import AppKit

/// `--near FORM GROUND X,Y,W,H SCALE MS[,MS] FOLDER [--still] [--rest MS]`: the edge that answers the pointer, over a picture or a plain colour (RRGGBB), at
/// moments of the same path of the pointer as in the film of the drawing, so that both can be laid on each other.
/// FORM: notch or monitor, as in the drawing, or a closed scene of hub-lab: the strip with its words, in the app's own layers. X,Y,W,H: which part of the
/// screen a picture shows. --still: reduced motion. --rest: from then on the pointer rests on the strip, so that it opens (only a scene).
@MainActor enum Near {
    /// Second, place on the screen.
    static let notch: [(Double, Double, Double)] = [(0, 814, 102), (0.25, 814, 102), (1.5, 779, 35.5), (1.9, 779, 35.5), (3, 694, 36), (3.15, 694, 36), (3.75, 655, 13), (3.9, 655, 13), (4.9, 560, 6),
                                                    (5.05, 560, 6), (5.5, 538, 62), (5.9, 538, 62), (6.2, 872, 48), (6.6, 884, 104), (8, 884, 104)]
    static let monitor: [(Double, Double, Double)] = [(0, 1326, 70), (0.3, 1326, 70), (1.5, 1304, 4.5), (1.9, 1304, 4.5), (3, 1219, 5), (3.15, 1219, 5), (4.6, 1122, 6), (4.75, 1122, 6), (5.2, 1118, 62),
                                                      (5.9, 1118, 62), (6.2, 1452, 22), (6.45, 1452, 60), (8, 1452, 60)]

    static func at(_ t: Double, _ path: [(Double, Double, Double)]) -> CGPoint {
        guard let i = path.firstIndex(where: { t <= $0.0 }) else { return CGPoint(x: path.last!.1, y: path.last!.2) }
        guard i > 0 else { return CGPoint(x: path[0].1, y: path[0].2) }
        let a = path[i - 1], b = path[i], u = (t - a.0) / (b.0 - a.0), e = u * u * u * (u * (6 * u - 15) + 10)
        return CGPoint(x: a.1 + (b.1 - a.1) * e, y: a.2 + (b.2 - a.2) * e)
    }

    static func main(_ a: [String]) throws {
        guard a.count >= 6, let scale = Double(a[3]) else { print("--near FORM GROUND X,Y,W,H SCALE MS[,MS] FOLDER [--still] [--rest MS]"); exit(2) }
        let isMonitor = a[0] == "monitor", path = isMonitor ? monitor : notch, part = a[2].split(separator: ",").compactMap { Double($0) }
        var body = isMonitor ? Swell.Body(left: 1187.5, right: 1372.5, bottom: 0, corner: 0) : Swell.Body(left: 663, right: 848, bottom: 32, corner: 10)
        let ground = NSImage(contentsOfFile: a[1])?.cgImage(forProposedRect: nil, context: nil, hints: nil), color = Int(a[1], radix: 16), stage = SwellStage(scale: scale)
        var picture: () -> CGImage? = { nil }, t = 0.0
        let model = Render.model(a[0], material: .blend), opens = a.firstIndex(of: "--rest").flatMap { $0 + 1 < a.count ? Double(a[$0 + 1]) : nil }.map { $0 / 1000 }
        if let model {
            // The app's own layers, with the words of the strip.
            model.run(to: 3)
            body = model.stage.black
            let high = 120.0, wide = 1512.0
            guard let camera = Camera(size: CGSize(width: wide, height: high), scale: scale, backdrop: back(ground, color, part, CGRect(x: 0, y: 0, width: wide, height: high), scale)) else { exit(2) }
            camera.look(at: stage)
            camera.look(at: model.stage)
            picture = { camera.shoot(CGRect(x: body.left - 160, y: 0, width: body.right - body.left + 320, height: 76)) }
        } else {
            let view = CGRect(x: isMonitor ? 1100 : 520, y: 0, width: 360, height: 76)
            picture = {
                guard let i = back(ground, color, part, view, scale), let c = CGContext(data: nil, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: 0, space: i.colorSpace!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
                c.scaleBy(x: scale, y: scale)
                c.interpolationQuality = .none
                c.draw(i, in: CGRect(origin: .zero, size: view.size))
                if let p = stage.picture, let f = stage.canvas?.frame { c.draw(p, in: CGRect(x: f.minX - view.minX, y: view.height - f.height, width: f.width, height: f.height)) }
                if !body.isFlat {
                    c.setFillColor(.black)
                    c.addPath(CGPath(roundedRect: CGRect(x: body.left - view.minX, y: view.height - body.bottom, width: body.right - body.left, height: body.bottom + 60), cornerWidth: body.corner, cornerHeight: body.corner, transform: nil))
                    c.fillPath()
                }
                return c.makeImage()
            }
        }
        for ms in a[4].split(separator: ",").compactMap({ Double($0) }) {
            while t + 1 / 60 <= ms / 1000 + 1e-9 {
                // On the strip, until it opens.
                if let model, let opens, t >= opens {
                    if t - 1 / 60 < opens { model.send(.enter, at: 3 + t) }
                    model.run(to: 3 + t)
                    stage.tick(1 / 60, model.stage.black, pointer: model.stage.hasSheet ? nil : CGPoint(x: 779, y: 28), opens: model.stage.hasSheet)
                } else { stage.tick(1 / 60, body, pointer: at(t, path), isStill: a.contains("--still")) }
                t += 1 / 60
            }
            try Camera.save(picture(), a[5] + "/\(Int(ms)).png")
        }
        print(String(format: "%.3f high at the end", stage.swell?.height.max() ?? 0))
    }

    /// This part of the screen without anything of the app.
    private static func back(_ ground: CGImage?, _ color: Int?, _ part: [Double], _ view: CGRect, _ scale: Double) -> CGImage? {
        guard let c = CGContext(data: nil, width: Int(view.width * scale), height: Int(view.height * scale), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.interpolationQuality = .high
        c.scaleBy(x: scale, y: scale)
        if let ground { c.draw(ground, in: CGRect(x: part[0] - view.minX, y: view.height + view.minY - part[1] - part[3], width: part[2], height: part[3])) } else {
            c.setFillColor(CGColor(srgbRed: Double((color ?? 0) >> 16 & 255) / 255, green: Double((color ?? 0) >> 8 & 255) / 255, blue: Double((color ?? 0) & 255) / 255, alpha: 1))
            c.fill(CGRect(origin: .zero, size: view.size))
        }
        return c.makeImage()
    }
}
