import Foundation
import HubCore

// What comes in from Claude Code's hooks, what of it can be answered here, and the answer as Claude Code reads it.
// The hook itself is one line of `nc` and knows nothing (app/hooks/settings.json), so every rule is in here and in Desk.swift.
// What the user does not see completely cannot be allowed here.

/// One message on the socket.
enum Call: Sendable {
    case ask(Ask)
    /// An agent of the chat asks. Claude Code asks the user itself then, and only once no hook holds it up.
    case agentAsks(chat: String, folder: String)
    /// A chat finished its turn, and its hook waits for something to say to it.
    case stop(chat: String, folder: String, Stopped)
    /// Autopilot or claude-status tells the user something (app/hooks/show.sh).
    case notice(title: String, text: String)
    /// Somebody wants to know whether the app still does its work, not only its socket.
    case ping

    init?(_ data: Data) {
        guard let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        if j["kind"] as? String == "ping" { self = .ping; return }
        if j["kind"] as? String == "status" {
            let title = Signs.clean(j["title"] as? String ?? ""), text = Signs.clean(j["text"] as? String ?? "")
            guard !(title + text).isEmpty else { return nil }
            self = title.isEmpty ? .notice(title: text, text: "") : .notice(title: String(title.prefix(200)), text: String(text.prefix(2000)))
            return
        }
        guard let chat = j["session_id"] as? String, !chat.isEmpty else { return nil }
        switch j["hook_event_name"] as? String {
        // The core knows no such request, as nothing can answer it.
        case "PermissionRequest" where (j["agent_id"] as? String)?.isEmpty == false: self = .agentAsks(chat: chat, folder: j["cwd"] as? String ?? "")
        case "PermissionRequest": guard let a = Ask(data, j) else { return nil }; self = .ask(a)
        case "Stop": guard let s = Stopped(hook: data) else { return nil }; self = .stop(chat: chat, folder: j["cwd"] as? String ?? "", s)
        default: return nil
        }
    }
}

/// A request of a chat whose hook waits for the answer.
struct Ask: Sendable, Equatable {
    enum Can: Equatable, Sendable {
        /// One command that is shown completely.
        case run(Command)
        case choose([Choice])
        /// Something in it is not understood, or it is no command: that is answered in Claude.
        case nothing
    }
    struct Command: Equatable, Sendable {
        /// With signs for what cannot be seen.
        var shown: String
        /// The rules that Claude suggests to keep for this project, word for word, with signs for what cannot be seen, breaks too.
        var rules: [String]?
    }
    struct Choice: Equatable, Sendable {
        struct Option: Equatable, Sendable {
            /// As it goes back, and as it is shown.
            var label: String, shown: String
            var isRecommended: Bool
            var text: String?
        }
        var text: String
        var isSeveral: Bool
        var options: [Option]
    }

    /// Has the number of the request, and what the core shows of it.
    let asked: Asked
    let folder: String
    let can: Can
    /// Whether "Allow" is lit first.
    let once: Once
    private let raw: Data

    var id: UUID { asked.id }
    var chat: String { asked.chatId }
    static func == (a: Ask, b: Ask) -> Bool { a.id == b.id }

    init?(_ data: Data, _ j: [String: Any]) {
        guard let asked = Asked(hook: data), let tool = j["tool_name"] as? String else { return nil }
        (self.asked, raw, folder) = (asked, data, j["cwd"] as? String ?? "")
        let input = j["tool_input"] as? [String: Any] ?? [:]
        once = Once(tool: tool, command: input["command"] as? String, rules: (Self.suggestion(j)?.entry["rules"] as? [[String: Any]] ?? []).compactMap { $0["ruleContent"] as? String })
        switch tool {
        case "Bash":
            // Whatever else it asks for would be allowed without being seen.
            let known: Set = ["command", "description", "timeout", "run_in_background", "dangerouslyDisableSandbox"]
            guard let command = input["command"] as? String, !command.isEmpty, command.utf8.count < Self.longest, known.isSuperset(of: input.keys) else { can = .nothing; return }
            can = .run(Command(shown: Signs.visible(command), rules: Self.suggestion(j)?.names))
        case "AskUserQuestion": can = Self.choices(input).map(Can.choose) ?? .nothing
        default: can = .nothing
        }
    }

    static let longest = 20_000
    private var input: [String: Any] { ((try? JSONSerialization.jsonObject(with: raw)) as? [String: Any])?["tool_input"] as? [String: Any] ?? [:] }

    /// The one entry that lets this command run here from now on. Never a mode, a folder, a whole tool, nor a rule for every project.
    private static func suggestion(_ j: [String: Any]) -> (entry: [String: Any], names: [String])? {
        let all = (j["permission_suggestions"] as? [[String: Any]] ?? []).filter { e in
            e["type"] as? String == "addRules" && e["behavior"] as? String == "allow" && ["localSettings", "projectSettings"].contains(e["destination"] as? String)
        }
        guard all.count == 1, Set(all[0].keys) == ["type", "rules", "behavior", "destination"], let rules = all[0]["rules"] as? [[String: Any]], !rules.isEmpty else { return nil }
        var names: [String] = []
        for r in rules {
            guard Set(r.keys) == ["toolName", "ruleContent"], r["toolName"] as? String == "Bash", let what = r["ruleContent"] as? String,
                  // Stars alone, as in "**" or "*:*", mean every command.
                  what.contains(where: { !$0.isWhitespace && $0 != "*" && $0 != ":" }) else { return nil }
            // On one line, so nothing of it can stand on a second one.
            names.append(Signs.visible(what).replacingOccurrences(of: "\n", with: "\u{240A}"))
        }
        return (all[0], names)
    }

    private static func choices(_ input: [String: Any]) -> [Choice]? {
        guard Set(["questions", "answers", "annotations", "metadata"]).isSuperset(of: input.keys), let all = input["questions"] as? [[String: Any]], (1 ... 4).contains(all.count) else { return nil }
        let out = all.compactMap { q -> Choice? in
            guard Set(["question", "header", "options", "multiSelect"]).isSuperset(of: q.keys), let text = q["question"] as? String, !text.isEmpty,
                  let options = q["options"] as? [[String: Any]], (1 ... 9).contains(options.count) else { return nil }
            let some = options.compactMap { o -> Choice.Option? in
                // Such as a preview, which would have to be seen before choosing.
                guard Set(["label", "description"]).isSuperset(of: o.keys), let label = o["label"] as? String, !label.isEmpty,
                      // It goes back as it is, so nothing in it may be left out here.
                      Signs.clean(label) == label.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
                let mark = " (Recommended)", is_ = label.hasSuffix(mark)
                return .init(label: label, shown: Signs.clean(is_ ? String(label.dropLast(mark.count)) : label), isRecommended: is_, text: (o["description"] as? String).map(Signs.clean).flatMap { $0.isEmpty ? nil : $0 })
            }
            guard some.count == options.count else { return nil }
            return Choice(text: Signs.clean(text), isSeveral: q["multiSelect"] as? Bool ?? false, options: some)
        }
        // As with a command: nobody reads more than that here.
        guard out.reduce(0, { $0 + $1.text.utf8.count + $1.options.reduce(0) { $0 + $1.label.utf8.count + ($1.text?.utf8.count ?? 0) } }) < longest else { return nil }
        // The answers go back by the words of the question.
        guard out.count == all.count, Set(all.compactMap { $0["question"] as? String }).count == all.count else { return nil }
        return out
    }

    /// What goes back to Claude Code; nil if this request cannot be answered like that.
    func reply(_ a: Answer) -> Data? {
        var decision: [String: Any]
        switch (a, can) {
        case (.allow, .run): decision = ["behavior": "allow"]
        case (.always, .run):
            guard let j = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any], let entry = Self.suggestion(j)?.entry else { return nil }
            decision = ["behavior": "allow", "updatedPermissions": [entry]]
        case let (.deny(words), .run): decision = ["behavior": "deny", "message": "The user said no in the notch app." + (words.isEmpty ? "" : " They wrote: " + words)]
        case let (.answers(words), .choose(choices)):
            var input = input
            let asks = (input["questions"] as? [[String: Any]] ?? []).compactMap { $0["question"] as? String }
            guard words.count == choices.count, asks.count == words.count, !words.contains("") else { return nil }
            input["answers"] = Dictionary(uniqueKeysWithValues: zip(asks, words))
            decision = ["behavior": "allow", "updatedInput": input]
        default: return nil
        }
        return try? JSONSerialization.data(withJSONObject: ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]], options: [.sortedKeys, .withoutEscapingSlashes])
    }
}

enum Answer: Equatable, Hashable, Sendable {
    case allow, always, deny(String), answers([String])
    /// What cannot be taken back stands longer.
    var isGrave: Bool { if case .answers = self { false } else { true } }
}

/// Tells the user what a text would hide.
enum Signs {
    /// A command exactly as it is: whatever has no picture of its own, changes the direction or only looks like a space gets a sign.
    static func visible(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        // One letter with its accent is one sign, however it was typed.
        let all = Array(s.precomposedStringWithCanonicalMapping.unicodeScalars)
        for (i, c) in all.enumerated() {
            switch c.value {
            case 0x0A: out.append(c)
            // Nobody sees a space at the end of a line.
            case 0x20: out.append(i + 1 == all.count || all[i + 1].value == 0x0A ? "\u{2423}" : c)
            case 0 ..< 0x20: out.append(Unicode.Scalar(0x2400 + c.value)!)
            case 0x7F: out.append("\u{2421}")
            default: if isHidden(c) { out.append(contentsOf: "<U+\(String(format: "%04X", c.value))>".unicodeScalars) } else { out.append(c) }
            }
        }
        return String(out)
    }

    /// Words for people: what is hidden is left out, line breaks stay.
    static func clean(_ s: String) -> String {
        let kept = s.precomposedStringWithCanonicalMapping.unicodeScalars.filter { c in
            // Joined and coloured signs need these two.
            c.value == 0x0A || c.value == 0x200D || c.value == 0xFE0F || c.value == 0xA0 || c.value >= 0x20 && c.value != 0x7F && !isHidden(c)
        }
        return String(String.UnicodeScalarView(kept)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// What is drawn, whatever it is and wherever it came from (`Type`): nothing hidden turns the order round or hides in a name. As long
    /// as before, so that places in the text stay true.
    static func still(_ s: String) -> String {
        guard s.utf8.contains(where: { $0 < 0x20 && $0 != 0x0A || $0 >= 0x7F }) else { return s }
        var out = String.UnicodeScalarView()
        for c in s.unicodeScalars {
            switch c.value {
            case 0x0A, 0xA0, 0x200D, 0xFE0F: out.append(c)
            case 0x09, 0x0B, 0x0C, 0x0D, 0x85, 0x2028, 0x2029: out.append(" ")
            default:
                switch c.properties.generalCategory {
                case .nonspacingMark, .enclosingMark: out.append(c)
                case .spaceSeparator: out.append(c.value == 0x20 ? c : " ")
                default: if isHidden(c) { for _ in 0 ..< UTF16.width(c) { out.append("\u{2060}") } } else { out.append(c) }
                }
            }
        }
        return String(out)
    }

    private static func isHidden(_ c: Unicode.Scalar) -> Bool {
        let p = c.properties
        switch p.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .surrogate, .unassigned: return true
        case .spaceSeparator: return c.value != 0x20
        // Accents that found no letter lie over what stands before them.
        case .nonspacingMark, .enclosingMark: return [0x300 ... 0x36F, 0x1AB0 ... 0x1AFF, 0x1DC0 ... 0x1DFF, 0x20D0 ... 0x20FF, 0xFE00 ... 0xFE2F].contains { $0.contains(c.value) } || p.isDefaultIgnorableCodePoint
        default: return p.isDefaultIgnorableCodePoint || c.value == 0x2800
        }
    }
}
