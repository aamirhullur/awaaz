import Foundation
import Testing

// ADR 0013 D156
nonisolated enum E2EEnvironment {
    private static var environment: [String: String] { ProcessInfo.processInfo.environment }

    static var isEnabled: Bool { environment["AWAAZ_E2E"] == "1" }

    static var records: Bool { environment["AWAAZ_E2E_RECORD"] == "1" }

    // ADR 0013 D343
    static var isGitHubActions: Bool { environment["GITHUB_ACTIONS"] == "true" }

    // ADR 0013 D396
    static var onHostedRunner: Bool { hosted(environment) }

    static func hosted(_ environment: [String: String]) -> Bool {
        environment["GITHUB_ACTIONS"] == "true"
            && environment["RUNNER_ENVIRONMENT"] == "github-hosted"
    }

    static let packageRoot = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()

    static var appBundle: URL {
        if let path = environment["AWAAZ_E2E_APP"] { return URL(filePath: path) }
        return packageRoot.appending(path: ".build-e2e/dist/Awaaz E2E.app")
    }

    // ADR 0013 D352
    static var frontApp: URL {
        if let path = environment["AWAAZ_E2E_FRONT_APP"] { return URL(filePath: path) }
        return packageRoot.appending(path: ".build-e2e/dist/Awaaz E2E Front.app")
    }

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

    static let references = packageRoot.appending(
        path: "Tests/AwaazE2ETests/References", directoryHint: .isDirectory)

    // ADR 0013 D157
    static let bundleID = "com.razah.awaaz.e2e.dev"
}

extension Trait where Self == ConditionTrait {
    static var e2e: Self {
        .enabled(if: E2EEnvironment.isEnabled, "drives the app; run script/e2e.sh (AWAAZ_E2E=1)")
    }
}

extension Tag {
    // ADR 0013 D158
    @Tag static var keysToProcess: Self
}

struct E2EError: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) {
        self.description = description
    }
}
