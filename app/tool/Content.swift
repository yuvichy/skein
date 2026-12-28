import Foundation

/// The words of a page as JSON, so that a script can lay the very same content beside a drawing.
enum Content {
    static func json(_ p: Page, strip: StripWords?) -> [String: Any] {
        ["left": p.left.map(item), "right": p.right.map(item), "isOwn": p.isOwn, "came": p.stack?.items.map { ["key": $0.key, "name": $0.name, "text": $0.text] } ?? [], "title": strip?.title ?? "", "state": strip?.words ?? ""]
    }

    private static func item(_ i: Item) -> [String: Any] { ["key": i.key, "parts": i.parts.map(part)] }

    private static func stop(_ s: Stop?) -> Any { s.map { ["key": $0.key, "says": $0.says] } ?? NSNull() as Any }

    private static func part(_ p: Part) -> [String: Any] {
        switch p {
        case let .name(t, note, needs, spins, quiet, s): ["is": "name", "text": t, "note": note ?? "", "needs": needs, "spins": spins, "quiet": quiet, "stop": stop(s)]
        case let .ask(t, leads): ["is": "ask", "text": t, "leads": leads]
        case let .calm(t): ["is": "calm", "text": t]
        case let .text(t, _, most, key, _, _): ["is": "text", "text": t, "most": min(most, 99), "key": key]
        case let .command(t, most): ["is": "command", "text": t, "most": most]
        case let .hint(t): ["is": "hint", "text": t]
        case let .rows(r, _): ["is": "rows", "rows": r.map { ["label": $0.label, "note": $0.note ?? "", "text": $0.text ?? "", "draft": $0.draft ?? NSNull() as Any, "stop": stop($0.stop)] as [String: Any] }]
        case let .write(r): ["is": "write", "label": r.label, "draft": r.draft ?? "", "stop": stop(r.stop)]
        case let .heading(t): ["is": "heading", "text": t]
        case let .meter(x): ["is": "meter", "part": x]
        case let .line(t, note, _, _, _, key, s): ["is": "line", "text": t, "note": note ?? "", "key": key, "stop": stop(s)]
        }
    }
}
