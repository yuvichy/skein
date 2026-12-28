import Foundation
import HubCore

// What the main page is drawn from: plain values, of the core only the marks in a text (`Span`), so that whoever reads the records only fills this
// in (Feed.swift). Times are seconds on any one clock, `now` among them. What is not known is nil, and nil shows nothing.

struct PageInput: Codable, Equatable {
    var now = 0.0
    /// How many chats finished today.
    var done: Int?
    var limit: Limit?
    /// Those at work and those that need the user, then the quiet ones (`isDone`), the newest first: as many of these are shown as there is room for.
    var chats: [Chat] = []
    /// What the chats last said, newest first.
    var said: [Said] = []
    /// What is broken right now, in one line at the foot of the left part.
    var broken: String?
    /// What stands there alone if this Mac has no record of any chat.
    var nothing: String?

    /// Nothing stands at the left, so the window takes the whole width. Without any chat it does not, on the first day and before anybody looked: that is the frame of every other day; nor when a line there says what is broken.
    var isWide: Bool { said.isEmpty && !chats.isEmpty && nothing == nil && broken == nil }

    /// The limit that runs out first: "Week" or, with several accounts, "Work's week"; the share used; and what follows, "gone by Sunday" if it runs out before it starts anew.
    struct Limit: Codable, Equatable { var name: String, used: Double?, then: String? }

    /// nil as an end: it goes on.
    struct Span: Codable, Equatable { var from: Double, to: Double? }

    struct Step: Codable, Equatable {
        var words: String
        /// nil: it is over, or nobody knows how long it has been running.
        var since: Double?
    }

    /// How a line works. `writes`: when its model wrote, in order; between these a tool ran or it waited for what it had started.
    struct Rhythm: Codable, Equatable { var writes: [Span] = [] }

    /// One step: a call of a tool from its beginning to its result; without an end it runs. What starts agents is none, those have lines of their own.
    struct Act: Codable, Equatable {
        /// Changes something, runs a command, or only looks.
        /// `ask`: the user was asked, until the answer. It is no bead; `Feed` takes `Chat.since` from it.
        enum Kind: String, Codable { case write, run, read, ask }
        var kind: Kind, from: Double, to: Double?, failed = false
        /// Filled in by the page: when it came while somebody looked, and when it was over.
        var came: Double?, went: Double?
        /// What it is, in words; only of the newest ones of a chat itself.
        var text: String?
    }

    struct Chat: Codable, Equatable {
        var id: String
        var name = ""
        /// Only where chats of two kinds stand side by side.
        var tool: String?
        /// Its rounds in order: earlier ones of today, and the one of this moment.
        var rounds: [Span] = []
        /// Its work is over, just now or days ago: a quiet row, a little dimmer, in which nothing moves. Then `said` stands behind its name, and `ago` at the right.
        /// Without either it waits for the user.
        var isDone = false, waits = false
        /// What it wants from the user, in its words, or the command exactly as it is.
        var wants: String?, command: String?
        /// When it asked the user, if it waits; when the user last answered, if it is at work: from then on its time counts.
        var since: Double?
        var step: Step?
        var said: String?, ago: String?
        /// What it holds in its memory, and how much that is when it gets summarized. nil: not known.
        var memory: Int?, whole: Int?
        /// Its newest steps, this many in a row, failed.
        var failed: Int?
        /// They tint the line faintly.
        var commits: [Double] = []
        /// Something the user was shown, a published page, work in the main line: rare. `key`: what a click on it does.
        var results: [Result] = []
        struct Result: Codable, Equatable { var id: String, name: String, at: Double, key: String? }
        var rhythm = Rhythm(), acts: [Act] = []
        var kids: [Kid] = []
    }

    struct Kid: Codable, Equatable {
        enum Kind: String, Codable { case agent, command, run }
        var id: String
        var kind = Kind.agent
        var name = ""
        var time: Span
        var step: Step?
        /// What it came back with.
        var brought: String?
        var failed: Int?
        var rhythm = Rhythm(), acts: [Act] = []
        /// Nothing happens on it: it is the only one of its chat, one of a bundle that is spread, or the bundle itself with so many agents (`Swarm`).
        enum Still: Codable, Equatable { case alone, one, bundle(agents: Int) }
        var still: Still?
        var isStill: Bool { still != nil }
        /// Of an ultracode run.
        var phases: [Phase] = [], agents: [Thread] = []
    }
    /// `all`: nil while nobody knows how many it will be.
    struct Phase: Codable, Equatable { var name: String, done: Int, all: Int?, hasBegun: Bool }
    /// `after`: the agent of its phase whose find this one goes on with; it takes that one's place.
    struct Thread: Codable, Equatable { var id: String, time: Span, rhythm = Rhythm(), acts: [Act] = [], after: String? = nil, phase: String? = nil, step: Step? = nil }

    /// `words` are Claude's without the marks, `spans` say what is bold or code in them. `isCut`: there is more in the chat.
    struct Said: Codable, Equatable {
        /// `opens`: Claude can show this chat.
        var id: String, name: String, words: String, at: Double?, isNew = false, key: String?, opens: Bool? = nil
    }
}

extension PageInput.Chat {
    /// So many of its own steps have a row at most: their arcs have room between five minutes and now.
    static let mostSteps = 3
    /// What it did last, the newest first, each by a name of its own: steps of one answer begin at the same moment. The one that already stands behind the chat's name is left out, and of a chat at work all that was before its present turn.
    var steps: [(id: String, act: PageInput.Act)] {
        var n = 0, last: Double?, out: [(id: String, act: PageInput.Act)] = []
        for a in acts where isDone || a.from >= (rounds.last?.from ?? 0) - 1 {
            (n, last) = (a.from == last ? n + 1 : 0, a.from)
            if let text = a.text, !text.isEmpty, a.to != nil || text != step?.words { out.append(("@\(id)@\(Int(a.from * 1000))-\(n)", a)) }
        }
        return Array(out.reversed().prefix(Self.mostSteps))
    }
}
