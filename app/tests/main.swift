import AppKit
@testable import HubCore

// Tests of the notch app: places, words, lines, keys, movement and windows, with nothing on the screen.
// `app/build.sh test [part of a name]`; `hub-ui-tests --measure SECONDS` instead says what the app costs,
// `--measure-swell SECONDS` what the edge costs while it answers, and `--measure-speed SECONDS` how long it takes from a hook or a file to the model (`--measure-cost` only what it costs).

nonisolated(unsafe) var checks = 0, failures = 0, current = ""
func check(_ ok: Bool, _ what: @autoclosure () -> String = "", line: Int = #line) {
    checks += 1
    if !ok { failures += 1; print("FAIL \(current), line \(line): \(what())") }
}
func same<T: Equatable>(_ a: T, _ b: T, line: Int = #line) { check(a == b, "\(a) is not \(b)", line: line) }
func near(_ a: Double, _ b: Double, _ by: Double = 0.01, line: Int = #line) { check(abs(a - b) <= by, "\(a) is not \(b)", line: line) }

setvbuf(stdout, nil, _IOLBF, 0)
// Before anything can show: the user works on this screen.
guard HubPanel.staysHidden else { print("FAIL: windows of tests would come to the screen, so none runs"); exit(1) }
/// How many windows of this process the screen shows, as the system counts them.
func windowsOnScreen() -> Int {
    let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return all.filter { $0[kCGWindowOwnerPID as String] as? Int32 == getpid() }.count
}
// What the user types meanwhile is no key of a test.
HotKeys.downs = { 0 }
// A hook that is gone is something to see, not to die of.
signal(SIGPIPE, SIG_IGN)
typealias Test = (String, @MainActor () throws -> Void)
if CommandLine.arguments.dropFirst().first == "--measure" { measure(CommandLine.arguments.dropFirst(2).first.flatMap(Double.init) ?? 60); exit(0) }
if CommandLine.arguments.dropFirst().first == "--measure-swell" { measureSwell(CommandLine.arguments.dropFirst(2).first.flatMap(Double.init) ?? 20); exit(0) }
if CommandLine.arguments.dropFirst().first == "--measure-speed" { measureSpeed(CommandLine.arguments.dropFirst(2).first.flatMap(Double.init) ?? 20); exit(0) }
if CommandLine.arguments.dropFirst().first == "--measure-cost" { measureCost(CommandLine.arguments.dropFirst(2).first.flatMap(Double.init) ?? 20); exit(0) }
if CommandLine.arguments.dropFirst().first == "--hangs" { hang(CommandLine.arguments[2]) }
let only = CommandLine.arguments.dropFirst().first ?? ""
for (name, body) in holdTests + placeTests + askTests + onceTests + answerTests + deskTests + wordTests + layoutTests + machineTests + keyboardTests + arriveTests + plateTests + lookTests + stageTests + cornerTests + watchTests + connectTests + pulseTests + quietTests + overTests + swellTests + ideaTests + pilotTests + windowTests + linesTests + orderTests + sameTests + spreadTests + swarmTests + leftTests + glassTests + centerTests + speedTests where only.isEmpty || name.contains(only) {
    current = name
    do { try body() } catch { check(false, "threw \(error)") }
    if windowsOnScreen() > 0 { print("FAIL \(current): it put \(windowsOnScreen()) windows on the screen"); exit(1) }
}
print(failures == 0 && checks > 0 ? "ok: \(checks) checks" : "\(failures) of \(checks) checks failed")
exit(failures == 0 && checks > 0 ? 0 : 1)
