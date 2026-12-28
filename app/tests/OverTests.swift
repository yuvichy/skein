import AppKit
import HubCore

// Nothing of the main page ever stands on top of anything else, for no picture of a change. The layers move by themselves, so their animations are worked out
// here for every sixtieth of a second, as the render server does it.

private typealias In = PageInput
private let now = 1_000_000.0

/// What an animated value of a layer is at this moment.
@MainActor private func value(_ l: CALayer, _ path: String, _ t: Double) -> Double {
    var out = l.value(forKeyPath: path) as? Double ?? 0
    for key in l.animationKeys() ?? [] {
        guard let a = l.animation(forKey: key) as? CAPropertyAnimation, a.keyPath == path else { continue }
        let far = (t - a.beginTime) / max(a.duration, 1e-6)
        if far < 0, a.fillMode != .backwards, a.fillMode != .both { continue }
        if far > 1, a.fillMode != .forwards, a.fillMode != .both || a.isRemovedOnCompletion { continue }
        let x = min(1, max(0, far))
        if let b = a as? CABasicAnimation, let from = b.fromValue as? NSNumber, let to = b.toValue as? NSNumber { out = Pace.mix(from.doubleValue, to.doubleValue, eased(x, b.timingFunction)) }
        if let k = a as? CAKeyframeAnimation, let all = k.values as? [NSNumber], let times = k.keyTimes as? [Double] {
            let i = max(0, (times.lastIndex { $0 <= x } ?? 0)), j = min(all.count - 1, i + 1), d = times.indices.contains(i + 1) ? times[i + 1] - times[i] : 0
            out = k.calculationMode == .discrete || d <= 0 ? all[min(i, all.count - 1)].doubleValue : Pace.mix(all[i].doubleValue, all[j].doubleValue, (x - times[i]) / d)
        }
    }
    return out
}
private func eased(_ x: Double, _ f: CAMediaTimingFunction?) -> Double {
    guard let f else { return x }
    var a: [Float] = [0, 0], b: [Float] = [0, 0]
    f.getControlPoint(at: 1, values: &a); f.getControlPoint(at: 2, values: &b)
    func at(_ s: Double, _ i: Int) -> Double { 3 * s * (1 - s) * (1 - s) * Double(a[i]) + 3 * s * s * (1 - s) * Double(b[i]) + s * s * s }
    var low = 0.0, high = 1.0
    for _ in 0 ..< 24 { let m = (low + high) / 2; if at(m, 0) < x { low = m } else { high = m } }
    return at((low + high) / 2, 1)
}
private struct Seen { var text: String, from: Double, to: Double, y: Double, light: Double }
/// The words that are to be seen at this moment, and from where to where.
@MainActor private func seen(_ p: Panel, _ t: Double) -> [Seen] {
    p.wordLayers.flatMap { l -> [Seen] in
        let light = value(l, "opacity", t)
        guard light > 0.03, l.superlayer != nil else { return [] }
        let x = value(l, "position.x", t) + 2, y = value(l, "position.y", t) + value(l, "transform.translation.y", t), wide = l.word.width
        guard let m = l.mask, m.sublayers != nil else { return [Seen(text: l.word.text, from: x, to: x + wide, y: y, light: light)] }
        // The parts that stay, and what the soft edge leaves of the one that changes.
        return (m.sublayers ?? []).compactMap { s in
            var f = s.frame
            if let g = s.sublayers?.first { f.size.width = min(f.width, max(0, value(g, "position.x", t) + g.bounds.width - WordLayer.edge * 0.4)) }
            let to = min(wide, Double(f.maxX)), from = max(0, Double(f.minX))
            return to - from > 0.5 ? Seen(text: l.word.text, from: x + from, to: x + to, y: y, light: light) : nil
        }
    }
}
/// Walks through these pages, picture by picture, and says what lay on what.
@MainActor private func walk(_ pages: [In], seconds: Double, points: Bool = false) -> (over: [String], jumps: [String], bars: [Double]) {
    let panel = Panel(), start = 100.0
    var rows = Rows(), at = 0, over: [String] = [], jumps: [String] = [], bars: [Double] = [], stood: [ObjectIdentifier: Double] = [:]
    func show(_ p: In, _ media: Double) { rows.look(p, mayMove: !points) { Lines.said($0, p, isWide: p.isWide) }; panel.show(PanelPage(input: p, rows: rows, bar: nil), at: media)
        // The top line says what the rows show, at every moment: as many chats at work as there are dots at the end of a chat's line.
        let top = Lines.strip(p), live = Lines(p, rows: rows, isWide: p.isWide).picture(at: p.now).strands.count { $0.kind == .chat && $0.dot != nil }
        check(rows.fold != nil || top.needs || (live > 1 ? top.words.hasPrefix("\(live) chats") : live == 1 ? !top.title.isEmpty : !top.words.contains("chat")), "\(top) beside \(live) at \(p.now - pages[0].now)")
    }
    show(pages[0], start)
    for f in 1 ..< Int(seconds * 60) {
        let t = start + Double(f) / 60
        if at + 1 < pages.count, pages[at + 1].now - pages[0].now <= t - start { at += 1; show(pages[at], t) } else if let next = panel.next, next <= t { var p = pages[at]; p.now = pages[0].now + t - start; show(p, t) }
        let all = seen(panel, t + 0.001)
        for (i, a) in all.enumerated() { for b in all[(i + 1)...] where abs(a.y - b.y) < 10 && min(a.to, b.to) - max(a.from, b.from) > 1 {
            over.append(String(format: "%.2f s: %@ | %@", t - start, a.text, b.text))
        } }
        // Nor does a bar, and all of them stand in one column, also while it moves.
        let xs = panel.shownBars.values.filter { value($0.layer, "opacity", t + 0.001) > 0.03 }.map { value($0.layer, "position.x", t + 0.001) }
        if let least = xs.min(), let most = xs.max(), most - least > 0.1 || abs(least - (bars.last ?? least)) > 6 { jumps.append(String(format: "%.2f s: bars at %.1f to %.1f", t - start, least, most)) }
        if let x = xs.first { bars.append(x) }
        for (id, b) in panel.shownBars where value(b.layer, "opacity", t + 0.001) > 0.03 {
            let x = value(b.layer, "position.x", t + 0.001), y = value(b.layer, "position.y", t) + value(b.layer, "transform.translation.y", t)
            for a in all where abs(a.y + 10.5 - y) < 6 && min(a.to, x + 21) - max(a.from, x - 21) > 1 { over.append(String(format: "%.2f s: %@ | the bar of %@", t - start, a.text, id)) }
        }
        // A figure that has another place than a picture ago was not seen there yet.
        for l in panel.wordLayers where l.opacity > 0 && !l.word.isRight && l.word.x > Design.Panel.camera {
            let x = l.word.x, light = value(l, "opacity", t + 0.001)
            if light > 0.5, l.mask == nil, abs((stood[ObjectIdentifier(l)] ?? (f == 1 ? x : -1)) - x) > 0.5 { jumps.append(String(format: "%.2f s: %@", t - start, l.word.text)) }
            stood[ObjectIdentifier(l)] = x
        }
    }
    return (over, jumps, bars)
}
private func kid(_ id: String, _ name: String, _ words: String, from: Double = 300, since: Double? = nil, failed: Int? = nil) -> In.Kid {
    .init(id: id, name: name, time: .init(from: now - from, to: nil), step: .init(words: words, since: since.map { now + $0 }), failed: failed)
}
private func chat(_ id: String, _ words: String, kids: [In.Kid] = [], from: Double = 1200) -> In.Chat {
    .init(id: id, name: "Garden \(id)", rounds: [.init(from: now - from, to: nil)], step: .init(words: words, since: nil), memory: 241_000, whole: 370_000, kids: kids)
}
@MainActor private func busy() -> [In] {
    var p = In(now: now, done: 4, limit: .init(name: "Week", used: 59, then: "gone by Sunday"), chats: [
        chat("a", "Plans the spring beds and all that grows in them until the summer", kids: [
            kid("1", "Waters the beds", "Wait for the suite and the slow parts of it to end", since: -58), kid("2", "Sows", "Reads", failed: 8), kid("3", "Reads the plant lists", "Looks for four minutes whose plants the lists hold", since: -119, failed: 4)]),
        chat("b", "Digs", kids: [kid("4", "Rakes", "Rakes", since: -61, failed: 5)]), chat("c", "Waits for rain")], said: [.init(id: "w", name: "Compost", words: "It is warm inside.", at: now - 300, isNew: true, key: "w")])
    var out = [p]
    func then(_ t: Double, _ change: (inout In) -> Void) { p.now = now + t; change(&p); out.append(p) }
    // A clock comes behind words that are cut, words get longer and shorter in front of figures, and a clock ends in front of another figure.
    then(4) { $0.chats[0].kids[1].step = .init(words: "Waits for the frost to end in all of the beds beside the wall", since: now - 100) }
    then(5) { $0.chats[1].kids[0].step = .init(words: "Rakes the leaves", since: nil) }
    then(8) { $0.chats[0].kids[1].step = .init(words: "Reads", since: nil); $0.chats[0].kids[2].step = .init(words: "Reads", since: now + 8 - 200) }
    // One is back with what it brought, and another one takes its row.
    then(9) { $0.chats[0].kids[0].time.to = now + 9; $0.chats[0].kids[0].brought = "The beds beside the wall are dry again, and the others will be on Sunday" }
    then(10) { $0.chats[0].kids.append(kid("5", "Plants", "Digs holes for the whole row of beans beside the wall", from: -9.9, since: -61)) }
    // The top line, and one chat after the other ends or needs the user.
    then(12) { $0.limit = .init(name: "Week", used: 60, then: nil) }
    then(13) { $0.chats[2].waits = true; $0.chats[2].wants = "Which bed should I plant first, the one beside the wall or the other?"; $0.chats = [$0.chats[2], $0.chats[0], $0.chats[1]] }
    then(16) { $0.chats[1].isDone = true; $0.chats[1].rounds[0].to = now + 16; $0.chats[1].said = "All is planted."; $0.chats[1].ago = "just now"; $0.limit?.then = "gone by Sunday"; $0.chats = [$0.chats[0], $0.chats[2], $0.chats[1]] }
    then(18) { $0.chats[0].waits = false; $0.chats[0].wants = nil }
    then(21) { $0.chats[0].kids = (0 ..< 9).map { kid("k\($0)", "Weeds", "Weeds", from: -21) } }
    then(25) { $0.chats[0].kids.removeLast() }
    // A chat comes above all others, and goes again.
    then(27) { $0.chats.insert(chat("n", "Begins", from: -26.9), at: 0) }
    then(29) { $0.chats.removeFirst() }
    // At last nobody is at work.
    then(31) { for i in $0.chats.indices { $0.chats[i].isDone = true; $0.chats[i].rounds[0].to = now + 31; $0.chats[i].said = "All is planted."; $0.chats[i].ago = "now" } }
    return out
}

@MainActor let overTests: [Test] = [
    ("over: no two words ever lie on each other while the page changes, and no figure jumps", {
        let its = walk(busy(), seconds: 33)
        check(its.over.isEmpty, "\(its.over.count): \(its.over.prefix(12))"); check(its.jumps.isEmpty, "\(its.jumps)")
        let held = walk(busy(), seconds: 32, points: true)
        check(held.over.isEmpty, "under the pointer \(held.over.count): \(held.over.prefix(12))")
        // The film of the sample, where it is there.
        let film = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/film.json")
        if let data = try? Data(contentsOf: film) {
            let its = walk(try JSONDecoder().decode([In].self, from: data), seconds: 31)
            check(its.over.isEmpty, "film \(its.over.count): \(its.over.prefix(12))"); check(its.jumps.isEmpty, "film \(its.jumps)")
        }
    }),
    ("over: when the first chat with a bar ends or comes, all bars go to the new column in one soft movement", {
        var p = busy()[0]; p.now = now
        var ended = p, comes = p; ended.now = now + 2; comes.now = now + 2
        ended.chats[2].isDone = true; ended.chats[2].rounds[0].to = now + 2; ended.chats[2].ago = "just now"
        var d = chat("d", "Rests", from: 2000); (d.isDone, d.said, d.ago) = (true, "All is planted.", "15m ago"); d.rounds[0].to = now - 900; comes.chats.append(d)
        for (what, next) in [("ends", ended), ("comes", comes)] {
            let its = walk([p, next], seconds: 4); check(its.over.isEmpty && its.jumps.isEmpty, "\(what): \(its.over.prefix(3)) \(its.jumps.prefix(3))")
            // Once, in one direction, and seen on its way.
            let steps = zip(its.bars, its.bars.dropFirst()).map { $1 - $0 }, moving = steps.indices.filter { abs(steps[$0]) > 0.001 }
            check(its.bars.last! < its.bars.first! - 10, "\(what): \(its.bars.first!) to \(its.bars.last!)"); check(moving.count >= 8 && moving.last! - moving.first! == moving.count - 1 && steps.allSatisfy { $0 < 0.001 }, "\(what): \(moving.count) pictures")
            print("bars, one \(what): \(its.bars.first!) to \(its.bars.last!) from \(Double(moving.first ?? 0) / 60) s to \(Double(moving.last ?? 0) / 60) s, at most \(steps.map(abs).max()!) in a picture")
        }
    }),
    ("over: of a count only the figures change, and no letter is cut by a hard edge", {
        let l = WordLayer(scale: 2), view = CALayer()
        view.addSublayer(l)
        var w = Word(key: "top.work", group: "top.work", text: "3 chats, 17 agents", x: 100, y: 0)
        l.show(w, at: 1, changes: false); w.text = "3 chats, 16 agents"; l.show(w, at: 2, changes: true)
        let stays = Type.width("3 chats, 1", .page), rest = Type.width("3 chats, 16", .page)
        // What stays belongs to the new words alone, or it would stand there twice.
        same(l.old?.mask?.sublayers?.count { $0.sublayers == nil }, 0)
        for m in [l.mask] {
            let parts = m?.sublayers ?? [], keeps = parts.filter { $0.sublayers == nil }.map(\.frame)
            check(keeps.contains { $0.minX <= 0 && abs($0.maxX - 2 - stays) < 0.6 }, "\(keeps), \(stays)"); check(keeps.contains { abs($0.minX - 2 - rest) < 0.6 }, "\(keeps), \(rest)")
        }
        // About three letters.
        check(WordLayer.edge > Type.width("abc", .page) * 0.8 && WordLayer.edge < Type.width("abcd", .page))
    }),
]
