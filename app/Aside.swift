import AppKit
import HubCore

// The left part of the panel: the last chats, newest first. Pure, like Lines.swift; points from the
// panel's upper left corner. Each chat has a row, all of the same height: its name and when it said something last, and below that one line of what it said. The one under
// the pointer or the keys is lit, with the way to Claude in the place of the time; nothing moves. While something is broken, a line at the foot says so.

@MainActor struct Aside {
    typealias P = Design.Panel
    private(set) var words: [Word] = []
    /// What can be clicked or has the bar, from top to bottom.
    private(set) var spots: [(key: String, frame: CGRect)] = []
    /// The soft surface under the row with the bar.
    private(set) var lit: (key: String, frame: CGRect)?
    static func open(_ key: String) -> String { key + ":o" }

    init(_ input: PageInput, bar: String?) {
        // On the line of "Open Claude".
        if let b = input.broken { words.append(Word(key: "broken", group: "broken", text: Phrase.fit(b, P.left), x: P.side, y: P.open)) }
        let end = input.broken == nil ? P.leftBottom : P.open - P.overBroken, right = P.side + P.left, room = Int((end - P.leftTop + P.litTop - P.lit) / P.chat) + 1
        for (i, s) in input.said.prefix(room).enumerated() {
            let y = P.leftTop + P.chat * Double(i), key = s.key ?? s.id, isOn = key == bar, frame = CGRect(x: P.side - P.litSide, y: y - P.litTop, width: P.left + 2 * P.litSide, height: P.lit)
            func add(_ what: String, _ text: String, _ face: Face, _ tone: Tone, _ y: Double, right: Double? = nil) { words.append(Word(key: s.id + what, group: s.id + what, text: text, face: face, tone: tone, x: right ?? P.side, y: y, isRight: right != nil)) }
            let opens = isOn && s.opens == true, time = opens ? "Open" : s.at.map { Earlier.ago(Date(timeIntervalSince1970: $0), now: Date(timeIntervalSince1970: input.now)) } ?? "", wide = Type.width(time, .page)
            add(".name", Phrase.fit(s.name, P.left - wide - P.between, .pageName), .pageName, s.isNew || isOn ? .one : .two, y)
            add(opens ? ".open" : ".time", time, .page, opens ? .one : .three, y, right: right)
            add(".said", Phrase.fit(s.words.split(whereSeparator: \.isNewline).first { $0.contains { !$0.isWhitespace } }.map(String.init) ?? "", P.left), .page, s.isNew || isOn ? .two : .three, y + P.under)
            spots.append((key, frame))
            guard isOn else { continue }
            lit = (key, frame)
            if opens { spots.append((Self.open(key), CGRect(x: right - wide - P.litSide, y: frame.minY, width: wide + 2 * P.litSide, height: P.under + P.litTop))) }
        }
        words.removeAll { $0.text.isEmpty }
    }
}

extension CALayer {
    func slide(from: CGPoint, at media: Double) { slide("position", from: NSValue(point: from), to: NSValue(point: position), at: media) }
    func slide(_ key: String, from: NSValue, to: NSValue, over length: Double = Design.Panel.makesRoom, at media: Double) {
        let a = CABasicAnimation(keyPath: key)
        (a.fromValue, a.toValue, a.duration, a.beginTime) = (from, to, length, media)
        a.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0, 0, 1)
        a.fillMode = .backwards
        add(a, forKey: key)
    }
}
