import Darwin
import Foundation

/// What the system says of a process, without its arguments or environment: they can hold secrets.
struct LiveProcess {
    var pid: pid_t
    var started: Date
    var name: String
    private var device: dev_t
    /// The Terminal tab it runs in, such as "ttys003".
    var tty: String? { device == -1 || device == 0 ? nil : devname(device, S_IFCHR).map { String(cString: $0) } }

    init?(_ pid: pid_t) {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard pid > 1, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size, info.pbi_status != UInt32(SZOMB) else { return nil }
        self.pid = pid
        started = Date(timeIntervalSince1970: Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1e6)
        name = withUnsafeBytes(of: &info.pbi_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        device = dev_t(bitPattern: info.e_tdev)
    }

    /// Its direct children, or nil if the system does not tell.
    func children() -> [LiveProcess]? {
        var pids = [pid_t](repeating: 0, count: 512)
        let n = proc_listchildpids(pid, &pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return n < 0 ? nil : pids.prefix(Int(n)).compactMap { LiveProcess($0) }
    }

    /// The name of the user's shell, in which Claude Code runs its commands.
    static let shell: String = {
        guard let entry = getpwuid(getuid()), let path = entry.pointee.pw_shell else { return "zsh" }
        return (String(cString: path) as NSString).lastPathComponent
    }()
}

enum Child {
    /// Runs a program, gives it `input` and returns how it ended and what it said; nil if it does not start, or not end in
    /// time. It is in a process group of its own, of which nothing is left afterwards. `more`: variables it gets beside the usual ones.
    /// `talk` gets each line it says, and tells what to say to it; nil when that was all. Until then its input stays open, and
    /// afterwards it has two seconds to end by itself.
    static func run(_ program: String, _ arguments: [String], input: [UInt8], folder: String, seconds: Double, more: [String: String] = [:],
                    talk: ((Data) -> [UInt8]?)? = nil) -> (Int32, Data)? {
        var into: [Int32] = [-1, -1], from: [Int32] = [-1, -1]
        guard pipe(&into) == 0 else { return nil }
        guard pipe(&from) == 0 else { into.forEach { close($0) }; return nil }
        var toClose = Set(into + from)
        func end(_ fd: Int32) { if toClose.remove(fd) != nil { close(fd) } }
        defer { toClose.forEach { close($0) } }

        var actions: posix_spawn_file_actions_t?, attributes: posix_spawnattr_t?
        posix_spawn_file_actions_init(&actions); posix_spawnattr_init(&attributes)
        defer { posix_spawn_file_actions_destroy(&actions); posix_spawnattr_destroy(&attributes) }
        posix_spawn_file_actions_adddup2(&actions, into[0], 0)
        posix_spawn_file_actions_adddup2(&actions, from[1], 1)
        posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addchdir_np(&actions, folder)
        // It gets no other open file of this app, and not that this one may ignore a closed pipe.
        var signals = sigset_t()
        sigemptyset(&signals); sigaddset(&signals, SIGPIPE)
        posix_spawnattr_setsigdefault(&attributes, &signals)
        posix_spawnattr_setpgroup(&attributes, 0)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF))
        // As if it were started in a new window, not in a chat of Claude.
        var place = ProcessInfo.processInfo.environment.filter { p in !["CLAUDE", "ANTHROPIC", "CODEX"].contains { p.key.hasPrefix($0) } }
        place["PATH"] = [(program as NSString).deletingLastPathComponent, "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"].joined(separator: ":")
        place.merge(more) { $1 }
        var argv = ([program] + arguments).map { strdup($0) } + [nil], envp = place.map { strdup("\($0.key)=\($0.value)") } + [nil], pid: pid_t = 0
        defer { (argv + envp).forEach { free($0) } }
        guard posix_spawn(&pid, program, &actions, &attributes, &argv, &envp) == 0 else { return nil }
        end(into[0]); end(from[1])

        for fd in [into[1], from[0]] { _ = fcntl(fd, F_SETFL, O_NONBLOCK) }
        _ = fcntl(into[1], F_SETNOSIGPIPE, 1)
        var left = input[...], said = Data(), info = siginfo_t(), piece = [UInt8](repeating: 0, count: 65_536)
        var deadline = DispatchTime.now() + seconds
        var isOver = false, talks = talk != nil, heard = 0
        while !isOver, DispatchTime.now() < deadline, said.count < 4 << 20 {
            if left.isEmpty, !talks { end(into[1]) }
            var wait = [pollfd(fd: toClose.contains(from[0]) ? from[0] : -1, events: Int16(POLLIN), revents: 0), pollfd(fd: left.isEmpty ? -1 : into[1], events: Int16(POLLOUT), revents: 0)]
            poll(&wait, 2, 50)
            if wait[1].revents != 0 {
                let n = left.withUnsafeBytes { write(into[1], $0.baseAddress!, $0.count) }
                // It may have read enough.
                if n > 0 { left = left.dropFirst(n) } else if n == 0 || errno != EAGAIN { left = [] }
            }
            if wait[0].revents != 0 {
                let n = read(from[0], &piece, piece.count)
                if n > 0 {
                    said.append(contentsOf: piece[..<n])
                    while talks, let stop = said[heard...].firstIndex(of: 10) {
                        if let next = talk?(said[heard..<stop]) { left += next } else { (talks, left, deadline) = (false, [], .now() + 2) }
                        heard = stop + 1
                    }
                    continue
                }
                if n == 0 || errno != EAGAIN { end(from[0]) }
            }
            // Over when the program itself is: what it started can hold the pipe open.
            isOver = waitid(P_PID, id_t(pid), &info, WEXITED | WNOHANG | WNOWAIT) == 0 && info.si_pid == pid
        }
        while isOver, case let n = read(from[0], &piece, piece.count), n > 0 { said.append(contentsOf: piece[..<n]) }
        // Before its number is given back, so that nobody else can have it.
        kill(-pid, SIGKILL)
        var status: Int32 = 0
        while waitpid(pid, &status, 0) < 0, errno == EINTR {}
        return isOver ? (status & 0x7F == 0 ? status >> 8 & 0xFF : 128 + status & 0x7F, said) : nil
    }
}
