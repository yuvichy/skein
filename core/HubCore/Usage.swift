import Foundation

/// How fast a limit is used up, whatever its length, and what the interface shows of an account.
enum Pace {
    /// Of the whole time since the limit began, and of the last hours. `points`: what was seen of this limit since it began, oldest first.
    /// A week needs a day of it (`paceMinHours`); its last hours are six, and need two of them and two percent, as the tools tell
    /// whole ones only. Other lengths in proportion, but never less than an hour is looked back on.
    static func of(_ points: [(at: Date, used: Double)], reset: Date?, length: Int?, minHours: Int) -> (whole: Usage.Pace?, recent: Usage.Pace?) {
        guard let last = points.last else { return (nil, nil) }
        let week = 7 * 86400.0, length = length.map(Double.init), part = (length ?? week) / week
        var from: (at: Date, used: Double)? = length.flatMap { l in reset.map { ($0 - l, 0) } }
        // Less than before: it was given back in the middle, so it counts from there.
        var points = points[...]
        if let i = points.indices.dropFirst().last(where: { points[$0].used < points[$0 - 1].used - 1 }) { (points, from) = (points[i...], points[i]) }
        // Without a length only what was seen tells when it began.
        let start = from ?? points.first!, isSure = from != nil || last.used - start.used >= 2
        let whole = isSure && last.at.timeIntervalSince(start.at) >= Double(max(1, minHours)) * 3600 * part ? pace(start, last, reset) : nil
        let back = max(6 * 3600 * part, 3600), first = points.first { last.at.timeIntervalSince($0.at) <= back }!
        let recent = last.at.timeIntervalSince(first.at) >= back / 3 && last.used - first.used >= 2 ? pace(first, last, reset) : nil
        return (whole, recent)
    }

    private static func pace(_ a: (at: Date, used: Double), _ b: (at: Date, used: Double), _ reset: Date?) -> Usage.Pace? {
        let days = b.at.timeIntervalSince(a.at) / 86400
        guard days > 0 else { return nil }
        let rate = (b.used - a.used) / days, end = b.used >= 100 ? b.at : rate > 0 ? b.at + (100 - b.used) / rate * 86400 : .distantFuture
        let isOver = end < reset ?? .distantFuture
        return Usage.Pace(percentPerDay: (rate * 10).rounded() / 10, from: a.at, to: b.at, lastsUntilReset: !isOver, usedUpAt: isOver ? Date(timeIntervalSince1970: end.timeIntervalSince1970.rounded()) : nil)
    }
}

extension Account {
    /// A number stays fresh for so long.
    static let fresh = 900.0

    init(_ f: AccountReader.Found, _ config: Config, now: Date) {
        self.init(id: f.who.id, tool: f.who.tool.rawValue, name: f.who.name, plan: f.who.plan, address: f.who.address, signedIn: f.isSignedIn, places: f.places.map(\.folder) + [f.app].compactMap { $0 },
                  usedAt: f.usedAt == .distantPast ? nil : f.usedAt, state: .notKnown, limits: nil)
        let readings = f.withResets
        guard let last = readings.last else { return }
        var there: [(seen: Seen, at: Double)] = []
        for r in readings {
            there.removeAll { t in r.groups.contains { $0 == t.seen.group } || r.limits.contains { $0.id == t.seen.id } }
            there += r.limits.map { ($0, r.at) }
        }
        // One that ended a week before the last reading, which did not have it, is gone.
        let limits = there.filter { $0.seen.resets ?? .infinity > last.at - 7 * 86400 }.map { s, at -> Limit in
            let points = Self.points(readings, s)
            // Nobody told its reset: then it is over at the latest when all of its length has passed.
            let isOver = (s.resets ?? s.length.map { at + Double($0) }).map { $0 <= now.timeIntervalSince1970 } ?? false
            let reset = s.resets.map(Date.init(timeIntervalSince1970:)), pace = isOver ? (nil, nil) : Pace.of(points, reset: reset, length: s.length, minHours: config.paceMinHours)
            return Limit(id: s.id, name: s.name, scope: s.scope, length: s.length, state: isOver ? .startsAnew : now.timeIntervalSince1970 - at > Self.fresh ? .old : .known,
                         usedPercent: isOver ? nil : s.used, resetsAt: reset, seenAt: Date(timeIntervalSince1970: at), pace: pace.0, recentPace: pace.1)
        }.sorted { ($0.scope ?? "", $0.length ?? .max, $0.id) < ($1.scope ?? "", $1.length ?? .max, $1.id) }
        self.limits = limits
        state = limits.contains { $0.state == .known } || limits.isEmpty ? .known : limits.contains { $0.state == .old } ? .old : .startsAnew
    }

    /// What was seen of a limit since it began. Two readings of one time tell its end a few seconds apart.
    static func points(_ readings: [Sighting], _ s: Seen) -> [(at: Date, used: Double)] {
        readings.compactMap { r in
            r.limits.first { $0.id == s.id && abs(($0.resets ?? 0) - (s.resets ?? 0)) < 600 }.map { (Date(timeIntervalSince1970: r.at), $0.used) }
        }
    }
}

extension State.First {
    /// Of the accounts that are signed in and were used in the last day; if none was, of all that are signed in: a limit that nobody
    /// works with runs out for nobody. Without one that runs out before its reset it is the one that is used the most.
    init?(_ accounts: [Account], now: Date) {
        let numbers = accounts.filter(\.signedIn).flatMap { a in (a.limits ?? []).filter { $0.usedPercent != nil }.map { (a, $0) } }
        let lately = numbers.filter { a, _ in a.usedAt.map { now.timeIntervalSince($0) < 86400 } ?? false }, all = lately.isEmpty ? numbers : lately
        func end(_ l: Limit) -> Date? { l.usedPercent! >= 100 ? l.seenAt : (l.pace ?? l.recentPace)?.usedUpAt }
        guard let (a, l) = all.min(by: { x, y in (end(x.1) ?? .distantFuture, -x.1.usedPercent!) < (end(y.1) ?? .distantFuture, -y.1.usedPercent!) }) else { return nil }
        self.init(account: a.id, limit: l.id, at: end(l))
    }
}

extension Usage {
    /// The week and the five hours of the Claude account that is signed in, for the pages that do not read `accounts` yet.
    init(_ accounts: [Account]) {
        let its = accounts.first { $0.tool == Tool.claude.rawValue && $0.signedIn }?.limits ?? []
        func window(_ hours: Int) -> (Window, Limit)? {
            its.first { $0.scope == nil && $0.length == hours * 3600 }.flatMap { l in l.resetsAt.map { (Window(usedPercent: l.usedPercent, resetsAt: $0, observedAt: l.seenAt), l) } }
        }
        let week = window(7 * 24)
        self.init(week: week?.0, fiveHours: window(5)?.0, pace: week?.1.pace, recentPace: week?.1.recentPace)
    }
}

enum AutopilotReader {
    /// Also returns what autopilot remembers: its last sessions, and the items it holds. Sighting only:
    /// nothing in this library writes its state or starts it.
    static func read(home: String, now: Date) -> (Autopilot, JSON, Problem?) {
        let path = home + "/.claude/autopilot/state.json"
        guard let j = Files.object(path), !j.isEmpty else {
            // Missing, empty or broken is off, whatever the engine would make of it.
            return (Autopilot(), [:], Stamp(path) == nil ? nil : Problem(source: "autopilot", text: "its state cannot be read, so it counts as off"))
        }
        let s = j["session"] as? JSON, on = j.bool("enabled") == true
        var a = Autopilot(enabled: on, status: j.string("status"), detail: j.string("detail"),
                          pausedUntil: j.time("paused_until").flatMap { $0 > now ? $0 : nil }, worksOn: s?.string("item").map { Queue.title(of: $0).0 },
                          ideaId: s?.string("item").map(Queue.key), chatId: s?.string("session_id"), startedAt: s?.time("started"), countdown: nil)
        if let n = j["not_started"] as? JSON, let why = n.string("why"), let at = n.time("at") {
            let item = n.string("item")
            a.notStarted = .init(ideaId: item.map(Queue.key), title: item.map { Queue.title(of: $0).0 }, why: why, at: at)
        }
        if on, let c = j["countdown"] as? JSON, let item = c.string("item") {
            let held = c.bool("held") == true
            // Autopilot looks every 5 minutes. When it does not, nobody ends a countdown whose time is over.
            let isAway = j.time("last_tick").map { now.timeIntervalSince($0) > 900 } ?? false
            if !held, isAway, c.time("starts_at").map({ $0 < now }) ?? true { return (a, j, nil) }
            a.countdown = .init(ideaId: Queue.key(item), title: Queue.title(of: item).0, startsAt: held ? nil : c.time("starts_at"), held: held,
                                seconds: c.whole("seconds"), left: held ? c.whole("left") : nil)
        }
        return (a, j, nil)
    }

    /// What autopilot itself says about the items of its list, word for word, at its last look at them.
    struct Word: Equatable { var next: String?, waits: [String: String] = [:], shares: [String: Idea.Share] = [:], unknown: String? }

    static let notSaid = "autopilot has not said yet what comes next"

    /// `list`: when that was changed last. Autopilot looks every 5 minutes, also while it is off.
    static func word(_ memory: JSON, list: Date?, now: Date) -> Word {
        var w = Word()
        for (item, any) in memory["shares"] as? JSON ?? [:] {
            guard let s = any as? JSON else { continue }
            let share = Idea.Share(usedPercent: s.number("used_percent"), limitPercent: s.number("limit_percent"))
            if share.usedPercent != nil || share.limitPercent != nil { w.shares[item] = share }
        }
        guard let waits = memory["waits"] as? JSON, let looked = memory.time("last_tick") else { w.unknown = notSaid; return w }
        if let list, list > looked { w.unknown = "the list changed after autopilot looked at it" }
        else if abs(now.timeIntervalSince(looked)) > 900 { w.unknown = "autopilot looked at the list last at " + Times.local(looked, "%Y-%m-%d %H:%M") }
        else if let why = memory.string("problem"), !why.isEmpty { w.unknown = "autopilot cannot see what comes next: " + why }
        else { (w.next, w.waits) = (memory.string("next"), waits.compactMapValues { $0 as? String }) }
        return w
    }
}
