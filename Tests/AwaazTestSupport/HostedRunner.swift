import Foundation

// ADR 0013 D396
public enum HostedRunner {
    public static var isCurrent: Bool { hosted(ProcessInfo.processInfo.environment) }

    public static func hosted(_ environment: [String: String]) -> Bool {
        environment["GITHUB_ACTIONS"] == "true"
            && environment["RUNNER_ENVIRONMENT"] == "github-hosted"
    }
}
