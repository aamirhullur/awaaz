import Foundation

// ADR 0013 D175
enum Wait {
    // ADR 0013 D176
    static let poll: Duration = .milliseconds(50)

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
