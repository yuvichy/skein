import Foundation
import HubCore

// The data core as a program, for the interface to be built on, for scripts and for tests.
let usage = """
hub --json  [--day 2026-12-25] [--home DIR]      print the whole state once (docs/state.md)
hub --watch [--home DIR]                         one line of JSON now, and another when something changed
             --real                              they show private words, so without --home they want this
             --addresses                         with the e-mail addresses of the accounts
             --put-back                          with --home: puts back, once, what another program took out of the list
hub link TEXT [FOLDER]                           the address of a new chat in the Claude app

Changes to the list of ideas need --home, so that no test ever hits the real one by accident:
hub move ID first|last|before ID|after ID --home DIR [--revision R]
hub mark ID ready|rough|held [--folder DIR]      --home DIR [--revision R]
hub reword ID TITLE TEXT                         --home DIR [--revision R]   prints the new ID
hub say  ID WORDS                                --home DIR [--revision R]
hub add  WORDS [--title T] [--text T] [--folder DIR] --home DIR
hub back [N]                                     --home DIR   put back what is missing, or number N once more
hub drop N                                       --home DIR   number N is not wanted back
Exit codes: 2 wrong use, 3 refused and nothing written, 4 the words are kept and go in later: do not ask again.
"""

func fail(_ text: String, _ code: Int32) -> Never {
    FileHandle.standardError.write(Data((text + "\n").utf8))
    exit(code)
}

var words: [String] = [], options: [String: String] = [:]
var rest = CommandLine.arguments.dropFirst()
while let a = rest.popFirst() {
    if a == "--" { words += rest; break }
    guard a.hasPrefix("--") else { words.append(a); continue }
    if ["--json", "--watch", "--help", "--put-back", "--addresses", "--real"].contains(a) { options[a] = ""; continue }
    guard ["--day", "--home", "--revision", "--folder", "--title", "--text"].contains(a), let value = rest.popFirst() else { fail(usage, 2) }
    options[a] = value
}

func write(_ data: Data) {
    var data = data
    data.append(10)
    // The reader is gone: nothing left to do.
    do { try FileHandle.standardOutput.write(contentsOf: data) } catch { exit(0) }
}
signal(SIGPIPE, SIG_IGN)

if options["--help"] != nil { print(usage); exit(0) }
if let day = options["--day"], day.range(of: #"^\d{4}-\d\d-\d\d$"#, options: .regularExpression) == nil { fail("--day needs a day such as 2026-12-25", 2) }
let home = options["--home"] ?? NSHomeDirectory()

if let command = words.first {
    if command == "link", words.count == 2 || words.count == 3 { print(Links.newChat(text: words[1], folder: words.count == 3 ? words[2] : nil)); exit(0) }
    guard options["--home"] != nil else { fail(usage, 2) }
    let writer = QueueWriter(home: home), revision = options["--revision"]
    do {
        switch (command, words.count) {
        case ("move", 3) where words[2] == "first": try writer.move(words[1], to: .first, revision: revision)
        case ("move", 3) where words[2] == "last": try writer.move(words[1], to: .last, revision: revision)
        case ("move", 4) where words[2] == "before": try writer.move(words[1], to: .before(words[3]), revision: revision)
        case ("move", 4) where words[2] == "after": try writer.move(words[1], to: .after(words[3]), revision: revision)
        case ("mark", 3):
            guard let state = Idea.Status(rawValue: words[2]) else { fail(usage, 2) }
            try writer.mark(words[1], as: state, folder: options["--folder"], revision: revision)
        case ("reword", 4): print(try writer.reword(words[1], title: words[2], text: words[3], revision: revision))
        case ("say", 3): try writer.say(words[2], about: words[1], revision: revision)
        case ("add", 2): print(try writer.add(words[1], title: options["--title"], text: options["--text"], folder: options["--folder"]))
        case ("back", 1): print(try writer.putBack())
        case ("back", 2), ("drop", 2):
            guard let n = Int(words[1]) else { fail(usage, 2) }
            if command == "back" { print(try writer.putBack(again: n)) } else { try writer.letGo(n) }
        default: fail(usage, 2)
        }
    } catch { if case .kept? = error as? QueueWriter.Refusal { fail("\(error)", 4) }; fail("\(error)", 3) }
    exit(0)
}

if options["--put-back"] != nil, options["--home"] == nil { fail(usage, 2) }
// HOME says nothing here: a test that sets only that would print what the user's own chats say.
if options["--json"] ?? options["--watch"] != nil, options["--home"] == nil, options["--real"] == nil { fail("this prints private words of your own chats: add --real, or --home DIR for another home", 2) }
let hub = Hub(home: home, putsBack: options["--put-back"] != nil)
hub.waitsForEarlier = true
if options["--json"] != nil {
    hub.isOpen = true
    write(hub.read(day: options["--day"]).json(pretty: true, addresses: options["--addresses"] != nil))
} else if options["--watch"] != nil {
    // Looking at a few dozen files once a second costs less than following every write in ~/.claude,
    // most of which are no news. Every ten seconds everything is read: a chat may have died silently.
    var last: State?, read = Date.distantPast
    while true {
        let changed = hub.hasChanged()
        if changed || Date().timeIntervalSince(read) >= 10 {
            read = Date()
            let state = autoreleasepool { hub.read(now: read) }
            if !state.same(as: last) { write(state.json(addresses: options["--addresses"] != nil)); last = state }
        }
        Thread.sleep(forTimeInterval: 1)
        // Whoever started it is gone.
        if getppid() == 1 { exit(0) }
    }
} else { fail(usage, 2) }
