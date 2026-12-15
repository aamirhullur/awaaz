import Foundation
import Testing

// ADR 0013 D425
enum Runner {
    nonisolated static let isGitHub =
        ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true"
}
