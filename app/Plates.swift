import AppKit

// A question in the middle (build/moments/ask2.html, version 1, "Plates"): no box around it; the page behind goes dark and out of focus, and every
// answer is a soft surface of its own. The chosen one is lit; under a held Enter it is squeezed. This file is what stands there and how
// it moves, without a layer; AskLayer.swift draws it.

struct Query: Equatable {
    struct Line: Equatable { var text: String, ink = Ink.second, most = Int.max }
    struct Head: Equatable {
        var text: String, isCode = false
        /// Its answer so far.
        var said: String?
        /// It was open once. Several of its answers can be ticked.
        var isSeen = true, isSeveral = false
        /// The way to it, for the pointer.
        var stop: Stop?
    }
    /// The request. Another one begins anew.
    var id: String
    /// Whose it is, since when, and at the right what it belongs to: the folder of a command, or how far a form is.
    var name = "", meta = "", place = "", isPath = false
    var lines: [Line] = [], heads: [Head] = [], at = 0
    /// The answers of each question.
    var rows: [[Row]] = []
    /// Put off, go to the chat, and send what is ticked: only for the pointer.
    var later: Stop? = nil, link: Stop? = nil, send: Stop? = nil
    /// What stands at the foot instead of what Enter does.
    var hint: String?, hasKeys = false, isArmed = false
    /// It is answered, here or in Claude.
    var isDone = false, isHere = false

    /// The foot, with the bar on this answer.
    func foot(_ bar: Stop?) -> String {
        if let hint { return hint }
        guard hasKeys, let says = bar?.says else { return "" }
        return isArmed ? "Release" + (says.range(of: " to ", options: .backwards).map { String(says[$0.lowerBound...]) } ?? "") : says
    }

    var stops: [Stop] { (rows.indices.contains(at) ? rows[at].map(\.stop) : []) + heads.compactMap(\.stop) + [send, later, link].compactMap { $0 } }
}

/// Every word of it with its place, as it stands when all is open. Counted from the block's own corner, answers from the first answer's top.
@MainActor struct PlateSet {
    struct Answer { var key: String, height: Double, label: Run, more: [Run] = [], field: CGRect? = nil }
    struct Part { var height: Double, number: Run? = nil, bold: Run? = nil, plain: Run? = nil, answers: [Answer] = [] }
    var first: [Run] = [], top = 0.0
    var parts: [Part] = []
    /// A command, with all its lines, and how much of it is there at once.
    var command: Passage.Text?, view = 0.0

    static let any = "Choose any"
    private typealias P = Design.Plates

    /// Nothing that belongs to an answer is cut. `isLong`: it is more than the place has and all of it is scrolled as one, a command too.
    init(_ q: Query, isLong: Bool = false) {
        func width(_ t: String, _ f: Face = .page) -> Double { Double(Type.width(t, f)).rounded(.up) }
        // First all the room there is; then the folder gives way as far as its last part, and the name between two words.
        let meta = width(q.meta), room = P.width - (meta > 0 ? meta + 2 * P.gap : 0), name = width(q.name, .pageName), beside = q.place.isEmpty ? 0 : P.beside
        let place = q.isPath ? Type.path(q.place, .page, width: max(room - beside - name, min(P.folder, room / 2))) : q.place, right = width(place)
        let title = Run(text: q.name, face: .pageName, ink: .ink, width: min(name + 1, room - beside - right), cut: .word)
        first = [title]
        if meta > 0 { first.append(Run(text: q.meta, face: .page, ink: .third, x: title.set.width.rounded(.up) + 2 * P.gap, width: meta + 1)) }
        if right > 0 { first.append(Run(text: place, face: .page, ink: .third, x: P.width - right, width: right + 1)) }
        var y = P.line
        for l in q.lines {
            let run = Run(text: l.text, face: .page, ink: l.ink, y: y, width: P.width, most: l.most, cut: .word)
            first.append(run)
            y += Double(run.set.lines.count) * P.line
        }
        top = y + P.under
        let labels = q.rows.joined().filter { $0.draft == nil || $0.stop.field?.isOptional == true }.map { Double(Type.width($0.label, .page)) }.max() ?? 0
        let isUnder = labels > P.names, column = isUnder ? 0 : (labels + P.name).rounded(.up)
        for (i, h) in q.heads.enumerated() {
            var part = Part(height: P.head)
            if h.isCode {
                var t = Passage.Text()
                for l in h.text.split(separator: "\n", omittingEmptySubsequences: false) {
                    if l.isEmpty { t.height += P.line } else { Passage.put(code: String(l), Design.Black.one, into: &t, x: 0, width: P.width) }
                }
                command = t
                // One line more is no reason to scroll.
                view = isLong ? Double(t.height) : min(Double(t.height), Double(P.command + 1) * P.line)
                part.height = view + 2 * P.inside
            } else {
                let isForm = q.heads.count > 1, x = isForm ? P.number : 0
                // Its answer has its room from the beginning, so that nothing breaks anew when it is given.
                let said = isForm ? min(P.said, (q.rows.indices.contains(i) ? q.rows[i] : []).map { width($0.label) }.max() ?? 0) + P.beside : 0
                let bold = Run(text: h.text, face: .pageName, ink: .ink, x: x, y: P.inside, width: P.width - x - (h.isSeveral ? width(Self.any) + P.beside : 0), most: .max, cut: .word)
                part.bold = bold
                if isForm {
                    part.number = Run(text: "\(i + 1)", face: .page, ink: .third, y: P.inside, width: P.number)
                    part.plain = Run(text: h.text, face: .page, ink: h.isSeen ? .second : .third, x: x, y: P.inside, width: P.width - x - said, most: .max, cut: .word)
                }
                part.height = max(P.head, Double(max(bold.set.lines.count, part.plain?.set.lines.count ?? 0)) * P.line + 2 * P.inside)
            }
            for r in q.rows.indices.contains(i) ? q.rows[i] : [] { part.answers.append(Self.answer(r, column, isUnder)) }
            parts.append(part)
        }
    }

    private static func answer(_ r: Row, _ column: Double, _ isUnder: Bool) -> Answer {
        let wide = P.width - 2 * P.side
        if let draft = r.draft, r.stop.field?.isOptional != true {
            let isEmpty = draft.isEmpty, run = Run(text: isEmpty ? r.label : draft, face: .page, ink: isEmpty ? .third : .ink, x: 0, y: P.top, width: wide, most: isEmpty ? 1 : r.isUsed ? .max : Design.fieldLines)
            let n = min(Design.fieldLines, run.set.lines.count)
            return Answer(key: r.stop.key, height: Double(n) * P.line + 2 * P.top, label: run, field: CGRect(x: 0, y: P.top, width: wide, height: Double(n) * P.line))
        }
        var out = Answer(key: r.stop.key, height: P.line + 2 * P.top, label: Run(text: r.label, face: .page, ink: .accent, y: P.top, width: isUnder ? wide : column, most: .max, cut: .word))
        var y = P.top, last = out.label
        if isUnder { y += Double(out.label.set.lines.count) * P.line }
        var x = column, lines = isUnder ? 0 : out.label.set.lines.count - 1
        if let draft = r.draft, !draft.isEmpty || r.isUsed {
            // Why not: behind the no.
            let run = Run(text: draft, face: .page, ink: .ink, x: x, y: isUnder ? y : P.top, width: wide - x, most: r.isUsed ? .max : Design.fieldLines)
            lines = min(Design.fieldLines, max(1, run.set.lines.count))
            out.more.append(run)
            out.field = CGRect(x: x, y: run.y, width: run.width, height: Double(lines) * P.line)
        } else if let code = r.code {
            let w = Type.width(code, .pageCode).rounded(.up), text = r.text ?? "", isBeside = x + w + 4 + Type.width(text, .page) <= wide
            out.more.append(Run(text: code, face: .pageCode, ink: .third, x: x, y: y, width: w + 1))
            out.more.append(Run(text: text, face: .page, ink: .third, x: isBeside ? x + w + 4 : x, y: isBeside ? y : y + P.line, width: wide))
            lines = isBeside ? 1 : 2
        } else if let text = r.text, !text.isEmpty {
            last = Run(text: text, face: .page, ink: .third, x: x, y: y, width: wide - x, most: .max, cut: .word)
            lines = max(lines + 1, last.set.lines.count)
            out.more.append(last)
        }
        var low = 0.0
        if let note = r.note {
            // It runs on like the last word, a little apart, or begins the next line. Without an explanation it stands in its place.
            let w = Type.width(note, .page).rounded(.up), all = last.set.lines, end = (last.x + all.last!.width).rounded(.up) + P.tag, isAlone = out.more.isEmpty && !isUnder
            let at = isAlone ? (column, P.top) : end + w <= wide ? (end, last.y + Double(all.count - 1) * P.line) : (last.x, last.y + Double(all.count) * P.line)
            out.more.append(Run(text: note, face: .page, ink: .third, x: at.0, y: at.1, width: w + 1))
            low = at.1 + P.line + P.top
        }
        x = 0
        out.height = max(low, Double(isUnder ? 0 : out.label.set.lines.count) * P.line + 2 * P.top, out.height, (isUnder ? y - P.top : 0) + Double(lines) * P.line + 2 * P.top)
        return out
    }

    /// Of all of it, with this question open.
    func height(at n: Int) -> Double {
        top + parts.reduce(0) { $0 + $1.height } + (parts.indices.contains(n) && !parts[n].answers.isEmpty ? P.first + P.last + parts[n].answers.reduce(0) { $0 + $1.height + P.between } : 0)
    }
    var sizes: [Asking.Size] { parts.map { .init(head: $0.height, rows: $0.answers.map(\.height)) } }
}

/// How it moves. Points from the block's own corner.
struct Asking: Equatable {
    struct Size: Equatable { var head: Double, rows: [Double] }
    struct Plate: Equatable { var y: Double, height: Double, near: Double, lit: Double, press: Double, strength: Double, isOn: Bool }
    struct Part: Equatable { var y: Double, head: Double, box: Double, open: Double, plates: [Plate] }

    private(set) var id: String?
    /// 0: the page as it was, 1: the question. `words`: another one in its place comes by itself.
    private(set) var comes = Spring(0), words = Spring(0)
    private var others = Spring(0), dent = Spring(0), more = Spring(0), opens: [Spring] = [], near: [[Spring]] = [], lit: [[Spring]] = []
    private var sizes: [Size] = [], top = 0.0, at = 0, bar: Int?, ticks: [[Bool]] = [], isSeveral: [Bool] = []
    private(set) var scroll = Spring(0), reach = 0.0
    /// How much of all there is room for; nil: it fits, and at most the command is scrolled.
    private(set) var window: Double?
    /// The questions whose end was on the screen, or of the command.
    private var read: Set<Int> = []
    var hasRead: Bool { read.contains(at) }
    private var grip = Grip()
    private(set) var isDone = false

    private typealias P = Design.Plates
    private typealias M = Design.Motion

    var isEmpty: Bool { id == nil }
    var held: Double { grip.held }
    /// How far it is there, and how clear its words are.
    var here: Double { min(1.04, max(0, comes.x)) }
    var clear: Double { Black.ease((words.x - 0.25) / 0.7) }
    /// What was answered loses the answers that were not chosen, and the hint.
    var left: Double { 1 - Black.part(others.x) }

    /// `bar`: the answer that the arrows are on, `isShown`: that can be seen, `hidden`: how much of the command does not fit.
    mutating func show(_ q: Query, _ sizes: [Size], top: Double, hidden: Double, window: Double? = nil, bar: Int, isShown: Bool, holdFrom: Double?, at now: Double, jump: Bool) {
        grip.set(holdFrom, at: now)
        let isNew = id != q.id, isSecond = isNew && id != nil && comes.to == 1, before = isSecond ? height : 0
        if isNew {
            // The first of all grows out of the page; one after another takes its place there.
            (id, isDone, opens, near, lit, words) = (q.id, false, [], [], [], Spring(isSecond ? 0.25 : 0))
            (others, dent, scroll, grip) = (Spring(0), Spring(0), Spring(0), Grip())
            more = Spring(0)
            read = []
        }
        // Another question is read from its beginning.
        if !isNew, q.at != at { scroll.go(0, M.scroll, jump: jump) }
        let isMoved = isNew || (q.at, bar) != (at, self.bar) || self.sizes != sizes
        (self.sizes, self.top, reach, at, self.bar, self.window) = (sizes, top, max(0, hidden), q.at, bar, window)
        if hidden <= 0 { read.insert(at) }
        if scroll.to > reach { scroll.go(reach, M.scroll, jump: jump) }
        // The chosen answer is in sight.
        if isMoved, hasRead { scrollToBar(jump: jump) }
        (isSeveral, ticks) = (q.heads.map(\.isSeveral), q.rows.map { $0.map(\.isTicked) })
        comes.go(1, M.appear, jump: jump); words.go(1, M.appear, jump: jump); more.go(0, M.appear, jump: jump)
        for (i, s) in sizes.enumerated() {
            let isOpen = i == at
            if opens.count <= i { opens.append(Spring(isOpen ? 1 : 0)); near.append([]); lit.append([]) }
            opens[i].go(isOpen ? 1 : 0, M.turn, jump: jump)
            for j in s.rows.indices {
                let isOn = isOpen && j == bar, isLit = isSeveral[i] ? ticks[i][j] : isOn
                if near[i].count <= j { near[i].append(Spring(isOn && isShown ? 1 : 0)); lit[i].append(Spring(isLit ? 1 : 0)) }
                near[i][j].go(isOn && isShown ? 1 : 0, M.light, jump: jump); lit[i][j].go(isLit ? 1 : 0, M.light, jump: jump)
            }
        }
        // The new one takes over from the height of the old one.
        if isSecond, !jump { more.x = before - height }
    }

    /// It is answered: what was chosen stands alone for a moment. Answered somewhere else (not `isHere`), nothing here was chosen.
    mutating func done(isHere: Bool, jump: Bool) {
        guard id != nil, !isDone else { return }
        isDone = true
        if !isHere { bar = nil; ticks = ticks.map { $0.map { _ in false } } }
        others.go(1, M.collapse, jump: jump)
        dent.go(0, M.squeeze, jump: jump)
    }
    /// Back to what was there before.
    mutating func leave(jump: Bool) {
        guard id != nil else { return }
        grip.set(nil, at: 0)
        comes.go(0, M.appear, jump: jump); words.go(0, M.appear, jump: jump)
        if jump { id = nil }
    }

    mutating func scroll(to y: Double, jump: Bool) {
        scroll.go(min(max(0, y), reach), M.scroll, jump: jump)
        if scroll.to >= reach - 1 { read.insert(at) }
    }
    /// Where the chosen answer stands once all rests.
    private var place: (from: Double, to: Double)? {
        guard let bar, sizes.indices.contains(at), sizes[at].rows.indices.contains(bar) else { return nil }
        let y = top + sizes[...at].reduce(0) { $0 + $1.head } + P.first + sizes[at].rows[..<bar].reduce(0) { $0 + $1 + P.between }
        return (y, y + sizes[at].rows[bar])
    }
    /// Whether all of it is in sight, or as much of it as there is room for.
    var seesBar: Bool {
        guard let window, let p = place else { return true }
        return p.from >= scroll.to - 1 && p.to <= scroll.to + window + 1 || p.from <= scroll.to + 1 && p.to >= scroll.to + window - 1
    }
    mutating func scrollToBar(jump: Bool) {
        guard let window, let p = place, !seesBar else { return }
        scroll(to: p.from < scroll.to || p.to - p.from > window ? p.from - P.line : p.to - window + P.line, jump: jump)
    }

    mutating func step(_ d: Double, _ now: Double, isStill: Bool = false) -> Bool {
        guard id != nil else { return false }
        let was = grip.held
        grip.step(d, now, falls: !isDone)
        dent.go(isDone || comes.to == 0 ? 0 : Black.out(held) + (held >= 1 ? 0.16 : 0), M.squeeze)
        if isStill { dent = Spring(0) }
        func go(_ s: inout Spring) { s.step(d, near: 0.001, slow: 0.005) }
        go(&comes); go(&words); go(&others); go(&dent)
        more.step(d); scroll.step(d)
        for i in opens.indices { go(&opens[i]); for j in near[i].indices { go(&near[i][j]); go(&lit[i][j]) } }
        if comes.to == 0, comes.rests || comes.x <= 0 { self = Asking(); return false }
        return was != held || grip.isHeld && held < 1 || !([comes, words, others, dent, more, scroll] + opens + near.joined() + lit.joined()).allSatisfy(\.rests)
    }

    /// Where every part is now, from the block's top.
    var parts: [Part] {
        let gone = 1 - P.dim * Black.out(held), left = left
        var y = top
        return sizes.indices.map { i in
            let e = min(1, max(0, opens[i].x)), s = sizes[i], from = y + s.head
            var at = from + P.first, plates: [Plate] = []
            for j in s.rows.indices {
                let isBar = i == self.at && j == bar, stays = isSeveral[i] ? ticks[i][j] : isBar, keep = stays || !isDone ? 1 : left
                let f = min(1.08, max(0, near[i][j].x)), l = min(1, max(0, lit[i][j].x)), h = s.rows[j] * keep
                plates.append(Plate(y: at, height: h, near: f, lit: l, press: isBar ? dent.x : 0, strength: (isBar || stays ? 1 : gone) * keep * keep * keep, isOn: isBar))
                at += h + P.between * keep
            }
            let box = s.rows.isEmpty ? 0 : (at + P.last - from) * e
            y = from + box
            return Part(y: from - s.head, head: s.head, box: box, open: e, plates: plates)
        }
    }
    var height: Double { min(window ?? .infinity, (parts.last.map { $0.y + $0.head + $0.box } ?? top) + more.x) }
    /// How far all of it is moved up.
    var shift: Double { window == nil ? 0 : scroll.x }
    /// Once all rests.
    var target: Double { min(window ?? .infinity, whole) }
    private var whole: Double {
        top + sizes.enumerated().reduce(0) { $0 + $1.element.head + ($1.offset == at && !$1.element.rows.isEmpty ? P.first + P.last + $1.element.rows.reduce(0) { $0 + $1 + P.between } : 0) }
    }
}
