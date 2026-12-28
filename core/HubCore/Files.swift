import Darwin
import Foundation

typealias JSON = [String: Any]

/// What a file is right now: if one of these changes, so did its content.
struct Stamp: Equatable, Sendable {
    var inode: UInt64, size: Int64, seconds: Int, nanoseconds: Int
    var modified: Date { Date(timeIntervalSince1970: Double(seconds) + Double(nanoseconds) / 1e9) }

    init?(_ path: String) { self.init(path, S_IFREG, true) }
    // No other initializer with one path: `Stamp.init` in a `map` could mean that one.
    /// Changes when a file in it comes or goes.
    static func folder(_ path: String) -> Stamp? { Stamp(path, S_IFDIR, true) }
    /// Whether there is a file itself, not a link to one.
    static func isFile(_ path: String) -> Bool { Stamp(path, S_IFREG, false) != nil }

    private init?(_ path: String, _ kind: mode_t, _ follow: Bool) {
        var s = stat()
        guard (follow ? stat(path, &s) : lstat(path, &s)) == 0, s.st_mode & S_IFMT == kind else { return nil }
        (inode, size, seconds, nanoseconds) = (s.st_ino, s.st_size, s.st_mtimespec.tv_sec, s.st_mtimespec.tv_nsec)
    }
}

public enum Files {
    /// A JSON object, or nil if there is none that can be read. These files are small; a huge one is not ours.
    static func object(_ path: String) -> JSON? {
        guard let stamp = Stamp(path), stamp.size < 16_000_000, let bytes = bytes(path, 0, stamp.size) else { return nil }
        return (try? JSONSerialization.jsonObject(with: Data(bytes))) as? JSON
    }

    /// A plain file; nil for anything else, with the reason in `errno`. It never waits, as for somebody at the other
    /// end of a pipe. `mine`: only one that belongs to the user.
    static func open(_ path: String, _ flags: Int32 = O_RDONLY, mine: Bool = false) -> Int32? {
        let fd = Darwin.open(path, flags | O_NONBLOCK | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return nil }
        var s = stat()
        if fstat(fd, &s) == 0, s.st_mode & S_IFMT == S_IFREG, !mine || s.st_uid == getuid() { return fd }
        close(fd)
        errno = EFTYPE
        return nil
    }

    /// Writes a file of this app, for the user alone and in one step, so that no half of it is ever there.
    public static func keep(_ data: Data, at path: String) -> Bool {
        let part = path + ".new"
        try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        unlink(part)
        if FileManager.default.createFile(atPath: part, contents: data, attributes: [.posixPermissions: 0o600]), rename(part, path) == 0 { return true }
        unlink(part)
        return false
    }

    static func names(in folder: String) -> [String] {
        guard let dir = opendir(folder) else { return [] }
        defer { closedir(dir) }
        var out: [String] = []
        while let e = readdir(dir) {
            let name = withUnsafePointer(to: &e.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(e.pointee.d_namlen) + 1) { String(cString: $0) }
            }
            if !name.hasPrefix(".") { out.append(name) }
        }
        return out
    }

    /// Bytes `from..<to` of a file, or nil. Shorter if the file is.
    static func bytes(_ path: String, _ from: Int64, _ to: Int64) -> [UInt8]? {
        guard let fd = open(path) else { return nil }
        defer { close(fd) }
        return bytes(fd, from, to)
    }

    static func bytes(_ fd: Int32, _ from: Int64, _ to: Int64) -> [UInt8] {
        let count = max(0, Int(to - from))
        return [UInt8](unsafeUninitializedCapacity: count) { buffer, done in
            while done < count {
                let n = pread(fd, buffer.baseAddress! + done, count - done, off_t(from) + off_t(done))
                if n <= 0 { break }
                done += n
            }
        }
    }
}

extension Dictionary where Key == String, Value == Any {
    func string(_ key: String) -> String? {
        guard let s = self[key] as? String, !s.isEmpty else { return nil }
        return s
    }
    /// A finite number that is not a Bool.
    func number(_ key: String) -> Double? {
        guard let n = self[key] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else { return nil }
        return n.doubleValue
    }
    /// The same as a whole number. `Int(1e30)` would end the program.
    func whole(_ key: String) -> Int? { number(key).map { Int(Swift.min(Swift.max($0, -1e15), 1e15)) } }
    func bool(_ key: String) -> Bool? {
        guard let n = self[key] as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return nil }
        return n.boolValue
    }
    /// A time in seconds or milliseconds since 1970, between 2001 and 2286.
    func time(_ key: String) -> Date? {
        guard let n = number(key) else { return nil }
        let s = n > 1e11 ? n / 1000 : n
        return s > 1e9 && s < 1e10 ? Date(timeIntervalSince1970: s) : nil
    }
    /// A time such as "2026-12-25T10:16:58.743Z".
    func isoTime(_ key: String) -> Date? { string(key).flatMap(Times.iso) }
}

enum Times {
    static func iso(_ s: String) -> Date? {
        let b = Array(s.utf8)
        guard b.count >= 20, b.count < 40, b.last == UInt8(ascii: "Z") else { return nil }
        func num(_ from: Int, _ count: Int) -> Int32? {
            var n: Int32 = 0
            for c in b[from..<from + count] {
                guard c >= 48, c <= 57 else { return nil }
                n = n * 10 + Int32(c - 48)
            }
            return n
        }
        guard let y = num(0, 4), let mo = num(5, 2), let d = num(8, 2), let h = num(11, 2), let mi = num(14, 2), let s = num(17, 2)
        else { return nil }
        // A log has a hundred thousand of them, and `timegm` asks for the time zone each time. Years begin in March here,
        // so that the leap day is the last.
        let months = Int(y) * 12 + Int(mo) - 3, year = months / 12, days = year * 365 + year / 4 - year / 100 + year / 400 + (months % 12 * 153 + 2) / 5 + Int(d) - 719_469
        var part = 0.0, unit = 0.1
        if b[19] == UInt8(ascii: ".") {
            for c in b[20..<b.count - 1] where c >= 48 && c <= 57 { part += Double(c - 48) * unit; unit /= 10 }
        }
        return Date(timeIntervalSince1970: Double(((days * 24 + Int(h)) * 60 + Int(mi)) * 60 + Int(s)) + part)
    }

    /// The same with "+00:00" at the end, as Claude's server writes it.
    static func server(_ s: String) -> Date? { iso(s.hasSuffix("+00:00") ? String(s.dropLast(6)) + "Z" : s) }

    /// "2026-12-25T10:16:58Z".
    static func utc(_ date: Date) -> String {
        var seconds = time_t(date.timeIntervalSince1970), t = tm()
        gmtime_r(&seconds, &t)
        return text(&t, "%Y-%m-%dT%H:%M:%SZ")
    }

    /// The way ps and Claude's session files write a start: "Thu Dec 24 22:15:03 2026", UTC there.
    static func processStart(_ s: String) -> Int? {
        var t = tm()
        guard strptime(s, "%a %b %d %H:%M:%S %Y", &t) != nil else { return nil }
        return timegm(&t)
    }

    /// Local calendar text, "2026-12-25" or "2026-12-25 05:13".
    static func local(_ date: Date, _ format: String = "%Y-%m-%d") -> String {
        var seconds = time_t(date.timeIntervalSince1970), t = tm()
        localtime_r(&seconds, &t)
        return text(&t, format)
    }

    private static func text(_ t: inout tm, _ format: String) -> String {
        var buffer = [CChar](repeating: 0, count: 64)
        strftime(&buffer, 64, format, &t)
        return buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
    }

    /// The start of a local day and of the one after it.
    static func bounds(of day: String) -> (Date, Date)? {
        guard isDay(day) else { return nil }
        let p = day.split(separator: "-").compactMap { Int32($0) }
        func start(_ plus: Int32) -> Date? {
            var t = tm()
            (t.tm_year, t.tm_mon, t.tm_mday, t.tm_isdst) = (p[0] - 1900, p[1] - 1, p[2] + plus, -1)
            let s = mktime(&t)
            return s == -1 ? nil : Date(timeIntervalSince1970: Double(s))
        }
        guard let a = start(0), let b = start(1), local(a) == day else { return nil }
        return (a, b)
    }

    static func isDay(_ s: some StringProtocol) -> Bool {
        let b = Array(s.utf8)
        return b.count == 10 && b.enumerated().allSatisfy { $0 == 4 || $0 == 7 ? $1 == 45 : $1 >= 48 && $1 <= 57 }
    }
}

/// A regular expression, compiled once: `String.range(of:options:)` does so on every call.
struct Pattern: Sendable {
    private let regex: NSRegularExpression
    init(_ pattern: String, ignoreCase: Bool = false) {
        regex = try! NSRegularExpression(pattern: pattern, options: ignoreCase ? [.caseInsensitive] : [])
    }
    func first(in s: String, from: String.Index? = nil) -> Range<String.Index>? {
        regex.firstMatch(in: s, range: NSRange((from ?? s.startIndex)..<s.endIndex, in: s)).flatMap { Range($0.range, in: s) }
    }
    func replace(in s: String, with t: String) -> String {
        regex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..<s.endIndex, in: s), withTemplate: t)
    }
    func matches(_ s: String) -> Bool { first(in: s) != nil }
    /// Each match with what its brackets hold.
    func found(in s: String) -> [(Range<String.Index>, [String?])] {
        regex.matches(in: s, range: NSRange(s.startIndex..<s.endIndex, in: s)).compactMap { m in
            Range(m.range, in: s).map { ($0, (1..<max(1, m.numberOfRanges)).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } }) }
        }
    }
    /// Where it begins to match.
    func places(in s: String) -> [String.Index] {
        regex.matches(in: s, range: NSRange(s.startIndex..<s.endIndex, in: s)).compactMap { Range($0.range, in: s)?.lowerBound }
    }
    /// What the brackets of the first match hold; nil for one that took no part.
    func groups(in s: String) -> [String?]? { all(in: s, limit: 1).first }
    func all(in s: String, limit: Int = .max) -> [[String?]] {
        var out: [[String?]] = []
        regex.enumerateMatches(in: s, range: NSRange(s.startIndex..<s.endIndex, in: s)) { m, _, stop in
            guard let m else { return }
            out.append((1..<max(1, m.numberOfRanges)).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } })
            if out.count >= limit { stop.pointee = true }
        }
        return out
    }
}

enum Paths {
    /// "~" is the home folder that is read, which in a test is not the user's own.
    static func expand(_ path: String, _ home: String) -> String {
        path == "~" ? home : path.hasPrefix("~/") ? home + path.dropFirst(1) : (path as NSString).expandingTildeInPath
    }

    /// A folder for the moment, in which tools and tests work.
    static func isScratch(_ folder: String) -> Bool {
        ["/private/tmp", "/tmp", "/private/var/folders", "/var/folders"].contains { folder == $0 || folder.hasPrefix($0 + "/") }
    }

    /// Whether a file is in the home folder, wherever links lead.
    static func isInside(_ home: String, _ path: String) -> Bool {
        guard let h = realpath(home, nil), let p = realpath(path, nil) else { return false }
        defer { free(h); free(p) }
        return String(cString: p).hasPrefix(String(cString: h) + "/")
    }
}

/// Which words of a chat are a line under the notch: all it says at the end of a turn, or only what is worth telling once its work is finished.
public enum Comes: String, Sendable {
    case everything, finished
}

/// What the user can change: `~/.config/autopilot-app/config.json`. A missing key has the value here.
struct Config: Equatable {
    /// A chat that is done counts as idle after this long.
    var idleAfterMinutes = 12 * 60
    /// The pace of the week needs this much of it.
    var paceMinHours = 24
    /// Gives chats without a host session a link that brings them into the Claude app (`Links.resume`). Off: nobody tried it yet.
    var resumeLinks = false
    /// Chats with such a name are not shown, such as real ones that a self-test starts.
    var hideNamesStarting: [String] = []
    var comes = Comes.everything
    /// An account that is signed out leaves the page after so many days without a reading or a chat.
    var accountQuietDays = 30
    /// Login folders of Claude or Codex that do not stand in the home folder under a name like `.claude-work`.
    var accountPlaces: [String] = []
    /// `ideas`: whether new ideas get a cleaner version (`Cleaner`), whether they become ready by themselves, and whom it asks.
    var cleans = true, readyByItself = true, model = "opus", effort = "low"

    func hides(_ name: String?) -> Bool { name.map { n in hideNamesStarting.contains { n.hasPrefix($0) } } ?? false }

    static func path(_ home: String) -> String { home + "/.config/autopilot-app/config.json" }
    private static let word = Pattern(#"\A[A-Za-z0-9][A-Za-z0-9._\[\]-]{0,99}\z"#)

    static func load(_ home: String) -> (Config, Problem?) {
        var c = Config()
        guard Stamp(path(home)) != nil else { return (c, nil) }
        guard let j = Files.object(path(home)) else {
            return (c, Problem(source: "config", text: "config.json is not valid JSON, so the usual limits apply"))
        }
        var wrong: [String] = []
        func whole(_ key: String, _ into: inout Int) {
            guard j[key] != nil else { return }
            if let n = j.whole(key), n >= 0, n < 1_000_000 { into = n } else { wrong.append(key) }
        }
        whole("idleAfterMinutes", &c.idleAfterMinutes)
        whole("paceMinHours", &c.paceMinHours)
        whole("accountQuietDays", &c.accountQuietDays)
        if let places = j["accountPlaces"] {
            if let places = places as? [String] { c.accountPlaces = places.filter { !$0.isEmpty } } else { wrong.append("accountPlaces") }
        }
        if j["resumeLinks"] != nil { if let b = j.bool("resumeLinks") { c.resumeLinks = b } else { wrong.append("resumeLinks") } }
        if j["comes"] != nil { if let its = j.string("comes").flatMap(Comes.init) { c.comes = its } else { wrong.append("comes") } }
        if let names = j["hideNamesStarting"] {
            if let names = names as? [String] { c.hideNamesStarting = names.filter { !$0.isEmpty } } else { wrong.append("hideNamesStarting") }
        }
        if let any = j["ideas"] {
            let ideas = any as? JSON ?? [:]
            if !(any is JSON) { wrong.append("ideas") }
            func take<T>(_ key: String, _ value: T?, _ into: inout T) { if let value { into = value } else if ideas[key] != nil { wrong.append("ideas." + key) } }
            // These two are arguments of a program.
            func word(_ key: String) -> String? { ideas.string(key).flatMap { Self.word.matches($0) ? $0 : nil } }
            take("clean", ideas.bool("clean"), &c.cleans)
            take("readyByItself", ideas.bool("readyByItself"), &c.readyByItself)
            take("model", word("model"), &c.model)
            take("effort", word("effort"), &c.effort)
        }
        return (c, wrong.isEmpty ? nil : Problem(source: "config", text: "config.json has a wrong value for \(wrong.joined(separator: ", "))"))
    }
}
