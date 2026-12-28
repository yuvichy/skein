import AppKit
import IOKit.pwr_mgt

/// What the app in front does with its screen: whether the user watches a film or plays, and wants to hear of nothing.
struct Ahead: Equatable {
    /// It has a whole screen for itself.
    var fills = false
    /// It keeps the display awake, as a video does while it plays, and lets go when it is paused.
    var keepsAwake = false
    var isGame = false
    /// A window for work that fills the screen is no reason to be quiet.
    var wantsQuiet: Bool { fills && (keepsAwake || isGame) }
}

extension Ahead {
    /// None of this needs a permission (tried on Dec 25, 2026 by a program that had none). What cannot be known with public means, and so is
    /// no setting: whether the screen is shared, and whether a Focus is on. macOS tells the one to nobody, and the other only to an app
    /// that asks for access and is signed by a known developer.
    @MainActor static var now: Self {
        guard let app = NSWorkspace.shared.frontmostApplication else { return Self() }
        let screens = NSScreen.screens.map(\.frame.size)
        let fills = NSApp.currentSystemPresentationOptions.contains(.fullScreen) || windows(of: app.processIdentifier).contains { w in screens.contains { w.width >= $0.width && w.height >= $0.height } }
        // The rest makes no difference then.
        guard fills else { return Self() }
        return of((app.processIdentifier, app.bundleIdentifier, app.bundleURL?.path), app.bundleURL.flatMap { Bundle(url: $0)?.infoDictionary } ?? [:], awake: awake)
    }
    /// An app that fills the screen. `awake`: who keeps the display awake.
    static func of(_ app: (pid: pid_t, id: String?, bundle: String?), _ info: [String: Any], awake: [pid_t]) -> Self {
        // There the user works. A terminal calls itself a "Shell" for programs, an editor a tool for developers.
        let kind = info["LSApplicationCategoryType"] as? String, roles = (info["CFBundleDocumentTypes"] as? [[String: Any]] ?? []).map { $0["CFBundleTypeRole"] as? String }
        if app.id == Front.claude || kind == "public.app-category.developer-tools" || roles.contains("Shell") { return Self(fills: true) }
        // Its own process, or a helper whose program lies in the app. What somebody started from it (`caffeinate -d`) says nothing about a film.
        let inside = app.bundle.map { real($0) + "/" }
        return Self(fills: true, keepsAwake: awake.contains { pid in pid == app.pid || inside.map { program(pid).hasPrefix($0) } ?? false }, isGame: isGame(kind))
    }
    private static func program(_ pid: pid_t) -> String {
        var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        return proc_pidpath(pid, &path, UInt32(path.count)) > 0 ? path.withUnsafeBufferPointer { String(cString: $0.baseAddress!) } : ""
    }
    /// Without links, as macOS names a running program.
    private static func real(_ path: String) -> String {
        guard let p = realpath(path, nil) else { return path }
        defer { free(p) }
        return String(cString: p)
    }
    /// "public.app-category.games", "public.app-category.puzzle-games"
    static func isGame(_ kind: String?) -> Bool { kind.map { $0.hasPrefix("public.app-category.") && $0.hasSuffix("games") } ?? false }

    private static func windows(of pid: pid_t) -> [CGSize] {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return all.filter { $0[kCGWindowOwnerPID as String] as? pid_t == pid }.compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0)?.size } }
    }
    /// Who keeps the display awake, or for whom.
    private static var awake: [pid_t] {
        var by: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&by) == kIOReturnSuccess, let all = by?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return [] }
        return awake(all.reduce(into: [:]) { $0[$1.key.int32Value] = $1.value })
    }
    static func awake(_ all: [pid_t: [[String: Any]]]) -> [pid_t] {
        all.flatMap { pid, held in
            held.filter { ["PreventUserIdleDisplaySleep", "NoDisplaySleepAssertion"].contains($0["AssertType"] as? String) }.map { $0["AssertionOnBehalfOfPID"] as? pid_t ?? pid }
        }
    }
}
