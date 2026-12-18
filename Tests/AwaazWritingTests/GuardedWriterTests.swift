import AwaazCore
import AwaazTestSupport
import Synchronization
import Testing

@testable import AwaazWriting

@Suite struct GuardedWriterTests {
    private let shaped = "send the blorp report to Quessa by 4"
    private var request: WriteRequest { WriteRequest(shaped: shaped, context: TakeContext()) }
    private var budget: Duration { WriterLimits.standard.budget(forBytes: shaped.utf8.count) }

    private func guarded(
        _ reply: ScriptedWriter.Reply, clock: TestClock = TestClock()
    )
        -> GuardedWriter<ScriptedWriter, TestClock>
    {
        GuardedWriter(ScriptedWriter(reply), clock: clock)
    }

    @Test("a write that passes every rule is typed")
    func passingWrite() async {
        let result = await guarded(.write("Send the blorp report to Quessa by 4.")).write(request)
        #expect(
            result == GuardedWrite(text: "Send the blorp report to Quessa by 4.", fallback: nil))
    }

    @Test("a writer that hangs past its budget types the shaped text")
    func hang() async {
        let clock = TestClock()
        let writer = guarded(.hang, clock: clock)
        let request = request
        let write = Task { await writer.write(request) }
        await clock.untilSleeping(until: clock.now.advanced(by: budget))
        await clock.advance(by: budget)
        #expect(await write.value == GuardedWrite(text: shaped, fallback: .timedOut(budget)))
    }

    @Test("a writer that ignores cancellation still cannot hold the take past its budget")
    func stubbornHang() async {
        let clock = TestClock()
        let stubborn = Stubborn()
        let writer = GuardedWriter(stubborn, clock: clock)
        let request = request
        let write = Task { await writer.write(request) }
        await clock.untilSleeping(until: clock.now.advanced(by: budget))
        await clock.advance(by: budget)
        #expect(await write.value == GuardedWrite(text: shaped, fallback: .timedOut(budget)))
        stubborn.release()
    }

    @Test("a writer that throws types the shaped text")
    func error() async {
        let result = await guarded(.failure("model fell over")).write(request)
        let message = String(describing: ScriptedWriter.Failure(message: "model fell over"))
        #expect(result == GuardedWrite(text: shaped, fallback: .failed(message)))
    }

    @Test("an over-long write types the shaped text")
    func overLong() async {
        let result = await guarded(.overLong).write(request)
        #expect(result == GuardedWrite(text: shaped, fallback: .rejected(.length)))
    }

    @Test("a refusal types the shaped text")
    func refusal() async {
        let result = await guarded(.cannotApply("not a dictation")).write(request)
        #expect(result == GuardedWrite(text: shaped, fallback: .cannotApply("not a dictation")))
    }

    @Test("an answer is never typed")
    func answer() async {
        let result = await guarded(.answer("Quessa is out today.")).write(request)
        #expect(result == GuardedWrite(text: shaped, fallback: .answered("Quessa is out today.")))
    }

    @Test("a failed rewrite leaves the selection as it was, never types the instruction")
    func failedRewrite() async {
        let selection = "the grommet plan ships Thursday"
        let request = WriteRequest(
            shaped: "make this sound firmer", mode: .rewrite(selection: selection),
            context: TakeContext(selection: selection))
        let result = await guarded(.cannotApply("no")).write(request)
        #expect(result == GuardedWrite(text: selection, fallback: .cannotApply("no")))
    }

    @Test("a writer's own cancellation error is a failure, not a cancelled take")
    func writerCancellationIsFailure() async {
        let result = await GuardedWriter(SelfCancelling(), clock: TestClock()).write(request)
        let message = String(describing: CancellationError())
        #expect(result == GuardedWrite(text: shaped, fallback: .failed(message)))
    }

    @Test("input over the size cap skips the writer")
    func tooLong() async {
        let long = String(repeating: "vell ", count: 1100)
        let result = await guarded(.hang).write(WriteRequest(shaped: long, context: TakeContext()))
        #expect(result == GuardedWrite(text: long, fallback: .tooLong(bytes: long.utf8.count)))
    }

    @Test("cancelling the take types the shaped text at once")
    func cancellation() async {
        let clock = TestClock()
        let writer = guarded(.hang, clock: clock)
        let request = request
        let write = Task { await writer.write(request) }
        await clock.untilSleeping(until: clock.now.advanced(by: budget))
        write.cancel()
        #expect(await write.value == GuardedWrite(text: shaped, fallback: .cancelled))
    }

    @Test("a take cancelled before the writer starts types the shaped text")
    func cancelledBeforeStart() async {
        let writer = guarded(.hang)
        let request = request
        let write = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await writer.write(request)
        }
        #expect(await write.value == GuardedWrite(text: shaped, fallback: .cancelled))
    }

    @Test("a write while an earlier one still runs falls back at once")
    func busy() async {
        let clock = TestClock()
        let writer = guarded(.hang, clock: clock)
        let request = request
        let first = Task { await writer.write(request) }
        await clock.untilSleeping(until: clock.now.advanced(by: budget))
        let outcome = Outcome()
        let second = Task { outcome.land(await writer.write(request)) }
        #expect(await eventually { outcome.landed != nil })
        second.cancel()
        first.cancel()
        await second.value
        #expect(outcome.landed == GuardedWrite(text: shaped, fallback: .busy))
        #expect(await first.value == GuardedWrite(text: shaped, fallback: .cancelled))
    }

    @Test("a take after a timeout is busy until the timed-out writer returns, then runs")
    func busyAfterTimeout() async {
        let clock = TestClock()
        let stubborn = Stubborn()
        let writer = GuardedWriter(stubborn, clock: clock)
        let request = request
        let first = Task { await writer.write(request) }
        await clock.untilSleeping(until: clock.now.advanced(by: budget))
        await clock.advance(by: budget)
        #expect(await first.value == GuardedWrite(text: shaped, fallback: .timedOut(budget)))
        #expect(await writer.write(request) == GuardedWrite(text: shaped, fallback: .busy))
        stubborn.release()
        #expect(await eventually { await writer.write(request).fallback != .busy })
        #expect(await writer.write(request) == GuardedWrite(text: shaped, fallback: nil))
    }

    @Test("a take cancelled before it reaches the guard never starts the writer")
    func cancelledOnEntry() async {
        let clock = TestClock()
        let stubborn = Stubborn()
        let writer = GuardedWriter(stubborn, clock: clock)
        let request = request
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await writer.write(request)
        }
        #expect(await cancelled.value == GuardedWrite(text: shaped, fallback: .cancelled))
        let next = Task { await writer.write(request) }
        #expect(await eventually { clock.sleeping == 1 })
        await clock.advance(by: budget)
        #expect(await next.value == GuardedWrite(text: shaped, fallback: .timedOut(budget)))
        #expect(stubborn.calls == 1)
        stubborn.release()
    }

    @Test("a write after an earlier one finished runs the writer")
    func afterFinished() async {
        let writer = guarded(.write("Send the blorp report to Quessa by 4."))
        let expected = GuardedWrite(text: "Send the blorp report to Quessa by 4.", fallback: nil)
        #expect(await writer.write(request) == expected)
        #expect(await writer.write(request) == expected)
    }

    @Test(
        "the budget grows with the input and stops at its cap",
        arguments: [(0, 4000), (500, 6000), (1250, 9000), (5000, 9000)])
    func budgetGrows(bytes: Int, milliseconds: Int) {
        #expect(WriterLimits.standard.budget(forBytes: bytes) == .milliseconds(milliseconds))
    }
}

private final class Stubborn: Writer, Sendable {
    private struct State {
        var released = false
        var calls = 0
        var waiting: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())

    var calls: Int { state.withLock { $0.calls } }

    func write(_ request: WriteRequest) async throws -> WriterAnswer {
        await withCheckedContinuation { continuation in
            let released = state.withLock { state -> Bool in
                state.calls += 1
                if !state.released { state.waiting.append(continuation) }
                return state.released
            }
            if released { continuation.resume() }
        }
        return .write(request.shaped)
    }

    func release() {
        let waiting = state.withLock { state in
            state.released = true
            defer { state.waiting = [] }
            return state.waiting
        }
        for continuation in waiting { continuation.resume() }
    }
}

private final class Outcome: Sendable {
    private let value = Mutex<GuardedWrite?>(nil)

    var landed: GuardedWrite? { value.withLock { $0 } }

    func land(_ write: GuardedWrite) {
        value.withLock { $0 = write }
    }
}

private struct SelfCancelling: Writer {
    func write(_ request: WriteRequest) async throws -> WriterAnswer {
        throw CancellationError()
    }
}
