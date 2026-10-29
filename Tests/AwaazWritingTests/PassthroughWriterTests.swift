import AwaazCore
import Testing

@testable import AwaazWriting

@Suite struct PassthroughWriterTests {
    @Test("the passthrough writer yields the shaped text once and finishes")
    func yieldsShapedOnce() async throws {
        let request = WriteRequest(
            shaped: "Ping Zovek about the cvix pane.", context: TakeContext())
        var tokens: [String] = []
        for try await token in PassthroughWriter().write(request) {
            tokens.append(token)
        }
        #expect(tokens == ["Ping Zovek about the cvix pane."])
    }

    @Test("the passthrough writer ignores mode, profile and context")
    func ignoresEverythingElse() async throws {
        let request = WriteRequest(
            shaped: "same text",
            mode: .rewrite(selection: "old"),
            profile: .terminal,
            context: TakeContext(selection: "old", clipboard: "noise"),
            vocabulary: ["x"],
            previousTake: "earlier")
        var tokens: [String] = []
        for try await token in PassthroughWriter().write(request) {
            tokens.append(token)
        }
        #expect(tokens == ["same text"])
    }
}
