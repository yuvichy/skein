import Foundation

// Taken from agent-hud-native, https://github.com/jazzenchen/agent-hud-native-open, commit dae62fa1b8dcc006a7c00258eb524a057d5ffd2a,
// Sources/AgentHUDCore/Providers: Claude/ClaudeEngineUsage.swift, Claude/ClaudeEngineLocator.swift, Codex/CodexAppServerClient.swift
// and Codex/CodexLocator.swift, Apache-2.0 (THIRD-PARTY.md). Changed by us: started with `Child`, for a login folder of its own,
// without the user's settings and servers, and Codex names its account before and after.

/// The tools' own programs, asked for the limits. They use their own login; no prompt is ever sent, so nothing is used up.
enum Programs {
    /// Apps get a short PATH, so the usual places are looked at one by one. The Claude app brings a program of its own, which
    /// comes last: so a Mac with nothing but the app has one, too.
    static func claude(_ home: String) -> [String] {
        let app = home + "/Library/Application Support/Claude/claude-code"
        return [home + "/.local/bin/claude", home + "/.claude/local/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
            + newestFirst(home + "/.local/share/claude/versions")
            + newestFirst(app).flatMap(newestFirst).map { $0 + "/claude.app/Contents/MacOS/claude" }
    }

    /// The one inside the Codex app first: it needs nothing else.
    static func codex(_ home: String) -> [String] {
        ["/Applications", home + "/Applications"].flatMap { root in
            ["Codex.app", "ChatGPT.app"].flatMap { app in ["codex-cli/bin/codex", "codex"].map { "\(root)/\(app)/Contents/Resources/\($0)" } }
        } + [home + "/.bun/bin/codex", home + "/.local/bin/codex", "/opt/homebrew/bin/codex", "/usr/local/bin/codex"]
    }

    private static func newestFirst(_ folder: String) -> [String] {
        Files.names(in: folder).sorted { $0.compare($1, options: .numeric) == .orderedDescending }.map { folder + "/" + $0 }
    }

    /// `skip_behaviors` spares Claude Code the search of the week's transcripts for a part that is not read here.
    private static let getUsage = #"{"type":"control_request","request_id":"usage","request":{"subtype":"get_usage","skip_behaviors":true}}"# + "\n"

    /// The limits as Claude Code gets them from its server; nil if it did not tell, or if this login has none.
    /// `login`: the folder that holds the login, nil for the usual one. Setting it there would move Claude's login.
    static func askClaude(_ program: String, home: String, login: String?, folder: String, seconds: Double) -> JSON? {
        var limits: JSON?
        _ = Child.run(program, ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--settings", #"{"disableAllHooks":true}"#,
                                "--setting-sources", "", "--strict-mcp-config", "--no-session-persistence"],
                      input: Array(getUsage.utf8), folder: folder, seconds: seconds, more: ["HOME": home].merging(login.map { ["CLAUDE_CONFIG_DIR": $0] } ?? [:]) { $1 }) { line in
            guard let j = (try? JSONSerialization.jsonObject(with: line)) as? JSON, j.string("type") == "control_response", let r = j["response"] as? JSON else { return [] }
            let answer = r["response"] as? JSON
            if answer?.bool("rate_limits_available") == true { limits = answer?["rate_limits"] as? JSON }
            return nil
        }
        return limits
    }

    struct Codex { var limits: JSON, workspace: String?, address: String?, name: String?, plan: String? }

    /// Only `initialize`, `account/read` and `account/rateLimits/read`; it never starts a turn. nil if it did not tell, or if
    /// another account signed in between its first and its last word.
    static func askCodex(_ program: String, home: String, login: String?, folder: String, seconds: Double) -> Codex? {
        func line(_ j: JSON) -> [UInt8] { Array((try? JSONSerialization.data(withJSONObject: j)) ?? Data()) + [10] }
        var answers: [Int: JSON] = [:]
        _ = Child.run(program, ["app-server", "--listen", "stdio://"],
                      input: line(["id": 1, "method": "initialize", "params": ["clientInfo": ["name": "notch_hub", "title": "Notch hub", "version": "1"]]]),
                      folder: folder, seconds: seconds, more: ["HOME": home].merging(login.map { ["CODEX_HOME": $0] } ?? [:]) { $1 }) { said in
            guard let j = (try? JSONSerialization.jsonObject(with: said)) as? JSON, j["method"] == nil, let id = j.whole("id"), (1...4).contains(id) else { return [] }
            guard let result = j["result"] as? JSON else { return nil }
            answers[id] = result
            // One after the other, so that the account is read on both sides of the limits.
            switch id {
            case 1: return line(["method": "initialized"]) + line(["id": 2, "method": "account/read", "params": JSON()])
            case 2: return line(["id": 3, "method": "account/rateLimits/read"])
            case 3: return line(["id": 4, "method": "account/read", "params": JSON()])
            default: return nil
            }
        }
        guard let before = answers[2], let limits = answers[3], let after = answers[4], Asked.same(before) == Asked.same(after) else { return nil }
        let account = before["account"] as? JSON
        return Codex(limits: limits, workspace: limits.string("accountId"), address: account?.string("email"), name: account?.string("workspaceName"), plan: account?.string("planType"))
    }
}
