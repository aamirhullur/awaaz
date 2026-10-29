import AwaazCore
import Testing

@testable import Awaaz

@Suite struct HotkeyCaptureTests {
    /// Right Option's and Left Command's side bits, as AppKit reports them.
    static let rightOption: UInt64 = 0x80040
    static let leftCommand: UInt64 = 0x100008
    static let fn: UInt64 = 0x800000

    @Test("modifier keys pressed and let go alone become the hotkey")
    func modifierKeysAlone() {
        var capture = HotkeyCapture()
        #expect(capture.flagsChanged(Self.rightOption) == .recording)
        #expect(capture.held == [.rightOption])
        #expect(capture.flagsChanged(0) == .recorded(.rightOption))
    }

    @Test("every modifier down at once counts, even after some come up first")
    func chord() {
        var capture = HotkeyCapture()
        _ = capture.flagsChanged(Self.fn)
        _ = capture.flagsChanged(Self.fn | Self.leftCommand)
        #expect(capture.flagsChanged(Self.leftCommand) == .recording)
        #expect(capture.held == [.leftCommand])
        #expect(capture.flagsChanged(0) == .recorded(.modifierKeys([.fn, .leftCommand])))
    }

    @Test("a key pressed with modifiers becomes a combo, and the modifiers' release adds nothing")
    func combo() {
        var capture = HotkeyCapture()
        _ = capture.flagsChanged(Self.leftCommand)
        #expect(
            capture.keyDown(keyCode: 2, key: "D", modifiers: [.command, .shift])
                == .recorded(.keyCombo(keyCode: 2, key: "D", modifiers: [.command, .shift])))
        #expect(capture.flagsChanged(0) == .recording)
    }

    @Test("Escape alone cancels; with a modifier it is a combo like any other")
    func escape() {
        var capture = HotkeyCapture()
        #expect(capture.keyDown(keyCode: 53, key: "Escape", modifiers: []) == .cancelled)
        #expect(
            capture.keyDown(keyCode: 53, key: "Escape", modifiers: [.control])
                == .recorded(.keyCombo(keyCode: 53, key: "Escape", modifiers: [.control])))
    }

    @Test("a key that types needs a modifier; a function key does not")
    func bareKeys() {
        var capture = HotkeyCapture()
        guard case .rejected(let reason) = capture.keyDown(keyCode: 2, key: "D", modifiers: [])
        else {
            Issue.record("a bare D was accepted")
            return
        }
        #expect(reason.unicodeScalars.allSatisfy { $0.isASCII })
        #expect(
            capture.keyDown(keyCode: 96, key: "F5", modifiers: [])
                == .recorded(.keyCombo(keyCode: 96, key: "F5", modifiers: [])))
    }

    @Test("keys whose character says nothing get their printed name")
    func specialNames() {
        #expect(HotkeyCapture.specialName(keyCode: 49) == "Space")
        #expect(HotkeyCapture.specialName(keyCode: 122) == "F1")
        #expect(HotkeyCapture.specialName(keyCode: 90) == "F20")
        #expect(HotkeyCapture.specialName(keyCode: 2) == nil)
    }
}
