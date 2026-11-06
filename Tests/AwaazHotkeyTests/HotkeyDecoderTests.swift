import AwaazCore
import CoreGraphics
import Foundation
import Testing

@testable import AwaazHotkey

@Suite struct HotkeyDecoderTests {
    /// One keyboard event for an Fn decoder, at a time in seconds.
    enum Input: Sendable, CustomStringConvertible {
        case press(TimeInterval)
        case release(TimeInterval)
        case escape(TimeInterval)
        case key(Int64, TimeInterval)
        /// The app ends the lock itself, as it does at the time limit or on a failure.
        case unlock

        var description: String {
            switch self {
            case .press(let time): "press@\(time)"
            case .release(let time): "release@\(time)"
            case .escape(let time): "escape@\(time)"
            case .key(let code, let time): "key\(code)@\(time)"
            case .unlock: "unlock"
            }
        }
    }

    /// Feeds `inputs` to a fresh Fn decoder and returns what it reported, plus the decoder.
    static func run(_ inputs: [Input], toggles: Bool = false) -> ([HotkeyEvent], HotkeyDecoder) {
        var decoder = HotkeyDecoder(hotkey: .fnGlobe, toggles: toggles)
        var events: [HotkeyEvent] = []
        for input in inputs {
            let event: HotkeyEvent? =
                switch input {
                case .press(let time):
                    decoder.decode(
                        keyCode: 63, flags: [.maskSecondaryFn], type: .flagsChanged, at: time)
                case .release(let time):
                    decoder.decode(keyCode: 63, flags: [], type: .flagsChanged, at: time)
                case .escape(let time):
                    decoder.decode(keyCode: 53, flags: [], type: .keyDown, at: time)
                case .key(let code, let time):
                    decoder.decode(keyCode: code, flags: [], type: .keyDown, at: time)
                case .unlock:
                    {
                        decoder.unlock()
                        return nil
                    }()
                }
            if let event { events.append(event) }
        }
        return (events, decoder)
    }

    /// One row of the lock gesture table.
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
            inputs: [.press(0), .release(0.1), .press(0.3), .release(0.4), .escape(30)],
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
            inputs: [.escape(0), .press(1), .escape(1.5), .release(2), .escape(3)],
            expected: [.down, .escape, .up], endsLocked: false),
        Gesture(
            name: "a quick press cancelled with Escape is no tap, so the next press holds",
            inputs: [.press(0), .escape(0.1), .release(0.2), .press(0.4), .release(2)],
            expected: [.down, .escape, .up, .down, .up], endsLocked: false),
        Gesture(
            name: "other keys while locked never count",
            inputs: [.press(0), .release(0.1), .press(0.3), .release(0.4), .key(49, 1)],
            expected: [.down, .up, .lock], endsLocked: true),
        Gesture(
            name: "another key while held abandons the take, and its release is swallowed",
            inputs: [.press(0), .key(9, 0.05), .release(0.1), .press(0.3), .release(1)],
            expected: [.down, .abandon, .down, .up], endsLocked: false),
    ]

    @Test("the lock gesture, as a table of presses and what they report", arguments: gestures)
    func lockGesture(gesture: Gesture) {
        let (events, decoder) = Self.run(gesture.inputs)
        #expect(events == gesture.expected)
        #expect(decoder.isLocked == gesture.endsLocked)
    }

    /// One row of the table that pins every way through the gesture: what each sequence
    /// reports, and whether the key ends held and the take locked.
    struct Trace: Sendable, CustomTestStringConvertible {
        let name: String
        var toggles = false
        let inputs: [Input]
        let expected: [HotkeyEvent]
        let endsHeld: Bool
        let endsLocked: Bool

        var testDescription: String { name }
    }

    static let traces: [Trace] = [
        // Tap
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
            inputs: [.press(0), .release(0.1), .escape(0.2), .press(0.3)],
            expected: [.down, .up, .lock], endsHeld: true, endsLocked: true),
        Trace(
            name: "a key typed between takes leaves the tap able to lock",
            inputs: [.press(0), .release(0.1), .key(9, 0.2), .press(0.3)],
            expected: [.down, .up, .lock], endsHeld: true, endsLocked: true),
        Trace(
            name: "a tap after a hold is a tap of its own",
            inputs: [.press(0), .release(2), .press(3), .release(3.05), .press(3.3)],
            expected: [.down, .up, .down, .up, .lock], endsHeld: true, endsLocked: true),
        // Hold
        Trace(
            name: "a press is held until its release", inputs: [.press(0)], expected: [.down],
            endsHeld: true, endsLocked: false),
        Trace(
            name: "a release ends the hold", inputs: [.press(0), .release(5)],
            expected: [.down, .up], endsHeld: false, endsLocked: false),
        // Lock
        Trace(
            name: "Escape during the locking press cancels and swallows its release",
            inputs: [
                .press(0), .release(0.1), .press(0.3), .escape(0.35), .release(0.4), .press(0.5),
            ],
            expected: [.down, .up, .lock, .escape, .down], endsHeld: true, endsLocked: false),
        Trace(
            name: "Escape during the press that stops a lock still counts, its release swallowed",
            inputs: [
                .press(0), .release(0.1), .press(0.3), .release(0.4), .press(5), .escape(5.1),
                .release(5.2), .press(5.3),
            ],
            expected: [.down, .up, .lock, .up, .escape, .down], endsHeld: true, endsLocked: false),
        Trace(
            name: "Escape during the locking press leaves the key held",
            inputs: [.press(0), .release(0.1), .press(0.3), .escape(0.35)],
            expected: [.down, .up, .lock, .escape], endsHeld: true, endsLocked: false),
        Trace(
            name: "Escape during the press that stops a lock leaves the key held",
            inputs: [
                .press(0), .release(0.1), .press(0.3), .release(0.4), .press(5), .escape(5.1),
            ],
            expected: [.down, .up, .lock, .up, .escape], endsHeld: true, endsLocked: false),
        Trace(
            name: "a press right after Escape ended a lock is a take",
            inputs: [
                .press(0), .release(0.1), .press(0.3), .release(0.4), .escape(1), .press(1.1),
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
            inputs: [.press(0), .release(0.1), .press(0.3), .unlock, .key(9, 0.35), .release(0.4)],
            expected: [.down, .up, .lock, .abandon], endsHeld: false, endsLocked: false),
        Trace(
            name: "unlock with nothing locked leaves the tap able to lock",
            inputs: [.press(0), .release(0.1), .unlock, .press(0.3)],
            expected: [.down, .up, .lock], endsHeld: true, endsLocked: true),
        // Escape
        Trace(
            name: "Escape twice while held reports both and the release still ends the take",
            inputs: [.press(0), .escape(0.5), .escape(0.6), .release(1)],
            expected: [.down, .escape, .escape, .up], endsHeld: false, endsLocked: false),
        Trace(
            name: "a long hold cancelled with Escape is no tap",
            inputs: [.press(0), .escape(1), .release(1.1), .press(1.2)],
            expected: [.down, .escape, .up, .down], endsHeld: true, endsLocked: false),
        Trace(
            name: "Escape is watched while held after Escape",
            inputs: [.press(0), .escape(0.1)], expected: [.down, .escape], endsHeld: true,
            endsLocked: false),
        // Abandon
        Trace(
            name: "Escape after an abandon while still held still counts",
            inputs: [.press(0), .key(9, 0.05), .escape(0.1), .release(0.2)],
            expected: [.down, .abandon, .escape], endsHeld: false, endsLocked: false),
        Trace(
            name: "a key during the locking press abandons and ends the lock",
            inputs: [
                .press(0), .release(0.1), .press(0.3), .key(9, 0.35), .release(0.4), .press(0.5),
            ],
            expected: [.down, .up, .lock, .abandon, .down], endsHeld: true, endsLocked: false),
        Trace(
            name: "a key during the press that stops a lock does not abandon",
            inputs: [
                .press(0), .release(0.1), .press(0.3), .release(0.4), .press(5), .key(9, 5.1),
                .release(5.2),
            ],
            expected: [.down, .up, .lock, .up], endsHeld: false, endsLocked: false),
        Trace(
            name: "a key after Escape while held does not abandon",
            inputs: [.press(0), .escape(0.1), .key(9, 0.2), .release(0.3)],
            expected: [.down, .escape, .up], endsHeld: false, endsLocked: false),
        Trace(
            name: "a key while up is nothing", inputs: [.key(9, 0)], expected: [],
            endsHeld: false, endsLocked: false),
        // Toggle mode
        Trace(
            name: "toggling, a tap starts a locked take and the next tap stops it", toggles: true,
            inputs: [.press(0), .release(0.1), .press(1), .release(1.1)], expected: [.lock, .up],
            endsHeld: false, endsLocked: false),
        Trace(
            name: "toggling, Escape during the starting press swallows its release", toggles: true,
            inputs: [.press(0), .escape(0.05), .release(0.1), .press(0.2)],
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
            inputs: [.press(0), .key(9, 0.05), .release(0.1)], expected: [.lock, .abandon],
            endsHeld: false, endsLocked: false),
    ]

    @Test("every way through the gesture, as a table", arguments: traces)
    func pinnedGesture(trace: Trace) {
        let (events, decoder) = Self.run(trace.inputs, toggles: trace.toggles)
        #expect(events == trace.expected)
        #expect(decoder.isHeld == trace.endsHeld)
        #expect(decoder.isLocked == trace.endsLocked)
        #expect(decoder.watchesEscape == (trace.endsHeld || trace.endsLocked))
    }

    @Test func escapeIsWatchedWhileHeldOrLocked() {
        var decoder = HotkeyDecoder(hotkey: .fnGlobe)
        #expect(!decoder.watchesEscape)
        _ = decoder.decode(keyCode: 63, flags: [.maskSecondaryFn], type: .flagsChanged, at: 0)
        #expect(decoder.watchesEscape)
        _ = decoder.decode(keyCode: 63, flags: [], type: .flagsChanged, at: 0.1)
        #expect(!decoder.watchesEscape)
        _ = decoder.decode(keyCode: 63, flags: [.maskSecondaryFn], type: .flagsChanged, at: 0.2)
        _ = decoder.decode(keyCode: 63, flags: [], type: .flagsChanged, at: 0.3)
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
        let down = decoder.decode(
            keyCode: 63, flags: [.maskSecondaryFn], type: .flagsChanged, at: 600)
        #expect(down == .down)
        decoder.unlock()
        #expect(decoder.isHeld)
    }

    @Test func togglesLocksOnEveryStartingPress() {
        var decoder = HotkeyDecoder(hotkey: .fnGlobe, toggles: true)
        let press = { (time: TimeInterval) in
            decoder.decode(keyCode: 63, flags: [.maskSecondaryFn], type: .flagsChanged, at: time)
        }
        let release = { (time: TimeInterval) in
            decoder.decode(keyCode: 63, flags: [], type: .flagsChanged, at: time)
        }
        #expect(press(0) == .lock)
        #expect(release(0.1) == nil)
        #expect(decoder.isLocked)
        #expect(press(5) == .up)
        #expect(release(5.1) == nil)
        #expect(!decoder.isLocked)
        // A hold locks as well: its release does not end the take.
        #expect(press(10) == .lock)
        #expect(release(12) == nil)
        #expect(decoder.decode(keyCode: 53, flags: [], type: .keyDown, at: 13) == .escape)
        #expect(press(20) == .lock)
    }

    @Test func switchingTogglesKeepsALockedTakeLocked() {
        var (_, decoder) = Self.run([.press(0), .release(0.1), .press(0.3), .release(0.4)])
        #expect(decoder.isLocked)
        decoder.toggles = true
        #expect(decoder.isLocked)
        #expect(decoder.watchesEscape)
        let stop = decoder.decode(
            keyCode: 63, flags: [.maskSecondaryFn], type: .flagsChanged, at: 5)
        #expect(stop == .up)
        decoder.toggles = false
        #expect(decoder.decode(keyCode: 63, flags: [], type: .flagsChanged, at: 5.1) == nil)
        #expect(
            decoder.decode(keyCode: 63, flags: [.maskSecondaryFn], type: .flagsChanged, at: 10)
                == .down)
    }

    @Test func pressIsIgnoredWhileAlreadyHeldAndReleaseWhileUp() {
        var decoder = HotkeyDecoder(hotkey: .fnGlobe)
        #expect(decoder.decode(keyCode: 63, flags: [], type: .flagsChanged, at: 0) == nil)
        #expect(
            decoder.decode(keyCode: 63, flags: [.maskSecondaryFn], type: .flagsChanged, at: 1)
                == .down)
        #expect(
            decoder.decode(keyCode: 63, flags: [.maskSecondaryFn], type: .flagsChanged, at: 2)
                == nil)
    }

    @Test func rightOptionPressAndRelease() {
        var option = HotkeyDecoder(hotkey: .rightOption)
        #expect(
            option.decode(keyCode: 61, flags: Self.rightOptionDown, type: .flagsChanged, at: 0)
                == .down)
        #expect(option.decode(keyCode: 61, flags: [], type: .flagsChanged, at: 1) == .up)
    }

    @Test func otherModifierFlagsDoNotMatter() {
        var fn = HotkeyDecoder(hotkey: .fnGlobe)
        let flags: CGEventFlags = [.maskSecondaryFn, .maskShift, .maskCommand]
        #expect(fn.decode(keyCode: 63, flags: flags, type: .flagsChanged, at: 0) == .down)
        let released: CGEventFlags = [.maskShift, .maskCommand]
        #expect(fn.decode(keyCode: 63, flags: released, type: .flagsChanged, at: 1) == .up)
    }

    @Test(arguments: [58, 61, 54, 55, 56, 59] as [Int64])
    func fnDecoderIgnoresOtherModifierKeys(keyCode: Int64) {
        var fn = HotkeyDecoder(hotkey: .fnGlobe)
        let flags: CGEventFlags = [.maskSecondaryFn, .maskAlternate, .maskCommand, .maskShift]
        #expect(fn.decode(keyCode: keyCode, flags: flags, type: .flagsChanged, at: 0) == nil)
        #expect(fn.decode(keyCode: keyCode, flags: [], type: .flagsChanged, at: 1) == nil)
        #expect(!fn.isHeld)
    }

    @Test func rightOptionDecoderIgnoresLeftOptionAndFn() {
        var option = HotkeyDecoder(hotkey: .rightOption)
        #expect(
            option.decode(keyCode: 58, flags: [.maskAlternate], type: .flagsChanged, at: 0) == nil)
        #expect(
            option.decode(keyCode: 63, flags: [.maskSecondaryFn], type: .flagsChanged, at: 1)
                == nil)
    }

    @Test func keyUpsNeverDecode() {
        var fn = HotkeyDecoder(hotkey: .fnGlobe)
        _ = fn.decode(keyCode: 63, flags: [.maskSecondaryFn], type: .flagsChanged, at: 0)
        #expect(fn.decode(keyCode: 53, flags: [], type: .keyUp, at: 1) == nil)
        #expect(fn.decode(keyCode: 9, flags: [.maskCommand], type: .keyUp, at: 1) == nil)
        #expect(fn.isHeld)
    }

    @Test(arguments: [
        CGEventType.keyUp, .leftMouseDown, .mouseMoved, .scrollWheel, .tapDisabledByTimeout,
        .tapDisabledByUserInput,
    ])
    func unrelatedEventTypesDecodeToNothing(type: CGEventType) {
        var fn = HotkeyDecoder(hotkey: .fnGlobe)
        #expect(fn.decode(keyCode: 63, flags: [.maskSecondaryFn], type: type, at: 0) == nil)
        #expect(fn.decode(keyCode: 53, flags: [], type: type, at: 1) == nil)
        #expect(fn == HotkeyDecoder(hotkey: .fnGlobe))
    }

    @Test func theGestureTimesAreTheOnesInTheBrief() {
        #expect(HotkeyDecoder.tapLimit == 0.3)
        #expect(HotkeyDecoder.lockWindow == 0.4)
    }

    /// Right Option down as a real event reports it: the generic flag and the right side's bit.
    static let rightOptionDown = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x40)
    static let leftCommandDown = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | 0x08)
    static let leftShiftDown = CGEventFlags(rawValue: CGEventFlags.maskShift.rawValue | 0x02)

    @Test func modifierKeysCarryTheirKeyCodesAndSideBits() {
        #expect(Hotkey.ModifierKey.fn.keyCode == 63)
        #expect(Hotkey.ModifierKey.fn.flag == CGEventFlags.maskSecondaryFn.rawValue)
        #expect(Hotkey.ModifierKey.rightOption.keyCode == 61)
        #expect(Hotkey.ModifierKey.down(in: Self.rightOptionDown.rawValue) == [.rightOption])
        #expect(Hotkey.ModifierKey.down(in: CGEventFlags.maskAlternate.rawValue).isEmpty)
        for key in Hotkey.ModifierKey.allCases {
            #expect(Hotkey.ModifierKey(keyCode: key.keyCode) == key)
        }
    }

    @Test func rightOptionIgnoresLeftOptionEvenWithTheSameGenericFlag() {
        var option = HotkeyDecoder(hotkey: .rightOption)
        let leftDown = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x20)
        #expect(option.decode(keyCode: 58, flags: leftDown, type: .flagsChanged, at: 0) == nil)
        // Right Option going down while Left Option is held still presses it.
        let both = CGEventFlags(rawValue: leftDown.rawValue | 0x40)
        #expect(option.decode(keyCode: 61, flags: both, type: .flagsChanged, at: 1) == .down)
        #expect(option.decode(keyCode: 61, flags: leftDown, type: .flagsChanged, at: 2) == .up)
    }

    @Test func aChordPressesWhenItsLastKeyGoesDownAndReleasesWhenTheFirstComesUp() {
        var chord = HotkeyDecoder(hotkey: .modifierKeys([.leftCommand, .leftShift]))
        #expect(
            chord.decode(keyCode: 55, flags: Self.leftCommandDown, type: .flagsChanged, at: 0)
                == nil)
        let both = CGEventFlags(
            rawValue: Self.leftCommandDown.rawValue | Self.leftShiftDown.rawValue)
        #expect(chord.decode(keyCode: 56, flags: both, type: .flagsChanged, at: 0.1) == .down)
        #expect(
            chord.decode(keyCode: 55, flags: Self.leftShiftDown, type: .flagsChanged, at: 2) == .up)
        #expect(chord.decode(keyCode: 56, flags: [], type: .flagsChanged, at: 2.1) == nil)
    }

    @Test func anotherKeyWhileTheModifiersAreHeldAbandonsTheTake() {
        var command = HotkeyDecoder(hotkey: .modifierKeys([.leftCommand]))
        #expect(
            command.decode(keyCode: 55, flags: Self.leftCommandDown, type: .flagsChanged, at: 0)
                == .down)
        // Command C: the press was for copying.
        #expect(
            command.decode(keyCode: 8, flags: Self.leftCommandDown, type: .keyDown, at: 0.05)
                == .abandon)
        #expect(
            command.decode(keyCode: 9, flags: Self.leftCommandDown, type: .keyDown, at: 0.1) == nil)
        #expect(command.decode(keyCode: 55, flags: [], type: .flagsChanged, at: 0.2) == nil)
        #expect(!command.isHeld && !command.isLocked && !command.watchesEscape)
    }

    @Test func anotherKeyAbandonsATapToToggleLockToo() {
        var fn = HotkeyDecoder(hotkey: .fnGlobe, toggles: true)
        #expect(
            fn.decode(keyCode: 63, flags: [.maskSecondaryFn], type: .flagsChanged, at: 0) == .lock)
        #expect(
            fn.decode(keyCode: 126, flags: [.maskSecondaryFn], type: .keyDown, at: 0.1) == .abandon)
        #expect(fn.decode(keyCode: 63, flags: [], type: .flagsChanged, at: 0.2) == nil)
        #expect(!fn.isLocked)
        #expect(
            fn.decode(keyCode: 63, flags: [.maskSecondaryFn], type: .flagsChanged, at: 1) == .lock)
    }

    @Test func keysTypedDuringALockedTakeOrAfterAStopDoNotAbandon() {
        var fn = HotkeyDecoder(hotkey: .fnGlobe, toggles: true)
        _ = fn.decode(keyCode: 63, flags: [.maskSecondaryFn], type: .flagsChanged, at: 0)
        _ = fn.decode(keyCode: 63, flags: [], type: .flagsChanged, at: 0.1)
        #expect(fn.decode(keyCode: 4, flags: [], type: .keyDown, at: 1) == nil)
        // The press that stops the lock is held while a key goes down: the take still stops.
        #expect(
            fn.decode(keyCode: 63, flags: [.maskSecondaryFn], type: .flagsChanged, at: 2) == .up)
        #expect(fn.decode(keyCode: 4, flags: [.maskSecondaryFn], type: .keyDown, at: 2.1) == nil)
    }

    @Test func aKeyComboTakesItsPressAndReleaseFromTheSystemHotkey() {
        var combo = HotkeyDecoder(
            hotkey: .keyCombo(keyCode: 2, key: "D", modifiers: [.command, .shift]))
        #expect(
            combo.decode(keyCode: 55, flags: Self.leftCommandDown, type: .flagsChanged, at: 0)
                == nil)
        #expect(combo.comboKey(isDown: true, at: 0) == .down)
        #expect(combo.comboKey(isDown: true, at: 0.1) == nil)
        // Typing never abandons a combo: it is no modifier of anything else.
        #expect(combo.decode(keyCode: 4, flags: [], type: .keyDown, at: 0.5) == nil)
        #expect(combo.comboKey(isDown: false, at: 2) == .up)
        var fn = HotkeyDecoder(hotkey: .fnGlobe)
        #expect(fn.comboKey(isDown: true, at: 0) == nil)
    }

    @Test func aKeyComboLocksWithADoubleTapAndEscapeCancels() {
        var combo = HotkeyDecoder(
            hotkey: .keyCombo(keyCode: 49, key: "Space", modifiers: [.option]))
        #expect(combo.comboKey(isDown: true, at: 0) == .down)
        #expect(combo.comboKey(isDown: false, at: 0.1) == .up)
        #expect(combo.comboKey(isDown: true, at: 0.3) == .lock)
        #expect(combo.comboKey(isDown: false, at: 0.4) == nil)
        #expect(combo.decode(keyCode: 53, flags: [], type: .keyDown, at: 3) == .escape)
        #expect(!combo.isLocked)
    }
}
