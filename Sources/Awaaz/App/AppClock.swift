import Foundation

// ADR 0013 D11
nonisolated enum AppClock {
    struct Frozen: Sendable {
        let now: Date
        let calendar: Calendar
    }

    @TaskLocal static var frozen: Frozen?

    static var now: Date {
        frozen?.now ?? tried ?? .now
    }

    static var calendar: Calendar {
        frozen?.calendar ?? .current
    }

    // ADR 0013 D29
    private static let shift: TimeInterval? = {
        guard E2EMode.tries else { return nil }
        let start = Date.now
        let shown = Calendar.current.date(bySettingHour: 16, minute: 48, second: 0, of: start)
        return shown?.timeIntervalSince(start)
    }()

    private static var tried: Date? { shift.map { Date.now.addingTimeInterval($0) } }

    static var isFrozen: Bool {
        frozen != nil
    }

    static func now(or date: Date) -> Date {
        frozen?.now ?? tried ?? date
    }

    static func freeze<Result>(
        at now: Date, calendar: Calendar = .current, _ work: () async throws -> Result
    ) async rethrows -> Result {
        try await $frozen.withValue(Frozen(now: now, calendar: calendar), operation: work)
    }
}
