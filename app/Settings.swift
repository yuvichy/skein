import Foundation
import HubCore

/// The app's own part of `~/.config/autopilot-app/config.json`, the file the core reads its limits from. All keys stand in docs/state.md, "Settings".
/// Read again whenever the state is; a missing or unknown value is as it stands here.
struct Settings: Equatable, Sendable {
    var material = Material.blend
    /// How much is seen through the window of the main page.
    var glass = Sight.start
    var limits = Limits()
    /// Off: nothing comes by itself. Everything stands in the hub all the same.
    var notifies = true
    /// While a video or a game fills the screen, what comes is kept, and told in one line afterwards.
    var isQuietForVideo = true
    static let stays = 10.0
    var stays = Self.stays
    static let awayAfter = 120.0
    var awayAfter = Self.awayAfter
    var allowOnceFirst: [String] = []
    var comes = Comes.everything
    /// The black edge swells a little where the pointer comes near.
    var edgeAnswers = true

    private static func path(_ home: String) -> String { home + "/.config/autopilot-app/config.json" }

    init(home: String) {
        limits = Limits(home: home)
        guard let data = FileManager.default.contents(atPath: Self.path(home)), let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        material = ((all["look"] as? [String: Any])?["material"] as? String).flatMap(Material.init) ?? .blend
        glass = ((all["look"] as? [String: Any])?["glass"] as? String).flatMap(Sight.init) ?? glass
        notifies = Switch.notifies.value(all) ?? notifies
        isQuietForVideo = Switch.quietForVideo.value(all) ?? isQuietForVideo
        edgeAnswers = Switch.edgeAnswers.value(all) ?? edgeAnswers
        allowOnceFirst = all["allowOnceFirst"] as? [String] ?? []
        comes = (all["comes"] as? String).flatMap(Comes.init) ?? comes
        // true and false are numbers, too, for this reader.
        func seconds(_ k: String) -> Double? { ((all["messages"] as? [String: Any])?[k] as? NSNumber).flatMap { CFGetTypeID($0) != CFBooleanGetTypeID() && $0.doubleValue >= 0 ? $0.doubleValue : nil } }
        (stays, awayAfter) = (seconds("staySeconds") ?? stays, seconds("awayAfter") ?? awayAfter)
    }

    /// What the settings page can turn on and off.
    enum Switch: String {
        case notifies = "on", quietForVideo = "quiet_during_video_and_games", edgeAnswers = "edge_answers_pointer"
        /// Where it stands in the file.
        fileprivate var part: String { self == .edgeAnswers ? "look" : "notifications" }
        fileprivate func value(_ all: [String: Any]) -> Bool? { (all[part] as? [String: Any])?[rawValue] as? Bool }
    }
    enum Refusal: Error { case notReadable }
    subscript(s: Switch) -> Bool {
        switch s {
        case .notifies: notifies
        case .quietForVideo: isQuietForVideo
        case .edgeAnswers: edgeAnswers
        }
    }

    /// Changes this one and leaves everything else in the file as it is. A file that cannot be read is not written over.
    static func set(_ s: Switch, _ on: Bool, home: String) throws {
        let file = URL(fileURLWithPath: path(home)).resolvingSymlinksInPath()
        var all: [String: Any] = [:]
        if FileManager.default.fileExists(atPath: file.path) {
            guard let known = try? JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any], known[s.part] == nil || known[s.part] is [String: Any] else { throw Refusal.notReadable }
            all = known
        }
        var part = all[s.part] as? [String: Any] ?? [:]
        part[s.rawValue] = on
        all[s.part] = part
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]).write(to: file, options: .atomic)
    }
}

/// Two numbers of autopilot's own config, only read: how long its countdown is, and how much of the week one idea may use. nil: not known.
struct Limits: Equatable, Sendable {
    var countdown: Int?, share: Int?

    init(countdown: Int? = nil, share: Int? = nil) { (self.countdown, self.share) = (countdown, share) }
    init(home: String) {
        guard let data = FileManager.default.contents(atPath: home + "/.claude/autopilot/config.json"), let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        func whole(_ k: String) -> Int? { (all[k] as? Double).flatMap { $0 >= 0 && $0 < 1e6 ? Int($0.rounded()) : nil } }
        (countdown, share) = (whole("countdown_seconds"), whole("week_percent_per_item"))
    }
}
