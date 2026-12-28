import AppKit
import HubCore

// Claude's words on the black, as they stand in Claude: paragraphs, bold, points with a dash or a number, code in a line and as a block, links.
// The reading of the marks is the core's (`Styled`); here every line gets its place. The name of the chat runs in before the first sentence, so the
// closed line under the notch is the reply's own first line, and opening it moves no word.

@MainActor final class Passage {
    /// `of`: the paragraph it was broken from.
    struct Line { var ct: CTLine, at: CGPoint, width: CGFloat, of: NSAttributedString }
    /// Behind code, in white of this strength.
    struct Box { var frame: CGRect, corner: CGFloat, ink: CGFloat }
    struct Link: Equatable { var frame: CGRect, url: String, words: String }
    /// Lines with what lies behind and under them.
    struct Text {
        var lines: [Line] = [], boxes: [Box] = [], strokes: [Box] = [], links: [Link] = [], height: CGFloat = 0
    }
    /// How much of the first line a closed line shows, from its beginning: so wide, and all letters before this one. `isCut`: in the middle of a
    /// sentence, so three dots stand behind it.
    struct Cut: Equatable { var width: CGFloat, end: Int, isCut: Bool }

    let width: CGFloat
    /// Its first paragraph, which is all that a closed line needs.
    let first: Text
    let cut: Cut
    /// Passage from right to left: then the name stands at the right, too.
    let isTurned: Bool
    /// All of it. Set only when it is opened for the first time.
    private(set) lazy var all: Text = makeAll()
    var full: CGFloat { max(Design.Arrive.line, all.height) }
    /// The lower edge of the last whole line above `y`.
    func end(above y: CGFloat) -> CGFloat { all.lines.lazy.map { $0.at.y + Design.Arrive.line }.filter { $0 <= y }.max() ?? y }
    private let styled: (text: String, spans: [Span]), isCut: Bool, start: Paragraph

    private typealias A = Design.Arrive

    /// `spans`: the core has read `text` already. `ends`: what stands there if it has no words.
    init(name: String, text: String, spans: [Span]? = nil, ends: String = "", isCut: Bool = false, width: CGFloat, ink: Inks = Inks()) {
        let read = spans == nil ? Styled(text, limit: A.longest) : nil
        // Signs that nobody can see turn no word around. The places stay as they are.
        styled = (Signs.still(read?.text ?? text), read?.spans ?? spans ?? [])
        (self.width, self.isCut, self.ink) = (width, isCut || read?.cut == true, ink)
        var paragraphs = Paragraph.all(styled.text, styled.spans, most: 1), body = Paragraph(kind: .plain, text: ends)
        // A reply that begins with a point has no point there: its words run in behind the name. One that begins with a block of code has a line before it.
        if let p = paragraphs.first, p.kind != .code { body = p; body.kind = .plain; paragraphs = [] }
        start = body
        isTurned = Self.isTurned(body.text)
        // The name has all the room that its words do not need, and of long words only their beginning.
        let most = width - A.name - min(A.words, Type.width(String(body.text.prefix(200)), .page))
        let title = Type.set(name.split(whereSeparator: \.isWhitespace).joined(separator: " "), .pageName, width: most, most: 1, cut: .word).lines.first
        let lead = Self.attributed(name: title.map { $0.width > 0 ? $0.text : "" } ?? "", most: most, ink)
        let words = NSMutableAttributedString(attributedString: lead)
        words.append(Self.attributed(body, ink))
        var t = Text()
        Self.put(words, into: &t, x: 0, width: width, isTurned: isTurned)
        first = t
        cut = Self.cut(words.string as NSString, from: lead.length, t, width, isTurned)
        self.words = words.string
    }
    private let ink: Inks
    /// What the first paragraph says, with the name.
    let words: String
    /// The whole of it, to be read aloud.
    var spoken: String { styled.text }
    /// The words of the closed line, name included.
    var closed: String {
        (words as NSString).substring(to: cut.end).trimmingCharacters(in: .whitespaces) + (cut.isCut ? "…" : "")
    }

    /// From where on its closed line has other words than the one of `old`: behind the last word with which both begin.
    func differs(from old: Passage) -> CGFloat {
        guard !isTurned, !old.isTurned, let l = first.lines.first else { return 0 }
        let same = closed.commonPrefix(with: old.closed, options: .literal) as NSString, space = same.rangeOfCharacter(from: .whitespaces, options: .backwards)
        return space.location == NSNotFound ? 0 : CTLineGetOffsetForStringIndex(l.ct, space.upperBound, nil)
    }

    /// The greys. With more contrast they are lighter.
    struct Inks: Equatable {
        var one = Design.Black.one, two = Design.Black.two, three = Design.Black.three
    }

    // MARK: paragraphs

    struct Paragraph {
        enum Kind: Equatable { case plain, heading, code, item(mark: String, depth: Int), quote }
        var kind: Kind, text: String
        /// A span of the core with its place in `text`.
        struct Mark { var start: Int, length: Int, kind: Span.Kind, url: String? }
        var spans: [Mark] = []
        /// A blank line stands before it.
        var isApart = false

        /// The lines of the text, those of one block of code together.
        static func all(_ text: String, _ marks: [Span], most: Int = .max) -> [Paragraph] {
            let t = text as NSString
            var out: [Paragraph] = [], at = 0, next = 0, isApart = false
            while at < t.length {
                let rest = NSRange(location: at, length: t.length - at), end = t.range(of: "\n", options: [], range: rest).location, to = end == NSNotFound ? t.length : end
                defer { at = to + 1 }
                if to == at { isApart = !out.isEmpty; continue }
                var line = t.substring(with: NSRange(location: at, length: to - at)), from = at
                while next < marks.count, marks[next].start + marks[next].length <= at { next += 1 }
                var spans: [Mark] = [], n = next
                while n < marks.count, marks[n].start < to { let x = marks[n]; spans.append(Mark(start: x.start, length: x.length, kind: x.kind, url: x.url)); n += 1 }
                var kind = Kind.plain
                func drop(_ k: Int) { line = (line as NSString).substring(from: k); from += k }
                if let c = spans.first, c.kind == .code, c.start == at, line.hasPrefix("  ") {
                    drop(2)
                    if out.last?.kind == .code, !isApart { out[out.count - 1].text += "\n" + line; continue }
                    (kind, spans) = (.code, [])
                } else {
                    let pad = line.prefix { $0 == " " }.count
                    drop(pad)
                    if let q = spans.first, q.kind == .dim, q.start == from { drop(2); spans.removeFirst(); kind = .quote }
                    else if line.hasPrefix("- ") { drop(2); kind = .item(mark: "-", depth: pad / 2) }
                    else if let m = line.prefixMatch(of: #/(\d{1,6})[.)] |(\[[ x]\]) /#) { drop(m.0.utf16.count); kind = .item(mark: String(m.1 ?? m.2 ?? ""), depth: pad / 2) }
                    else if spans.count == 1, spans[0].kind == .bold, spans[0].start <= from, spans[0].start + spans[0].length >= to { kind = .heading }
                }
                let length = to - from
                spans = spans.compactMap { x in
                    let a = max(0, x.start - from), b = min(length, x.start + x.length - from)
                    return a < b ? Mark(start: a, length: b - a, kind: x.kind, url: x.url) : nil
                }
                out.append(Paragraph(kind: kind, text: line, spans: spans, isApart: isApart))
                isApart = false
                if out.count >= most, kind != .code { break }
            }
            return out
        }
    }

    private func makeAll() -> Text {
        var all = Paragraph.all(styled.text, styled.spans)
        if start.kind == .plain, all.first?.kind != .code, !all.isEmpty { all.removeFirst() }
        return Self.laid(all, under: first, width: width, ink: ink, isCut: isCut)
    }

    /// Sets paragraphs under what is there already.
    static func laid(_ all: [Paragraph], under first: Text = Text(), width: CGFloat, ink: Inks = Inks(), isCut: Bool = false) -> Text {
        var all = all, t = first, before = Paragraph.Kind.plain
        if isCut { all.append(Paragraph(kind: .plain, text: "The rest stands in the chat.", isApart: true)) }
        for (i, p) in all.enumerated() {
            let isRest = isCut && i == all.count - 1
            // A heading stands close to what it is over.
            if !t.lines.isEmpty { t.height += before == .heading ? A.heading : p.isApart || p.kind == .code || before == .code ? A.paragraph : p.kind == .plain && before == .plain ? 0 : A.item }
            before = p.kind
            let turned = p.kind != .code && Self.isTurned(p.text)
            func add(_ x: CGFloat, _ mark: String? = nil) {
                let top = t.height
                Self.put(Self.attributed(p, isRest ? Inks(one: ink.three, two: ink.three, three: ink.three) : ink), into: &t, x: x, width: width - x, isTurned: turned)
                guard let mark else { return }
                if mark == "-" {
                    t.strokes.append(Box(frame: CGRect(x: turned ? width - x + A.indent - A.dash - 6 : x - A.indent + A.dash, y: top + 7.5, width: 6, height: 1.2), corner: 0.6, ink: 0.46))
                } else {
                    let m = NSAttributedString(string: mark, attributes: [.font: Type.font(.page), Self.color: ink.three.cgColor]), l = CTLineCreateWithAttributedString(m), w = CTLineGetTypographicBounds(l, nil, nil, nil)
                    t.lines.append(Line(ct: l, at: CGPoint(x: turned ? width - x + A.indent - w : x - A.indent, y: top), width: w, of: m))
                }
            }
            switch p.kind {
            case .plain, .heading: add(0)
            case let .item(mark, depth):
                // A long number needs more room.
                let wide = mark == "-" ? 0 : Type.width(mark, .page) + 5
                add(CGFloat(min(depth, 8)) * A.indent + max(A.indent, wide.rounded(.up)), mark)
            case .quote:
                let top = t.height
                add(A.indent)
                t.strokes.append(Box(frame: CGRect(x: turned ? width - 4 : 2, y: top + 1, width: 2, height: t.height - top - 2), corner: 1, ink: 0.26))
            case .code:
                let top = t.height
                t.height += A.blockTop
                // Every line of a block begins at the left and is broken where it has to be: nothing of a command may be missing.
                for l in p.text.split(separator: "\n", omittingEmptySubsequences: false) {
                    if l.isEmpty { t.height += A.line; continue }
                    Self.put(code: Signs.still(String(l)), ink.two, into: &t, x: A.blockSide, width: width - 2 * A.blockSide)
                }
                t.height += A.blockTop
                t.boxes.append(Box(frame: CGRect(x: 0, y: top, width: width, height: t.height - top), corner: 8, ink: A.block))
            }
        }
        return t
    }

    // MARK: letters

    static let color = NSAttributedString.Key(kCTForegroundColorAttributeName as String)
    private static let isCode = NSAttributedString.Key("hub.code"), link = NSAttributedString.Key("hub.link")

    static func mono(_ c: NSColor) -> [NSAttributedString.Key: Any] {
        [.font: Type.font(.pageCode), color: c.cgColor, .kern: Design.codeKern, .writingDirection: [NSWritingDirection.leftToRight.rawValue | NSWritingDirectionFormatType.override.rawValue]]
    }
    private static let slanted = NSFont(descriptor: Type.font(.page).fontDescriptor.withSymbolicTraits(.italic), size: 0) ?? Type.font(.page)

    static func attributed(name: String, most: CGFloat, _ ink: Inks = Inks()) -> NSAttributedString {
        guard !name.isEmpty else { return NSAttributedString() }
        let s = NSMutableAttributedString(string: name + " ", attributes: [.font: Type.font(.pageName), color: ink.one.cgColor])
        // One space, exactly as wide as the design wants it.
        s.addAttribute(.kern, value: A.name - Type.width("a b", .pageName) + Type.width("ab", .pageName), range: NSRange(location: s.length - 1, length: 1))
        return s
    }

    static func attributed(_ p: Paragraph, _ ink: Inks) -> NSAttributedString {
        let s = NSMutableAttributedString(string: Signs.still(p.text), attributes: [.font: Type.font(p.kind == .heading ? .pageName : .page), color: (p.kind == .heading ? ink.one : ink.two).cgColor])
        for x in p.spans {
            let r = NSRange(location: x.start, length: x.length)
            guard r.upperBound <= s.length else { continue }
            switch x.kind {
            case .bold: s.addAttributes([.font: Type.font(.pageName), color: ink.one.cgColor], range: r)
            case .italic: s.addAttribute(.font, value: slanted, range: r)
            case .code:
                s.addAttributes([.font: Type.font(.pageCode), color: ink.one.cgColor, .kern: Design.codeKern, isCode: true], range: r)
                // Its plate is wider than the letters.
                s.addAttribute(.kern, value: A.inline, range: s.mutableString.rangeOfComposedCharacterSequence(at: r.upperBound - 1))
                if r.location > 0 {
                    let before = s.mutableString.rangeOfComposedCharacterSequence(at: r.location - 1), k = s.attribute(.kern, at: before.location, effectiveRange: nil) as? Double ?? 0
                    s.addAttribute(.kern, value: k + A.inline, range: before)
                }
            case .link: s.addAttribute(color, value: ink.one.cgColor, range: r); if let u = x.url { s.addAttribute(link, value: u, range: r) }
            case .dim: break
            }
        }
        Type.part(s)
        return s
    }

    /// Whether its first letter belongs to a script that runs from right to left.
    static func isTurned(_ s: String) -> Bool {
        for c in s.unicodeScalars.prefix(400) {
            switch c.value {
            case 0x590 ... 0x8FF, 0xFB1D ... 0xFDFF, 0xFE70 ... 0xFEFF, 0x10800 ... 0x10FFF, 0x1E800 ... 0x1EFFF: return true
            default: if c.properties.isAlphabetic { return false }
            }
        }
        return false
    }

    // MARK: lines

    /// A line of a command: it breaks at its spaces, and only a word that no line can hold is broken where the line ends.
    static func put(code: String, _ c: NSColor, into t: inout Text, x: CGFloat, width: CGFloat) {
        let s = NSMutableAttributedString(string: code, attributes: mono(c))
        Type.part(s)
        put(s, into: &t, x: x, width: width, isTurned: false, isCode: true)
    }

    /// Breaks a paragraph into lines under what is there already.
    static func put(_ s: NSAttributedString, into t: inout Text, x: CGFloat, width: CGFloat, isTurned: Bool, isCode: Bool = false) {
        let s = NSMutableAttributedString(attributedString: s), style = NSMutableParagraphStyle(), n = s.length, ns = s.string as NSString
        guard n > 0 else { t.height += A.line; return }
        style.baseWritingDirection = isTurned ? .rightToLeft : .leftToRight
        s.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: n))
        let setter = CTTypesetterCreateWithAttributedString(s)
        var at = 0
        while at < n {
            // The plate under code begins where the words of the other lines do.
            let lead = !isTurned && s.attribute(Self.isCode, at: at, effectiveRange: nil) != nil ? A.inline : 0, width = width - lead
            var length = max(1, CTTypesetterSuggestLineBreak(setter, at, width))
            // A word that is longer than a line is broken where the line ends, also behind other words.
            let next = at + length
            if isCode {
                let fits = max(1, CTTypesetterSuggestClusterBreak(setter, at, width))
                length = fits
                let space = ns.rangeOfCharacter(from: .whitespaces, options: .backwards, range: NSRange(location: at, length: min(fits + 1, n - at)))
                if at + fits < n, space.location != NSNotFound, !ns.substring(with: NSRange(location: at, length: space.location - at)).allSatisfy(\.isWhitespace) {
                    let word = space.upperBound, end = ns.rangeOfCharacter(from: .whitespaces, range: NSRange(location: word, length: n - word)).location
                    if word + CTTypesetterSuggestClusterBreak(setter, word, width) >= (end == NSNotFound ? n : end) { length = word - at }
                    // One or two signs do not stand alone in the last line, such as the "\\" at the end: the word before them comes along.
                    let line = ns.substring(with: NSRange(location: at, length: length)).trimmingCharacters(in: .whitespaces) as NSString, before = line.range(of: " ", options: .backwards).location
                    if n - at - length <= 2, before != NSNotFound, line.length - before <= 12 { length = ns.range(of: line as String, range: NSRange(location: at, length: length)).location + before + 1 }
                }
            } else if next < n {
                let fits = CTTypesetterSuggestClusterBreak(setter, next, width), space = ns.rangeOfCharacter(from: .whitespaces, range: NSRange(location: next, length: min(fits, n - next)))
                let isLong = next + fits < n && space.location == NSNotFound, isInside = ns.character(at: next - 1) != 0x20 && ns.rangeOfCharacter(from: .whitespaces, options: .backwards, range: NSRange(location: at, length: length)).location == NSNotFound
                if isLong || isInside { length = max(1, CTTypesetterSuggestClusterBreak(setter, at, width)) }
            }
            let l = CTTypesetterCreateLine(setter, CFRange(location: at, length: length)), wide = CTLineGetTypographicBounds(l, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(l)
            // Turned, the room that `x` leaves is at the right.
            add(l, at: CGPoint(x: isTurned ? width - wide : x + lead, y: t.height), wide, s, &t)
            t.height += A.line
            at += length
        }
    }

    private static func add(_ l: CTLine, at p: CGPoint, _ wide: CGFloat, _ s: NSAttributedString, _ t: inout Text) {
        t.lines.append(Line(ct: l, at: p, width: wide, of: s))
        for case let run as CTRun in CTLineGetGlyphRuns(l) as NSArray {
            let a = CTRunGetAttributes(run) as! [NSAttributedString.Key: Any]
            guard a[isCode] != nil || a[link] != nil, CTRunGetGlyphCount(run) > 0 else { continue }
            var from = CGPoint.zero
            CTRunGetPositions(run, CFRange(location: 0, length: 1), &from)
            let w = CTRunGetTypographicBounds(run, CFRange(location: 0, length: 0), nil, nil, nil), x = p.x + from.x
            if a[isCode] != nil {
                let f = CGRect(x: x - A.inline, y: p.y + 0.5, width: min(w, p.x + wide - x + A.inline) + A.inline, height: 15)
                // One stretch of code can come in several runs.
                if let b = t.boxes.last, b.frame.minY == f.minY, abs(b.frame.maxX - f.minX) <= A.inline + 0.5 { t.boxes[t.boxes.count - 1].frame = b.frame.union(f) } else { t.boxes.append(Box(frame: f, corner: 4, ink: A.code)) }
            } else if let u = a[link] as? String {
                let w = min(w, p.x + wide - x)
                t.strokes.append(Box(frame: CGRect(x: x, y: p.y + 14.5, width: w, height: 0.5), corner: 0, ink: 0.4))
                let r = CTRunGetStringRange(run)
                t.links.append(Link(frame: CGRect(x: x, y: p.y, width: w, height: A.line), url: u, words: (s.string as NSString).substring(with: NSRange(location: r.location, length: r.length))))
            }
        }
    }

    /// The first sentence, or where that is longer than the line as much of it as there is room for, up to the end of a word that says something.
    private static func cut(_ s: NSString, from: Int, _ t: Text, _ width: CGFloat, _ isTurned: Bool) -> Cut {
        guard let l = t.lines.first else { return Cut(width: 0, end: 0, isCut: false) }
        let r = CTLineGetStringRange(l.ct), end = r.location + r.length, dots = Type.width("…", .page)
        /// How much of the line this many letters take from its beginning.
        func reach(_ k: Int) -> CGFloat? {
            guard k <= end else { return nil }
            let x = CTLineGetOffsetForStringIndex(l.ct, k, nil)
            return isTurned ? CTLineGetTypographicBounds(l.ct, nil, nil, nil) - x : min(x, l.width)
        }
        guard from < s.length else { return Cut(width: l.width, end: end, isCut: false) }
        let body = NSRange(location: from, length: min(s.length - from, 600))
        var one = body
        s.enumerateSubstrings(in: body, options: .bySentences) { _, r, _, stop in one = r; stop.pointee = true }
        while one.length > 0, let c = Unicode.Scalar(s.character(at: one.upperBound - 1)), CharacterSet.whitespacesAndNewlines.contains(c) { one.length -= 1 }
        if let w = reach(one.upperBound), one.upperBound < s.length || one.upperBound <= end { return Cut(width: w, end: one.upperBound, isCut: false) }
        // As many words as there is room for, and of one long word as many letters.
        var k = end, any: Cut?
        while k > from {
            // Without a comma or a space before the dots.
            var to = k
            while to > from, let c = Unicode.Scalar(s.character(at: to - 1)), ",;: ".unicodeScalars.contains(c) { to -= 1 }
            let space = s.rangeOfCharacter(from: .whitespaces, options: .backwards, range: NSRange(location: from, length: k - from)).location
            if to > from, let w = reach(to), w + dots <= width {
                let its = Cut(width: w, end: to, isCut: true)
                if !Phrase.pointsOn(s.substring(with: NSRange(location: from, length: to - from))) { return its }
                any = any ?? its
            }
            // Nothing but words that point on: then as many as there is room for.
            if space == NSNotFound, let any { return any }
            k = space == NSNotFound ? s.rangeOfComposedCharacterSequence(at: k - 1).location : space
        }
        return any ?? Cut(width: reach(from) ?? 0, end: from, isCut: false)
    }

    // MARK: drawing

    /// The letters of the first line before the cut or behind it, with what lies behind and under them.
    func drawFirst(isAfter: Bool, in c: CGContext) {
        guard let l = first.lines.first else { return }
        let far = 1000.0, at = isTurned ? width - cut.width : cut.width
        c.saveGState()
        c.clip(to: isAfter != isTurned ? CGRect(x: at, y: -far, width: far, height: 2 * far) : CGRect(x: at - far, y: -far, width: far, height: 2 * far))
        Self.draw(Text(boxes: first.boxes, strokes: first.strokes), 0 ... A.line - 5, in: c)
        c.restoreGState()
        Self.dress(c)
        for case let run as CTRun in CTLineGetGlyphRuns(l.ct) as NSArray {
            let n = CTRunGetGlyphCount(run)
            var places = [CFIndex](repeating: 0, count: n)
            CTRunGetStringIndices(run, CFRange(location: 0, length: 0), &places)
            for g in 0 ..< n where (places[g] >= cut.end) == isAfter {
                c.textPosition = CGPoint(x: l.at.x, y: l.at.y + Design.type(.page).baseline)
                CTRunDraw(run, c, CFRange(location: g, length: 1))
            }
        }
    }
    /// The sign that the sentence goes on.
    func drawDots(in c: CGContext) {
        let set = Type.set("…", .page, width: 100)
        Type.draw(set, .page, NSColor(cgColor: ink.two.cgColor)!, x: isTurned ? width - cut.width - set.width : cut.width, y: 0, in: c)
    }
    private static func dress(_ c: CGContext) {
        c.setAllowsFontSmoothing(false)
        c.setShouldSmoothFonts(false)
        c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    }

    /// What of it lies between two heights, into a context that counts from the top.
    static func draw(_ t: Text, _ part: ClosedRange<CGFloat>, in c: CGContext) {
        dress(c)
        for b in t.boxes + t.strokes where b.frame.maxY >= part.lowerBound && b.frame.minY <= part.upperBound {
            c.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: b.ink))
            let r = min(b.corner, b.frame.height / 2, b.frame.width / 2)
            c.addPath(CGPath(roundedRect: b.frame, cornerWidth: r, cornerHeight: r, transform: nil))
            c.fillPath()
        }
        let base = Design.type(.page).baseline
        for l in t.lines where l.at.y + A.line + 4 >= part.lowerBound && l.at.y - 4 <= part.upperBound {
            c.textPosition = CGPoint(x: l.at.x, y: l.at.y + base)
            CTLineDraw(l.ct, c)
        }
    }
}
