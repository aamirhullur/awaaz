import Foundation
import Testing

// ADR 0013 D425
enum Runner {
    nonisolated static let isGitHub =
        ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true"
}

extension Trait where Self == ConditionTrait {
    // ADR 0013 D428
    nonisolated static var drawsInTime: Self {
        .enabled(
            if: !Runner.isGitHub,
            "GitHub's runner draws too slowly to land three frames inside the pill's growth; script/release.sh runs this on the Mac"
        )
    }
}
