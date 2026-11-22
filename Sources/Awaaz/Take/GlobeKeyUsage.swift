import AppKit

// ADR 0004 D13
enum GlobeKeyUsage: Equatable {
    case doNothing
    case changeInputSource
    case showEmojiAndSymbols
    case startDictation
    // ADR 0004 D14
    case systemDefault

    // ADR 0004 D15
    static let domain = "com.apple.HIToolbox"
    static let key = "AppleFnUsageType"
    static let settingsURL = "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"

    // ADR 0004 D16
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

    static func current() -> GlobeKeyUsage {
        let stored = UserDefaults(suiteName: domain)?.object(forKey: key) as? Int
        return GlobeKeyUsage(storedValue: stored)
    }

    static func openSettings() {
        guard let url = URL(string: settingsURL) else { return }
        NSWorkspace.shared.open(url)
    }

    func rowState(openSettings: @escaping () -> Void) -> PermissionRowState {
        switch self {
        case .doNothing:
            .granted("Set to Do Nothing")
        case .changeInputSource, .showEmojiAndSymbols, .startDictation, .systemDefault:
            .action("Open Keyboard Settings", prominent: false, openSettings)
        }
    }
}
