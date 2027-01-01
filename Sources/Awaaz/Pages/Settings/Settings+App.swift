import AwaazCore

extension Settings.Hotkey {
    var lockHint: String {
        "Tap \(name) to stop"
    }

    func menuStatus(toggles: Bool) -> String {
        toggles ? "Tap \(name) to dictate" : "Hold \(name) to dictate"
    }

    func emptyHistoryBody(toggles: Bool) -> String {
        toggles
            ? "Tap \(name), speak, and tap it again. Every take lands here."
            : "Hold \(name), speak, and let go. Every take lands here."
    }
}
