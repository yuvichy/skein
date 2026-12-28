import AppKit
import HubCore

/// The app without its windows, driven by commands on the standard input. Whenever something else is to be seen, one line of JSON
/// says what.
///   --live SOCKET FOLDER   for app/live.py: listens to real hooks and reads the real state, but knows only the chats in FOLDER
///                          and changes nothing.
///   --play HOME [--autopilot PROGRAM] [--claude PROGRAM]
///                          a whole app on an invented home folder, which it also writes to. Never the user's own. The programs
///                          are those of app/tests/stand-in; the real ones would start the user's own.
/// Commands: `shortcut`, `key down`, `type WORDS`, `enter`, `leave`, `at ROW`, `click ROW`, `carry ROW X,Y`, `drop`, `outside`,
/// `shot OUT.png [X,Y,W,H]`. A row is named by its label. What would be opened or copied is only told.
@MainActor enum Live {
    /// What changes on the way. It belongs to the main thread; Swift 6.2 refuses a plain variable here.
    @MainActor private final class Course { var isNew = true, last = "" }

    static func main(_ a: [String]) -> Never {
        guard a.count == 2 else { print("hub-lab --live SOCKET FOLDER"); exit(2) }
        run(home: NSHomeDirectory(), socket: a[0], folder: a[1])
    }

    static func play(_ a: [String]) -> Never {
        func option(_ n: String) -> String? { a.firstIndex(of: n).flatMap { $0 + 1 < a.count ? a[$0 + 1] : nil } }
        let home = a.first.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path } ?? ""
        guard !home.isEmpty, FileManager.default.fileExists(atPath: home), home != URL(fileURLWithPath: NSHomeDirectory()).resolvingSymlinksInPath().path else { print("hub-lab --play HOME: an invented home folder, not your own"); exit(2) }
        let programs = ["--autopilot", "--claude"].map { option($0).map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path } }
        guard programs.allSatisfy({ $0?.contains("/stand-in/") ?? true }) else { print("only the stand-ins in app/tests/stand-in"); exit(2) }
        run(home: home, socket: nil, folder: nil, autopilot: programs[0], cleaner: programs[1].map { .standIn($0) } ?? .nobody)
    }

    private static func run(home: String, socket: String?, folder: String?, autopilot: String? = nil, cleaner: Watch.Helper = .nobody) -> Never {
        let began = CACurrentMediaTime(), screen = Render.macBook
        let now: @MainActor @Sendable () -> Double = { CACurrentMediaTime() - began }
        let m = Model(place: Place(screen), material: Settings(home: home).material, clock: { Clock(now: Date()) })
        let camera = Camera(size: screen.frame.size, scale: 2, backdrop: nil)
        camera?.look(at: m.stage)
        m.home = home
        let course = Course()
        let watch = Watch(home: home, socket: socket, writes: folder == nil, autopilot: autopilot, cleaner: cleaner) { e in
            DispatchQueue.main.async {
                switch e {
                case var .news(n):
                    if let folder { n.state.chats.removeAll { !($0.folder ?? "").hasPrefix(folder) } }
                    m.take(n)
                    if course.isNew { m.startsFresh(); course.isNew = false }
                    m.refresh(at: now())
                case let .notice(n): m.add(n, at: now())
                case let .tooLate(id): m.drop(id, at: now())
                case .ping: break
                }
            }
        }
        watch.serve(m, now: now)
        func tell(_ what: [String: Any]) { print(String(decoding: try! JSONSerialization.data(withJSONObject: what, options: .sortedKeys), as: UTF8.self)); fflush(stdout) }
        if folder == nil {
            m.go = { address in tell(["opens": address]); DispatchQueue.main.async { m.send(.went(true), at: now()) } }
            m.copy = { tell(["copies": $0]) }
        }
        guard watch.listen() else { print("somebody else listens there"); exit(1) }
        watch.start()

        /// The row with these words, or with this key.
        let row: @MainActor @Sendable (String) -> Spot? = { name in
            let named = m.words.map { p in Dictionary(labels(p.page).map { ($0.1, $0.0) }, uniquingKeysWith: { a, _ in a }) } ?? [:]
            return m.words?.layout.spot(named[name] ?? name)
        }
        @Sendable func point(_ s: String) -> CGPoint? { let n = s.split(separator: ",").compactMap { Double($0) }; return n.count == 2 ? CGPoint(x: n[0], y: n[1]) : nil }
        let keys = ["up": Key.up, "down": .down, "left": .left, "right": .right, "press": .press, "escape": .escape, "raise": .raise, "lower": .lower]
        FileHandle.standardInput.readabilityHandler = { h in
            let data = h.availableData
            DispatchQueue.main.async {
                if data.isEmpty { exit(0) }
                for l in String(decoding: data, as: UTF8.self).split(separator: "\n") {
                    let (what, rest) = (l.prefix { $0 != " " }, String(l.drop { $0 != " " }.dropFirst()))
                    switch what {
                    case "key":
                        guard let k = keys[rest] else { continue }
                        if m.machine.wantsKeys { m.send(.keys, at: now()) }
                        m.send(.key(k), at: now())
                        // Held as long as a sheet that came by itself wants it.
                        if k == .press { DispatchQueue.main.asyncAfter(deadline: .now() + (m.machine.asked == nil ? 0 : Design.Time.hold + 0.05)) { m.send(.release, at: now()) } }
                    case "type": m.send(.wrote(rest), at: now())
                    case "shortcut": m.send(.shortcut, at: now())
                    case "enter": m.send(.enter, at: now())
                    case "leave": m.send(.leave, at: now())
                    case "at", "click":
                        guard let r = row(rest) else { print("no such row: \(rest)"); continue }
                        m.send(.move(r.stop.key), at: now())
                        if what == "click" { m.send(.move(r.stop.key), at: now()); m.send(.press(r.stop.key), at: now()); m.send(.click(r.stop.key), at: now()) }
                    case "carry":
                        // From the middle of its line to there.
                        let parts = rest.split(separator: " "), name = parts.dropLast().joined(separator: " ")
                        guard let to = parts.last.flatMap({ point(String($0)) }) else { continue }
                        if m.machine.lifted == nil, let r = row(name), let sheet = m.scene?.sheet {
                            m.send(.lift(r.stop.key), at: now())
                            m.carry(to: CGPoint(x: sheet[r.side].x, y: r.bar.midY - m.stage.scrolled(r.side) + (m.stage.sheetFrame?.minY ?? 0) + Design.Sheet.top), at: now())
                        }
                        m.carry(to: to, at: now())
                    case "drop": m.send(.drop(isInside: true), at: now())
                    case "outside": m.send(.leave, at: now()); m.send(.drop(isInside: false), at: now())
                    case "shot":
                        let parts = rest.split(separator: " "), c = parts.count > 1 ? parts[1].split(separator: ",").compactMap { Double($0) } : [416, 0, 680, 420]
                        try? Camera.save(camera?.shoot(CGRect(x: c[0], y: c[1], width: c[2], height: c[3])), String(parts[0]))
                    default: print("unknown: \(l)")
                    }
                }
            }
        }
        Timer.scheduledTimer(withTimeInterval: 1 / 30, repeats: true) { _ in
            MainActor.assumeIsolated {
                m.run(to: now())
                let bar = m.words.flatMap { p in labels(p.page).first { $0.0 == m.machine.bar }?.1 }
                let sheet: [String: Any] = ["says": m.scene?.sheet == nil ? [] : Render.measures(m).map { $0["text"]! }, "bar": m.machine.showsBar ? bar ?? "" : "", "writes": m.machine.typing != nil,
                                            "strip": [m.scene?.strip.title ?? "", m.scene?.strip.words ?? ""], "figure": m.scene?.strip.figure ?? "", "asks": m.asks.count, "replies": m.replies.count]
                let line = String(decoding: try! JSONSerialization.data(withJSONObject: sheet, options: .sortedKeys), as: UTF8.self)
                guard line != course.last else { return }
                course.last = line
                print("{\"at\":\(Date().timeIntervalSince1970)," + line.dropFirst())
                fflush(stdout)
            }
        }
        RunLoop.main.run()
        exit(0)
    }

    /// The key of every row, and its words.
    private static func labels(_ p: Page) -> [(String, String)] {
        p.rows.map { ($0.stop.key, $0.label) } + (p.stack?.items.map { ($0.key + ":t", $0.name) } ?? []) + (p.left + p.right).flatMap(\.parts).compactMap { p in
            switch p { case let .name(t, _, _, _, _, s?): (s.key, t); case let .line(t, _, _, _, _, _, s?): (s.key, t); default: nil }
        }
    }
}
