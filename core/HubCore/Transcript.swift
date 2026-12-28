import Foundation

/// What the end of a transcript tells about its chat. Records are fed in the order of the file.
/// The format is Claude Code's own and undocumented (read with 2.1.358): what is not understood is skipped.
struct Reading {
    struct Said { var id: String?; var text: String; var at: Date?; var isError = false; var isLimit = false; var until: Date?
        var kind: HubCore.Reply.Kind { isLimit ? .limit : isError ? .error : .tells }
    }
    /// What Claude said at the end of a turn. If a hook sends it on, what it says then belongs to it. `id` stays the same, also
    /// in a chat that continues this one under another id.
    struct Reply { var id: String, turn: Date, starter: Turn.Starter?, parts: [Said]; var at: Date
        var words: String { parts.map(\.text).joined(separator: "\n\n") }
        var kind: HubCore.Reply.Kind { parts.last!.kind }
    }
    struct Tool { var id: String; var name: String; var input: JSON; var at: Date?
        var isQuestion: Bool { name == "AskUserQuestion" || name == "ExitPlanMode" }
    }
    enum Kind { case agent, workflow, shell, monitor }
    struct Task { var kind: Kind; var at: Date }

    var title: String?
    var entrypoint: String?
    var last: Said?
    var human: Said?
    var lastPrompt: String?
    /// The id under which claude.ai knows the chat (`Links.chat(bridgeSessionId:)`).
    var bridge: String?
    var turnStart: Date?
    var turnStarter: Turn.Starter?
    var turnEnd: Date?
    var turnSeconds: Int?
    var interrupted = false
    /// What Claude said last at the end of the last turn that ended by itself.
    var finished: Said?
    /// The same, of the last turn before `until` that did not end with an error.
    var lastGood: Said?
    /// The last ones, oldest first.
    private(set) var replies: [Reply] = []
    var until = Date.distantFuture
    var pending: [Tool] = []
    var tasks: [String: Task] = [:]
    /// Agents that gave the word back but wait for work of their own, and since when. They come back by themselves.
    var waiting: [String: Date] = [:]
    /// Claude notes at the end of a turn how many agents and workflows still run. This is that number
    /// less the ones seen to start: they began before the part of the file that was read.
    var older: (at: Date, agents: Int, workflows: Int)?
    var firstTime: Date?
    /// What came to its end, and when it was told last.
    private(set) var ended: [String: Date] = [:]
    private var titleRank = 0

    /// What of it says that the chat asks, begins or ends; all else changes with every step. `all`: of one that waits for the user or is not at work,
    /// also its last words and which calls have their result.
    struct Gist: Equatable { var times: [Date?], interrupted: Bool, title: String?, waits: [String] }
    func gist(all: Bool) -> Gist {
        Gist(times: [turnStart, turnEnd, replies.last?.at, all ? last?.at : nil], interrupted: interrupted, title: title, waits: pending.compactMap { all || $0.isQuestion ? $0.id : nil })
    }

    static let interruption = "[Request interrupted by user"

    // MARK: records

    mutating func feed(_ line: UnsafeRawBufferPointer) {
        guard line.count > 2, Self.matters(line) else { return }
        if line.count > 32_768, firstTime != nil, let answered = Self.answers(line) {
            pending.removeAll { answered.contains($0.id) }
            return
        }
        let data = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: line.baseAddress!), count: line.count, deallocator: .none)
        autoreleasepool {
            if let r = (try? JSONSerialization.jsonObject(with: data)) as? JSON { feed(r) }
        }
    }

    private static let kept: Set<String> = [
        "user", "assistant", "system", "attachment", "queue-operation", "last-prompt", "custom-title", "agent-name", "ai-title", "bridge-session",
    ]

    /// Most of a transcript is bookkeeping, in lines of up to megabytes. Their first bytes tell, so that they need not be parsed.
    static func matters(_ line: UnsafeRawBufferPointer) -> Bool {
        let head = UnsafeRawBufferPointer(rebasing: line.prefix(400))
        func value(after mark: String) -> String? {
            find(mark, head).map { String(decoding: head[($0 + mark.utf8.count)...].prefix { $0 != 34 }, as: UTF8.self) }
        }
        if find(#"{"type":""#, head) == 0 { return kept.contains(value(after: #"{"type":""#)!) }
        if let kind = value(after: #""attachment":{"type":""#) { return kind == "queued_command" }
        return true
    }

    /// The calls that a large tool result answers, or nil if it has to be parsed. Pictures and whole
    /// files come this way, and all that counts here is that the call is over. One pass from quote to
    /// quote: a picture has none, and a quote inside a text is escaped, so only real keys match.
    private static func answers(_ line: UnsafeRawBufferPointer) -> Set<String>? {
        guard let start = line.baseAddress else { return nil }
        var ids: Set<String> = [], isResult = false, at = 0
        func has(_ mark: StaticString) -> Bool {
            line.count - at > mark.utf8CodeUnitCount && memcmp(start + at, mark.utf8Start, mark.utf8CodeUnitCount) == 0
        }
        while at < line.count, let quote = memchr(start + at, 34, line.count - at) {
            at = UnsafeRawPointer(quote) - start
            if has(#""type":"tool_result""#) { isResult = true }
            else if has(#""tool_use_id":""#) { ids.insert(String(decoding: line[(at + 15)...].prefix(100).prefix { $0 != 34 }, as: UTF8.self)) }
            else if has(#""agentId""#) || has(#""backgroundTaskId""#) || has(#""task_id""#) || has(#""taskId""#)
                || has(#""resumedAgentId""#) || has(#""revivedAgentId""#) { return nil }
            at += 1
        }
        return isResult && !ids.isEmpty ? ids : nil
    }

    private static func find(_ mark: String, _ line: UnsafeRawBufferPointer) -> Int? {
        guard let start = line.baseAddress, let hit = memmem(start, line.count, mark, mark.utf8.count) else { return nil }
        return UnsafeRawPointer(hit) - start
    }

    private mutating func feed(_ r: JSON) {
        guard let type = r.string("type"), r.bool("isSidechain") != true else { return }
        let at = r.isoTime("timestamp")
        if firstTime == nil { firstTime = at }
        if let e = r.string("entrypoint") { entrypoint = e }
        switch type {
        case "assistant": assistant(r, at)
        case "user": user(r, at)
        case "system": system(r, at)
        case "attachment":
            guard let a = r["attachment"] as? JSON, let prompt = a.string("prompt") ?? Self.text(of: a["prompt"]) else { return }
            if !ends(prompt, at, queued: false), Self.isHuman(a) {
                human = Said(text: Self.clean(prompt), at: at)
                // The user joined in, so the turn is the user's as well.
                turnStarter = .user
            }
        case "queue-operation":
            if r.string("operation") == "enqueue", let c = r.string("content") { _ = ends(c, at, queued: true) }
        case "last-prompt": lastPrompt = r.string("lastPrompt").map(Self.clean)
        case "bridge-session": if let id = r.string("bridgeSessionId"), !id.isEmpty { bridge = id }
        case "custom-title": setTitle(r.string("customTitle"), 3)
        case "agent-name": setTitle(r.string("agentName"), 2)
        case "ai-title": setTitle(r.string("aiTitle"), 1)
        default: break
        }
    }

    private mutating func setTitle(_ t: String?, _ rank: Int) {
        if let t, rank >= titleRank { (title, titleRank) = (t, rank) }
    }

    private mutating func assistant(_ r: JSON, _ at: Date?) {
        guard let m = r["message"] as? JSON, let blocks = m["content"] as? [JSON] else { return }
        let isError = r.bool("isApiErrorMessage") == true
        if m.string("model") == "<synthetic>", !isError { return }
        (turnEnd, turnSeconds, interrupted) = (nil, nil, false)
        for b in blocks {
            switch b.string("type") {
            case "text":
                guard let t = b.string("text"), t.contains(where: { !$0.isWhitespace }) else { continue }
                if let id = m.string("id"), last?.id == id { last!.text += "\n\n" + t; last!.at = at } else {
                    last = Said(id: m.string("id"), text: t, at: at, isError: isError, isLimit: isError && r.string("error") == "rate_limit", until: (r["quotaLimits"] as? JSON)?.time("resetsAt"))
                }
            case "tool_use":
                guard let id = b.string("id"), let name = b.string("name") else { continue }
                pending.append(Tool(id: id, name: name, input: b["input"] as? JSON ?? [:], at: at))
            default: continue
            }
        }
        // Later records of the same turn, if there are any, take this back or make it exact.
        if isError || m.string("stop_reason") == "end_turn" {
            turnEnd = at
            // Its thinking is a record of its own and comes first: what was said last then is from the middle of the turn.
            if isError || last?.id == m.string("id") { replied() }
            if let last { finished = last; if !isError, last.at ?? .distantPast < until { lastGood = last } }
        }
    }

    private mutating func replied() {
        guard !interrupted, let last, let at = last.at, let turnStart, at >= turnStart else { return }
        if let i = replies.indices.last, replies[i].turn == turnStart {
            if let n = replies[i].parts.lastIndex(where: { $0.id == last.id }) { replies[i].parts[n] = last } else { replies[i].parts.append(last) }
            (replies[i].at, replies[i].starter) = (at, turnStarter)
        } else {
            replies = replies.suffix(99) + [Reply(id: "\(last.id ?? "")-\(Int(at.timeIntervalSince1970 * 1000))", turn: turnStart, starter: turnStarter, parts: [last], at: at)]
        }
    }

    private mutating func user(_ r: JSON, _ at: Date?) {
        guard let m = r["message"] as? JSON else { return }
        if let blocks = m["content"] as? [JSON] {
            let answered = Set(blocks.compactMap { $0.string("type") == "tool_result" ? $0.string("tool_use_id") : nil })
            if !answered.isEmpty {
                pending.removeAll { answered.contains($0.id) }
                if let result = r["toolUseResult"] as? JSON, let at { background(result, at) }
                return
            }
        }
        guard r.bool("isCompactSummary") != true, let text = Self.text(of: m["content"]) else { return }
        if text.hasPrefix(Self.interruption) {
            pending = []
            (turnEnd, turnSeconds, interrupted) = (at, nil, true)
            return
        }
        if ends(text, at, queued: false) || r.string("promptSource") != nil || (r.bool("isMeta") != true && !text.hasPrefix("<")) {
            pending = []
            (turnStart, turnEnd, turnSeconds, interrupted) = (at, nil, nil, false)
            turnStarter = Self.starter(r)
        }
        if Self.isHuman(r) { human = Said(text: Self.clean(text), at: at) }
        if let words = Self.reply(text) { (turnStarter, human) = (.user, Said(text: words, at: at)) }
    }

    private mutating func system(_ r: JSON, _ at: Date?) {
        switch r.string("subtype") {
        case "stop_hook_summary" where r.bool("preventedContinuation") != true:
            if turnEnd == nil { turnEnd = at }
            replied()
        case "turn_duration":
            turnEnd = at
            turnSeconds = r.whole("durationMs").map { $0 / 1000 }
            pending = []
            replied()
            guard let at else { return }
            older = (at, settle(.agent, r), settle(.workflow, r))
        default: break
        }
    }

    // MARK: agents and shells

    /// Claude's own count at the end of a turn wins over what the records added up to. It does not count agents that wait.
    private mutating func settle(_ kind: Kind, _ r: JSON) -> Int {
        let real = min(1000, max(0, r.whole(kind == .agent ? "pendingBackgroundAgentCount" : "pendingWorkflowCount") ?? 0))
        let mine = tasks.filter { $0.value.kind == kind }.sorted { $0.value.at < $1.value.at }
        for (id, _) in mine.dropLast(real) { tasks[id] = nil }
        return max(0, real - mine.count)
    }

    private mutating func background(_ result: JSON, _ at: Date) {
        func start(_ id: String, _ kind: Kind) { (tasks[id], waiting[id]) = (Task(kind: kind, at: at), nil) }
        if result.string("status") == "async_launched" {
            if let id = result.string("agentId") { start(id, .agent) }
            else if let id = result.string("taskId") { start(id, .workflow) }
        } else if let id = result.string("backgroundTaskId") { start(id, .shell) }
        else if let id = result.string("resumedAgentId") ?? result.string("revivedAgentId") { start(id, .agent) }
        else if let id = result.string("task_id"), result["task_type"] != nil { end(id, at) }
        else if let id = result.string("taskId"), result["timeoutMs"] != nil { start(id, .monitor) }
    }

    /// Reads the notes that tell Claude of an ended task. True if the text is such a note.
    private mutating func ends(_ text: String, _ at: Date?, queued: Bool) -> Bool {
        guard text.hasPrefix("<task-notification>") || text.contains("\n<task-notification>") else { return false }
        for note in text.components(separatedBy: "<task-notification>").dropFirst() {
            guard let id = Self.tag("task-id", note), Self.tag("status", note) != nil else { continue }
            // The same note comes again when Claude gets to read it. By then the agent may have been sent on.
            guard queued || ended[id] == nil, tasks[id].map({ $0.at <= at ?? .distantFuture }) ?? true else { continue }
            end(id, at)
            if Self.isInterim(note) { waiting[id] = at }
        }
        return true
    }

    /// An agent that waits for its own background work says so and gets a note as if it had ended. When it hands in its report
    /// later, the note can still say so, and only the result tells that this is the end.
    /// The rule is from claude-code-log, background_work.py 89-113 (MIT, see THIRD-PARTY.md).
    private static func isInterim(_ note: String) -> Bool {
        tag("summary", note)?.contains("is waiting on its own background work") == true && tag("result", note)?.contains("report was delivered to you") != true
    }

    private mutating func end(_ id: String, _ at: Date?) {
        let isNew = ended.updateValue(at ?? .distantPast, forKey: id) == nil
        waiting[id] = nil
        guard tasks.removeValue(forKey: id) == nil, isNew, var o = older else { return }
        // It began before the part that was read. The first letter of an id is its kind.
        if id.hasPrefix("a"), id.count == 17 { o.agents = max(0, o.agents - 1) }
        if id.hasPrefix("w") { o.workflows = max(0, o.workflows - 1) }
        older = o
    }

    static func tag(_ name: String, _ s: String) -> String? {
        guard let a = s.range(of: "<\(name)>"), let b = s.range(of: "</\(name)>", range: a.upperBound..<s.endIndex) else { return nil }
        return String(s[a.upperBound..<b.lowerBound])
    }

    // MARK: what the user wrote

    /// Claude Code says who a turn is from; older records only in other words. nil: it does not say.
    private static func starter(_ r: JSON) -> Turn.Starter? {
        if r.string("scheduledTaskId") != nil { return .timer }
        switch r.string("turnOrigin") ?? (r["origin"] as? JSON)?.string("kind") {
        case "human": return .user
        case "scheduled": return .timer
        case "task_notification", "task-notification": return .agent
        case "peer": return .chat
        case "system", "auto_continuation", "auto-continuation": return .system
        case nil: return ["typed", "queued"].contains(r.string("promptSource")) ? .user : nil
        default: return nil
        }
    }

    /// What the user wrote in the notch reaches the chat through its Stop hook, not as a message.
    private static func reply(_ text: String) -> String? {
        guard text.hasPrefix("<task-notification>\n<summary>Stop hook feedback</summary>"), let r = text.range(of: ": The user wrote this reply in their notch app: ") else { return nil }
        return text[r.upperBound...].replacingOccurrences(of: "</system-reminder>", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isHuman(_ r: JSON) -> Bool {
        if let kind = (r["origin"] as? JSON)?.string("kind") { return kind == "human" }
        return r.string("promptSource").map { ["typed", "queued", "sdk"].contains($0) } ?? (r.string("commandMode") == "prompt")
    }

    static func text(of content: Any?) -> String? {
        if let s = content as? String { return s.isEmpty ? nil : s }
        let t = (content as? [JSON])?.compactMap { $0.string("type") == "text" ? $0.string("text") : nil }.joined(separator: "\n")
        return t.flatMap { $0.isEmpty ? nil : $0 }
    }

    private static let reminder = Pattern(#"<system-reminder>[\s\S]*?</system-reminder>"#)

    /// Without what Claude Code adds: reminders, and the tags around a slash command.
    static func clean(_ s: String) -> String {
        var t = s
        if t.contains("<system-reminder>") {
            t = reminder.replace(in: t, with: "")
        }
        if let command = tag("command-name", t) {
            t = [command, tag("command-args", t) ?? ""].joined(separator: " ")
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Follows one transcript: first its end, then only what is added.
final class Transcript: @unchecked Sendable {
    let path: String
    private(set) var reading = Reading()
    /// The part that was read begins with the first record of the file.
    private(set) var isWhole = false
    /// The file is there and cannot be opened, or holds something else than records.
    private(set) var isBroken = false
    private var stamp: Stamp?
    private var offset: Int64 = 0

    init(_ path: String) { self.path = path }

    /// How much of the end is read at first; the next size only if something is still missing.
    static let windows: [Int64] = [512 << 10, 4 << 20, 16 << 20, 48 << 20]

    /// `since`: when the chat's process started. Agents from before that are gone.
    /// `back`: replies from then on are wanted, too.
    func update(since: Date?, back: Date? = nil) {
        guard let now = Stamp(path), now != stamp || isBroken else { return }
        let old = stamp
        stamp = now
        defer { isBroken = reading.firstTime == nil && now.size > 0 && Files.bytes(path, 0, 1) != [UInt8(ascii: "{")] }
        if let old, old.inode == now.inode, now.size >= offset, now.size >= old.size, now.size - offset < Self.windows.last! {
            feed(offset, now.size, skipFirst: false)
            return
        }
        for window in Self.windows {
            let from = max(0, now.size - window)
            (reading, offset, isWhole) = (Reading(), from, from == 0)
            feed(from, now.size, skipFirst: from > 0)
            if isWhole || isEnough(since) && reading.firstTime ?? .distantPast <= back ?? .distantFuture { break }
        }
    }

    private func isEnough(_ since: Date?) -> Bool {
        let r = reading
        return r.last != nil && r.turnStart != nil && (r.human != nil || r.lastPrompt != nil) && knowsAgents(since) && knowsMonitors(since)
    }

    /// No monitor runs for more than an hour, so one from before the part that was read has ended if that is longer.
    func knowsMonitors(_ since: Date?) -> Bool {
        isWhole || reading.firstTime.map { $0 <= since ?? .distantPast || (stamp?.modified ?? Date()).timeIntervalSince($0) > 3600 } ?? false
    }

    /// Whether the count of agents is complete, not just those seen to start.
    func knowsAgents(_ since: Date?) -> Bool {
        if isWhole { return true }
        guard let since else { return reading.older != nil }
        return reading.older.map { $0.at >= since } ?? false || reading.firstTime.map { $0 <= since } ?? false
    }

    private func feed(_ from: Int64, _ to: Int64, skipFirst: Bool) {
        guard to > from, let bytes = Files.bytes(path, from, to) else { return }
        offset = from + Int64(Self.lines(bytes, skipFirst: skipFirst) { reading.feed($0) })
    }

    /// Whether the signs stand in a line. A day can be hundreds of megabytes: this looks at 8 GB a second, `memmem` at one.
    static func has(_ line: UnsafeRawBufferPointer, _ mark: StaticString) -> Bool {
        let n = mark.utf8CodeUnitCount, signs = mark.utf8Start
        let first = SIMD16<UInt8>(repeating: signs[0]), last = SIMD16<UInt8>(repeating: signs[n - 1])
        var i = 0
        while i + n + 15 <= line.count {
            let hit = (line.loadUnaligned(fromByteOffset: i, as: SIMD16<UInt8>.self) .== first) .& (line.loadUnaligned(fromByteOffset: i + n - 1, as: SIMD16<UInt8>.self) .== last)
            if any(hit) { for k in 0..<16 where hit[k] && memcmp(line.baseAddress! + i + k, signs, n) == 0 { return true } }
            i += 16
        }
        return i < line.count && memmem(line.baseAddress! + i, line.count - i, signs, n) != nil
    }

    /// Calls `each` for every complete line and returns how many bytes those are: a line without its
    /// end is still being written.
    static func lines(_ bytes: [UInt8], skipFirst: Bool, _ each: (UnsafeRawBufferPointer) -> Void) -> Int {
        bytes.withUnsafeBytes { all in
            var start = 0, skip = skipFirst
            while start < all.count, let end = memchr(all.baseAddress! + start, 10, all.count - start) {
                let stop = end - UnsafeMutableRawPointer(mutating: all.baseAddress!)
                if !skip { each(UnsafeRawBufferPointer(rebasing: all[start..<stop])) }
                skip = false
                start = stop + 1
            }
            return start
        }
    }
}
