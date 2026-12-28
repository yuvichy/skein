import Foundation

/// Addresses that the Claude app opens. Nothing here leads to Terminal.
public enum Links {
    private static let host = Pattern(#"\Alocal_[A-Za-z0-9-]{1,64}\z"#)

    /// Bring the app to the front with exactly this chat, the one to try first at the front. Only chats of the app have a host
    /// session id. Both are undocumented, so check them again after an update of the app. The first is the app's own (as in
    /// CodeIsland, see THIRD-PARTY.md) and **not tried** here. The second worked with version 20.3155.1 on Dec 25, 2026; CodeIsland
    /// says that 18.19841 only came to the front with it.
    public static func chat(hostSessionId id: String) -> [String] {
        host.matches(id) ? ["claude://claude.ai/epitaxy/" + id, "claude://code/continue?session=" + id] : []
    }

    private static let session = Pattern(#"\A(?:session|cse)_[A-Za-z0-9_-]{6,120}\z"#), printed = Pattern(#"((?:session|cse)_)[A-Za-z0-9_-]{6,120}"#)

    /// The same for every other chat, also one in the background: by the id under which claude.ai knows it. Its own copy of the chat if the app has one,
    /// else its view of the running one. **Not tried**: read in the code of version 20.3155.1 on Dec 27, 2026. Who has the id may find the chat, so it is
    /// never printed nor logged (`hidden`).
    public static func chat(bridgeSessionId id: String) -> String? { session.matches(id) ? "claude://code/" + id : nil }
    static func hidden(in text: String) -> String { printed.replace(in: text, with: "$1…") }

    /// Brings a chat that has no host session, such as one of the Terminal, into the app. **Not tried**: only read in the
    /// app's code. What happens to the chat where it runs now is not known.
    public static func resume(_ id: String) -> String? { UUID(uuidString: id) == nil ? nil : "claude://resume?session=" + id }

    /// A new chat with the text filled in; the user still presses send.
    public static func newChat(text: String, folder: String? = nil) -> String {
        "claude://code/new?q=" + escape(text) + (folder.map { "&folder=" + escape($0) } ?? "")
    }

    /// Everything but letters, digits and `-._~` is escaped, so that no `&`, `+`, `#` or line break is lost.
    static func escape(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.utf8.count * 2)
        for b in s.utf8 {
            switch b {
            case 48...57, 65...90, 97...122, 45, 46, 95, 126: out.unicodeScalars.append(Unicode.Scalar(b))
            default:
                out += b < 16 ? "%0" : "%"
                out += String(b, radix: 16, uppercase: true)
            }
        }
        return out
    }
}
