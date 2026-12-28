import Foundation

/// The shimmer of the words, as in the Claude app while it works: a soft light runs through the words of the present step, then they rest a good second, and it
/// comes again. Every row at work has it, each at its own moment of the period, and it keeps that moment while the page is open, so nothing jumps.
struct Glimmers {
    private var turns: [String: Int] = [:]

    /// The moment of the period at which the light of this row sets out, always in the past. The golden section keeps any number of rows apart.
    mutating func start(_ row: String) -> Double {
        let n = turns[row] ?? turns.count + 1
        turns[row] = n
        return ((Double(n) * 0.381966).truncatingRemainder(dividingBy: 1) - 1) * Design.Glimmer.period
    }
}
