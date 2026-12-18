import AwaazCore
import Synchronization

// ADR 0008 D137
/// Wraps a writer so a failure, a refusal, a slow writer or a bad write leaves the text unchanged.
public struct GuardedWriter<Inner: Writer, C: Clock<Duration>>: Sendable {
    private let inner: Inner
    private let clock: C
    private let limits: WriterLimits
    private let flight = Flight()

    /// Guards `inner`, timing it on `clock`.
    public init(_ inner: Inner, clock: C, limits: WriterLimits = .standard) {
        self.inner = inner
        self.clock = clock
        self.limits = limits
    }

    /// The writer's text when every guard passes, else the text it worked on, unchanged.
    public func write(_ request: WriteRequest) async -> GuardedWrite {
        let input = request.material
        let bytes = input.utf8.count
        guard bytes <= limits.maxInputBytes else {
            return GuardedWrite(unchanged: request, .tooLong(bytes: bytes))
        }
        guard !Task.isCancelled else {
            return GuardedWrite(unchanged: request, .cancelled)
        }
        guard flight.takeOff() else {
            return GuardedWrite(unchanged: request, .busy)
        }
        let budget = limits.budget(forBytes: bytes)
        switch await race(request, budget: budget) {
        case .answer(.write(let text)):
            if let rule = WriteRule.broken(
                by: text, input: input, mode: request.mode, limits: limits)
            {
                return GuardedWrite(unchanged: request, .rejected(rule))
            }
            return GuardedWrite(text: text, fallback: nil)
        case .answer(.answer(let text)):
            return GuardedWrite(unchanged: request, .answered(text))
        case .answer(.cannotApply(let reason)):
            return GuardedWrite(unchanged: request, .cannotApply(reason))
        case .failed(let message):
            return GuardedWrite(unchanged: request, .failed(message))
        case .timedOut:
            return GuardedWrite(unchanged: request, .timedOut(budget))
        case .cancelled:
            return GuardedWrite(unchanged: request, .cancelled)
        }
    }

    private func race(_ request: WriteRequest, budget: Duration) async -> Finish {
        let finishLine = FinishLine()
        let inner = inner
        let clock = clock
        let flight = flight
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                finishLine.park(continuation)
                finishLine.hold(
                    Task {
                        let finish: Finish
                        do {
                            finish = .answer(try await inner.write(request))
                        } catch {
                            finish = .failed(String(describing: error))
                        }
                        flight.land()
                        finishLine.finish(finish)
                    })
                finishLine.hold(
                    Task {
                        guard (try? await clock.sleep(for: budget)) != nil else { return }
                        finishLine.finish(.timedOut)
                    })
            }
        } onCancel: {
            finishLine.finish(.cancelled)
        }
    }
}

extension GuardedWriter where C == ContinuousClock {
    /// Guards `inner` on the continuous clock.
    public init(_ inner: Inner, limits: WriterLimits = .standard) {
        self.init(inner, clock: ContinuousClock(), limits: limits)
    }
}

/// What a guarded writer gives back: the text to type, and why the writer's own was not used.
public struct GuardedWrite: Sendable, Equatable {
    /// The text to type.
    public var text: String
    /// Why the writer's text is not used, nil when it is.
    public var fallback: WriterFallback?

    init(text: String, fallback: WriterFallback?) {
        self.text = text
        self.fallback = fallback
    }

    init(unchanged request: WriteRequest, _ fallback: WriterFallback) {
        self.init(text: request.material, fallback: fallback)
    }
}

/// Why a guarded writer kept the text unchanged, for the caller to log.
public enum WriterFallback: Sendable, Equatable {
    /// The input was over the size cap, so the writer never ran.
    case tooLong(bytes: Int)
    /// An earlier write was still running, so the writer never ran.
    case busy
    /// The writer did not answer within its budget.
    case timedOut(Duration)
    /// The caller's task was cancelled while the writer ran.
    case cancelled
    /// The writer threw, a `CancellationError` of its own included.
    case failed(String)
    /// The writer answered instead of writing.
    case answered(String)
    /// The writer could not apply the request.
    case cannotApply(String)
    /// The write broke a rule.
    case rejected(WriteRule)
}

private enum Finish: Sendable {
    case answer(WriterAnswer)
    case failed(String)
    case timedOut
    case cancelled
}

private final class Flight: Sendable {
    private let flying = Mutex(false)

    func takeOff() -> Bool {
        flying.withLock { flying in
            defer { flying = true }
            return !flying
        }
    }

    func land() {
        flying.withLock { $0 = false }
    }
}

private final class FinishLine: Sendable {
    private struct State {
        var continuation: CheckedContinuation<Finish, Never>?
        var finish: Finish?
        var tasks: [Task<Void, Never>] = []
    }

    private let state = Mutex(State())

    func park(_ continuation: CheckedContinuation<Finish, Never>) {
        let finish = state.withLock { state -> Finish? in
            guard let finish = state.finish else {
                state.continuation = continuation
                return nil
            }
            return finish
        }
        if let finish { continuation.resume(returning: finish) }
    }

    func hold(_ task: Task<Void, Never>) {
        let done = state.withLock { state -> Bool in
            if state.finish != nil { return true }
            state.tasks.append(task)
            return false
        }
        if done { task.cancel() }
    }

    func finish(_ finish: Finish) {
        let won = state.withLock {
            state -> (CheckedContinuation<Finish, Never>?, [Task<Void, Never>])? in
            guard state.finish == nil else { return nil }
            state.finish = finish
            defer {
                state.continuation = nil
                state.tasks = []
            }
            return (state.continuation, state.tasks)
        }
        guard let (continuation, tasks) = won else { return }
        continuation?.resume(returning: finish)
        for task in tasks { task.cancel() }
    }
}
