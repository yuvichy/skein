import AppKit
import Carbon.HIToolbox

/// Keys that reach the app while another one stays in front, whoever has the keyboard. The system hands them over by itself, so no
/// permission is needed: one shortcut always, Down alone while the strip offers something, and Return alone for what came. Apple's header
/// (CarbonEvents.h) allows a key without a modifier and tells its end, too (`kEventHotKeyReleased`). All other keys come through the panel once that
/// has the keyboard (Keyboard.swift).
@MainActor final class HotKeys {
    enum Pressed: Int { case shortcut, down, enter }
    /// Control, Option and Down open the sheet from anywhere, and close it.
    private static let codes = [Pressed.shortcut: (kVK_DownArrow, controlKey | optionKey), .down: (kVK_DownArrow, 0), .enter: (kVK_Return, 0)]
    private static let sign = OSType(0x4E48_5542)  // NHUB

    private let tell: (Pressed, _ isDown: Bool, _ ago: Double) -> Void
    private var taken: [Pressed: EventHotKeyRef?] = [:]
    private nonisolated(unsafe) var handler: EventHandlerRef?
    private var wants: Set<Pressed> = [], held: Set<Pressed> = []
    private var later: Timer?
    /// Off in tests, so that they take no key from anyone.
    private let isReal: Bool

    /// Since a key went down last, on the keyboard or sent by another program. The event of a hot key does not say it: its time is that of its handing over.
    /// Measured on Dec 26, 2026 with a key that waited 1.4 s: 0.0001 by the event, 1.40 by this. What another program sends, as dictation
    /// does, `hidSystemState` does not count, and a fresh Return would seem old there.
    static var sinceKey: () -> Double = { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) }
    /// How many keys went down so far, anywhere; repeats do not count. Whether another one followed only this says: `sinceKey` is then the age of that one.
    /// Measured on the same day: 1 more when a hot key arrives by itself, 2 when another key followed it while the app was busy.
    static var downs: () -> UInt32 = { CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown) }

    init(isReal: Bool = true, _ tell: @escaping (Pressed, _ isDown: Bool, _ ago: Double) -> Void) {
        (self.isReal, self.tell) = (isReal, tell)
        var kinds = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                     EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        InstallEventHandler(GetApplicationEventTarget(), { _, event, me in
            var id = EventHotKeyID()
            guard let event, let me, GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr else { return OSStatus(eventNotHandledErr) }
            let isDown = GetEventKind(event) == UInt32(kEventHotKeyPressed), n = Int(id.id), ago = isDown ? MainActor.assumeIsolated { HotKeys.sinceKey() } : 0
            let keys = Unmanaged<HotKeys>.fromOpaque(me).takeUnretainedValue()
            MainActor.assumeIsolated { keys.came(n, isDown, ago) }
            return noErr
        }, 2, &kinds, Unmanaged.passUnretained(self).toOpaque(), &handler)
        register(.shortcut)
    }

    deinit { if let handler { RemoveEventHandler(handler) } }

    private func came(_ n: Int, _ isDown: Bool, _ ago: Double) {
        guard let k = Pressed(rawValue: n) else { return }
        if isDown { held.insert(k) } else { held.remove(k) }
        tell(k, isDown, ago)
        give()
    }

    /// Takes these besides the shortcut, and gives the others back.
    func take(_ new: Set<Pressed>) {
        guard new != wants else { return }
        wants = new
        for k in new where taken[k] == nil { register(k) }
        give()
    }

    /// A key that is still down stays here until it is let go. Its repeats would else go on in the app in front.
    private func give() {
        later?.invalidate()
        later = nil
        for (k, ref) in taken where k != .shortcut && !wants.contains(k) && !held.contains(k) {
            if let ref { UnregisterEventHotKey(ref) }
            taken[k] = nil
        }
        guard isReal, taken.keys.contains(where: { $0 != .shortcut && !wants.contains($0) }) else { return }
        // In case the system never says that it was let go.
        let t = Timer(timeInterval: 0.1, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { guard let self else { return }; self.held = self.held.filter { Keyboard.Signs.isDown(Self.codes[$0]!.0) }; self.give() }
        }
        RunLoop.main.add(t, forMode: .common)
        later = t
    }

    private func register(_ k: Pressed) {
        var ref: EventHotKeyRef?
        if isReal { RegisterEventHotKey(UInt32(Self.codes[k]!.0), UInt32(Self.codes[k]!.1), EventHotKeyID(signature: Self.sign, id: UInt32(k.rawValue)), GetApplicationEventTarget(), 0, &ref) }
        taken.updateValue(ref, forKey: k)
    }

    // MARK: for tests

    var count: Int { taken.count }
    /// The event as the system sends it: it bears the time at which it is handed over. That the key went down `ago` seconds before only `sinceKey` knows.
    static func send(_ k: Pressed, isDown: Bool, ago: Double = 0, isCounted: Bool = true) {
        let at = GetCurrentEventTime() - ago
        if isDown { sinceKey = { GetCurrentEventTime() - at }; if isCounted { another() } }
        var event: EventRef?, id = EventHotKeyID(signature: sign, id: UInt32(k.rawValue))
        CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(isDown ? kEventHotKeyPressed : kEventHotKeyReleased), GetCurrentEventTime(), 0, &event)
        SetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &id)
        SendEventToEventTarget(event, GetApplicationEventTarget())
    }
    /// For tests: a key went down, here or in any other app.
    static func another() { let n = downs() &+ 1; downs = { n } }
}
