import Foundation
import HubCore

/// Decides which chats that need the user are news, and remembers it, so that each question comes once. What a chat only tells
/// comes from the core's inbox, which remembers it itself.
struct Herald {
    /// `isBare`: told by the files alone, so what a hook brings for it is no other question.
    private struct Mark { var at: Date, request: String?, isBare: Bool }
    private var known: [String: Mark] = [:]

    /// What stands when the app begins is no news. The strip shows it.
    mutating func know(_ chats: [Chat]) { for c in chats { mark(c) } }

    private mutating func mark(_ c: Chat) {
        guard let at = c.opens.at else { return }
        known[c.id] = Mark(at: max(at, known[c.id]?.at ?? at), request: c.needs?.request ?? known[c.id]?.request, isBare: c.needs?.request == nil)
    }

    /// The chats that are news now. `takes`: it could come now; `skips`: it is on the screen already, or nobody watches it.
    mutating func news(_ chats: [Chat], takes: (Chat) -> Bool, skips: (Chat) -> Bool) -> [String] {
        var out: [String] = []
        // It works on, so that wait is over: what a hook brings now is another question.
        for c in chats where c.state != .needsYou { known[c.id]?.isBare = false }
        for c in chats where c.opens.now && c.state == .needsYou {
            guard let at = c.opens.at else { continue }
            let old = known[c.id]
            if let request = c.needs?.request {
                if old?.request == request { continue }
                // The files told of it first, and it stands there already. What the hook knows more of it fills it in.
                if let old, old.isBare, abs(at.timeIntervalSince(old.at)) < 5 { mark(c); continue }
            }
            // The same prompt, first told by the hook and then by the file, has two times.
            else if let old, at.timeIntervalSince(old.at) < 1.5 { continue }
            if skips(c) { mark(c) } else if takes(c) { mark(c); out.append(c.id) }
        }
        return out
    }
}
