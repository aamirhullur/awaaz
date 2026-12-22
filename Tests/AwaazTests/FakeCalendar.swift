import AwaazMeetings
import Foundation
import Synchronization

@testable import Awaaz

// ADR 0017 D29
nonisolated final class FakeCalendar: MeetingCalendar {
    private struct State {
        var access: CalendarAccess
        var asked = 0
        var checked = 0
        var answered = 0
        var cancelled = 0
        var reads: [ClosedRange<Date>] = []
        var offs: [Set<String>] = []
        var accounts: [CalendarAccount]
        var changes: [AsyncStream<Void>.Continuation] = []
        var holds = false
        var held: [CheckedContinuation<Void, Never>] = []
        var heldWaiters: [(count: Int, waiter: CheckedContinuation<Void, Never>)] = []
        var answerWaiters: [(count: Int, waiter: CheckedContinuation<Void, Never>)] = []
    }

    private let state: Mutex<State>
    private let answer: CalendarAccess
    private let events: @Sendable (Date) -> [CalendarEvent]

    init(
        access: CalendarAccess, answer: CalendarAccess = .granted,
        accounts: [CalendarAccount] = [],
        events: @escaping @Sendable (Date) -> [CalendarEvent] = { _ in [] }
    ) {
        state = Mutex(State(access: access, accounts: accounts))
        self.answer = answer
        self.events = events
    }

    var asked: Int { state.withLock { $0.asked } }
    var checked: Int { state.withLock { $0.checked } }
    var answered: Int { state.withLock { $0.answered } }
    var cancelled: Int { state.withLock { $0.cancelled } }
    var reads: [ClosedRange<Date>] { state.withLock { $0.reads } }
    var offs: [Set<String>] { state.withLock { $0.offs } }
    var waiting: Int { state.withLock { $0.held.count } }

    func access() async -> CalendarAccess {
        state.withLock { state in
            state.checked += 1
            return state.access
        }
    }

    func requestAccess() async -> CalendarAccess {
        state.withLock { state in
            state.asked += 1
            if state.access == .undecided { state.access = answer }
            return state.access
        }
    }

    // ADR 0017 D63
    func accounts() async -> [CalendarAccount] {
        state.withLock { $0.access == .granted ? $0.accounts : [] }
    }

    // ADR 0017 D63
    func changes() -> AsyncStream<Void> {
        let (changes, change) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        state.withLock { $0.changes.append(change) }
        change.yield()
        return changes
    }

    func sync(_ accounts: [CalendarAccount]) {
        let changes = state.withLock { state in
            state.accounts = accounts
            return state.changes
        }
        for change in changes { change.yield() }
    }

    // ADR 0017 D63
    func allow(_ access: CalendarAccess) {
        let changes = state.withLock { state in
            state.access = access
            return state.changes
        }
        for change in changes { change.yield() }
    }

    func events(from start: Date, to end: Date, off: Set<String>) async -> [CalendarEvent] {
        let holds = state.withLock { state in
            state.reads.append(start...end)
            state.offs.append(off)
            return state.holds
        }
        if holds {
            await withTaskCancellationHandler {
                await withCheckedContinuation { waiter in
                    let (waits, reached) = state.withLock {
                        state -> (Bool, [CheckedContinuation<Void, Never>]) in
                        guard state.holds else { return (false, []) }
                        state.held.append(waiter)
                        return (true, Self.reached(state.held.count, of: &state.heldWaiters))
                    }
                    if !waits { waiter.resume() }
                    for waiter in reached { waiter.resume() }
                }
            } onCancel: {
                state.withLock { $0.cancelled += 1 }
            }
        }
        defer {
            let reached = state.withLock { state -> [CheckedContinuation<Void, Never>] in
                state.answered += 1
                return Self.reached(state.answered, of: &state.answerWaiters)
            }
            for waiter in reached { waiter.resume() }
        }
        return events(start).filter { event in event.calendarID.map { !off.contains($0) } ?? true }
    }

    // ADR 0013 D435
    func untilWaiting(_ count: Int = 1) async {
        await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
            let reached = state.withLock { state -> Bool in
                guard state.held.count < count else { return true }
                state.heldWaiters.append((count: count, waiter: waiter))
                return false
            }
            if reached { waiter.resume() }
        }
    }

    // ADR 0013 D435
    func untilAnswered(_ count: Int = 1) async {
        await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
            let reached = state.withLock { state -> Bool in
                guard state.answered < count else { return true }
                state.answerWaiters.append((count: count, waiter: waiter))
                return false
            }
            if reached { waiter.resume() }
        }
    }

    private static func reached(
        _ count: Int, of waiters: inout [(count: Int, waiter: CheckedContinuation<Void, Never>)]
    ) -> [CheckedContinuation<Void, Never>] {
        defer { waiters.removeAll { $0.count <= count } }
        return waiters.filter { $0.count <= count }.map(\.waiter)
    }

    func hold() {
        state.withLock { $0.holds = true }
    }

    func release() {
        let held = state.withLock { state in
            state.holds = false
            defer { state.held.removeAll() }
            return state.held
        }
        for waiter in held { waiter.resume() }
    }
}
