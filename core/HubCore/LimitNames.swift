import Foundation

// Taken from agent-hud-native, https://github.com/jazzenchen/agent-hud-native-open, commit dae62fa1b8dcc006a7c00258eb524a057d5ffd2a,
// Sources/AgentHUDCore/Formatting/WindowNames.swift, Apache-2.0 (THIRD-PARTY.md). Changed by us: only the lengths and the
// word of a long name are left, and they are not public.

/// How limits are named: by their length, or by the word that tells what they are for.
enum LimitNames {
    /// A limit's length as the tools' own programs name it: 5 hours, a day, a week, 30 days and 365 days within 5 %, else
    /// whole days, hours or minutes.
    enum Period: Hashable, Sendable {
        case fiveHours, day, week, month, year
        case days(Int), hours(Int), minutes(Int)

        /// nil for a limit without a length, or one shorter than a minute.
        init?(seconds: Double?) {
            guard let seconds, seconds.isFinite, seconds >= 60, seconds < 1e10 else { return nil }
            let minutes = (seconds / 60).rounded()
            func near(_ expected: Double) -> Bool { minutes >= expected * 0.95 && minutes <= expected * 1.05 }
            if near(300) { self = .fiveHours }
            else if near(1440) { self = .day }
            else if near(10080) { self = .week }
            else if near(43200) { self = .month }
            else if near(525_600) { self = .year }
            else if minutes.truncatingRemainder(dividingBy: 1440) == 0 { self = .days(Int(minutes / 1440)) }
            else if minutes.truncatingRemainder(dividingBy: 60) == 0 { self = .hours(Int(minutes / 60)) }
            else { self = .minutes(Int(minutes)) }
        }

        var shortName: String {
            switch self {
            case .fiveHours: "5h"
            case .day: "Daily"
            case .week: "Weekly"
            case .month: "Monthly"
            case .year: "Annual"
            case .days(let count): "\(count)d"
            case .hours(let count): "\(count)h"
            case .minutes(let count): "\(count)m"
            }
        }

        /// The period after a word: a word and "Weekly" would no longer fit.
        var afterWord: String { self == .week ? "7d" : shortName }
    }

    /// The word a long name is known by: without its version numbers and the words GPT, Codex and Claude, the last word left
    /// (GPT-5.3-Codex-Spark: Spark); the name itself when nothing is left.
    static func word(_ name: String) -> String {
        let words = name.split { $0 == " " || $0 == "-" || $0 == "_" }.map(String.init).filter { word in
            !["gpt", "codex", "claude"].contains(word.lowercased())
                && word.range(of: #"^[vV]?[0-9]+(\.[0-9]+)*$"#, options: .regularExpression) == nil
        }
        return words.last ?? name
    }
}
