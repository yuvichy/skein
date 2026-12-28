import Darwin
import Foundation
import HubCore

/// Whether the user has a chat right before the eyes, so that no sheet has to tell about it, and what it says counts as read. The system says which app is
/// in front; which of its chats is, the Claude app says in its log, and a terminal only by where something was typed last.
enum Front {
    static let claude = "com.anthropic.claudefordesktop"

    /// The one of these chats that the user has before the eyes. `app`: bundle id and process of the app in front.
    static func which(_ chats: [Chat], app: (id: String?, pid: pid_t), home: String, log: ClaudeLog) -> Chat? {
        guard app.id == claude else {
            // Of all its tabs, the one that was typed in last.
            let its = chats.filter { c in c.runsIn != .claudeApp && c.tty != nil && isBelow(pid_t(clamping: c.pid), app.pid) }
            guard !its.isEmpty else { return nil }
            let all = ((try? FileManager.default.contentsOfDirectory(atPath: "/dev")) ?? []).filter { $0.hasPrefix("ttys") }
            let last = all.compactMap { t in typedAt("/dev/" + t).map { (t, $0) } }.max { $0.1 < $1.1 }?.0
            return its.first { $0.tty == last }
        }
        // A line from before this start of the app says nothing of now: a newer version may write none.
        if let shown = log.look(), process(app.pid).map({ shown.at.timeIntervalSince1970 >= Double($0.kp_proc.p_un.__p_starttime.tv_sec) - 2 }) ?? true {
            guard let id = shown.id else { return nil }
            let address = Links.chat(bridgeSessionId: id)
            return chats.first { $0.hostSessionId == id || address != nil && ($0.openURL == address || $0.otherURL == address) }
        }
        // Without the log it is only known which chat got the focus last, and that can be hours ago, with a chat before the eyes that has none. So only what
        // was said before that counts as seen; anything later gets its line.
        guard let last = focus(home: home) else { return nil }
        return chats.first { c in
            c.runsIn == .claudeApp && c.hostSessionId == last.id && [c.lastMessage?.at, c.turn.endedAt, c.needs == nil ? nil : c.since].compactMap { $0 }.allSatisfy { $0 < last.at }
        }
    }

    static func focused(home: String) -> String? { focus(home: home)?.id }
    /// The chat of the Claude app that got the focus last, and when. UNDOCUMENTED: `lastFocusedAt` in the app's own files, read with version 20.3155.1.
    /// Chats in the background have none. If it goes away, no chat counts as in front and a line comes once too often.
    private static func focus(home: String) -> (id: String, at: Date)? {
        let root = home + "/Library/Application Support/Claude/claude-code-sessions", files = FileManager.default
        var best: (String, Double)?
        for a in (try? files.contentsOfDirectory(atPath: root)) ?? [] {
            for b in (try? files.contentsOfDirectory(atPath: root + "/" + a)) ?? [] {
                let folder = root + "/" + a + "/" + b
                for f in (try? files.contentsOfDirectory(atPath: folder)) ?? [] where f.hasPrefix("local_") && f.hasSuffix(".json") {
                    guard let n = focusedAt(folder + "/" + f) else { continue }
                    if n > best?.1 ?? 0 { best = (String(f.dropLast(5)), n) }
                }
            }
        }
        return best.map { ($0.0, Date(timeIntervalSince1970: $0.1 / 1000)) }
    }

    /// It is asked every second, and the files change much less often. Asked from more than one thread.
    private struct Known { var changed: timespec, size: off_t, at: Double? }
    nonisolated(unsafe) private static var known: [String: Known] = [:]
    private static let lock = NSLock()
    private static func focusedAt(_ path: String) -> Double? {
        var s = stat()
        guard stat(path, &s) == 0 else { return nil }
        let m = s.st_mtimespec
        if let k = lock.withLock({ known[path] }), k.changed.tv_sec == m.tv_sec, k.changed.tv_nsec == m.tv_nsec, k.size == s.st_size { return k.at }
        // These files are large, and it stands near their beginning.
        guard let file = FileHandle(forReadingAtPath: path), let head = try? file.read(upToCount: 16_384) else { return nil }
        try? file.close()
        let text = String(decoding: head, as: UTF8.self)
        let n = text.range(of: #""lastFocusedAt":\s*\d+"#, options: .regularExpression).flatMap { Double(text[$0].filter(\.isNumber)) }
        lock.withLock { if known.count > 500 { known = [:] }; known[path] = Known(changed: m, size: s.st_size, at: n) }
        return n
    }

    private static func typedAt(_ path: String) -> Double? {
        var s = stat()
        return stat(path, &s) == 0 ? Double(s.st_atimespec.tv_sec) + Double(s.st_atimespec.tv_nsec) / 1e9 : nil
    }

    /// Whether a process was started by another one, over any number of steps.
    static func isBelow(_ pid: pid_t, _ top: pid_t) -> Bool {
        var p = pid
        for _ in 0 ..< 32 where p > 1 {
            if p == top { return true }
            guard let info = process(p) else { return false }
            p = info.kp_eproc.e_ppid
        }
        return false
    }
    private static func process(_ pid: pid_t) -> kinfo_proc? {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride, name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        return sysctl(&name, 4, &info, &size, nil, 0) == 0 && size > 0 ? info : nil
    }
}

/// Which chat the Claude app shows, as its own log says at every switch. UNDOCUMENTED, seen with version 20.3155.1 on Dec 27, 2026, in
/// ~/Library/Logs/Claude/main.log:
///   2026-12-27 21:04:08 [info] [CCD] LocalSessions.setFocusedSession: sessionId=session_…
/// session_: a chat in the background or elsewhere, by its bridge id; local_: one of the app, by its host id; null: none, often right before the next one.
/// The last of these lines holds. At 10 MB the file is put away and begins anew. Everything else in it is passed over: nothing of it is kept or told.
final class ClaudeLog {
    struct Shown: Equatable { var id: String?, at: Date }
    /// The file, and the one that it becomes when it is full.
    private let path: String, old: String, first: UInt64
    private var shown: Shown?, file: ino_t?, at: UInt64 = 0
    /// The beginning of a line whose end is not written yet.
    private var rest = Data()

    static func path(home: String) -> String { home + "/Library/Logs/Claude/main.log" }
    /// `first`: so much of its end is read when the app starts.
    init(home: String, first: UInt64 = 1 << 20) { (path, old, self.first) = (Self.path(home: home), home + "/Library/Logs/Claude/main1.log", first) }

    /// nil: nobody can tell.
    func look() -> Shown? {
        var s = stat()
        guard stat(path, &s) == 0 else { return shown }
        let size = UInt64(max(0, s.st_size))
        if file == nil { at = size > first ? size - first : 0 } else if file != s.st_ino || size < at {
            // What it said between the last look and its end.
            var o = stat()
            if file != s.st_ino, stat(old, &o) == 0, o.st_ino == file { read(old) }
            (at, rest) = (0, Data())
        }
        file = s.st_ino
        if size > at { read(path) }
        return shown
    }
    /// From where it was read to last, up to its end.
    private func read(_ path: String) {
        guard let f = FileHandle(forReadingAtPath: path) else { return }
        defer { try? f.close() }
        guard (try? f.seek(toOffset: at)) != nil else { return }
        while let new = try? f.read(upToCount: 1 << 20), !new.isEmpty {
            at += UInt64(new.count)
            let lines = (rest + new).split(separator: 10, omittingEmptySubsequences: false)
            for l in lines.dropLast() { if let s = Self.said(l) { shown = s } }
            // Those that count are short.
            rest = Data(lines.last!.prefix(400))
        }
    }

    private static let mark = Data(" [info] [CCD] LocalSessions.setFocusedSession: sessionId=".utf8)
    private static let day: DateFormatter = { let f = DateFormatter(); (f.locale, f.timeZone, f.dateFormat) = (Locale(identifier: "en_US_POSIX"), .autoupdatingCurrent, "yyyy-MM-dd HH:mm:ss"); return f }()
    private static func said(_ line: Data) -> Shown? {
        guard line.count < 300, line.dropFirst(19).starts(with: mark), let at = day.date(from: String(decoding: line.prefix(19), as: UTF8.self)) else { return nil }
        let id = String(decoding: line.dropFirst(19 + mark.count), as: UTF8.self).trimmingCharacters(in: .whitespaces)
        return Shown(id: id == "null" || id.isEmpty ? nil : id, at: at)
    }
}
