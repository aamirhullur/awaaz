import AwaazCore

extension Settings.Hotkey {
    func onboardingInstruction(toggles: Bool) -> String {
        toggles
            ? "Tap \(keyName) to dictate. Tap it again to type."
            : "Hold \(keyName) to dictate. Let go to type."
    }

    static func onboardingSwitch(recording: Bool) -> String {
        recording ? "Cancel" : "Choose another key"
    }

    static let onboardingRecording = "Press the key or keys you want. Escape cancels."

    func onboardingTryIt(toggles: Bool) -> String {
        toggles
            ? "Click in the box, tap \(keyName), say something, tap it again."
            : "Click in the box, hold \(keyName), say something, let go."
    }

    func onboardingDone(toggles: Bool) -> String {
        "awaaz lives in the menu bar. \(toggles ? "Tap" : "Hold") \(keyName) in any text field."
    }
}
