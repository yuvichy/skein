import Foundation

/// What this app remembers of the accounts, in a folder of its own: who they are (`accounts.json`), and a log of readings for
/// each (`ID.jsonl`, one a line). `AccountKeeper` writes it, everybody else only reads.
final class AccountBook {
    struct Kept: Codable, Equatable { var who: Who, used: Double, logged: Double }
    /// Who was signed in at a place: seen `at`, and for sure not before `since`.
    struct Login: Codable, Equatable { var id: String, user: String?, since: Double, at: Double }
    struct Memory: Codable, Equatable { var accounts: [String: Kept] = [:], places: [String: Login] = [:] }

    let folder: String
    var path: String { folder + "/accounts.json" }
    private(set) var memory = Memory()
    private var stamp: Stamp?
    private var logs: [String: (Stamp, [Sighting])] = [:]

    init(home: String, folder: String? = nil) { self.folder = folder ?? home + "/.local/state/autopilot-app/accounts" }

    func load() {
        let s = Stamp(path)
        guard s != stamp else { return }
        stamp = s
        // The ids become names of files.
        var new = s.flatMap { Files.bytes(path, 0, min($0.size, 4 << 20)) }.flatMap { try? JSONDecoder().decode(Memory.self, from: Data($0)) } ?? Memory()
        new.accounts = new.accounts.filter { id, k in id == k.who.id && Self.isPlain(id) }
        memory = new
    }
    private static func isPlain(_ id: String) -> Bool { !id.isEmpty && id.utf8.allSatisfy { $0 >= 48 && $0 <= 57 || $0 >= 97 && $0 <= 102 } }

    /// The end of the log, at least two weeks of it. A line that cannot be read is passed over.
    func readings(_ id: String) -> [Sighting] {
        let path = folder + "/\(id).jsonl"
        guard let s = Stamp(path) else { return [] }
        if let known = logs[id], known.0 == s { return known.1 }
        var out: [Sighting] = []
        let from = max(0, s.size - 512 << 10)
        _ = Transcript.lines(Files.bytes(path, from, s.size) ?? [], skipFirst: from > 0) { if let r = try? JSONDecoder().decode(Sighting.self, from: Data($0)), r.isSane { out.append(r) } }
        logs[id] = (s, out)
        return out
    }

    /// Whether what the profile says of a user is of this workspace: one user can go from one to another.
    func isSure(_ at: Double, of who: Who, in place: String) -> Bool {
        guard let l = memory.places[place], l.user == who.user else { return true }
        return l.id == who.id && at >= l.since
    }

    // MARK: writing

    private func write(_ m: Memory) {
        guard m != memory, let data = try? JSONEncoder().encode(m) else { return }
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard (try? data.write(to: URL(fileURLWithPath: path), options: .atomic)) != nil else { return }
        chmod(path, 0o600)
        (memory, stamp) = (m, Stamp(path))
    }

    /// Notes who is there and what the tools' files say that is newer than the log.
    func note(_ found: [String: AccountReader.Found], now: Date) {
        var m = memory
        for (id, f) in found {
            var k = m.accounts[id] ?? Kept(who: f.who, used: 0, logged: 0)
            k.who.learn(f.who)
            // To ten minutes: this is no clock.
            if f.usedAt.timeIntervalSince1970 - k.used > 600 { k.used = f.usedAt.timeIntervalSince1970.rounded() }
            for r in f.readings where r.at > k.logged { if log(r, id) { k.logged = r.at } }
            m.accounts[id] = k
            // Codex's program and its logs say it better.
            for p in f.places where p.tool == .claude && m.places[p.folder]?.id != id {
                let before = m.places[p.folder]
                m.places[p.folder] = Login(id: id, user: f.who.user, since: before.map { $0.user == f.who.user } == true ? now.timeIntervalSince1970 : 0, at: now.timeIntervalSince1970)
            }
        }
        write(m)
    }

    /// An answer of a tool's program about the one who is signed in at `place`.
    func note(_ r: Sighting, of who: Who, in place: AccountReader.Place) {
        var m = memory
        var k = m.accounts[who.id] ?? Kept(who: who, used: 0, logged: 0)
        k.who.learn(who)
        if r.at > k.logged, log(r, who.id) { (k.logged, k.used) = (r.at, max(k.used, r.at.rounded())) }
        m.accounts[who.id] = k
        if place.tool == .codex { m.places[place.folder] = Login(id: who.id, user: who.user, since: 0, at: r.at) }
        write(m)
    }

    /// One more line, if the numbers changed or the last one is ten minutes old. False if it could not be written.
    private func log(_ r: Sighting, _ id: String) -> Bool {
        if let last = readings(id).last, last.limits.count == r.limits.count, zip(last.limits, r.limits).allSatisfy({ $0.isSame(as: $1) }), last.groups == r.groups, r.at - last.at < 600 { return false }
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let data = try? JSONEncoder().encode(r), let fd = Files.open(folder + "/\(id).jsonl", O_WRONLY | O_APPEND | O_CREAT | O_NOFOLLOW, mine: true) else { return false }
        defer { close(fd) }
        let line = Array(data) + [10]
        return Darwin.write(fd, line, line.count) == line.count
    }
}

/// Keeps the log of readings: notes what the tools' files say, and asks a tool's own program when a number is old. Call `step`
/// every few seconds on a thread of its own; while a program is asked it does not return, at most `patience` seconds. One at a time.
///
/// It never signs anybody in or out and never touches a login: the program answers for the one who is signed in. An answer
/// counts only if that was the same one before and after.
public final class AccountKeeper {
    private let home: String, programs: [String: String]?, reader: AccountReader
    public var patience = 40.0
    /// Claude writes its login first and its profile a moment later, so the profile is looked at again so many seconds after an answer.
    public var pause = 3.0
    private var tries: [String: (count: Int, notBefore: Date)] = [:]

    /// `state`: the folder it writes, else its own in the home folder. `programs`: "claude" and "codex", else the usual ones.
    public init(home: String, state: String? = nil, programs: [String: String]? = nil) {
        (self.home, self.programs) = (home, programs)
        reader = AccountReader(home: home, book: AccountBook(home: home, folder: state))
    }

    /// `isOpen`: somebody looks at the numbers. Else a tool is asked only while it works.
    /// Returns the tool that was asked, for tests.
    @discardableResult
    public func step(isOpen: Bool, now: Date = Date()) -> String? {
        let config = Config.load(home).0, found = reader.look(config, now: now)
        reader.book.note(found, now: now)
        let due = found.values.filter { f in !f.places.isEmpty && isOld(f, now) && now >= tries[f.who.id]?.notBefore ?? .distantPast && (isOpen || f.places.contains(where: works)) }
        guard let f = due.min(by: { ($0.readings.last?.at ?? 0, $0.who.id) < ($1.readings.last?.at ?? 0, $1.who.id) }) else { return nil }
        let n = tries[f.who.id]?.count ?? 0
        if ask(f.places[n % f.places.count], now) { tries[f.who.id] = nil } else { tries[f.who.id] = (n + 1, now + min(3600, 60 * pow(2, Double(min(n, 10))))) }
        return f.who.tool.rawValue
    }

    private func isOld(_ f: AccountReader.Found, _ now: Date) -> Bool {
        guard let last = f.readings.last else { return true }
        return now.timeIntervalSince1970 - last.at > Account.fresh || last.limits.contains { $0.resets.map { $0 > last.at && $0 <= now.timeIntervalSince1970 } ?? false }
    }

    /// Claude Code notes for each chat, a script's too, whether a turn goes on. Codex's logs grow, and bring their numbers with them.
    private func works(_ p: AccountReader.Place) -> Bool {
        guard p.tool == .claude else { return false }
        let folder = p.folder + "/sessions/"
        return Files.names(in: folder).contains { name in
            guard name.hasSuffix(".json"), Int(name.dropLast(5)) != nil, let j = Files.object(folder + name), j.string("status") == "busy", let pid = j.whole("pid") else { return false }
            return LiveProcess(pid_t(clamping: pid)) != nil
        }
    }

    private func ask(_ p: AccountReader.Place, _ now: Date) -> Bool {
        let usual = p.tool == .claude ? Programs.claude(home) : Programs.codex(home), login = p.isUsual ? nil : p.folder
        guard let program = (programs.map { [$0[p.tool.rawValue]].compactMap { $0 } } ?? usual).first(where: { access($0, X_OK) == 0 }) else { return false }
        let folder = reader.book.folder
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        switch p.tool {
        case .claude:
            guard let who = AccountReader.signedIn(p), let limits = Programs.askClaude(program, home: home, login: login, folder: folder, seconds: patience), let r = Sighting.claude(limits, at: now) else { return false }
            for wait in [0, pause] { Thread.sleep(forTimeInterval: wait); if AccountReader.signedIn(p)?.id != who.id { return false } }
            reader.book.note(r, of: who, in: p)
        case .codex:
            guard let a = Programs.askCodex(program, home: home, login: login, folder: folder, seconds: patience) else { return false }
            let buckets = (a.limits["rateLimitsByLimitId"] as? JSON).map { all in all.keys.sorted().compactMap { id in (all[id] as? JSON).map { $0.merging(["limitId": $0["limitId"] as? String ?? id]) { $1 } } } }
            guard let r = Sighting.codex(buckets ?? [a.limits["rateLimits"] as? JSON ?? [:]], at: now), let who = reader.owner(of: a, in: p) else { return false }
            reader.book.note(r, of: who, in: p)
        }
        return true
    }
}
