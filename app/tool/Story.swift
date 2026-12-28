import AppKit
import HubCore

/// `--story PAGES.json OUT.mp4 [--scale 1.25] [--backdrop PNG] [--sight deep|middle|clear] [--still MS OUT.png] [--hold PRESS[-RELEASE],...]`: one film of the whole screen with everything the
/// app does by itself and by hand: the strip, the edge that answers the pointer, the page, a finished chat, its whole reply, a question. All of it runs in the
/// app's own model and layers; only the pointer, the page's list of pictures (as for `--page`) and the chats are invented.
@MainActor enum Story {
    /// Second, place on the screen. The pointer rests where two places are equal.
    static let path: [(Double, Double, Double)] = [
        (0, 1010, 420), (1.6, 1010, 420), (2.6, 884, 52), (3.1, 884, 52), (3.8, 800, 20), (6.6, 800, 20), (7.6, 739, 79), (10, 739, 79), (10.8, 560, 306), (12.4, 560, 306), (13.8, 1180, 560),
        (17.6, 1180, 560), (18.7, 860, 47), (21.6, 860, 47), (24.4, 860, 47), (25.6, 1240, 640), (60, 1240, 640)]

    /// The app's model with the invented chats and with everything that happens to it: the second one takes it to a moment.
    /// `holds`: Return goes down and is let go at these seconds besides, on whatever stands there then: the main page from 4 to 12.9, the line from 15,
    /// its reply from 19, the question from 28.
    static func play(_ pages: [PageInput], on screen: ScreenFacts, holds: [(press: Double, release: Double?)] = []) -> (Model, (Double) -> Void) {
        var t = 0.0, needs = false
        let first = pages[0].now, base = Scenes.clock.now
        let m = Model(place: Place(screen), material: .blend, clock: { Clock(now: base + t, zone: Scenes.clock.zone) })

        // The chats behind strip and sheets have the names that the page shows.
        let work = [Scenes.chat("setup", "Claude setup", .working, 14, step: "Building three looks for the notch", agents: 3), Scenes.chat("site", "Research site", .working, 38, step: "Ranks this week's papers", agents: 13),
                    Scenes.chat("scout", "Tool scout", .working, 20, step: "Tries three new tools", agents: 1)]
        let garden = Scenes.chat("beds", "Garden plan", .working, 40, step: "Measures the path to the gate")
        m.state = Scenes.state(chats: [garden] + work)
        m.feed = { s, acts, clock, gone, isNew in
            var f = Feed(s, acts, clock, gone: gone, isNew: isNew)
            let now = first + t
            guard var p = pages.last(where: { $0.now <= now }) else { return f }
            p.now = now
            if !needs, let i = p.chats.firstIndex(where: \.waits) { (p.chats[i].waits, p.chats[i].wants, p.chats[i].step) = (false, nil, .init(words: "Measures the path to the gate", since: nil)) }
            // What the sheets need to know stays from the state; what the page draws comes from its pictures.
            f.input = p
            for r in p.chats.flatMap(\.results) { if let key = r.key { f.stops[key] = Stop(key: key, item: key, says: "", act: .open("claude://")) } }
            return f
        }
        m.canShow = true
        m.send(.time, at: 0)

        // What happens, each at its second. A single picture has no pointer in it.
        let finished = Scenes.chat("frost", "Frost watch", .done, 0, last: Scenes.story, took: 420)
        let asks = Scenes.chat(Scenes.chat("beds", "Garden plan", .needsYou, 0), asks: Scenes.askFour)
        var plan: [(Double, () -> Void)] = [
            (3.75, { m.send(.enter, at: t) }), (7.5, { m.send(.move("r0.0"), at: t) }), (10.1, { m.send(.move(nil), at: t) }), (12.9, { m.send(.leave, at: t) }),
            (15, { m.state = Scenes.state(chats: [garden, finished] + work); m.refresh(at: t); m.send(.time, at: t) }),
            (18.6, { m.send(.enterSheet, at: t); m.send(.move(m.machine.stack.first.map { $0 + ":t" }), at: t) }),
            (22.4, { m.send(.keys, at: t) }), (22.6, { m.send(.key(.press), at: t) }), (23.4, { m.send(.release, at: t) }), (24.9, { m.send(.leave, at: t) }),
            (28, { needs = true; m.state = Scenes.seen(Scenes.state(chats: [asks] + work)); m.asks = [Scenes.askFour]; m.refresh(at: t); m.send(.time, at: t) }),
            (30.2, { m.send(.keys, at: t) }), (31, { m.send(.key(.down), at: t) }), (31.8, { m.send(.key(.down), at: t) }), (32.8, { m.send(.key(.up), at: t) }),
            (34, { m.send(.key(.press), at: t) }), (34.8, { m.send(.release, at: t) }),
            (34.85, { needs = false; m.asks = []; m.state = Scenes.seen(Scenes.state(chats: [garden] + work)); m.refresh(at: t) }),
        ]

        plan = (plan + Render.keys(m, holds)).sorted { $0.0 < $1.0 }

        return (m, { now in
            t = now
            while let next = plan.first, next.0 <= t { plan.removeFirst(); next.1() }
            // The strip counts the agents that the page shows.
            if let p = pages.last(where: { $0.now <= first + t }), let s = m.state {
                let its = s.chats.map { c in var c = c; if let k = p.chats.first(where: { $0.name == c.name }) { c.agentsAtWork = Lines.agents(k) }; return c }
                if its != s.chats { m.state?.chats = its; m.refresh(at: t) }
            }
            m.run(to: t)
        })
    }

    static func main(_ a: [String]) throws {
        func option(_ n: String) -> String? { a.firstIndex(of: n).flatMap { $0 + 1 < a.count ? a[$0 + 1] : nil } }
        let pages = try JSONDecoder().decode([PageInput].self, from: Data(contentsOf: URL(fileURLWithPath: a[0])))
        let scale = option("--scale").flatMap(Double.init) ?? 1.25
        var screen = Render.macBook
        screen.scale = scale
        let (m, run) = play(pages, on: screen, holds: Render.holds(option("--hold")))

        let ground = option("--backdrop").flatMap { NSImage(contentsOfFile: $0)?.cgImage(forProposedRect: nil, context: nil, hints: nil) }
        guard let camera = Camera(size: screen.frame.size, scale: scale, backdrop: ground) else { exit(2) }
        let swell = SwellStage(scale: scale)
        camera.look(at: swell)
        camera.look(at: m.stage)
        camera.glass(of: m.stage, GlassPane(option("--sight").flatMap(Sight.init) ?? .start, isOpaque: false))

        let end = option("--seconds").flatMap(Double.init) ?? 38, still = option("--still").flatMap(Double.init).map { $0 / 1000 }
        let size = CGSize(width: (screen.frame.width * scale / 2).rounded(.down) * 2, height: (screen.frame.height * scale / 2).rounded(.down) * 2)
        let film = Process(), pipe = Pipe()
        if still == nil {
            film.executableURL = URL(fileURLWithPath: option("--ffmpeg") ?? "/opt/homebrew/bin/ffmpeg")
            film.arguments = ["-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "bgra", "-s", "\(Int(size.width))x\(Int(size.height))", "-r", "60", "-i", "-", "-c:v", "libx264", "-pix_fmt", "yuv420p",
                              "-crf", "16", "-preset", "medium", "-movflags", "+faststart", a[1]]
            film.standardInput = pipe
            try film.run()
        }
        let arrow = NSCursor.arrow, picture = arrow.image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        let canvas = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: Int(size.width) * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        for f in 0 ..< Int(end * 60) {
            let t = Double(f) / 60
            run(t)
            let at = Near.at(t, path)
            swell.tick(1 / 60, m.stage.black, pointer: m.stage.hasSheet ? nil : at, opens: m.stage.hasSheet)
            if let still, t + 1 / 120 < still { continue }
            guard let image = camera.shoot(at: t) else { continue }
            canvas.draw(image, in: CGRect(origin: .zero, size: CGSize(width: image.width, height: image.height)))
            if still == nil, let picture {
                let w = arrow.image.size.width * scale, h = arrow.image.size.height * scale
                canvas.draw(picture, in: CGRect(x: (at.x - arrow.hotSpot.x) * scale, y: size.height - (at.y - arrow.hotSpot.y) * scale - h, width: w, height: h))
            }
            if still != nil { try Camera.save(canvas.makeImage(), a[1]); return }
            pipe.fileHandleForWriting.write(Data(bytes: canvas.data!, count: canvas.bytesPerRow * canvas.height))
        }
        try pipe.fileHandleForWriting.close()
        film.waitUntilExit()
    }
}
