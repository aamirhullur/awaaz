import AwaazCore
import CoreGraphics
import Foundation
import Testing

@testable import AwaazHotkey

@Suite struct KeyEdgeReaderTests {
    static let seen = ContinuousClock.now

    /// Right Option down as a real event reports it: the generic flag and the right side's bit.
    static let rightOptionDown = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x40)
    static let leftCommandDown = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | 0x08)
    static let leftShiftDown = CGEventFlags(rawValue: CGEventFlags.maskShift.rawValue | 0x02)

    static func down(_ time: TimeInterval) -> KeyEdge { .down(at: time, seen: seen) }
    static func up(_ time: TimeInterval) -> KeyEdge { .up(at: time, seen: seen) }

    @Test func pressIsIgnoredWhileAlreadyHeldAndReleaseWhileUp() {
        var fn = KeyEdgeReader(hotkey: .fnGlobe)
        #expect(fn.edge(keyCode: 63, flags: [], type: .flagsChanged, at: 0, seen: Self.seen) == nil)
        #expect(
            fn.edge(
                keyCode: 63, flags: [.maskSecondaryFn], type: .flagsChanged, at: 1, seen: Self.seen)
                == Self.down(1))
        #expect(
            fn.edge(
                keyCode: 63, flags: [.maskSecondaryFn], type: .flagsChanged, at: 2, seen: Self.seen)
                == nil)
        #expect(fn.isHeld)
    }

    @Test func rightOptionPressAndRelease() {
        var option = KeyEdgeReader(hotkey: .rightOption)
        #expect(
            option.edge(
                keyCode: 61, flags: Self.rightOptionDown, type: .flagsChanged, at: 0,
                seen: Self.seen)
                == Self.down(0))
        #expect(
            option.edge(keyCode: 61, flags: [], type: .flagsChanged, at: 1, seen: Self.seen)
                == Self.up(1))
    }

    @Test func otherModifierFlagsDoNotMatter() {
        var fn = KeyEdgeReader(hotkey: .fnGlobe)
        let flags: CGEventFlags = [.maskSecondaryFn, .maskShift, .maskCommand]
        #expect(
            fn.edge(keyCode: 63, flags: flags, type: .flagsChanged, at: 0, seen: Self.seen)
                == Self.down(0))
        let released: CGEventFlags = [.maskShift, .maskCommand]
        #expect(
            fn.edge(keyCode: 63, flags: released, type: .flagsChanged, at: 1, seen: Self.seen)
                == Self.up(1))
    }

    @Test(arguments: [58, 61, 54, 55, 56, 59] as [Int64])
    func fnReaderIgnoresOtherModifierKeys(keyCode: Int64) {
        var fn = KeyEdgeReader(hotkey: .fnGlobe)
        let flags: CGEventFlags = [.maskSecondaryFn, .maskAlternate, .maskCommand, .maskShift]
        #expect(
            fn.edge(keyCode: keyCode, flags: flags, type: .flagsChanged, at: 0, seen: Self.seen)
                == nil)
        #expect(
            fn.edge(keyCode: keyCode, flags: [], type: .flagsChanged, at: 1, seen: Self.seen) == nil
        )
        #expect(!fn.isHeld)
    }

    @Test func rightOptionReaderIgnoresLeftOptionAndFn() {
        var option = KeyEdgeReader(hotkey: .rightOption)
        #expect(
            option.edge(
                keyCode: 58, flags: [.maskAlternate], type: .flagsChanged, at: 0, seen: Self.seen)
                == nil)
        #expect(
            option.edge(
                keyCode: 63, flags: [.maskSecondaryFn], type: .flagsChanged, at: 1, seen: Self.seen)
                == nil)
    }

    @Test func rightOptionIgnoresLeftOptionEvenWithTheSameGenericFlag() {
        var option = KeyEdgeReader(hotkey: .rightOption)
        let leftDown = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x20)
        #expect(
            option.edge(keyCode: 58, flags: leftDown, type: .flagsChanged, at: 0, seen: Self.seen)
                == nil)
        // Right Option going down while Left Option is held still presses it.
        let both = CGEventFlags(rawValue: leftDown.rawValue | 0x40)
        #expect(
            option.edge(keyCode: 61, flags: both, type: .flagsChanged, at: 1, seen: Self.seen)
                == Self.down(1))
        #expect(
            option.edge(keyCode: 61, flags: leftDown, type: .flagsChanged, at: 2, seen: Self.seen)
                == Self.up(2))
    }

    @Test func aChordPressesWhenItsLastKeyGoesDownAndReleasesWhenTheFirstComesUp() {
        var chord = KeyEdgeReader(hotkey: .modifierKeys([.leftCommand, .leftShift]))
        #expect(
            chord.edge(
                keyCode: 55, flags: Self.leftCommandDown, type: .flagsChanged, at: 0,
                seen: Self.seen)
                == nil)
        let both = CGEventFlags(
            rawValue: Self.leftCommandDown.rawValue | Self.leftShiftDown.rawValue)
        #expect(
            chord.edge(keyCode: 56, flags: both, type: .flagsChanged, at: 0.1, seen: Self.seen)
                == Self.down(0.1))
        #expect(
            chord.edge(
                keyCode: 55, flags: Self.leftShiftDown, type: .flagsChanged, at: 2, seen: Self.seen)
                == Self.up(2))
        #expect(
            chord.edge(keyCode: 56, flags: [], type: .flagsChanged, at: 2.1, seen: Self.seen) == nil
        )
    }

    @Test func keyUpsMakeNoEdge() {
        var fn = KeyEdgeReader(hotkey: .fnGlobe)
        _ = fn.edge(
            keyCode: 63, flags: [.maskSecondaryFn], type: .flagsChanged, at: 0, seen: Self.seen)
        #expect(fn.edge(keyCode: 53, flags: [], type: .keyUp, at: 1, seen: Self.seen) == nil)
        #expect(
            fn.edge(keyCode: 9, flags: [.maskCommand], type: .keyUp, at: 1, seen: Self.seen) == nil)
        #expect(fn.isHeld)
    }

    @Test(arguments: [
        CGEventType.keyUp, .leftMouseDown, .mouseMoved, .scrollWheel, .tapDisabledByTimeout,
        .tapDisabledByUserInput,
    ])
    func unrelatedEventTypesMakeNoEdge(type: CGEventType) {
        var fn = KeyEdgeReader(hotkey: .fnGlobe)
        #expect(
            fn.edge(keyCode: 63, flags: [.maskSecondaryFn], type: type, at: 0, seen: Self.seen)
                == nil)
        #expect(fn.edge(keyCode: 53, flags: [], type: type, at: 1, seen: Self.seen) == nil)
        #expect(fn == KeyEdgeReader(hotkey: .fnGlobe))
    }

    /// Ordinary keystrokes reach the app only while the key is held or the app watches them, and
    /// the key's own release is the only other key edge with it up.
    @Test func keystrokesCountOnlyWhileHeldOrWatched() {
        var command = KeyEdgeReader(hotkey: .modifierKeys([.leftCommand]))
        let key = { (code: Int64) in
            command.edge(
                keyCode: code, flags: Self.leftCommandDown, type: .keyDown, at: 0, seen: Self.seen)
        }
        #expect(!command.watchesKeys)
        #expect(key(53) == nil)
        #expect(key(8) == nil)
        _ = command.edge(
            keyCode: 55, flags: Self.leftCommandDown, type: .flagsChanged, at: 0, seen: Self.seen)
        #expect(command.watchesKeys)
        #expect(key(53) == .escape)
        #expect(key(8) == .otherKey)
        _ = command.edge(keyCode: 55, flags: [], type: .flagsChanged, at: 1, seen: Self.seen)
        command.watch(true, read: 2)
        #expect(command.watchesKeys)
        #expect(key(53) == .escape)
        #expect(key(8) == nil)
        command.watch(false, read: 1)
        #expect(command.watchesKeys)
        #expect(key(53) == .escape)
        command.watch(false, read: 2)
        #expect(!command.watchesKeys)
        #expect(key(53) == nil)
    }

    @Test func aKeyComboTakesItsPressAndReleaseFromTheSystemHotkey() {
        var combo = KeyEdgeReader(
            hotkey: .keyCombo(keyCode: 2, key: "D", modifiers: [.command, .shift]))
        #expect(
            combo.edge(
                keyCode: 55, flags: Self.leftCommandDown, type: .flagsChanged, at: 0,
                seen: Self.seen)
                == nil)
        #expect(combo.comboKey(isDown: true, at: 0, seen: Self.seen) == Self.down(0))
        #expect(combo.comboKey(isDown: true, at: 0.1, seen: Self.seen) == nil)
        // Typing never abandons a combo: it is no modifier of anything else.
        #expect(combo.edge(keyCode: 4, flags: [], type: .keyDown, at: 0.5, seen: Self.seen) == nil)
        #expect(
            combo.edge(keyCode: 53, flags: [], type: .keyDown, at: 0.6, seen: Self.seen) == .escape)
        #expect(combo.comboKey(isDown: false, at: 2, seen: Self.seen) == Self.up(2))
        var fn = KeyEdgeReader(hotkey: .fnGlobe)
        #expect(fn.comboKey(isDown: true, at: 0, seen: Self.seen) == nil)
    }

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

    /// The tap cannot tell a double tap's second press locked a take, so it keeps hearing
    /// keystrokes until the app has read every press and release and says whether it watches.
    @Test func keystrokesCountUntilTheAppHasReadEveryPressAndRelease() {
        var option = KeyEdgeReader(hotkey: .rightOption)
        let flag = CGEventFlags(rawValue: Hotkey.ModifierKey.rightOption.flag)
        for (index, down) in [true, false, true, false].enumerated() {
            _ = option.edge(
                keyCode: 61, flags: down ? flag : [], type: .flagsChanged,
                at: TimeInterval(index) * 0.1, seen: Self.seen)
        }
        #expect(option.sent == 4)
        #expect(option.watchesKeys)
        #expect(
            option.edge(keyCode: 53, flags: [], type: .keyDown, at: 1, seen: Self.seen) == .escape)
        option.watch(false, read: 3)
        #expect(option.watchesKeys)
        option.watch(false, read: 4)
        #expect(!option.watchesKeys)
        #expect(option.edge(keyCode: 53, flags: [], type: .keyDown, at: 2, seen: Self.seen) == nil)
        option.watch(true, read: 4)
        #expect(option.watchesKeys)
    }
}
