import Foundation
import HubCore

// Runs every test on a scratch home folder with invented data. `hub-tests PATH-TO-hub [NAME]`.
// XCTest is not part of the Command Line Tools, so this is the whole test runner.
nonisolated(unsafe) var failures = 0, checks = 0, current = ""
let tool = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ""

func check(_ ok: Bool, _ what: @autoclosure () -> String = "", line: Int = #line) {
    checks += 1
    if !ok { failures += 1; print("FAILED \(current), line \(line): \(what())") }
}

func equal<T: Equatable>(_ a: T, _ b: T, line: Int = #line) { check(a == b, "\(a) is not \(b)", line: line) }

/// A home folder that is gone after the test.
final class Home: Sendable {
    let path: String
    init() {
        path = (NSTemporaryDirectory() as NSString).appendingPathComponent("hub-test-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(atPath: path) }

    func write(_ name: String, _ text: String) { write(name, Data(text.utf8)) }
    func write(_ name: String, _ data: Data) {
        let p = path + "/" + name
        try! FileManager.default.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try! data.write(to: URL(fileURLWithPath: p))
    }
    func write(_ name: String, json: Any) { write(name, try! JSONSerialization.data(withJSONObject: json, options: [.sortedKeys, .withoutEscapingSlashes])) }
    func read(_ name: String) -> String? { FileManager.default.contents(atPath: path + "/" + name).map { String(decoding: $0, as: UTF8.self) } }
    func files(_ name: String) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: path + "/" + name)) ?? []).sorted() }
}

extension Home {
    /// Its name without links, as git and Claude Code write it.
    var real: String { let r = realpath(path, nil)!; defer { free(r) }; return String(cString: r) }

    func age(_ name: String, _ seconds: Double) { try! FileManager.default.setAttributes([.modificationDate: Date() - seconds], ofItemAtPath: path + "/" + name) }

    /// As if what the journal holds had happened so much earlier.
    func past(_ journal: String, _ seconds: Double) {
        write(journal, read(journal)!.split(separator: "\n").map { l -> String in
            guard var j = try? JSONSerialization.jsonObject(with: Data(l.utf8)) as? [String: Any], let at = ISO8601DateFormatter().date(from: j["at"] as? String ?? "") else { return l + "\n" }
            j["at"] = ISO8601DateFormatter().string(from: at - seconds)
            return String(decoding: try! JSONSerialization.data(withJSONObject: j, options: .withoutEscapingSlashes), as: UTF8.self) + "\n"
        }.joined())
    }

    /// What autopilot writes when it looks at its list. It is off all the same.
    func looked(next: String? = nil, waits: [String: String] = [:], _ seconds: Double = 0, _ more: [String: Any] = [:]) {
        write(".claude/autopilot/state.json", json: ["enabled": false, "last_tick": Date().timeIntervalSince1970 - seconds, "next": next ?? NSNull(), "waits": waits].merging(more) { $1 })
    }
}

/// Runs a program and returns (exit code, output, errors).
@discardableResult
func run(_ arguments: [String], _ program: String = tool) -> (Int32, String, String) {
    let p = Process(), out = Pipe(), err = Pipe()
    p.executableURL = URL(fileURLWithPath: program)
    p.arguments = arguments
    (p.standardOutput, p.standardError) = (out, err)
    try! p.run()
    let o = out.fileHandleForReading.readDataToEndOfFile(), e = err.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: o, as: UTF8.self), String(decoding: e, as: UTF8.self))
}

setvbuf(stdout, nil, _IOLBF, 0)  // so that nothing is lost if a test crashes

// The chats of the tests live in this process, so it has to be older than what they do.
Thread.sleep(forTimeInterval: 1)

typealias Test = (String, @Sendable () throws -> Void)
let only = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : ""
for (name, body) in agentTests + autopilotTests + queueTests + journalTests + cleanerTests + engineTests + chatTests + accountTests + stateTests + inboxTests + historyTests + otherTests where only.isEmpty || name.contains(only) {
    current = name
    let begin = Date()
    defer { if ProcessInfo.processInfo.environment["TIMES"] != nil { print("\(Int(Date().timeIntervalSince(begin) * 1000)) ms \(name)") } }
    do { try body() } catch { check(false, "threw \(error)") }
}
print(failures == 0 && checks > 0 ? "ok: \(checks) checks" : "\(failures) of \(checks) checks failed")
exit(failures == 0 && checks > 0 ? 0 : 1)
