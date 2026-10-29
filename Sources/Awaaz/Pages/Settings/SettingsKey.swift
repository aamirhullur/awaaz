/// UserDefaults keys the app reads outside `AwaazCore.Settings`. Nothing sensitive lives here.
nonisolated enum SettingsKey {
    /// The preview panel's drag offsets per screen, owned by `PreviewPlacement`.
    static let previewOffsets = "previewOffsets"
    /// Set once the recordings older builds left in the system temporary folder are removed.
    static let legacyRecordingsSwept = "legacyRecordingsSwept"
    /// The window's page last shown, a `Page` raw value.
    static let page = "windowPage"
    /// The Settings page's tab last shown, a `SettingsTab` raw value.
    static let settingsTab = "settingsTab"
    /// The Dictionary page's sort last picked, a `DictionarySort` raw value.
    static let dictionarySort = "dictionarySort"
    /// Set once the guided first take is completed; the first launch window then returns only
    /// as Something changed.
    static let onboardingCompleted = "onboardingCompleted"
    /// Set once the first Fix a word is made, Once or Always; the Takes detail's hint under the
    /// text then never shows again.
    static let fixCompleted = "fixCompleted"
    /// Whether the menu bar icon shows, owned by `Presence`; on when unset.
    static let showsInMenuBar = "showsInMenuBar"
    /// Whether the app has a Dock icon, owned by `Presence`; on when unset.
    static let showsInDock = "showsInDock"
}
