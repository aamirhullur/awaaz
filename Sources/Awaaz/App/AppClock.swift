import Foundation

// ADR 0013 D11
nonisolated enum AppClock {
    struct Frozen: Sendable {
        let now: Date
        let calendar: Calendar
    }

    @TaskLocal static var frozen: Frozen?

    static var now: Date {
        frozen?.now ?? .now
    }

    static var calendar: Calendar {
        frozen?.calendar ?? .current
    }

    static var isFrozen: Bool {
        frozen != nil
    }

    static func now(or date: Date) -> Date {
        frozen?.now ?? date
    }

    static func freeze<Result>(
        at now: Date, calendar: Calendar = .current, _ work: () async throws -> Result
    ) async rethrows -> Result {
        try await $frozen.withValue(Frozen(now: now, calendar: calendar), operation: work)
    }
}
