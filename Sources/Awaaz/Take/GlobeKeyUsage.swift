import AppKit

/// What macOS does when the Globe key is pressed on its own: System Settings, Keyboard, Press
/// Globe key to. Anything but Do Nothing fires on every release of an Fn take.
enum GlobeKeyUsage: Equatable {
    case doNothing
    case changeInputSource
    case showEmojiAndSymbols
    case startDictation
    /// The key is missing or holds a value this build does not know: the system default, which
    /// is not Do Nothing.
    case systemDefault

    /// The defaults domain and key System Settings writes the choice to.
    static let domain = "com.apple.HIToolbox"
    static let key = "AppleFnUsageType"
    /// The Keyboard pane, where Press Globe key to lives.
    static let settingsURL = "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"

    /// The choice for the stored integer: 0 Do Nothing, 1 Change Input Source, 2 Show Emoji and
    /// Symbols, 3 Start Dictation, nil or anything else the system default.
    init(storedValue: Int?) {
        self =
            switch storedValue {
            case 0: .doNothing
            case 1: .changeInputSource
            case 2: .showEmojiAndSymbols
            case 3: .startDictation
            default: .systemDefault
            }
    }

    /// The choice as the system has it now, read fresh from its defaults domain.
    static func current() -> GlobeKeyUsage {
        let stored = UserDefaults(suiteName: domain)?.object(forKey: key) as? Int
        return GlobeKeyUsage(storedValue: stored)
    }

    /// Opens System Settings at the Keyboard pane.
    static func openSettings() {
        guard let url = URL(string: settingsURL) else { return }
        NSWorkspace.shared.open(url)
    }

    /// The first launch window's Globe key row: done at Do Nothing, otherwise a way to the
    /// Keyboard pane.
    func rowState(openSettings: @escaping () -> Void) -> PermissionRowState {
        switch self {
        case .doNothing:
            .granted("Set to Do Nothing")
        case .changeInputSource, .showEmojiAndSymbols, .startDictation, .systemDefault:
            .action("Open Keyboard Settings", prominent: false, openSettings)
        }
    }
}
