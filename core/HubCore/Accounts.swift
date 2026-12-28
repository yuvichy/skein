import CryptoKit
import Foundation

// Three things that are never mixed: the account (`Who`), its place (the login folder), and a reading (what was seen, and
// when). Every number comes with the account it was read for; one whose account is not certain is dropped.
// Nothing here opens `auth.json` or the Keychain, or writes a file: that does `AccountKeeper`, in `AccountBook`.

enum Tool: String, Codable, Sendable { case claude, codex }

/// An account. `id` is a hash of the tool, the user and the workspace, or of tool and folder if nobody names it.
struct Who: Codable, Equatable, Sendable {
    var id: String, tool: Tool
    /// Hash of the user: one user can have several workspaces.
    var user: String?
    /// Hash of the workspace.
    var workspace: String?
    /// false: nobody says who it is.
    var isNamed = true
    /// The workspace's, as the tool calls it. Never an e-mail address, which `address` has.
    var name: String?, plan: String?, address: String?

    init(_ tool: Tool, user: String?, workspace: String?) {
        (id, self.tool, self.user) = (Self.hash([tool.rawValue, user ?? "", workspace ?? ""]), tool, user.map { Self.hash([$0]) })
        self.workspace = workspace.map { Self.hash([$0]) }
    }

    /// Signed in, but the tool names nobody. Two folders never share such an account.
    init(_ tool: Tool, unnamed folder: String) { (id, self.tool, isNamed) = (Self.hash([tool.rawValue, "folder", folder]), tool, false) }

    static func hash(_ parts: [String]) -> String { SHA256.hash(data: Data(parts.joined(separator: "\n").utf8)).prefix(8).map { String(format: "%02x", $0) }.joined() }

    /// Claude's name for the one signed in, from its profile; nil if nobody is.
    static func claude(_ profile: JSON) -> Who? {
        guard let a = profile["oauthAccount"] as? JSON, let user = a.string("accountUuid") else { return nil }
        var w = Who(.claude, user: user, workspace: a.string("organizationUuid"))
        w.name = plain(a.string("organizationName"))
        w.plan = plain(a.string("planDisplayName")) ?? a.string("organizationType").map { $0.replacingOccurrences(of: "claude_", with: "") }
        w.address = a.string("emailAddress")
        return w
    }

    /// Whether several users share a workspace of Codex. In the plans for one person the workspace is the account.
    static func isShared(_ plan: String?) -> Bool { plan.map { !["free", "go", "plus", "pro", "prolite", "promax"].contains($0) } ?? false }

    static func codex(user: String?, workspace: String, plan: String?) -> Who {
        var w = Who(.codex, user: isShared(plan) ? user : nil, workspace: workspace)
        w.plan = plan
        return w
    }

    static func plain(_ s: String?) -> String? { s.flatMap { $0.contains("@") ? nil : Text.cut($0, 60) } }

    /// What is not known now stays as it was.
    mutating func learn(_ w: Who) { (name, plan, address, workspace) = (w.name ?? name, w.plan ?? plan, w.address ?? address, w.workspace ?? workspace) }
}

/// One limit as it was seen. `id` is its group, then what tells it from the others there, such as "codex/300".
struct Seen: Codable, Equatable, Sendable {
    var id: String, name: String, scope: String?, length: Int?, used: Double, resets: Double?

    init?(_ id: String, _ name: String? = nil, scope: String? = nil, length: Double?, used: Double?, resets: Date?) {
        guard let used else { return nil }
        (self.id, self.name) = (id, Text.cut(name ?? scope ?? LimitNames.Period(seconds: length)?.shortName ?? id, 40))
        (self.scope, self.length) = (scope.map { Text.cut($0, 60) }, length.flatMap { $0 >= 60 && $0 <= 400 * 86400 ? Int($0) : nil })
        (self.used, self.resets) = (used, resets?.timeIntervalSince1970)
        if !isSane { return nil }
    }
    /// It can be over 100: Claude lets some go on beyond it.
    var isSane: Bool { (0...1000).contains(used) && !id.isEmpty && id.count < 200 && resets.map { $0 > 1e9 && $0 < 1e10 } ?? true && length.map { $0 >= 60 } ?? true }
    var group: Substring { id.prefix { $0 != "/" } }
    /// Nothing new since then. The same reset comes a second earlier or later, as it is counted and rounded.
    func isSame(as o: Seen) -> Bool {
        var o = o
        if let a = resets, let b = o.resets, abs(a - b) < 60 { o.resets = resets }
        return self == o
    }
}

struct Sighting: Codable, Equatable, Sendable {
    var at: Double
    var limits: [Seen]
    /// Groups of which it has all there is: a limit of these that is not in it does not exist for the account. What is in
    /// neither was not told, and stays as it was seen before.
    var groups: [String]
    var isSane: Bool { at > 1e9 && at < 1e10 && limits.allSatisfy(\.isSane) }

    /// `rate_limits` of Claude, as its server sends them and as `cachedUsageUtilization` keeps them.
    static func claude(_ all: JSON, at: Date) -> Sighting? {
        let hours = 3600.0, week = 7 * 86400.0
        var limits: [Seen] = [], groups: Set<String> = []
        func add(_ kind: String, _ scope: String?, _ length: Double?, _ used: Double?, _ j: JSON) {
            guard let s = Seen(kind + (scope.map { "/" + $0 } ?? ""), scope: scope, length: length, used: used, resets: j.string("resets_at").flatMap(Times.server)) else { return }
            limits.append(s); groups.insert(kind)
        }
        let list = all["limits"] as? [JSON]
        for l in (list ?? []).prefix(20) {
            guard let kind = l.string("kind").map({ $0.replacingOccurrences(of: "/", with: "-") }) else { continue }
            let scope = l["scope"] as? JSON, model = scope?["model"] as? JSON
            add(kind, model?.string("display_name") ?? model?.string("id") ?? scope?.string("surface"),
                kind == "session" ? 5 * hours : kind.hasPrefix("weekly") ? week : nil, l.number("percent"), l)
        }
        for (key, kind, length) in [("five_hour", "session", 5 * hours), ("seven_day", "weekly_all", week)] where !groups.contains(kind) {
            // null: this plan has no such limit. Without the key nothing is known of it.
            if all[key] is NSNull { groups.insert(kind) } else if let j = all[key] as? JSON { add(kind, nil, length, j.number("utilization"), j) }
        }
        if list?.isEmpty == false { if !limits.isEmpty { groups.insert("weekly_scoped") } }
        else { for (key, model) in [("seven_day_opus", "Opus"), ("seven_day_sonnet", "Sonnet")] { if let j = all[key] as? JSON { add("weekly_scoped", model, week, j.number("utilization"), j) } } }
        return groups.isEmpty ? nil : Sighting(at: at.timeIntervalSince1970, limits: limits, groups: groups.sorted())
    }

    /// Codex's limits, from a log or from its program. `primary` can be the week: only the length says what it is. One without
    /// windows is no limit.
    static func codex(_ all: [JSON], at: Date) -> Sighting? {
        var limits: [Seen] = [], groups: [String] = []
        for b in all.prefix(20) {
            let group = (b.string("limit_id") ?? b.string("limitId") ?? "codex").replacingOccurrences(of: "/", with: "-")
            let windows = ["primary", "secondary"].compactMap { k in (b[k] as? JSON).map { (k, $0) } }
            let scope = group == "codex" ? nil : b.string("limit_name") ?? b.string("limitName") ?? group
            let seen = windows.compactMap { slot, w -> Seen? in
                let minutes = w.whole("window_minutes") ?? w.whole("windowDurationMins"), length = minutes.map { Double($0) * 60 }
                let name = scope.map { LimitNames.word($0) + (windows.count > 1 ? " " + (LimitNames.Period(seconds: length)?.afterWord ?? slot) : "") }
                return Seen("\(group)/\(minutes.map(String.init) ?? slot)", name ?? (length == nil ? "Usage" : nil), scope: scope, length: length, used: w.number("used_percent") ?? w.number("usedPercent"),
                            resets: w.time("resets_at") ?? w.time("resetsAt") ?? w.number("resets_in_seconds").flatMap { $0 >= 0 && $0 < 1e8 ? at + $0 : nil })
            }
            if !seen.isEmpty { limits += seen; groups.append(group) }
        }
        return limits.isEmpty ? nil : Sighting(at: at.timeIntervalSince1970, limits: limits, groups: groups)
    }
}

/// Finds the accounts of this Mac: in the login folders, in the chats, and in what was remembered of them. Keeps what it read of each file.
final class AccountReader {
    struct Place: Hashable {
        var tool: Tool, folder: String, isUsual: Bool
        /// Claude keeps the profile of the usual login beside its folder.
        var login: String { tool == .codex ? folder + "/auth.json" : isUsual ? folder + ".json" : folder + "/.claude.json" }
    }
    struct Found: Equatable {
        var who: Who
        /// Where it is signed in now.
        var places: [Place] = []
        /// The Claude app's folder, if it is the one who was in the app last. Nobody can be asked there.
        var app: String?
        /// From the log and from the tools' own files, oldest first.
        var readings: [Sighting] = []
        var usedAt = Date.distantPast
        var isSignedIn: Bool { !places.isEmpty || app != nil }
        /// The Claude app notes no resets. One that was seen before holds while it is to come and no less is used.
        var withResets: [Sighting] {
            var known: [String: Seen] = [:]
            return readings.map { r in
                var r = r
                for (i, s) in r.limits.enumerated() {
                    if s.resets == nil, let k = known[s.id], k.resets! > r.at, s.used >= k.used - 1 { r.limits[i].resets = k.resets }
                    if r.limits[i].resets != nil { known[s.id] = r.limits[i] }
                }
                return r
            }
        }
    }

    let home: String, book: AccountBook
    init(home: String, book: AccountBook) { (self.home, self.book) = (home, book) }

    private struct Profile { var stamp: Stamp, who: Who?, cache: (user: String, reading: Sighting)? }
    private var profiles: [String: Profile] = [:]
    private var rollouts: [String: (stamp: Stamp, log: Rollout)] = [:]
    private var owners: [String: Who] = [:]
    private var chats: (at: Date, used: [(who: Who, at: Date)]) = (.distantPast, [])
    private var history: (stamp: Stamp, samples: [Sample])?
    private var last: (stamps: [Stamp?], seen: [Who?], places: [Place]) = ([], [], [])

    func places(_ config: Config) -> [Place] {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: home)) ?? []).sorted().map { home + "/" + $0 } + config.accountPlaces.map { Paths.expand($0, home) }
        var all = [Place(tool: .claude, folder: home + "/.claude", isUsual: true), Place(tool: .codex, folder: home + "/.codex", isUsual: true)]
        for folder in names where !all.contains(where: { $0.folder == folder }) {
            let name = (folder as NSString).lastPathComponent, isNamed = config.accountPlaces.contains { Paths.expand($0, home) == folder }
            for (tool, start) in [(Tool.claude, ".claude"), (.codex, ".codex")] where isNamed || name.hasPrefix(start) {
                let p = Place(tool: tool, folder: folder, isUsual: false)
                if Stamp(p.login) != nil { all.append(p) }
            }
        }
        return all
    }

    /// Everybody known, by id. `live`: the transcripts of the chats that run.
    func look(_ config: Config, live: [String] = [], now: Date) -> [String: Found] {
        book.load()
        var all = book.memory.accounts.mapValues { Found(who: $0.who, usedAt: Date(timeIntervalSince1970: $0.used)) }
        func add(_ who: Who, _ readings: [Sighting] = [], used: Date? = nil, at place: Place? = nil) {
            var f = all[who.id] ?? Found(who: who)
            f.who.learn(who)
            f.readings += readings
            f.usedAt = max(f.usedAt, used ?? .distantPast, readings.map { Date(timeIntervalSince1970: $0.at) }.max() ?? .distantPast)
            if let place { f.places.append(place) }
            all[who.id] = f
        }
        // Nobody is named: what was seen before the login was last written can be from somebody else.
        var since: [String: Date] = [:], caches: [(place: Place, who: Who?, user: String, reading: Sighting)] = []
        let places = places(config), worked = appOwners()
        for p in places {
            switch p.tool {
            case .claude:
                let profile = profile(p)
                if let who = profile?.who { add(who, at: p) }
                if let c = profile?.cache { caches.append((p, profile?.who, c.user, c.reading)) }
            case .codex:
                let login = Stamp(p.login), logs = logs(p)
                for l in logs { if let who = l.who { add(who, l.log.readings, used: l.at) } }
                guard let login else { continue }
                if let who = signedIn(p, logs) { add(who, at: p); continue }
                add(Who(.codex, unnamed: p.folder), logs.filter { $0.who == nil }.flatMap(\.log.readings), at: p)
                since[Who(.codex, unnamed: p.folder).id] = login.modified
            }
        }
        if let worked { add(worked.who, used: worked.at) }
        for o in used(places, now) { add(o.who, used: o.at) }
        for path in live { if let who = owner(of: path) { add(who, used: Stamp(path)?.modified) } }
        // Everybody is known now. The app's samples name only the workspace: they count if it is that of one account alone.
        var app: (who: Who?, at: Double)? = worked.map { ($0.who, $0.at.timeIntervalSince1970) }
        for s in samples(now) {
            let its = all.values.filter { $0.who.tool == .claude && $0.who.workspace == s.workspace }, who = its.count == 1 ? its[0].who : nil
            if let who, let r = s.reading { add(who, [r]) }
            // Also one whom nobody knows yet can be in the app.
            if s.at > app?.at ?? 0 { app = (who ?? app?.who.flatMap { $0.workspace == s.workspace ? $0 : nil }, s.at) }
        }
        if let who = app?.who { all[who.id]!.app = appFolder }
        // The numbers in the profile name only a user. They can still be those of the one who was signed in before.
        for c in caches {
            // The app has a login of its own but shares this file, and nobody saw yet what it writes with another account.
            if let app, app.who?.user != c.user, app.at > c.reading.at - 86400 { continue }
            if let who = c.who, who.user == c.user {
                if book.isSure(c.reading.at, of: who, in: c.place.folder) { add(who, [c.reading]) }
            } else if case let its = all.values.filter({ $0.who.user == c.user }), its.count == 1 { add(its[0].who, [c.reading]) }
        }
        for (id, var f) in all {
            let from = f.who.isNamed ? 0 : since[id]?.timeIntervalSince1970 ?? .infinity
            // One from the future would never grow old.
            let logged = book.readings(id)
            f.readings = (logged + f.readings.filter { !logged.contains($0) }).filter { $0.at >= from && $0.at <= now.timeIntervalSince1970 + 60 }.sorted { $0.at < $1.at }
            all[id] = f
        }
        return all.filter { $0.value.isSignedIn || $0.value.who.isNamed && now.timeIntervalSince($0.value.usedAt) < Double(config.accountQuietDays) * 86400 }
    }

    /// Whether somebody signed in or out, or something was noted. Claude writes its profile all the time, mostly about other things.
    func hasChanged(_ config: Config) -> Bool {
        let places = places(config), stamps = places.map { Stamp($0.login) } + [Stamp(book.path), Stamp(historyPath)]
        if places == last.places, stamps == last.stamps { return false }
        let seen = places.map { $0.tool == .claude ? profile($0)?.who : nil }
        defer { last = (stamps, seen, places) }
        return places != last.places || seen != last.seen || stamps.suffix(2) != last.stamps.suffix(2) || zip(places, zip(stamps, last.stamps)).contains { $0.tool == .codex && $1.0 != $1.1 }
    }

    // MARK: Claude

    /// Who is signed in right now, read anew; nil if that cannot be said.
    static func signedIn(_ p: Place) -> Who? { Files.object(p.login).flatMap(Who.claude) }

    private func profile(_ p: Place) -> Profile? {
        guard let s = Stamp(p.login) else { profiles[p.login] = nil; return nil }
        if let known = profiles[p.login], known.stamp == s { return known }
        // A file can be half-written for a moment: then what it said before holds.
        guard let j = Files.object(p.login) else { return profiles[p.login] }
        var new = Profile(stamp: s, who: Who.claude(j), cache: nil)
        if let c = j["cachedUsageUtilization"] as? JSON, let user = c.string("accountUuid"), let at = c.time("fetchedAtMs"), let r = (c["utilization"] as? JSON).flatMap({ Sighting.claude($0, at: at) }) {
            new.cache = (Who.hash([user]), r)
        }
        profiles[p.login] = new
        return new
    }

    /// Whose a chat is: Claude notes who began it at the top of its transcript. That stays, whoever signs in later.
    func owner(of path: String) -> Who? {
        if let known = owners[path] { return known }
        guard let s = Stamp(path), let head = Files.bytes(path, 0, min(s.size, 8192)) else { return nil }
        var found: Who?
        _ = Transcript.lines(head, skipFirst: false) { line in
            guard found == nil, Transcript.has(line, "\"session-owner\""), let j = (try? JSONSerialization.jsonObject(with: Data(line))) as? JSON, j.string("type") == "session-owner",
                  let user = j.string("accountUuid") else { return }
            found = Who(.claude, user: user, workspace: j.string("organizationUuid"))
        }
        owners[path] = found
        return found
    }

    private var appFolder: String { home + "/Library/Application Support/Claude" }
    private var inApp: [String: [Who]] = [:]
    /// Whose a chat of the Claude app is. Its transcript does not say it, but the app keeps a file for each chat under
    /// `ACCOUNT/WORKSPACE/`. Only the names are looked at. nil if it stands under two.
    func owner(inApp session: String) -> Who? { inApp[session].flatMap { $0.count == 1 ? $0[0] : nil } }

    /// Looks through that folder; returns who worked in the app last.
    private func appOwners() -> (who: Who, at: Date)? {
        let root = appFolder + "/claude-code-sessions"
        var newest: (who: Who, at: Date)?
        inApp = [:]
        for user in Files.names(in: root) {
            for workspace in Files.names(in: root + "/" + user) {
                let folder = "\(root)/\(user)/\(workspace)", who = Who(.claude, user: user, workspace: workspace)
                for name in Files.names(in: folder) where name.hasPrefix("local_") && name.hasSuffix(".json") {
                    guard let s = Stamp(folder + "/" + name) else { continue }
                    inApp[String(name.dropLast(5)), default: []].append(who)
                    if s.modified > newest?.at ?? .distantPast { newest = (who, s.modified) }
                }
            }
        }
        return newest
    }

    private struct Sample { var at: Double, workspace: String, reading: Sighting? }
    private var historyPath: String { appFolder + "/plan-usage-history.json" }

    /// What the Claude app noted of the limits in the last eight days, for a chart of its own: when it starts, when somebody else
    /// signs in, and every 15 minutes for a day after its icon in the menu bar was opened. No resets, and no week of one model.
    private func samples(_ now: Date) -> [Sample] {
        guard let s = Stamp(historyPath) else { history = nil; return [] }
        if history?.stamp != s, let all = Files.object(historyPath)?["samples"] as? [JSON] {
            history = (s, all.compactMap { j in
                guard let at = j.time("t"), let workspace = j.string("org") else { return nil }
                let u = j["u"] as? JSON ?? [:], limits = [("five_hour", "fh"), ("seven_day", "sd")].compactMap { name, short in u.number(short).map { (name, ["utilization": $0]) } }
                return Sample(at: at.timeIntervalSince1970, workspace: Who.hash([workspace]), reading: Sighting.claude(Dictionary(uniqueKeysWithValues: limits), at: at))
            })
        }
        return (history?.samples ?? []).filter { $0.at > now.timeIntervalSince1970 - 8 * 86400 && $0.at <= now.timeIntervalSince1970 + 60 }
    }

    /// Who used Claude lately, and when last, from the heads of the transcripts. Once a minute is enough.
    private func used(_ places: [Place], _ now: Date) -> [(who: Who, at: Date)] {
        if abs(now.timeIntervalSince(chats.at)) < 60 { return chats.used }
        var found: [String: (who: Who, at: Date)] = [:]
        for p in places where p.tool == .claude {
            let root = p.folder + "/projects/"
            for project in Files.names(in: root) {
                for name in Files.names(in: root + project) where name.hasSuffix(".jsonl") {
                    let path = root + project + "/" + name
                    guard let s = Stamp(path), now.timeIntervalSince(s.modified) < 30 * 86400, Paths.isInside(p.isUsual ? home : p.folder, path), let who = owner(of: path) else { continue }
                    if s.modified > found[who.id]?.at ?? .distantPast { found[who.id] = (who, s.modified) }
                }
            }
        }
        chats = (now, Array(found.values))
        return chats.used
    }

    // MARK: Codex

    private struct Log { var who: Who?, workspace: String?, at: Date, log: Rollout }

    /// The last logs of a folder, newest first. One without a plan is of the plan that the others of its workspace name.
    private func logs(_ p: Place) -> [Log] {
        let files = Rollout.newest(in: p.folder)
        rollouts = rollouts.filter { key, _ in !key.hasPrefix(p.folder + "/") || files.contains { $0.path == key } }
        for f in files where rollouts[f.path]?.stamp != f.stamp { rollouts[f.path] = (f.stamp, Rollout(f.path, size: f.stamp.size)) }
        let all = files.map { ($0.stamp.modified, rollouts[$0.path]!.log) }
        return all.map { at, l in
            let plan = l.plan ?? all.first { $0.1.workspace == l.workspace && $0.1.plan != nil }?.1.plan
            return Log(who: l.workspace.map { Who.codex(user: l.user, workspace: $0, plan: plan) }, workspace: l.workspace, at: at, log: l)
        }
    }

    /// Codex says who is signed in only when it is asked; else it is the one who worked there last.
    private func signedIn(_ p: Place, _ logs: [Log]) -> Who? {
        let newest = logs.first
        if let told = book.memory.places[p.folder], let who = book.memory.accounts[told.id]?.who, who.isNamed, told.at > newest?.at.timeIntervalSince1970 ?? 0 { return who }
        return newest?.who
    }

    /// Whose an answer of the program is; nil if that is not certain.
    func owner(of answer: Programs.Codex, in p: Place) -> Who? {
        let logs = logs(p)
        // The last one who worked there, if nobody signed in since.
        let worker = logs.first.flatMap { l in Stamp(p.login).map { l.at > $0.modified } == true ? l : nil }
        guard let workspace = answer.workspace ?? worker?.workspace else { return logs.contains { $0.who != nil } ? nil : Who(.codex, unnamed: p.folder) }
        var who = Who.codex(user: nil, workspace: workspace, plan: answer.plan)
        // The program names a user only by the address, the logs only by a number.
        if Who.isShared(answer.plan) {
            guard let worker, worker.workspace == workspace, let its = worker.who, its.user != nil else { return nil }
            who = its
        }
        (who.name, who.address) = (Who.plain(answer.name), answer.address)
        return who
    }
}
