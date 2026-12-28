import Foundation
import HubCore

// Invented people: "ann" and "bob" are users of Claude, "cy" and "dee" of Codex.
private let minute = 60.0, hour = 3600.0, day = 86400.0
private let kept = ".local/state/autopilot-app/accounts"
private let history = "Library/Application Support/Claude/plan-usage-history.json"

private func iso(_ d: Date) -> String { ISO8601DateFormatter().string(from: d).replacingOccurrences(of: "Z", with: "+00:00") }

/// Limits the way Claude's server sends them: the week, the five hours (nil: the plan has none), and a model's week.
private func limits(week: Double?, five: Double? = nil, model: Double? = nil, reset: Date = Date() + 3 * day, fiveReset: Date = Date() + hour) -> [String: Any] {
    func one(_ kind: String, _ used: Double, _ at: Date, _ scope: Any = NSNull()) -> [String: Any] { ["kind": kind, "group": kind == "session" ? "session" : "weekly", "percent": used, "resets_at": iso(at), "scope": scope] }
    var list: [[String: Any]] = []
    if let five { list.append(one("session", five, fiveReset)) }
    if let week { list.append(one("weekly_all", week, reset)) }
    if let model { list.append(one("weekly_scoped", model, reset, ["model": ["id": NSNull(), "display_name": "Fable"], "surface": NSNull()])) }
    return ["five_hour": five.map { ["utilization": $0, "resets_at": iso(fiveReset)] as [String: Any] } ?? NSNull(), "seven_day": week.map { ["utilization": $0, "resets_at": iso(reset)] as [String: Any] } ?? NSNull(), "limits": list]
}

private extension Home {
    /// The profile that Claude writes for the one who is signed in, with the numbers it saw last and whose they are.
    func claude(_ user: String?, org: String = "", numbers: [String: Any]? = nil, of: String? = nil, age: Double = minute, folder: String? = nil) {
        var j: [String: Any] = ["projects": [String: Any]()]
        if let user { j["oauthAccount"] = ["accountUuid": user, "organizationUuid": "org-" + user + org, "emailAddress": user + "@example.org", "organizationName": user + "@example.org's Organization", "planDisplayName": "Max"] }
        if let numbers, let whose = of ?? user { j["cachedUsageUtilization"] = ["fetchedAtMs": Int((Date().timeIntervalSince1970 - age) * 1000), "accountUuid": whose, "utilization": numbers] }
        write((folder.map { $0 + "/" } ?? "") + ".claude.json", json: j)
    }
    /// What the Claude app notes for itself: how old, the workspace, and its short names of the limits.
    func app(_ samples: [(age: Double, org: String, used: [String: Any])]) {
        write(history, json: ["version": 2, "samples": samples.map { ["t": Int((Date().timeIntervalSince1970 - $0.age) * 1000), "org": $0.org, "u": $0.used] as [String: Any] }])
    }
    /// A transcript that `user` began.
    func began(_ id: String, _ user: String, org: String = "") {
        write(".claude/projects/-work-shop/\(id).jsonl", #"{"type":"mode"}"# + "\n" + #"{"type":"session-owner","accountUuid":"\#(user)","organizationUuid":"org-\#(user)\#(org)","via":"oauth"}"# + "\n" + Script().text)
    }

    /// A session of Codex. `rows`: how old, and the `rate_limits` it logged.
    func codex(_ name: String, user: String? = nil, workspace: String? = nil, _ rows: [(age: Double, limits: Any)], folder: String = ".codex", day: String = "2026/03/02") {
        var meta: [String: Any] = ["cwd": "/work", "base_instructions": String(repeating: "x", count: 90_000)]
        meta["creator_user_id"] = user; meta["creator_account_id"] = workspace
        var lines = [["type": "session_meta", "timestamp": Script.iso(Date() - 9 * hour), "payload": meta] as [String: Any]]
        for r in rows { lines.append(["type": "event_msg", "timestamp": Script.iso(Date() - r.age), "payload": ["type": "token_count", "info": NSNull(), "rate_limits": r.limits]]) }
        let path = "\(folder)/sessions/\(day)/rollout-\(name).jsonl"
        write(path, lines.map { String(decoding: try! JSONSerialization.data(withJSONObject: $0), as: UTF8.self) + "\n" }.joined())
        age(path, rows.map(\.age).min() ?? 9 * hour)
    }
    func login(_ folder: String = ".codex", age seconds: Double = 5 * day) { write(folder + "/auth.json", "secret"); age(folder + "/auth.json", seconds) }

    /// A stand-in for `claude`: notes what it was asked and in which folder, does `during`, answers, does `after`.
    func program(_ answer: [String: Any]?, during: String = ":", after: String = ":", available: Bool = true) -> [String: String] {
        write("answer.json", json: ["type": "control_response", "response": ["subtype": "success", "request_id": "usage", "response": ["rate_limits_available": available, "rate_limits": answer.map { $0 as Any } ?? NSNull()]]])
        script("claude", "read q\necho \"$q $* dir=${CLAUDE_CONFIG_DIR-none}\" >> \"$HOME/asked\"\necho '{\"type\":\"system\"}'\n\(during)\ncat \"$HOME/answer.json\"; echo\n\(after)\ncat > /dev/null\n")
        return ["claude": path + "/claude"]
    }
    func script(_ name: String, _ text: String) {
        write(name, "#!/bin/sh\n" + text)
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path + "/" + name)
    }
    /// A profile that lies ready, for a program that signs somebody else in while it is asked.
    func ready(_ user: String?, _ name: String = "next.json") { let k = Home(); k.claude(user); write(name, k.read(".claude.json")!) }

    func keeper(_ programs: [String: String] = [:]) -> AccountKeeper { let k = AccountKeeper(home: path, programs: programs); (k.pause, k.patience) = (0, 10); return k }
    var asked: [String] { (read("asked") ?? "").split(separator: "\n").map(String.init) }
    var state: State { Hub(home: path).read() }
    var accounts: [Account] { state.accounts }
    func account(_ user: String, line: Int = #line) -> Account {
        let a = accounts.filter { $0.address == user + "@example.org" }
        check(a.count == 1, "\(a.count) times \(user)", line: line)
        guard let one = a.first else { print("no \(user) in line \(line)"); exit(1) }
        return one
    }
    var logs: [String] { files(kept).filter { $0.hasSuffix(".jsonl") } }
}
private extension Account {
    var week: Limit? { limits?.first { $0.name == "Weekly" } }
}
private func week(_ used: Double, minutes: Int = 10080, reset: Date = Date() + 3 * day, id: String = "codex", plan: Any = "pro") -> [String: Any] {
    ["limit_id": id, "limit_name": NSNull(), "primary": ["used_percent": used, "window_minutes": minutes, "resets_at": Int(reset.timeIntervalSince1970)], "secondary": NSNull(), "plan_type": plan]
}

let accountTests: [Test] = [
    ("accounts: none, one, two and three, and ten", {
        let h = Home()
        equal(h.accounts, []); check(h.state.runsOutFirst == nil); equal(h.state.problems, [])
        h.write(".claude.json", "{}"); equal(h.accounts, [])
        h.claude("ann", numbers: limits(week: 40))
        equal(h.accounts.count, 1)
        let a = h.account("ann"); equal([a.tool, a.plan, a.name], ["claude", "Max", nil]); equal(a.signedIn, true); equal(a.places, [h.path + "/.claude"]); equal(a.state, .known)
        equal(a.limits?.map(\.name), ["Weekly"]); equal(a.week?.usedPercent, 40); equal(a.week?.length, 604_800); equal(a.week?.scope, nil)
        // Another folder, and another tool.
        h.claude("bob", numbers: limits(week: 7, five: 3, model: 90), folder: ".claude-work")
        equal(h.accounts.count, 2); equal(h.account("ann").week?.usedPercent, 40); equal(h.account("bob").limits?.map(\.name), ["5h", "Weekly", "Fable"]); equal(h.account("bob").limits?.map(\.usedPercent), [3, 7, 90])
        h.login(); h.codex("a", workspace: "cy", [(minute, week(22))])
        equal(h.accounts.map(\.tool).sorted(), ["claude", "claude", "codex"]); equal(h.accounts.first { $0.tool == "codex" }?.week?.usedPercent, 22)
        for n in 0..<7 { h.claude("user\(n)", numbers: limits(week: Double(n)), folder: ".claude-\(n)") }
        equal(h.accounts.count, 10); equal(Set(h.accounts.map(\.id)).count, 10); equal((0..<7).map { h.account("user\($0)").week?.usedPercent }, (0..<7).map(Double.init))
        // The same order every time.
        equal(h.accounts.map(\.id), h.accounts.map(\.id))
    }),
    ("accounts: what is no login folder, or in an odd place", {
        let h = Home()
        h.write(".claude-empty/x", ""); h.write(".claude.backup-1/settings.json", "{}"); h.write(".codex-empty/config.toml", ""); h.write(".claude.json.backup", "{}")
        equal(h.accounts, [])
        h.claude("ann", folder: "odd/one"); h.login("odd/two"); equal(h.accounts, [])
        h.write(".config/autopilot-app/config.json", json: ["accountPlaces": ["~/odd/one", h.path + "/odd/two", "~/nowhere"]])
        equal(h.accounts.map(\.tool), ["claude", "codex"]); equal(h.accounts[0].limits, nil); equal(h.accounts[0].state, .notKnown)
        h.write(".config/autopilot-app/config.json", #"{"accountPlaces": "x"}"#); equal(h.state.problems.map(\.source), ["config"])
    }),
    ("accounts: known, old, starts anew, not known", {
        let h = Home()
        for (age, state) in [(60.0, Known.known), (899, .known), (1000, .old)] {
            h.claude("ann", numbers: limits(week: 40), age: age); let l = h.account("ann").week!
            equal(l.state, state); equal(l.usedPercent, 40); check(abs(l.seenAt.timeIntervalSinceNow + age) < 5); equal(h.account("ann").state, state)
        }
        // Its reset has passed: no number, and never 0.
        h.claude("ann", numbers: limits(week: 40, reset: Date() - 5), age: 60); var l = h.account("ann").week!
        equal(l.state, .startsAnew); equal(l.usedPercent, nil); check(l.resetsAt != nil); equal(l.pace, nil); equal(h.account("ann").state, .startsAnew); check(h.state.runsOutFirst == nil)
        // One limit starts anew, the other goes on.
        h.claude("ann", numbers: limits(week: 40, five: 80, fiveReset: Date() - 5)); equal(h.account("ann").limits?.map(\.state), [.startsAnew, .known]); equal(h.account("ann").state, .known)
        h.claude("ann"); equal(h.account("ann").state, .notKnown); equal(h.account("ann").limits, nil)
        // Over 100, without a reset, and from the future.
        h.claude("ann", numbers: limits(week: 112)); equal(h.account("ann").week?.usedPercent, 112)
        h.claude("ann", numbers: ["seven_day": ["utilization": 5, "resets_at": NSNull()]]); l = h.account("ann").week!; equal(l.usedPercent, 5); equal(l.resetsAt, nil); equal(l.state, .known); equal(l.pace, nil)
        h.claude("ann", numbers: limits(week: 40), age: -5000); equal(h.account("ann").limits, nil)
    }),
    ("accounts: null is no such limit, a missing key changes nothing", {
        let h = Home(); h.claude("ann", numbers: limits(week: 40, five: 20, model: 9), age: 300); h.keeper().step(isOpen: false)
        equal(h.account("ann").limits?.map(\.name), ["5h", "Weekly", "Fable"])
        // Nothing is said of the five hours: they are as they were, with their time. The model is not in the list any more.
        var some = limits(week: 41); some["five_hour"] = nil; h.claude("ann", numbers: some)
        var a = h.account("ann"); equal(a.limits?.map(\.usedPercent), [20, 41]); check(a.limits![0].seenAt < a.limits![1].seenAt - 200)
        h.claude("ann", numbers: limits(week: 41)); equal(h.account("ann").limits?.map(\.name), ["Weekly"])
        // Without the list the old names count.
        h.claude("ann", numbers: ["five_hour": NSNull(), "seven_day": ["utilization": 50, "resets_at": iso(Date() + day)], "seven_day_opus": ["utilization": 60, "resets_at": iso(Date() + day)]], age: 1)
        a = h.account("ann"); equal(a.limits?.map(\.name), ["Weekly", "Opus"]); equal(a.limits?.map(\.usedPercent), [50, 60])
        let k = Home(); k.claude("bob", numbers: ["five_hour": NSNull(), "seven_day": NSNull()]); equal(k.account("bob").limits, []); equal(k.account("bob").state, .known)
    }),
    ("accounts: the address stays out unless it is asked for", {
        let h = Home(); h.claude("ann", numbers: limits(week: 40)); h.keeper().step(isOpen: false); h.claude("bob")
        equal(h.accounts.compactMap(\.address).sorted(), ["ann@example.org", "bob@example.org"])
        let plain = run(["--json", "--home", h.path]).1, all = run(["--json", "--addresses", "--home", h.path]).1
        check(!plain.contains("@example") && plain.contains("\"address\" : null"), "an address is shown"); check(all.contains("ann@example.org") && all.contains("bob@example.org"))
        for f in h.files(kept) { let mode = try FileManager.default.attributesOfItem(atPath: h.path + "/\(kept)/" + f)[.posixPermissions] as? Int; equal(mode, 0o600) }
    }),
    ("switch: one signs out and another signs in; numbers, log and chats stay whose they are", {
        // The same reset, a second later and earlier each time: that is no other number.
        let h = Home(), k = h.keeper(), reset = Date() + 3 * day
        h.claude("ann", numbers: limits(week: 40, reset: reset), age: 300); h.began("a", "ann"); h.chat("a", nil); k.step(isOpen: false)
        let ann = h.account("ann").id
        equal(h.state.chats.map(\.account), [ann])
        // Signed out: the numbers stay in the profile for a while.
        h.claude(nil, numbers: limits(week: 40, reset: reset + 1), of: "ann", age: 299); k.step(isOpen: false)
        equal(h.accounts.count, 1); equal(h.account("ann").signedIn, false); equal(h.account("ann").places, []); equal(h.account("ann").week?.usedPercent, 40)
        // Another one, while the numbers in the profile are still those of the first.
        h.claude("bob", numbers: limits(week: 40, reset: reset - 1), of: "ann", age: 298)
        for _ in 0..<2 {
            equal(h.account("bob").limits, nil); equal(h.account("bob").state, .notKnown); equal(h.account("bob").signedIn, true); equal(h.account("ann").week?.usedPercent, 40); equal(h.account("ann").signedIn, false)
            k.step(isOpen: false)
        }
        h.claude("bob", numbers: limits(week: 7), age: 60); k.step(isOpen: false)
        equal(h.account("bob").week?.usedPercent, 7); equal(h.account("ann").week?.usedPercent, 40); check(abs(h.account("ann").week!.seenAt.timeIntervalSinceNow + 300) < 5)
        // The chat of the first goes on, and the second has one of its own.
        h.began("b", "bob"); h.chat("b", nil)
        equal(Dictionary(uniqueKeysWithValues: h.state.chats.map { ($0.id, $0.account) }), ["a": ann, "b": h.account("bob").id])
        // Only of the one who is signed in it is said that something runs out.
        equal(h.state.runsOutFirst?.account, h.account("bob").id); equal(h.state.usage.week?.usedPercent, 7)
        // Signing in again goes on with the same log.
        h.claude("ann", numbers: limits(week: 44), age: 5); k.step(isOpen: false)
        equal(h.account("ann").week?.usedPercent, 44); equal(h.account("bob").week?.usedPercent, 7); equal(h.account("bob").signedIn, false); equal(h.logs.count, 2)
        let hub = Hub(home: h.path); _ = hub.read(); equal(hub.curve(account: ann, limit: "weekly_all").map(\.used), [40, 44]); equal(hub.curve(account: "x", limit: "y").count, 0)
        // Another reset is one, though as much is used.
        h.claude("ann", numbers: limits(week: 44, reset: reset + 7 * day), age: 4); k.step(isOpen: false)
        equal(h.logs.map { l in (try? String(contentsOfFile: h.path + "/\(kept)/" + l, encoding: .utf8))?.split(separator: "\n").count }.sorted { $0! < $1! }, [1, 3])
    }),
    ("switch: the Claude app has a login of its own", {
        let h = Home(), app = "Library/Application Support/Claude/claude-code-sessions/", k = h.keeper(h.program(limits(week: 70)))
        h.claude("ann", numbers: limits(week: 40), age: 300); h.write(app + "ann/org-ann/local_1.json", "{"); h.chat("a", Script(), ["entrypoint": "claude-desktop", "hostSessionId": "local_1"])
        let ann = h.account("ann"); equal(h.accounts.count, 1); equal(ann.week?.usedPercent, 40); equal(ann.places.count, 2); equal(h.state.chats.map(\.account), [ann.id])
        k.step(isOpen: false); h.age(app + "ann/org-ann/local_1.json", 100)
        // Somebody else signs in there, while `claude` is still the first one's: its chats are its own, and no number goes to it. The file that both write is not trusted.
        h.write(app + "bob/org-bob/local_2.json", "{"); h.chat("b", Script(), status: "busy", ["entrypoint": "claude-desktop", "hostSessionId": "local_2"]); h.claude("ann", numbers: limits(week: 99), age: 1)
        var all = h.accounts; equal(all.count, 2); equal(all.map(\.signedIn), [true, true]); let bob = all.first { $0.id != ann.id }!; equal(bob.limits, nil); equal(all.first { $0.id == ann.id }?.week?.usedPercent, 40)
        equal(Dictionary(uniqueKeysWithValues: h.state.chats.map { ($0.id, $0.account) }), ["a": ann.id, "b": bob.id])
        // The program answers for its own login.
        k.step(isOpen: true, now: Date() + 1000); all = Hub(home: h.path).read(now: Date() + 1000).accounts; equal(all.first { $0.id == ann.id }?.week?.usedPercent, 70); equal(all.first { $0.id == bob.id }?.limits, nil)
        // A chat that stands under both is nobody's.
        h.write(app + "ann/org-ann/local_2.json", "{"); equal(h.state.chats.first { $0.id == "b" }?.account, .some(nil))
    }),
    ("switch: only in the Claude app, whose own history has the numbers of whoever is signed in there", {
        let h = Home(), k = h.keeper(h.program(limits(week: 70)))
        h.claude("ann", numbers: limits(week: 40, five: 8, model: 20), age: 2 * hour); h.began("old", "bob"); h.app([(3 * hour, "org-ann", ["fh": 5, "sd": 39])])
        equal(h.accounts.count, 2); let ann = h.account("ann"), hub = Hub(home: h.path); func bob(_ now: Date = Date()) -> Account { Hub(home: h.path).read(now: now).accounts.first { $0.id != ann.id }! }
        equal(ann.places.count, 2); equal(ann.week?.usedPercent, 40); equal(bob().signedIn, false); equal(bob().limits, nil); k.step(isOpen: false); _ = hub.read(); _ = hub.hasChanged(); check(!hub.hasChanged())
        // Somebody else signs in there: seen at once, before any chat, and no number of one gets under the other. Money and what is not known is left out.
        h.app([(3 * hour, "org-ann", ["fh": 5, "sd": 39]), (hour, "org-ann", ["fh": 9, "sd": 41, "xu": 0]), (minute, "org-bob", ["fh": 33, "oa": 0, "cw": 0, "xu": 77])])
        check(hub.hasChanged()); equal(bob().signedIn, true); equal(bob().state, .known); equal(bob().limits?.map(\.usedPercent), [33]); equal(bob().limits?.first?.name, ann.limits?.first { $0.length == 18000 }?.name)
        equal(h.account("ann").places.count, 1); equal(h.account("ann").week?.usedPercent, 41); equal(h.account("ann").limits?.count, 3)
        // The reset that was seen before still holds.
        equal(h.account("ann").week?.resetsAt, ann.week?.resetsAt); equal(h.account("ann").week?.state, .old)
        // What `claude` writes now is not trusted, but it is asked.
        h.claude("ann", numbers: limits(week: 99), age: 1); equal(h.account("ann").week?.usedPercent, 41)
        equal(k.step(isOpen: true), "claude"); equal(h.account("ann").week?.usedPercent, 70); equal(bob().limits?.map(\.usedPercent), [33]); equal(h.logs.count, 2)
        // Nobody told its reset: old at first, and over for sure after five hours.
        equal(bob(Date() + hour).state, .old); check(bob(Date() + hour).limits?.first?.seenAt != nil); let later = bob(Date() + 6 * hour).limits?.first; equal(later?.state, .startsAnew); equal(later?.usedPercent, nil); equal(later?.resetsAt, nil)
        // It stays when the app has forgotten it.
        h.app([]); equal(bob().limits?.map(\.usedPercent), [33]); h.write(history, "{"); equal(bob().limits?.map(\.usedPercent), [33])
    }),
    ("switch: a workspace in the app's history that is of nobody, or of two, gives its numbers to nobody", {
        var h = Home(); h.claude("ann", numbers: limits(week: 40), age: 300); h.app([(minute, "org-new", ["sd": 90])])
        equal(h.accounts.count, 1); equal(h.account("ann").places.count, 1); equal(h.account("ann").limits, nil)
        h = Home(); h.claude("ann"); h.began("a", "ann", org: "-x"); h.write(".claude/projects/-work-shop/b.jsonl", #"{"type":"session-owner","accountUuid":"bob","organizationUuid":"org-ann-x"}"# + "\n" + Script().text)
        h.app([(minute, "org-ann-x", ["sd": 90])]); equal(h.accounts.count, 3); equal(h.accounts.map(\.limits), [nil, nil, nil])
        // Less than before: it was given back, and nobody knows when it ends now. A reset that has passed is not taken over.
        h = Home(); h.claude("ann", numbers: limits(week: 60, five: 50, fiveReset: Date() - hour), age: 2 * hour); h.app([(minute, "org-ann", ["sd": 10, "fh": 55])])
        equal(h.account("ann").limits?.map(\.usedPercent), [55, 10]); equal(h.account("ann").limits?.map(\.resetsAt), [nil, nil])
        for junk in ["", "[]", #"{"samples":5}"#, #"{"samples":[5,{"t":"x","org":"org-ann"},{"t":\#(Int(Date().timeIntervalSince1970 * 1000)),"org":"org-ann","u":{"sd":-4,"fh":"x"}},{"t":\#(Int((Date() + day).timeIntervalSince1970 * 1000)),"org":"org-ann","u":{"sd":88}}]}"#] {
            h = Home(); h.claude("ann", numbers: limits(week: 40)); h.write(history, junk); equal(h.account("ann").week?.usedPercent, 40)
        }
    }),
    ("switch: before, during and after a question the answer counts only for the one it was asked for", {
        // Before: the answer is the new one's.
        var h = Home(), k = h.keeper(h.program(limits(week: 70)))
        h.claude("ann", numbers: limits(week: 40), age: 300); k.step(isOpen: false); h.claude("bob"); equal(k.step(isOpen: true), "claude")
        equal(h.account("bob").week?.usedPercent, 70); equal(h.account("ann").week?.usedPercent, 40)
        // During and after: to whom the number belongs nobody knows. Signing out alone is the same.
        for next in ["bob", nil] {
            for isAfter in [false, true] {
                h = Home(); h.claude("ann", numbers: limits(week: 40), age: 3000); h.ready(next)
                let swap = "cp \"$HOME/next.json\" \"$HOME/.claude.json\""
                k = h.keeper(h.program(limits(week: 70), during: isAfter ? ":" : swap, after: isAfter ? "sleep 0.3; \(swap)" : ":")); k.pause = 1
                equal(k.step(isOpen: true), "claude"); equal(h.asked.count, 1); equal(h.account("ann").week?.usedPercent, 40); equal(h.accounts.count, next == nil ? 1 : 2)
                if next != nil { equal(h.account("bob").limits, nil); check(!h.logs.contains { h.read(kept + "/" + $0)!.contains("\"used\":70") }) }
            }
        }
        // There and back again while it was asked, or a profile that is half-written afterwards.
        h = Home(); h.claude("ann"); h.write("half.json", #"{"oauthAccount": {"accountUu"#); k = h.keeper(h.program(limits(week: 70), during: "cp \"$HOME/half.json\" \"$HOME/.claude.json\"")); k.step(isOpen: true)
        equal(h.logs, [])
    }),
    ("switch: one user goes from one workspace to another", {
        let h = Home(), k = h.keeper()
        h.claude("ann", org: "1", numbers: limits(week: 40), age: 300); k.step(isOpen: false)
        // The numbers in the profile name only the user.
        h.claude("ann", org: "2", numbers: limits(week: 40), age: 300)
        for _ in 0..<2 { equal(h.accounts.count, 2); equal(h.accounts.filter(\.signedIn).map(\.state), [.notKnown]); equal(h.accounts.filter { !$0.signedIn }.map { $0.week?.usedPercent }, [40]); k.step(isOpen: false) }
        h.claude("ann", org: "2", numbers: limits(week: 5), age: -1); equal(h.accounts.filter(\.signedIn).map { $0.week?.usedPercent }, [5])
    }),
    ("the same account in two folders is one", {
        let h = Home(); h.claude("ann", numbers: limits(week: 40), age: 3000); h.claude("ann", numbers: limits(week: 41), folder: ".claude-two")
        equal(h.accounts.count, 1); equal(h.account("ann").places, [h.path + "/.claude", h.path + "/.claude-two"]); equal(h.account("ann").week?.usedPercent, 41)
        h.login(); h.login(".codex-two"); h.codex("a", workspace: "cy", [(3000, week(22))]); h.codex("b", workspace: "cy", [(60, week(23))], folder: ".codex-two")
        equal(h.accounts.count, 2); equal(h.accounts[1].places.count, 2); equal(h.accounts[1].week?.usedPercent, 23)
        // It is asked once, not once a folder.
        h.claude("ann"); h.claude("ann", folder: ".claude-two"); let k = h.keeper(h.program(limits(week: 50))); equal(k.step(isOpen: true), "claude"); equal(k.step(isOpen: true), nil); equal(h.asked.count, 1)
    }),
    ("codex: only a week, an entry without windows, other limits, and lengths of any kind", {
        let h = Home(); h.login()
        let none: [String: Any] = ["limit_id": "premium", "primary": NSNull(), "secondary": NSNull(), "plan_type": NSNull()]
        h.codex("a", user: "u", workspace: "cy", [(300, week(20)), (200, week(21)), (100, none)])
        var a = h.accounts; equal(a.count, 1); equal(a[0].limits?.map(\.name), ["Weekly"]); equal(a[0].limits?.map(\.usedPercent), [21]); equal(a[0].plan, "pro"); equal(a[0].signedIn, true); equal(a[0].address, nil)
        // Only that entry: nothing is known, and no line is made of it.
        let k = Home(); k.login(); k.codex("a", workspace: "cy", [(100, none)]); equal(k.accounts.map(\.state), [.notKnown]); equal(k.accounts[0].limits, nil)
        // Another model's limit beside it, with a name of its own, and both far from the end of a long log.
        var both = week(30, minutes: 300, reset: Date() + hour); both["secondary"] = week(31)["primary"]
        var spark = week(9, id: "codex_bengalfox"); spark["limit_name"] = "GPT-5.3-Codex-Spark"
        h.codex("b", user: "u", workspace: "cy", [(50, both), (40, spark)]); a = h.accounts
        equal(a[0].limits?.map(\.name), ["5h", "Weekly", "Spark"]); equal(a[0].limits?.map(\.usedPercent), [30, 31, 9]); equal(a[0].limits?.last?.scope, "GPT-5.3-Codex-Spark")
        let path = ".codex/sessions/2026/03/02/rollout-b.jsonl"
        h.write(path, h.read(path)! + String(repeating: #"{"type":"x","v":"\#(String(repeating: "y", count: 50_000))"}"# + "\n", count: 20)); equal(h.accounts[0].limits?.map(\.usedPercent), [30, 31, 9])
        // The plan lost its 5-hour limit: then it is gone. A month is a month.
        h.codex("c", user: "u", workspace: "cy", [(20, week(33, minutes: 43_200))]); equal(h.accounts[0].limits?.map(\.name), ["Monthly", "Spark"])
        var odd = week(5); odd["primary"] = ["used_percent": 5, "resets_in_seconds": 600]; h.codex("d", user: "u", workspace: "cy", [(10, odd)])
        a = h.accounts; equal(a[0].limits?.first?.length, nil); equal(a[0].limits?.first?.name, "Usage"); check(abs(a[0].limits![0].resetsAt!.timeIntervalSinceNow - 590) < 5)
    }),
    ("codex: two accounts one after the other in one folder, and one nobody can name", {
        let h = Home(); h.login(); h.codex("a", workspace: "cy", [(9000, week(80))]); h.codex("b", workspace: "dee", [(60, week(3))])
        equal(h.accounts.map { [$0.signedIn ? 1 : 0, $0.week?.usedPercent] }, [[1, 3], [0, 80]])
        // In a team several share a workspace: there the user counts, too.
        let t = Home(); t.login(); t.codex("a", user: "u1", workspace: "w", [(9000, week(80, plan: "team"))]); t.codex("b", user: "u2", workspace: "w", [(60, week(3, plan: "team"))]); equal(t.accounts.map { $0.week?.usedPercent }, [3, 80])
        // Nobody is named: only what came after the last sign-in is certain.
        let k = Home(); k.login(age: 100); k.codex("a", [(500, week(80))]); equal(k.accounts.count, 1); equal(k.accounts[0].limits, nil); equal(k.accounts[0].signedIn, true)
        k.codex("b", [(50, week(4))]); equal(k.accounts.count, 1); equal(k.accounts[0].week?.usedPercent, 4)
        // With its log, too.
        k.keeper().step(isOpen: false); unlink(k.path + "/.codex/sessions/2026/03/02/rollout-b.jsonl"); equal(k.accounts[0].week?.usedPercent, 4); k.login(age: 0); equal(k.accounts[0].limits, nil)
        unlink(k.path + "/.codex/auth.json"); equal(k.accounts, []); unlink(h.path + "/.codex/auth.json"); equal(h.accounts.map(\.signedIn), [false, false])
        // An API key has no limits, and whatever was logged before it belongs to somebody else.
        let p = Home(); p.login(); p.codex("a", [(50, NSNull())]); equal(p.accounts[0].limits, nil)
    }),
    ("chats: the other account shows up with its chats before it has a number, and leaves after quiet days", {
        let h = Home(); h.claude("ann", numbers: limits(week: 40)); h.began("old", "bob"); h.age(".claude/projects/-work-shop/old.jsonl", 20 * day)
        equal(h.accounts.count, 2); equal(h.accounts.map(\.signedIn), [true, false]); equal(h.accounts[1].state, .notKnown); check(abs(h.accounts[1].usedAt!.timeIntervalSinceNow + 20 * day) < 60)
        h.write(".config/autopilot-app/config.json", #"{"accountQuietDays": 10}"#); equal(h.accounts.count, 1)
        // The one who is signed in stays, however quiet.
        h.claude("ann", numbers: limits(week: 40), age: 50 * day); equal(h.accounts.count, 1)
        // A transcript that says nothing of its owner has none.
        h.write(".config/autopilot-app/config.json", "{}"); h.chat("x", Script()); equal(h.state.chats.map(\.account), [nil])
    }),
    ("asking: only when a number is old and somebody looks or the tool works, and never more than one", {
        let h = Home(), k = h.keeper(h.program(limits(week: 50)))
        let f = Home(); f.claude("ann", numbers: limits(week: 40)); equal(f.keeper(f.program(limits(week: 50))).step(isOpen: true), nil); equal(f.asked, [])
        h.claude("ann", numbers: limits(week: 40), age: 1000); equal(k.step(isOpen: false), nil); equal(h.asked, [])
        h.chat("a", nil, status: "idle"); equal(k.step(isOpen: false), nil); h.chat("a", nil, status: "busy", ["pid": 999_999]); equal(k.step(isOpen: false), nil)
        h.chat("a", nil, status: "busy"); equal(k.step(isOpen: false), "claude"); equal(k.step(isOpen: true), nil); equal(h.asked.count, 1); equal(h.account("ann").week?.usedPercent, 50)
        // No prompt, no hooks, and nothing set for the usual place.
        check(h.asked[0].contains("get_usage") && h.asked[0].contains("disableAllHooks") && h.asked[0].hasSuffix("dir=none"), h.asked[0])
        // Another folder is named. Two that are old go one after the other, the one that is known the least first.
        h.claude("bob", folder: ".claude-work"); h.claude("cat", numbers: limits(week: 1), age: 2000, folder: ".claude-x")
        equal(k.step(isOpen: true), "claude"); check(h.asked.last!.hasSuffix("dir=" + h.path + "/.claude-work")); equal(h.asked.count, 2); k.step(isOpen: true); check(h.asked.last!.hasSuffix("/.claude-x")); equal(k.step(isOpen: true), nil)
        // After a reset a fresh number is asked for at once.
        let j = Home(), l = j.keeper(j.program(limits(week: 0))); j.claude("ann", numbers: limits(week: 40, reset: Date() - 5), age: 60); equal(l.step(isOpen: true), "claude"); equal(j.account("ann").week?.usedPercent, 0); equal(j.account("ann").week?.state, .known)
        // Nobody is signed in: nobody is asked.
        let n = Home(); n.claude(nil); equal(n.keeper(n.program(limits(week: 50))).step(isOpen: true), nil); equal(n.asked, [])
    }),
    ("asking: a failure changes nothing, and it waits longer each time", {
        let h = Home(), now = Date(); h.claude("ann", numbers: limits(week: 40), age: 3000)
        let bad: [() -> [String: String]] = [
            { [:] }, { ["claude": h.path + "/none"] }, { h.program(nil, available: false) }, { h.program(["five_hour": "x", "limits": 5]) }, { h.script("claude", "exit 1"); return ["claude": h.path + "/claude"] },
            { h.script("claude", "echo '{'; echo; echo '[]'; echo '{\"type\":\"control_response\"}'"); return ["claude": h.path + "/claude"] }, { h.script("claude", "head -c 5000000 /dev/zero"); return ["claude": h.path + "/claude"] }]
        for make in bad { h.keeper(make()).step(isOpen: true, now: now); let l = h.account("ann").week!; equal(l.usedPercent, 40); equal(l.state, .old) }
        // It hangs: after its time it is over, and nothing of it is left.
        h.script("claude", "echo $$ > \"$HOME/pid\"\nsleep 60 & wait\n"); let k = h.keeper(["claude": h.path + "/claude"]); k.patience = 0.5
        var times: [Bool] = []
        for minutes in [0.0, 0.9, 1.1, 2, 3.2, 7.3] { times.append(k.step(isOpen: true, now: now + minutes * minute) != nil) }
        equal(times, [true, false, true, false, true, true]); check(kill(pid_t(h.read("pid")!.trimmingCharacters(in: .whitespacesAndNewlines))!, 0) != 0)
        // Then it works again.
        k.patience = 10; _ = h.program(limits(week: 60)); equal(k.step(isOpen: true, now: now + 3 * hour), "claude"); equal(Hub(home: h.path).read(now: now + 3 * hour).accounts[0].week?.usedPercent, 60)
        equal(h.logs.count, 1)
    }),
    ("asking codex: for the account it names, before and after", {
        func one(_ used: Double) -> [String: Any] { ["usedPercent": used, "windowDurationMins": 10080, "resetsAt": Int(Date().timeIntervalSince1970 + day)] }
        /// `mails`: the address it names before and after the limits.
        func stand(_ h: Home, workspace: Any, mails: [String], plan: String = "pro", _ used: Double = 60) -> [String: String] {
            func said(_ id: Int, _ r: Any) -> String { String(decoding: try! JSONSerialization.data(withJSONObject: ["id": id, "result": r], options: .withoutEscapingSlashes), as: UTF8.self) }
            func who(_ n: Int) -> [String: Any] { ["account": ["type": "chatgpt", "email": mails[n] + "@example.org", "planType": plan, "workspaceName": NSNull()]] }
            h.script("codex", """
            echo "$* home=${CODEX_HOME-none}" >> "$HOME/asked"
            while read l; do echo "$l" >> "$HOME/lines"; case "$l" in
              *'"id":1'*) echo '{"method":"note","params":{}}'; echo '\(said(1, ["x": 1]))' ;;
              *'"id":2'*) echo '\(said(2, who(0)))' ;;
              *'"id":3'*) echo '\(said(3, ["accountId": workspace, "rateLimits": ["primary": one(1)], "rateLimitsByLimitId": ["codex": ["limitId": "codex", "primary": one(used), "planType": plan], "premium": ["primary": NSNull()]]]))' ;;
              *'"id":4'*) echo '\(said(4, who(1)))' ;;
            esac; done
            """)
            return ["codex": h.path + "/codex"]
        }
        let h = Home(); h.login(); h.codex("a", workspace: "cy", [(3000, week(22))])
        equal(h.keeper(stand(h, workspace: "cy", mails: ["cy", "cy"])).step(isOpen: true), "codex")
        equal(h.accounts.count, 1); equal(h.account("cy").week?.usedPercent, 60); equal(h.asked, ["app-server --listen stdio:// home=none"]); check(!h.read("lines")!.contains("turn") && !h.read("lines")!.contains("login"))
        // Somebody else signed in, and did nothing yet: a new one, and the first is as it was.
        h.codex("a", workspace: "cy", [(3000, week(22))]); h.login(age: 0); let then = Date() + 2000
        equal(h.keeper(stand(h, workspace: "dee", mails: ["dee", "dee"], 2)).step(isOpen: true, now: then), "codex")
        let now = Hub(home: h.path).read(now: then); equal(now.accounts.map { [$0.signedIn ? 1 : 0, $0.week?.usedPercent] }, [[1, 2], [0, 60]])
        // In the middle of the answer, or a team in which nobody knows who it is.
        for (workspace, mails, plan) in [("cy", ["cy", "dee"], "pro"), ("w", ["cy", "cy"], "team")] {
            let k = Home(); k.login(age: 0); k.codex("a", user: "u", workspace: workspace, [(3000, week(22, plan: plan))]); k.keeper(stand(k, workspace: workspace, mails: mails, plan: plan)).step(isOpen: true); equal(k.accounts.count, 1); equal(k.accounts[0].week?.usedPercent, 22)
        }
        let t = Home(); t.login(); t.codex("a", user: "u", workspace: "w", [(3000, week(22, plan: "team"))]); t.keeper(stand(t, workspace: "w", mails: ["cy", "cy"], plan: "team")).step(isOpen: true); equal(t.accounts.count, 1); equal(t.account("cy").week?.usedPercent, 60)
        // Another folder is named, and turns out to be the same account.
        let two = Home(); two.login(); two.codex("a", workspace: "cy", [(60, week(22))]); two.login(".codex-two"); equal(two.accounts.count, 2)
        two.keeper(stand(two, workspace: "cy", mails: ["cy", "cy"])).step(isOpen: true); check(two.asked[0].hasSuffix("home=" + two.path + "/.codex-two")); equal(two.accounts.count, 1); equal(two.accounts[0].places.count, 2)
        // It cannot say who it is.
        let u = Home(); u.login(); u.keeper(stand(u, workspace: NSNull(), mails: ["cy", "cy"])).step(isOpen: true); equal(u.accounts.count, 1); equal(u.accounts[0].week?.usedPercent, 60)
    }),
    ("log: a line when something changed or ten minutes passed, and broken ones harm nothing", {
        let h = Home(), k = h.keeper()
        for (age, used) in [(3000.0, 10.0), (2900, 10), (2300, 10), (2200, 11), (2100, 11)] { h.claude("ann", numbers: limits(week: used), age: age); k.step(isOpen: false) }
        let name = kept + "/" + h.logs[0], good = h.read(name)!
        equal(good.split(separator: "\n").count, 3)
        for odd in ["{\n", "\n\n[]\n", "{\"at\":1e300,\"limits\":[],\"groups\":[]}\n", good.replacingOccurrences(of: "\"used\":1", with: "\"used\":-1"), String(repeating: "x", count: 100_000) + "\n", "\u{0}\n"] {
            h.write(name, good + odd); equal(h.account("ann").week?.usedPercent, 11)
        }
        h.write(name, "{"); equal(h.account("ann").week?.usedPercent, 11)
        for odd in ["", "{", "[]", #"{"accounts": {"../../x": {"who": {"id": "../../x", "tool": "claude", "isNamed": true}, "used": 1, "logged": 1}}, "places": {}}"#, #"{"accounts": 5, "places": 5}"#] {
            h.write(kept + "/accounts.json", odd); equal(h.accounts.count, 1); k.step(isOpen: false); equal(h.accounts.count, 1); equal(h.account("ann").week?.usedPercent, 11)
        }
        // Only what is ours is written to.
        let l = Home(); l.claude("ann", numbers: limits(week: 10)); l.keeper().step(isOpen: false); let mine = l.path + "/" + kept + "/" + l.logs[0]; l.write("other", "mine\n"); unlink(mine); symlink(l.path + "/other", mine); l.claude("ann", numbers: limits(week: 12), age: 1); l.keeper().step(isOpen: false); equal(l.read("other"), "mine\n")
    }),
    ("strange and broken files of the tools harm nothing", {
        let h = Home()
        let deep: Any = (0..<40).reduce("x" as Any) { a, _ in ["limits": a] }
        for any in ["x", 5, NSNull(), [1], ["utilization": 5], ["fetchedAtMs": 1e300, "accountUuid": "ann", "utilization": limits(week: 5)], ["fetchedAtMs": Int(Date().timeIntervalSince1970 * 1000), "accountUuid": 5, "utilization": limits(week: 5)],
                    ["fetchedAtMs": Int(Date().timeIntervalSince1970 * 1000), "accountUuid": "ann", "utilization": deep], ["fetchedAtMs": Int(Date().timeIntervalSince1970 * 1000), "accountUuid": "ann", "utilization": ["limits": [5, "x"], "seven_day": ["utilization": -5, "resets_at": "soon"]]],
                    ["fetchedAtMs": Int(Date().timeIntervalSince1970 * 1000), "accountUuid": "ann", "utilization": ["limits": [["kind": "weekly_all", "percent": 1e200, "resets_at": 5], ["kind": 5], ["percent": true, "kind": "session"]]]]] as [Any] {
            h.write(".claude.json", json: ["oauthAccount": ["accountUuid": "ann", "emailAddress": 5, "planDisplayName": ["x"]], "cachedUsageUtilization": any])
            equal(h.accounts.count, 1); check((h.accounts[0].limits ?? []).isEmpty, "\(any)"); h.keeper().step(isOpen: false)
        }
        // Without whose they are, numbers are nobody's.
        h.write(".claude.json", json: ["oauthAccount": ["accountUuid": "ann"], "cachedUsageUtilization": ["fetchedAtMs": Int(Date().timeIntervalSince1970 * 1000), "utilization": limits(week: 5)]]); equal(h.accounts[0].limits, nil)
        for text in ["", "{", "[]", "\u{0}", #"{"oauthAccount": 5}"#, #"{"oauthAccount": {"accountUuid": ""}}"#] { let k = Home(); k.write(".claude.json", text); equal(k.accounts, []) }
        // A kind of limit that nobody knew yet has its name and no length.
        let m = Home(); m.claude("ann", numbers: ["limits": [["kind": "monthly/x", "percent": 5]] + (0..<100).map { ["kind": "k\($0)", "percent": 1] }]); equal(m.account("ann").limits?.count, 20); check(m.account("ann").limits!.contains { $0.name == "monthly-x" && $0.length == nil && $0.usedPercent == 5 })
        let c = Home(); c.login()
        for (n, text) in ["", "{", "[]\n", "\n\n", #"{"type":"session_meta","payload":5}"# + "\n" + #"{"payload":{"type":"token_count","rate_limits":5}}"# + "\n", #"{"type":"session_meta","payload":{"creator_account_id":7}}"# + "\n" + #"{"timestamp":"x","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":5}}}}"# + "\n",
                                   #"{"timestamp":"2026-03-02T00:00:00Z","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":5,"window_minutes":1e300,"resets_at":-1}}}}"# + "\n"].enumerated() { c.write(".codex/sessions/2026/03/02/rollout-\(n).jsonl", text) }
        c.write(".codex/sessions/x/y/z", ""); c.write(".codex/sessions/2026/03/02/other.jsonl", "x")
        equal(c.accounts.count, 1); equal(c.accounts[0].limits, nil); c.keeper().step(isOpen: false)
    }),
    ("pace: any length, from the log, and what was given back in the middle", {
        // (at in hours before now, used) of a limit with this length and time left, both in hours.
        func paces(_ rows: [(Double, Double)], _ minutes: Int, left: Double) -> Limit {
            let h = Home(), k = h.keeper(), reset = Date() + left * hour; h.login()
            for r in rows { h.codex("a", workspace: "cy", [(r.0 * hour, week(r.1, minutes: minutes, reset: reset))]); k.step(isOpen: false) }
            return h.accounts[0].limits![0]
        }
        // Five hours: 60% in three, so it is over in two and the reset is in two: just before.
        var l = paces([(0.02, 65)], 300, left: 2); equal(l.pace?.lastsUntilReset, false); check(abs(l.pace!.usedUpAt!.timeIntervalSinceNow - 1.6 * hour) < 300, "\(l.pace!)")
        l = paces([(0.02, 30)], 300, left: 2); equal(l.pace?.lastsUntilReset, true); equal(l.pace?.usedUpAt, nil)
        // Too early to say, in proportion to its length.
        equal(paces([(0.02, 30)], 300, left: 4.8).pace, nil); equal(paces([(0.02, 30)], 10080, left: 150).pace, nil)
        // Thirty days, no longer a week at most.
        l = paces([(0.02, 50)], 43_200, left: 20 * 24); check(abs(l.pace!.usedUpAt!.timeIntervalSinceNow - 10 * day) < hour); equal(l.pace?.percentPerDay, 5)
        // The last hours can say something else than the whole.
        l = paces([(5, 20), (3, 25), (0.02, 40)], 10080, left: 84); equal(l.pace?.lastsUntilReset, true); check(abs(l.recentPace!.percentPerDay - 96) < 2, "\(l.recentPace!)"); equal(l.recentPace?.lastsUntilReset, false)
        // It was given back a day and a half ago: since then 30%, not since the beginning.
        l = paces([(60, 70), (36, 0), (12, 20), (0.02, 30)], 10080, left: 84); check(abs(l.pace!.percentPerDay - 20) < 0.3, "\(l.pace!)"); check(abs(l.pace!.from.timeIntervalSinceNow + 36 * hour) < 60)
        // Used up: at the time it was seen, whatever the pace.
        l = paces([(1, 100)], 10080, left: 84); equal(l.pace?.usedUpAt.map { abs($0.timeIntervalSince(l.seenAt)) < 2 }, true)
        // A limit whose length nobody says.
        let h = Home(), k = h.keeper()
        for (age, used) in [(30 * hour, 10.0), (60, 40)] { h.claude("ann", numbers: ["limits": [["kind": "extra", "percent": used, "resets_at": iso(Date() + 5 * day)]]], age: age); k.step(isOpen: false) }
        l = h.account("ann").limits![0]; equal(l.length, nil); check(abs(l.pace!.percentPerDay - 24) < 0.5, "\(l.pace!)")
    }),
    ("first: the limit that runs out first, of any account that is signed in", {
        let h = Home(); h.login()
        h.claude("ann", numbers: limits(week: 50, reset: Date() + 4 * day)); h.codex("a", workspace: "cy", [(60, week(20, reset: Date() + 4 * day))])
        // 50% in three days lasts three more, and the reset is in four.
        var f = h.state.runsOutFirst!; equal(f.account, h.account("ann").id); equal(f.limit, "weekly_all"); check(abs(f.at!.timeIntervalSinceNow - 3 * day) < hour)
        h.codex("a", workspace: "cy", [(60, week(90, reset: Date() + 4 * day))]); f = h.state.runsOutFirst!; equal(f.account, h.accounts.first { $0.tool == "codex" }!.id); check(f.at!.timeIntervalSinceNow < 10 * hour)
        // One that is gone already comes before all others, and one that starts anew does not count.
        h.claude("ann", numbers: limits(week: 100, reset: Date() + 4 * day)); equal(h.state.runsOutFirst?.account, h.account("ann").id); h.claude("ann", numbers: limits(week: 100, reset: Date() - 1)); equal(h.state.runsOutFirst?.account, h.accounts.first { $0.tool == "codex" }!.id)
        // A tool that nobody used for a day comes only when there is no other.
        h.claude("ann", numbers: limits(week: 9, reset: Date() + day)); h.codex("a", workspace: "cy", [(2 * day, week(100))]); equal(h.state.runsOutFirst?.account, h.account("ann").id); h.claude(nil); equal(h.state.runsOutFirst?.limit, "codex/10080")
        // None runs out: the one that is used the most, without a time.
        h.claude("ann", numbers: limits(week: 9, five: 12, reset: Date() + day)); h.codex("a", workspace: "cy", [(60, week(11, reset: Date() + day))]); f = h.state.runsOutFirst!; equal(f.limit, "session"); equal(f.at, nil)
        // The other account ran out before it was signed out: that stops nobody.
        h.claude("ann", numbers: limits(week: 100)); h.keeper().step(isOpen: false); h.claude("bob", numbers: limits(week: 30, reset: Date() + day)); f = h.state.runsOutFirst!; equal(f.account, h.account("bob").id)
    }),
    ("following: a sign-in, a sign-out and a new reading are noticed, other changes of the profile are not", {
        let h = Home(); h.claude("ann", numbers: limits(week: 40)); let hub = Hub(home: h.path); _ = hub.read(); _ = hub.hasChanged(); equal(hub.hasChanged(), false)
        h.write(".claude.json", h.read(".claude.json")!.replacingOccurrences(of: "\"projects\":{}", with: "\"projects\":{},\"x\":1")); equal(hub.hasChanged(), false)
        h.claude("bob"); equal(hub.hasChanged(), true); equal(hub.hasChanged(), false); h.claude(nil); equal(hub.hasChanged(), true)
        h.claude("bob", numbers: limits(week: 3)); _ = hub.hasChanged(); h.keeper().step(isOpen: false); equal(hub.hasChanged(), true); equal(hub.hasChanged(), false)
        h.login(); equal(hub.hasChanged(), true); h.claude("ann", folder: ".claude-work"); equal(hub.hasChanged(), true); equal(hub.hasChanged(), false)
    }),
    ("the login files are never opened, and nothing is written but in the app's own folder", {
        let h = Home(); h.claude("ann", numbers: limits(week: 40)); h.login(); h.codex("a", workspace: "cy", [(60, week(20))])
        let rules = "(version 1)(allow default)(deny file-read-data (regex #\"auth[.]json$\") (with send-signal SIGKILL))(deny file-write* (subpath \"\(h.real)\") (with send-signal SIGKILL))"
        check(run(["-p", rules, "/bin/cat", h.real + "/.codex/auth.json"], "/usr/bin/sandbox-exec").0 != 0)
        equal(run(["-p", rules, tool, "--json", "--home", h.real], "/usr/bin/sandbox-exec").0, 0)
        let before = (h.files(".claude"), h.files(".codex"), h.read(".claude.json")); h.keeper().step(isOpen: true); check(before == (h.files(".claude"), h.files(".codex"), h.read(".claude.json"))); equal(h.files(kept).count, 3)
    }),
]
