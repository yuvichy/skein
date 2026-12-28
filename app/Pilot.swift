import Foundation
import HubCore

// What the app asks of autopilot's own program (`autopilot --help` explains it), and what became of that. The user asks with
// Return on a row that says so. Only `hold` and `go` come from the pointer, while a countdown runs. The app itself writes
// nothing of autopilot's, and what the sheet shows of it is always what autopilot's own state says.

enum Order: Equatable, Sendable {
    case on, off, pause, resume, stop, hold, go
    /// The item, letter by letter as the list has it.
    case run(String)

    /// For so many hours "Not now" and "Pause" hold.
    static let hours = 2
    /// As a list, never through a shell: the words of an item are only words.
    var arguments: [String] {
        switch self {
        case .on: ["on"]
        case .off: ["off"]
        case .pause: ["pause", "\(Self.hours)h"]
        case .resume: ["resume"]
        case .stop: ["stop"]
        case .hold: ["hold"]
        case .go: ["go"]
        case let .run(item): ["run", item]
        }
    }
}

/// nil: autopilot took it. Else its last line about why not.
typealias Refused = String?

/// Runs the program, one order after the other: `go` must not overtake its `hold`. It never ends one that takes long, because
/// it may be about to stop a session.
final class Runner: Sendable {
    let program: String?, home: String
    private let queue = DispatchQueue(label: "autopilot")

    /// `program`: nil if there is none, as in pictures and most tests.
    init(program: String?, home: String) { (self.program, self.home) = (program, home) }

    func run(_ o: Order, done: @escaping @Sendable (Refused) -> Void) { queue.async { [self] in done(ran(o)) } }

    private func ran(_ o: Order) -> Refused {
        guard let program, FileManager.default.isExecutableFile(atPath: program) else { return "autopilot is not installed here" }
        let p = Process(), out = Pipe()
        (p.executableURL, p.arguments) = (URL(fileURLWithPath: program), o.arguments)
        p.environment = ["HOME": home, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "en_US.UTF-8", "USER": NSUserName(), "TMPDIR": NSTemporaryDirectory()]
        (p.standardInput, p.standardOutput, p.standardError) = (FileHandle.nullDevice, out, out)
        do { try p.run() } catch { return "its program does not start" }
        p.waitUntilExit()
        if p.terminationReason == .exit, p.terminationStatus == 0 { return nil }
        // Only what is there: something that it started may still hold the other end.
        let file = out.fileHandleForReading.fileDescriptor
        _ = fcntl(file, F_SETFL, O_NONBLOCK)
        var bytes = [UInt8](repeating: 0, count: 64 << 10)
        let n = max(0, read(file, &bytes, bytes.count))
        return String(decoding: bytes[..<n], as: UTF8.self).split(whereSeparator: \.isNewline).last.map(String.init) ?? "it said nothing"
    }
}

/// What the user asked of autopilot, until its state shows what became of it.
struct Pilot {
    struct Asked: Equatable {
        var order: Order
        /// Of the app's clock, and of the Mac's.
        var at: Double, wall: Date
        /// The program has ended well. A start by hand happens only after that.
        var isTaken = false
    }
    /// By the line it was asked at: "auto", "i:KEY", "c:CHAT".
    private(set) var asked: [String: Asked] = [:]
    private(set) var note: Desktop.Note?
    /// The note was in an open sheet once.
    var wasTold = false
    /// What the strip says for a moment: which idea autopilot has just started, or has not.
    private(set) var news: (title: String, didStart: Bool, until: Double)?
    private var started: Date??

    /// After so long the sheet says that it takes its time; after so long a start by hand is not waited for any more. Autopilot
    /// makes its checks first and then waits up to two minutes for Claude.
    static let late = 4.0, given = 240.0

    mutating func ask(_ o: Order, for item: String, at now: Double, _ wall: Date) -> Bool {
        guard asked[item] == nil else { return false }
        (asked[item], note, wasTold) = (Asked(order: o, at: now, wall: wall), nil, false)
        return true
    }

    mutating func told(_ item: String, _ why: Refused) {
        guard let a = asked[item] else { return }
        if let why { fail(item, a.order, why) } else if case .run = a.order { asked[item]!.isTaken = true } else { asked[item] = nil }
    }
    private mutating func fail(_ item: String, _ o: Order, _ why: String) { (asked[item], note, wasTold) = (nil, .init(item: item, text: Words.refused(o, why)), false) }

    /// Compares with autopilot's state, whose ideas have the sheet's names.
    mutating func look(_ s: HubState, at now: Double) {
        let a = s.autopilot
        for (item, x) in asked {
            guard case let .run(what) = x.order, x.isTaken else { continue }
            if a.ideaId.map({ "i:" + $0 }) == item || a.startedAt.map({ $0 > x.wall }) == true { asked[item] = nil }
            // Its time has whole seconds or not, and is taken after the order.
            else if let n = a.notStarted, n.at >= x.wall - 1 {
                asked[item] = nil
                news = (s.ideas.items.first { "i:" + $0.id == item }.map(Words.title) ?? n.title ?? what, false, now + Self.newsTime)
            } else if now - x.at > Self.given { fail(item, x.order, "autopilot has not said what became of it") }
        }
        // What ran before the app began is no news.
        if let old = started, let at = a.startedAt, at != old, let title = a.worksOn { news = (title, true, now + Self.newsTime) }
        started = .some(a.startedAt ?? (started ?? nil))
        if let n = news, now >= n.until { news = nil }
    }
    static let newsTime = 6.0

    mutating func forget() { if wasTold { note = nil } }

    /// When the words change without an event.
    func next(after now: Double) -> Double? {
        ([news?.until] + asked.values.flatMap { a in [a.at + Self.late, a.isTaken ? a.at + Self.given + 0.1 : nil] }).compactMap { $0 }.filter { $0 > now }.min()
    }
}

/// Holds autopilot's clock for as long as the user looks.
struct ClockHand: Equatable {
    /// Autopilot lets go by itself after ten minutes, in case the app is gone.
    static let again = 300.0
    private(set) var heldAt: Double?
    private(set) var isBusy = false
    /// The user has not touched this countdown yet.
    private(set) var isUntouched = true

    /// What to tell autopilot now, if anything. `isAway`: nobody has touched the Mac for as long as that, so a pointer that merely lies
    /// there does not hold the clock for a whole night.
    mutating func order(runs: Bool, looks: Bool, isAway: Bool, at now: Double) -> Order? {
        guard runs else { (heldAt, isUntouched) = (nil, true); return nil }
        guard !isBusy else { return nil }
        if looks, !isAway, heldAt.map({ now - $0 >= Self.again }) ?? true { (heldAt, isBusy, isUntouched) = (now, true, false); return .hold }
        if !looks, heldAt != nil { (heldAt, isBusy) = (nil, true); return .go }
        return nil
    }
    mutating func done() { isBusy = false }
    var next: Double? { heldAt.map { $0 + Self.again } }
}
