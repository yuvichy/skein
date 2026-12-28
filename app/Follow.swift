import CoreServices
import Foundation

/// Hears from the system when a file changes below these folders, a tenth of a second later at most, so that nobody has to look for it.
/// While nothing changes it does nothing. A folder may come into being later.
final class Follow {
    private final class Ear { let tell: ([String]) -> Void; init(_ tell: @escaping ([String]) -> Void) { self.tell = tell } }
    private let stream: FSEventStreamRef

    /// `tell` gets the paths of what changed, on `queue`; as `real` has them.
    init?(_ folders: [String], on queue: DispatchQueue, tell: @escaping @Sendable ([String]) -> Void) {
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passRetained(Ear(tell)).toOpaque(), retain: nil, release: { Unmanaged<Ear>.fromOpaque($0!).release() }, copyDescription: nil)
        let flags = kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagFileEvents
        guard let s = FSEventStreamCreate(nil, { _, info, _, paths, _, _ in
            Unmanaged<Ear>.fromOpaque(info!).takeUnretainedValue().tell((unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []).map { var p = $0; p.makeContiguousUTF8(); return p })
        }, &context, folders as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.1, FSEventStreamCreateFlags(flags)) else { return nil }
        FSEventStreamSetDispatchQueue(s, queue)
        guard FSEventStreamStart(s) else { FSEventStreamInvalidate(s); FSEventStreamRelease(s); return nil }
        stream = s
    }
    deinit { FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream) }

    /// Without links, as the system names it; what is not there yet, too.
    static func real(_ path: String) -> String {
        if let p = realpath(path, nil) { defer { free(p) }; return String(cString: p) }
        let up = (path as NSString).deletingLastPathComponent
        return up == path || up.isEmpty ? path : (real(up) as NSString).appendingPathComponent((path as NSString).lastPathComponent)
    }
}

/// Hears when one file grows whose writer keeps it open: `Follow` is told of such a one only when it is closed. (Tried with Claude's own log on Dec 27, 2026:
/// 1,583 bytes in 45 seconds, and not one word from the system.) It may be put away and begin anew, or come into being later.
final class Growth {
    private let path: String, queue: DispatchQueue, tell: () -> Void
    private var source: DispatchSourceFileSystemObject?

    init(of path: String, on queue: DispatchQueue, tell: @escaping () -> Void) { (self.path, self.queue, self.tell) = (path, queue, tell); find() }
    deinit { source?.cancel() }

    /// Looks for the file if it has none.
    func find() {
        guard source == nil, case let file = open(path, O_EVTONLY | O_CLOEXEC), file >= 0 else { return }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: file, eventMask: [.write, .extend, .rename, .delete], queue: queue)
        s.setEventHandler { [weak self, unowned s] in
            guard let self else { return }
            if !s.data.isDisjoint(with: [.rename, .delete]) {
                s.cancel(); source = nil
                queue.asyncAfter(deadline: .now() + 1) { [weak self] in self?.find(); self?.tell() }
            }
            tell()
        }
        s.setCancelHandler { close(file) }
        source = s
        s.resume()
    }
}

/// What a changed file can mean, by its place.
enum Sign: Equatable {
    /// Who works, asks or ended; the list, autopilot, the settings, the accounts. At once.
    case news
    /// A line in the log of a chat or of an agent: what it does just now. Only somebody who looks sees that.
    case log
    /// The user turned to another chat in the Claude app.
    case front

    static let folders: [(String, Sign)] = [(".claude/sessions", .news), (".claude/autopilot", .news), (".claude/status", .news), (".config/autopilot-app", .news), (".local/state/autopilot-app/accounts", .news),
                                            (".claude/projects", .log), (".claude/tasks", .log), (".claude/jobs", .log), ("Library/Application Support/Claude/claude-code-sessions", .front)]
    /// Of autopilot's folder and claude-status' only these are read; others change all the time there.
    private static let read: Set<String> = ["state.json", "status.json", "queue.md", "queue-journal.jsonl", "config.json"]

    /// nil: nothing that is read here. `places`: the folders as the system names them.
    static func of(_ path: String, in places: [(String, Sign)]) -> Sign? {
        guard let (folder, sign) = places.first(where: { path == $0.0 || path.hasPrefix($0.0 + "/") }) else { return nil }
        let name = (path as NSString).lastPathComponent
        if folder.hasSuffix("/autopilot") || folder.hasSuffix("/status") || folder.hasSuffix("/.config/autopilot-app") { return path == folder || read.contains(name) ? sign : nil }
        // Where a chat in the background says what it asks, also when its turn is long over.
        if folder.hasSuffix("/.claude/jobs"), name == "state.json" { return .news }
        // Claude Code writes it when an agent starts and when it ends.
        return sign == .log && name.hasPrefix("agent-") && name.hasSuffix(".meta.json") ? .news : sign
    }
    /// The chat whose log this may be.
    static func chat(_ path: String) -> String? { path.hasSuffix(".jsonl") ? String((path as NSString).lastPathComponent.dropLast(6)) : nil }
}

/// When to look again after a sign, so that ten chats that write all the time cost no more than one.
struct Patience {
    /// What can be seen of a log: with the page open all of it, else only how many agents there are.
    static let open = 1.0, shut = 10.0
    /// But whether a chat asks, begins or ends with its new lines is looked at this often: that reads nothing else, and mostly nothing comes of it.
    static let glimpse = 0.3
    /// The last time everything was read, and the last such glimpse.
    var readAt = Date.distantPast, glimpsedAt = Date.distantPast

    /// How many seconds from now; 0: at once.
    func wait(_ s: Sign, isOpen: Bool, now: Date) -> Double {
        switch s {
        case .news, .front: return 0
        case .log: return Self.left(isOpen ? Self.open : Self.shut, since: readAt, now)
        }
    }
    func glimpse(now: Date) -> Double { Self.left(Self.glimpse, since: glimpsedAt, now) }
    /// A clock that was set back waits for nothing.
    private static func left(_ s: Double, since: Date, _ now: Date) -> Double { now < since ? 0 : max(0, s - now.timeIntervalSince(since)) }
}

/// Wakes a thread that rests.
final class Bell: @unchecked Sendable {
    private let lock = NSCondition()
    private var rang = false, last = Date()
    func ring() { lock.withLock { (rang, last) = (true, Date()); lock.signal() } }
    /// Until it rings or the time is over: `soon` within a minute after it rang, else `late`.
    func wait(soon: Double, late: Double) {
        lock.withLock {
            let end = Date() + (Date().timeIntervalSince(last) < 60 ? soon : late)
            while !rang, lock.wait(until: end) {}
            rang = false
        }
    }
}
