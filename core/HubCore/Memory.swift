import Foundation

/// How large the memory of a chat gets before Claude Code summarizes it. No record says so beforehand, but each summary says
/// afterwards how much there was. So the last ones are kept by model, over a restart, too.
struct Sizes {
    /// One automatic summary: how much there was, and when (seconds since 1970).
    struct Size: Codable, Equatable { var size: Int, at: Double }

    /// The size a record tells, if it is one. A summary by hand says nothing about it, and neither does one after a rest: Claude Code
    /// also summarizes what lay untouched for about an hour, from 200,000 tokens on.
    static func told(_ record: JSON, at: Date, after answer: Date) -> Size? {
        guard let m = record["compactMetadata"] as? JSON, m.string("trigger") == "auto", let n = m.whole("preTokens"), isSound(n), at.timeIntervalSince(answer) < 1800 else { return nil }
        return Size(size: n, at: at.timeIntervalSince1970)
    }
    private static func isSound(_ n: Int) -> Bool { n > 0 && n <= 10_000_000 }

    private let path: String, writes: Bool
    /// By model, the last ten in their order. `later`: from before the clock was set back, not used until their time has come.
    private var known: [String: [Size]], later: [String: [Size]] = [:], saved: [String: [Size]]

    init(home: String, writes: Bool) {
        (path, self.writes) = (home + "/.local/state/autopilot-app/memory.json", writes)
        let path = path
        saved = Stamp(path).flatMap { s in s.size < 1_000_000 ? Files.bytes(path, 0, s.size) : nil }.flatMap { try? JSONDecoder().decode([String: [Size]].self, from: Data($0)) } ?? [:]
        known = saved
    }

    /// Takes in what the logs tell. After 14 days a size no longer counts: by then the program or its settings are others.
    mutating func learn(_ told: [(model: String, size: Size)], now: Date) {
        var all = known.merging(later) { $0 + $1 }
        for t in told where all[t.model]?.contains(t.size) != true { all[t.model, default: []].append(t.size) }
        let now = now.timeIntervalSince1970
        func last(_ isIn: (Double) -> Bool) -> [String: [Size]] {
            all.compactMapValues { all in
                let some = all.filter { Self.isSound($0.size) && isIn($0.at) }.sorted { ($0.at, $0.size) < ($1.at, $1.size) }.suffix(10)
                return some.isEmpty ? nil : Array(some)
            }
        }
        (known, later) = (last { $0 > now - 14 * 86400 && $0 < now + 300 }, last { $0 >= now + 300 })
        let kept = known.merging(later) { $0 + $1 }
        if writes, kept != saved, let data = try? JSONEncoder().encode(kept), Files.keep(data, at: path) { saved = kept }
    }

    /// Where a chat gets summarized, or nil if nobody knows. `own`: its own summaries with this model.
    func whole(own: [Size], model: String, version: String?, context: Int?) -> Int? {
        let all = known[model] ?? [], says = Self.documented(model, version), top = (all + own).map(\.size).max() ?? 0
        func isNear(_ a: Int, _ b: Int) -> Bool { abs(a - b) * 10 <= max(a, b) }
        // One that stands alone far below the others had another reason. But the same model can have two sizes on one Mac.
        func counts(_ s: Size) -> Bool { s.size * 10 >= top * 9 || says.map { isNear($0, s.size) } == true || (all + own).contains { $0 != s && isNear($0.size, s.size) } }
        guard let first = own.last(where: counts)?.size ?? all.last(where: counts)?.size ?? says else { return nil }
        // What holds more than fits has the next larger window until it is summarized.
        let larger = (all.map(\.size) + (says.map { [$0, Self.large] } ?? [])).filter { $0 > first }.sorted()
        // One answer can add much, just before the summary: up to a fifth more it is just full. That is the window of 400K and a tenth.
        let held = context ?? 0
        return ([first] + larger).first { held * 10 <= $0 * 12 }.map { max($0, held) }
    }

    /// Read on Dec 27, 2026 at code.claude.com/docs/en/model-config and /settings-reference: these models run with the window of 1M, and "on
    /// `auto` at 400K, compaction runs at about 367K tokens", which is so from 2.1.334 on. Other models: not known.
    private static let usual = 367_000, large = 967_000
    private static func documented(_ model: String, _ version: String?) -> Int? {
        guard let m = name.groups(in: model)?.map({ $0 ?? "0" }), let least = ["fable": [0, 0], "sonnet": [5, 0], "haiku": [5, 5], "opus": [4, 7]][m[0]],
              let major = Int(m[1]), let minor = Int(m[2]), ![major, minor].lexicographicallyPrecedes(least) else { return nil }
        let v = (version ?? "").split(separator: ".").map { Int($0) ?? -1 }
        return v.count != 3 || v.contains(-1) ? nil : v.lexicographicallyPrecedes([2, 1, 334]) ? large : usual
    }
    /// Behind the version can stand a date, which is none.
    private static let name = Pattern(#"^claude-(fable|sonnet|haiku|opus)-(\d{1,2})(?:-(\d{1,2}))?(?!\d)"#)
}
