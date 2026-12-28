import AppKit

/// What the edge costs while a made-up pointer is near it all the time, on the path of the drawing's film: counting, drawing and handing the
/// picture to the system, driven by the screen's own clock. The window is never shown, so what its server spends is not in here.
@MainActor func measureSwell(_ seconds: Double) {
    HubPanel.staysHidden = true
    NSApplication.shared.setActivationPolicy(.prohibited)
    @MainActor final class Clock: NSObject {
        var pictures = 0, longest = 0.0, turn: (Double) -> Void = { _ in }
        @objc func tick(_ l: CADisplayLink) { let t = CACurrentMediaTime(); turn(l.targetTimestamp); pictures += 1; longest = max(longest, CACurrentMediaTime() - t) }
        @objc func timer(_ t: Timer) { let t = CACurrentMediaTime(); turn(t); pictures += 1; longest = max(longest, CACurrentMediaTime() - t) }
    }
    func cpu() -> Double {
        var u = rusage()
        getrusage(RUSAGE_SELF, &u)
        return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
    }
    let strip = Swell.Body(left: 580, right: 1004, bottom: 33, corner: 10, ear: 6), screen = Render.macBook
    for (name, body) in [("the same clock with nothing to do", nil), ("strip, \(Int(screen.scale))x", strip), ("a monitor's edge", Swell.Body(left: 663.5, right: 848.5, bottom: 0, corner: 0))] as [(String, Swell.Body?)] {
        let clock = Clock(), start = CACurrentMediaTime()
        // From one end of what answers to the other and back, now nearer, now further.
        let panels = SwellPanels { _ in (body ?? strip, true) }
        panels.pointer = { let t = CACurrentMediaTime() - start; return CGPoint(x: 792 + 330 * sin(t * 1.1), y: 982 - 24 - 20 * sin(t * 2.3)) }
        panels.show(on: body == nil ? [] : [screen], isStill: false)
        clock.turn = { t in panels.all.first?.tick(t) }
        var link = NSScreen.main?.displayLink(target: clock, selector: #selector(Clock.tick)), timer: Timer?
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link?.add(to: .main, forMode: .common)
        RunLoop.main.run(until: Date() + 1)
        if clock.pictures < 10 {
            // The screen sleeps, and its clock with it.
            link?.invalidate(); link = nil
            timer = Timer.scheduledTimer(timeInterval: 1 / 60, target: clock, selector: #selector(Clock.timer), userInfo: nil, repeats: true)
        }
        (clock.pictures, clock.longest) = (0, 0)
        let c = cpu(), t = CACurrentMediaTime()
        RunLoop.main.run(until: Date() + seconds)
        let time = CACurrentMediaTime() - t
        print(name.padding(toLength: 36, withPad: " ", startingAt: 0) + String(format: "%6.2f %% of one core, %.0f pictures a second (%@), the longest %.2f ms", (cpu() - c) / time * 100, Double(clock.pictures) / time, timer == nil ? "screen" : "timer", clock.longest * 1000))
        link?.invalidate(); timer?.invalidate()
        panels.show(on: [], isStill: false)
    }
    /// The parts of one picture, one after the other without a pause.
    func each(_ what: String, _ n: Int, _ f: (Int) -> Void) { let t = CACurrentMediaTime(); for i in 0 ..< n { f(i) }; print(what.padding(toLength: 36, withPad: " ", startingAt: 0) + String(format: "%6.1f us", (CACurrentMediaTime() - t) / Double(n) * 1e6)) }
    var s = Swell(strip)
    let canvas = SwellCanvas(s, scale: 2), page = UnsafeMutablePointer<UInt32>.allocate(capacity: canvas.width * canvas.height), stage = SwellStage(scale: 2)
    defer { page.deallocate() }
    func at(_ i: Int) -> CGPoint { CGPoint(x: 792 + 300 * sin(Double(i) / 50), y: 30) }
    each("a table for a new strip", 20) { _ in _ = SwellCanvas(s, scale: 2) }
    each("counting", 2000) { s.tick(1 / 60, to: at($0)) }
    each("drawing", 2000) { _ in if let p = canvas.active(s) { canvas.draw(s, p, into: page) } }
    each("counting, drawing, handing over", 2000) { stage.tick(1 / 60, strip, pointer: at($0)); CATransaction.flush() }
}

/// What the whole app costs, with its windows made but kept off the screen, watching the user's own state (it only reads).
/// What the system's window server spends on showing it is not in here.
@MainActor func measure(_ seconds: Double) {
    func cpu() -> Double {
        var u = rusage()
        getrusage(RUSAGE_SELF, &u)
        return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
    }
    func memory() -> Double {
        var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &i) { p in p.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(task_self_trap(), task_flavor_t(TASK_VM_INFO), $0, &n) } }
        return Double(i.phys_footprint) / 1_048_576
    }
    func say(_ s: String, _ x: Double, _ unit: String) { print(s.padding(toLength: 44, withPad: " ", startingAt: 0) + String(format: "%8.2f ", x) + unit) }

    HubPanel.staysHidden = true
    NSApplication.shared.setActivationPolicy(.prohibited)
    let start = CACurrentMediaTime(), folder = "/tmp/nh-measure-\(getpid())"
    defer { try? FileManager.default.removeItem(atPath: folder) }
    let app = App(home: NSHomeDirectory(), socket: folder + "/ask.sock", isReal: false)
    app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
    turn(20) { app.model != nil }
    guard let m = app.model, let root = Optional(m.stage.root) else { print("no state or no screen"); return }
    say("from start to the strip", (CACurrentMediaTime() - start) * 1000, "ms")
    /// Lets the app live without waking it up for nothing.
    func wait(_ s: Double) { RunLoop.main.run(until: Date() + s) }
    wait(5)
    say("memory, closed", memory(), "MB")
    var c = cpu(), t = CACurrentMediaTime()
    wait(seconds)
    say("CPU while closed, state watched, \(Int(seconds)) s", (cpu() - c) / (CACurrentMediaTime() - t) * 100, "% of one core")

    var opens: [Double] = [], ticks: [Double] = []
    for _ in 0 ..< 10 {
        t = CACurrentMediaTime()
        HotKeys.send(.shortcut, isDown: true)
        for l in root.all { l.displayIfNeeded() }
        CATransaction.flush()
        opens.append((CACurrentMediaTime() - t) * 1000)
        HotKeys.send(.shortcut, isDown: false)
        var at = CACurrentMediaTime()
        for _ in 0 ..< 120 { at += 1 / 120; t = CACurrentMediaTime(); m.stage.tick(at); CATransaction.flush(); ticks.append((CACurrentMediaTime() - t) * 1000) }
        turn(0.1)
        HotKeys.send(.shortcut, isDown: true); HotKeys.send(.shortcut, isDown: false)
        for _ in 0 ..< 120 { at += 1 / 120; m.stage.tick(at) }
        turn(0.1)
    }
    say("from the shortcut to the first picture, first", opens[0], "ms")
    say("  the slowest of nine more", opens.dropFirst().max()!, "ms")
    say("one picture while it moves, middle", ticks.sorted()[ticks.count / 2], "ms (8.33 at 120 a second)")
    say("  the slowest", ticks.max()!, "ms")
    HotKeys.send(.shortcut, isDown: true); HotKeys.send(.shortcut, isDown: false)
    wait(2)
    (c, t) = (cpu(), CACurrentMediaTime())
    wait(min(seconds, 20))
    say("CPU while open and at rest", (cpu() - c) / (CACurrentMediaTime() - t) * 100, "% of one core")
    say("memory, open", memory(), "MB")
    withExtendedLifetime(app) {}
}
