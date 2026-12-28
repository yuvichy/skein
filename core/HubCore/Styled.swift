import Foundation

/// A stretch of a text that looks different. Places are counted in UTF-16, as `NSRange` does.
public struct Span: Encodable, Equatable, Sendable {
    /// `dim`: the bar in front of a quote.
    public enum Kind: String, Encodable, Sendable { case bold, italic, code, link, dim }
    public var start: Int, length: Int, kind: Kind
    /// Of a link: of the web, or for a letter.
    @OrNull public var url: String?
}

/// Claude's words as they stand in Claude: dashes for points, numbers and what stands below them kept, and marks for bold,
/// slanted, code and links. The rules are those of the pop-up before this app (last_message.py), and signs of code that only
/// look like marks stay, as in `Text`.
public struct Styled: Equatable, Sendable {
    public private(set) var text = "", spans: [Span] = []
    /// It was longer.
    public private(set) var cut = false
    private var place = 0

    public init(_ markdown: String, limit: Int = 20_000) {
        cut = markdown.utf8.count > limit && markdown.count > limit
        var inCode = false, isBlank = true, isFirst = true
        for raw in (cut ? String(markdown.prefix(limit)) : markdown).split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") { inCode.toggle(); continue }
            // One blank line at most, none at the beginning, and a rule is none.
            if !inCode, line.isEmpty { isBlank = true; continue }
            if !inCode, Self.isRule(line) { continue }
            if !isFirst { add(isBlank ? "\n\n" : "\n") }
            (isBlank, isFirst) = (false, false)
            if inCode { add("  " + raw.replacing(/\s+$/, with: ""), .code) } else { row(line, indent: raw.prefix { $0 == " " || $0 == "\t" }.count) }
        }
        if cut { add("…") }
    }

    private static func isRule(_ s: String) -> Bool { rule.matches(s) }
    private static let rule = Pattern(#"^(?:[-*_]{3,}|\|?\s*:?-{2,}:?\s*(?:\|\s*:?-{1,}:?\s*)*\|?)$"#)
    private static let head = Pattern(#"^#{1,6}\s+(.*)$"#), quote = Pattern(#"^>\s?(.*)$"#), box = Pattern(#"^[-*+]\s+\[([ xX])\]\s+(.*)$"#)
    private static let point = Pattern(#"^[-*+]\s+(.*)$"#), number = Pattern(#"^(\d+[.)])\s+(.*)$"#)

    private mutating func row(_ s: String, indent: Int) {
        let pad = String(repeating: "  ", count: min(indent / 2, 12))
        if s.hasPrefix("|") {
            add(pad)
            for (i, cell) in s.split(separator: "|").map({ $0.trimmingCharacters(in: .whitespaces) }).filter({ !$0.isEmpty }).enumerated() { if i > 0 { add("  ") }; inline(cell) }
        } else if let g = Self.head.groups(in: s) { inline(g[0] ?? "", .bold) }
        else if let g = Self.quote.groups(in: s) { add(pad); add("▎ ", .dim); inline(g[0] ?? "", .italic) }
        else if let g = Self.box.groups(in: s) { add(pad + (g[0] == " " ? "[ ] " : "[x] ")); inline(g[1] ?? "") }
        else if let g = Self.point.groups(in: s) { add(pad + "- "); inline(g[0] ?? "") }
        else if let g = Self.number.groups(in: s) { add(pad + (g[0] ?? "") + " "); inline(g[1] ?? "") }
        else { add(pad); inline(s) }
    }

    private static let marks = Pattern([
        #"(?<!`)(?:`([^`]+)`|``([^`]+(?:`(?!`)[^`]+)*)``)(?!`)"#,
        #"!?\[((?:[^\]\[]|\[[^\]\[]*\])*+)\]\(((?:[^()\s]|\([^()\s]*\))++)(?:\s+"[^"]*")?\)"#,
        #"(?<![\w/*])(\*{2,3})(?=[^\s*])([^*]+(?:\*(?!\*)[^*]+)*)(?<!\s)\5(?![\w/*])"#,
        #"(?<![\w/])__(?=[^\s_])(?!\w+__)([^_]+(?:_(?!_)[^_]+)*)(?<!\s)__(?!\w)"#,
        #"(?<![\w*/])\*(?![\s./])([^*]+)(?<!\s)\*(?![\w*/])"#,
        #"(?<![\w/])_(?=[^\s_])([^_]+)(?<!\s)_(?![\w/])"#,
        #"(https?://[^\s<>()`*]*[^\s<>().,;:!?'"`*])"#,
    ].joined(separator: "|"))

    private mutating func inline(_ s: String, _ base: Span.Kind? = nil) {
        guard s.contains(where: { "*_`[:".contains($0) }) else { return add(s, base) }
        var at = s.startIndex
        for (range, g) in Self.marks.found(in: s) {
            add(String(s[at..<range.lowerBound]), base)
            at = range.upperBound
            if let code = g[0] ?? g[1] { add(code, .code) }
            else if let url = g[3] {
                let label = Text.plainLines(g[2] ?? "").joined(), shown = label.isEmpty ? url : label
                // Another address, such as one of a file, is for nobody to click.
                if ["https://", "http://", "mailto:"].contains(where: { url.lowercased().hasPrefix($0) }) { add(shown, .link, url) } else { add(shown, base) }
            } else if let words = g[5] ?? g[6] { inline(words, .bold) }
            else if let words = g[7] ?? g[8] { inline(words, .italic) }
            else if let url = g[9] { add(url, .link, url) }
        }
        add(String(s[at...]), base)
    }

    private mutating func add(_ s: String, _ kind: Span.Kind? = nil, _ url: String? = nil) {
        guard !s.isEmpty else { return }
        let n = s.utf16.count
        if let kind { spans.append(Span(start: place, length: n, kind: kind, url: url)) }
        text += s
        place += n
    }
}
