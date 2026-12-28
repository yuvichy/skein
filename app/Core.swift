import Foundation
import HubCore

typealias HubState = HubCore.State

/// Claude's words without Markdown signs, line by line.
func plain(_ markdown: String) -> [String] { Hub.plain(markdown).components(separatedBy: "\n") }

extension Chat {
    /// Whether words can go to it now: it finished its turn and waits for nothing but the user's next message.
    var listens: Bool { state == .done || state == .idle || state == .needsYou && needs?.kind == .question && needs?.questions.isEmpty == true }
    /// Its last lines ask something. It may be a request to agree, and that a reply from here cannot do.
    var endsAsking: Bool { state == .needsYou || plain(lastMessage?.text ?? "").last { !$0.isEmpty }?.contains("?") == true }
}

extension Idea {
    /// Whether giving it back only has to take the hold away. One that waits for its day then waits for it again; a rough one stays rough.
    var comesBackReady: Bool { state == .next || state == .ready || state == .held && folder != nil }
    /// An idea that the list does not have yet.
    static func new(_ key: String, _ words: String, at: String) -> Idea {
        Idea(id: key, state: .rough, title: words.split(whereSeparator: \.isNewline).first.map(String.init) ?? words, words: [Words(at: at, text: words)])
    }
}

extension HubCore.IdeaList {
    /// The idea with this id, or with the one it got since.
    func idea(_ id: String) -> Idea? { items.first { $0.id == id } ?? renamed[id].flatMap { new in items.first { $0.id == new } } }
}
