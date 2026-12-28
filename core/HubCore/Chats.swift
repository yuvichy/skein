import Foundation

/// A request for permission, as its hook told it. Nothing else says exactly what a chat asks for.
/// One of an agent is none: Claude Code asks for it only when its hook has ended (anthropics/claude-code #82150), so that one goes at once.
/// The interface puts it into `Hub.asked` when the hook calls, and takes it out when that hook got its answer or is gone.
public struct Asked: Hashable, Sendable {
    public let id = UUID(), chatId: String, need: Need, at: Date
    /// The call, to find its result in the transcript.
    let tool: String, input: Data

    /// `hook`: what Claude Code gives the hook. nil if that is no request.
    public init?(hook: Data, at: Date = Date()) {
        guard let j = (try? JSONSerialization.jsonObject(with: hook)) as? JSON, let chat = j.string("session_id"), let tool = j.string("tool_name"),
              j["agent_id"] == nil || j["agent_id"] is NSNull || j["agent_id"] as? String == "" else { return nil }
        let input = j["tool_input"] as? JSON ?? [:]
        var need = ChatReader.need(tool, input) ?? Need(kind: .permission, text: "asks for permission", tool: tool, from: .hook)
        need.command = ["command", "file_path", "notebook_path", "url", "skill"].compactMap { input.string($0) }.first
        need.input = input.mapValues { v in
            v as? String ?? String(decoding: (try? JSONSerialization.data(withJSONObject: v, options: [.fragmentsAllowed, .sortedKeys, .withoutEscapingSlashes])) ?? Data(), as: UTF8.self)
        }
        (need.leavesSandbox, need.folder, need.request) = (input.bool("dangerouslyDisableSandbox") == true, j.string("cwd"), id.uuidString)
        (chatId, self.need, self.at, self.tool, self.input) = (chat, need, at, tool, Self.same(input))
    }
    static func same(_ input: JSON) -> Data { (try? JSONSerialization.data(withJSONObject: input, options: .sortedKeys)) ?? Data() }
    public static func == (a: Asked, b: Asked) -> Bool { a.id == b.id }
    public func hash(into h: inout Hasher) { h.combine(id) }
}

/// What Claude Code told the Stop hook of a chat: which of its tasks still run, and what wakes it up later. It knows this
/// better than the transcript. The interface hands it to `Hub.stopped` when the hook calls.
public struct Stopped: Sendable {
    let chatId: String, at: Date
    /// By id, with their kind. nil: it did not say, which is not the same as none.
    let tasks: [String: String]?
    /// Whether each of them comes back for ever.
    let wakes: [Bool]?

    /// `hook`: what Claude Code gives the hook. nil if that is of no chat.
    public init?(hook: Data, at: Date = Date()) {
        guard let j = (try? JSONSerialization.jsonObject(with: hook)) as? JSON, let chat = j.string("session_id") else { return nil }
        (chatId, self.at) = (chat, at)
        tasks = (j["background_tasks"] as? [JSON]).map { all in Dictionary(all.compactMap { t in t.string("id").map { ($0, t.string("type") ?? "") } }, uniquingKeysWith: { a, _ in a }) }
        wakes = (j["session_crons"] as? [JSON])?.map { $0.bool("recurring") == true }
    }
}

/// The live chats. The list comes from the files that Claude Code keeps for `claude agents`, the rest
/// from the end of each transcript and, for a background chat, from its job file.
final class ChatReader {
    let home: String
    private var transcripts: [String: Transcript] = [:]
    /// The last words of each chat, as they are shown.
    private var said: [String: (Reading.Said, Message)] = [:]
    private var sessions: [String: JSON] = [:]
    /// Tests put in processes that do not exist.
    var process: (Int) -> LiveProcess? = { LiveProcess(pid_t(clamping: $0)) }

    /// How far back the replies of a chat are read at first.
    var back: Date?

    /// Of the requests that were asked: the open ones at the last look, those that were open once, those that this look
    /// for the first time found over, and those that are over.
    private var open: Set<Asked> = [], waited: Set<Asked> = []
    /// Living ones that nobody watches: scripts, and names that the user hides.
    private(set) var hidden: Set<String> = []
    private(set) var doubted: [Asked: Date] = [:], closed: Set<Asked> = []
    /// Those of background chats, where Claude Code throws the answer away (#88698). Their hooks go at once; what they ask is
    /// remembered until it is over.
    private(set) var unheard: Set<Asked> = []
    private var remembered: Set<Asked> = []
    /// A wait that no hook told of counts only when it has stood for so long without a break: some are over at once. And so far apart the two looks
    /// have to be that close a request.
    var settles = 0.0
    /// Since when each of them stands, by chat, and when the next one counts.
    private var bare: [String: Date] = [:], hasRead = false
    /// The chats of which a hook waits that is not over, whatever their own files say so far.
    private var called: Set<String> = []
    private(set) var settlesAt: Date?
    /// By chat, the last one of each.
    var stopped: [String: Stopped] = [:]
    private struct Place: Hashable { var id: UUID, path: String }
    /// What was found in a file that did not change since.
    private var results: [Place: (Stamp, [Date?])] = [:]

    init(home: String) { self.home = home }

    /// The chats of the last `read`, and whether each was at work; and how many files `stamps` found for them.
    private var live: [String: (process: LiveProcess, works: Bool)] = [:]
    private(set) var files = 0
    /// One of them is gone, which no file says of one that was killed.
    var hasLost: Bool { live.values.contains { process(Int($0.process.pid)) == nil } }

    /// Reads only what the logs of these chats have grown by, and says whether one of them asks, begins or ends with it, so that a full `read` is due.
    /// `asked`: the chats of which a hook waits.
    func glimpse(_ ids: Set<String>, asked: Set<String>) -> Bool {
        ids.contains { id in
            guard let its = live[id] else { return false }
            guard let t = transcripts[id] else { return true }
            let all = !its.works || asked.contains(id), was = t.reading.gist(all: all)
            t.update(since: its.process.started, back: back)
            return t.reading.gist(all: all) != was
        }
    }

    private var folder: String { home + "/.claude/sessions" }

    func read(_ config: Config, asked: Set<Asked> = [], now: Date, problems: inout [Problem]) -> [Chat] {
        // The .key files beside them are secrets: only names like 74722.json are opened.
        let names = Files.names(in: folder).filter { $0.hasSuffix(".json") && Int($0.dropLast(5)) != nil }
        sessions = sessions.filter { names.contains($0.key) }
        var newest: [String: (JSON, LiveProcess)] = [:]
        hidden = []
        for name in names {
            // A file can be half-written for a moment: then what it said before holds.
            if let j = Files.object(folder + "/" + name) { sessions[name] = j }
            guard let j = sessions[name] else {
                problems.append(Problem(source: "chats", text: "\(name) in ~/.claude/sessions cannot be read"))
                continue
            }
            guard let id = j.string("sessionId"), Self.isPlain(id), let pid = j.whole("pid"), let live = process(pid), isSame(live, j)
            else { continue }
            // Scripts that call `claude -p` are no chats.
            if j.string("entrypoint")?.hasPrefix("sdk") == true || config.hides(j.string("name")) { hidden.insert(id); continue }
            if let other = newest[id], (other.0.number("updatedAt") ?? 0) > (j.number("updatedAt") ?? 0) { continue }
            newest[id] = (j, live)
        }
        hidden.subtract(newest.keys)
        transcripts = transcripts.filter { newest[$0.key] != nil }
        said = said.filter { newest[$0.key] != nil }
        stopped = stopped.filter { newest[$0.key] != nil }
        for (id, (j, _)) in newest {
            // A chat can move to another folder, and its file with it.
            if let t = transcripts[id], let s = Stamp(t.path) {
                guard let usual = usualPath(id, j), usual != t.path, let other = Stamp(usual), other.modified > s.modified else { continue }
            }
            if let path = transcriptPath(id), path != transcripts[id]?.path { transcripts[id] = Transcript(path) }
        }
        let work = newest.compactMap { id, s in transcripts[id].map { ($0, s.1.started) } }
        DispatchQueue.concurrentPerform(iterations: work.count) { [back] in work[$0].0.update(since: work[$0].1, back: back) }
        for (t, _) in work where t.isBroken { problems.append(Problem(source: "chats", text: "\(t.path) cannot be read")) }
        unheard = asked.filter { newest[$0.chatId]?.0.string("kind") == "bg" }
        remembered.formUnion(unheard)
        look(at: asked.union(remembered), now) { id in newest[id].map { $0.0.string("status") ?? "" } }
        called = Set(asked.union(remembered).filter { doubted[$0] == nil && !closed.contains($0) }.map(\.chatId))
        // The hook can be faster than the chat's own file, but not by much.
        remembered = remembered.filter { open.contains($0) || !waited.contains($0) && !closed.contains($0) && now.timeIntervalSince($0.at) < 10 }
        bare = bare.filter { newest[$0.key] != nil }
        settlesAt = nil
        defer { hasRead = true }
        // In the order they were started, so that rows do not jump.
        let all = newest.map { id, s in chat(id, s.0, s.1, config, open.filter { $0.chatId == id }.min { $0.at < $1.at }, now) }
            .sorted { ($0.0, $0.1.id) < ($1.0, $1.1.id) }.map(\.1)
        live = Dictionary(uniqueKeysWithValues: all.map { ($0.id, (newest[$0.id]!.1, $0.state == .working)) })
        return all
    }

    /// Whether this wait is too young to count. What stood there at the first look, and what a hook told of, has stood long enough.
    private func isYoung(_ id: String, waits: Bool, _ now: Date) -> Bool {
        guard waits else { bare[id] = nil; return false }
        let from = called.contains(id) || !hasRead ? .distantPast : min(bare[id] ?? now, now), until = from + settles
        bare[id] = from
        guard now < until else { return false }
        settlesAt = min(settlesAt ?? until, until)
        return true
    }

    // MARK: requests

    /// The hook lives on after a yes in the chat, so that it waits says nothing by itself. A request is open while its chat
    /// waits, too, and no transcript has the result of the call. Found over at two looks in a row, a moment apart, it stays over: at
    /// one alone a file may just be missing, and several files can change in the same instant.
    private func look(at asked: Set<Asked>, _ now: Date, status: (String) -> String?) {
        // (Before its chat waited, the hook can be faster than the chat's own file.)
        let over = answered(asked).union(asked.filter { a in status(a.chatId) == nil || waited.contains(a) && status(a.chatId) != "waiting" })
        closed = asked.intersection(closed.union(over.filter { a in doubted[a].map { abs(now.timeIntervalSince($0)) >= settles } ?? false }))
        doubted = Dictionary(uniqueKeysWithValues: over.subtracting(closed).map { ($0, doubted[$0] ?? now) })
        open = asked.subtracting(over).subtracting(closed).filter { status($0.chatId) == "waiting" }
        waited = asked.intersection(waited.union(open))
    }

    /// Those whose call got its result since. Of several requests for the same call the older ones: as many are open as
    /// such calls have none yet.
    private func answered(_ asked: Set<Asked>) -> Set<Asked> {
        var out: Set<Asked> = []
        for same in Dictionary(grouping: asked, by: { [Data($0.chatId.utf8), Data($0.tool.utf8), $0.input] }).values {
            let line = same.sorted { $0.at < $1.at }, calls = transcripts[line[0].chatId].map { results(of: line[0], in: $0.path) } ?? []
            out.formUnion(line.prefix(max(0, line.count - calls.count { $0 == nil })).filter { a in calls.contains { $0 ?? .distantPast >= a.at } })
        }
        results = results.filter { key, _ in asked.contains { $0.id == key.id } }
        return out
    }

    /// When each call like this one got its result, nil for one that has none; as far back as the time of the request.
    private func results(of a: Asked, in path: String) -> [Date?] {
        guard let s = Stamp(path), Paths.isInside(home, path) else { return [] }
        let key = Place(id: a.id, path: path)
        if let known = results[key], known.0 == s { return known.1 }
        var window: Int64 = 4 << 20, out: [Date?] = []
        while true {
            let from = max(0, s.size - window)
            var isSame: [String: Bool] = [:], at: [String: Date] = [:], isBack = false
            _ = Transcript.lines(Files.bytes(path, from, s.size) ?? [], skipFirst: from > 0) { line in
                guard Transcript.has(line, "\"tool_use"), let r = (try? JSONSerialization.jsonObject(with: Data(line))) as? JSON else { return }
                let time = r.isoTime("timestamp") ?? .distantPast
                if time < a.at { isBack = true }
                for b in (r["message"] as? JSON)?["content"] as? [JSON] ?? [] {
                    if b.string("type") == "tool_use", let id = b.string("id") { isSame[id] = b.string("name") == a.tool && Asked.same(b["input"] as? JSON ?? [:]) == a.input }
                    if let id = b.string("tool_use_id") { at[id] = time }
                }
            }
            out = isSame.filter(\.value).keys.map { at[$0] }
            // One result can be larger than all that was read, and its call stands before it.
            if from == 0 || window >= 64 << 20 || isBack && !at.contains(where: { $1 >= a.at && isSame[$0] == nil }) { break }
            window *= 4
        }
        results[key] = (s, out)
        return out
    }

    /// A process number is used again after a restart, so the start has to fit too. Without one it is not known to be a chat.
    private func isSame(_ p: LiveProcess, _ j: JSON) -> Bool {
        guard let s = j.string("procStart").flatMap(Times.processStart) else { return false }
        return abs(p.started.timeIntervalSince1970 - Double(s)) < 3
    }

    /// Where a chat that begins in this folder has its file.
    private func usualPath(_ id: String, _ j: JSON) -> String? {
        j.string("cwd").map { home + "/.claude/projects/" + String($0.unicodeScalars.map { $0.isASCII && $0.properties.isAlphabetic || ("0"..."9").contains($0) ? Character($0) : "-" }) + "/\(id).jsonl" }
    }

    /// A chat that moved to a worktree mostly keeps its file in the first folder, so the one written last counts.
    private func transcriptPath(_ id: String) -> String? {
        let root = home + "/.claude/projects/"
        return Files.names(in: root).map { root + $0 + "/\(id).jsonl" }
            .compactMap { p in Stamp(p).map { (p, $0.modified) } }.filter { Paths.isInside(home, $0.0) }.max { $0.1 < $1.1 }?.0
    }

    /// Where a chat writes.
    func path(_ id: String) -> String? { transcripts[id]?.path }
    func last(_ id: String) -> String? { transcripts[id]?.reading.last?.text }
    func reading(_ id: String) -> Reading? { transcripts[id]?.reading }

    /// Changes when a file does that says something about a chat.
    func stamps() -> [Stamp?] {
        var out: [Stamp?] = []
        for name in Files.names(in: folder).sorted() where name.hasSuffix(".json") { out.append(Stamp(folder + "/" + name)) }
        files = out.count
        for (id, t) in transcripts.sorted(by: { $0.key < $1.key }) {
            out.append(Stamp(t.path))
            for n in Files.names(in: tasksFolder(id)).sorted() { out.append(Stamp(tasksFolder(id) + "/" + n)) }
        }
        for (_, j) in sessions.sorted(by: { $0.key < $1.key }) {
            if let job = j.string("jobId") { out.append(Stamp(jobPath(job))) }
            if let id = j.string("sessionId"), let t = transcripts[id], let usual = usualPath(id, j), usual != t.path { out.append(Stamp(usual)) }
        }
        return out
    }

    /// An id becomes part of a path, so it must not lead anywhere else.
    private static func isPlain(_ id: String) -> Bool { id.utf8.allSatisfy { $0 == 45 || $0 == 95 || $0 >= 48 && $0 <= 57 || $0 | 32 >= 97 && $0 | 32 <= 122 } }

    private func jobPath(_ job: String) -> String { home + "/.claude/jobs/\(Self.isPlain(job) ? job : "none")/state.json" }
    private func tasksFolder(_ id: String) -> String { home + "/.claude/tasks/" + id }

    // MARK: one chat

    private func chat(_ id: String, _ j: JSON, _ live: LiveProcess, _ config: Config, _ asked: Asked?, _ now: Date) -> (Date, Chat) {
        let t = transcripts[id], r = t?.reading
        let isBackground = j.string("kind") == "bg"
        let job = isBackground ? j.string("jobId").flatMap { Files.object(jobPath($0)) } : nil
        // Its own file says that the turn is over only when all Stop hooks are through, which can take seconds. The hook that called here said it
        // before, and the log has the end of this turn: that is enough. If another hook sends Claude on, the next record takes the end back.
        let isOver = j.string("status") == "busy" && r?.interrupted != true && stopped[id].map { s in
            guard let end = r?.turnEnd, let start = r?.turnStart, let busy = j.time("statusUpdatedAt") else { return false }
            return start <= end && busy <= end && end <= s.at
        } ?? false
        let its = isOver ? "idle" : j.string("status"), pending = r?.pending.filter { ($0.at ?? .distantPast) >= live.started - 5 } ?? []
        let question = r?.turnEnd == nil ? pending.last(where: \.isQuestion) : nil
        let isYoung = self.isYoung(id, waits: its == "waiting" || question != nil, now)
        let status = isYoung && its == "waiting" ? "busy" : its, asks = isYoung ? nil : question
        // One that was only moved into the background waits for its first words there, and its job says "working" all the time. It was never given
        // anything to do, unlike one that is blocked on a question. (Claude Code 2.1.358)
        let isMoved = status == "idle" && job.map { b in
            b.string("state") == "working" && b.string("tempo") == "blocked" && b.string("needs")?.isEmpty == false && b["needsAsk"] as? JSON == nil
                && (b.string("intent") ?? "").isEmpty && (b.string("output") ?? "").isEmpty && b["output"] as? JSON == nil && ((b["inFlight"] as? JSON)?.number("tasks") ?? 0) == 0
        } ?? false
        let jobState = isMoved ? nil : job?.string("state")
        let active = status == "busy" || status == "waiting"
        // What the Stop hook heard holds until the next turn.
        let told = stopped[id].flatMap { s in !active && s.at >= max(r?.turnStart ?? .distantPast, live.started - 5) ? s : nil }
        let running = count(t, live, pending, told, now)

        // What it said last in the turn that is over, on a line for the user; what a background chat asks stands in its job, too, whatever
        // state that has. A question mark in a text is no question.
        let hasEnded = !active && r?.turnEnd != nil && r?.interrupted != true
        let mark = hasEnded ? r?.last.flatMap { l in l.at ?? .distantPast >= r?.turnStart ?? .distantPast ? Text.marked(l.text).last : nil } : nil
        let ask = !active && r?.interrupted != true ? job?["needsAsk"] as? JSON : nil
        let wants = ask != nil || mark?.mark == "needs input"
        let what = ask?.string("text").flatMap { $0.isEmpty ? nil : $0 } ?? (wants ? mark.flatMap { $0.mark == "needs input" ? $0.text : nil } : nil)

        // Claude Code counts what a background chat still runs.
        let nothingRuns = running.any == false || jobState == "done" && (job?["inFlight"] as? JSON)?.number("tasks") == 0 && running.any == nil || isMoved && running.any != true

        let state: Chat.Status
        if status == "waiting" || asks != nil { state = .needsYou }
        else if status == "busy" { state = .working }
        // Whatever of it still runs, nobody goes on.
        else if status == "idle", r?.finished?.isError == true, r?.last?.id == r?.finished?.id { state = .needsYou }
        else if jobState == "blocked" || jobState == "failed" || wants { state = .needsYou }
        // One that was only moved into the background waits for its first words, whatever its job says.
        else if running.any == true || jobState == "working" && job?.string("detail")?.lowercased().hasPrefix("idle") != true { state = .working }
        else if status == "idle" || status == nil && jobState != nil {
            // Done is only what is known to be over.
            if !nothingRuns || told?.wakes?.contains(false) == true { state = .unknown }
            else { state = r?.turnEnd != nil && r?.interrupted != true || jobState == "done" ? .done : .idle }
        } else { state = .unknown }

        // A running turn has no end, whatever the last record looked like.
        let turn = Turn(startedBy: r?.turnStarter, startedAt: r?.turnStart, endedAt: active ? nil : r?.turnEnd, seconds: active ? nil : r.flatMap { r in
            r.turnSeconds ?? r.turnStart.flatMap { a in r.turnEnd.map { max(0, Int($0.timeIntervalSince(a))) } }
        })
        let changed = j.time("statusUpdatedAt")
        var since: Date?
        switch state {
        case .working: since = ([turn.startedAt].compactMap { active ? $0 : nil } + (r?.tasks.values.map(\.at).filter { $0 >= live.started - 5 } ?? [])).min() ?? changed
        case .needsYou: since = asked?.at ?? asks?.at ?? turn.endedAt ?? changed
        case .done, .idle, .unknown: since = turn.endedAt ?? changed
        }
        let isOld = since.map { now.timeIntervalSince($0) > Double(config.idleAfterMinutes) * 60 } ?? false

        let last = r?.last.map { message($0, of: id) }

        let host = j.string("hostSessionId")
        let entry = j.string("entrypoint")
        let place: Chat.Place? = isBackground ? .background : entry == "claude-desktop" ? .claudeApp : entry == "cli" ? .terminal : nil
        let user = r?.human.map(message) ?? r?.lastPrompt.map { message(Reading.Said(text: $0)) }
        var need = state == .needsYou ? asked?.need ?? need(j, job, asks, r, what) : nil
        // Without its number there is nothing to answer it with.
        if isBackground { need?.request = nil }
        let links = host.map(Links.chat(hostSessionId:)) ?? []
        let c = Chat(
            id: id, name: j.string("name") ?? r?.title, folder: j.string("cwd"), runsIn: place, state: state == .done && isOld ? .idle : state, since: since, turn: turn,
            step: state == .working ? step(id, job, pending, since, r) : nil, lastMessage: last, userMessage: user, running: running,
            needs: need,
            opens: isMoved && need == nil ? Opens(now: false, because: "it was only moved into the background", at: turn.endedAt) : opens(state, need, since, isOld, active, running, told, r, mark?.mark),
            openURL: links.first ?? j.string("bridgeSessionId").flatMap(Links.chat(bridgeSessionId:)) ?? (config.resumeLinks && !isBackground ? Links.resume(id) : nil), otherURL: links.last, hostSessionId: host, jobId: isBackground ? j.string("jobId") : nil,
            tty: place == .terminal ? live.tty : nil, pid: Int(live.pid))
        return (j.time("startedAt") ?? live.started, c)
    }

    /// The user's ruling of 2026-12-25 on what opens the notch by itself.
    private func opens(_ state: Chat.Status, _ need: Need?, _ since: Date?, _ isOld: Bool, _ active: Bool, _ running: Running, _ told: Stopped?, _ r: Reading?, _ mark: String?) -> Opens {
        if let need { return Opens(now: true, because: need.kind == .permission ? "it asks for permission" : need.kind == .error ? "it stopped with an error" : "it asks you", at: since) }
        guard let r, r.turnStart != nil else { return Opens(now: false, because: "nothing is known of its last turn", at: nil) }
        guard !active, let end = r.turnEnd else { return Opens(now: false, because: "it is at work", at: nil) }
        if r.interrupted { return Opens(now: false, because: "you stopped it", at: end) }
        if isOld { return Opens(now: false, because: "it ended long ago", at: end) }
        if let mark { return Opens(now: true, because: "it says \"\(mark):\"", at: end) }
        // An answer in between is no news: agents come back, and then it says more. A shell that is left, such as a server, may never end.
        if (running.agents ?? 0) + (running.workflows ?? 0) > 0 { return Opens(now: false, because: "its agents are still at work", at: end) }
        if told?.wakes?.contains(false) == true { return Opens(now: false, because: "it goes on by itself later", at: end) }
        if r.turnStarter == .user { return Opens(now: true, because: "your turn is finished" + (state == .done ? "" : state == .working ? "; something of it still runs" : "; perhaps something still runs"), at: end) }
        // A timer or another chat comes again and again, but not once no timer is left; an agent that comes back last ends the work.
        if state == .done, r.turnStarter != .timer || told?.wakes?.isEmpty == true, r.turnStarter != .chat { return Opens(now: true, because: "all of its work is finished", at: end) }
        return Opens(now: false, because: "you did not ask, and it tells no result", at: end)
    }

    /// Read again at every change of any chat, and this one's last words mostly are the same.
    private func message(_ s: Reading.Said, of chat: String) -> Message {
        if let old = said[chat], old.0.text == s.text, old.0.at == s.at, old.0.isError == s.isError { return old.1 }
        let m = message(s)
        said[chat] = (s, m)
        return m
    }
    private func message(_ s: Reading.Said) -> Message {
        let limit = 20_000
        let text = String(s.text.prefix(limit))
        return Message(text: text, preview: Text.preview(text), at: s.at, cut: text.utf8.count < s.text.utf8.count, isError: s.isError)
    }

    private func count(_ t: Transcript?, _ live: LiveProcess, _ pending: [Reading.Tool], _ told: Stopped?, _ now: Date) -> Running {
        guard let t else { return Running() }
        let r = t.reading
        if let told, let tasks = told.tasks {
            let left = tasks.filter { r.ended[$0.key] ?? .distantPast < told.at && !isOver($0.key, t) }.values
            func n(_ kinds: String...) -> Int { left.count { kinds.contains($0) } }
            let agents = n("subagent", "teammate", "cloud session"), workflows = n("workflow"), monitors = n("monitor")
            return Running(agents: agents, workflows: workflows, shells: left.count - agents - workflows - monitors, monitors: monitors)
        }
        // What an earlier process started ended with it.
        let mine = r.tasks.values.filter { $0.at >= live.started - 5 }
        func n(_ k: Reading.Kind) -> Int { mine.count { $0.kind == k } }
        var out = Running(agents: nil, workflows: nil, shells: nil, monitors: t.knowsMonitors(live.started) ? n(.monitor) : nil)
        if t.knowsAgents(live.started) {
            let older = r.older.flatMap { $0.at >= live.started ? $0 : nil }
            let direct = pending.count { $0.name == "Agent" || $0.name == "Task" }
            // Nine of ten that wait come back within an hour (209 seen on Dec 25, 2026); some never do. Their own file knows first.
            let waiting = r.waiting.count { id, at in at >= live.started - 5 && now.timeIntervalSince(at) < 3600 && !isOver(id, t) }
            out.agents = n(.agent) + waiting + direct + (older?.agents ?? 0)
            out.workflows = n(.workflow) + (older?.workflows ?? 0)
        }
        // A command from before the part that was read is still a child process of the chat, with the
        // name of the user's shell. Commands that agents run are too, so newer ones do not count.
        let before = t.isWhole ? .distantPast : r.firstTime ?? .distantPast
        if let children = live.children() {
            let old = children.count { $0.name == LiveProcess.shell && $0.started < before }
            out.shells = n(.shell) + old
        } else if t.isWhole || before <= live.started { out.shells = n(.shell) }
        return out
    }

    /// What Claude Code notes beside the log of an agent.
    private func isOver(_ agent: String, _ t: Transcript) -> Bool {
        guard Self.isPlain(agent), let meta = Files.object(t.path.dropLast(6) + "/subagents/agent-\(agent).meta.json") else { return false }
        return meta.bool("finished") == true || meta.bool("stoppedByUser") == true
    }

    // MARK: step and need

    private func step(_ id: String, _ job: JSON?, _ pending: [Reading.Tool], _ since: Date?, _ r: Reading?) -> Step? {
        let tool = pending.last.map(Self.words)
        let tasks = Files.names(in: tasksFolder(id)).filter { $0.hasSuffix(".json") }
            .compactMap { Files.object(tasksFolder(id) + "/" + $0) }.filter { $0.string("status") == "in_progress" }
        if let t = tasks.first, let text = t.string("activeForm") ?? t.string("subject") { return Step(text: text, source: .task, tool: tool) }
        // Claude Code sums up a background chat in a few words. An old summary says nothing about now.
        if let job, job.string("state") == "working", let text = job.string("detail"), let at = job.isoTime("updatedAt"), at >= since ?? .distantPast {
            return Step(text: Text.cut(text, 160), source: .summary, tool: tool)
        }
        if let tool { return Step(text: tool, source: .tool, tool: tool) }
        // Between two calls: what Claude just said it does.
        guard let r, let last = r.last, let at = last.at, let start = r.turnStart, at >= start else { return nil }
        return Step(text: Text.preview(last.text, limit: 160), source: .message)
    }

    /// A tool call in a few words: its own description if it has one.
    static func words(_ t: Reading.Tool) -> String {
        func file(_ verb: String) -> String { verb + " " + ((t.input.string("file_path") ?? t.input.string("notebook_path") ?? "a file") as NSString).lastPathComponent }
        let text: String
        switch t.name {
        case "Read": text = file("Reading")
        case "Edit", "NotebookEdit": text = file("Editing")
        case "Write": text = file("Writing")
        case "Grep", "Glob": text = "Searching for " + (t.input.string("pattern") ?? "text")
        case "WebSearch": text = "Searching the web for " + (t.input.string("query") ?? "something")
        case "WebFetch": text = "Reading " + (t.input.string("url").flatMap { URL(string: $0)?.host() } ?? "a web page")
        case "Skill": text = "Using the skill " + (t.input.string("skill") ?? "")
        default:
            text = t.input.string("description") ?? t.input.string("command")
                ?? (t.name.hasPrefix("mcp__") ? t.name.dropFirst(5).replacingOccurrences(of: "__", with: ": ") : t.name)
        }
        return Text.cut(text.split(whereSeparator: \.isNewline).first.map(String.init) ?? t.name, 160)
    }

    /// What a call asks by itself; nil for one that does something.
    static func need(_ tool: String, _ input: JSON) -> Need? {
        if tool == "ExitPlanMode" { return Need(kind: .plan, text: input.string("plan"), tool: tool) }
        guard tool == "AskUserQuestion" else { return nil }
        let questions = (input["questions"] as? [JSON] ?? []).compactMap { q -> Question? in
            guard let text = q.string("question") else { return nil }
            let options = (q["options"] as? [JSON] ?? []).compactMap { o in
                o.string("label").map { Question.Option(label: $0, description: o.string("description")) }
            }
            return Question(text: text, header: q.string("header"), severalAnswers: q.bool("multiSelect") ?? false, options: options)
        }
        return Need(kind: .question, text: questions.first?.text, questions: questions)
    }

    private func need(_ j: JSON, _ job: JSON?, _ asks: Reading.Tool?, _ r: Reading?, _ what: String?) -> Need {
        if let asks, let need = Self.need(asks.name, asks.input) { return need }
        if j.string("status") == "waiting" {
            let why = j.string("waitingFor")
            guard let why, ["permission prompt", "sandbox request", "worker request"].contains(why) else {
                return Need(kind: why == "input needed" ? .question : .other, text: why)
            }
            // For what, no file says for certain: only the hook does.
            return Need(kind: .permission, text: "asks for permission")
        }
        if job?.string("state") == "failed" || r?.finished?.isError == true {
            return Need(kind: .error, text: r?.finished?.isError == true ? r?.finished.map { Text.preview($0.text) } : job?.string("detail"))
        }
        return Need(kind: .question, text: what ?? job?.string("needs") ?? job?.string("detail"))
    }
}
