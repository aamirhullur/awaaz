import AwaazCore
import AwaazTestSupport
import Foundation
import Testing

@testable import AwaazWriter
@testable import AwaazWriting

@Suite struct ModelWriterTests {
    private let selection = "the blorp plan it ships on Thursday I think"
    private var request: WriteRequest {
        WriteRequest(
            shaped: "make this firmer", mode: .rewrite(selection: selection),
            context: TakeContext(selection: selection))
    }

    private func writer(
        at file: URL? = URL(filePath: "/made-up/model.gguf"), saying reply: String,
        onRead: @escaping @Sendable () throws -> Void = {}
    ) -> ModelWriter {
        ModelWriter(
            WriterModel(
                locate: { file },
                load: { _ in ScriptedEngine(EngineLog(), reply: reply, onRead: onRead) },
                clock: TestClock(), pressure: { AsyncStream { _ in } }))
    }

    private func guarded(_ writer: ModelWriter) async -> GuardedWrite {
        await GuardedWriter(writer, clock: TestClock()).write(request)
    }

    @Test("the model's text is typed without the blank space around it")
    func writes() async {
        let write = await guarded(writer(saying: "\n The blorp plan ships Thursday. \n"))
        #expect(write == GuardedWrite(text: "The blorp plan ships Thursday.", fallback: nil))
    }

    @Test("with no model file the text stays as it was")
    func noModel() async {
        let write = await guarded(writer(at: nil, saying: "The blorp plan ships Thursday."))
        #expect(write == GuardedWrite(text: selection, fallback: .failed("noModel")))
    }

    @Test("an answer the token limit cut off is never typed")
    func cutOff() async {
        let write = await guarded(writer(saying: String(repeating: "a", count: 701)))
        #expect(write == GuardedWrite(text: selection, fallback: .failed("cutOff(limit: 700)")))
    }

    @Test("the guard's rules still judge what the model wrote")
    func rules() async {
        let write = await guarded(writer(saying: "Sure, the blorp plan ships Thursday."))
        #expect(write == GuardedWrite(text: selection, fallback: .rejected(.chatOpener)))
    }

    @Test("cancelling the write stops the model")
    func cancelled() async {
        let writer = writer(saying: "The blorp plan ships Thursday.") { cancelThisTask() }
        let request = request
        let write = Task { try await writer.write(request) }
        await #expect(throws: CancellationError.self) { try await write.value }
    }
}
