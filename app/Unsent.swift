import Foundation
import HubCore

/// Words that the user wrote and did not send, so that a restart of the app loses none: ~/.local/state/autopilot-app/unsent.json, only for the user to
/// read, gone from there as soon as they are sent or taken out. What was meant for a request is not kept, as no request outlives the app.
final class Unsent {
    private struct One: Codable, Equatable { var words: String, at: Date }
    private let path: String
    private var all: [String: One]
    /// Nobody comes back to them after that.
    static let longest = 7 * 86_400.0

    init(home: String, now: Date = Date()) {
        path = home + "/.local/state/autopilot-app/unsent.json"
        let read = (try? Data(contentsOf: URL(fileURLWithPath: path))).flatMap { try? JSONDecoder().decode([String: One].self, from: $0) } ?? [:]
        all = read.filter { now.timeIntervalSince($0.value.at) < Self.longest }
        if all.count < read.count { _ = write(all) }
    }
    var words: [String: String] { all.mapValues(\.words) }

    /// By `Field.draft`.
    private static func lasts(_ draft: String) -> Bool { draft == Field.idea.draft || draft.hasPrefix("reply ") || draft.hasPrefix("about ") }

    /// False: it cannot be written now.
    @discardableResult func keep(_ drafts: [String: String], now: Date = Date()) -> Bool {
        let new = drafts.filter { Self.lasts($0.key) && !$0.value.allSatisfy(\.isWhitespace) }
        guard new != words else { return true }
        let next = Dictionary(uniqueKeysWithValues: new.map { k, w in (k, all[k].flatMap { $0.words == w ? $0 : nil } ?? One(words: w, at: now)) })
        guard write(next) else { return false }
        all = next
        return true
    }
    private func write(_ all: [String: One]) -> Bool {
        guard let data = try? JSONEncoder().encode(all) else { return false }
        return Files.keep(data, at: path)
    }
}
