import Foundation

private typealias S = Scenes

private func ask(_ tool: String, _ input: [String: Any], suggest: [[String: Any]] = []) -> Ask { S.ask("c", tool, input, suggest: suggest) }
/// What Claude Code reads.
private func decision(_ a: Ask, _ answer: Answer) -> [String: Any]? {
    a.reply(answer).flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }.flatMap { j in
        let out = j["hookSpecificOutput"] as? [String: Any]
        check(out?["hookEventName"] as? String == "PermissionRequest" && j.count == 1)
        return out?["decision"] as? [String: Any]
    }
}
private func rule(_ change: [String: Any] = [:], _ rules: [[String: Any]] = [["toolName": "Bash", "ruleContent": "make planets *"]]) -> [String: Any] {
    ["type": "addRules", "behavior": "allow", "destination": "localSettings", "rules": rules].merging(change) { $1 }
}
private func rules(_ all: [[String: Any]]) -> [String]? { if case let .run(c) = ask("Bash", ["command": "make planets"], suggest: all).can { return c.rules }; return nil }

@MainActor let askTests: [Test] = [
    ("a command can be allowed once, denied, and denied with words", {
        let a = ask("Bash", ["command": "make planets", "description": "Builds them"], suggest: [["type": "setMode", "mode": "acceptEdits", "destination": "session"]])
        same(a.can, .run(.init(shown: "make planets", rules: nil)))
        // Nothing but yes: no input, no rule, no mode.
        same(decision(a, .allow) as NSDictionary?, ["behavior": "allow"])
        same(decision(a, .deny("")) as NSDictionary?, ["behavior": "deny", "message": "The user said no in the notch app."])
        same(decision(a, .deny("Use \"tup\"\nthen")) as NSDictionary?, ["behavior": "deny", "message": "The user said no in the notch app. They wrote: Use \"tup\"\nthen"])
        check(decision(a, .always) == nil, "a rule that nobody suggested")
        check(decision(a, .answers(["yes"])) == nil)
    }),
    ("always is exactly the one rule that Claude suggested for this project", {
        let others: [[String: Any]] = [["type": "addDirectories", "directories": ["/work"], "destination": "session"], ["type": "setMode", "mode": "acceptEdits", "destination": "session"]]
        let a = ask("Bash", ["command": "make planets"], suggest: others + [rule()])
        same(a.can, .run(.init(shown: "make planets", rules: ["make planets *"])))
        same(decision(a, .always) as NSDictionary?, ["behavior": "allow", "updatedPermissions": [rule()]])
        same(decision(a, .allow) as NSDictionary?, ["behavior": "allow"])
        same(rules([rule(["destination": "projectSettings"])]), ["make planets *"])
        same(rules([rule([:], [["toolName": "Bash", "ruleContent": "make *"], ["toolName": "Bash", "ruleContent": "open *"]])]), ["make *", "open *"])
        // Not for every project, not for one session, no whole tool, no other tool, not two to choose from, nothing unknown.
        for bad in [[rule(["destination": "userSettings"])], [rule(["destination": "session"])], [rule(["behavior": "deny"])], [rule(["type": "replaceRules"])],
                    [rule([:], [["toolName": "Bash"]])], [rule([:], [["toolName": "Bash", "ruleContent": "*"]])], [rule([:], [["toolName": "Bash", "ruleContent": ""]])],
                    [rule([:], [["toolName": "Bash", "ruleContent": "make *"], ["toolName": "Write", "ruleContent": "/**"]])], [rule([:], [])],
                    [rule(), rule([:], [["toolName": "Bash", "ruleContent": "rm *"]])], [rule(["mode": "x"])], []] {
            same(rules(bad), nil)
        }
        for every in ["**", "* ", " *", "*:*", ":", "* *", "\t", "\u{A0}*"] { same(rules([rule([:], [["toolName": "Bash", "ruleContent": every]])]), nil) }
        for what in ["* --help", "ls"] { same(rules([rule([:], [["toolName": "Bash", "ruleContent": what]])]), [what])
        }
    }),
    ("what is not a command, or asks for more than one can see, is for Claude", {
        for (tool, input) in [("Edit", ["file_path": "/a", "old_string": "a", "new_string": "b"]), ("Write", ["file_path": "/a", "content": "x"]), ("Monitor", ["command": "ls"]), ("ExitPlanMode", ["plan": "x"]),
                              ("mcp__garden__plant", ["what": "tree"]), ("Bash", ["command": ""]), ("Bash", [:]), ("Bash", ["command": 3]), ("Bash", ["command": "ls", "becomeRoot": true])] as [(String, [String: Any])] {
            let a = ask(tool, input)
            same(a.can, .nothing)
            for x in [Answer.allow, .always, .deny(""), .answers(["a"])] { check(decision(a, x) == nil, "\(tool) took \(x)") }
        }
        same(ask("Bash", ["command": "ls", "timeout": 1000, "run_in_background": true, "dangerouslyDisableSandbox": true]).can, .run(.init(shown: "ls", rules: nil)))
        for bad in ["", "[]", "no json", "{}", #"{"hook_event_name":"PermissionRequest"}"#, #"{"session_id":"a","hook_event_name":"PermissionRequest"}"#, #"{"session_id":"a","hook_event_name":"PreToolUse","tool_name":"Bash"}"#, #"{"session_id":"","hook_event_name":"Stop"}"#, #"{"kind":"status"}"#, #"{"kind":"status","title":" ","text":""}"#] {
            check(Call(Data(bad.utf8)) == nil, bad)
        }
    }),
    ("the answers to questions go back by the words of the questions, with the questions as they came", {
        let input: [String: Any] = ["questions": [S.asked("Which bed?", [S.option("South (Recommended)", "sun"), S.option("Herbs")]), S.asked("What in between?", [S.option("Thyme"), S.option("Lavender")], several: true)]]
        let a = ask("AskUserQuestion", input)
        guard case let .choose(all) = a.can else { check(false, "not understood"); return }
        same(all.map(\.text), ["Which bed?", "What in between?"])
        same(all.map(\.isSeveral), [false, true])
        same(all[0].options[0], .init(label: "South (Recommended)", shown: "South", isRecommended: true, text: "sun"))
        var with = input
        with["answers"] = ["Which bed?": "South (Recommended)", "What in between?": "Thyme, Lavender"]
        same(decision(a, .answers(["South (Recommended)", "Thyme, Lavender"])) as NSDictionary?, ["behavior": "allow", "updatedInput": with])
        for bad in [[], ["one"], ["one", ""], ["one", "two", "three"]] { check(decision(a, .answers(bad)) == nil, "\(bad)") }
        check(decision(a, .allow) == nil && decision(a, .deny("")) == nil)
    }),
    ("a question that is not understood completely is for Claude", {
        let q = S.asked("Which bed?", [S.option("South"), S.option("Herbs")])
        func can(_ i: [String: Any]) -> Ask.Can { ask("AskUserQuestion", i).can }
        check(can(["questions": [q]]) != .nothing)
        for (what, i) in [("none", ["questions": []]), ("five", ["questions": (1 ... 5).map { S.asked("\($0)?", [S.option("a")]) }]), ("the same twice", ["questions": [q, q]]), ("no options", ["questions": [S.asked("a?", [])]]),
                          ("a preview", ["questions": [S.asked("a?", [["label": "a", "preview": "<b>"]])]]), ("a label that hides something", ["questions": [S.asked("a?", [S.option("Keep\u{202E}it")])]]), ("one with a tab", ["questions": [S.asked("a?", [S.option("Keep\tit")])]]), ("more", ["questions": [q], "secret": 1]), ("more in it", ["questions": [q.merging(["kind": "x"]) { $1 }]]),
                          ("no words", ["questions": [S.asked("", [S.option("a")])]]), ("no label", ["questions": [S.asked("a?", [S.option("")])]])] as [(String, [String: Any])] { check(can(i) == .nothing, what) }
    }),
    ("what a command hides is shown", {
        for (raw, shown) in [("ls -l", "ls -l"), ("echo a\nls", "echo a\nls"), ("a\tb", "a␉b"), ("a\rb", "a␍b"), ("a\u{1B}[2Kb", "a␛[2Kb"), ("a\0b", "a␀b"), ("a\u{7F}", "a␡"),
                             ("a\u{202E}b", "a<U+202E>b"), ("a\u{2066}b", "a<U+2066>b"), ("a\u{200B}b", "a<U+200B>b"), ("a\u{200D}b", "a<U+200D>b"), ("a\u{FEFF}b", "a<U+FEFF>b"), ("a\u{A0}b", "a<U+00A0>b"), ("a\u{3000}b", "a<U+3000>b"),
                             ("a\u{2028}b", "a<U+2028>b"), ("a\u{85}b", "a<U+0085>b"), ("a\u{E0041}b", "a<U+E0041>b"), ("a\u{E000}b", "a<U+E000>b"), ("a\u{2800}b", "a<U+2800>b"), ("a\u{3164}b", "a<U+3164>b"),
                             ("a\u{FFF9}b", "a<U+FFF9>b"), ("a\u{E000}b", "a<U+E000>b"), ("a\u{2028}b", "a<U+2028>b"), ("ls ", "ls␣"), ("ls  \nb", "ls ␣\nb"), ("\"\u{E9}\u{FC}\u{DF}\u{4E2D}\"", "\"\u{E9}\u{FC}\u{DF}\u{4E2D}\""), ("e\u{301}", "\u{E9}"), ("x\u{0336}y", "x<U+0336>y")] { same(Signs.visible(raw), shown) }
        for (raw, words) in [("a\u{202E}b", "ab"), (" a\n b\u{1B} ", "a\n b"), ("\u{1F469}\u{200D}\u{1F33E}", "\u{1F469}\u{200D}\u{1F33E}"), ("\u{200B}", "")] { same(Signs.clean(raw), words) }
        // The rule, too: it stays for good.
        same(rules([rule([:], [["toolName": "Bash", "ruleContent": "make\u{202E} *"]])]), ["make<U+202E> *"])
    }),
]
