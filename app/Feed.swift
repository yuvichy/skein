import Foundation
import HubCore

/// From the state of the core to what the main page is drawn from. The only file of the page that knows the core.
@MainActor struct Feed {
    var input: PageInput
    /// What Return and a click do, by the key of the place.
    var stops: [String: Stop] = [:]
    private let gone: Set<String>

    static let open = "claude"
    nonisolated static func chat(_ id: String) -> String { "c:\(id):t" }
    /// The bundle of a chat, and each row of one that is spread.
    nonisolated static func swarm(_ id: String) -> String { "w:\(id)" }
    /// Pointing at the bar of its memory says how much the chat holds; a click does what it does on the chat.
    nonisolated static func gauge(_ id: String) -> String { "g:\(id)" }

    /// `acts`: the steps of every chat by its id, and of its agents by "chat.agent" (`Feed.acts`). `gone`: files that are not there any more (`Sights`). `isNew`: the user has not seen it yet.
    init(_ s: HubState, _ acts: [String: [PageInput.Act]], _ clock: Clock, gone: Set<String> = [], isNew: (Reply) -> Bool) {
        self.gone = gone
        input = PageInput(now: clock.now.timeIntervalSince1970, limit: Self.limit(s, clock))
        stops[Self.open] = Stop(key: Self.open, item: Self.open, says: "", act: .open("claude://"))
        stops[Self.chat(Swarm.id)] = Stop(key: Self.chat(Swarm.id), item: "c:" + Swarm.id, says: "", act: .spread(Swarm.id))

        let earlier = Self.earlier(s), told = Self.told(s, isNew: isNew)
        for t in told.prefix(12) {
            // By its chat: what that says next stands in the same row.
            let key = "s:" + t.chat, hold = t.url.map(Act.open)
            input.said.append(.init(id: key, name: t.name, words: t.words, at: t.at.timeIntervalSince1970, isNew: t.isNew, key: key, opens: t.url != nil))
            stops[key] = Stop(key: key, item: "c:" + t.chat, says: "", act: .read(t.chat), hold: hold)
            if let hold { stops[Aside.open(key)] = Stop(key: Aside.open(key), item: "c:" + t.chat, says: "", act: hold, isAside: true) }
        }
        let seen = Set(Aside(input, bar: nil).spots.map(\.key)), known = Set(told.filter { seen.contains("s:" + $0.chat) }.map(\.chat))

        var quiet: [Quiet] = []
        // Of those that need the user the one that waits the longest comes first.
        let needs = s.chats.filter { $0.state == .needsYou }.sorted { ($0.since ?? .distantFuture, $0.id) < ($1.since ?? .distantFuture, $1.id) }
        for c in needs + s.chats.filter({ $0.state != .needsYou }) {
            // One whose log cannot be read, or that may go on by itself, stands among the quiet ones, and only what is known of it.
            let isDone = c.state != .working && c.state != .needsYou, end = c.turn.endedAt ?? (Self.isQuiet(c) ? c.since : nil)
            var line = PageInput.Chat(id: c.id, name: Words.name(c), isDone: isDone, waits: c.state == .needsYou)
            if !isDone || end != nil, let from = c.turn.startedAt?.timeIntervalSince1970 {
                line.rounds = [.init(from: from, to: isDone ? end?.timeIntervalSince1970 : nil)]
                line.rhythm.writes = c.state == .working ? [.init(from: from, to: nil)] : []
            }
            line.acts = (acts[c.id] ?? []).filter { $0.kind != .ask }
            line.since = line.waits ? c.since?.timeIntervalSince1970 : acts[c.id]?.filter { $0.kind == .ask }.compactMap(\.to).max()
            if line.waits { line.ago = c.since.map { Earlier.ago($0, now: clock.now) } }
            if let n = c.needs, line.waits { (line.wants, line.command) = (n.questions.first?.text ?? n.text ?? (n.kind == .error ? "stopped with an error" : nil), n.command) }
            if c.state == .working { line.step = c.step.flatMap { Self.tells($0.text) }.map { .init(words: $0, since: nil) } }
            if let w = c.work { work(w, acts, of: c, into: &line) }
            // While it waited for the user it did not work, and what had to be allowed ran only from then on.
            Self.pause(&line, acts[c.id] ?? [])
            stops[Self.chat(c.id)] = Stop(key: Self.chat(c.id), item: "c:" + c.id, says: "", act: .spread(c.id), hold: c.openURL.map(Act.open))
            if line.whole != nil { stops[Self.gauge(c.id)] = Stop(key: Self.gauge(c.id), item: "c:" + c.id, says: "", act: .spread(c.id), hold: c.openURL.map(Act.open)) }
            if !isDone { stops[Self.swarm(c.id)] = Stop(key: Self.swarm(c.id), item: "c:" + c.id, says: "", act: .spread(Swarm.of(c.id)), hold: c.openURL.map(Act.open)) }
            guard isDone else { input.chats.append(line); continue }
            // What it said stands on the left, and only once: then the right says what it was for.
            line.said = known.contains(c.id) ? Self.about(c.userMessage?.preview, c.work?.results ?? [], line) : c.lastMessage?.preview
            line.said = line.said.flatMap(Self.tells)
            line.ago = end.map { Earlier.ago($0, now: clock.now) }
            quiet.append((line, end ?? c.since ?? clock.now, end == nil ? nil : line.rounds.reduce(0) { $0 + max(0, ($1.to ?? $1.from) - $1.from) }))
        }
        for e in earlier {
            var line = PageInput.Chat(id: e.id, name: e.name, isDone: true)
            // Not counted yet: of its line only the end is known.
            let at = e.at.timeIntervalSince1970
            line.rounds = e.rounds.isEmpty ? [.init(from: at - 1, to: at)] : e.rounds.map { .init(from: $0.from.timeIntervalSince1970, to: $0.to?.timeIntervalSince1970 ?? at) }
            line.commits = e.commits.map { $0.at.timeIntervalSince1970 }.sorted()
            marks(e.results, of: e.id, e.openURL, into: &line)
            line.said = known.contains(e.id) ? Self.about(e.about, e.results, line) : e.reply?.line ?? e.about
            line.ago = Earlier.ago(e.at, now: clock.now)
            stops[Self.chat(e.id)] = Stop(key: Self.chat(e.id), item: "c:" + e.id, says: "", act: .spread(e.id), hold: e.openURL.map(Act.open))
            quiet.append((line, e.at, e.seconds.map(Double.init)))
        }
        input.chats += Self.sorted(quiet)
        input.done = Self.done(s, clock)
        input.broken = Words.broken(s)
        // `earlier` is nil until somebody looked: then nobody knows yet.
        if s.earlier != nil, input.chats.isEmpty, input.said.isEmpty { input.nothing = "Nothing yet. Your next chat shows up here." }
    }

    /// What each chat said last, the newest first.
    struct Told { var id: String, chat: String, name: String, line: String, text: String, spans: [HubCore.Span], isCut: Bool, at: Date, isNew = false, url: String?
        /// Its opening, and on to the end of that paragraph: there is room for a line, also after a short first sentence.
        var words: String {
            let its = line.hasSuffix("…") ? String(line.dropLast()) : line
            return its.isEmpty ? line : text.prefix(8000).split(whereSeparator: \.isNewline).first { $0.hasPrefix(its) }.map { String($0.prefix(400)) } ?? line
        }
    }
    static func told(_ s: HubState, isNew: (Reply) -> Bool) -> [Told] {
        // What it asks stands at the right.
        func one(_ r: Reply, _ name: String, _ url: String?, isNew: Bool = false) -> Told { Told(id: r.id, chat: r.chatId, name: name, line: r.kind == .question ? Hub.opening(r.text) : r.line, text: r.text, spans: r.spans, isCut: r.cut, at: r.at, isNew: isNew, url: url) }
        var out = s.inbox.replies.filter { !$0.text.isEmpty && $0.kind != .permission }.map { r in
            let c = s.chats.first { $0.id == r.chatId }
            return one(r, c.map(Words.name) ?? r.name ?? "A chat", c?.openURL ?? r.openURL, isNew: isNew(r))
        }
        for c in s.chats where Self.isQuiet(c) {
            guard let words = c.lastMessage, !words.text.isEmpty else { continue }
            let t = Styled(words.text)
            out.append(Told(id: c.id, chat: c.id, name: Words.name(c), line: Hub.opening(words.text), text: t.text, spans: t.spans, isCut: t.cut, at: words.at ?? c.since ?? .distantPast, url: c.openURL))
        }
        // Then those that are over. The inbox keeps some of them for a while.
        for e in earlier(s) { if let r = e.reply, !r.text.isEmpty { out.append(one(r, e.name, e.openURL ?? r.openURL)) } }
        // A chat stands there once: what the inbox has of it comes first, of that the newest.
        var chats: Set<String> = []
        let first = out.enumerated().sorted { ($0.element.at, $1.offset) > ($1.element.at, $0.offset) }.map(\.element)
        return first.filter { chats.insert($0.chat).inserted }
    }
    private static func earlier(_ s: HubState) -> [Earlier] { (s.earlier ?? []).filter { e in !s.chats.contains { $0.id == e.id } } }

    /// "Open Claude" leads to the chat that is spread out.
    mutating func leads(to chat: String?) {
        if let open = chat.flatMap({ stops[Self.chat($0)]?.hold }) { stops[Self.open]?.act = open }
    }

    /// While it was asked it did not work. A long chat has hundreds of questions, and on the main actor every `??` in here would first ask Swift where it runs.
    private nonisolated static func pause(_ line: inout PageInput.Chat, _ acts: [PageInput.Act]) {
        for ask in acts where ask.kind == .ask {
            guard let to = ask.to else { continue }
            for i in line.rounds.indices.reversed() {
                let r = line.rounds[i]
                guard r.from <= ask.from, to < r.to ?? .infinity else { continue }
                line.rounds.replaceSubrange(i ... i, with: (r.from < ask.from ? [.init(from: r.from, to: ask.from)] : []) + [.init(from: to, to: r.to)])
            }
            for i in line.acts.indices where line.acts[i].from <= to && line.acts[i].to ?? .infinity > to { line.acts[i].from = to }
        }
    }

    // MARK: quiet chats

    private nonisolated static func isQuiet(_ c: Chat) -> Bool { c.state == .done || c.state == .idle }
    /// How many of the quiet chats came to their end today. The closed line says the same number.
    static func done(_ s: HubState, _ clock: Clock) -> Int {
        var day = Calendar(identifier: .gregorian)
        day.timeZone = clock.zone
        let open = s.chats.filter { isQuiet($0) }.compactMap { $0.turn.endedAt ?? $0.since }, over = (s.earlier ?? []).filter { e in !s.chats.contains { $0.id == e.id } }.map(\.at)
        return (open + over).filter { day.isDate($0, inSameDayAs: clock.now) }.count
    }

    /// nil for what Claude Code says about itself, which tells nobody what a chat does.
    nonisolated static func tells(_ words: String) -> String? {
        // Of a command that only goes to its folder first, what comes behind that.
        if words.hasPrefix("cd ") || words == "cd" {
            guard let r = words.range(of: "&&") ?? words.range(of: ";") else { return nil }
            return tells(words[r.upperBound...].trimmingCharacters(in: .whitespaces))
        }
        if words.isEmpty { return nil }
        let w = words.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .…"))
        return ["bypass permissions", "accept edits", "plan mode"].contains { w.hasPrefix($0) && w.count < $0.count + 6 } || w.hasPrefix("idle") && w.contains("send a prompt") ? nil : words
    }
    /// What it was for: the user's last words to it, else what came of it.
    static func about(_ asked: String?, _ results: [Outcome], _ line: PageInput.Chat) -> String? {
        if let asked, asked.contains(where: \.isLetter) { return asked }
        let n = Set(results.flatMap(\.paths)).count
        let all = [n > 0 ? Lines.count(n, "file") : nil, line.commits.isEmpty ? nil : Lines.count(line.commits.count, "commit")].compactMap { $0 }
        return all.isEmpty ? nil : all.joined(separator: ", ")
    }

    /// `took`: nil as long as it is not counted.
    typealias Quiet = (line: PageInput.Chat, end: Date, took: Double?)
    /// The newest first. Two that say the same time are equally recent: then the one with more work, as `Earlier.order` has it for those that are over.
    static func sorted(_ all: [Quiet]) -> [PageInput.Chat] {
        var out = all.sorted { ($0.end, $0.line.id) > ($1.end, $1.line.id) }
        for places in Dictionary(grouping: out.indices.filter { out[$0].took != nil }, by: { out[$0].line.ago }).values {
            for (i, q) in zip(places, places.map { out[$0] }.sorted { $0.took! > $1.took! }) { out[i] = q }
        }
        return out.map(\.line)
    }

    // MARK: the limit

    private static func limit(_ s: HubState, _ clock: Clock) -> PageInput.Limit? {
        func when(_ d: Date) -> String {
            let f = DateFormatter(), day = 86400.0
            (f.locale, f.timeZone) = (Locale(identifier: "en_US_POSIX"), clock.zone)
            f.dateFormat = d.timeIntervalSince(clock.now) < day ? "h a" : d.timeIntervalSince(clock.now) < 6 * day ? "EEEE" : "MMM d"
            return f.string(from: d)
        }
        if let first = s.runsOutFirst, let l = s.accounts.first(where: { $0.id == first.account })?.limits?.first(where: { $0.id == first.limit }) {
            let then = l.usedPercent ?? 0 >= 100 ? l.resetsAt.map { "back \(when($0))" } : first.at.map { "gone by \(when($0))" }
            return .init(name: Words.called(l), used: l.usedPercent, then: then)
        }
        let u = s.usage
        return u.week.map { w in
            .init(name: "Week", used: w.usedPercent, then: (w.usedPercent ?? 0) >= 100 ? "back \(when(w.resetsAt))" : (u.pace ?? u.recentPace)?.usedUpAt.map { "gone by \(when($0))" })
        }
    }
}

// What `Hub.isOpen` adds to a chat.
extension Feed {
    /// For whoever reads the records, with `Hub.isOpen` and right after `read`: the steps of the last half hour, and all questions to the user.
    /// `answered`: from when to when a chat needed the user, as `Watch` saw it; no record says when something was allowed.
    nonisolated static func acts(_ hub: Hub, _ s: HubState, answered: [String: [PageInput.Span]] = [:]) -> [String: [PageInput.Act]] {
        // Cut every five minutes and not at every look, or something would change all the time.
        let since = ((s.generatedAt.timeIntervalSince1970 - 1800) / 300).rounded(.down) * 300
        func its(_ c: Chat, _ agent: String?) -> [PageInput.Act] {
            let all = (hub.steps(chat: c.id, of: agent) ?? []).filter { $0.kind != .start }, told = agent == nil ? all.count - PageInput.Chat.mostSteps - 4 : .max
            // The newest ones of the chat itself have words, however long ago they were.
            return all.enumerated().compactMap { i, x in
                let from = x.at.timeIntervalSince1970, to = x.seconds.map { from + $0 }
                guard x.kind == .ask || i >= told || to ?? .infinity > since else { return nil }
                return .init(kind: x.kind == .write ? .write : x.kind == .run ? .run : x.kind == .ask ? .ask : .read, from: from, to: to, failed: x.failed, text: i >= told ? tells(x.text) : nil)
            }.sorted { $0.from < $1.from }
        }
        var out: [String: [PageInput.Act]] = [:]
        for c in s.chats { if let w = c.work {
            out[c.id] = its(c, nil) + (answered[c.id] ?? []).map { .init(kind: .ask, from: $0.from, to: $0.to) }
            for t in w.things where t.kind == .agent && (t.ended == nil || t.parent != nil) { out[c.id + "." + t.id] = its(c, t.id) }
        } }
        return out
    }

    /// The marks of what came of it.
    private mutating func marks(_ all: [Outcome], of id: String, _ link: String?, into line: inout PageInput.Chat) {
        for (i, r) in all.sorted(by: { $0.at < $1.at }).enumerated() {
            // A file in its usual app, a page in the browser; what was merged leads to the chat. Files that are gone lead nowhere, and then the mark does not say that they do.
            let one = "\(Int(r.at.timeIntervalSince1970))-\(i)", key = "c:\(id):o\(one)", file = r.paths.map { URL(fileURLWithPath: $0) }.first { !gone.contains($0.path) }, url = r.paths.isEmpty ? r.link ?? link : file?.absoluteString
            stops[key] = url.map { Stop(key: key, item: "c:" + id, says: "", act: .open($0)) }
            line.results.append(.init(id: one, name: Self.called(r.kind, r.name, r.branch), at: r.at.timeIntervalSince1970, key: url == nil ? nil : key))
        }
    }

    /// In words that say what it means for the user, not what was typed: they know no "push" and no "pull request".
    static func called(_ kind: Outcome.Kind, _ name: String?, _ branch: String?) -> String {
        switch kind {
        case .files: name ?? "Shown to you"
        case .page: name ?? "Published"
        case .push: "Sent to GitHub"
        case .request: "Ready to look at on GitHub"
        case .merge, .accepted: "Accepted " + (branch.map { "into \($0)" } ?? "on GitHub")
        }
    }

    private mutating func work(_ w: Work, _ acts: [String: [PageInput.Act]], of c: Chat, into line: inout PageInput.Chat) {
        func time(_ d: Date) -> Double { d.timeIntervalSince1970 }
        func span(_ a: Date, _ b: Date?) -> PageInput.Span { .init(from: time(a), to: b.map(time)) }
        func writes(_ all: [Stretch]) -> PageInput.Rhythm { .init(writes: all.filter { $0.kind == .writing }.map { span($0.from, $0.to) }) }
        func step(_ p: Present?) -> PageInput.Step? { p.flatMap { p in p.text.flatMap(Self.tells).map { .init(words: $0, since: time(p.since)) } } }
        (line.memory, line.failed, line.rhythm) = (w.context, w.failing, writes(w.stretches))
        // Right after a summary nobody knows what it holds until the next answer.
        line.whole = w.context == nil ? nil : w.whole
        if !w.rounds.isEmpty { line.rounds = w.rounds.map { span($0.from, $0.to) } }
        line.commits = (w.commits + w.things.flatMap(\.commits)).map { time($0.at) }.sorted()
        marks(w.results + w.things.flatMap(\.results), of: c.id, c.openURL, into: &line)
        let runs = Set(w.things.filter { $0.kind == .run }.map(\.id))
        for t in w.things where t.parent.map({ !runs.contains($0) }) ?? true {
            guard let from = t.startedAt else { continue }
            var k = PageInput.Kid(id: t.id, kind: t.kind == .run ? .run : t.kind == .command ? .command : .agent, name: t.name ?? "", time: span(from, t.ended?.at))
            k.brought = t.brought
            (k.step, k.failed, k.rhythm, k.acts) = (step(t.step), t.kind == .run ? t.failed : t.failing, writes(t.stretches), acts[c.id + "." + t.id] ?? [])
            if t.kind == .run {
                k.phases = (t.queue ?? []).map { p in .init(name: p.name ?? "", done: p.done, all: p.waiting.map { p.done + p.running + $0 }, hasBegun: p.done + p.running > 0) }
                k.agents = w.things.filter { $0.parent == t.id }.compactMap { a in a.startedAt.map { .init(id: a.id, time: span($0, a.ended?.at), rhythm: writes(a.stretches), acts: acts[c.id + "." + a.id] ?? [], after: nil, phase: a.phase, step: step(a.step)) } }
            }
            line.kids.append(k)
        }
        // How long a tool has been running; while the chat waits for what it started, that says nothing.
        if let l = w.stretches.last, l.kind == .waiting, l.to == nil, !line.kids.contains(where: { $0.time.to == nil }) { line.step?.since = time(l.from) }
    }
}
