import Foundation

// Everything the interface needs, as docs/state.md describes it. What is not known is nil here and
// `null` in the JSON, never a guess.

/// A value that may be unknown. Swift leaves nil out of JSON by default; this writes `null`.
@propertyWrapper
public struct OrNull<T: Encodable & Equatable & Sendable>: Encodable, Equatable, Sendable {
    public var wrappedValue: T?
    public init(wrappedValue: T?) { self.wrappedValue = wrappedValue }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        if let v = wrappedValue { try c.encode(v) } else { try c.encodeNil() }
    }
}

public struct State: Encodable, Equatable, Sendable {
    public var schema = 1
    public var generatedAt: Date
    public var chats: [Chat]
    public var inbox = Inbox()
    /// The newest chats that are over, about 20, in the order of `Earlier.order`. nil: not looked yet, or another day was asked for.
    @OrNull public var earlier: [Earlier]? = nil
    public var usage: Usage
    /// Everybody this Mac knows of, those who are signed in first. The order changes only when somebody comes, goes, or signs in or out.
    public var accounts: [Account] = []
    /// The limit that runs out first, of any account; nil if no number is known.
    @OrNull public var runsOutFirst: First? = nil
    public struct First: Encodable, Equatable, Sendable {
        public var account: String, limit: String
        /// nil: as far as is known all of them last until their reset, and this is the one that is used the most.
        @OrNull public var at: Date?
    }
    public var ideas: IdeaList
    public var today: Day
    public var autopilot: Autopilot
    public var problems: [Problem]

    /// `addresses`: with the e-mail addresses of the accounts.
    public func json(pretty: Bool = false, addresses: Bool = false) -> Data {
        var me = self
        if !addresses { for i in me.accounts.indices { me.accounts[i].address = nil } }
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = pretty ? [.sortedKeys, .withoutEscapingSlashes, .prettyPrinted] : [.sortedKeys, .withoutEscapingSlashes]
        return Data(Links.hidden(in: String(decoding: (try? e.encode(me)) ?? Data(), as: UTF8.self)).utf8)
    }

    /// The same state, whenever it was read.
    public func same(as other: State?) -> Bool {
        guard var other else { return false }
        other.generatedAt = generatedAt
        return other == self
    }
}

public struct Problem: Encodable, Equatable, Sendable {
    public var source: String
    public var text: String
    public init(source: String, text: String) { (self.source, self.text) = (source, text) }
}

// MARK: chats

public struct Chat: Encodable, Equatable, Sendable {
    public enum Place: String, Encodable, Sendable { case claudeApp, terminal, background }
    public enum Status: String, Encodable, Sendable { case working, needsYou, done, idle, unknown }

    public var id: String
    @OrNull public var name: String?
    @OrNull public var folder: String?
    @OrNull public var runsIn: Place?
    /// `unknown`: nothing tells it, or the turn is over and it is not known whether something of the chat still runs.
    public var state: Status
    @OrNull public var since: Date?
    public var turn: Turn
    @OrNull public var step: Step?
    @OrNull public var lastMessage: Message?
    @OrNull public var userMessage: Message?
    public var running: Running
    @OrNull public var needs: Need?
    public var opens: Opens
    @OrNull public var openURL: String?
    /// The same chat by the older address, for a version of the app that only comes to the front with the first one.
    @OrNull public var otherURL: String? = nil
    @OrNull public var hostSessionId: String?
    @OrNull public var jobId: String?
    @OrNull public var tty: String?
    public var pid: Int
    /// `Account.id` of the one who began it; nil if the chat does not say.
    @OrNull public var account: String? = nil
    /// Agents that work now: its own, theirs, and those of workflow runs. nil without a log.
    @OrNull public var agentsAtWork: Int? = nil
    /// Only while `Hub.isOpen`.
    @OrNull public var work: Work? = nil
}

public struct Turn: Encodable, Equatable, Sendable {
    /// `agent`: an agent, workflow or command of the chat came back. `chat`: another chat wrote to it.
    public enum Starter: String, Encodable, Sendable { case user, timer, agent, chat, system }
    @OrNull public var startedBy: Starter?
    @OrNull public var startedAt: Date?
    /// nil while the turn goes on, or when its end is not known.
    @OrNull public var endedAt: Date?
    @OrNull public var seconds: Int?
}

public struct Step: Encodable, Equatable, Sendable {
    public enum Source: String, Encodable, Sendable { case task, summary, tool, message }
    public var text: String
    public var source: Source
    /// The tool call that runs right now, in words.
    @OrNull public var tool: String?
    public init(text: String, source: Source, tool: String? = nil) { (self.text, self.source, self._tool) = (text, source, OrNull(wrappedValue: tool)) }
}

public struct Message: Encodable, Equatable, Sendable {
    /// As written, so Claude's messages are Markdown.
    public var text: String
    /// One line without Markdown signs.
    public var preview: String
    @OrNull public var at: Date?
    public var cut = false
    public var isError = false
}

public struct Running: Encodable, Equatable, Sendable {
    @OrNull public var agents: Int?
    @OrNull public var workflows: Int?
    @OrNull public var shells: Int?
    @OrNull public var monitors: Int?

    var any: Bool? {
        let all = [agents, workflows, shells, monitors]
        return all.contains { ($0 ?? 0) > 0 } ? true : all.contains(nil) ? nil : false
    }
}

public struct Need: Encodable, Equatable, Sendable {
    public enum Kind: String, Encodable, Sendable { case permission, question, plan, error, other }
    public var kind: Kind
    @OrNull public var text: String?
    /// The tool, and the exact command, path or address it wants. This and the rest of a permission are only known from the hook.
    @OrNull public var tool: String?
    @OrNull public var command: String?
    @OrNull public var from: Source?
    public var questions: [Question] = []
    /// Everything the tool would get; what is no text as JSON.
    @OrNull public var input: [String: String]? = nil
    @OrNull public var leavesSandbox: Bool? = nil
    @OrNull public var folder: String? = nil
    /// `Asked.id` of the request this is about.
    @OrNull public var request: String? = nil
    public init(kind: Kind, text: String?, tool: String? = nil, command: String? = nil, from: Source? = nil, questions: [Question] = []) {
        (self.kind, _text, _tool, _command, _from, self.questions) = (kind, OrNull(wrappedValue: text), OrNull(wrappedValue: tool), OrNull(wrappedValue: command), OrNull(wrappedValue: from), questions)
    }
    public enum Source: String, Encodable, Sendable { case hook }
}

/// Whether the notch opens by itself for the chat as it is now. `at` stays the same as long as it is about the same
/// thing, so that it opens once.
public struct Opens: Encodable, Equatable, Sendable {
    public var now: Bool
    public var because: String
    @OrNull public var at: Date?
    public init(now: Bool, because: String, at: Date?) { (self.now, self.because, self._at) = (now, because, OrNull(wrappedValue: at)) }
}

public struct Question: Encodable, Equatable, Sendable {
    public struct Option: Encodable, Equatable, Sendable {
        public var label: String
        @OrNull public var description: String?
    }
    public var text: String
    @OrNull public var header: String?
    public var severalAnswers: Bool
    public var options: [Option]
}

// MARK: accounts

/// `known`: seen a moment ago. `old`: seen a while ago, so show when. `startsAnew`: its reset has passed since, so there is no
/// number, and that is not 0. `notKnown`: never seen.
public enum Known: String, Encodable, Sendable { case known, old, startsAnew, notKnown }

/// An account of a tool. Only `id` and `tool` are certain.
public struct Account: Encodable, Equatable, Sendable {
    public var id: String
    /// "claude" or "codex".
    public var tool: String
    /// Of its workspace.
    @OrNull public var name: String?
    @OrNull public var plan: String?
    /// The e-mail address, to tell two accounts apart. It is private: `State.json` leaves it out if not asked for it.
    @OrNull public var address: String?
    public var signedIn: Bool
    /// The login folders where it is signed in.
    public var places: [String]
    /// The last chat or reading.
    @OrNull public var usedAt: Date?
    /// Of the limit that is known best.
    public var state: Known
    /// nil: not known. Empty: it has none.
    @OrNull public var limits: [Limit]?
}

public struct Limit: Encodable, Equatable, Sendable {
    public var id: String
    /// "5h", "Weekly", or what it is for, such as the name of a model.
    public var name: String
    /// What it is for, in the tool's own words; nil if it is for everything.
    @OrNull public var scope: String?
    /// In seconds.
    @OrNull public var length: Int?
    public var state: Known
    /// nil if it starts anew. Can be over 100.
    @OrNull public var usedPercent: Double?
    @OrNull public var resetsAt: Date?
    public var seenAt: Date
    /// Since it began or was given back; nil if that says too little yet.
    @OrNull public var pace: Usage.Pace?
    /// Over the last hours; nil if they say too little.
    @OrNull public var recentPace: Usage.Pace?
}

// MARK: the work of a chat

/// What a chat does and started, from the logs alone.
public struct Work: Encodable, Equatable, Sendable {
    /// Tokens in its memory at the last answer; nil before the first one, and after it was packed together until the next.
    @OrNull public var context: Int?
    /// How many tokens it can hold before Claude Code summarizes it; never less than `context`. nil: not known, so no share of it either.
    @OrNull public var whole: Int? = nil
    /// How many of its newest steps failed in a row, if three or more; the next that works ends it.
    @OrNull public var failing: Int?
    /// Since `Hub.reach`. Between two of them it rests: its turn is over.
    public var stretches: [Stretch]
    /// All its turns.
    public var rounds: [Round]
    /// All it made itself; those of its agents stand with them.
    public var commits: [Commit]
    /// What the user can look at, and what went in; empty if nothing is recognised.
    public var results: [Outcome]
    /// What runs, and what ended within `Hub.reach`, by its start.
    public var things: [Thing]
}

public struct Stretch: Encodable, Equatable, Sendable {
    /// `waiting`: for a tool.
    public enum Kind: String, Encodable, Sendable { case writing, waiting }
    public var kind: Kind
    public var from: Date
    /// nil: it goes on.
    @OrNull public var to: Date?
}

public struct Round: Encodable, Equatable, Sendable {
    public var from: Date
    @OrNull public var to: Date? = nil
}

public struct Commit: Encodable, Equatable, Sendable {
    public var at: Date
    /// The first line of its message, if the command held it.
    @OrNull public var text: String?
}

/// Something that came of the work.
public struct Outcome: Encodable, Equatable, Sendable {
    /// `files`: shown to the user. `page`: published. `push`, `merge`: into dev, main or master. `request`, `accepted`: a pull
    /// request opened, and merged.
    public enum Kind: String, Encodable, Sendable { case files, page, push, merge, request, accepted }
    public var at: Date
    public var kind: Kind
    /// In Claude's own words.
    @OrNull public var name: String?
    /// Where to open it: the files, or the address. A push has neither.
    public var paths: [String] = []
    @OrNull public var link: String? = nil
    @OrNull public var branch: String? = nil
    public init(at: Date, kind: Kind, name: String?, paths: [String] = [], link: String? = nil, branch: String? = nil) {
        (self.at, self.kind, self._name, self.paths, self._link, self._branch) = (at, kind, OrNull(wrappedValue: name), paths, OrNull(wrappedValue: link), OrNull(wrappedValue: branch))
    }
}

/// The step that runs, and since when. Without a text nothing was said yet.
public struct Present: Encodable, Equatable, Sendable {
    @OrNull public var text: String?
    public var since: Date
}

public struct Ended: Encodable, Equatable, Sendable {
    /// `gone`: the process that ran it is.
    public enum How: String, Encodable, Sendable { case finished, failed, stopped, gone }
    /// `mark`: Claude Code's own in the agent's file. `journal`, `record`: of the workflow run. `run`: the run around it
    /// ended. `note`: the chat was told. `restart`: the chat's process is younger.
    public enum Proof: String, Encodable, Sendable { case mark, journal, record, run, note, restart }
    public var at: Date
    public var how: How
    public var proof: Proof
}

/// One phase of a workflow run.
public struct Phase: Encodable, Equatable, Sendable {
    @OrNull public var name: String?
    public var done: Int
    public var running: Int
    /// nil while the run goes on: Claude Code writes down an agent only when it starts.
    @OrNull public var waiting: Int?
}

public struct Thing: Encodable, Equatable, Sendable {
    public enum Kind: String, Encodable, Sendable { case agent, run, command }
    public var id: String
    public var kind: Kind
    @OrNull public var name: String?
    @OrNull public var phase: String? = nil
    /// The id of the chat, agent or run it belongs to; nil if that is not known.
    @OrNull public var parent: String?
    @OrNull public var startedAt: Date?
    /// nil: nothing proves an end.
    @OrNull public var ended: Ended?
    /// Of an agent that came back by itself: how what it said last begins.
    @OrNull public var brought: String? = nil
    /// Of an agent at work.
    @OrNull public var step: Present? = nil
    @OrNull public var failing: Int? = nil
    public var stretches: [Stretch] = []
    public var commits: [Commit] = []
    public var results: [Outcome] = []
    /// Of a workflow run.
    @OrNull public var queue: [Phase]? = nil
    /// Its agents that ended so or fail now.
    @OrNull public var failed: Int? = nil
}

/// For the detailed timeline, `Hub.steps`.
public struct WorkStep: Encodable, Equatable, Sendable {
    public enum Kind: String, Encodable, Sendable { case read, write, run, web, start, ask, other }
    public var at: Date
    /// nil: it has no result yet.
    @OrNull public var seconds: Double? = nil
    public var kind: Kind
    public var text: String
    public var failed: Bool
}

// MARK: usage

public struct Usage: Encodable, Equatable, Sendable {
    @OrNull public var week: Window?
    /// nil if this plan has no such limit, or nothing is known of it.
    @OrNull public var fiveHours: Window?
    /// Over the whole week so far; nil with less than a day of it.
    @OrNull public var pace: Pace?
    /// Over the last hours; nil if they say too little.
    @OrNull public var recentPace: Pace?
    public init(week: Window? = nil, fiveHours: Window? = nil, pace: Pace? = nil, recentPace: Pace? = nil) {
        (_week, _fiveHours, _pace, _recentPace) = (.init(wrappedValue: week), .init(wrappedValue: fiveHours), .init(wrappedValue: pace), .init(wrappedValue: recentPace))
    }

    public struct Window: Encodable, Equatable, Sendable {
        /// nil once the window has been reset and nothing was seen since.
        @OrNull public var usedPercent: Double?
        public var resetsAt: Date
        public var observedAt: Date
    }
    public struct Pace: Encodable, Equatable, Sendable {
        public var percentPerDay: Double
        public var from: Date
        public var to: Date
        public var lastsUntilReset: Bool
        /// Only if that is before the reset.
        @OrNull public var usedUpAt: Date?
    }
}

// MARK: ideas

public struct IdeaList: Encodable, Equatable, Sendable {
    /// Of the file's exact content; nil if it cannot be read. Hand it back with a change.
    @OrNull public var revision: String?
    /// By readiness, then in the order of the file.
    public var items: [Idea]
    /// Why no idea is `next` and none says why it waits; nil if autopilot's own word is fresh.
    @OrNull public var nextUnknown: String?
    /// What the user said and what was not in the list ten minutes later. It is safe in the journal; the user decides.
    public var missing: [Missing]
    /// Old id to the present one, of ideas that got another title and text in the last hour at least.
    public var renamed: [String: String]
    public init(revision: String?, items: [Idea], nextUnknown: String? = nil, missing: [Missing] = [], renamed: [String: String] = [:]) {
        (_revision, self.items, _nextUnknown, self.missing, self.renamed) = (OrNull(wrappedValue: revision), items, OrNull(wrappedValue: nextUnknown), missing, renamed)
    }
}

public struct Missing: Encodable, Equatable, Sendable {
    /// Its number in the journal, for `QueueWriter.putBack(again:)` and `letGo`.
    public var n: Int
    /// "2026-12-25 05:13", local time.
    public var at: String
    /// The idea, and what the user said to it. A lost mark has no words.
    public var title: String
    @OrNull public var words: String?
    /// It was put back once and is gone again.
    public var again: Bool
}

public struct Idea: Encodable, Equatable, Sendable {
    public enum Status: String, Encodable, Sendable, CaseIterable { case next, ready, needsYou, rough, held }
    public var id: String
    public var state: Status
    /// Why it is held or not ready, or what autopilot says it waits for.
    @OrNull public var because: String?
    public var title: String
    @OrNull public var text: String?
    /// What the user said, word for word.
    public var words: [Words]
    /// Other lines below it, mostly from Claude.
    public var notes: [String]
    @OrNull public var folder: String?
    @OrNull public var notBefore: String?
    @OrNull public var partOf: String?
    @OrNull public var section: String?
    @OrNull public var share: Share?
    /// Opens a new chat in the Claude app with the idea filled in.
    public var openURL: String
    /// The item of the list, word for word, for `autopilot run "ITEM"`.
    public var item = ""

    /// For the interface, which can show an idea before it stands in the list.
    public init(id: String, state: Status, because: String? = nil, title: String, text: String? = nil, words: [Words] = [], notes: [String] = [], folder: String? = nil,
                notBefore: String? = nil, partOf: String? = nil, section: String? = nil, share: Share? = nil, openURL: String = "", item: String = "") {
        (self.id, self.state, self.title, self.words, self.notes, self.openURL, self.item) = (id, state, title, words, notes, openURL, item)
        (_because, _text, _folder, _notBefore) = (OrNull(wrappedValue: because), OrNull(wrappedValue: text), OrNull(wrappedValue: folder), OrNull(wrappedValue: notBefore))
        (_partOf, _section, _share) = (OrNull(wrappedValue: partOf), OrNull(wrappedValue: section), OrNull(wrappedValue: share))
    }

    /// How much of the week's limit autopilot used for it, and may use.
    public struct Share: Encodable, Equatable, Sendable {
        @OrNull public var usedPercent: Double?
        @OrNull public var limitPercent: Double?
    }

    public struct Words: Encodable, Equatable, Sendable {
        /// "2026-12-25 05:13" or only the day, in local time.
        @OrNull public var at: String?
        public var text: String
        public init(at: String?, text: String) { (self._at, self.text) = (OrNull(wrappedValue: at), text) }
    }
}

// MARK: today and autopilot

public struct Day: Encodable, Equatable, Sendable {
    /// "2026-12-25", local time.
    public var date: String
    public var chats: [Finished]
    public var autopilot: [Finished]
    /// Ticked in the queue on that day; the file does not say by whom.
    public var ticked: [Finished]
}

public struct Finished: Encodable, Equatable, Sendable {
    public var title: String
    @OrNull public var text: String?
    @OrNull public var at: Date?
    @OrNull public var chatId: String?
    @OrNull public var openURL: String?
}

public struct Autopilot: Encodable, Equatable, Sendable {
    /// Off by default: only a readable state that says `"enabled": true` counts as on.
    public var enabled = false
    @OrNull public var status: String?
    @OrNull public var detail: String?
    @OrNull public var pausedUntil: Date?
    @OrNull public var worksOn: String?
    /// The idea it works on, as long as that is in the list.
    @OrNull public var ideaId: String?
    @OrNull public var chatId: String?
    @OrNull public var startedAt: Date?
    @OrNull public var countdown: Countdown?
    /// Why the last start by hand did not happen; gone after the next start.
    @OrNull public var notStarted: NotStarted?

    public struct NotStarted: Encodable, Equatable, Sendable {
        /// The idea it was asked for; nil if for none, or if that is not in the list any more.
        @OrNull public var ideaId: String?
        @OrNull public var title: String?
        public var why: String
        public var at: Date
    }

    /// What it starts next, and when.
    public struct Countdown: Encodable, Equatable, Sendable {
        @OrNull public var ideaId: String?
        public var title: String
        /// nil while it is held.
        @OrNull public var startsAt: Date?
        /// The user stopped the clock.
        public var held: Bool
        /// How long the whole countdown is, and how much of it is left while it is held.
        @OrNull public var seconds: Int?
        @OrNull public var left: Int?
    }
}
