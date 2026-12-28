import AppKit

/// Setting text with Core Text: where lines break, where they are cut, how wide they are.
@MainActor enum Type {
    struct Line {
        let ct: CTLine
        let width: CGFloat
        let text: String
    }
    struct Set {
        var lines: [Line]
        /// Lines that were left out.
        var more = 0
        var width: CGFloat { lines.map(\.width).max() ?? 0 }
    }
    /// A single line is cut at any letter, a paragraph after a whole word. What is written into a field is no paragraph: it breaks as
    /// the system's text field breaks it.
    enum Cut { case letter, word }

    private struct Key: Hashable { var text: String, face: Face, width: CGFloat, most: Int, cut: Cut, balanced: Bool }
    private static var known: [Key: Set] = [:]
    static func forget() { known = [:] }

    private static let fonts: [Face: NSFont] = Dictionary(uniqueKeysWithValues: Face.allCases.map { f in
        let t = Design.type(f)
        // Digits of one width wherever a number can change in place.
        let font = switch f {
        case .code, .pageCode: NSFont.monospacedSystemFont(ofSize: t.size, weight: t.weight)
        case .ask, .long, .heading: NSFont.systemFont(ofSize: t.size, weight: t.weight)
        case .name, .strong, .text, .small, .page, .pageName, .pageFigure, .pageTick: NSFont.monospacedDigitSystemFont(ofSize: t.size, weight: t.weight)
        }
        return (f, font)
    })
    static func font(_ f: Face) -> NSFont { fonts[f]! }

    private static func attributed(_ s: String, _ f: Face) -> NSAttributedString {
        var a: [NSAttributedString.Key: Any] = [.font: font(f), NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true]
        // A command stands in the order in which it runs, also with letters that are written from right to left.
        if f == .pageCode { a[.kern] = Design.codeKern }
        if f == .code || f == .pageCode { a[.writingDirection] = [NSWritingDirection.leftToRight.rawValue | NSWritingDirectionFormatType.override.rawValue] }
        let out = NSMutableAttributedString(string: s, attributes: a)
        part(out)
        return out
    }
    /// Two hyphens are two: without this they touch, in the letters for commands most of all.
    static func part(_ s: NSMutableAttributedString) {
        let t = s.string as NSString
        var at = t.range(of: "--")
        while at.location != NSNotFound {
            let k = s.attribute(.kern, at: at.location, effectiveRange: nil) as? Double ?? 0
            s.addAttribute(.kern, value: k + Design.hyphens, range: NSRange(location: at.location, length: 1))
            at = t.range(of: "--", range: NSRange(location: at.location + 1, length: t.length - at.location - 1))
        }
    }

    /// A path that is longer than its place loses its middle, never its last part; and a last part that is too long itself is cut inside.
    static func path(_ p: String, _ f: Face, width: CGFloat) -> String {
        guard self.width(p, f) > width else { return p }
        let parts = p.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        for n in stride(from: parts.count - 2, to: 0, by: -1) {
            let s = parts[0] + "/…/" + parts.suffix(n).joined(separator: "/")
            if self.width(s, f) <= width { return s }
        }
        let last = Array(parts.last ?? p)
        for n in stride(from: last.count, to: 1, by: -1) {
            let s = (parts.count > 1 ? "…/" : "") + (n == last.count ? String(last) : String(last.prefix(n / 2)) + "…" + String(last.suffix(n - n / 2)))
            if self.width(s, f) <= width { return s }
        }
        return "…"
    }
    private static func line(_ ct: CTLine, _ text: String) -> Line {
        Line(ct: ct, width: CTLineGetTypographicBounds(ct, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(ct), text: text)
    }

    /// Where the ink of one line ends, which is a little before its width: the "m" of "4m" and the "e" of "Claude" leave different room behind them.
    static func inkEnd(_ s: String, _ f: Face) -> CGFloat { s.isEmpty ? 0 : set(s, f, width: .greatestFiniteMagnitude).lines.last.map { CTLineGetBoundsWithOptions($0.ct, .useGlyphPathBounds).maxX } ?? 0 }

    /// Of its widest line.
    static func width(_ s: String, _ f: Face) -> CGFloat { s.isEmpty ? 0 : set(s, f, width: .greatestFiniteMagnitude).width }

    static func set(_ text: String, _ face: Face, width: CGFloat, most: Int = .max, cut: Cut = .letter, balanced: Bool = false) -> Set {
        let key = Key(text: text, face: face, width: width, most: most, cut: cut, balanced: balanced)
        if let old = known[key] { return old }
        var out = breakUp(text, face, width, most, cut)
        // Lines of about the same length: the narrowest width that needs no line more.
        if balanced, out.lines.count > 1, out.more == 0 {
            var low = width / 2, high = width
            while high - low > 0.5 {
                let mid = (low + high) / 2
                if breakUp(text, face, mid, .max, cut).lines.count > out.lines.count { low = mid } else { high = mid }
            }
            out = breakUp(text, face, high, most, cut)
        }
        if known.count > 2000 { known = [:] }
        known[key] = out
        return out
    }

    private static func breakUp(_ text: String, _ face: Face, _ width: CGFloat, _ most: Int, _ cut: Cut) -> Set {
        var out = Set(lines: [])
        for part in Signs.still(text).split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let s = attributed(String(part), face), n = s.length, ns = s.string as NSString
            guard n > 0 else { if out.lines.count < most { out.lines.append(Line(ct: CTLineCreateWithAttributedString(s), width: 0, text: "")) } else { out.more += 1 }; continue }
            let setter = CTTypesetterCreateWithAttributedString(s)
            func made(_ r: NSRange) -> Line { line(CTTypesetterCreateLine(setter, CFRange(location: r.location, length: r.length)), ns.substring(with: r).trimmingCharacters(in: .whitespaces)) }
            var at = 0, parts: [NSRange] = []
            while at < n {
                parts.append(NSRange(location: at, length: width > 1e6 || most == 1 && cut == .letter ? n - at : max(1, CTTypesetterSuggestLineBreak(setter, at, width))))
                at = parts.last!.upperBound
            }
            if cut == .word, face != .code, face != .pageCode, out.lines.count + parts.count <= most, let two = company(parts.suffix(2), ns), made(two[1]).width <= width { parts.replaceSubrange(parts.count - 2 ..< parts.count, with: two) }
            for r in parts { if out.lines.count < most { out.lines.append(made(r)) } else { out.more += 1 } }
        }
        // A command is not marked: a line under it says how many lines are missing.
        let isMarked = out.more > 0 && face != .code && face != .pageCode
        if let last = out.lines.last, isMarked || last.width > width, width < 1e6 {
            func made(_ t: String) -> Line { line(CTLineCreateWithAttributedString(attributed(t, face)), t) }
            var text = last.text, l = made(text + (isMarked ? "…" : ""))
            if cut == .word, isMarked {
                // Whole words, and no comma or full stop before the three dots.
                func trimmed() { while let c = text.last, ".,;:-–(".contains(c) || c == " " { text.removeLast() }; l = made(text + "…") }
                trimmed()
                while l.width > width, let space = text.lastIndex(of: " ") { text = String(text[..<space]); trimmed() }
            }
            if l.width > width, let shorter = CTLineCreateTruncatedLine(l.ct, width, .end, CTLineCreateWithAttributedString(attributed("…", face))) {
                l = line(shorter, l.text)
            }
            out.lines[out.lines.count - 1] = l
        }
        return out
    }

    /// No word stands alone on the last line: the one before it comes down, if that leaves two behind.
    private static func company(_ lines: ArraySlice<NSRange>, _ s: NSString) -> [NSRange]? {
        guard lines.count == 2, let above = lines.first, let last = lines.last else { return nil }
        func words(_ r: NSRange) -> [Substring] { s.substring(with: r).split(separator: " ") }
        let all = words(above)
        guard words(last).count == 1, all.count > 2 else { return nil }
        let from = s.range(of: String(all.last!), options: .backwards, range: above).location
        return [NSRange(location: above.location, length: from - above.location), NSRange(location: from, length: last.upperBound - from)]
    }

    /// Draws into a context that counts from the top, `y` being the top of the first line's box.
    static func draw(_ set: Set, _ face: Face, _ color: NSColor, x: CGFloat, y: CGFloat, in c: CGContext) {
        let t = Design.type(face)
        // Grey edges without the extra weight macOS adds for old screens.
        c.setAllowsFontSmoothing(false)
        c.setShouldSmoothFonts(false)
        c.setFillColor(color.cgColor)
        c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for (i, l) in set.lines.enumerated() {
            c.textPosition = CGPoint(x: x, y: y + t.baseline + CGFloat(i) * t.line)
            CTLineDraw(l.ct, c)
        }
    }
}
