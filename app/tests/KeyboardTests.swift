import AppKit

/// The button goes down and up again without a move.
extension Machine { mutating func tap(_ key: String?, at now: Double) -> [Effect] { handle(.press(key), at: now) + handle(.click(key), at: now) } }
@MainActor extension Model { func tap(_ key: String?, at now: Double) { send(.press(key), at: now); send(.click(key), at: now) } }

/// A key as the system sends it to the window that has the keyboard.
@MainActor func strike(_ p: NSPanel, _ code: Int, _ s: String = "", _ flags: NSEvent.ModifierFlags = [], isDown: Bool, again: Bool = false) {
    p.sendEvent(NSEvent.keyEvent(with: isDown ? .keyDown : .keyUp, location: .zero, modifierFlags: flags, timestamp: CACurrentMediaTime(), windowNumber: 0, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: again, keyCode: UInt16(code))!)
}

@MainActor let keyboardTests: [Test] = [
    ("the sheet takes the keyboard after two seconds without a key", {
        var k = Keyboard()
        for (s, ok) in [(0.0, false), (1.99, false), (2, true), (500, true)] { same(k.isFree(.init(sinceKey: s), at: 10), ok) }
    }),
    ("a key that is held, and somebody who dictates, count as typing, and so do two seconds after that", {
        for busy in [Keyboard.Signs(sinceKey: 60, isDown: true), .init(sinceKey: 60, listens: true)] {
            var k = Keyboard()
            check(!k.isFree(busy, at: 10) && !k.isFree(busy, at: 100))
            check(!k.isFree(.init(sinceKey: 60), at: 101.9) && k.isFree(.init(sinceKey: 60), at: 102))
        }
    }),
    ("the keyboard stays with the sheet while one of its keys is down", {
        var k = Keyboard()
        k.key(36, isDown: true); k.key(125, isDown: true); k.key(36, isDown: true)
        k.key(36, isDown: false)
        same(k.held, [125])
        k.look { _ in true }; same(k.held, [125])
        k.look { _ in false }; same(k.held, [])          // the system never said that it was let go
        k.key(36, isDown: true); k.lost(); same(k.held, [])
    }),
    ("what the Mac says about keys and microphone can be read", {
        let s = Keyboard.Signs.now
        check(s.sinceKey >= 0 && s.sinceKey.isFinite, "\(s)")
    }),
]
