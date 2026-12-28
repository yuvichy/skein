import AppKit

// From words to places: every line of the sheet with its exact position. Pure: the same page gives the same places,
// on screen, in pictures and in tests. Heights and gaps are fixed steps; nothing is measured and
// padded back.

struct Run: Equatable {
    var text: String
    var face: Face
    var ink: Ink
    var x: CGFloat = 0
    var y: CGFloat = 0
    var width: CGFloat
    var most = 1
    var cut = Type.Cut.letter
    var balanced = false

    @MainActor var set: Type.Set { Type.set(text, face, width: width, most: most, cut: cut, balanced: balanced) }
    @MainActor var height: CGFloat { CGFloat(max(1, set.lines.count)) * Design.type(face).line }
}

/// What moves as one.
struct Piece: Equatable {
    /// field: the last lines of what is written, or what could be, over a thin rule; in use it has a caret instead.
    enum Kind: Equatable { case text, spinner, meter(Double), field(isUsed: Bool, hasBar: Bool) }
    var key: String
    /// In its block.
    var frame: CGRect
    var kind = Kind.text
    var runs: [Run] = []
    /// What Return does: it stands on the row with the bar, and comes and goes at once.
    var isSays = false
}

struct Block: Equatable {
    var key: String
    /// In its column, which begins at the first line's top.
    var frame: CGRect
    var pieces: [Piece] = []
}

enum Side: CaseIterable { case left, right }

/// A stop with the place of its bar, in its column.
struct Spot: Equatable {
    var stop: Stop
    var side: Side
    var bar: CGRect
    /// The whole thing it belongs to.
    var item: ClosedRange<CGFloat>
}

struct Column: Equatable {
    var x: CGFloat
    var width: CGFloat
    var blocks: [Block] = []
    var height: CGFloat = 0
    /// How far it can scroll.
    var reach: CGFloat = 0
}

@MainActor struct Layout: Equatable {
    var left: Column
    var right: Column
    var spots: [Spot] = []
    /// The sheet's sides.
    var span: ClosedRange<CGFloat>
    var isOwn: Bool
    /// Of the sheet, from its upper edge.
    var height: CGFloat = 0
    /// What of a column can be seen, if it scrolls.
    var view: CGFloat = 0
    /// The main page (PanelLayout.swift): then the columns are empty and only the spots count.
    var page: PanelPage? = nil
    /// What came, or what is asked, if that is all there is.
    var stack: Stack? = nil, question: Query? = nil

    subscript(_ s: Side) -> Column { s == .left ? left : right }

    /// `bar`: the key of the stop that has it.
    init(_ page: Page, bar: String?, at place: Place, gap: CGFloat = 0) {
        (isOwn, span) = (page.isOwn, page.isOwn ? place.ownSheet : place.sheet)
        // What draws itself, on the black: only the stops count here, in their order.
        if page.stack != nil || page.question != nil {
            (stack, question, isOwn, span, left, right) = (page.stack, page.question, true, place.ownSheet, Column(x: 0, width: 0), Column(x: 0, width: 0))
            let high = Design.Arrive.pitch
            for (n, stop) in ((page.stack?.stops ?? []) + (page.question?.stops ?? [])).enumerated() {
                let y = CGFloat(n) * high
                spots.append(Spot(stop: stop, side: .left, bar: CGRect(x: 0, y: y, width: 0, height: high), item: y ... y + high))
            }
            return
        }
        let one = page.isOwn ? place.own : place.left
        left = Column(x: one.x, width: one.width)
        right = Column(x: place.right.x, width: place.right.width)
        var spots: [Spot] = []
        for (items, side) in [(page.left, Side.left), (page.right, .right)] {
            var y: CGFloat = 0
            var blocks: [Block] = []
            let width = side == .left ? left.width : right.width
            for i in items {
                if i.isApart { y += Design.Space.between }
                var b = Builder(item: i, width: width, text: page.isOwn ? min(width, Design.Own.text) : width, bar: bar, isFirst: blocks.isEmpty)
                b.build()
                blocks.append(Block(key: i.key, frame: CGRect(x: 0, y: y, width: width, height: b.height), pieces: b.pieces))
                spots += b.stops.map { s, bar in
                    Spot(stop: s, side: side, bar: bar.offsetBy(dx: 0, dy: y), item: y ... y + b.height)
                }
                y += b.height
            }
            if side == .left { (left.blocks, left.height) = (blocks, y) } else { (right.blocks, right.height) = (blocks, y) }
        }
        // Both columns begin on one baseline: the one whose first line is smaller comes down to the other.
        if let a = Self.first(left), let b = Self.first(right), a != b {
            let down = abs(a - b), side = a < b ? Side.left : .right
            func moved(_ c: Column) -> Column {
                var c = c
                for i in c.blocks.indices { c.blocks[i].frame.origin.y += down }
                c.height += down
                return c
            }
            if side == .left { left = moved(left) } else { right = moved(right) }
            for i in spots.indices where spots[i].side == side {
                spots[i].bar.origin.y += down
                spots[i].item = spots[i].item.lowerBound + down ... spots[i].item.upperBound + down
            }
        }
        self.spots = spots
        let s = Design.Sheet.self
        let full = s.top + max(left.height, right.height) + s.bottom, most = place.lowest - place.band - gap
        height = min(full, most)
        view = height - s.top
        // A column that is too tall runs to the lower edge and ends with the usual margin.
        left.reach = max(0, left.height + s.bottom - view)
        right.reach = max(0, right.height + s.bottom - view)
    }

    func spot(_ key: String?) -> Spot? { spots.first { $0.stop.key == key } }

    /// The baseline of a column's first line.
    static func first(_ c: Column) -> CGFloat? {
        guard let b = c.blocks.first, let p = b.pieces.first(where: { !$0.runs.isEmpty && !$0.isSays }) else { return nil }
        return b.frame.minY + p.frame.minY + p.runs[0].y + Design.type(p.runs[0].face).baseline
    }
}

/// Puts the parts of one item under each other.
@MainActor private struct Builder {
    let item: Item
    /// Of the column, and of running text in it.
    let width: CGFloat, textWidth: CGFloat
    let bar: String?
    private(set) var command: ClosedRange<CGFloat>?
    var pieces: [Piece] = []
    var stops: [(Stop, CGRect)] = []
    var height: CGFloat { y + below }
    private var y: CGFloat = 0
    /// Space that the next part shares with the one above.
    private var below: CGFloat = 0

    private let isFirst: Bool

    init(item: Item, width: CGFloat, text: CGFloat, bar: String?, isFirst: Bool) { (self.item, self.width, textWidth, self.bar, self.isFirst) = (item, width, text, bar, isFirst) }

    /// The larger of two distances counts, and one that is less than nothing is taken off.
    private mutating func space(_ above: CGFloat) { (y, below) = (y + max(above, below, 0) + min(below, 0), 0) }

    private mutating func add(_ key: String, _ runs: [Run], height: CGFloat) {
        pieces.append(Piece(key: item.key + ":" + key, frame: CGRect(x: 0, y: y, width: width, height: height), runs: runs))
        y += height
    }

    mutating func build() {
        for p in item.parts { build(p) }
    }

    private mutating func build(_ part: Part) {
        let s = Design.Space.self
        switch part {
        case let .name(title, note, needs, spins, quiet, stop):
            space(0)
            // Several names in one item are lines of their own.
            let n = pieces.filter { $0.key.hasPrefix(item.key + ":t") }.count
            line(n == 0 ? "t" : "t\(n)", title, quiet ? .text : .name, quiet ? .second : .ink, note, needs ? .accent : .second, stop, spins: spins)
        case let .ask(text, leads):
            let face: Face = !leads ? .strong : text.count > Design.longQuestion ? .long : .ask
            space(leads ? s.underName : 0)
            let run = Run(text: text, face: face, ink: .ink, width: width, most: leads ? 8 : 1, cut: .word, balanced: leads)
            add("s", [run], height: run.height)
            if leads { below = s.inside }
        case let .calm(text):
            space(s.underName)
            let run = Run(text: text, face: .ask, ink: .second, width: width)
            add("s", [run], height: run.height)
            below = s.inside
        case let .text(text, ink, most, key, apart, listed):
            space(apart ? s.inside : 0)
            let x = listed ? s.listed : 0
            let run = Run(text: text, face: .text, ink: ink, x: x, width: textWidth - x, most: most, cut: .word)
            add(key, [run], height: run.height)
        case let .command(text, most):
            space(0)
            let run = Run(text: text, face: .code, ink: .ink, width: width, most: most, cut: .word), top = y
            add("c", [run], height: run.height)
            command = top ... y
            if run.set.more > 0 { add("m", [Run(text: "and \(Words.count(run.set.more, "more line")).", face: .text, ink: .second, width: width)], height: s.line) }
        case let .rows(rows, stepsBack): build(rows, stepsBack)
        case let .write(row):
            // Its words stand where the words of a line would.
            space(0)
            let top = y - s.rowText, isOn = row.stop.key == bar
            y = top
            field(row, row.draft ?? "", isOn, false, says: isOn ? Type.width(row.stop.says, .small) + s.says : 0)
            place(row.stop, y: top + 2, height: y - top - 4, says: isOn)
            below = s.underRows
        case let .hint(text):
            space(s.hint)
            add("hint", [Run(text: text, face: .small, ink: .second, width: width)], height: s.line)
        case let .heading(text):
            space(isFirst && pieces.isEmpty ? 0 : s.heading)
            let run = Run(text: text, face: .heading, ink: .ink, width: width)
            add("h", [run], height: run.height)
            below = s.inside
        case let .meter(part):
            space(0)
            pieces.append(Piece(key: item.key + ":m", frame: CGRect(x: 0, y: y + (s.line - Design.meter) / 2, width: width, height: Design.meter), kind: .meter(part)))
            y += s.line
        case let .line(text, note, ink, strong, noteInk, key, stop):
            space(0)
            line(key, text, strong ? .strong : .text, ink, note, noteInk, stop)
        }
    }

    /// Text and a few smaller words behind it, on one line that is cut and never breaks. What works has the spinner between them.
    private mutating func line(_ key: String, _ text: String, _ face: Face, _ ink: Ink, _ note: String?, _ noteInk: Ink, _ stop: Stop?, spins: Bool = false) {
        let s = Design.Space.self, wheel = spins ? Design.spinnerSize + s.spinner : 0
        let hasBar = stop != nil && stop?.key == bar
        let says = hasBar ? Type.width(stop!.says, .small) + s.says : 0
        let words = Type.width(text, face), beside = note.map { Type.width($0, .small) + s.note + wheel } ?? 0
        let room = width - says
        var (a, b) = (words, beside)
        if a + b > room {
            // With the bar the state gives way first, without it the name: what Return does is never cut.
            if hasBar { b = max(0, room - a); a = min(a, room) } else { a = max(0, room - b); b = min(b, room) }
        }
        var runs = [Run(text: text, face: face, ink: ink, width: a.rounded(.up))]
        // The third grey is too weak on the bar.
        let x = a + s.note + wheel, left = b - s.note - wheel
        if let note, left > 20 { runs.append(Run(text: note, face: .small, ink: hasBar && noteInk == .third ? .second : noteInk, x: x, width: left.rounded(.up))) }
        if spins, b >= s.note + Design.spinnerSize {
            let d = Design.spinnerSize
            pieces.append(Piece(key: item.key + ":spin", frame: CGRect(x: (a + s.note).rounded(), y: y + (s.line - d) / 2, width: d, height: d), kind: .spinner))
        }
        add(key, runs, height: s.line)
        if let stop { place(stop, y: y - s.line - 2, says: hasBar) }
    }

    private mutating func build(_ rows: [Row], _ stepsBack: Bool) {
        let s = Design.Space.self
        space(s.inside)
        let hasBar = rows.contains { $0.stop.key == bar }
        // A chat that neither leads nor has the bar stands back.
        let isQuiet = stepsBack && !hasBar
        // An explanation stands behind its label, all of them from one edge, or under it if one of them would be cut there.
        let edge = rows.filter { $0.note != nil || $0.text != nil }.map { Type.width($0.label, .name).rounded(.up) }.max().map { $0 + s.explanation } ?? 0
        // An explanation that begins a sentence of its own is not put behind a comma.
        func beside(_ r: Row) -> String {
            guard let note = r.note, let text = r.text else { return r.note ?? r.text ?? "" }
            return text.first?.isUppercase == true ? note.prefix(1).uppercased() + note.dropFirst() + ". " + text : note + ", " + text
        }
        let isUnder = !stepsBack && rows.contains { r in r.text.map { _ in edge + Type.width(beside(r), .small) + s.says + Type.width("Return", .small) > width } ?? false }
        for r in rows {
            let isOn = r.stop.key == bar, top = y
            var stop = r.stop
            let note = isUnder ? r.note : beside(r).isEmpty ? nil : beside(r)
            let x = isUnder ? (Type.width(r.label, .name) + s.explanation).rounded(.up) : edge
            // What stays for good, and what is said beside the labels, is read whole. First the word about holding goes, then all but "Return".
            if isOn, let note, !stepsBack, stop.field == nil {
                let short = stop.says.components(separatedBy: ", ")[0]
                stop.says = [stop.says, short].first { x + Type.width(note, .small) + s.says + Type.width($0, .small) <= width } ?? "Return"
            }
            let says = isOn ? Type.width(stop.says, .small) + s.says : 0
            if let draft = r.draft { field(r, draft, isOn, isQuiet, says: says) } else {
                var runs = [Run(text: r.label, face: r.isTicked ? .name : isQuiet ? .text : .strong, ink: isQuiet ? .second : .ink, y: s.rowText, width: width - says)]
                if let note, width - says - x > 40 { runs.append(Run(text: note, face: .small, ink: .second, x: x, y: s.rowText, width: (width - says - x).rounded(.up))) }
                var height = s.row
                if isUnder, let text = r.text {
                    let run = Run(text: text, face: .text, ink: .second, y: s.rowText + s.line, width: textWidth, most: Design.noteLines, cut: .word)
                    runs.append(run)
                    height += run.height
                }
                add(String(r.stop.key.dropFirst(item.key.count + 1)), runs, height: height)
            }
            place(stop, y: top + 2, height: y - top - 4, says: isOn)
        }
        below = s.underRows
    }

    /// A line to write on. It grows with the words up to a few lines; then their start is out of sight.
    private mutating func field(_ r: Row, _ draft: String, _ isOn: Bool, _ isQuiet: Bool, says: CGFloat) {
        let s = Design.Space.self, isEmpty = draft.isEmpty
        // Room for what Return does is kept as long as it is in use, so that lines do not break anew when the bar comes.
        var run = Run(text: isEmpty ? r.label : draft, face: .text, ink: !isEmpty ? .ink : isOn ? .second : .third, y: s.rowText, width: width - says, most: r.isUsed ? .max : 1)
        if !r.isUsed { run.text = run.text.replacingOccurrences(of: "\n", with: " ") }
        let n = r.isUsed && !isEmpty ? min(Design.fieldLines, run.set.lines.count) : 1
        add(String(r.stop.key.dropFirst(item.key.count + 1)), [run], height: s.row + CGFloat(n - 1) * s.line)
        pieces[pieces.count - 1].kind = .field(isUsed: r.isUsed, hasBar: isOn)
    }

    /// `y`: of the bar.
    private mutating func place(_ stop: Stop, y: CGFloat, height: CGFloat = Design.Space.barHeight, says: Bool) {
        let s = Design.Space.self
        stops.append((stop, CGRect(x: -s.bar, y: y, width: width + 2 * s.bar, height: height)))
        guard says else { return }
        let w = Type.width(stop.says, .small).rounded(.up)
        let run = Run(text: stop.says, face: .small, ink: .second, width: w)
        pieces.append(Piece(key: stop.key + ":says", frame: CGRect(x: width - w, y: y + (s.barHeight - s.line) / 2, width: w, height: s.line), runs: [run], isSays: true))
    }
}
