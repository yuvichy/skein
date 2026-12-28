import Foundation

// What every chat and everything it started does, only from the logs that Claude Code writes on the disk
// (read with 2.1.358; its own, undocumented format: what is not understood is skipped).
// The rules for what ends a background task are taken from claude-code-log (`background_work.py`, MIT, (c) 2025
// Daniel Demmel, see THIRD-PARTY.md), written anew in Swift.

/// Reads the end of a file that only grows, a complete line at a time.
struct Tail {
    let path: String
    private(set) var stamp: Stamp?
    private var offset: Int64 = 0
    /// The last bytes that were read: if they stand there no more, it is another file under the same name.
    private var mark: [UInt8] = []
    /// `offset`: what stands before it is left out.
    init(_ path: String, from offset: Int64 = 0) { (self.path, self.offset) = (path, offset) }

    /// `restart`: the file is another one than before, so what was read is void.
    mutating func read(restart: () -> Void, _ each: (UnsafeRawBufferPointer) -> Void) {
        guard let now = Stamp(path), now != stamp else { return }
        if offset > 0, stamp.map({ $0.inode != now.inode }) ?? false || now.size < offset || Files.bytes(path, offset - Int64(mark.count), offset) != mark { offset = 0; restart() }
        stamp = now
        var piece: Int64 = 8 << 20
        while offset < now.size, let bytes = Files.bytes(path, offset, min(offset + piece, now.size)), !bytes.isEmpty {
            let done = Transcript.lines(bytes, skipFirst: false, each)
            offset += Int64(done)
            if done > 0 { mark = Array(bytes[max(0, done - 256)..<done]) }
            // A line without its end is still being written, unless only the piece was too short for it.
            if done == 0 { if offset + piece >= now.size { return }; piece *= 2 }
        }
    }
}

private extension Data {
    /// A text from JSON is one of Objective-C, and walking through that takes long.
    init(raw text: String) { self = text.data(using: .utf8) ?? Data(text.utf8) }
    func has(_ mark: StaticString) -> Bool { withUnsafeBytes { Transcript.has($0, mark) } }
}

/// What a shell command does to a repository, and whether a good end of the whole command proves it.
enum Shell {
    enum Kind { case commit, push, merge, request, accepted }
    struct Act {
        var kind: Kind
        /// The first line of a commit's message.
        var text: String?
        /// Where a push or a merge goes, if that is written there. The folder only tells two repositories apart.
        var branch: String?
        var folder = ""
        var isProven: Bool
        /// A push that fails says so, also with `-q` (tried with git 2.56). This one was surely reached, and its errors go nowhere else.
        var isLoud = false
    }

    /// `branch`: the one the chat is on.
    static func acts(in command: String, branch: String?) -> [Act] {
        let command = Data(raw: command)
        guard command.has("git") && (command.has("commit") || command.has("push") || command.has("merge")) || command.has("gh ") else { return [] }
        let parts = split(command), words = parts.map { Self.words($0.text).drop { $0.contains("=") && !$0.hasPrefix("-") } }
        // A repository made in the same breath is a trial.
        if words.contains(where: { git($0)?.verb == "init" }) { return [] }
        // Any step that fails ends a script with `set -e`, except inside other forms.
        let isPlain = !words.contains { ["if", "for", "while", "until", "case", "{", "("].contains($0.first ?? "") || $0.first?.hasSuffix("()") == true }
        let isStrict = isPlain && words.first.map { $0.first == "set" && $0.dropFirst().first?.hasPrefix("-e") == true } ?? false
        func goesOn(_ i: Int) -> Bool { parts[i].then == "&&" || isStrict && parts[i].then == ";" }
        var out: [Act] = [], folder = "", on = ["": branch].compactMapValues { $0 }
        for i in parts.indices {
            let line = parts[..<i].lastIndex { [";", "&"].contains($0.then) }.map { $0 + 1 } ?? 0
            let isProven = !parts[line..<i].contains { $0.then != "&&" } && !parts[i...].indices.contains { !goesOn($0) && parts[$0].then != "" }
            if ["cd", "pushd"].contains(words[i].first) { folder = words[i].dropFirst().first ?? "~"; continue }
            if let (verb, args) = gh(words[i]) {
                if verb == "create", !args.contains(where: { ["--dry-run", "--web", "-w"].contains($0) }) { out.append(Act(kind: .request, isProven: false)) }
                if verb == "merge" { out.append(Act(kind: .accepted, isProven: isProven && !args.contains { $0.hasSuffix("-auto") })) }
                continue
            }
            guard let (verb, args, elsewhere) = git(words[i]) else { continue }
            let place = elsewhere ?? folder, plain = args.filter { !$0.hasPrefix("-") }
            func has(_ options: String...) -> Bool { args.contains(where: options.contains) }
            switch verb {
            case "checkout", "switch":
                // Without its good end it is not known where one is.
                on[place] = goesOn(i) && !has("--") && (plain.count == 1 || has("-b", "-B", "-c", "-C")) ? plain.first : nil
            case "commit" where !has("--dry-run", "--amend"): out.append(Act(kind: .commit, text: message(args), folder: place, isProven: isProven))
            case "push" where !has("--dry-run", "-n", "--delete", "-d", "--tags"):
                let isLoud = isPlain && line == i && parts[i].then == ";" && !parts[i].text.replacingOccurrences(of: "2>&1", with: "").contains(">") && !words[..<i].contains { ["exit", "exec", "return", "set"].contains($0.first ?? "") }
                let refs = plain.dropFirst().filter { !$0.hasPrefix(":") }
                if plain.count > 1, refs.isEmpty { continue }
                for ref in refs.isEmpty ? ["HEAD"] : Array(refs) {
                    let target = (ref.split(separator: ":").last.map(String.init) ?? "").replacingOccurrences(of: "refs/heads/", with: "").trimmingCharacters(in: ["+"])
                    out.append(Act(kind: .push, branch: target == "HEAD" ? on[place] : target, folder: place, isProven: isProven, isLoud: isLoud))
                }
            case "merge" where !has("--abort", "--quit", "--no-commit", "--squash"): out.append(Act(kind: .merge, branch: on[place], folder: place, isProven: isProven))
            default: break
            }
        }
        return out
    }

    /// The simple commands and what stands behind each: `&&`, `||`, `|`, `&`, `;` (also for a new line) or nothing.
    private static func split(_ s: Data) -> [(text: String, then: String)] {
        // By bytes: every sign that counts is one, and a command can be a whole program.
        let s = [UInt8](s)
        var out: [(text: String, then: String)] = [], part: [UInt8] = [], quote: UInt8?, i = 0
        func end(_ sign: String) {
            if part.contains(where: { !isSpace($0) }) { out.append((String(decoding: part, as: UTF8.self), sign)) } else if sign != ";", sign != "", !out.isEmpty { out[out.count - 1].then = sign }
            part = []
        }
        while i < s.count {
            let c = s[i], next = i + 1 < s.count ? s[i + 1] : 0
            i += 1
            if c == UInt8(ascii: "\\"), quote != UInt8(ascii: "'"), i < s.count { part += [c, next]; i += 1; continue }
            if let q = quote { if c == q { quote = nil }; part.append(c); continue }
            switch c {
            case UInt8(ascii: "'"), UInt8(ascii: "\""): quote = c; part.append(c)
            // `2>&1` and `&>` lead somewhere, they end nothing.
            case UInt8(ascii: "&") where part.last == UInt8(ascii: ">") || next == UInt8(ascii: ">"): part.append(c)
            case UInt8(ascii: "&"), UInt8(ascii: "|"):
                if next == c { i += 1 }
                end(String(repeating: c == UInt8(ascii: "&") ? "&" : "|", count: next == c ? 2 : 1))
            case UInt8(ascii: ";"), 10: end(";")
            default: part.append(c)
            }
        }
        // A quote that never ends: nothing is certain.
        end(quote == nil ? "" : "|")
        return out
    }
    private static func isSpace(_ c: UInt8) -> Bool { c == 32 || c >= 9 && c <= 13 }

    private static func words(_ s: String) -> [String] {
        var out: [String] = [], word: [UInt8] = [], quote: UInt8?, isOpen = false
        func end() { if isOpen || !word.isEmpty { out.append(String(decoding: word, as: UTF8.self)) }; (word, isOpen) = ([], false) }
        for c in s.utf8 {
            if let q = quote { if c == q { quote = nil } else { word.append(c) } }
            else if c == UInt8(ascii: "'") || c == UInt8(ascii: "\"") { quote = c; isOpen = true }
            else if isSpace(c) { end() } else { word.append(c) }
        }
        end()
        return out
    }

    /// What git is asked to do, and in which other folder.
    private static func git(_ words: ArraySlice<String>) -> (verb: String, args: [String], folder: String?)? {
        guard words.first == "git" else { return nil }
        var rest = words.dropFirst(), folder: String?
        while let w = rest.first, w.hasPrefix("-") {
            if w == "-C" { folder = rest.dropFirst().first }
            rest = rest.dropFirst(w == "-c" || w == "-C" ? 2 : 1)
        }
        // Where its words are sent is no word for git.
        return rest.first.map { ($0, rest.dropFirst().filter { !$0.contains(">") }, folder) }
    }

    /// `gh pr VERB`, GitHub's own program.
    private static func gh(_ words: ArraySlice<String>) -> (verb: String, args: [String])? {
        guard words.first == "gh", let i = words.firstIndex(of: "pr"), i + 1 < words.endIndex else { return nil }
        return (words[i + 1], Array(words[(i + 2)...]))
    }

    /// The first line of the message, if the command holds it.
    private static func message(_ args: [String]) -> String? {
        guard let m = args.firstIndex(where: { $0 == "--message" || $0.hasPrefix("-") && !$0.hasPrefix("--") && $0.hasSuffix("m") }), m + 1 < args.count else { return nil }
        let lines = args[m + 1].split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        return lines.first { !$0.isEmpty && !$0.hasPrefix("$(cat <<") }.map { Text.cut($0, 160) }
    }

    /// Whether what the command printed shows the commit: git's own line, or its message in a list of commits.
    static func shows(_ output: String, _ text: String?) -> Bool {
        output.contains("] ") && line.matches(output) || text.map { t in output.split(whereSeparator: \.isNewline).contains { $0.hasSuffix(t) && listed.matches(String($0.dropLast(t.count))) } } ?? false
    }
    private static let line = Pattern(#"(?m)^\[[^\]\n]+ [0-9a-f]{7,40}\] "#)
    private static let listed = Pattern(#"^\W*[0-9a-f]{7,40} (\([^)]*\) )?$"#)

    /// The project's main line.
    private static let main: Set<String> = ["dev", "main", "master"]

    /// Where work went in, or nil if it did not or that is not certain. `isGood`: the whole command ended well.
    static func arrived(_ a: Act, _ output: String, isGood: Bool) -> String? {
        var branch = isGood && (a.isProven || a.isLoud && !output.contains("error:") && !output.contains("fatal:")) ? a.branch : nil
        if a.kind == .push {
            if output.contains("Everything up-to-date") { return nil }
            branch = pushed.all(in: output).compactMap { $0[0] }.first(where: main.contains) ?? branch
        } else {
            if output.contains("Already up to date") { return nil }
            if merged.matches(output) { branch = a.branch }
        }
        return branch.flatMap { main.contains($0) ? $0 : nil }
    }
    private static let pushed = Pattern(#"(?m)^\s*[*+]?\s*(?:\[new branch\]|[0-9a-f]{7,40}\.{2,3}[0-9a-f]{7,40})\s+\S+ -> (\S+)"#)
    private static let merged = Pattern(#"(?m)^(Fast-forward|Merge made by )"#)
}

/// One log, of a chat or of an agent, from its first line on.
final class Log: @unchecked Sendable {
    private struct Call {
        var id: String, answer: String
        /// Its own description, what it does to a repository, and what it shows the user, once it has ended well.
        var words: String?
        var acts: [Shell.Act] = []
        var shows: Outcome?
        var isWatched: Bool { !acts.isEmpty || shows != nil }
    }
    struct Task { var id: String, name: String?, at: Date }
    struct Note { var how: Ended.How, at: Date }

    private var tail: Tail
    /// Of an agent in a workflow run: the first line carries the start of the whole run.
    private let isInRun: Bool, isAgent: Bool
    /// The file, as of the last look.
    var stamp: Stamp? { tail.stamp }

    private(set) var steps: [WorkStep] = []
    private var calls: [Call] = [], index: [String: Int] = [:], open: Set<String> = []
    private var runBegan: Date?
    private(set) var began: Date?, last: Date?
    private(set) var context: Int?
    /// The last answer: which model and version of Claude Code wrote it, and when. And how full the memory was each time it got summarized.
    private(set) var answer: (model: String, version: String?, at: Date)?, sizes: [(model: String, size: Sizes.Size)] = []
    private(set) var commits: [Commit] = [], results: [Outcome] = []
    private var lastResults: [String: Date] = [:]
    private(set) var rounds: [Round] = []
    private var stretches: [Stretch] = [], mode: Stretch.Kind?, since = Date.distantPast
    /// What the user or somebody else wrote last, which is when the answer began.
    private var asked: Date?
    private(set) var said: (text: String, at: Date)?
    /// Background commands, workflow runs by the id of their task, when an agent or a run was started last, and what ended.
    private(set) var commands: [Task] = [], runs: [String: String] = [:], started: [String: Date] = [:], notes: [String: Note] = [:]
    private var seen: Set<String> = []

    /// `from`: only its end is wanted.
    init(_ path: String, isAgent: Bool, isInRun: Bool = false, from: Int64 = 0) { (tail, self.isAgent, self.isInRun) = (Tail(path, from: from), isAgent, isInRun) }

    func update() {
        // `tail` is out of the way while its lines come in.
        var t = tail
        t.read(restart: forget, feed)
        tail = t
    }

    private func forget() {
        (steps, calls, index, open, runBegan, began, last, context, commits, results, lastResults, rounds) = ([], [], [:], [], nil, nil, nil, nil, [], [], [:], [])
        (answer, sizes) = (nil, [])
        (stretches, mode, since, asked, said, commands, runs, started, notes, seen) = ([], nil, .distantPast, nil, nil, [], [:], [:], [:], [])
    }

    // MARK: records

    private func feed(_ line: UnsafeRawBufferPointer) {
        guard line.count > 2, isAgent && began == nil || Reading.matters(line) else { return }
        if line.count > 700, began != nil, result(line) { return }
        let data = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: line.baseAddress!), count: line.count, deallocator: .none)
        autoreleasepool { if let r = (try? JSONSerialization.jsonObject(with: data)) as? JSON { feed(r) } }
    }

    /// Takes the result of one call from a long line without parsing it; false if it has to be parsed. Only real keys
    /// match, since a quote inside a text is escaped.
    private func result(_ line: UnsafeRawBufferPointer) -> Bool {
        let base = line.baseAddress!
        var id: String?, time: Date?, isResult = false, failed = false, at = 0
        func has(_ mark: StaticString) -> Bool { line.count - at > mark.utf8CodeUnitCount && memcmp(base + at, mark.utf8Start, mark.utf8CodeUnitCount) == 0 }
        func value(_ skip: Int) -> String { String(decoding: line[(at + skip)...].prefix(100).prefix { $0 != 34 }, as: UTF8.self) }
        while at < line.count, let quote = memchr(base + at, 34, line.count - at) {
            at = UnsafeRawPointer(quote) - base
            if has(#""type":"tool_result""#) { isResult = true }
            else if has(#""is_error":true"#) { failed = true }
            else if has(#""tool_use_id":""#) { if id != nil { return false }; id = value(15) }
            else if time == nil, has(#""timestamp":""#) { time = Times.iso(value(13)) }
            else if has(#""agentId":"#) && isResult && !isAgent || has(#""status":"async_launched""#) || has(#""backgroundTaskId""#) || has(#""task_id""#) || has(#""taskId""#)
                        || has(#""resumedAgentId""#) || has(#""revivedAgentId""#) || has(#""isSidechain":true"#) && !isAgent { return false }
            at += 1
        }
        guard isResult, let id, let time else { return false }
        if let i = index[id], calls[i].isWatched { return false }
        finish(id, time, failed)
        return true
    }

    private func feed(_ r: JSON) {
        // The copies of a record that Claude Code also keeps have no time.
        guard let at = r.isoTime("timestamp"), isAgent || r.bool("isSidechain") != true else { return }
        if isInRun, runBegan == nil { runBegan = at; return }
        if began == nil { began = at }
        last = max(last ?? at, at)
        switch r.string("type") {
        case "assistant": assistant(r, at)
        case "user": user(r, at)
        case "system":
            switch r.string("subtype") {
            case "turn_duration": rest(at)
            case "stop_hook_summary" where r.bool("preventedContinuation") != true: rest(at)
            case "compact_boundary":
                context = nil
                if let a = answer, let size = Sizes.told(r, at: at, after: a.at) { sizes.append((a.model, size)) }
            default: break
            }
        case "attachment": if let a = r["attachment"] as? JSON { ends(a.string("prompt") ?? Self.text(a["prompt"]), at) }
        case "queue-operation": if r.string("operation") == "enqueue" { ends(r.string("content"), at) }
        default: break
        }
    }

    private func assistant(_ r: JSON, _ at: Date) {
        guard let m = r["message"] as? JSON, let blocks = m["content"] as? [JSON] else { return }
        let isError = r.bool("isApiErrorMessage") == true
        if m.string("model") == "<synthetic>", !isError { return }
        if !isError, let u = m["usage"] as? JSON {
            let full = ["input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens"].compactMap { u.whole($0) }.reduce(0, +)
            if full > 0 { context = full; answer = m.string("model").map { ($0, r.string("version"), at) } }
        }
        if mode == nil { turn(.writing, asked ?? at) }
        var spoke = false
        for b in blocks {
            if let t = b.string("text"), b.string("type") == "text" { (said, spoke) = ((t, at), true) }
            guard b.string("type") == "tool_use", let id = b.string("id"), let name = b.string("name"), index[id] == nil else { continue }
            let input = b["input"] as? JSON ?? [:]
            index[id] = steps.count
            steps.append(WorkStep(at: at, kind: WorkStep.Kind(name), text: ChatReader.words(Reading.Tool(id: id, name: name, input: input)), failed: false))
            calls.append(Call(id: id, answer: m.string("id") ?? id, words: input.string("description"),
                              acts: name == "Bash" ? Shell.acts(in: input.string("command") ?? "", branch: r.string("gitBranch")) : [], shows: Self.shows(name, input, at)))
            open.insert(id)
            turn(.waiting, at)
        }
        if isError || spoke && m.string("stop_reason") == "end_turn" { rest(at) }
    }

    private func user(_ r: JSON, _ at: Date) {
        guard let m = r["message"] as? JSON else { return }
        let results = (m["content"] as? [JSON] ?? []).filter { $0.string("type") == "tool_result" }
        if !results.isEmpty {
            let more = r["toolUseResult"] as? JSON
            for b in results {
                guard let id = b.string("tool_use_id") else { continue }
                let failed = b.bool("is_error") == true
                if let i = index[id], steps[i].seconds == nil, calls[i].isWatched {
                    let said = ["stdout", "stderr"].map { more?.string($0) ?? "" } + [Self.text(b["content"]) ?? ""]
                    came(calls[i], more, isGood: !failed && more?["backgroundTaskId"] == nil, said.joined(separator: "\n"), at)
                }
                finish(id, at, failed)
                if let more, results.count == 1 { background(more, index[id], at) }
            }
            return
        }
        guard r.bool("isCompactSummary") != true, let text = Self.text(m["content"]) else { return }
        if text.hasPrefix(Reading.interruption) { rest(at); return }
        asked = at
        if ends(text, at) || r.string("promptSource") != nil || r.bool("isMeta") != true && !text.hasPrefix("<") { open = []; turn(.writing, at) }
    }

    private static func text(_ content: Any?) -> String? {
        content as? String ?? (content as? [JSON])?.compactMap { $0.string("type") == "text" ? $0.string("text") : nil }.joined(separator: "\n")
    }

    // MARK: steps and rhythm

    private func finish(_ id: String, _ at: Date, _ failed: Bool) {
        last = max(last ?? at, at)
        guard let i = index[id], steps[i].seconds == nil else { return }
        steps[i].seconds = max(0, at.timeIntervalSince(steps[i].at))
        steps[i].failed = failed
        if open.remove(id) != nil, open.isEmpty, mode == .waiting { turn(.writing, at) }
    }

    private func rest(_ at: Date) { open = []; turn(nil, at) }

    private func turn(_ new: Stretch.Kind?, _ time: Date) {
        // A clock can be put back.
        let at = max(time, since)
        guard new != mode else { return }
        if let mode { Self.add(Stretch(kind: mode, from: since, to: at), to: &stretches) } else { rounds.append(Round(from: at)) }
        if new == nil { rounds[rounds.count - 1].to = at }
        (mode, since) = (new, at)
    }

    /// Of the same kind as the one before it, or too short to be seen on a line: they are one.
    private static func add(_ s: Stretch, to all: inout [Stretch]) {
        guard let to = s.to, to > s.from else { return }
        if let l = all.last, l.to == s.from, l.kind == s.kind || to.timeIntervalSince(s.from) < 2 { all[all.count - 1].to = to } else { all.append(s) }
    }

    /// The rhythm since then. `end`: when it was over, if it is.
    func rhythm(since then: Date, end: Date?) -> [Stretch] {
        var out = Array(stretches.suffix(from: (stretches.lastIndex { $0.to! < then } ?? -1) + 1))
        guard let mode else { return out }
        if let end { Self.add(Stretch(kind: mode, from: since, to: end), to: &out) }
        else if let l = out.last, l.to == since, l.kind == mode { out[out.count - 1].to = nil } else { out.append(Stretch(kind: mode, from: since, to: nil)) }
        return out
    }

    /// The call that runs, or between two calls what was said last.
    var step: Present? {
        if let i = steps.indices.last(where: { open.contains(calls[$0].id) }) { return Present(text: steps[i].text, since: steps[i].at) }
        return mode == nil ? nil : Present(text: said.map { Text.preview($0.text, limit: 160) }, since: since)
    }

    /// How many of the newest finished steps failed without one that worked, if that is three or more. What one answer
    /// started is one step: ten pictures refused in one go are one failure.
    var failing: Int? {
        guard mode != nil else { return nil }
        var row = 0, i = steps.count
        while i > 0 {
            let answer = calls[i - 1].answer, first = calls[..<i].lastIndex { $0.answer != answer }.map { $0 + 1 } ?? 0, these = steps[first..<i]
            if these.contains(where: { $0.seconds != nil && !$0.failed }) { break }
            if these.allSatisfy({ $0.seconds != nil }) { row += 1 }
            i = first
        }
        return row >= 3 ? row : nil
    }

    // MARK: what came of it

    /// Something shown to the user, if the call ends well.
    private static func shows(_ tool: String, _ input: JSON, _ at: Date) -> Outcome? {
        if tool == "SendUserFile" {
            let paths = input["files"] as? [String] ?? []
            return paths.isEmpty ? nil : Outcome(at: at, kind: .files, name: input.string("caption").map(Text.firstSentence) ?? (paths[0] as NSString).lastPathComponent, paths: paths)
        }
        let isPage = tool == "Artifact" && input.string("file_path") != nil || tool.hasSuffix("__publish_version") || tool.hasSuffix("__publish_files")
        return isPage ? Outcome(at: at, kind: .page, name: input.string("title")) : nil
    }

    /// The command says what it wanted; that it happened is proven by its good end or by what it printed.
    private func came(_ c: Call, _ more: JSON?, isGood: Bool, _ output: String, _ at: Date) {
        if var o = c.shows, isGood {
            o.at = at
            if o.kind == .page { o.link = more?.string("url") ?? Self.page.groups(in: output)?.first.flatMap { $0 } }
            if o.kind == .files || o.link != nil { add(o, o.link ?? o.paths.joined(separator: "\n")) }
        }
        let texts = c.acts.filter { $0.kind == .commit }.count == 1
        for var a in c.acts {
            // Of a very long output only a part is there.
            if more?["persistedOutputPath"] != nil { a.isLoud = false }
            var o = Outcome(at: at, kind: .push, name: c.words ?? c.acts.last { $0.text != nil }?.text)
            switch a.kind {
            case .commit: if a.isProven && isGood || Shell.shows(output, texts ? a.text : a.text ?? "\n") { commits.append(Commit(at: at, text: a.text)) }
            case .push, .merge:
                guard let branch = Shell.arrived(a, output, isGood: isGood) else { continue }
                (o.kind, o.branch) = (a.kind == .push ? .push : .merge, branch)
                add(o, branch + " " + a.folder)
            case .request, .accepted:
                (o.kind, o.link) = (a.kind == .request ? .request : .accepted, Self.request.groups(in: output)?.first.flatMap { $0 })
                if isGood, a.isProven || a.kind == .request && o.link != nil || output.contains("Merged pull request") { add(o, "\(o.kind) \(o.link ?? c.id)") }
            }
        }
    }
    private static let page = Pattern(#"(https://claude\.ai/[^\s"'<>()\\]*[\w/-])"#), request = Pattern(#"(https://[^\s"'<>()\\]+/pull/\d+)"#)

    /// The same thing within a minute is one.
    private func add(_ o: Outcome, _ thing: String) {
        if let before = lastResults[thing], o.at.timeIntervalSince(before) < 60 { return }
        lastResults[thing] = o.at
        results.append(o)
    }

    // MARK: what it started

    private func background(_ r: JSON, _ call: Int?, _ at: Date) {
        if r.string("status") == "async_launched" {
            if let id = r.string("agentId") { started[id] = at }
            else if let task = r.string("taskId"), let run = r.string("runId") { runs[task] = run; started[run] = at }
        } else if let id = r.string("backgroundTaskId") { commands.append(Task(id: id, name: call.map { steps[$0].text }, at: call.map { steps[$0].at } ?? at)) }
        else if let id = r.string("resumedAgentId") ?? r.string("revivedAgentId") { started[id] = at }
        else if let id = r.string("task_id"), r["task_type"] != nil { notes[id] = Note(how: .stopped, at: at) }
        // `forked`: the agent of a skill, with its result.
        else if let id = r.string("agentId"), let s = r.string("status"), let how = s == "forked" ? (r.bool("success") == false ? .failed : .finished) : Self.how(s) { notes[id] = Note(how: how, at: at) }
    }

    private static func how(_ status: String) -> Ended.How? { ["completed": .finished, "failed": .failed, "killed": .stopped, "stopped": .stopped][status] }

    /// Reads the notes that tell of an ended task. True if the text is such a note.
    @discardableResult
    private func ends(_ text: String?, _ at: Date) -> Bool {
        guard let raw = text.map(Data.init(raw:)), raw.has("<task-notification>") else { return false }
        var starts: [Int] = []
        while let next = raw.range(of: Data("<task-notification>".utf8), in: (starts.last ?? 0)..<raw.count) { starts.append(next.upperBound) }
        for (i, start) in starts.enumerated() {
            let note = Data(raw[start..<(i + 1 < starts.count ? starts[i + 1] : raw.count)])
            // What the agent wrote stands behind, and can be long.
            let head = String(decoding: note.prefix(1500), as: UTF8.self).components(separatedBy: "</task-notification>")[0]
            // The same note comes again when Claude gets to read it. By then the agent may have been sent on.
            guard let id = Reading.tag("task-id", head), let how = Reading.tag("status", head).flatMap(Self.how), seen.insert(head).inserted else { continue }
            if note.has("is waiting on its own background work"), !note.has("report was delivered to you") { continue }
            notes[id] = Note(how: how, at: at)
        }
        return true
    }
}

/// A chat with everything it started.
private final class Crew: @unchecked Sendable {
    final class Agent: @unchecked Sendable {
        let id: String, run: String?, path: String
        var log: Log?, stamp: Stamp?, metaStamp: Stamp?, meta: JSON = [:], ended: Ended?
        init(_ id: String, _ run: String?, _ path: String) { (self.id, self.run, self.path) = (id, run, path) }
        var metaPath: String { path.dropLast(6) + ".meta.json" }
        /// The last sign of life.
        var last: Date? { log?.last ?? stamp?.modified }
        func update() { if log == nil { log = Log(path, isAgent: true, isInRun: run != nil) }; log!.update() }
    }
    final class Run {
        enum End { case result, failed }
        let id: String
        var journal: Tail, agents: [(id: String, phase: String?, name: String?)] = [], results: [String: End] = [:]
        var recordStamp: Stamp?, record: JSON = [:], planned: [String]?, ended: Ended?
        init(_ id: String, _ folder: String) { (self.id, journal) = (id, Tail(folder + "/journal.jsonl")) }
    }

    let log: Log, home: String, folder: String
    private var agents: [String: Agent] = [:], runs: [String: Run] = [:]
    private var folders: [String: Stamp] = [:], looked = Date.distantPast
    private(set) var work: Work?, atWork = 0
    /// What the logs that were read tell about the size of a memory: agents run in the same program.
    var sizes: [(model: String, size: Sizes.Size)] { log.sizes + agents.values.flatMap { $0.log?.sizes ?? [] } }

    init(_ path: String, _ home: String) { (log, self.home, folder) = (Log(path, isAgent: false), home, String(path.dropLast(6))) }

    private var inside: String { folder + "/subagents" }
    private var within: String { inside + "/workflows" }

    /// `born`: the start of the chat's process; what an earlier one ran is gone. `over`: the end of its last turn, if none goes on.
    func update(chat: String, born: Date, over: Date?, isOpen: Bool, reach: TimeInterval, now: Date) {
        log.update()
        look(now)
        let then = now - reach
        for r in runs.values where r.ended == nil { settle(r, born) }
        for a in agents.values where a.ended == nil || log.started[a.id].map({ $0 > a.ended!.at }) == true { settle(a, born) }
        // Its own steps are only read when somebody looks, and only of what the page can show.
        let shown = agents.values.filter { isOpen && ($0.ended?.at ?? now) >= then }
        DispatchQueue.concurrentPerform(iterations: shown.count) { shown[$0].update() }
        for a in shown { settle(a, born) }
        for a in agents.values where a.ended.map({ $0.at < then }) == true { a.log = nil }
        atWork = agents.values.count { $0.ended == nil }
        work = isOpen ? describe(chat, shown, born, over, then) : nil
    }

    // MARK: what there is

    /// Looks for new files, only in folders that changed; into all of them once a minute, because an old agent can be sent on.
    private func look(_ now: Date) {
        let isAll = now.timeIntervalSince(looked) >= 60 || now < looked
        if isAll { looked = now }
        func names(_ folder: String) -> [String] {
            guard let s = Stamp.folder(folder), isAll || folders[folder] != s else { return [] }
            folders[folder] = s
            return Files.names(in: folder)
        }
        func take(_ folder: String, _ run: String?) {
            for n in names(folder) where n.hasPrefix("agent-") && n.hasSuffix(".jsonl") {
                let id = String(n.dropFirst(6).dropLast(6)), path = folder + "/" + n
                // A link could lead anywhere.
                if agents[id] == nil { if Stamp.isFile(path) { agents[id] = Agent(id, run, path) } }
                else if isAll, let a = agents[id], a.ended != nil, a.run == nil, Stamp(a.metaPath) != a.metaStamp { a.ended = nil }
            }
        }
        take(inside, nil)
        for n in names(within) where n.hasPrefix("wf_") && runs[n] == nil { runs[n] = Run(n, within + "/" + n) }
        for r in runs.values {
            if isAll, r.ended != nil, Stamp(r.journal.path) != r.journal.stamp { r.ended = nil; for a in agents.values where a.run == r.id { a.ended = nil } }
            if r.ended == nil || folders[within + "/" + r.id] == nil { take(within + "/" + r.id, r.id) }
        }
    }

    // MARK: what is over, and by what proof

    private func settle(_ r: Run, _ born: Date) {
        r.journal.read(restart: { (r.agents, r.results) = ([], [:]) }) { line in
            guard let j = (try? JSONSerialization.jsonObject(with: Data(line))) as? JSON, let id = j.string("agentId") else { return }
            switch j.string("type") {
            case "started":
                r.results[id] = nil
                if !r.agents.contains(where: { $0.id == id }) { r.agents.append((id, j.string("phase"), j.string("label"))) }
            case "result": r.results[id] = .result
            // Never seen in 162 runs: an agent that failed just has no result.
            case "failed", "error": r.results[id] = .failed
            default: break
            }
        }
        let path = folder + "/workflows/\(r.id).json", s = Stamp(path)
        if s != r.recordStamp { (r.recordStamp, r.record) = (s, Files.object(path) ?? [:]) }
        // Started again after its record, it goes on.
        if let s, let how = ["completed": Ended.How.finished, "killed": .stopped, "failed": .failed][r.record.string("status") ?? ""], s.modified >= (r.journal.stamp?.modified ?? .distantPast) - 2 {
            let end = r.record.time("startTime").flatMap { a in r.record.number("durationMs").map { a + $0 / 1000 } }
            r.ended = Ended(at: end ?? s.modified, how: how, proof: .record)
            for p in r.record["workflowProgress"] as? [JSON] ?? [] {
                if let id = p.string("agentId"), r.results[id] == nil, ["failed", "error"].contains(p.string("state")) { r.results[id] = .failed }
            }
        } else if let n = note(log.runs.first { $0.value == r.id }?.key ?? r.id), n.at >= log.started[r.id] ?? .distantPast { r.ended = Ended(at: n.at, how: n.how, proof: .note) }
        else {
            let last = agents.values.filter { $0.run == r.id }.compactMap { Stamp($0.path)?.modified }.max()
            if let at = [last, r.journal.stamp?.modified].compactMap({ $0 }).max(), at < born - 5 { r.ended = Ended(at: at, how: .gone, proof: .restart) }
        }
    }

    private func settle(_ a: Agent, _ born: Date) {
        a.stamp = Stamp(a.path)
        let s = Stamp(a.metaPath)
        if s != a.metaStamp { (a.metaStamp, a.meta) = (s, Files.object(a.metaPath) ?? [:]) }
        a.ended = nil
        guard let last = a.last else { return }
        if let run = a.run.flatMap({ runs[$0] }) {
            if let end = run.results[a.id] { a.ended = Ended(at: last, how: end == .failed ? .failed : .finished, proof: .journal) }
            else if let end = run.ended { a.ended = Ended(at: min(last, end.at), how: end.how == .gone ? .gone : .stopped, proof: .run) }
        }
        else if a.meta.bool("finished") == true { a.ended = Ended(at: last, how: .finished, proof: .mark) }
        else if a.meta.bool("stoppedByUser") == true { a.ended = Ended(at: last, how: .stopped, proof: .mark) }
        // Not from before it was sent on.
        else if let n = note(a.id), n.at >= last - 2, n.at >= log.started[a.id] ?? .distantPast { a.ended = Ended(at: n.at, how: n.how, proof: .note) }
        else if last < born - 5 { a.ended = Ended(at: last, how: .gone, proof: .restart) }
    }

    /// The end of a task goes to the chat or to the agent that started it.
    private func note(_ id: String) -> Log.Note? { log.notes[id] ?? agents.values.lazy.compactMap { $0.log?.notes[id] }.first }

    // MARK: what the page draws

    private func describe(_ chat: String, _ shown: [Agent], _ born: Date, _ over: Date?, _ then: Date) -> Work {
        var things: [Thing] = []
        for r in runs.values where (r.ended?.at ?? .distantFuture) >= then {
            let mine = shown.filter { $0.run == r.id }
            let failed = r.agents.count { a in r.results[a.id] == .failed || mine.contains { $0.id == a.id && $0.ended == nil && $0.log?.failing != nil } }
            let parent = log.started[r.id] != nil ? chat : agents.values.first { $0.log?.started[r.id] != nil }?.id
            things.append(Thing(id: r.id, kind: .run, name: r.record.string("workflowName") ?? name(r), parent: parent,
                                startedAt: log.started[r.id] ?? r.record.time("startTime") ?? mine.compactMap { $0.log?.began }.min(), ended: r.ended, queue: queue(r), failed: failed))
        }
        for a in shown {
            guard let l = a.log else { continue }
            let entry = a.run.flatMap { runs[$0] }?.agents.first { $0.id == a.id }
            let parent = a.run ?? a.meta.string("parentAgentId") ?? (a.meta.whole("spawnDepth") ?? 1 <= 1 && !a.meta.isEmpty ? chat : nil)
            things.append(Thing(id: a.id, kind: .agent, name: entry?.name ?? a.meta.string("description"), phase: entry?.phase ?? a.meta.string("workflowPhase"), parent: parent, startedAt: l.began, ended: a.ended,
                                brought: a.ended?.how == .finished ? l.said.map { Text.preview($0.text, limit: 160) } : nil,
                                step: a.ended == nil ? l.step : nil, failing: a.ended == nil ? l.failing : nil, stretches: l.rhythm(since: then, end: a.ended?.at), commits: l.commits.filter { $0.at >= then }, results: l.results.filter { $0.at >= then }))
        }
        for (owner, l) in [(chat, log)] + shown.compactMap({ a in a.log.map { (a.id, $0) } }) {
            for c in l.commands {
                let end = l.notes[c.id] ?? note(c.id)
                let ended = end.map { Ended(at: $0.at, how: $0.how, proof: .note) } ?? (c.at < born - 5 ? Ended(at: born, how: .gone, proof: .restart) : nil)
                if ended?.at ?? .distantFuture >= then { things.append(Thing(id: c.id, kind: .command, name: c.name, parent: owner, startedAt: c.at, ended: ended)) }
            }
        }
        things.sort { ($0.startedAt ?? .distantFuture, $0.id) < ($1.startedAt ?? .distantFuture, $1.id) }
        var rounds = log.rounds
        if let over, let l = rounds.last, l.to == nil { rounds[rounds.count - 1].to = max(l.from, over) }
        return Work(context: log.context, failing: over == nil ? log.failing : nil, stretches: log.rhythm(since: then, end: over), rounds: rounds, commits: log.commits, results: log.results, things: things)
    }

    /// Its script is kept as `NAME-wf_ID.js`.
    private func script(_ r: Run) -> String? { Files.names(in: folder + "/workflows/scripts").first { $0.hasSuffix("-\(r.id).js") } }
    private func name(_ r: Run) -> String? { script(r).map { String($0.dropLast(r.id.count + 4)) } }

    private func queue(_ r: Run) -> [Phase] {
        if r.planned == nil {
            let path = script(r).map { folder + "/workflows/scripts/" + $0 }
            let text = path.flatMap { Files.bytes($0, 0, 1 << 20) }.map { String(decoding: $0, as: UTF8.self) } ?? ""
            r.planned = Self.phases.groups(in: text)?.first.flatMap { $0 }.map { Self.title.all(in: $0).compactMap { $0[1] } } ?? []
        }
        var names: [String?] = r.planned!
        for a in r.agents where !names.contains(a.phase) { names.append(a.phase) }
        return names.map { n in
            let mine = r.agents.filter { $0.phase == n }, done = mine.count { r.results[$0.id] == .result }
            return Phase(name: n, done: done, running: r.ended == nil ? mine.count { r.results[$0.id] == nil } : 0, waiting: r.ended == nil ? nil : 0)
        }
    }
    private static let phases = Pattern(#"\bphases\s*:\s*\[([\s\S]*?)\]\s*,?\s*\}"#)
    private static let title = Pattern(#"[{,]\s*title\s*:\s*(['"`])(.*?)\1"#)

    // MARK: on demand

    func steps(of id: String?) -> [WorkStep]? {
        guard let id else { log.update(); return log.steps }
        guard let a = agents[id] else { return nil }
        a.update()
        return a.log!.steps
    }

    func stamps(isOpen: Bool) -> [Stamp?] {
        let live = agents.values.filter { $0.ended == nil }.sorted { $0.id < $1.id }, going = runs.values.filter { $0.ended == nil }.sorted { $0.id < $1.id }
        return [Stamp.folder(inside), Stamp.folder(within)] + live.flatMap { [Stamp($0.metaPath)] + (isOpen ? [Stamp($0.path)] : []) }
            + going.flatMap { [Stamp($0.journal.path), Stamp(folder + "/workflows/\($0.id).json"), Stamp.folder(within + "/" + $0.id)] }
    }
}

/// The work of all chats. It remembers how far it read each log.
final class AgentReader {
    let home: String
    private var crews: [String: Crew] = [:], sizes: Sizes
    init(home: String, writes: Bool) { (self.home, sizes) = (home, Sizes(home: home, writes: writes)) }

    /// `logs`: where each chat writes, and when its process started.
    func read(_ chats: inout [Chat], logs: [String: (path: String, born: Date)], isOpen: Bool, reach: TimeInterval, now: Date) {
        crews = crews.filter { id, c in logs[id].map { $0.path.dropLast(6) == c.folder } ?? false }
        for (id, l) in logs where crews[id] == nil { crews[id] = Crew(l.path, home) }
        let work = chats.compactMap { c in crews[c.id].map { ($0, c, logs[c.id]!.born) } }
        DispatchQueue.concurrentPerform(iterations: work.count) { i in
            let (crew, c, born) = work[i]
            crew.update(chat: c.id, born: born, over: c.turn.endedAt, isOpen: isOpen, reach: reach, now: now)
        }
        sizes.learn(work.flatMap { $0.0.sizes }, now: now)
        for i in chats.indices {
            guard let c = crews[chats[i].id] else { continue }
            (chats[i].agentsAtWork, chats[i].work) = (c.atWork, c.work)
            guard let a = c.log.answer else { continue }
            chats[i].work?.whole = sizes.whole(own: c.log.sizes.filter { $0.model == a.model }.map(\.size), model: a.model, version: a.version, context: c.log.context)
        }
    }

    func steps(chat: String, of id: String?) -> [WorkStep]? { crews[chat]?.steps(of: id) }
    func stamps(isOpen: Bool) -> [Stamp?] { crews.sorted { $0.key < $1.key }.flatMap { $0.value.stamps(isOpen: isOpen) } }
}

extension WorkStep.Kind {
    init(_ tool: String) {
        switch tool {
        case "Read", "Grep", "Glob": self = .read
        case "Edit", "Write", "NotebookEdit": self = .write
        case "Bash": self = .run
        case "WebSearch", "WebFetch": self = .web
        case "Agent", "Task", "Workflow", "SendMessage": self = .start
        case "AskUserQuestion", "ExitPlanMode": self = .ask
        default: self = tool.hasPrefix("mcp__") ? .web : .other
        }
    }
}
