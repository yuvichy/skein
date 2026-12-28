import CoreAudio
import CoreGraphics

/// When the sheet may take the keyboard from the app in front, and when it may give it back: never while
/// the user types. Pure: what the Mac says goes in, with the time.
struct Keyboard: Equatable {
    struct Signs: Equatable {
        /// Since the last key went down anywhere, whichever it was.
        var sinceKey = Double.infinity
        /// Since one was let go, or Shift or its like went down or up. It counts only as long as the keyboard is not taken.
        var sinceUp = Double.infinity
        /// Some key is down now.
        var isDown = false
        /// Some app listens to the microphone: the user may be dictating.
        var listens = false
    }
    private var busyAt: Double?
    /// The sheet's own keys that are still down. The keyboard stays with the sheet until they are let go, also when that is gone.
    private(set) var held: Set<Int> = []

    mutating func isFree(_ s: Signs, at now: Double) -> Bool {
        if s.isDown || s.listens { busy(at: now) }
        return wait(s, at: now) <= 0
    }
    /// How long until it is free, if nobody types until then: nobody has to look before that.
    func wait(_ s: Signs, at now: Double) -> Double { Design.Time.pause - min(s.sinceKey, s.sinceUp, busyAt.map { now - $0 } ?? .infinity) }
    mutating func busy(at now: Double) { busyAt = now }
    mutating func key(_ code: Int, isDown: Bool) { if isDown { held.insert(code) } else { held.remove(code) } }
    /// In case the system never said that one was let go.
    mutating func look(_ isDown: (Int) -> Bool) { held = held.filter(isDown) }
    mutating func lost() { held = [] }
}

extension Keyboard.Signs {
    /// None of these calls needs a permission (tried on Dec 25, 2026 by a program that had none). They say when, never what. What is
    /// not known: a dictation by a tool that has the microphone open only in a way of its own, and the moment between its end and the words
    /// that it puts in. A call uses the microphone, too, so during one the sheet takes no keys by itself.
    static var now: Self {
        func since(_ e: CGEventType) -> Double { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: e) }
        // Caps lock stays "down" while it is on. The microphone tells by itself (`Microphone`): to ask for it takes half a millisecond, all of this a hundredth.
        return Self(sinceKey: since(.keyDown), sinceUp: min(since(.keyUp), since(.flagsChanged)), isDown: (0 ..< 127).contains { $0 != 57 && isDown($0) })
    }
    /// Return or Enter is down on the keyboard itself, and no other key and no modifier with it. Asked of the hardware, so no program can hold it.
    static var held: Machine.Held {
        let down = (0 ..< 127).filter { $0 != 57 && CGEventSource.keyState(.hidSystemState, key: CGKeyCode($0)) }
        guard CGEventSource.flagsState(.hidSystemState).isDisjoint(with: [.maskCommand, .maskControl, .maskAlternate, .maskShift]) else { return .other }
        return down.isEmpty ? .up : down == [36] || down == [76] ? .alone : .other
    }
    static func isDown(_ code: Int) -> Bool { CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(code)) }

    static var microphoneRuns: Bool { Microphone.device.flatMap { Microphone.read($0, kAudioDevicePropertyDeviceIsRunningSomewhere) } == 1 }
}

/// Says when some app begins or ends to listen, so that nobody has to ask again and again.
@MainActor final class Microphone {
    private(set) var runs = false
    private let tell: () -> Void
    private var at: AudioObjectID?, heard: AudioObjectPropertyListenerBlock?

    init(_ tell: @escaping () -> Void) {
        self.tell = tell
        var place = Self.place(kAudioHardwarePropertyDefaultInputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &place, .main) { [weak self] _, _ in MainActor.assumeIsolated { self?.follow() } }
        follow()
    }
    /// Another microphone may be the chosen one now.
    private func follow() {
        var place = Self.place(kAudioDevicePropertyDeviceIsRunningSomewhere)
        if let at, let heard { AudioObjectRemovePropertyListenerBlock(at, &place, .main, heard) }
        (at, heard) = (Self.device, { [weak self] _, _ in MainActor.assumeIsolated { self?.look() } })
        if let at, let heard { AudioObjectAddPropertyListenerBlock(at, &place, .main, heard) }
        look()
    }
    private func look() {
        let new = Keyboard.Signs.microphoneRuns
        if new != runs { runs = new; tell() }
    }

    nonisolated static var device: AudioObjectID? { read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice) }
    private nonisolated static func place(_ what: AudioObjectPropertySelector) -> AudioObjectPropertyAddress { .init(mSelector: what, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain) }
    nonisolated static func read(_ object: AudioObjectID, _ what: AudioObjectPropertySelector) -> UInt32? {
        var place = place(what), value: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &place, 0, nil, &size, &value) == noErr ? value : nil
    }
}
