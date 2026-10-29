import AwaazCore
import Testing

@testable import Awaaz

@Suite struct OnboardingCopyTests {
    @Test("the copy for Fn")
    func fn() {
        let key = Settings.Hotkey.fnGlobe
        #expect(key.onboardingInstruction(toggles: false) == "Hold Fn to dictate. Let go to type.")
        #expect(
            key.onboardingTryIt(toggles: false)
                == "Click in the box, hold Fn, say something, let go.")
        #expect(
            key.onboardingDone(toggles: false)
                == "awaaz lives in the menu bar. Hold Fn in any text field.")
        #expect(
            key.onboardingInstruction(toggles: true) == "Tap Fn to dictate. Tap it again to type.")
        #expect(
            key.onboardingTryIt(toggles: true)
                == "Click in the box, tap Fn, say something, tap it again.")
        #expect(
            key.onboardingDone(toggles: true)
                == "awaaz lives in the menu bar. Tap Fn in any text field.")
        #expect(key.faces.map(\.label) == ["fn"])
    }

    @Test("the copy for Right Option")
    func rightOption() {
        let key = Settings.Hotkey.rightOption
        #expect(
            key.onboardingInstruction(toggles: false)
                == "Hold Right Option to dictate. Let go to type.")
        #expect(
            key.onboardingTryIt(toggles: false)
                == "Click in the box, hold Right Option, say something, let go.")
        #expect(
            key.onboardingDone(toggles: false)
                == "awaaz lives in the menu bar. Hold Right Option in any text field.")
        #expect(key.faces.map(\.label) == ["option"])
        #expect(key.faces.map(\.spoken) == ["Right Option"])
    }

    @Test("the copy for a key combo")
    func keyCombo() {
        let key = Settings.Hotkey.keyCombo(keyCode: 2, key: "D", modifiers: [.shift, .command])
        #expect(
            key.onboardingInstruction(toggles: false)
                == "Hold Shift+Command+D to dictate. Let go to type.")
        #expect(key.menuStatus(toggles: true) == "Tap Shift+Command+D to dictate")
        #expect(key.faces.map(\.label) == ["shift", "command", "D"])
        #expect(key.faces.map(\.symbol) == ["shift", "command", nil])
    }

    @Test("the link records another key, and says Cancel while it does")
    func switchLink() {
        #expect(Settings.Hotkey.onboardingSwitch(recording: false) == "Choose another key")
        #expect(Settings.Hotkey.onboardingSwitch(recording: true) == "Cancel")
    }

    @Test(
        "every string is ASCII",
        arguments: [
            Settings.Hotkey.fnGlobe, .rightOption, .modifierKeys([.leftControl, .rightCommand]),
            .keyCombo(keyCode: 49, key: "Space", modifiers: [.control, .option]),
        ])
    func ascii(key: Settings.Hotkey) {
        let strings =
            [
                key.onboardingInstruction(toggles: false), key.onboardingInstruction(toggles: true),
                Settings.Hotkey.onboardingSwitch(recording: false),
                Settings.Hotkey.onboardingSwitch(recording: true),
                Settings.Hotkey.onboardingRecording, key.onboardingTryIt(toggles: false),
                key.onboardingTryIt(toggles: true), key.onboardingDone(toggles: false),
                key.onboardingDone(toggles: true), OnboardingFlow.sampleSentence,
            ] + key.faces.map(\.label)
        for string in strings {
            #expect(string.unicodeScalars.allSatisfy { $0.isASCII })
        }
    }
}
