import AwaazCore

extension Settings.Hotkey {
    /// The key's name inside a sentence.
    var keyName: String {
        name
    }

    /// The preview hint while a take is locked.
    var lockHint: String {
        "Tap \(keyName) to stop"
    }

    /// The status line at the top of the menu: tap or hold, as `toggles` says.
    func menuStatus(toggles: Bool) -> String {
        toggles ? "Tap \(keyName) to dictate" : "Hold \(keyName) to dictate"
    }

    /// The body of the empty history state.
    func emptyHistoryBody(toggles: Bool) -> String {
        toggles
            ? "Tap \(keyName), speak, and tap it again. Every take lands here."
            : "Hold \(keyName), speak, and let go. Every take lands here."
    }
}
