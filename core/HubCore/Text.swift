import Foundation

enum Text {
    /// The lines of a Markdown text without its signs. Lines of code are left out if asked.
    static func plainLines(_ markdown: String, code keepCode: Bool = true) -> [String] {
        var out: [String] = [], inCode = false
        for raw in markdown.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") { inCode.toggle(); continue }
            if inCode { if keepCode { out.append(line) }; continue }
            if isRule(line) { continue }
            line = withoutHead(line)
            if line.hasPrefix("|") {
                line = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: ", ")
            }
            out.append(inline(line))
        }
        return out
    }

    /// Without the signs of a headline or a quote before it; "#5" is none.
    private static func withoutHead(_ line: String) -> String {
        var rest = line[...]
        while true {
            let afterSigns = rest.first == ">" ? rest.dropFirst() : rest.drop { $0 == "#" }
            guard afterSigns.startIndex > rest.startIndex, rest.first == ">" || afterSigns.first ?? " " == " " else { return String(rest) }
            rest = afterSigns.drop { $0 == " " || $0 == "\t" }
        }
    }

    /// One line for a preview, cut between two words.
    static func preview(_ markdown: String, limit: Int = 280) -> String {
        // Only the beginning is looked at: a message can be megabytes.
        let line = plainLines(String(markdown.prefix(limit * 8))).filter { !$0.isEmpty }.joined(separator: " ")
        return cut(line, limit)
    }

    /// The first sentence of a line.
    static func sentence(_ line: String) -> String { firstOne.first(in: line).map { String(line[$0]) } ?? line }
    private static let firstOne = Pattern(#"^.*?[.!?](?<!\be\.g\.|\bi\.e\.|\bz\.B\.)(?=\s|$)"#)

    /// Of a text; its headline only if there is no sentence.
    static func firstSentence(_ markdown: String) -> String {
        let lines = plainLines(String(markdown.prefix(4000))).filter { !$0.isEmpty }
        return cut(sentence(lines.first(where: firstOne.matches) ?? lines.first ?? ""), 280)
    }

    // MARK: one line for a reply

    private enum Block { case words(String), item(String), row(String), code(String), head(String) }

    /// What a reply is about, in one line: its first sentence, with more if that alone says too little, and never half a thought if
    /// there is another way. If it begins with a list, a table or code, the first whole pieces of that.
    static func opening(_ markdown: String, _ limit: Int = 110) -> String {
        let told = marked(markdown).last { $0.mark != "failed" }.map { [Block.words($0.text)] }
        let all = told ?? blocks(String(markdown.prefix(8000)))
        // Code and tables only if there is nothing else, headlines before them.
        let start = all.firstIndex { if case .words = $0 { true } else if case .item = $0 { true } else { false } }
            ?? all.firstIndex { if case .row = $0 { true } else { false } } ?? all.firstIndex { if case .head = $0 { true } else { false } } ?? all.startIndex
        guard start < all.endIndex else { return "" }
        let rest = all[(start + 1)...]
        func pieces(_ first: [String]) -> [String] {
            first + rest.prefix { if case .item = $0 { true } else if case .row = $0 { true } else { false } }.map { b in
                switch b { case let .item(s), let .row(s), let .words(s), let .code(s), let .head(s): thought(s) }
            }
        }
        /// As many whole pieces as there is room for; nil for none.
        func join(_ lead: String, _ parts: [String]) -> String? {
            guard let first = parts.first, lead.count + first.count < limit else { return nil }
            var out = lead + first
            for (i, p) in parts.enumerated().dropFirst() {
                if out.count + p.count + 2 > limit { return out + (i < parts.count ? "…" : "") }
                out += "; " + p
            }
            return out
        }
        switch all[start] {
        case let .words(s) where s.hasSuffix(":") && sentence(whole: s) == s && !rest.isEmpty:
            let lead = String(s.dropLast())
            let parts: [String]
            var isAll = true
            switch rest.first! {
            case let .words(next): parts = [sentence(whole: next)]
            case let .code(line): parts = [line]; if case .code? = rest.dropFirst().first { isAll = false }
            default: parts = pieces([])
            }
            if let line = join(lead + ": ", parts) { return line + (isAll ? "" : "…") }
            // No room for a whole piece: its beginning, if that says anything.
            let room = limit - lead.count - 2
            return room >= 30 && !parts.isEmpty ? lead + ": " + shorten(parts[0], room) : shorten(lead, limit, always: true)
        case let .words(s):
            let first = sentence(whole: s)
            guard first.count < 16 else { return shorten(first, limit) }
            var more = s.dropFirst(first.count).trimmingCharacters(in: .whitespaces)
            if more.isEmpty, case let .words(next)? = rest.first { more = next }
            let next = sentence(whole: more)
            return next.isEmpty || next.hasSuffix(":") || first.count + next.count + 1 > limit ? first : first + " " + next
        case let .item(s):
            let first = sentence(whole: s)
            return first.count < 25 && first == s && !".!?".contains(s.last ?? " ") ? join("", pieces([first])) ?? shorten(first, limit) : shorten(first, limit)
        case let .row(s): return join("", pieces([s])) ?? shorten(s, limit)
        case let .code(s), let .head(s): return shorten(s, limit)
        }
    }

    private static func blocks(_ markdown: String) -> [Block] {
        var out: [Block] = [], inCode = false, isOpen = false, rows = 0
        for raw in markdown.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") { inCode.toggle(); isOpen = false; continue }
            if inCode { if !line.isEmpty { out.append(.code(line)) }; continue }
            if line.isEmpty || isRule(line) { isOpen = false; if line.isEmpty { rows = 0 }; continue }
            if line.hasPrefix("|") {
                rows += 1; isOpen = false
                // Its first row only names the columns.
                if rows == 2, case .row? = out.last { out.removeLast() }
                out.append(.row(line.split(separator: "|").map { inline($0.trimmingCharacters(in: .whitespaces)) }.filter { !$0.isEmpty }.joined(separator: ", ")))
                continue
            }
            let isHead = withoutHead(line) != line && line.hasPrefix("#") || boldLine.matches(line)
            line = webPage.replace(in: inline(withoutHead(line)), with: "$1")
            if isHead { out.append(.head(line)); isOpen = false; continue }
            if let item = listed.groups(in: line)?[0] { out.append(.item(item)); isOpen = false; continue }
            // Nothing but an address says nothing.
            if link.matches(raw.description) && link.replace(in: String(raw), with: "").allSatisfy(\.isWhitespace) || addressOnly.matches(raw.description) { out.append(.head(line)); isOpen = false; continue }
            if isOpen, case let .words(before)? = out.last { out[out.count - 1] = .words(before + " " + line) } else { out.append(.words(line)) }
            isOpen = !".:!?".contains(line.last ?? ".")
        }
        return out
    }
    private static let boldLine = Pattern(#"^\*\*[^*]+\*\*:?$"#), listed = Pattern(#"^(?:[-*+]|\d+[.)])\s+(?:\[[ xX]\]\s+)?(.+)$"#)
    private static let webPage = Pattern(#"\bhttps?://(?:www\.)?([^\s/?#<>()]+)(?:[/?#][^\s<>()]*[^\s<>().,;:!?'"])?/?"#), addressOnly = Pattern(#"^\s*<?https?://\S+$"#)

    /// The first sentence, with the quote or bracket that closes after it. A small letter after the point goes on with it.
    private static func sentence(whole s: String) -> String { wholeOne.first(in: s).map { String(s[$0]) } ?? s }
    private static let wholeOne = Pattern(#"^.*?[.!?]["”’')\]]*(?<!\be\.g\.|\bi\.e\.|\bz\.B\.|\betc\.|\bvs\.)(?=\s+[^\p{Ll}\s]|\s*$)"#)
    /// A piece of a list, which needs no full stop.
    private static func thought(_ s: String) -> String { let t = sentence(whole: s); return t.last.map { ".;,".contains($0) } == true ? String(t.dropLast()) : t }

    /// At the end of a thought if there is one in the second half, else between two words. `always`: it is only a part anyway.
    private static func shorten(_ s: String, _ limit: Int, always: Bool = false) -> String {
        guard s.count > limit else { return always ? s + "…" : s }
        let head = String(s.prefix(limit + 1))
        /// From the third of the way on that is given, and not inside a bracket that would stay open.
        func last(_ p: Pattern, _ thirds: Int) -> String.Index? {
            p.places(in: head).last { e in head.distance(from: head.startIndex, to: e) >= limit * thirds / 3 && head[..<e].count { $0 == "(" } <= head[..<e].count { $0 == ")" } }
        }
        let good = last(pause, 2) ?? last(comma, 2) ?? last(pause, 1) ?? last(comma, 1)
        if let good { return head[..<good].trimmingCharacters(in: CharacterSet(charactersIn: " ,;:")) + "…" }
        return cut(s, limit)
    }
    private static let comma = Pattern(", "), pause = Pattern(#"[;:] | \(| [–—] | (?:and|but|or|so|because|which|while|und|aber|oder|weil) "#)

    static func cut(_ s: String, _ limit: Int) -> String {
        guard let end = s.index(s.startIndex, offsetBy: limit, limitedBy: s.endIndex), end != s.endIndex else { return s }
        let head = s[..<end]
        let space = head.lastIndex(of: " ").flatMap { head.distance(from: $0, to: end) < 30 ? $0 : nil } ?? end
        return head[..<space].trimmingCharacters(in: CharacterSet(charactersIn: " ,;:.")) + "…"
    }

    /// A table's `|---|:--|` line, or a horizontal rule.
    private static func isRule(_ s: String) -> Bool {
        s.count >= 3 && s.contains("-") && s.allSatisfy { "-|: ".contains($0) }
    }

    /// Without the signs around bold and slanted words, around code, and without link addresses. What stands in code stays
    /// as it is, and signs that are not around words may be code: `build/**/tmp`, `__init__`, `*.o`.
    private static func inline(_ s: String) -> String {
        guard s.contains(where: { "*_`[".contains($0) }) else { return s }
        var t = s, spans: [String] = []
        if t.contains("`") {
            // A sign that stands for a piece of code until the rest is done.
            t = t.replacingOccurrences(of: "\u{1}", with: "")
            spans = code.all(in: t).map { $0[0] ?? $0[1] ?? "" }
            t = code.replace(in: t, with: "\u{1}")
        }
        if t.contains("](") { t = link.replace(in: t, with: "$1") }
        if t.contains("__") { t = under.replace(in: t, with: "$1") }
        if t.contains("*") { t = slanted.replace(in: bold.replace(in: t, with: "$2"), with: "$1") }
        if spans.isEmpty { return t }
        let around = t.split(separator: "\u{1}", omittingEmptySubsequences: false)
        return zip(around, spans + [""]).map { $0 + $1 }.joined()
    }
    private static let code = Pattern(#"(?<!`)(?:`([^`]+)`|``([^`]+(?:`(?!`)[^`]+)*)``)(?!`)"#)
    private static let link = Pattern(#"!?\[([^\]\[]*)\]\([^()\s\x01]*\)"#)
    private static let bold = Pattern(#"(?<![\w/*])(\*{2,3})(?=[^\s*])([^*]+(?:\*(?!\*)[^*]+)*)(?<!\s)\1(?![\w/*])"#)
    private static let under = Pattern(#"(?<![\w/])__(?=[^\s_])(?!\w+__)([^_]+(?:_(?!_)[^_]+)*)(?<!\s)__(?!\w)"#)
    private static let slanted = Pattern(#"(?<![\w*/])\*(?![\s./])([^*]+)(?<!\s)\*(?![\w*/])"#)

    /// What a chat says on a line of its own for somebody who is not there: `result: the door is blue`, `needs input: ...`, `failed: ...`.
    static func marked(_ markdown: String) -> [(mark: String, text: String)] {
        // They stand at the end, and a message can be megabytes.
        plainLines(String(markdown.suffix(40_000)), code: false).compactMap { l in mark.groups(in: l).flatMap { g in g[0].flatMap { m in g[1].map { (m.lowercased(), $0) } } } }
    }
    private static let mark = Pattern(#"^\W{0,4}(result|needs input|failed):\W{0,3}\s*(\S.*)$"#, ignoreCase: true)
}
