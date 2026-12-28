import AppKit

// What VoiceOver reads. Strip and sheet are drawn, and a drawing says nothing: here every line has its words and its place, and
// what can be pressed. Pure, like the layout it comes from.

struct Voice: Equatable {
    enum Press: Equatable { case strip, row(Stop), link(String) }
    var key: String
    var words: String
    /// In the window of the stage.
    var frame: CGRect
    /// nil: it only says something.
    var press: Press?
}

extension Model {
    var stripVoices: [Voice] {
        guard let s = scene?.strip else { return [] }
        let words = [s.title + s.rest, (s.figure ?? "") + (s.after.isEmpty ? "" : " " + s.after)].filter { !$0.isEmpty }.joined(separator: " "), ends = place.black
        return words.isEmpty ? [] : [Voice(key: "strip", words: words, frame: CGRect(x: ends.lowerBound, y: 0, width: ends.upperBound - ends.lowerBound, height: place.band), press: .strip)]
    }

    /// VoiceOver presses a line. That goes the way of a click, with all its guards. What the pointer wakes up by coming, a press has to
    /// wait for, and then it counts only if the row still does the same.
    func press(_ p: Voice.Press, at now: Double, later: (_ s: Double, _ then: @escaping @MainActor (_ now: Double) -> Void) -> Void) {
        if case let .link(url) = p { visit?(url); return }
        guard case let .row(stop) = p else { send(.clickStrip, at: now); return }
        // The first movement wakes the sheet, the second sets the bar.
        for _ in 0 ..< 2 { send(.move(stop.key), at: now) }
        let wait = machine.deadUntil - now
        if wait <= 0 { send(.press(stop.key), at: now); send(.click(stop.key), at: now); return }
        later(wait + 0.02) { [weak self] now in
            guard let self, self.words?.layout.spot(stop.key)?.stop == stop else { return }
            self.send(.move(stop.key), at: now)
            self.send(.press(stop.key), at: now)
            self.send(.click(stop.key), at: now)
        }
    }

    /// Down the left side, then down the right one.
    var sheetVoices: [Voice] {
        guard let sheet = scene?.sheet else { return [] }
        if sheet.stack != nil { return stage.arrival.voices(sheet.spots) }
        if sheet.question != nil { return stage.asking.voices(sheet.spots) }
        let top = place.band + Design.look(stage.material).gap + Design.Sheet.top
        if let input = sheet.page?.input {
            let alone = input.nothing.map { [Voice(key: "nothing", words: $0, frame: CGRect(x: sheet.left.x, y: place.band, width: sheet.left.width, height: sheet.height), press: nil)] } ?? []
            let broken = input.broken.map { [Voice(key: "broken", words: $0, frame: CGRect(x: sheet.left.x + Design.Panel.side, y: Design.Panel.open, width: Design.Panel.left, height: 16), press: nil)] } ?? []
            return alone + broken + sheet.spots.compactMap { s in
                let words = input.spoken(s.stop.key)
                return words.isEmpty ? nil : Voice(key: s.stop.key, words: words, frame: s.bar.offsetBy(dx: sheet[s.side].x, dy: top), press: s.stop.act == .nothing ? nil : .row(s.stop))
            }
        }
        return Side.allCases.flatMap { side in
            sheet[side].blocks.flatMap { b in b.pieces.compactMap { p -> Voice? in
                let words = p.runs.map(\.text).filter { !$0.isEmpty }.joined(separator: ", ")
                // In a field in use the system's own text field speaks. What Return does is said with its row.
                if words.isEmpty || p.isSays { return nil }
                if case .field(isUsed: true, _) = p.kind { return nil }
                let f = p.frame.offsetBy(dx: b.frame.minX, dy: b.frame.minY), middle = CGPoint(x: f.midX, y: f.midY)
                return Voice(key: p.key, words: words, frame: f.offsetBy(dx: sheet[side].x, dy: top - stage.scrolled(side)),
                             press: sheet.spots.first { $0.side == side && $0.bar.contains(middle) }.map { .row($0.stop) })
            } }
        }
    }
}

extension PageInput {
    /// What is read aloud at a place of the main page.
    @MainActor func spoken(_ key: String) -> String {
        if key == Feed.open { return "Open Claude" }
        if let s = said.first(where: { ($0.key ?? $0.id) == key }) { return s.name + ". " + s.words }
        for c in chats {
            if key == Feed.chat(c.id) { return [c.name, c.waits ? "needs you" + ((c.command ?? c.wants).map { ": " + $0 } ?? "") : c.isDone ? "finished" : c.step?.words, c.isDone ? c.said : nil].compactMap { $0 }.joined(separator: ". ") }
            if key.hasPrefix(Feed.swarm(c.id)), let k = c.kids.first(where: { key == Feed.swarm(c.id) ? $0.id == Swarm.id : key == Feed.swarm(c.id) + ":" + $0.id }) { return [c.name, k.name, k.step?.words].compactMap { $0 }.joined(separator: ". ") }
            if key == Feed.gauge(c.id) { return Lines.held(c).map { c.name + ". " + $0 } ?? "" }
            if let r = c.results.first(where: { $0.key == key }) { return c.name + ". " + r.name }
        }
        return ""
    }
}
