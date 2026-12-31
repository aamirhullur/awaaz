import AppKit

// ADR 0004 D13
// ADR 0004 D16
enum GlobeKeyUsage: Int {
    // ADR 0004 D14
    case systemDefault = -1
    case doNothing = 0
    case changeInputSource
    case showEmojiAndSymbols
    case startDictation

    // ADR 0004 D15
    static let domain = "com.apple.HIToolbox"
    static let key = "AppleFnUsageType"
    static let settingsURL = "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"

    init(storedValue: Int?) {
        self = storedValue.flatMap { Self(rawValue: $0) } ?? .systemDefault
    }

    static func current() -> GlobeKeyUsage {
        GlobeKeyUsage(
            storedValue: UserDefaults(suiteName: domain)?.object(forKey: key) as? Int)
    }

    static func openSettings() {
        guard let url = URL(string: settingsURL) else { return }
        NSWorkspace.shared.open(url)
    }

    func rowState(openSettings: @escaping () -> Void) -> PermissionRowState {
        self == .doNothing
            ? .granted("Set to Do Nothing")
            : .action("Open Keyboard Settings", prominent: false, openSettings)
    }
}
