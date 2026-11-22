import AwaazCore

extension Settings.Hotkey {
    var keyName: String {
        name
    }

    var lockHint: String {
        "Tap \(keyName) to stop"
    }

    func menuStatus(toggles: Bool) -> String {
        toggles ? "Tap \(keyName) to dictate" : "Hold \(keyName) to dictate"
    }

    func emptyHistoryBody(toggles: Bool) -> String {
        toggles
            ? "Tap \(keyName), speak, and tap it again. Every take lands here."
            : "Hold \(keyName), speak, and let go. Every take lands here."
    }
}
