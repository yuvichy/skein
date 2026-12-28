import Foundation

/// The socket the hooks speak to. It takes one message from each, as JSON, keeps the line open, and says one thing back or
/// nothing: `nc` then ends, and Claude Code goes on as if there were no app. It knows nothing of what the messages mean.
/// All of it runs on the queue it is given.
final class Door: @unchecked Sendable {
    private final class Line {
        let file: Int32
        var source: DispatchSourceRead?
        var got = Data()
        init(_ file: Int32) { self.file = file }
    }

    let path: String
    private let queue: DispatchQueue
    private let came: (Int, Data) -> Void
    private var listener: (file: Int32, source: DispatchSourceRead)?
    private var lines: [Int: Line] = [:]
    private var count = 0

    /// Larger messages, and such that do not end within `patience`, are not listened to.
    static let most = 4 << 20, patience = 10.0, mostLines = 200

    init(path: String, queue: DispatchQueue, came: @escaping (Int, Data) -> Void) { (self.path, self.queue, self.came) = (path, queue, came) }

    /// False if it cannot be opened: another app listens there, or the place is not safe.
    func open() -> Bool {
        let folder = (path as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: (folder as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        mkdir(folder, 0o700)
        // Only the user can look into the folder, so nobody else gets as far as the socket.
        var s = stat()
        guard lstat(folder, &s) == 0, s.st_mode & S_IFMT == S_IFDIR, s.st_uid == geteuid(), chmod(folder, 0o700) == 0 else { return false }
        guard var address = Self.address(path) else { return false }
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        func with<T>(_ f: (UnsafePointer<sockaddr>) -> T) -> T { withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1, f) } }
        if lstat(path, &s) == 0 {
            // An app that was killed leaves its socket behind. One that is alive answers.
            guard s.st_mode & S_IFMT == S_IFSOCK, s.st_uid == geteuid() else { return false }
            let probe = socket(AF_UNIX, SOCK_STREAM, 0)
            defer { Darwin.close(probe) }
            guard with({ connect(probe, $0, size) }) != 0 else { return false }
            unlink(path)
        }
        let file = socket(AF_UNIX, SOCK_STREAM, 0)
        guard file >= 0, with({ bind(file, $0, size) }) == 0, chmod(path, 0o600) == 0, listen(file, 64) == 0 else { if file >= 0 { Darwin.close(file) }; return false }
        Self.free(file)
        let source = DispatchSource.makeReadSource(fileDescriptor: file, queue: queue)
        source.setEventHandler { [weak self] in self?.accept() }
        source.setCancelHandler { Darwin.close(file) }
        source.resume()
        listener = (file, source)
        return true
    }

    /// Nobody gets an answer any more; every hook ends as if the app had not been there.
    func close() {
        guard let l = listener else { return }
        listener = nil
        unlink(path)
        l.source.cancel()
        for n in lines.keys { drop(n) }
    }

    /// Says it once and hangs up. False if nobody was there to hear it.
    func say(_ n: Int, _ words: Data) -> Bool {
        guard let l = lines[n], stands(n) else { drop(n); return false }
        defer { drop(n) }
        _ = fcntl(l.file, F_SETFL, 0)
        var time = timeval(tv_sec: 1, tv_usec: 0)
        setsockopt(l.file, SOL_SOCKET, SO_SNDTIMEO, &time, socklen_t(MemoryLayout<timeval>.size))
        return words.withUnsafeBytes { all in
            var at = 0
            while at < all.count {
                let k = send(l.file, all.baseAddress! + at, all.count - at, 0)
                if k < 0, errno == EINTR { continue }
                guard k > 0 else { return false }
                at += k
            }
            return true
        }
    }

    /// Hangs up without a word.
    func drop(_ n: Int) {
        guard let l = lines.removeValue(forKey: n) else { return }
        l.source?.cancel()
        Darwin.close(l.file)
    }

    /// Whether the other side is still there. `nc` closes its own half as soon as it has said everything, so reading tells nothing;
    /// but the system knows no number for somebody who is gone.
    func stands(_ n: Int) -> Bool {
        guard let l = lines[n] else { return false }
        var pid: pid_t = 0, size = socklen_t(MemoryLayout<pid_t>.size)
        return getsockopt(l.file, SOL_LOCAL, LOCAL_PEERPID, &pid, &size) == 0
    }

    /// Whoever was refused last found no place, and there is still none.
    private var wasRefused = false
    var isFull: Bool { wasRefused && lines.count >= Self.mostLines }

    /// Hangs up on those whose message was heard and who went away by themselves.
    func sweep() {
        for (n, l) in lines where l.source == nil && !stands(n) { drop(n) }
        if lines.count < Self.mostLines { wasRefused = false }
    }

    private func accept() {
        while let listener {
            let file = Darwin.accept(listener.file, nil, nil)
            guard file >= 0 else { return }
            var user = uid_t.max, group = gid_t.max
            guard getpeereid(file, &user, &group) == 0, user == geteuid() else { Darwin.close(file); continue }
            if lines.count >= Self.mostLines { sweep() }
            guard lines.count < Self.mostLines else { wasRefused = true; Darwin.close(file); continue }
            Self.free(file)
            var yes: Int32 = 1
            setsockopt(file, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
            count += 1
            let n = count, l = Line(file)
            // It watches a copy, so that the line itself can be closed at any time.
            let copy = fcntl(file, F_DUPFD_CLOEXEC, 0), source = DispatchSource.makeReadSource(fileDescriptor: copy, queue: queue)
            source.setEventHandler { [weak self] in self?.read(n) }
            source.setCancelHandler { Darwin.close(copy) }
            source.resume()
            l.source = source
            lines[n] = l
            queue.asyncAfter(deadline: .now() + Self.patience) { [weak self] in if self?.lines[n]?.source != nil { self?.drop(n) } }
        }
    }

    private func read(_ n: Int) {
        guard let l = lines[n], l.source != nil else { return }
        var part = [UInt8](repeating: 0, count: 64 << 10), isOver = false
        while !isOver {
            let k = Darwin.read(l.file, &part, part.count)
            if k > 0 { l.got.append(contentsOf: part[0 ..< k]) } else if k == 0 { isOver = true } else if errno == EINTR { continue } else { break }
            if l.got.count > Self.most { drop(n); return }
        }
        // Somebody may keep his half open after a whole message.
        guard isOver || [10, 125].contains(l.got.last ?? 0) && (try? JSONSerialization.jsonObject(with: l.got)) != nil else { return }
        l.source?.cancel()
        l.source = nil
        let got = l.got
        l.got = Data()
        came(n, got)
    }

    private static func free(_ file: Int32) {
        _ = fcntl(file, F_SETFL, O_NONBLOCK)
        _ = fcntl(file, F_SETFD, FD_CLOEXEC)
    }

    private static func address(_ path: String) -> sockaddr_un? {
        var a = sockaddr_un()
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: a.sun_path) else { return nil }
        a.sun_family = sa_family_t(AF_UNIX)
        a.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        withUnsafeMutableBytes(of: &a.sun_path) { $0.copyBytes(from: bytes) }
        return a
    }
}
