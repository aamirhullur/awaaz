import AwaazCore

/// The first launch window's words for the chosen key.
extension Settings.Hotkey {
    /// The key step's instruction.
    func onboardingInstruction(toggles: Bool) -> String {
        toggles
            ? "Tap \(keyName) to dictate. Tap it again to type."
            : "Hold \(keyName) to dictate. Let go to type."
    }

    /// The link that records another key, or ends the recording.
    static func onboardingSwitch(recording: Bool) -> String {
        recording ? "Cancel" : "Choose another key"
    }

    /// The key step's instruction while a new key is recorded.
    static let onboardingRecording = "Press the key or keys you want. Escape cancels."

    /// The try-it step's instruction.
    func onboardingTryIt(toggles: Bool) -> String {
        toggles
            ? "Click in the box, tap \(keyName), say something, tap it again."
            : "Click in the box, hold \(keyName), say something, let go."
    }

    /// The done step's line under the heading.
    func onboardingDone(toggles: Bool) -> String {
        "awaaz lives in the menu bar. \(toggles ? "Tap" : "Hold") \(keyName) in any text field."
    }
}
