import Foundation

// Taken from CodeIsland, https://github.com/wxtsky/CodeIsland, commit cf5b429ca715d9240ca5fea9839d375c991733fb,
// Sources/CodeIslandCore/CodexRateLimits.swift, MIT, Copyright (c) 2026 wxtsky (THIRD-PARTY.md). Changed by us: limits of any
// length and of any model, whose account it is, several accounts in one folder, and no 0% after a reset.

/// Codex's own logs, `sessions/YYYY/MM/DD/rollout-*.jsonl` in its folder. Every `token_count` in them carries the limits it
/// got last from its server, so the newest one is the current reading.
struct Rollout: Sendable {
    /// Who began the session, as Codex names them; nil in the logs of older versions.
    var user: String?, workspace: String?
    var plan: String?
    var readings: [Sighting] = []

    /// Codex logs a `token_count` after every reply, so the newest one is a few kilobytes from the end; logs themselves run
    /// past 100 MB.
    private static let most: Int64 = 4 << 20

    init(_ path: String, size: Int64) {
        // The first line holds Codex's whole instructions.
        if let head = Files.bytes(path, 0, min(size, 1 << 20)) {
            var isFirst = true
            _ = Transcript.lines(head, skipFirst: false) { line in
                defer { isFirst = false }
                guard isFirst, let j = Self.object(line), j.string("type") == "session_meta", let meta = j["payload"] as? JSON else { return }
                (user, workspace) = (meta.string("creator_user_id"), meta.string("creator_account_id"))
            }
        }
        // The tail is widened only while no `token_count` with the account's own limits turns up.
        var window: Int64 = 64 << 10
        while true {
            let from = max(0, size - window)
            (readings, plan) = ([], nil)
            var isOver = false
            _ = Transcript.lines(Files.bytes(path, from, size) ?? [], skipFirst: from > 0) { line in
                guard Transcript.has(line, "\"rate_limits\""), let j = Self.object(line), let payload = j["payload"] as? JSON, payload.string("type") == "token_count" else { return }
                // Signed in with an API key: there is nothing further back worth reading.
                guard let limits = payload["rate_limits"] as? JSON else { isOver = true; return }
                if let p = limits.string("plan_type") { plan = p }
                guard let at = j.isoTime("timestamp"), let r = Sighting.codex([limits], at: at) else { return }
                // Codex logs whichever of its limits changed last: of each the newest counts.
                readings.removeAll { $0.groups == r.groups }
                readings.append(r)
                if r.groups == ["codex"] { isOver = true }
            }
            if isOver || from == 0 || window >= Self.most { return }
            window *= 4
        }
    }

    private static func object(_ line: UnsafeRawBufferPointer) -> JSON? { (try? JSONSerialization.jsonObject(with: Data(line))) as? JSON }

    /// The logs that were written to last, newest first. Codex names a folder by the day a session began, and one that is
    /// taken up again goes on in its old folder, so the last days with sessions are looked at and not only the newest one.
    static func newest(in folder: String, days: Int = 31, count: Int = 30) -> [(path: String, stamp: Stamp)] {
        var found: [(path: String, stamp: Stamp)] = [], left = days
        func newestFirst(_ path: String) -> [String] { Files.names(in: path).filter { Int($0) != nil }.sorted(by: >).map { path + "/" + $0 } }
        for day in newestFirst(folder + "/sessions").lazy.flatMap(newestFirst).flatMap(newestFirst) {
            for name in Files.names(in: day) where name.hasPrefix("rollout-") && name.hasSuffix(".jsonl") { if let s = Stamp(day + "/" + name) { found.append((day + "/" + name, s)) } }
            left -= 1
            if left == 0 { break }
        }
        return Array(found.sorted { $0.stamp.modified > $1.stamp.modified }.prefix(count))
    }
}
