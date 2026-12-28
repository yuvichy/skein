import Darwin
import Foundation

/// Gives an idea of the user a cleaner version of their own words: Claude writes title and text anew from all that was
/// said about it, and the words stay below. Call `step` every few seconds on a
/// thread of its own. It mostly does nothing, and as long as Claude thinks it does not return: up to a minute.
///
/// Only ideas that this app made: their title is still the first words that were said, or the last one from here. What
/// somebody else wrote, by hand or in a session, is more than the words below it and is never replaced.
public final class Cleaner {
    /// Why Claude could not be asked the last time; nil after an answer. Never the user's words.
    public private(set) var problem: Problem?

    private let home: String, claude: String?
    static let rest = 20.0, readyAfter = 600.0
    /// So many seconds Claude has for an answer; public for the tests.
    public var patience = 60.0

    /// `claude`: the program to ask, else the usual one.
    public init(home: String, claude: String? = nil) {
        (self.home, self.claude) = (home, claude)
        let all = Stamp(memory).flatMap { Files.bytes(memory, 0, $0.size) } ?? []
        known = (try? JSONDecoder().decode([String: Known].self, from: Data(all))) ?? [:]
    }

    /// What is remembered of an idea, by its id, in the app's own folder and not in the list.
    private struct Known: Codable, Equatable {
        /// Hash of the words its title and text were made of; "" if they are still the first words as they were said.
        var words = ""
        /// When it was cleaned.
        var at = 0.0
        /// Somebody could begin, says Claude, and nobody decided about the idea since.
        var isReady = false
        /// The folder it has from Claude. Another one is the user's.
        var folder: String?
        /// The words it had when it was called ready.
        var readyWith: String?
    }
    private var known: [String: Known] = [:]
    /// The words of each idea, and since when they are these: a word can have been said a moment before.
    private var since: [String: (words: String, at: Date)] = [:]
    private var list: (stamp: Stamp, queue: Queue)?
    private var failures = 0, notBefore = Date.distantPast, tries: [String: Int] = [:]

    private var folder: String { home + "/.local/state/autopilot-app" }
    private var memory: String { folder + "/ideas.json" }

    private struct Spoken { var item: Queue.Item, lines: [String], hash: String }

    public func step(now: Date = Date()) {
        let config = Config.load(home).0, before = known
        guard config.cleans, let q = read() else { return }
        let all = spoken(q)
        since = since.filter { id, _ in all.contains { $0.item.id == id } }
        for s in all where since[s.item.id]?.words != s.hash { since[s.item.id] = (s.hash, now) }
        func age(_ s: Spoken) -> Double { now.timeIntervalSince(since[s.item.id]!.at) }

        for s in all {
            let isReady = Queue.state(s.item.text, today: Times.local(now)).0 == .ready, isNew = Self.isNew(s.item.text)
            var k = known[s.item.id] ?? Known()
            k.readyWith = isReady ? k.readyWith ?? s.hash : nil
            // Whatever the user makes of it counts, until they say more.
            if !isNew || k.words != s.hash { k.isReady = false }
            if k.isReady, config.readyByItself, age(s) >= Self.readyAfter, Queue.folder(s.item.text) != nil {
                switch attempt({ try QueueWriter(home: home).mark(s.item.id, as: .ready, revision: q.revision) }) {
                case nil: (k.isReady, k.readyWith) = (false, s.hash)
                case .notAllowed: k.isReady = false
                default: break
                }
            }
            known[s.item.id] = k == Known() ? nil : k
        }
        defer { if known != before { save() } }

        let atWork = AutopilotReader.read(home: home, now: now).0.ideaId
        let todo = all.filter { (known[$0.item.id]?.words ?? "") != $0.hash && age($0) >= Self.rest && Queue.key($0.item.text) != atWork }
        // The one that did not work goes to the end, so that it holds up no other.
        guard now >= notBefore, let next = todo.min(by: { (tries[$0.hash] ?? 0, -age($0)) < (tries[$1.hash] ?? 0, -age($1)) }) else { return }
        do {
            let folders = Set(q.items.compactMap { Queue.folder($0.text) }).sorted(), answer = try ask(next.lines, folders, config)
            try write(answer, next, config, now)
            (failures, problem) = (0, nil)
            tries[next.hash] = nil
        } catch {
            (failures, tries[next.hash]) = (failures + 1, (tries[next.hash] ?? 0) + 1)
            notBefore = now + min(3600, 60 * pow(2, Double(failures - 1)))
            problem = Problem(source: "ideas", text: "no cleaner version for now: \(error)")
        }
    }

    /// New, and nothing but that keeps it from starting.
    private static func isNew(_ text: String) -> Bool { Queue.isNew(text) && !Queue.has(text.lowercased(), "#blocked") }

    private func read() -> Queue? {
        let path = Queue.path(home)
        guard let s = Stamp(path), s.size < 50_000_000 else { return nil }
        if list?.stamp != s { list = Files.bytes(path, 0, s.size).map { (s, Queue($0)) } }
        return list?.queue
    }

    /// The open ideas of this app with words below them.
    private func spoken(_ q: Queue) -> [Spoken] {
        q.items.compactMap { i in
            let lines = i.isOpen ? q.words(of: i) : []
            guard let first = lines.first, known[i.id] != nil || Queue.key(QueueWriter.firstTitle(QueueWriter.said([first]))) == Queue.key(i.text) else { return nil }
            return Spoken(item: i, lines: lines, hash: Self.hash(lines))
        }
    }

    private static func hash(_ lines: [String]) -> String { Queue.hash(Array(lines.joined(separator: "\n").utf8)) }

    /// Puts the answer into the list, if the words are still the same.
    private func write(_ a: Answer, _ s: Spoken, _ config: Config, _ now: Date) throws {
        let was = known[s.item.id] ?? Known(), writer = QueueWriter(home: home)
        var given = was.folder
        for _ in 0..<5 {
            guard let q = read(), let i = q.idea(s.item.id), Self.hash(q.words(of: i)) == s.hash, AutopilotReader.read(home: home, now: now).0.ideaId != Queue.key(i.text) else { return }
            let its = Queue.folder(i.text), new = its == nil || its == given ? a.folder.flatMap { $0 == its ? nil : $0 } : nil
            let isReady = Queue.state(i.text, today: Times.local(now)).0 == .ready && Queue.fromDay(i.text) == nil
            var k = Known(words: s.hash, at: now.timeIntervalSince1970, isReady: a.ready, readyWith: was.readyWith)
            var to: Idea.Status? = Self.isNew(i.text) ? .rough : isReady ? .ready : nil
            // Back only for what was said since: that the user called it ready after their last word stands.
            if isReady, !a.ready, config.readyByItself, was.readyWith != s.hash { (to, k.readyWith) = (.rough, nil) }
            var id = i.id
            let refused = attempt {
                // First what keeps it from starting.
                if let to, to == .rough && isReady || new != nil { try writer.mark(id, as: to, folder: new, revision: q.revision) }
                given = new ?? given
                id = try writer.reword(id, title: a.title, text: a.text)
            }
            switch refused {
            case nil: break
            case .changed, .notFound: continue
            case .notAllowed: break
            case let r?: throw r
            }
            k.folder = given
            known[id] = k
            since[id] = since[s.item.id]
            // Only now, because the list was whole a moment ago.
            if let ids = read().map({ Set($0.items.map(\.id)) }) { known = known.filter { id, k in ids.contains(id) || now.timeIntervalSince1970 - k.at < 86_400 } }
            return
        }
    }

    private func attempt(_ body: () throws -> Void) -> QueueWriter.Refusal? {
        do { try body(); return nil } catch { return error as? QueueWriter.Refusal ?? .cannotWrite("\(error)") }
    }

    private func save() {
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let data = try? JSONEncoder().encode(known) else { return }
        try? data.write(to: URL(fileURLWithPath: memory), options: .atomic)
        chmod(memory, 0o600)
    }

    // MARK: Claude

    private struct Answer { var title: String, text: String, ready: Bool, folder: String? }
    private enum Failure: Error, CustomStringConvertible {
        case noProgram, ended(Int32), late, unclear
        var description: String {
            switch self {
            case .noProgram: "the program claude was not found"
            case let .ended(n): "claude ended with code \(n)"
            case .late: "claude gave no answer in time"
            case .unclear: "claude's answer cannot be used"
            }
        }
    }

    /// The words go in by the standard input, so that no list of processes shows them.
    private func ask(_ lines: [String], _ folders: [String], _ config: Config) throws -> Answer {
        guard let program = (claude.map { [$0] } ?? Programs.claude(home)).first(where: { access($0, X_OK) == 0 }) else { throw Failure.noProgram }
        let words = lines.map { Queue.shown(Queue.strip(String($0.dropFirst()))) }.joined(separator: "\n")
        let input = "Folders: \(folders.isEmpty ? "none" : folders.joined(separator: ", "))\nWords, oldest first:\n\(words)\n"
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let (status, out) = Child.run(program, ["-p", "--model", config.model, "--effort", config.effort, "--system-prompt", Prompt.system, "--tools", "", "--setting-sources", "",
            "--strict-mcp-config", "--disable-slash-commands", "--no-session-persistence", "--json-schema", Prompt.schema, "--output-format", "json"],
            input: Array(input.utf8), folder: folder, seconds: patience) else { throw Failure.late }
        guard status == 0 else { throw Failure.ended(status) }
        guard let j = (try? JSONSerialization.jsonObject(with: out)) as? JSON, j.bool("is_error") != true, let a = j["structured_output"] as? JSON,
              let title = a.string("title"), let text = a["text"] as? String, let ready = a.bool("ready") else { throw Failure.unclear }
        return Answer(title: title, text: text, ready: ready, folder: a.string("folder").flatMap { folders.contains($0) ? $0 : nil })
    }
}
