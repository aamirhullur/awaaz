import AwaazTestSupport
import Foundation
import Synchronization
import Testing

@testable import AwaazWriter
@testable import AwaazWriting

private final class Pressure: Sendable {
    private let warn = Mutex<AsyncStream<Void>.Continuation?>(nil)

    func warnings() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self)
        warn.withLock { $0 = continuation }
        return stream
    }

    func rise() {
        warn.withLock { _ = $0?.yield() }
    }
}

@Suite struct WriterModelTests {
    private let log = EngineLog()
    private let clock = TestClock()
    private let pressure = Pressure()

    private func model(
        at file: URL? = URL(filePath: "/made-up/model.gguf"),
        onRead: @escaping @Sendable () throws -> Void = {}
    ) -> WriterModel {
        WriterModel(
            locate: { file }, load: { [log] _ in ScriptedEngine(log, onRead: onRead) },
            clock: clock, pressure: { [pressure] in pressure.warnings() })
    }

    private func prompt(_ user: String) -> WriterPrompt {
        WriterPrompt(system: "Say it back.", user: user, nonce: "0a1b2c3d")
    }

    @Test("the model loads when first needed, and once for many answers")
    func loadsOnce() async throws {
        let model = model()
        #expect(log.seen.loads == 0)
        try await model.prepare()
        #expect(log.seen.loads == 1)
        #expect(try await model.answer(prompt("one"), upTo: 9).text == "one")
        #expect(try await model.answer(prompt("two"), upTo: 9).text == "two")
        #expect(log.seen.loads == 1)
    }

    @Test("prompts sent together are answered one at a time, none mixed with another")
    func oneAtATime() async throws {
        let model = model()
        let asked = (0..<8).map { String(repeating: "\($0)", count: 300) }
        let answers = try await withThrowingTaskGroup(of: String.self) { group in
            for text in asked {
                group.addTask { try await model.answer(prompt(text), upTo: 400).text }
            }
            return try await group.reduce(into: Set<String>()) { $0.insert($1) }
        }
        #expect(answers == Set(asked))
        #expect(log.seen.loads == 1)
    }

    @Test("with no model file nothing loads and the caller gets an error")
    func missingFile() async {
        let model = model(at: nil)
        await #expect(throws: WriterModelError.noModel) { try await model.prepare() }
        await #expect(throws: WriterModelError.noModel) {
            try await model.answer(prompt("one"), upTo: 9)
        }
        #expect(log.seen.loads == 0)
        #expect(clock.sleeping == 0)
    }

    @Test("a load that failed is tried again by the next answer")
    func failedLoad() async throws {
        let tries = Mutex(0)
        let model = WriterModel(
            locate: { URL(filePath: "/made-up/model.gguf") },
            load: { [log] _ in
                let first = tries.withLock {
                    $0 += 1
                    return $0 == 1
                }
                if first { throw WriterModelError.notLoaded }
                return ScriptedEngine(log)
            }, clock: clock, pressure: { [pressure] in pressure.warnings() })
        await #expect(throws: WriterModelError.notLoaded) {
            try await model.answer(prompt("one"), upTo: 9)
        }
        #expect(try await model.answer(prompt("one"), upTo: 9).text == "one")
    }

    @Test("a model nobody uses is let go, whether it answered or was only loaded ahead")
    func letGoWhenUnused() async throws {
        let model = model()
        for (round, use) in ["prepare", "answer"].enumerated() {
            if use == "prepare" {
                try await model.prepare()
            } else {
                _ = try await model.answer(prompt("one"), upTo: 9)
            }
            #expect(log.seen.loads == round + 1)
            await clock.untilSleeping(until: clock.now.advanced(by: WriterModel.keptFor))
            await clock.advance(by: WriterModel.keptFor - .seconds(1))
            #expect(log.seen.freed == round)
            await clock.advance(by: .seconds(1))
            #expect(await eventually { log.seen.freed == round + 1 })
        }
    }

    @Test("a later answer keeps the model, counting from that answer")
    func keptWhileUsed() async throws {
        let model = model()
        let half = WriterModel.keptFor / 2
        _ = try await model.answer(prompt("one"), upTo: 9)
        await clock.untilSleeping(until: clock.now.advanced(by: WriterModel.keptFor))
        await clock.advance(by: half)
        _ = try await model.answer(prompt("two"), upTo: 9)
        let due = clock.now.advanced(by: WriterModel.keptFor)
        await clock.untilSleeping(until: due)
        #expect(await eventually { clock.deadlines == [due] })
        await clock.advance(by: half)
        _ = try await model.answer(prompt("three"), upTo: 9)
        #expect(log.seen.loads == 1)
        #expect(log.seen.freed == 0)
    }

    @Test("when memory runs short the answer in hand ends, then the model goes at once")
    func memoryPressure() async throws {
        let model = model()
        let answer = try await model.answer(prompt("keep"), upTo: 9) { [pressure] in
            if $0 == "k" { pressure.rise() }
        }
        #expect(answer == ModelAnswer(text: "keep", isWhole: true))
        #expect(await eventually { log.seen.freed == 1 })
        #expect(await eventually { clock.sleeping == 0 })
        #expect(try await model.answer(prompt("again"), upTo: 9).text == "again")
        #expect(log.seen.loads == 2)
    }

    @Test("the system's memory watch ends with its reader")
    func memoryWatchEnds() async {
        let reader = Task { for await _ in MemoryPressure.warnings() {} }
        reader.cancel()
        await reader.value
    }

    @Test("a cancelled answer stops at the next token, gives no text and keeps the model")
    func cancelledWhileWriting() async throws {
        let model = model()
        let asked = Task {
            try await model.answer(prompt("stop here"), upTo: 99) { _ in cancelThisTask() }
        }
        await #expect(throws: CancellationError.self) { try await asked.value }
        #expect(log.seen.reads == [9, 1])
        #expect(try await model.answer(prompt("next"), upTo: 9).text == "next")
        #expect(log.seen.loads == 1)
    }

    @Test("a cancelled answer stops while a long prompt is still being read")
    func cancelledWhileReading() async throws {
        let model = model { cancelThisTask() }
        let long = String(repeating: "a", count: 1_300)
        let asked = Task { try await model.answer(prompt(long), upTo: 9) }
        await #expect(throws: CancellationError.self) { try await asked.value }
        #expect(log.seen.reads == [512])
    }

    @Test("an answer cancelled before its turn never loads the model")
    func cancelledBeforeItsTurn() async throws {
        let model = model()
        let asked = Task {
            cancelThisTask()
            return try await model.answer(prompt("one"), upTo: 9)
        }
        await #expect(throws: CancellationError.self) { try await asked.value }
        #expect(log.seen.loads == 0)
    }

    @Test("a model that failed an answer is let go, and the next answer loads it afresh")
    func failedAnswer() async throws {
        let model = model { [log] in
            if log.seen.loads == 1 { throw WriterModelError.stopped(code: -3) }
        }
        await #expect(throws: WriterModelError.stopped(code: -3)) {
            try await model.answer(prompt("one"), upTo: 9)
        }
        #expect(log.seen.freed == 1)
        #expect(try await model.answer(prompt("one"), upTo: 9).text == "one")
        #expect(log.seen.loads == 2)
    }
}
