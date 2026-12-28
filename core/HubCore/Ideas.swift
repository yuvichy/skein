import Foundation

/// Autopilot's queue.md, the one list of ideas. Read the way autopilot reads it (Python's splitlines,
/// spaces and `in`), because whatever it understands differently could start by mistake:
///   - [ ] Title. Text #tags @/folder        an open item; autopilot skips #needs-user, #blocked, #hold,
///                                           a #from:DATE to come, and one without a folder it can use
///     > 2026-01-02 05:13: what I said       the user's own words (written by this app)
///     any other line                        a note, up to the next item or heading
/// #rough is this app's own tag, always together with #hold: an idea that is not ready to start.
struct Queue {
    struct Item {
        var line: Int
        /// The lines that go with it when it moves, sub-items included, and those of its own notes.
        var block: Range<Int>
        var own: Range<Int>
        var indent: Int
        var isOpen: Bool
        var text: String
        var section: String?
        var parent: Int?
        /// Of its words without the tags, so it stays the same when the idea moves, or gets words or tags.
        var id: String
    }

    static func path(_ home: String) -> String { home + "/.claude/autopilot/queue.md" }

    /// Of the exact content.
    let revision: String
    /// With their line ends: together they are the file, byte for byte.
    let lines: [ArraySlice<UInt8>]
    /// Without them.
    let texts: [String]
    private(set) var items: [Item] = []
    /// Lines that begin with "#", outside of comments.
    private(set) var headings: [Int] = []
    private(set) var endsInComment = false
    /// Old id to new one, of ideas that were reworded (`Journal.renamed`).
    var renamed: [String: String] = [:]

    init(_ bytes: [UInt8]) {
        revision = Self.hash(bytes)
        lines = Self.split(bytes)
        texts = lines.map { String(decoding: Self.body($0), as: UTF8.self) }
        parse()
    }

    /// How many bytes at `i` end a line for autopilot; 0 if none do.
    private static func lineEnd(_ b: UnsafeBufferPointer<UInt8>, _ i: Int) -> Int {
        switch b[i] {
        case 0x0D: i + 1 < b.count && b[i + 1] == 0x0A ? 2 : 1
        case 0x0A, 0x0B, 0x0C, 0x1C, 0x1D, 0x1E: 1
        case 0xC2: i + 1 < b.count && b[i + 1] == 0x85 ? 2 : 0
        case 0xE2: i + 2 < b.count && b[i + 1] == 0x80 && (b[i + 2] == 0xA8 || b[i + 2] == 0xA9) ? 3 : 0
        default: 0
        }
    }

    static func split(_ bytes: [UInt8]) -> [ArraySlice<UInt8>] {
        var out: [ArraySlice<UInt8>] = [], start = 0
        bytes.withUnsafeBufferPointer { b in
            var i = 0
            while i < b.count {
                let n = lineEnd(b, i)
                i += max(1, n)
                if n > 0 { out.append(bytes[start..<i]); start = i }
            }
        }
        if start < bytes.count { out.append(bytes[start...]) }
        return out
    }

    /// A line without its end.
    static func body(_ line: ArraySlice<UInt8>) -> ArraySlice<UInt8> {
        let n = line.withUnsafeBufferPointer { b in [1, 2, 3].first { $0 <= b.count && lineEnd(b, b.count - $0) == $0 } ?? 0 }
        return line.dropLast(n == 1 && line.count > 1 && line.last == 0x0A && line[line.endIndex - 2] == 0x0D ? 2 : n)
    }

    private mutating func parse() {
        enum Kind { case item(Int, Bool, String), stop, blank, note }
        var inComment = false
        let kinds = texts.indices.map { n -> Kind in
            let line = texts[n]
            // For autopilot the lines of a comment are not there at all.
            if inComment { if Self.has(line, "-->") { inComment = false }; return .blank }
            if Self.has(line, "<!--"), !Self.has(line, "-->") { inComment = true; return .blank }
            if line.utf8.first == UInt8(ascii: "#") { headings.append(n); return .stop }
            if let (indent, isOpen, text) = Self.item(line) { return .item(indent, isOpen, text) }
            return Self.strip(line).isEmpty ? .blank : .note
        }
        endsInComment = inComment

        var section: String?, above: [Int] = [], seen: [String: Int] = [:]
        for (n, kind) in kinds.enumerated() {
            if case .stop = kind {
                above = []
                section = Self.strip(String(texts[n].drop { $0 == "#" }))
            }
            guard case let .item(indent, isOpen, text) = kind else { continue }
            var own = n + 1, block = n + 1, onlyNotes = true
            scan: for m in n + 1 ..< max(n + 1, kinds.count) {
                switch kinds[m] {
                case .stop: break scan
                case let .item(other, _, _):
                    if other <= indent { break scan }
                    onlyNotes = false
                    block = m + 1
                case .note:
                    block = m + 1
                    if onlyNotes { own = m + 1 }
                case .blank: break
                }
            }
            above.removeAll { items[$0].indent >= indent }
            let key = Self.key(text)
            seen[key, default: 0] += 1
            items.append(Item(line: n, block: n..<block, own: n..<own, indent: indent, isOpen: isOpen, text: text, section: section,
                              parent: above.last, id: seen[key]! == 1 ? key : "\(key)-\(seen[key]!)"))
            above.append(items.count - 1)
        }
    }

    static func key(_ text: String) -> String { hash(Array(withoutTags(text).utf8)) }

    /// The open idea with this id, or the one that had it before it was reworded.
    func idea(_ id: String) -> Item? {
        var id = id, seen: Set<String> = []
        while seen.insert(id).inserted {
            if let i = items.first(where: { $0.id == id && $0.isOpen }) { return i }
            guard let next = renamed[id] else { break }
            id = next
        }
        return nil
    }

    /// The lines below an item with the user's words: "> 2026-01-02 05:13: what I said", and more of the same.
    func words(of i: Item) -> [String] { i.own.dropFirst().map { Self.strip(texts[$0]) }.filter { $0.hasPrefix(">") } }

    /// `^\s*[-*] \[([ xX])\] (.+)$`: (indent, open, text).
    private static func item(_ line: String) -> (Int, Bool, String)? {
        let all = line.unicodeScalars, rest = all.drop(while: isSpace), head = Array(rest.prefix(6))
        guard head.count == 6, head[0] == "-" || head[0] == "*", head[1] == " ", head[2] == "[", " xX".unicodeScalars.contains(head[3]),
              head[4] == "]", head[5] == " ", rest.dropFirst(6).first != nil else { return nil }
        return (all.distance(from: all.startIndex, to: rest.startIndex), head[3] == " ", strip(String(rest.dropFirst(6))))
    }

    /// Python's `str.isspace`.
    static func isSpace(_ s: Unicode.Scalar) -> Bool {
        switch s.value {
        case 0x09...0x0D, 0x1C...0x20, 0x85, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000: true
        default: false
        }
    }
    /// The same in a pattern.
    static let space = #"[\t-\r\x1c- \x85\xa0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000]"#
    private static let word = #"[^\t-\r\x1c- \x85\xa0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000]"#

    static func strip(_ s: String) -> String {
        let u = s.unicodeScalars
        guard let a = u.firstIndex(where: { !isSpace($0) }), let b = u.lastIndex(where: { !isSpace($0) }) else { return "" }
        return String(u[a...b])
    }

    /// Whether the signs stand there, whatever comes after them: for Swift an accent makes "d" another letter, for autopilot not.
    static func has(_ s: String, _ mark: StaticString) -> Bool {
        var s = s
        return s.withUTF8 { l in l.baseAddress.map { memmem($0, l.count, mark.utf8Start, mark.utf8CodeUnitCount) != nil } ?? false }
    }

    /// FNV-1a: only to tell texts apart, never for safety. Changes compare the bytes themselves.
    static func hash(_ b: [UInt8]) -> String {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for x in b { h = (h ^ UInt64(x)) &* 0x100_0000_01b3 }
        let s = String(h, radix: 16)
        return String(repeating: "0", count: 16 - s.count) + s
    }

    // MARK: tags

    private static let folderTag = Pattern(#"(?:^|\#(space))@(?:"([~/][^"]+)"|([~/]\#(word)+))"#)
    private static let fromTag = Pattern(#"#from(?![\p{L}\p{N}_])(?::(\p{Nd}{4}-\p{Nd}{2}-\p{Nd}{2})(?!\p{Nd}))?"#, ignoreCase: true)
    private static let tags = Pattern(#"(?:^|(?<=\#(space)))#(?:needs-user|blocked|hold|rough|from(?::\#(word)*)?)(?=\#(space)|$)"#, ignoreCase: true)
    private static let stamp = Pattern(#"^\d{4}-\d\d-\d\d \d\d:\d\d: "#), day = Pattern(#"\d{4}-\d\d-\d\d( \d\d:\d\d)?"#)
    private static let condition = Pattern(#"^(?:next )?after [^:.]{1,80}: (?=\S)"#, ignoreCase: true)
    private static let quote = Pattern(#"\buser\b[^"“”()]{0,60}["“]([^"“”]+)["”]"#)
    /// The tags at the end of an item, and those at its beginning: only these are tags for sure, not words about them.
    private static let one = #"(?:#(?:needs-user|blocked|hold|rough|from(?::\#(word)*)?)|@"[~/][^"]+"|@[~/]\#(word)+)"#
    private static let tail = Pattern(#"(?:(?:^|\#(space)+)\#(one)(?=\#(space)|$))+\#(space)*$"#, ignoreCase: true)
    private static let front = Pattern(#"^(?:#(?:needs-user|blocked|hold|rough)\#(space)+)+"#, ignoreCase: true)
    /// What this app adds: `#hold`, for a new idea right after `#rough`. Any other #rough, and #blocked, is somebody else's.
    private static let hold = Pattern(#"\#(space)*(?:#rough\#(space)+)?#hold(?=\#(space)|$)"#, ignoreCase: true)
    private static let blocked = Pattern(#"\#(space)*#blocked(?=\#(space)|$)"#, ignoreCase: true)
    private static let new = Pattern(#"(?:^|\#(space))#rough\#(space)+#hold"#, ignoreCase: true)
    private static let folderInTail = Pattern(#"\#(space)+@(?:"[~/][^"]+"|[~/]\#(word)+)"#)

    /// The folder it names, as autopilot finds it: the first one.
    static func folder(_ text: String) -> String? {
        guard has(text, "@") else { return nil }
        return folderTag.groups(in: text)?.compactMap { $0 }.first
    }

    /// The latest day of its #from tags; "" if none names one; nil without a tag.
    static func fromDay(_ text: String) -> String? {
        guard has(text, "#") else { return nil }
        return fromTag.all(in: text).map { $0[0] ?? "" }.max()
    }

    /// The words of an item without its tags and folder.
    static func withoutTags(_ text: String) -> String {
        // The same with and without tags, also in how many spaces there are: the id is made of it.
        guard has(text, "#") || has(text, "@") || has(text, "  ") else { return text }
        return tags.replace(in: folderTag.replace(in: text, with: ""), with: "").split(separator: " ").joined(separator: " ")
    }

    /// The same text on hold, as a new idea or without either, and perhaps with another folder. Only the tags at its two
    /// ends are touched, and of them only what this app adds: so what was put on hold comes back as it was.
    /// #blocked goes when the user calls one ready that nothing else holds.
    static func retagged(_ text: String, as state: Idea.Status, folder: String?) -> String {
        var words = text, end = ""
        if let r = tail.first(in: words) { (end, words) = (String(words[r]), String(words[..<r.lowerBound])) }
        let out = state == .ready && !has(text.lowercased(), "#hold") ? blocked : hold
        if let r = front.first(in: words) { words = strip(out.replace(in: String(words[r]), with: "") + words[r.upperBound...]) }
        end = out.replace(in: end, with: "")
        if let folder {
            if let r = folderInTail.first(in: end) { end.replaceSubrange(r, with: folder) } else {
                end = String(String.UnicodeScalarView(end.unicodeScalars.reversed().drop(while: isSpace).reversed())) + folder
            }
        }
        let tags = state == .rough ? "#rough #hold" : state == .held ? "#hold" : ""
        if words.isEmpty { return strip(tags + " " + strip(end)) }
        return words + (tags.isEmpty ? "" : " ") + tags + end
    }

    /// The tags and the folder at its two ends, with other words between them.
    static func reworded(_ text: String, _ words: String) -> String {
        var rest = text, end = "", start = ""
        if let r = tail.first(in: rest) { (end, rest) = (String(rest[r]), String(rest[..<r.lowerBound])) }
        if let r = front.first(in: rest) { start = String(rest[r]) }
        return strip(start + strip(words) + (end.isEmpty ? "" : " " + strip(end)))
    }

    // MARK: for the interface

    /// The open ideas. Which of them is next, and why another one waits, only autopilot says.
    func ideas(today: String, home: String, word: AutopilotReader.Word) -> [Idea] {
        var out: [Idea] = []
        for i in items where i.isOpen && !i.text.isEmpty && !Self.isMerge(i.text) {
            var (state, because) = Self.state(i.text, today: today)
            if state == .ready { because = word.waits[i.text] }
            // Two items with the same words are one for autopilot.
            if state == .ready, i.text == word.next, !out.contains(where: { $0.state == .next }) { state = .next }
            let (title, rest) = Self.title(of: i.text)
            var (said, text) = Self.quotes(in: rest)
            var notes: [String] = [], inWords = false
            for n in i.own.dropFirst() {
                let line = Self.strip(texts[n])
                guard line.hasPrefix(">") else { inWords = false; if !line.isEmpty { notes.append(line) }; continue }
                let words = Self.shown(line.dropFirst().hasPrefix(" ") ? String(line.dropFirst(2)) : String(line.dropFirst()))
                if let r = Self.stamp.first(in: words) {
                    said.append(.init(at: String(words[r].dropLast(2)), text: String(words[r.upperBound...])))
                } else if inWords { said[said.count - 1].text += "\n" + words } else { said.append(.init(at: nil, text: words)) }
                inWords = true
            }
            if text?.isEmpty == true { text = nil }
            let folder = Self.folder(i.text)
            var idea = Idea(id: i.id, state: state, because: because, title: Self.shown(title), text: text.map(Self.shown), words: said, notes: notes, folder: folder,
                            notBefore: Self.fromDay(i.text).flatMap { $0 > today ? $0 : nil }, partOf: i.parent.map { items[$0].id }, section: i.section, share: word.shares[i.text], openURL: "", item: i.text)
            idea.openURL = Links.newChat(text: Self.brief(idea), folder: folder.map { Paths.expand($0, home) })
            out.append(idea)
        }
        let order = Idea.Status.allCases
        return out.enumerated().sorted { (order.firstIndex(of: $0.element.state)!, $0.offset) < (order.firstIndex(of: $1.element.state)!, $1.offset) }.map(\.element)
    }

    /// The way this app adds an idea: not ready, and on hold, so that nothing starts it.
    static func isNew(_ text: String) -> Bool { !isMerge(text) && fromDay(text) == nil && has(text, "#hold") && state(text, today: "").0 == .rough }

    /// For a session of the user's own, not an idea.
    static func isMerge(_ text: String) -> Bool { text.utf8.starts(with: "#merge ".utf8) }

    /// The same rules by which autopilot reads or skips an item: what is not `ready` here, it does not start.
    /// So #rough alone counts for nothing here either.
    static func state(_ text: String, today: String) -> (Idea.Status, String?) {
        let low = text.lowercased(), from = fromDay(text)
        if let from, from > today { return (.held, "waits for \(from)") }
        if has(low, "#needs-user") { return (.needsYou, nil) }
        if has(low, "#hold") { return has(low, "#rough") && new.matches(low) ? (.rough, nil) : (.held, "on hold") }
        if has(low, "#blocked") { return (.held, "blocked") }
        if from == "" { return (.needsYou, "its #from tag names no day") }
        return folder(text) == nil ? (.rough, "has no folder yet") : (.ready, nil)
    }

    /// Whether two items are the same to autopilot but for their words.
    static func means(_ a: String, _ b: String) -> Bool { state(a, today: "") == state(b, today: "") && folder(a) == folder(b) && fromDay(a) == fromDay(b) && isMerge(a) == isMerge(b) }

    /// Where a title ends.
    static let ends = [". ", ": ", " (", "; ", "? ", "! "]
    /// The first words of an item as its title, and the rest.
    static func title(of item: String) -> (String, String) {
        var t = withoutTags(item)[...]
        if isMerge(String(t)) { t = t.dropFirst(7) }
        // "shop: Paint" and "shop shelf" name the folder, which is shown by itself.
        if let name = folder(item).map({ ($0 as NSString).lastPathComponent }), t.lowercased().hasPrefix(name.lowercased()), t.count > name.count {
            let rest = t.dropFirst(name.count)
            if rest.hasPrefix(": ") { t = rest.dropFirst(2) } else if rest.hasPrefix(" "), rest.dropFirst().first != "(" { t = rest.dropFirst() }
        }
        // "After the move: paint the fence" is about the fence.
        var when = ""
        let whole = String(t)
        if let r = condition.first(in: whole) { (when, t) = (whole[r].dropLast(2) + ". ", whole[r.upperBound...]) }
        var end = t.endIndex
        for mark in ends { if let r = t.range(of: mark), r.lowerBound > t.startIndex, r.lowerBound < end { end = "?!".contains(mark.first!) ? t.index(after: r.lowerBound) : r.lowerBound } }
        var title = String(t[..<end])
        if end == t.endIndex, title.hasSuffix(".") { title.removeLast() }
        var rest = t[end...].drop { ".:; ".contains($0) }
        if title.count > 90 { (title, rest) = (Text.cut(title, 80), t) }
        return (sentence(title), when + rest)
    }

    /// "LIST OF BOOKS, first version" is a headline in capitals; "NASA closes" is a name.
    private static func sentence(_ s: String) -> String {
        func shouts(_ p: some StringProtocol) -> Bool { let l = p.filter(\.isLetter); return l.count >= 4 && l.allSatisfy(\.isUppercase) }
        let head = shouts(s) ? s[...] : s.prefix { $0 != "," }
        let t = shouts(head) ? head.lowercased() + s.dropFirst(head.count) : s
        return t.prefix(1).uppercased() + t.dropFirst()
    }

    /// What the user said, where an item quotes it as `(user, 2026-01-02 09:30: "...")`, and the text without that.
    static func quotes(in text: String) -> ([Idea.Words], String?) {
        var said: [Idea.Words] = [], rest = text
        var from = rest.startIndex
        while let r = quote.first(in: rest, from: from) {
            let hit = String(rest[r])
            let words = hit.split(whereSeparator: { "\"“”".contains($0) }).dropFirst().first.map(String.init) ?? ""
            let day = day.first(in: hit).map { String(hit[$0]) }
            said.append(.init(at: day, text: words.trimmingCharacters(in: .whitespaces)))
            from = r.upperBound
        }
        // The first bracket goes if it only says who asked for it and when.
        if rest.hasPrefix("(user"), let close = rest.firstIndex(of: ")") {
            rest = rest[rest.index(after: close)...].drop { ".:; ".contains($0) }.description
        }
        return (said, rest.isEmpty ? nil : rest)
    }

    /// The text for a new chat: the clean version, then the user's own words.
    static func brief(_ i: Idea) -> String {
        var parts = [i.title + (i.text.map { "\n\n" + $0 } ?? "")]
        if !i.words.isEmpty { parts.append("My own words:\n" + i.words.map { "\"" + $0.text + "\"" }.joined(separator: "\n")) }
        if !i.notes.isEmpty { parts.append("Notes:\n" + i.notes.joined(separator: "\n")) }
        // A longer address may not open; the list has the rest.
        let whole = parts.joined(separator: "\n\n")
        guard whole.utf8.count > 6000 else { return whole }
        var cut = whole.unicodeScalars[...]
        while cut.count > 6000 || String(cut).utf8.count > 6000 { cut = cut.dropLast(max(1, (String(cut).utf8.count - 6000) / 4)) }
        return String(cut) + "…"
    }

    /// `<!--` in the user's words would hide the rest of the file from autopilot.
    static func stored(_ s: String) -> String { s.replacingOccurrences(of: "<!--", with: "&lt;!--", options: .literal).replacingOccurrences(of: "-->", with: "--&gt;", options: .literal) }
    static func shown(_ s: String) -> String { s.replacingOccurrences(of: "&lt;!--", with: "<!--", options: .literal).replacingOccurrences(of: "--&gt;", with: "-->", options: .literal) }
}
