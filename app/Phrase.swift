import Foundation

/// Words that are longer than their place.
@MainActor enum Phrase {
    private struct Key: Hashable { var text: String, room: Int, face: Face, orNothing: Bool }
    private static var known: [Key: String] = [:]
    /// Behind a cut none of these is left hanging.
    static let small: Set<String> = ["and", "then", "or", "but", "so", "to", "for", "of", "with", "in", "on", "at", "from", "into", "against", "without", "through", "across", "over", "under", "by", "via",
                                             "about", "after", "before", "until", "while", "when", "where", "whose", "which", "that", "as",
                                             "the", "a", "an", "its", "their", "our", "how", "what", "each", "every", "my", "your", "than", "if", "is", "are", "was", "were", "has", "have",
                                             "his", "her"]
    private static let numbers: Set<String> = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen",
                                               "eighteen", "nineteen", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety", "hundred", "thousand", "million", "billion", "dozen"]
    private static let months: Set<String> = { var c = Calendar(identifier: .gregorian); c.locale = Locale(identifier: "en_US_POSIX"); return Set((c.monthSymbols + c.shortMonthSymbols).map { $0.lowercased() }) }()
    private static func isSign(_ c: Character) -> Bool { !c.isLetter && !c.isNumber }

    /// The last of these words points on to what is not there any more: a small one, a number, also "twenty-one", or whose it is, "Orion's", "the users’". What counts is
    /// the word itself, without the signs, quotes and brackets around it. The one place for this rule.
    static func pointsOn(_ words: some StringProtocol) -> Bool {
        let all = words.split(separator: " ")
        guard let at = all.lastIndex(where: { !$0.allSatisfy { isSign($0) } }) else { return false }
        let last = all[at].lowercased(), from = last.firstIndex { !isSign($0) }!, to = last.lastIndex { !isSign($0) }!, word = String(last[from ... to]), before = last[..<from], behind = last[to...].dropFirst()
        if small.contains(word) || word.split(separator: "-").contains(where: { numbers.contains(String($0)) }) || word.hasSuffix("'s") || word.hasSuffix("’s") { return true }
        // Behind the "s" of many it says whose; where a quote began in front of the word it only ends that.
        if word.hasSuffix("s"), let c = behind.first, "'’".contains(c), !before.contains(where: { "'‘".contains($0) }) { return true }
        // Of figures those that count something: no time, no year, no "60%", no "Dec 3".
        guard word.allSatisfy({ !$0.isLetter }), Double(word.filter { $0 != "," }) != nil, !(word.count == 4 && (word.hasPrefix("19") || word.hasPrefix("20"))) else { return false }
        return !(before + behind).contains { "%°$€£#".contains($0) } && !(at > 0 && months.contains(all[at - 1].lowercased().filter(\.isLetter)))
    }

    /// The whole phrase if it fits. Else as much as there is room for, up to the end of a word, and "…" says that it goes on.
    /// `orNothing`: rather no words than some that only point on, "Which of the…".
    static func fit(_ text: String, _ room: Double, _ face: Face = .page, orNothing: Bool = false) -> String {
        let text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !text.isEmpty, room > 0 else { return "" }
        let key = Key(text: String(text.prefix(400)), room: Int(room), face: face, orNothing: orNothing)
        if let old = known[key] { return old }
        func fits(_ s: String) -> Bool { Type.width(s, face) <= Double(key.room) }
        let out = fits(key.text) && key.text == text ? text : cut(key.text, orNothing, fits)
        if known.count > 1000 { known = [:] }
        known[key] = out
        return out
    }

    /// A command as it is: its first line, and "…" where it goes on.
    static func exact(_ text: String, _ room: Double, _ face: Face = .page) -> String {
        let lines = Signs.visible(text).split(separator: "\n", omittingEmptySubsequences: true), line = String((lines.first ?? "").prefix(400)), isAll = lines.count < 2 && line.count == lines.first?.count ?? 0
        if isAll, Type.width(line, face) <= room { return line }
        var low = 0, high = line.count
        while low < high { let n = (low + high + 1) / 2; if Type.width(line.prefix(n) + "…", face) <= room { low = n } else { high = n - 1 } }
        // At the end of a word, if that is not too far back.
        let cut = line.prefix(low), word = low < line.count && line[line.index(line.startIndex, offsetBy: low)] != " " ? cut.lastIndex(of: " ").map { cut[..<$0] } : nil
        return low > 0 ? (word.map { $0.count > low / 2 ? $0 : cut } ?? cut).trimmingCharacters(in: .whitespaces) + "…" : ""
    }

    private static func cut(_ text: String, _ orNothing: Bool, _ fits: (String) -> Bool) -> String {
        let words = text.split(separator: " ").map(String.init)
        var any: String?, last: String?, line = ""
        for (i, w) in words.enumerated() {
            line += (i == 0 ? "" : " ") + w
            // No longer beginning can fit either.
            let bare = line.trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:-–("))
            guard fits(bare) else { break }
            if i + 1 < words.count, fits(bare + "…") { last = bare + "…"; if !pointsOn(bare) { any = last } }
        }
        if let any = any ?? (orNothing && last != nil ? "" : last) { return any }
        // The beginning of a first word says nothing.
        if orNothing, words.count > 1 { return "" }
        // One long word, such as the name of a file, is cut in itself.
        var s = text
        while s.count > 1, !fits(s + "…") { s.removeLast() }
        return s + "…"
    }

    /// As many lines as it takes, broken as the system's text field breaks them.
    static func all(_ text: String, _ room: Double, _ face: Face = .page) -> [String] { Type.set(text, face, width: room).lines.map(\.text) }

    /// Several lines, the first of them behind `lead` points. `isShaped`: they rather end where a thought does. What is too much for `most` lines is cut.
    static func lines(_ text: String, _ room: Double, lead: Double = 0, most: Int, _ face: Face = .page, isShaped: Bool = false) -> [String] {
        guard most > 1 else { let s = fit(text, room - lead, face, orNothing: true); return s.isEmpty ? [] : [s] }
        let words = text.prefix(1200).split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        let space = Type.width("a b", face) - Type.width("ab", face), wide = words.map { Type.width($0, face) }
        /// Of the words from i up to j on one line, the first of which stands behind the lead.
        func long(_ i: Int, _ j: Int) -> Double { sums[j] - sums[i] + space * Double(max(0, j - i - 1)) + (i == 0 ? lead : 0) }
        let sums = wide.reduce(into: [0.0]) { $0.append($0.last! + Double($1)) }
        func joined(_ r: Range<Int>) -> String { words[r].joined(separator: " ") }
        /// As they come: where each line ends.
        func plain() -> [Int] {
            var ends: [Int] = [], from = 0
            while from < words.count {
                var to = from
                while to < words.count, long(from, to + 1) <= room { to += 1 }
                if to == from, from > 0 || lead == 0 { to += 1 }
                ends.append(to); from = to
                if ends.count > most { break }
            }
            return ends
        }
        let ends = plain()
        guard ends.count <= most else {
            // The first lines as they come, and in the last one what fits.
            return zip([0] + ends, ends.prefix(most - 1)).map { fit(joined($0 ..< $1), room, face) } + [fit(joined(ends[most - 2] ..< words.count), room, face)]
        }
        guard isShaped, ends.count > 1 else { return zip([0] + ends, ends).map { fit(joined($0 ..< $1), room, face) } }
        // No line more than it takes; a line rather ends where a thought does, and no word stands alone in the last one.
        let n = words.count, k = ends.count
        var cost = [[Double]](repeating: [Double](repeating: .infinity, count: n + 1), count: k + 1), from = [[Int]](repeating: [Int](repeating: 0, count: n + 1), count: k + 1)
        cost[0][0] = 0
        for line in 1 ... k { for j in 0 ... n { for i in stride(from: j, through: 0, by: -1) where cost[line - 1][i] < .infinity && (i < j || line == 1 && lead > 0) {
            let l = long(i, j)
            if l > room { if j - i > 1 { break }; if i > 0 { continue } }
            let rest = room - l
            let c = line == k ? (n - i < 2 ? 1e6 : 0) + pow(max(0, room * 0.35 - l), 2) : rest * rest - (j > 0 && ".,;:".contains(words[j - 1].last!) && l > room * 0.55 ? 3000 : 0)
            if cost[line - 1][i] + c < cost[line][j] { (cost[line][j], from[line][j]) = (cost[line - 1][i] + c, i) }
        } } }
        guard cost[k][n] < .infinity else { return zip([0] + ends, ends).map { fit(joined($0 ..< $1), room, face) } }
        var out: [String] = [], j = n
        for line in stride(from: k, through: 1, by: -1) { out.insert(fit(joined(from[line][j] ..< j), room, face), at: 0); j = from[line][j] }
        return out
    }
}
