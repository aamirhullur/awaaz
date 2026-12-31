import AwaazCore

extension Settings.Hotkey {
    func onboardingInstruction(toggles: Bool) -> String {
        toggles
            ? "Tap \(name) to dictate. Tap it again to type."
            : "Hold \(name) to dictate. Let go to type."
    }

    static func onboardingSwitch(recording: Bool) -> String {
        recording ? "Cancel" : "Choose another key"
    }

    static let onboardingRecording = "Press the key or keys you want. Escape cancels."

    func onboardingTryIt(toggles: Bool) -> String {
        toggles
            ? "Click in the box, tap \(name), say something, tap it again."
            : "Click in the box, hold \(name), say something, let go."
    }

    func onboardingDone(toggles: Bool) -> String {
        "awaaz lives in the menu bar. \(toggles ? "Tap" : "Hold") \(name) in any text field."
    }
}
