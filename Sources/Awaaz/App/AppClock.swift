import Foundation

/// The moment and calendar the windows' pages read the day from: now and the current calendar,
/// unless a test froze both for the work it runs. The freeze is a task local, so it reaches the
/// views a test renders and the models it builds inside `freeze(at:calendar:_:)`, and nothing
/// else running in the same process, such as another suite's tests.
nonisolated enum AppClock {
    /// A frozen moment and the calendar to read it with.
    struct Frozen: Sendable {
        let now: Date
        let calendar: Calendar
    }

    /// The freeze in force for the running task, if any.
    @TaskLocal static var frozen: Frozen?

    /// Now, or the frozen moment.
    static var now: Date {
        frozen?.now ?? .now
    }

    /// The current calendar, or the frozen one.
    static var calendar: Calendar {
        frozen?.calendar ?? .current
    }

    /// Whether a test froze the clock, so timers and blinks hold still.
    static var isFrozen: Bool {
        frozen != nil
    }

    /// `date` from a timeline, or the frozen moment while one is in force.
    static func now(or date: Date) -> Date {
        frozen?.now ?? date
    }

    /// Runs `work` with the clock frozen at `now`.
    static func freeze<Result>(
        at now: Date, calendar: Calendar = .current, _ work: () async throws -> Result
    ) async rethrows -> Result {
        try await $frozen.withValue(Frozen(now: now, calendar: calendar), operation: work)
    }
}
