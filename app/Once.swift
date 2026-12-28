import Foundation

/// Whether a request sends something out of the Mac or deletes something, or a rule that "Always allow" would add covers such commands. Then "Allow"
/// is lit first (Words.swift), so that one quick Enter never opens the door for good. That is all this is for: it reads words, keeps nothing from
/// running, and does not know what a script does. What else counts for the user is `allowOnceFirst` in the config (Settings.swift). Left out on purpose:
/// writing over a file with > or mv.
struct Once: Sendable {
    /// One command as it runs in the end, without what stands in front of it. `isOpen`: it is the beginning of a rule, and anything may follow.
    fileprivate struct Run { var words: [String] = [], fed = "", isOpen = false }
    private let tool: String
    private var runs: [Run] = [], isListed = false

    init(tool: String, command: String? = nil, rules: [String] = []) {
        self.tool = tool
        do {
            if let command { runs = try Shell.runs(command) }
            for rule in rules {
                guard let star = rule.firstIndex(of: "*") else { runs += try Shell.runs(rule); continue }
                // Up to the first star it is certain. A star that belongs to a word stays there: "git pu*".
                let head = rule[..<star]
                runs += try Shell.runs(head.last == ":" ? String(head.dropLast()) : head.last.map(\.isWhitespace) ?? true ? String(head) : head + "*", isOpen: true)
            }
            isListed = command == nil ? !Self.words(tool).isDisjoint(with: Self.names) : runs.contains(where: Self.isListed)
        // What cannot be taken apart counts, too.
        } catch { isListed = true }
    }

    /// `more`: beginnings of commands, in whole words, and names of tools.
    func holds(_ more: [String] = []) -> Bool {
        isListed || more.contains { m in
            var words = m.split(whereSeparator: \.isWhitespace).map(String.init)
            guard let first = words.first else { return false }
            words[0] = Self.program(first)
            return m == tool || runs.contains { Self.fits(words.map { [$0] }, $0) }
        }
    }

    // MARK: the list

    private static let names: Set = ["delete", "remove", "trash", "drop", "erase", "destroy", "purge", "send", "publish", "share", "post", "reply", "comment", "push", "submit", "deploy", "merge", "upload"]

    /// The program and what follows it; a word that begins with a hyphen or has a "=" may stand anywhere behind.
    private static let list = [
        "rm|rmdir|unlink|shred|srm|trash|truncate|mkfs*|newfs_*|dropdb|rimraf|del-cli", "find -delete", "dd of=*", "diskutil erase*|secureErase|reformat|partitionDisk|zeroDisk", "diskutil apfs delete*|erase*",
        "git push|clean|restore|rm|send-email", "git lfs|subtree push", "git reset --hard|--merge|--keep", "git branch|tag -d|-D|--delete", "git stash drop|clear", "git worktree remove", "git switch -f|--force|--discard-changes", "git update-ref -d|--delete",
        "git reflog expire|delete", "git gc --prune*", "jj git push", "hg push",
        "gh|glab pr|mr|issue|release|repo|gist|run|workflow|label|project|cache|ssh-key|gpg-key|codespace create|new|edit|delete*|close|reopen|merge|comment|review|ready|lock|unlock|transfer|pin|unpin|fork|rename|archive|unarchive|sync|upload|add|run|rerun|cancel|enable|disable|update-branch|revert|*-create|*-add|*-edit|*-delete|*-archive",
        "gh secret|variable set|delete|remove", "gh|glab api -f|-F|--field*|--raw-field*|--input*",
        "npm|pnpm|yarn|bun|cargo|uv|poetry|hatch|flit|lerna|changeset publish|unpublish|yank|deprecate", "yarn npm publish", "yarn workspace * publish", "gem push|yank", "twine upload",
        "docker|podman push|rm|rmi", "docker|podman image|container|volume|network|system|builder|compose|manifest push|rm|prune", "docker|podman build|buildx --push", "docker|podman compose down -v|--volumes", "docker-compose down -v|--volumes",
        "vercel|vc deploy|redeploy|promote|rollback|rm|remove", "netlify|netlify-cli|ntl deploy|*:delete", "firebase|firebase-tools deploy|*:deploy|*:delete|*:remove",
        "wrangler deploy|publish|delete|rollback", "wrangler pages|versions|triggers|secret deploy|upload|put|delete", "wrangler r2|kv * put|delete",
        "fly|flyctl deploy|launch|destroy", "fly|flyctl apps|machine|machines|volumes destroy", "kubectl apply|delete|replace|patch|scale", "terraform|tofu apply|destroy", "aws s3 cp|mv|sync|rm|rb", "aws * delete-*|terminate-*",
        "cdk|sam|sls|serverless deploy|destroy|remove", "pulumi up|destroy", "helm install|upgrade|uninstall|delete|rollback|push", "supabase db|functions push|reset|deploy|delete", "gsutil cp|mv|rm|rsync", "rclone sync|delete|purge", "redis-cli FLUSH*|flush*",
        "gcloud * deploy|delete|submit|cp|mv|rm|rsync|scp", "gcloud compute|container|sql|alpha|beta * deploy|delete|scp",
        "curl -F|-T|--form*|--json*|--upload-file*", "wget --post-*|--body-*", "sftp", "rsync --delete*|--remove-source-files", "mail|mailx|mutt *", "msmtp|sendmail",
    ].map(pattern)
    /// These only tell what would happen, or leave the files as they are.
    private static let safe = ["git clean|push -n", "rsync -n", "git restore --staged|-S", "git rm --cached"].map(pattern)
    /// Behind these stands the name of a script or a target.
    private static let scripts = ["make|gmake|just|rake", "npm|pnpm|yarn|bun run|run-script", "pnpm|yarn|bun", "node|deno|tsx|perl|ruby|php|osascript|pwsh|source|.", "deno|go run", "git rebase -x|--exec", "fd -x|-X|--exec|--exec-batch"].map(pattern)
    private static func pattern(_ s: String) -> [[String]] { s.split(separator: " ").map { $0.split(separator: "|").map(String.init) } }

    /// What only its other words tell.
    private static func isListed(_ r: Run) -> Bool {
        let args = r.words.dropFirst(), program = r.words.first ?? ""
        // Of rm and its like the options come first: "rm a --help" deletes a.
        if !r.isOpen, args.count == 1 || !fits(list[0], r) {
            let isHelp = ["-h", "--help"].contains(args.last) && args.dropLast().allSatisfy { !$0.hasPrefix("-") }
            if isHelp || args.contains(where: { $0.hasPrefix("--dry-run") && !["=none", "=false"].contains($0.dropFirst(9)) || $0 == "--dryrun" }) || !fits([["-W", "--worktree"]], r) && safe.contains(where: { fits($0, r) }) { return false }
        }
        // Nothing leaves this Mac, or it is a question to GitHub and no change.
        if !r.isOpen, ["curl", "wget"].contains(program) && finds(local, args) && !finds(far, args) || program == "gh" && args.first == "api" && (args.contains("GET") || args.contains("graphql") && finds(query, args) && !finds(mutation, args)) { return false }
        if isNamed(program) || list.contains(where: { fits($0, r) }) || scripts.contains(where: { rests($0[...], r.words[...], r.isOpen).flatMap { starts($0) }.contains { $0.first.map(isNamed) ?? r.isOpen } }) { return true }
        switch program {
        // Alone a name is a branch, else it is a file that gets its old content back.
        case "git":
            return rests([["checkout"]], args, r.isOpen).contains { w in
                if r.isOpen || fits([["-f", "--force", "--ours", "--theirs"]], Run(words: Array(w))) || w.contains("--") { return true }
                let names = w.filter { !$0.hasPrefix("-") }
                return !w.contains { ["-b", "-B", "-t", "--track", "--orphan", "--detach"].contains($0) } && (names.count > 1 || names.contains { $0.contains { "./".contains($0) } })
            }
        case "make", "gmake", "just", "rake": return args.contains(where: isNamed)
        // Alone it deploys.
        case "vercel", "vc": return args.contains("--prod") || args.allSatisfy { $0.hasPrefix("-") } && !args.contains { ["-h", "--help", "-v", "--version"].contains($0) }
        case "curl": return finds(method, args) || fits([["-d", "--data*"]], r) && (r.isOpen || !fits([["-G", "--get"]], r))
        case "wget", "gh": return finds(method, args)
        case "scp", "rsync":
            // To another machine: where it goes stands last, but for options with their values.
            var end = args.endIndex
            while let i = args[..<end].lastIndex(where: { !$0.hasPrefix("-") }) {
                if args[i].prefix(while: { $0 != "/" }).contains(":") { return true }
                if !r.words[i - 1].hasPrefix("-") { break }
                end = i
            }
            return r.isOpen
        case "psql", "mysql", "mariadb", "sqlite3", "duckdb", "clickhouse-client", "cockroach", "sqlcmd", "usql", "pgcli", "mycli", "litecli", "bq", "mongosh", "mysqladmin": return r.isOpen || finds(sql, args + [r.fed])
        default:
            // Of a script in another language only the plain names.
            guard program.hasPrefix("python") || ["node", "deno", "bun", "tsx", "perl", "ruby", "php", "osascript", "pwsh"].contains(program) else { return false }
            let code = args.firstIndex { $0 == "--eval" || $0 == "-Command" || $0.hasPrefix("-") && !$0.hasPrefix("--") && "ceEp".contains($0.last!) }
            return finds(program == "osascript" ? told : inline, (code.map { args[($0 + 1)...] } ?? []) + [r.fed])
        }
    }
    private static func regex(_ s: String) -> NSRegularExpression { try! NSRegularExpression(pattern: s, options: [.anchorsMatchLines]) }
    private static let method = regex(#"^(?:-[A-Za-z]*X[=\n]?|--(?:request|method)[=\n])(?!(?i:get|head)$)\S"#)
    private static let sql = regex(#"(?i)\b(?:drop|truncate|delete\s+from)\b"#)
    private static let inline = regex(#"(?i)\b(?:rmtree|unlink(?:Sync)?|rmSync|rmdir(?:Sync)?|os\.remove|File\.delete|Remove-Item)\b|\brm\("#)
    private static let told = regex(#"(?i)\b(?:send|delete|empty (?:the )?trash)\b"#)
    private static let local = regex(#"^(?:https?://)?(?:localhost|127\.0\.0\.1)(?::\d+)?(?:[/?]|$)"#)
    private static let far = regex(#"^(?!(?:https?://)?(?:localhost|127\.0\.0\.1)(?::\d+)?(?:[/?]|$))(?:https?://|[\w-]+(?:\.[\w-]+)+(?:[:/?]|$))"#)
    private static let query = regex(#"^query=\s*(?:query\b|\{)"#), mutation = regex(#"\bmutation\b"#)
    private static func finds(_ r: NSRegularExpression, _ words: ArraySlice<String>) -> Bool {
        let s = words.joined(separator: "\n")
        return r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    /// ./deploy.sh, clean:all
    private static func isNamed(_ word: String) -> Bool {
        guard let name = word.split(separator: "/").last, word.first != "-", word.allSatisfy({ $0.isLetter || $0.isNumber || "_-./:@~".contains($0) }) else { return false }
        return !words(String(name)).isDisjoint(with: ["deploy", "publish", "release", "clean"])
    }

    /// "delete", "Bed" and "now" of "delete_Bed-now".
    private static func words(_ tool: String) -> Set<String> {
        Set(tool.reduce(into: "") { $0 += $1.isUppercase ? " " + $1.lowercased() : $1.isLetter || $1.isNumber ? String($1) : " " }.split(separator: " ").map(String.init))
    }

    /// What `do shell script "..."` runs.
    fileprivate static func shellScripts(_ words: ArraySlice<String>) -> [String] {
        let s = words.joined(separator: "\n")
        return shellScript.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { Range($0.range(at: 1), in: s).map { s[$0].replacingOccurrences(of: "\\\"", with: "\"") } }
    }
    private static let shellScript = regex(#"do shell script "((?:[^"\\]|\\.)*)""#)

    // MARK: whether it fits

    /// Programs that run what stands behind them. `takes`: their options that have a value. `skips`: words before it. `isText`: a shell reads it again.
    fileprivate static let carriers: [(names: [[String]], takes: String, skips: Int, isText: Bool)] = [
        ("sudo|doas", "ughpCTUDRrt", 0, false), ("env", "uPCS", 0, false), ("xargs", "nIPLsEJRSda", 0, false), ("exec", "a", 0, false), ("nice", "n", 0, false), ("timeout|gtimeout", "sk", 1, false), ("caffeinate", "tw", 0, false),
        ("nohup|command|builtin|time|setsid|arch|busybox|noglob|nocorrect|shx", "", 0, false), ("stdbuf", "ioe", 0, false), ("ionice", "cnp", 0, false), ("flock|repeat", "", 1, false),
        ("eval|trap", "", 0, true), ("watch", "n", 0, true), ("parallel", "jnNIaP", 0, true), ("git submodule foreach", "", 0, true), ("git bisect run", "", 0, false), ("ssh", "bcDEeFIiJLlmOopQRSWw", 1, true), ("python*", "cWX", 0, false), ("npx|bunx|uvx|pnpx", "p", 0, false),
        ("npm|pnpm|yarn|bun|bundle exec|dlx|x", "p", 0, false), ("uv|poetry|pipenv|hatch|op|pipx run", "p", 0, false), ("uv tool run", "", 0, false), ("mise exec|x", "", 0, false), ("docker|podman run", "acehlmpuvw", 1, false), ("docker|podman|kubectl exec", "uewnc", 1, false), ("docker|podman compose exec|run", "uew", 1, false),
    ].map { (pattern($0.0), $0.1, $0.2, $0.3) }

    /// /bin/rm and RM are rm, and wrangler@4 is wrangler.
    fileprivate static func program(_ word: String) -> String {
        let name = word.split(separator: "/").last ?? "/"
        return String(name.first == "@" ? name : name.prefix { $0 != "@" }).lowercased()
    }

    private static func fits(_ p: [[String]], _ r: Run) -> Bool { !rests(p[...], r.words[...], r.isOpen).isEmpty }

    /// What may stand behind these words; nothing if they are not there.
    fileprivate static func rests(_ p: ArraySlice<[String]>, _ w: ArraySlice<String>, _ isOpen: Bool) -> [ArraySlice<String>] {
        guard let want = p.first else { return [w] }
        if want[0].hasPrefix("-") || want[0].contains("=") { return isOpen || w.contains { says(want, $0) } ? rests(p.dropFirst(), w, isOpen) : [] }
        return starts(w).flatMap { s -> [ArraySlice<String>] in
            guard let word = s.first else { return isOpen ? [s] : [] }
            return says(want, word) || isOpen && s.count == 1 && word.last == "*" && want.contains { $0.hasPrefix(word.dropLast()) } ? rests(p.dropFirst(), s.dropFirst(), isOpen) : []
        }
    }

    private static func says(_ want: [String], _ word: String) -> Bool {
        want.contains { a in
            if a == word { return true }
            // Several letters in one, or its value right behind it: -fD, -d@file.
            if a.count == 2, a.first == "-", a != "--" { return word.hasPrefix(a) || word.first == "-" && word.dropFirst().allSatisfy(\.isLetter) && word.contains(a.last!) }
            return a.contains("*") && fnmatch(a, word, 0) == 0
        }
    }

    /// Where the next word may be that belongs to no option. Whether an option takes the word behind it is only known by `takes`; else it is both.
    fileprivate static func starts(_ w: ArraySlice<String>, takes: String? = nil) -> [ArraySlice<String>] {
        var w = w, out: [ArraySlice<String>] = [], isValue = false
        while let word = w.first, out.count < 64 {
            if word.count > 1, word.hasPrefix("-") || word.hasPrefix("+") {
                isValue = !(word == "--" || word.hasPrefix("+") || word.hasPrefix("--no-") || word.contains("="))
                if let takes, !word.hasPrefix("--") {
                    isValue = false
                    if word.firstIndex(where: takes.contains) == word.index(before: word.endIndex) { w = w.dropFirst() }
                }
            } else {
                out.append(w)
                if !isValue { return out }
                isValue = false
            }
            w = w.dropFirst()
        }
        return out + [w]
    }
}

/// Takes a command line apart as a shell would, as far as that question needs it.
private struct Shell {
    /// Something has no end, it is nested too deep, or nobody can say which command it is.
    struct Tangled: Error {}

    private var text: [Unicode.Scalar] = [], at = 0, found: [Once.Run] = []
    /// The beginning of a rule: what it leaves open is no mistake.
    private let isOpen: Bool
    /// No command that somebody means needs more than this, and nobody waits for one that does.
    private var left = 100_000
    private static let deepest = 30, most = 2000
    /// What the whole text is given to read, and the variables that were set in it.
    private var given = "", values: [String: String] = [:]
    /// Words of the shell itself, in front of a command.
    private static let own: Set = ["!", "if", "then", "elif", "else", "while", "until", "do", "coproc"]

    static func runs(_ s: String, isOpen: Bool = false) throws -> [Once.Run] {
        guard s.utf8.count <= Ask.longest else { throw Tangled() }
        var shell = Shell(isOpen: isOpen)
        try shell.read(s, 0)
        return shell.found
    }
    private init(isOpen: Bool) { self.isOpen = isOpen }

    private mutating func spend(_ n: Int, _ depth: Int) throws {
        left -= n
        if left < 0 || depth > Self.deepest || found.count > Self.most { throw Tangled() }
    }
    private func missing() throws { if !isOpen { throw Tangled() } }
    private func isAt(_ s: String, _ n: Int = 0) -> Bool { text.indices.contains(at + n) && s.unicodeScalars.contains(text[at + n]) }

    @discardableResult private mutating func read(_ s: String, _ depth: Int, given fed: String = "") throws -> String? {
        let outer = (text, at, given)
        (text, at, given) = (Array(s.unicodeScalars), 0, fed)
        try spend(text.count, depth)
        let out = try list(until: nil, depth)
        (text, at, given) = outer
        return out
    }

    /// Commands up to this bracket, or to the end. Gives back what they say, if that can be known. `isArray`: they are only words, as in x=(a b).
    @discardableResult private mutating func list(until close: Unicode.Scalar?, _ depth: Int, isArray: Bool = false) throws -> String? {
        try spend(1, depth)
        enum Target { case file, words, end(isIndented: Bool) }
        var all = [(run: Once.Run(fed: given, isOpen: isOpen), isPiped: false)], cases = 0
        // The word that is being read, whether nothing of it was quoted, and what it is if it belongs to < or >.
        var word: String?, isPlain = true, target: Target?
        var inputs: [(run: Int, end: String, isPlain: Bool, isIndented: Bool)] = []
        var isFirst: Bool { all.last!.run.words.allSatisfy(Self.own.contains) }
        // [[ $x == 1 && $y =~ ^(a|b)$ ]] is one command.
        var isTest: Bool { let w = all.last!.run.words; return w.first { !Self.own.contains($0) } == "[[" && word != "]]" && !w.contains("]]") }

        func put(_ s: String) { word = word ?? ""; word! += s }
        func endWord() {
            guard let w = word else { return }
            defer { (word, isPlain, target) = (nil, true, nil) }
            switch target {
            case .file: return
            case .words: all[all.count - 1].run.fed += w + "\n"
            case let .end(isIndented): inputs.append((all.count - 1, w, isPlain, isIndented))
            case nil:
                if isPlain, isFirst { cases += w == "case" ? 1 : w == "esac" ? -1 : 0 }
                if !isArray, all.last!.run.words.allSatisfy({ Self.own.contains($0) || Self.sets($0) || ["export", "local", "declare", "typeset", "readonly"].contains($0) }) { keep(w) }
                if isPlain, w == "{" || w == "}" { word = nil; endRun() } else { all[all.count - 1].run.words.append(w) }
            }
        }
        func endRun(isPiped: Bool = false) {
            endWord()
            if !all.last!.run.words.isEmpty { all.append((Once.Run(fed: given, isOpen: isOpen), isPiped)) }
        }

        var isClosed = false
        while at < text.count, !isClosed {
            let c = text[at]
            if isTest, "()&|<>".unicodeScalars.contains(c) { put(String(c)); at += 1; continue }
            switch c {
            case " ", "\t", "\r": endWord(); at += 1
            case "\n":
                endRun(); at += 1
                for i in inputs { all[i.run].run.fed += try document(i.end, i.isPlain, i.isIndented, depth) }
                inputs = []
            case "#" where word == nil: while at < text.count, text[at] != "\n" { at += 1 }
            case "&" where isAt(">", 1): endWord(); at += 1
            case ";", "&": endRun(); at += 1
            case "|":
                let isOr = isAt("|", 1)
                endRun(isPiped: !isOr); at += isOr || isAt("&", 1) ? 2 : 1
            case "(" where word?.last == "=" && Self.sets(word!): at += 1; put(try list(until: ")", depth + 1, isArray: true) ?? "")
            case "(":
                endRun(); at += 1
                if isAt("("), try sum(depth) { break }
                try list(until: ")", depth + 1)
            case ")":
                endRun(); at += 1
                if cases > 0 { break }
                if close == nil { try missing() } else { isClosed = true }
            case "<", ">":
                // The number in front of it is no word.
                if isPlain, let w = word, w.allSatisfy(\.isNumber) { word = nil } else { endWord() }
                at += 1
                if isAt("(") { at += 1; try list(until: ")", depth + 1); word = "()"; break }
                target = .file
                if c == "<", isAt("<") {
                    at += 1
                    if isAt("<") { target = .words; at += 1 } else { let isIndented = isAt("-"); target = .end(isIndented: isIndented); at += isIndented ? 1 : 0 }
                } else if isAt("<>&|") { at += 1 }
            case "\\":
                at += 1
                if isAt("\n") { at += 1; break }
                put(at < text.count ? String(text[at]) : ""); isPlain = false; at += 1
            case "'": at += 1; put(try plain()); isPlain = false
            case "\"": at += 1; put(try quoted(until: c, depth)); isPlain = false
            case "$" where isAt("'", 1): at += 2; put(try plain(escapes: true)); isPlain = false
            case "$" where isAt("\"", 1): at += 1
            case "$", "`": put(try expansion(depth))
            default: put(String(c)); at += 1
            }
        }
        // A rule that ends here lets every command follow.
        if isOpen, !isClosed, word == nil, all.last!.run.words.isEmpty { found.append(all.last!.run) }
        endRun()
        if close != nil && !isClosed || !inputs.isEmpty { try missing() }
        all.removeAll { $0.run.words.isEmpty }
        if isArray { return all.flatMap(\.run.words).joined(separator: " ") }
        for i in all.indices {
            // What it is given to read by the one before it.
            if all[i].isPiped { all[i].run.fed += Self.says(all[i - 1].run) ?? "" }
            try add(all[i].run, depth)
        }
        return all.count == 1 ? Self.says(all[0].run) : nil
    }

    /// What this command says, if that can be known.
    private static func says(_ r: Once.Run) -> String? {
        let args = r.words.dropFirst()
        switch r.words.first {
        case "echo": return args.drop { $0.hasPrefix("-") }.joined(separator: " ")
        case "printf": return (args.count > 1 ? args.dropFirst() : args).joined(separator: " ")
        case "cat" where args.isEmpty: return r.fed
        case "which", "command" where args.first == "-v": return args.last
        // Settings for the shell.
        case "ssh-agent", "brew", "direnv", "pyenv", "rbenv", "mise", "starship", "zoxide", "fnm", "opam", "dircolors": return ""
        default: return nil
        }
    }

    /// Up to the next ', where nothing means anything else.
    private mutating func plain(escapes: Bool = false) throws -> String {
        var out = String.UnicodeScalarView()
        while at < text.count, text[at] != "'" {
            if escapes, text[at] == "\\", at + 1 < text.count { at += 1 }
            out.append(text[at]); at += 1
        }
        if at == text.count { try missing() }
        at += 1
        return String(out)
    }

    /// Text in which only \, $ and ` mean something.
    private mutating func quoted(until end: Unicode.Scalar?, _ depth: Int) throws -> String {
        var out = ""
        while at < text.count {
            let c = text[at]
            if c == end { at += 1; return out }
            switch c {
            case "\\" where at + 1 < text.count:
                if isAt("\n", 1) {} else { out += (isAt("\"\\$`", 1) ? "" : "\\") + String(text[at + 1]) }
                at += 2
            case "$", "`": out += try expansion(depth)
            default: out.unicodeScalars.append(c); at += 1
            }
        }
        if end != nil { try missing() }
        return out
    }

    /// $x, ${x}, $(command), `command` and $((1 + 2)), at its first sign. Commands in it are commands.
    private mutating func expansion(_ depth: Int) throws -> String {
        try spend(1, depth)
        at += 1
        if text[at - 1] == "`" {
            var inner = String.UnicodeScalarView()
            while at < text.count, text[at] != "`" {
                if text[at] == "\\", isAt("`\\$", 1) { at += 1 }
                inner.append(text[at]); at += 1
            }
            if at == text.count { try missing() }
            at += 1
            return try read(String(inner), depth + 1) ?? "$()"
        }
        if isAt("{") { at += 1; return "${" + (try quoted(until: "}", depth + 1)) + "}" }
        guard isAt("(") else { return "$" }
        at += 1
        if isAt("("), try sum(depth) { return "$()" }
        return try list(until: ")", depth + 1) ?? "$()"
    }

    /// 1 + 2)), at its second bracket. If it does not end like that it is a command in brackets, and nothing was read.
    private mutating func sum(_ depth: Int) throws -> Bool {
        let from = at
        var open = 0
        at += 1
        while at < text.count {
            switch text[at] {
            case "(": open += 1; at += 1
            case ")" where open > 0: open -= 1; at += 1
            case ")":
                if isAt(")", 1) { at += 2; return true }
                at = from
                return false
            case "$", "`": _ = try expansion(depth + 1)
            default: at += 1
            }
        }
        at = from
        return false
    }

    /// The lines up to this one.
    private mutating func document(_ end: String, _ isPlain: Bool, _ isIndented: Bool, _ depth: Int) throws -> String {
        var out = "", line = String.UnicodeScalarView()
        while true {
            guard at < text.count || !line.isEmpty else { try missing(); break }
            if at < text.count, text[at] != "\n" { line.append(text[at]); at += 1; continue }
            at += 1
            let s = isIndented ? String(String(line).drop { $0 == "\t" }) : String(line)
            if s == end { break }
            out += s + "\n"; line = .init()
        }
        at = min(at, text.count)
        guard isPlain else { return out }
        let outer = (text, at)
        (text, at) = (Array(out.unicodeScalars), 0)
        defer { (text, at) = outer }
        return try quoted(until: nil, depth + 1)
    }

    /// This command, and what it runs. `isSure`: it is one, and no value of an option.
    private mutating func add(_ r: Once.Run, _ depth: Int, isSure: Bool = true) throws {
        try spend(r.words.count + 1, depth)
        var r = r
        r.words = Array(r.words.drop { Self.own.contains($0) || Self.sets($0) })
        while let first = r.words.first, let its = meaning(first) {
            try spend(its.utf8.count + r.words.count, depth)
            r.words = its.split(whereSeparator: \.isWhitespace).map(String.init) + r.words.dropFirst()
        }
        if let first = r.words.first { r.words[0] = Once.program(first) }
        // It may be any command.
        if r.words.first?.contains("$") == true { if isSure { throw Tangled() } else { return } }
        found.append(r)
        guard let program = r.words.first else { return }
        let rest = r.words.dropFirst()
        func on(_ w: some Sequence<String>) -> Once.Run { Once.Run(words: Array(w), fed: r.fed, isOpen: r.isOpen) }
        switch program {
        // It only asks what that is, or whether it can be read.
        case "command" where ["-v", "-V"].contains(rest.first), "sh" where rest.first == "-n", "bash" where rest.first == "-n", "zsh" where rest.first == "-n": break
        case "sh", "bash", "zsh", "dash", "ksh", "fish":
            if r.isOpen { found.append(on([])) }
            for s in Once.starts(rest, takes: "oO") {
                // A command line behind -c, else a file with one; and without it, or with -s, what it is given to read.
                let options = rest[..<s.startIndex].filter { $0.hasPrefix("-") && !$0.hasPrefix("--") }
                if options.contains(where: { $0.contains("c") }) { try read(s.first ?? "", depth + 1, given: r.fed) }
                else if options.contains(where: { $0.contains("s") }) || ["-", "/dev/stdin", "/dev/fd/0", nil].contains(s.first) { try read(r.fed, depth + 1) }
                else { try add(on(s), depth + 1, isSure: false) }
            }
        case "find", "fd":
            for i in rest.indices where ["-exec", "-execdir", "-ok", "-okdir", "-x", "-X", "--exec", "--exec-batch"].contains(rest[i]) { try add(on(rest[(i + 1)...].prefix { $0 != ";" && $0 != "+" }), depth + 1) }
        default:
            if program == "git", rest.contains("rebase"), let i = rest.firstIndex(where: { ["-x", "--exec"].contains($0) }) { try read(rest[(i + 1)...].first ?? "", depth + 1) }
            if program == "osascript" { for script in Once.shellScripts(rest + [r.fed]) { try read(script, depth + 1) } }
            for c in Once.carriers {
                let all = Once.rests(c.names[...], r.words[...], r.isOpen).flatMap { Once.starts($0, takes: c.takes) }
                for w in all.map({ $0.dropFirst(c.skips) }) {
                    if !c.isText || w.isEmpty { try add(on(w), depth + 1, isSure: all.count == 1 && !program.hasPrefix("python")) }
                    if c.isText { if w.isEmpty { try read(r.fed, depth + 1) } else { try read(w.joined(separator: " "), depth + 1, given: r.fed) } }
                }
            }
        }
    }

    /// What a variable in the place of a command stands for, if that can be known: it was set before, it has the name of a program, or it says what else.
    private func meaning(_ word: String) -> String? {
        guard word.first == "$" else { return word.contains(where: \.isWhitespace) && !word.contains("/") ? word : nil }
        let inner = word.hasPrefix("${") && word.hasSuffix("}") ? word.dropFirst(2).dropLast() : word.dropFirst(), name = String(inner.prefix { $0 == "_" || $0.isLetter || $0.isNumber }), rest = inner.dropFirst(name.count)
        guard !name.isEmpty, rest.isEmpty || ["[@]", "[*]"].contains(rest) || rest.hasPrefix(":-") else { return nil }
        return values[name] ?? Self.familiar[name.lowercased()] ?? (rest.hasPrefix(":-") ? String(rest.dropFirst(2)) : nil)
    }
    private static let familiar = ["py": "python", "shell": "sh", "editor": "vi", "pager": "less"].merging(["python", "python3", "node", "npm", "npx", "git", "gh", "make", "swift", "swiftc", "cc", "cxx", "clang", "go", "cargo", "uv", "ruby", "bash", "curl", "docker"].map { ($0, $0) }) { $1 }
    /// Remembers A=b. What is set twice may be either.
    private mutating func keep(_ word: String) {
        guard Self.sets(word), let sign = word.firstIndex(of: "=") else { return }
        let name = word[..<sign].filter { $0 != "+" }, value = String(word[word.index(after: sign)...])
        values[name] = [value, nil].contains(values[name]) ? value : "$()"
    }

    /// A=b
    private static func sets(_ word: String) -> Bool {
        guard let sign = word.firstIndex(of: "="), let first = word.first, first == "_" || first.isLetter else { return false }
        return word[..<sign].allSatisfy { $0 == "_" || $0 == "+" || $0.isLetter || $0.isNumber }
    }
}
