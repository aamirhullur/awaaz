import AppKit
import AwaazCore
import Foundation

/// Which build is running. Awaaz is the app you dictate with, installed in /Applications by
/// script/release.sh; Awaaz Dev is the build script/build.sh and run.sh replace all day. They
/// differ in bundle id, so each has its own grants, settings and keychain, and in data folder,
/// so each has its own history, dictionary and enclave key. Dev listens on Right Option by
/// default and stands down when Awaaz holds the same key, so one press never records twice.
nonisolated enum AppFlavor: Sendable, Equatable {
    case prod
    case dev
    /// swift run and the test host, which have no bundle id.
    case unbundled

    /// Awaaz's bundle id; Dev's adds `.dev`.
    static let prodBundleID = "com.razah.awaaz"

    static let current = AppFlavor(bundleID: Bundle.main.bundleIdentifier)

    /// The flavor the windows show. Awaaz E2E is a Dev build under its own id; its icon names
    /// it, and its windows read as Awaaz's so the E2E suite's titles and references hold.
    static let shown: AppFlavor = E2EMode.isE2EBundle ? .prod : current

    init(bundleID: String?) {
        switch bundleID {
        case nil: self = .unbundled
        case let id? where id.hasSuffix(".dev"): self = .dev
        default: self = .prod
        }
    }

    /// The folder in Application Support that holds the database, the takes and the key.
    var dataFolderName: String {
        switch self {
        case .prod: "Awaaz"
        case .dev: "Awaaz Dev"
        case .unbundled: "Awaaz-dev"
        }
    }

    /// The settings before anything is stored: Dev starts on Right Option, so Fn stays Awaaz's.
    var defaultSettings: Settings {
        switch self {
        case .prod, .unbundled: Settings()
        case .dev: Settings(hotkey: .rightOption)
        }
    }

    /// The main window scene's title: the app's name in Awaaz Dev, so Mission Control, the
    /// Window menu and the app switcher never take its window for Awaaz's.
    var windowTitle: String {
        self == .dev ? "Awaaz Dev" : "awaaz"
    }

    /// A window titled `title` (a page, a Settings tab): as it is in Awaaz, with the app's name
    /// after it in Awaaz Dev.
    func windowTitle(_ title: String) -> String {
        self == .dev ? "\(title) - Awaaz Dev" : title
    }

    /// The tag beside the sidebar's wordmark, as DEV beside the menu bar icon: Dev only.
    var tag: String? {
        self == .dev ? "DEV" : nil
    }

    /// Whether this build should ignore a press of `hotkey`: it is Dev, and Awaaz is running on
    /// the same key. Read at every press, so changing either app's key takes effect at once. An
    /// E2E run never yields: its key is posted by its harness, never pressed.
    func yieldsHotkey(_ hotkey: Settings.Hotkey) -> Bool {
        guard self == .dev, !E2EMode.isActive,
            !NSRunningApplication.runningApplications(withBundleIdentifier: Self.prodBundleID)
                .isEmpty,
            let prodDefaults = UserDefaults(suiteName: Self.prodBundleID)
        else { return false }
        return Settings.load(from: prodDefaults).hotkey == hotkey
    }
}
