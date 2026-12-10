import AppKit
import Foundation

// ADR 0013 D352
enum FrontStandIn {
    static let bundleID = "com.razah.awaaz.e2e.front"
    static let windowTitle = "E2E stand-in"

    // ADR 0013 D416
    static func inFront<T>(
        field: String? = nil, _ body: () async throws -> T
    ) async throws -> T {
        let before = NSWorkspace.shared.frontmostApplication
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.createsNewApplicationInstance = true
        configuration.arguments =
            ["-ApplePersistenceIgnoreState", "YES"] + (field.map { ["--field", $0] } ?? [])
        let front = try await NSWorkspace.shared.openApplication(
            at: E2EEnvironment.frontApp, configuration: configuration)
        defer {
            front.forceTerminate()
            before?.activate()
        }
        try await Wait.until("the stand-in window in front") {
            SystemFocus.frontPID == front.processIdentifier
        }
        return try await body()
    }
}
