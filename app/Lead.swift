import Foundation
import HubCore
import UniformTypeIdentifiers

/// Where an address that is not Claude's leads. A page opens in the browser. A file opens as Finder would open it, but only one that a chat showed itself, and
/// only if it is something to look at: what could run, or what nobody knows, is only pointed out in Finder.
enum Lead: Equatable {
    case open(URL), reveal(URL)

    /// `shown`: the files that the chats showed (`shown(_:)`). nil: it leads nowhere.
    static func of(_ address: String, shown: Set<String>) -> Lead? {
        guard let url = URL(string: address) else { return nil }
        switch url.scheme?.lowercased() {
        case "https": return url.host()?.isEmpty == false ? .open(url) : nil
        case "file":
            guard url.host() ?? "" == "", shown.contains(url.path) else { return nil }
            // What a link leads to counts, not its own name.
            let file = url.resolvingSymlinksInPath()
            guard let facts = try? file.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isRegularFileKey]) else { return nil }
            if facts.isDirectory == true, facts.isPackage != true, file.pathExtension.isEmpty { return .open(file) }
            return facts.isRegularFile == true && isToLookAt(file.pathExtension) ? .open(file) : .reveal(file)
        default: return nil
        }
    }

    /// Of all chats that the core hands out, also of those that are over.
    static func shown(_ s: HubState) -> Set<String> {
        let open = s.chats.compactMap(\.work).flatMap { w in w.results + w.things.flatMap(\.results) }
        return Set((open + (s.earlier ?? []).flatMap(\.results)).flatMap(\.paths).map { URL(fileURLWithPath: $0).path })
    }
    /// Whether a file that was shown leads nowhere, as it is not there any more. It asks the disk, so not for many on the main thread.
    static func isGone(_ path: String) -> Bool { of(URL(fileURLWithPath: path).absoluteString, shown: [path]) == nil }

    private static let good: [UTType] = [.image, .pdf, .audiovisualContent, .html, .text, .spreadsheet, .presentation, .rtfd] + ["docx", "epub"].compactMap { UTType(filenameExtension: $0) }
    private static let runs: [UTType] = [.script, .executable, .application, .propertyList, .internetLocation, .symbolicLink, .aliasFile]
    /// Of these the system says only that they are text, or nothing.
    private static let bad: Set<String> = ["terminal", "command", "tool", "webloc", "inetloc", "fileloc", "url", "mobileconfig", "plist", "scpt", "applescript", "workflow", "desktop"]
    private static func isToLookAt(_ ending: String) -> Bool {
        guard !bad.contains(ending.lowercased()), let t = UTType(filenameExtension: ending), !runs.contains(where: { t.conforms(to: $0) }) else { return false }
        return good.contains { t.conforms(to: $0) }
    }
}

/// Which of the files that the chats showed are gone. There can be hundreds, and looking at all of them at each reading was a quarter of what the open page
/// cost (sampled on Dec 27, 2026): so each is looked at once when it is first shown, and again when the page opens, after `every`, and at a click that led nowhere.
struct Sights {
    static let every = 30.0
    /// Tests count here.
    var isGone: (String) -> Bool = Lead.isGone
    private var known: [String: Bool] = [:], at = Date.distantPast

    mutating func forget() { at = .distantPast }
    mutating func gone(_ s: HubState, now: Date) -> Set<String> {
        if abs(now.timeIntervalSince(at)) >= Self.every { (known, at) = ([:], now) }
        return Lead.shown(s).filter { p in
            if let g = known[p] { return g }
            let g = isGone(p)
            known[p] = g
            return g
        }
    }
}
