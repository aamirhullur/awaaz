import AwaazCore
import Synchronization

// ADR 0008 D137
/// Wraps a writer so a failure, a refusal, a slow writer or a bad write leaves the text unchanged.
public struct GuardedWriter<Inner: Writer, C: Clock<Duration>>: Sendable {
    private let inner: Inner
    private let clock: C
    private let flight = Flight()

    /// Guards `inner`, timing it on `clock`.
    public init(_ inner: Inner, clock: C) {
        self.inner = inner
        self.clock = clock
    }

    /// The writer's text when every guard passes, else the text it worked on, unchanged.
    public func write(_ request: WriteRequest) async -> GuardedWrite {
        let input = request.material
        let bytes = input.utf8.count
        guard bytes <= WriterLimits.standard.maxInputBytes else {
            return GuardedWrite(unchanged: request, .tooLong(bytes: bytes))
        }
        guard !Task.isCancelled else {
            return GuardedWrite(unchanged: request, .cancelled)
        }
        guard !flight.flying.exchange(true, ordering: .acquiringAndReleasing) else {
            return GuardedWrite(unchanged: request, .busy)
        }
        switch await race(request, budget: WriterLimits.standard.budget(forBytes: bytes)) {
        case .answer(.write(let text)):
            if let rule = WriteRule.broken(by: text, input: input, mode: request.mode) {
                return GuardedWrite(unchanged: request, .rejected(rule))
            }
            return GuardedWrite(text: text, fallback: nil)
        case .answer(.answer(let text)):
            return GuardedWrite(unchanged: request, .answered(text))
        case .answer(.cannotApply(let reason)):
            return GuardedWrite(unchanged: request, .cannotApply(reason))
        case .fallback(let fallback):
            return GuardedWrite(unchanged: request, fallback)
        }
    }

    private func race(_ request: WriteRequest, budget: Duration) async -> Finish {
        let (finishes, line) = AsyncStream.makeStream(
            of: Finish.self, bufferingPolicy: .bufferingOldest(1))
        let writing = Task { [inner, flight] in
            let finish: Finish
            do {
                finish = .answer(try await inner.write(request))
            } catch {
                finish = .fallback(.failed(String(describing: error)))
            }
            flight.flying.store(false, ordering: .releasing)
            line.yield(finish)
        }
        let timing = Task { [clock] in
            guard (try? await clock.sleep(for: budget)) != nil else { return }
            line.yield(.fallback(.timedOut(budget)))
        }
        defer {
            writing.cancel()
            timing.cancel()
        }
        return await finishes.first { _ in true } ?? .fallback(.cancelled)
    }
}

extension GuardedWriter where C == ContinuousClock {
    /// Guards `inner` on the continuous clock.
    public init(_ inner: Inner) {
        self.init(inner, clock: ContinuousClock())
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
    case fallback(WriterFallback)
}

private final class Flight: Sendable {
    let flying = Atomic(false)
}
