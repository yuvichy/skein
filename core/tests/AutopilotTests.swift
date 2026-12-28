import Foundation
import HubCore

private let stateFile = ".claude/autopilot/state.json"

let autopilotTests: [Test] = [
    ("autopilot is off without a state", {
        let h = Home()
        let s = Hub(home: h.path).read()
        equal(s.autopilot.enabled, false)
        equal(s.autopilot.worksOn, nil)
        equal(h.files(".claude"), [])
    }),
    ("autopilot is off with an empty state", {
        for empty in ["", "{}", "\n"] {
            let h = Home()
            h.write(stateFile, empty)
            let s = Hub(home: h.path).read()
            equal(s.autopilot.enabled, false)
            check(s.problems.contains { $0.source == "autopilot" }, "it has to be said for \(empty.debugDescription)")
            equal(h.read(stateFile), empty)
        }
    }),
    ("autopilot is off with a broken state", {
        for broken in [#"{"enabled": true, "sta"#, #"[{"enabled": true}]"#, "enabled: true", "\u{0}\u{1}"] {
            let h = Home()
            h.write(stateFile, broken)
            let s = Hub(home: h.path).read()
            equal(s.autopilot.enabled, false)
            equal(s.autopilot.status, nil)
            check(s.problems.contains { $0.source == "autopilot" }, "it has to be said for \(broken)")
            equal(h.read(stateFile), broken)
        }
    }),
    ("autopilot is on only if its state says exactly that", {
        for (value, on) in [("true", true), ("false", false), ("null", false), ("1", false), ("\"true\"", false)] {
            let h = Home()
            h.write(stateFile, "{\"enabled\": \(value), \"status\": \"idle\"}")
            equal(Hub(home: h.path).read().autopilot.enabled, on)
        }
        let h = Home()
        h.write(stateFile, #"{"status": "working"}"#)
        equal(Hub(home: h.path).read().autopilot.enabled, false)
    }),
    ("no change to the ideas touches autopilot's state", {
        let h = Home()
        h.write(".claude/autopilot/queue.md", "- [ ] One @/tmp\n- [ ] Two @/tmp\n")
        let w = QueueWriter(home: h.path), ids = Hub(home: h.path).read().ideas.items.map(\.id)
        try w.move(ids[1], to: .first)
        try w.say("more", about: ids[0])
        try w.mark(try w.add("a new one"), as: .ready, folder: "/tmp")
        check(!h.files(".claude/autopilot").contains("state.json"), "a state appeared")
        h.write(stateFile, #"{"enabled": false}"#)
        try w.move(ids[1], to: .last)
        _ = Hub(home: h.path).read()
        equal(h.read(stateFile), #"{"enabled": false}"#)
    }),
]
