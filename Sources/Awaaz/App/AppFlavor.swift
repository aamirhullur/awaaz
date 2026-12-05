import AppKit
import AwaazCore
import Foundation

// ADR 0010 D2
nonisolated enum AppFlavor: Sendable, Equatable {
    case prod
    case dev
    // ADR 0010 D3
    case unbundled

    static let prodBundleID = DataFolder.awaaz.bundleID

    static let current = AppFlavor(bundleID: Bundle.main.bundleIdentifier)

    // ADR 0017 D24
    static func isAwaaz(_ bundleID: String) -> Bool {
        bundleID == prodBundleID || bundleID.hasPrefix(prodBundleID + ".")
    }

    // ADR 0013 D12
    static let shown: AppFlavor = E2EMode.isE2EBundle ? .prod : current

    init(bundleID: String?) {
        switch bundleID {
        case nil: self = .unbundled
        case let id? where id.hasSuffix(".dev"): self = .dev
        default: self = .prod
        }
    }

    var dataFolderName: String {
        switch self {
        case .prod: DataFolder.awaaz.name
        case .dev: DataFolder.awaazDev.name
        case .unbundled: "Awaaz-dev"
        }
    }

    // ADR 0004 D1
    var defaultSettings: Settings {
        switch self {
        case .prod, .unbundled: Settings()
        case .dev: Settings(hotkey: .rightOption)
        }
    }

    // ADR 0010 D4
    var windowTitle: String {
        self == .dev ? "Awaaz Dev" : "awaaz"
    }

    func windowTitle(_ title: String) -> String {
        self == .dev ? "\(title) - Awaaz Dev" : title
    }

    var tag: String? {
        self == .dev ? "DEV" : nil
    }

    // ADR 0004 D2
    func yieldsHotkey(_ hotkey: Settings.Hotkey) -> Bool {
        guard self == .dev, !E2EMode.isActive,
            !NSRunningApplication.runningApplications(withBundleIdentifier: Self.prodBundleID)
                .isEmpty,
            let prodDefaults = UserDefaults(suiteName: Self.prodBundleID)
        else { return false }
        return Settings.load(from: prodDefaults).hotkey == hotkey
    }
}
