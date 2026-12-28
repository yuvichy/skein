import Foundation
import HubCore

/// The lines on which somebody waits: requests of the chats, chats that finished, and those who told the user something. It
/// reads no file. Whether a request is still open says the core, because Claude Code does not end the hook when the user
/// answers in the chat. An answer goes to one request by its number, once.
/// All of it runs on the queue it is given.
final class Desk: @unchecked Sendable {
    struct Notice: Equatable, Sendable { var id: UUID, title: String, text: String }
    enum News: Sendable {
        /// Somebody came whom the core has to know.
        case asks
        /// Somebody tells the user something and wants to know at once whether it can be seen.
        case notice(Notice)
        /// It was not shown in time, and the other side tells the user in some other way.
        case tooLate(UUID)
        /// Somebody waits on this line until the main thread has run.
        case ping(Int)
    }
    private struct Finished { var line: Int, pid: Int? = nil }

    private let queue: DispatchQueue
    private let tell: @Sendable (News) -> Void
    private var door: Door!
    private var waiting: [(ask: Ask, line: Int)] = []
    private var finished: [String: Finished] = [:]
    /// The chats of which an agent asked, and when.
    private var agents: [String: Date] = [:]
    private var notices: [UUID: Int] = [:]
    /// What the Stop hooks told of the ends of turns, for the core. Taken once.
    private var ends: [Stopped] = []
    func takeEnds() -> [Stopped] { defer { ends = [] }; return ends }

    /// How soon a notice has to be seen. Its sender waits a second.
    static let noticeTime = 0.9

    static func socket(home: String) -> String { home + "/.local/state/autopilot-app/ask.sock" }

    init(socket: String, queue: DispatchQueue, tell: @escaping @Sendable (News) -> Void) {
        (self.queue, self.tell) = (queue, tell)
        door = Door(path: socket, queue: queue) { [unowned self] in came($0, $1) }
    }

    /// Whether it listens now.
    func start() -> Bool { door.open() }
    func stop() { door.close(); (waiting, finished, notices, agents) = ([], [:], [:], [:]) }

    /// Requests whose hooks still wait, the oldest first.
    var asks: [Ask] { waiting.map(\.ask) }
    var ofAgents: Set<String> { Set(agents.keys) }
    /// Who waits, to see whether that changed.
    var lines: Set<Int> { Set(waiting.map(\.line) + finished.values.map(\.line)) }

    /// `chats`: as the state has them now. `over`: requests that are not open any more. `silent`: autopilot's own chat. Whoever
    /// needs not wait any more is let go without a word, and `nc` ends as if there were no app.
    /// `isMute`: the user wants nothing to come by itself, so Claude asks for itself.
    func keep(_ chats: [Chat], over: Set<Asked>, silent: String?, isMute: Bool = false) {
        let known = Dictionary(chats.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        waiting.removeAll { w in
            // What is said to a chat in the background is thrown away, and it asks nobody as long as this waits.
            let goes = isMute || over.contains(w.ask.asked) || w.ask.chat == silent || known[w.ask.chat]?.runsIn == .background
            if goes { door.drop(w.line) }
            return goes
        }
        // Its file says a moment later that it waits.
        agents = agents.filter { id, at in known[id]?.state == .needsYou || Date().timeIntervalSince(at) < 5 }
        for (id, f) in finished {
            // What the state does not show, such as `claude -p`, has nobody who watches it. Another process is another chat.
            guard let c = known[id], id != silent, f.pid == nil || f.pid == c.pid else { door.drop(f.line); finished[id] = nil; continue }
            finished[id]!.pid = c.pid
        }
    }

    /// Nobody can be let in: too many wait.
    var isFull: Bool { door.isFull }

    /// Forgets those who went away by themselves.
    func sweep() {
        door.sweep()
        waiting.removeAll { !door.stands($0.line) }
        finished = finished.filter { door.stands($0.value.line) }
    }

    func hears(_ chat: String) -> Bool { finished[chat] != nil }

    // MARK: answers. Each says whether it got there.

    func answer(_ id: UUID, _ a: Answer) -> Bool {
        guard let i = waiting.firstIndex(where: { $0.ask.id == id }), let words = waiting[i].ask.reply(a) else { return false }
        // Taken away before anything is said, so that nothing goes out twice.
        return door.say(waiting.remove(at: i).line, words)
    }

    /// Words for a chat that has finished. They wake it up. The hook passes them on only with the last line, which it takes off:
    /// half a sentence, from an app that died while it wrote, may say the opposite.
    func reply(to chat: String, _ words: String) -> Bool {
        guard let f = finished.removeValue(forKey: chat) else { return false }
        return door.say(f.line, Data("The user wrote this reply in their notch app: \(words.replacingOccurrences(of: "\0", with: ""))\nend of reply\n".utf8))
    }

    /// The answer to a ping is that nobody says anything any more.
    func alive(_ line: Int) { door.drop(line) }
    func shown(_ id: UUID) { if let line = notices.removeValue(forKey: id) { _ = door.say(line, Data("{\"shown\":true}\n".utf8)) } }

    // MARK: what comes in

    private func came(_ line: Int, _ data: Data) {
        switch Call(data) {
        case nil: door.drop(line)
        case .ping?: tell(.ping(line))
        case let .notice(title, text)?:
            let n = Notice(id: UUID(), title: title, text: text)
            notices[n.id] = line
            queue.asyncAfter(deadline: .now() + Self.noticeTime) { [self] in
                if let line = notices.removeValue(forKey: n.id) { door.drop(line); tell(.tooLate(n.id)) }
            }
            tell(.notice(n))
        case let .stop(chat, folder, end)?:
            guard !Self.isScratch(folder) else { door.drop(line); return }
            // Each end of a turn leaves one more hook; only the newest counts.
            if let old = finished[chat] { door.drop(old.line) }
            finished[chat] = Finished(line: line)
            ends.append(end)
            tell(.asks)
        case let .agentAsks(chat, folder)?:
            door.drop(line)
            guard !Self.isScratch(folder) else { return }
            agents[chat] = Date()
            tell(.asks)
        case let .ask(a)?:
            guard !Self.isScratch(a.folder) else { door.drop(line); return }
            waiting.append((a, line))
            tell(.asks)
        }
    }

    /// Sessions of tools and tests. The same folders as in the pop-up before this app.
    static func isScratch(_ folder: String) -> Bool {
        folder == "/private/tmp" || ["/private/tmp/", "/tmp/"].contains { folder.hasPrefix($0) } || ["/var/folders/", "/T/tmp."].contains { folder.contains($0) }
    }
}
