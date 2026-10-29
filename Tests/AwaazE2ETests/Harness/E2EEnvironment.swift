import Foundation
import Testing

/// How an end-to-end run is set up, from the environment script/e2e.sh exports. Every test that
/// launches the app carries `.e2e`, so a plain `swift test` skips them and never opens a window.
/// An E2E run drives the app in the background: it is launched without activation and driven
/// only through Accessibility actions and attribute writes on its own elements, and through
/// keys posted to its process alone, never through the keyboard or mouse event stream.
nonisolated enum E2EEnvironment {
    private static var environment: [String: String] { ProcessInfo.processInfo.environment }

    /// Whether the run drives the app: AWAAZ_E2E=1.
    static var isEnabled: Bool { environment["AWAAZ_E2E"] == "1" }

    /// Whether screenshots replace the reference images instead of being compared with them:
    /// AWAAZ_E2E_RECORD=1.
    static var records: Bool { environment["AWAAZ_E2E_RECORD"] == "1" }

    /// The package's root, found from this file.
    static let packageRoot = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()

    /// The app under test: AWAAZ_E2E_APP, or the bundle script/e2e.sh builds.
    static var appBundle: URL {
        if let path = environment["AWAAZ_E2E_APP"] { return URL(filePath: path) }
        return packageRoot.appending(path: ".build-e2e/dist/Awaaz E2E.app")
    }

    /// Where this run's screenshots, throwaway folders and logs go: AWAAZ_E2E_ARTIFACTS, or a
    /// folder named for the moment the run started.
    static let artifacts: URL = {
        if let path = ProcessInfo.processInfo.environment["AWAAZ_E2E_ARTIFACTS"] {
            return URL(filePath: path, directoryHint: .isDirectory)
        }
        let stamp = Date.now.formatted(
            .iso8601.year().month().day().time(includingFractionalSeconds: false)
        )
        .replacing(":", with: "")
        return packageRoot.appending(
            path: ".build-e2e/artifacts/\(stamp)", directoryHint: .isDirectory)
    }()

    /// The reference images the screenshots are compared with.
    static let references = packageRoot.appending(
        path: "Tests/AwaazE2ETests/References", directoryHint: .isDirectory)

    /// The E2E bundle's id, which only this harness launches.
    static let bundleID = "com.razah.awaaz.e2e.dev"
}

extension Trait where Self == ConditionTrait {
    /// Runs the test only in an E2E run.
    static var e2e: Self {
        .enabled(if: E2EEnvironment.isEnabled, "drives the app; run script/e2e.sh (AWAAZ_E2E=1)")
    }
}

extension Tag {
    /// A test of behaviour that exists only as keys (arrow keys in a list, Return on a row,
    /// Escape and Tab in a sheet), posted to the app's process with `CGEvent.postToPid`. It
    /// may be flaky: an app in the background can drop such keys, and the test then skips.
    @Tag static var keysToProcess: Self
}

/// Why a step of an E2E test failed.
struct E2EError: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) {
        self.description = description
    }
}
