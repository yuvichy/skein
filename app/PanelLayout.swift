import Foundation

/// The main page as a sheet: no columns, only the panel's size and where something can be clicked or have the bar.
extension Layout {
    /// What the chats said, at the left. Pointing at one of them makes room for all of it.
    private static func said(_ input: PageInput, _ stops: [String: Stop], _ bar: String?, _ down: Double) -> [Spot] {
        Aside(input, bar: bar).spots.compactMap { s in stops[s.key].map { stop in let f = s.frame.offsetBy(dx: 0, dy: -down); return Spot(stop: stop, side: .left, bar: f, item: f.minY ... f.maxY) } }
    }
    /// The same page with the bar here: only the left side is laid out for it.
    func pointed(_ bar: String?, _ stops: [String: Stop]) -> Layout {
        guard var p = page, p.bar != bar else { return self }
        var l = self
        p.bar = bar
        l.page = p
        if p.input.said.contains(where: { ($0.key ?? $0.id) == bar }) { l.spots = Self.said(p.input, stops, bar, Design.Panel.height - height + Design.Sheet.top) + spots.filter { $0.side == .right } }
        return l
    }

    init(_ input: PageInput, rows: Rows, _ stops: [String: Stop], bar: String?, at place: Place) {
        let p = Design.Panel.self, x = (place.sheet.lowerBound + place.sheet.upperBound) / 2 - p.width / 2
        page = PanelPage(input: input, rows: rows, bar: bar)
        (isOwn, span) = (false, x ... x + p.width)
        left = Column(x: x, width: p.width)
        right = left
        height = p.height - place.band
        view = height
        // Spots count from the first line of a column.
        let down = place.band + Design.Sheet.top
        func add(_ key: String, _ f: CGRect, _ side: Side) {
            guard let stop = stops[key] else { return }
            let bar = f.offsetBy(dx: 0, dy: -down)
            spots.append(Spot(stop: stop, side: side, bar: bar, item: bar.minY ... bar.maxY))
        }
        spots = Self.said(input, stops, bar, down)
        let lines = Lines(input, rows: rows, isWide: page!.isWide), at = lines.origin
        let results = lines.picture(at: input.now).results
        for c in rows.chats {
            add(Feed.chat(c.id), CGRect(x: at.x + lines.wordsAt - 6, y: at.y + c.y - 10, width: lines.right - lines.wordsAt + 12, height: Design.Lines.row * Double(c.lines + c.rows.count) + 2), .right)
            // A little narrower than its chat, so that it is the one under the pointer.
            if let its = input.chats.first(where: { $0.id == c.id }), let one = stops[Feed.swarm(c.id)] {
                for (n, row) in c.rows.enumerated() {
                    guard case let .kid(id) = row, its.kids.contains(where: { $0.id == id && $0.isStill && $0.still != .alone }) else { continue }
                    var stop = one
                    if id != Swarm.id { stop.key += ":" + id }
                    let bar = CGRect(x: at.x + lines.wordsAt - 6, y: at.y + c.at(n) - 10, width: lines.right - lines.wordsAt + 11, height: Design.Lines.row + 2).offsetBy(dx: 0, dy: -down)
                    spots.append(Spot(stop: stop, side: .right, bar: bar, item: bar.minY ... bar.maxY))
                }
            }
            for g in lines.gauges where g.id == c.id { add(Feed.gauge(c.id), CGRect(x: g.x - 6, y: g.y - 9, width: Design.Lines.gauge.long + 12, height: 18), .right) }
            for r in results where r.chat == c.id { if let key = r.key { add(key, CGRect(x: r.x - 7, y: r.y - 8, width: 14, height: 16), .right) } }
        }
        let open = Double(Type.width("Open Claude", .page))
        add(Feed.open, CGRect(x: p.width - p.side - open - 6, y: p.open - 3, width: open + 12, height: 22), .right)
    }
}
