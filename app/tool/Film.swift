import AppKit

/// `--page INPUT.json OUT.png|OUT.mp4 [--scale 1|2] [--backdrop PNG] [--material glass|blur|solid] [--sight deep|middle|clear] [--bar KEY] [--pick CHAT] [--then "CHAT,SECONDS ..."] [--joins] [--seconds N] [--opens] [--ffmpeg PATH] [--still]
/// [--zoom X,Y,W,H] [--words JSON] [--bare]`: the main page from plain values, opened and at rest, its window the system's real glass over the backdrop. `--cost SECONDS` instead says what it costs. For a film INPUT.json is a list of pages, each shown at its own `now`.
@MainActor enum Film {
    static func main(_ a: [String]) throws {
        func option(_ n: String) -> String? { a.firstIndex(of: n).flatMap { $0 + 1 < a.count ? a[$0 + 1] : nil } }
        let data = try Data(contentsOf: URL(fileURLWithPath: a[0])), pages = try (try? JSONDecoder().decode([PageInput].self, from: data)) ?? [JSONDecoder().decode(PageInput.self, from: data)]
        let scale = option("--scale").flatMap(Double.init) ?? 2
        var facts = Render.macBook
        facts.scale = scale
        let place = Place(facts), stage = Stage(place: place, material: .blend)
        stage.reducedMotion = a.contains("--still")
        let ground = option("--backdrop").flatMap { NSImage(contentsOfFile: $0)?.cgImage(forProposedRect: nil, context: nil, hints: nil) }
        guard let camera = Camera(size: facts.frame.size, scale: scale, backdrop: ground) else { throw CocoaError(.fileReadUnknown) }
        camera.look(at: stage)
        // The window: the system's glass as the app has it, its blur, or dark by itself.
        let sight = option("--sight").flatMap(Sight.init) ?? .start, material = option("--material") ?? "glass"
        camera.glass(of: stage, GlassPane(sight, type: material == "glass" ? GlassPane.system : nil, isOpaque: material == "solid"))
        // Everything is drawn a second after the page was opened, so that no movement of the opening is in it.
        let start = option("--cost") == nil ? 1.0 : CACurrentMediaTime()
        var rows = Rows(), swarm = Swarm(), clicks = option("--then").map { $0.split(separator: " ").map { $0.split(separator: ",").map(String.init) } } ?? []
        rows.joins = !a.contains("--apart")
        if let p = option("--pick") { swarm.take(p) }
        func show(_ p: PageInput, at t: Double) {
            // A click after so many seconds.
            while let c = clicks.first, t >= start + (Double(c[1]) ?? 0) { swarm.take(c[0]); clicks.removeFirst() }
            let p = swarm.look(p, mayMove: false)
            rows.look(p, spreads: true, picks: swarm.picked) { Lines.said($0, p, isWide: p.isWide) }
            stage.show(Scene(strip: Lines.strip(p), sheet: Layout(p, rows: rows, [:], bar: option("--bar"), at: place), bar: nil), at: t, jump: t < 1.01)
        }
        let first = pages[0].now
        show(pages[0], at: start)
        if let seconds = option("--cost").flatMap(Double.init) { cost(seconds, stage, camera) { t in
            // What the list of pages holds happens, step after step.
            let now = first + t - start
            var p = pages.last { $0.now <= now } ?? pages[0]
            p.now = now
            show(p, at: t)
        }; return }
        let crop = option("--zoom")?.split(separator: ",").compactMap { Double($0) }
        let part = crop.map { CGRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) } ?? CGRect(x: 270, y: 0, width: 972, height: 364)
        // Every word with its box and its ink, in points of the picture, and the ground alone: for measuring one against the other.
        if let path = option("--words") {
            let x = place.origin + stage.panelAt - part.minX
            let all: [[String: Any]] = stage.panel.shown.map { w in
                ["text": w.text, "x": x + (w.isRight ? w.x - w.width : w.x), "y": w.y - part.minY, "width": w.width, "height": Design.type(w.face).line,
                 "ink": w.tone.isWhite ? [255, 255, 255] : [235, 235, 245], "strength": w.tone.strength * stage.panel.light(of: w)]
            }
            try JSONSerialization.data(withJSONObject: all).write(to: URL(fileURLWithPath: path))
        }
        stage.panel.hidesWords = a.contains("--bare")
        guard a[1].hasSuffix(".mp4") else { try Camera.save(camera.shoot(part, at: start), a[1]); return }

        // A film of the opening: shut for half a second, open, and shut again a good second before the end.
        let opens = a.contains("--opens")
        func shut(_ t: Double) { stage.show(Scene(strip: Lines.strip(pages.last { $0.now <= first + t - start } ?? pages[0]), sheet: nil, bar: nil), at: t, jump: t <= start) }
        if opens { shut(start) }
        let seconds = option("--seconds").flatMap(Double.init) ?? 10, size = part.size.applying(CGAffineTransform(scaleX: scale, y: scale)), film = Process(), pipe = Pipe()
        film.executableURL = URL(fileURLWithPath: option("--ffmpeg") ?? "/opt/homebrew/bin/ffmpeg")
        film.arguments = ["-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "bgra", "-s", "\(Int(size.width))x\(Int(size.height))", "-r", "60", "-i", "-", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "15", "-preset", "slow", "-movflags", "+faststart", a[1]]
        film.standardInput = pipe
        let canvas = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: Int(size.width) * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        try film.run()
        var next = 1, isOpen = !opens
        for f in 0 ..< Int(seconds * 60) {
            let t = start + Double(f) / 60
            if opens, isOpen != (t >= start + 0.5 && t < start + seconds - 1.4) {
                isOpen.toggle()
                if isOpen { var p = pages[next - 1]; p.now = first + t - start; show(p, at: t) } else { shut(t) }
            }
            while isOpen, next < pages.count, start + pages[next].now - first <= t { show(pages[next], at: t); next += 1 }
            if isOpen, let again = stage.panel.next, again <= t { var p = pages[next - 1]; p.now = first + t - start; show(p, at: t) }
            stage.tick(t)
            guard let image = camera.shoot(part, at: t) else { continue }
            canvas.draw(image, in: CGRect(origin: .zero, size: size))
            pipe.fileHandleForWriting.write(Data(bytes: canvas.data!, count: canvas.bytesPerRow * canvas.height))
        }
        try pipe.fileHandleForWriting.close()
        film.waitUntilExit()
    }

    /// What the open page costs in this process, as it lives in the app, and then shut; and what each picture costs whoever draws it. In the app that is the
    /// system's window server; here it is the same drawing code in this process, so its share is only near to the real one.
    private static func cost(_ seconds: Double, _ stage: Stage, _ camera: Camera, _ again: (Double) -> Void) {
        func cpu() -> Double {
            var u = rusage()
            getrusage(RUSAGE_SELF, &u)
            return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
        }
        func live(_ s: Double, _ picture: Bool) -> (share: Double, times: Int) {
            let c = cpu(), t = CACurrentMediaTime()
            var n = 0, drawn = 0
            defer { if picture { print("\(drawn) pictures in \(Int(s)) s") } }
            while CACurrentMediaTime() < t + s {
                let now = CACurrentMediaTime()
                if let next = stage.panel.next, next <= now { again(now); for l in stage.root.all { l.displayIfNeeded() }; CATransaction.flush(); n += 1 }
                if picture { camera.draw(at: now); drawn += 1 }
                Thread.sleep(forTimeInterval: picture ? max(0.001, now + 1.0 / 30 - CACurrentMediaTime()) : max(0.005, min(1, (stage.panel.next ?? now + 1) - CACurrentMediaTime())))
            }
            return ((cpu() - c) / (CACurrentMediaTime() - t) * 100, n)
        }
        let open = live(seconds, false), drawn = live(min(10, seconds), true), layers = stage.root.all.count, moving = stage.panel.moving
        stage.show(Scene(strip: StripWords(words: ""), sheet: nil, bar: nil), at: CACurrentMediaTime(), jump: true)
        for i in 0 ..< 240 { stage.tick(CACurrentMediaTime() + Double(i) / 120) }
        let shut = live(seconds, false)
        print(String(format: "open: %.2f%% of one core, laid out %d times in %.0f s, %d layers, %d move by themselves", open.share, open.times, seconds, layers, moving))
        print(String(format: "open and drawn 30 times a second in here: %.2f%%", drawn.share))
        print(String(format: "shut: %.3f%%, laid out %d times, %d move", shut.share, shut.times, stage.panel.moving))
    }
}
