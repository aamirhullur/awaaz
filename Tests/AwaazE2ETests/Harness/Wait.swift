import Foundation

/// Waits on a condition by polling it, never on a fixed sleep: the app answers through
/// Accessibility and the window server, which give no event to wait for from outside.
enum Wait {
    /// The poll interval: short, so a test runs about as fast as the app does.
    static let poll: Duration = .milliseconds(50)

    /// Returns once `condition` holds, or throws after `timeout`.
    static func until(
        _ what: @autoclosure () -> String, timeout: Duration = .seconds(5),
        _ condition: () throws -> Bool
    ) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while true {
            if (try? condition()) == true { return }
            guard clock.now < deadline else {
                throw E2EError("timed out after \(timeout) waiting for \(what())")
            }
            try await Task.sleep(for: poll)
        }
    }

    /// Returns the first value `produce` gives, or throws after `timeout`.
    static func value<T>(
        _ what: @autoclosure () -> String, timeout: Duration = .seconds(5),
        _ produce: () throws -> T?
    ) async throws -> T {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while true {
            if let value = try? produce() { return value }
            guard clock.now < deadline else {
                throw E2EError("timed out after \(timeout) waiting for \(what())")
            }
            try await Task.sleep(for: poll)
        }
    }
}
