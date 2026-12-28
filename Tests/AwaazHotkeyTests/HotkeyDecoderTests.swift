import AwaazCore
import CoreGraphics
import Foundation
import Testing

@testable import AwaazHotkey

@Suite struct HotkeyDecoderTests {
    enum Input: Sendable, CustomStringConvertible {
        case press(TimeInterval)
        case release(TimeInterval)
        case escape
        case key
        // ADR 0004 D52
        case unlock
        // ADR 0004 D53
        case forget
        // ADR 0004 D88
        case endTake

        var description: String {
            switch self {
            case .press(let time): "press@\(time)"
            case .release(let time): "release@\(time)"
            case .escape: "escape"
            case .key: "key"
            case .unlock: "unlock"
            case .forget: "forget"
            case .endTake: "end take"
            }
        }
    }

    static func down(_ time: TimeInterval) -> KeyEdge { .down(at: time, seen: .now) }
    static func up(_ time: TimeInterval) -> KeyEdge { .up(at: time, seen: .now) }

    static func run(_ inputs: [Input], toggles: Bool = false) -> ([HotkeyEvent], HotkeyDecoder) {
        var decoder = HotkeyDecoder(toggles: toggles)
        var events: [HotkeyEvent] = []
        for input in inputs {
            let event: HotkeyEvent? =
                switch input {
                case .press(let time): decoder.decode(down(time))
                case .release(let time): decoder.decode(up(time))
                case .escape: decoder.decode(.escape)
                case .key: decoder.decode(.otherKey)
                case .unlock:
                    {
                        decoder.unlock()
                        return nil
                    }()
                case .forget: decoder.forgetPress()
                case .endTake:
                    {
                        decoder.endTake()
                        return nil
                    }()
                }
            if let event { events.append(event) }
        }
        return (events, decoder)
    }

    struct Gesture: Sendable, CustomTestStringConvertible {
        let name: String
        let inputs: [Input]
        let expected: [HotkeyEvent]
        let endsLocked: Bool

        var testDescription: String { name }
    }

    static let gestures: [Gesture] = [
        Gesture(
            name: "plain hold", inputs: [.press(0), .release(2)], expected: [.down, .up],
            endsLocked: false),
        Gesture(
            name: "single tap", inputs: [.press(0), .release(0.1)], expected: [.down, .up],
            endsLocked: false),
        Gesture(
            name: "double tap locks, the locking release is swallowed",
            inputs: [.press(0), .release(0.1), .press(0.3), .release(0.4)],
            expected: [.down, .up, .lock], endsLocked: true),
        Gesture(
            name: "a long second press still locks at its down",
            inputs: [.press(0), .release(0.2), .press(0.5), .release(4)],
            expected: [.down, .up, .lock], endsLocked: true),
        Gesture(
            name: "triple press locks then stops",
            inputs: [
                .press(0), .release(0.1), .press(0.3), .release(0.4), .press(0.6), .release(0.7),
            ],
            expected: [.down, .up, .lock, .up], endsLocked: false),
        Gesture(
            name: "lock then Escape cancels and ends the lock",
            inputs: [.press(0), .release(0.1), .press(0.3), .release(0.4), .escape],
            expected: [.down, .up, .lock, .escape], endsLocked: false),
        Gesture(
            name: "lock then a press stops, its release swallowed, the next press is a take",
            inputs: [
                .press(0), .release(0.1), .press(0.3), .release(0.4), .press(60), .release(60.1),
                .press(65), .release(67),
            ],
            expected: [.down, .up, .lock, .up, .down, .up], endsLocked: false),
        Gesture(
            name: "a press after the window is a new take",
            inputs: [.press(0), .release(0.1), .press(0.6), .release(2)],
            expected: [.down, .up, .down, .up], endsLocked: false),
        Gesture(
            name: "a hold longer than a tap never locks",
            inputs: [.press(0), .release(0.35), .press(0.4), .release(2)],
            expected: [.down, .up, .down, .up], endsLocked: false),
        Gesture(
            name: "the press that stops a lock is no tap for a new lock",
            inputs: [
                .press(0), .release(0.1), .press(0.3), .release(0.4), .press(10), .release(10.05),
                .press(10.2), .release(12),
            ],
            expected: [.down, .up, .lock, .up, .down, .up], endsLocked: false),
        Gesture(
            name: "Escape counts while held and never between takes",
            inputs: [.escape, .press(1), .escape, .release(2), .escape],
            expected: [.down, .escape, .up], endsLocked: false),
        Gesture(
            name: "a quick press cancelled with Escape is no tap, so the next press holds",
            inputs: [.press(0), .escape, .release(0.2), .press(0.4), .release(2)],
            expected: [.down, .escape, .up, .down, .up], endsLocked: false),
        Gesture(
            name: "other keys while locked never count",
            inputs: [.press(0), .release(0.1), .press(0.3), .release(0.4), .key],
            expected: [.down, .up, .lock], endsLocked: true),
        Gesture(
            name: "another key while held abandons the take, and its release is swallowed",
            inputs: [.press(0), .key, .release(0.1), .press(0.3), .release(1)],
            expected: [.down, .abandon, .down, .up], endsLocked: false),
    ]

    @Test("the lock gesture, as a table of presses and what they report", arguments: gestures)
    func lockGesture(gesture: Gesture) {
        let (events, decoder) = Self.run(gesture.inputs)
        #expect(events == gesture.expected)
        #expect(decoder.isLocked == gesture.endsLocked)
    }

    struct Trace: Sendable, CustomTestStringConvertible {
        let name: String
        var toggles = false
        let inputs: [Input]
        let expected: [HotkeyEvent]
        let endsHeld: Bool
        let endsLocked: Bool
        var watchesEscape: Bool?

        var testDescription: String { name }
    }

    static let traces: [Trace] = [
        Trace(
            name: "a release right at the tap limit is a tap",
            inputs: [.press(0), .release(0.3), .press(0.7)], expected: [.down, .up, .lock],
            endsHeld: true, endsLocked: true),
        Trace(
            name: "a press right at the lock window locks",
            inputs: [.press(0.25), .release(0.5), .press(0.9)], expected: [.down, .up, .lock],
            endsHeld: true, endsLocked: true),
        Trace(
            name: "a press just past the lock window is a take",
            inputs: [.press(0), .release(0.1), .press(0.5000001)], expected: [.down, .up, .down],
            endsHeld: true, endsLocked: false),
        Trace(
            name: "Escape between takes leaves the tap able to lock",
            inputs: [.press(0), .release(0.1), .escape, .press(0.3)],
            expected: [.down, .up, .lock], endsHeld: true, endsLocked: true),
        Trace(
            name: "a key typed between takes leaves the tap able to lock",
            inputs: [.press(0), .release(0.1), .key, .press(0.3)],
            expected: [.down, .up, .lock], endsHeld: true, endsLocked: true),
        Trace(
            name: "a tap after a hold is a tap of its own",
            inputs: [.press(0), .release(2), .press(3), .release(3.05), .press(3.3)],
            expected: [.down, .up, .down, .up, .lock], endsHeld: true, endsLocked: true),
        Trace(
            name: "a press is held until its release", inputs: [.press(0)], expected: [.down],
            endsHeld: true, endsLocked: false),
        Trace(
            name: "a release ends the hold", inputs: [.press(0), .release(5)],
            expected: [.down, .up], endsHeld: false, endsLocked: false),
        Trace(
            name: "Escape during the locking press cancels and swallows its release",
            inputs: [
                .press(0), .release(0.1), .press(0.3), .escape, .release(0.4), .press(0.5),
            ],
            expected: [.down, .up, .lock, .escape, .down], endsHeld: true, endsLocked: false),
        Trace(
            name: "Escape during the press that stops a lock still counts, its release swallowed",
            inputs: [
                .press(0), .release(0.1), .press(0.3), .release(0.4), .press(5), .escape,
                .release(5.2), .press(5.3),
            ],
            expected: [.down, .up, .lock, .up, .escape, .down], endsHeld: true, endsLocked: false),
        Trace(
            name: "Escape during the locking press leaves the key held",
            inputs: [.press(0), .release(0.1), .press(0.3), .escape],
            expected: [.down, .up, .lock, .escape], endsHeld: true, endsLocked: false),
        Trace(
            name: "Escape during the press that stops a lock leaves the key held",
            inputs: [
                .press(0), .release(0.1), .press(0.3), .release(0.4), .press(5), .escape,
            ],
            expected: [.down, .up, .lock, .up, .escape], endsHeld: true, endsLocked: false),
        Trace(
            name: "a press right after Escape ended a lock is a take",
            inputs: [
                .press(0), .release(0.1), .press(0.3), .release(0.4), .escape, .press(1.1),
            ],
            expected: [.down, .up, .lock, .escape, .down], endsHeld: true, endsLocked: false),
        Trace(
            name: "unlock while locked makes the next press a take",
            inputs: [.press(0), .release(0.1), .press(0.3), .release(0.4), .unlock, .press(0.5)],
            expected: [.down, .up, .lock, .down], endsHeld: true, endsLocked: false),
        Trace(
            name: "unlock during the locking press still swallows its release",
            inputs: [.press(0), .release(0.1), .press(0.3), .unlock, .release(0.4), .press(0.5)],
            expected: [.down, .up, .lock, .down], endsHeld: true, endsLocked: false),
        Trace(
            name: "unlock during the locking press leaves it abandonable",
            inputs: [.press(0), .release(0.1), .press(0.3), .unlock, .key, .release(0.4)],
            expected: [.down, .up, .lock, .abandon], endsHeld: false, endsLocked: false),
        Trace(
            name: "unlock with nothing locked leaves the tap able to lock",
            inputs: [.press(0), .release(0.1), .unlock, .press(0.3)],
            expected: [.down, .up, .lock], endsHeld: true, endsLocked: true),
        Trace(
            name: "Escape twice while held reports both and the release still ends the take",
            inputs: [.press(0), .escape, .escape, .release(1)],
            expected: [.down, .escape, .escape, .up], endsHeld: false, endsLocked: false),
        Trace(
            name: "a long hold cancelled with Escape is no tap",
            inputs: [.press(0), .escape, .release(1.1), .press(1.2)],
            expected: [.down, .escape, .up, .down], endsHeld: true, endsLocked: false),
        Trace(
            name: "Escape is watched while held after Escape",
            inputs: [.press(0), .escape], expected: [.down, .escape], endsHeld: true,
            endsLocked: false),
        Trace(
            name: "Escape after an abandon while still held still counts",
            inputs: [.press(0), .key, .escape, .release(0.2)],
            expected: [.down, .abandon, .escape], endsHeld: false, endsLocked: false),
        Trace(
            name: "a key during the locking press abandons and ends the lock",
            inputs: [
                .press(0), .release(0.1), .press(0.3), .key, .release(0.4), .press(0.5),
            ],
            expected: [.down, .up, .lock, .abandon, .down], endsHeld: true, endsLocked: false),
        Trace(
            name: "a key during the press that stops a lock does not abandon",
            inputs: [
                .press(0), .release(0.1), .press(0.3), .release(0.4), .press(5), .key,
                .release(5.2),
            ],
            expected: [.down, .up, .lock, .up], endsHeld: false, endsLocked: false),
        Trace(
            name: "a key after Escape while held does not abandon",
            inputs: [.press(0), .escape, .key, .release(0.3)],
            expected: [.down, .escape, .up], endsHeld: false, endsLocked: false),
        Trace(
            name: "a key while up is nothing", inputs: [.key], expected: [],
            endsHeld: false, endsLocked: false),
        Trace(
            name: "toggling, a tap starts a locked take and the next tap stops it", toggles: true,
            inputs: [.press(0), .release(0.1), .press(1), .release(1.1)], expected: [.lock, .up],
            endsHeld: false, endsLocked: false),
        Trace(
            name: "toggling, Escape during the starting press swallows its release", toggles: true,
            inputs: [.press(0), .escape, .release(0.1), .press(0.2)],
            expected: [.lock, .escape, .lock], endsHeld: true, endsLocked: true),
        Trace(
            name: "toggling, unlock makes the next press lock again", toggles: true,
            inputs: [.press(0), .release(0.1), .unlock, .press(1)], expected: [.lock, .lock],
            endsHeld: true, endsLocked: true),
        Trace(
            name: "toggling, a press right after a stop locks again", toggles: true,
            inputs: [.press(0), .release(0.1), .press(0.2), .release(0.25), .press(0.3)],
            expected: [.lock, .up, .lock], endsHeld: true, endsLocked: true),
        Trace(
            name: "toggling, a key during the starting press abandons", toggles: true,
            inputs: [.press(0), .key, .release(0.1)], expected: [.lock, .abandon],
            endsHeld: false, endsLocked: false),
        Trace(
            name: "a press the tap forgot ends its take, and is no tap for a lock",
            inputs: [.press(0), .forget, .release(0.1), .press(0.2)],
            expected: [.down, .up, .down],
            endsHeld: true, endsLocked: false),
        Trace(
            name: "a locking press the tap forgot keeps its lock for the next press to stop",
            inputs: [.press(0), .release(0.1), .press(0.3), .forget, .press(5)],
            expected: [.down, .up, .lock, .up], endsHeld: true, endsLocked: false),
        Trace(
            name: "a lock outlives a tap that stopped with the key up",
            inputs: [.press(0), .release(0.1), .press(0.3), .release(0.4), .forget],
            expected: [.down, .up, .lock], endsHeld: false, endsLocked: true),
        Trace(
            name: "a spent press the tap forgot leaves the next press a take",
            inputs: [.press(0), .key, .forget, .press(1)], expected: [.down, .abandon, .down],
            endsHeld: true, endsLocked: false),
        Trace(
            name: "after a take ended by itself no key counts while the press is held",
            inputs: [.press(0), .endTake, .escape, .key], expected: [.down], endsHeld: true,
            endsLocked: false, watchesEscape: false),
        Trace(
            name: "after a take ended by itself its release is swallowed, and is no tap",
            inputs: [.press(0), .endTake, .release(0.1), .press(0.2)], expected: [.down, .down],
            endsHeld: true, endsLocked: false),
        Trace(
            name: "after a locked take ended by itself Escape does not count",
            inputs: [
                .press(0), .release(0.1), .press(0.3), .release(0.4), .endTake, .escape,
                .press(5),
            ],
            expected: [.down, .up, .lock, .down], endsHeld: true, endsLocked: false),
        Trace(
            name: "after a take ended by itself during its locking press no key counts",
            inputs: [
                .press(0), .release(0.1), .press(0.3), .endTake, .unlock, .escape, .key,
                .release(0.4), .press(5),
            ],
            expected: [.down, .up, .lock, .down], endsHeld: true, endsLocked: false),
        Trace(
            name: "toggling, after a take ended by itself the next press locks again",
            toggles: true, inputs: [.press(0), .endTake, .key, .release(0.1), .press(1)],
            expected: [.lock, .lock], endsHeld: true, endsLocked: true),
        Trace(
            name: "a press the tap forgot after its take ended by itself is over",
            inputs: [.press(0), .endTake, .forget], expected: [.down], endsHeld: false,
            endsLocked: false),
    ]

    @Test("every way through the gesture, as a table", arguments: traces)
    func pinnedGesture(trace: Trace) {
        let (events, decoder) = Self.run(trace.inputs, toggles: trace.toggles)
        #expect(events == trace.expected)
        #expect(decoder.isHeld == trace.endsHeld)
        #expect(decoder.isLocked == trace.endsLocked)
        #expect(
            decoder.watchesEscape == trace.watchesEscape ?? (trace.endsHeld || trace.endsLocked))
    }

    @Test func escapeIsWatchedWhileHeldOrLocked() {
        var decoder = HotkeyDecoder()
        #expect(!decoder.watchesEscape)
        _ = decoder.decode(Self.down(0))
        #expect(decoder.watchesEscape)
        _ = decoder.decode(Self.up(0.1))
        #expect(!decoder.watchesEscape)
        _ = decoder.decode(Self.down(0.2))
        _ = decoder.decode(Self.up(0.3))
        #expect(decoder.isLocked)
        #expect(!decoder.isHeld)
        #expect(decoder.watchesEscape)
    }

    @Test func unlockLetsTheNextPressStartATake() {
        var (_, decoder) = Self.run([.press(0), .release(0.1), .press(0.3), .release(0.4)])
        #expect(decoder.isLocked)
        decoder.unlock()
        #expect(!decoder.isLocked)
        #expect(!decoder.watchesEscape)
        #expect(decoder.decode(Self.down(600)) == .down)
        decoder.unlock()
        #expect(decoder.isHeld)
    }

    @Test func togglesLocksOnEveryStartingPress() {
        var decoder = HotkeyDecoder(toggles: true)
        #expect(decoder.decode(Self.down(0)) == .lock)
        #expect(decoder.decode(Self.up(0.1)) == nil)
        #expect(decoder.isLocked)
        #expect(decoder.decode(Self.down(5)) == .up)
        #expect(decoder.decode(Self.up(5.1)) == nil)
        #expect(!decoder.isLocked)
        #expect(decoder.decode(Self.down(10)) == .lock)
        #expect(decoder.decode(Self.up(12)) == nil)
        #expect(decoder.decode(.escape) == .escape)
        #expect(decoder.decode(Self.down(20)) == .lock)
    }

    @Test func switchingTogglesKeepsALockedTakeLocked() {
        var (_, decoder) = Self.run([.press(0), .release(0.1), .press(0.3), .release(0.4)])
        #expect(decoder.isLocked)
        decoder.toggles = true
        #expect(decoder.isLocked)
        #expect(decoder.watchesEscape)
        #expect(decoder.decode(Self.down(5)) == .up)
        decoder.toggles = false
        #expect(decoder.decode(Self.up(5.1)) == nil)
        #expect(decoder.decode(Self.down(10)) == .down)
    }

    @Test func aPressWhileHeldAndAReleaseWhileUpChangeNothing() {
        var decoder = HotkeyDecoder()
        #expect(decoder.decode(Self.up(0)) == nil)
        #expect(decoder.decode(Self.down(1)) == .down)
        #expect(decoder.decode(Self.down(2)) == nil)
        #expect(decoder.isHeld)
    }

    @Test func theGestureTimesAreTheOnesInTheBrief() {
        #expect(HotkeyDecoder.tapLimit == 0.3)
        #expect(HotkeyDecoder.lockWindow == 0.4)
    }

    @Test func anotherKeyWhileTheModifiersAreHeldAbandonsTheTake() {
        var command = HotkeyDecoder()
        #expect(command.decode(Self.down(0)) == .down)
        #expect(command.decode(.otherKey) == .abandon)
        #expect(command.decode(.otherKey) == nil)
        #expect(command.decode(Self.up(0.2)) == nil)
        #expect(!command.isHeld && !command.isLocked && !command.watchesEscape)
    }

    @Test func anotherKeyAbandonsATapToToggleLockToo() {
        var fn = HotkeyDecoder(toggles: true)
        #expect(fn.decode(Self.down(0)) == .lock)
        #expect(fn.decode(.otherKey) == .abandon)
        #expect(fn.decode(Self.up(0.2)) == nil)
        #expect(!fn.isLocked)
        #expect(fn.decode(Self.down(1)) == .lock)
    }

    @Test func keysTypedDuringALockedTakeOrAfterAStopDoNotAbandon() {
        var fn = HotkeyDecoder(toggles: true)
        _ = fn.decode(Self.down(0))
        _ = fn.decode(Self.up(0.1))
        #expect(fn.decode(.otherKey) == nil)
        #expect(fn.decode(Self.down(2)) == .up)
        #expect(fn.decode(.otherKey) == nil)
    }

    // ADR 0004 D54
    @Test func aKeyComboLocksWithADoubleTapAndEscapeCancels() {
        var reader = KeyEdgeReader(
            hotkey: .keyCombo(keyCode: 49, key: "Space", modifiers: [.option]))
        var combo = HotkeyDecoder()
        let key = { (isDown: Bool, time: TimeInterval) in
            reader.comboKey(isDown: isDown, at: time, seen: .now).flatMap { combo.decode($0) }
        }
        #expect(key(true, 0) == .down)
        #expect(key(false, 0.1) == .up)
        #expect(key(true, 0.3) == .lock)
        #expect(key(false, 0.4) == nil)
        reader.watch(combo.watchesEscape, read: reader.sent)
        let escape = reader.edge(keyCode: 53, flags: [], type: .keyDown, at: 3, seen: .now)
        #expect(escape.flatMap { combo.decode($0) } == .escape)
        #expect(!combo.isLocked)
    }
}
