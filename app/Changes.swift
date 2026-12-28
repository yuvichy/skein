import Foundation

/// When words may change. One place at a time, and each keeps its words for at least three seconds, whatever happens meanwhile: then it says what holds at
/// that moment. A change begins a third of a second late, so that two things that happen together make one change, or none.
/// Figures that count change at once.
struct Changes: Equatable {
    static let keeps = 3.0, apart = 0.6, settles = 0.3
    private struct Place: Equatable { var shown: [Word], since: Double, wants: Double? }
    private var places: [String: Place] = [:]
    private var last = -Double.infinity
    /// When the next change is due.
    private(set) var next: Double?

    /// The top line does not: it always says the same as the rows.
    static func waits(_ w: Word) -> Bool { w.group.hasSuffix("/step") || w.group.contains(":") && !w.group.contains("/") }
    /// These come only after what stood there is gone.
    static func yields(_ w: Word) -> Bool { waits(w) || w.group.hasSuffix("/result") }
    private static func counts(_ w: Word) -> Bool { w.key.hasSuffix("/time") }

    /// What is to be seen now. `isFresh`: the page has just opened, or everything may change at once.
    mutating func look(_ all: [Word], at t: Double, isFresh: Bool) -> [Word] {
        var groups: [String: [Word]] = [:], order: [String] = []
        for w in all { if groups[w.group] == nil { order.append(w.group) }; groups[w.group, default: []].append(w) }
        if isFresh { places = [:]; last = -.infinity }
        for id in places.keys where groups[id] == nil { places[id] = nil }
        next = nil
        var out: [Word] = []
        for id in order {
            let new = groups[id]!
            guard let old = places[id], Self.waits(new[0]) else { places[id] = Place(shown: new, since: t, wants: nil); out += new; continue }
            var place = old
            let isSame = old.shown.filter { !Self.counts($0) }.map(\.text) == new.filter { !Self.counts($0) }.map(\.text)
            if isSame { (place.shown, place.wants) = (new, nil) } else {
                let from = place.wants ?? t, due = max(from + Self.settles, place.since + Self.keeps, last + Self.apart)
                if t >= due - 0.005 { place = Place(shown: new, since: t, wants: nil); last = t } else { place.wants = from; next = min(next ?? due, due) }
            }
            places[id] = place
            // The old words go with their row, and each with its column.
            let dy = new[0].y - place.shown[0].y
            out += place.shown.map { old in var w = old; w.x = new.first { $0.key == old.key && $0.isRight == old.isRight }?.x ?? old.x; w.y += dy; return w }
        }
        // A figure waits until the words that are to be seen now have made room for it.
        let steps = Dictionary(out.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        return out.filter { w in
            guard let after = w.after else { return true }
            guard let step = steps[after] else { return false }
            return MainActor.assumeIsolated { step.text.isEmpty || w.x - w.width + 0.5 >= step.x + step.width + Design.Lines.behind }
        }
    }
}
