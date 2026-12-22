import AwaazWriting
import Foundation

// ADR 0020 D11
/// Writes with the model on this Mac. Callers go through `GuardedWriter`, which checks each write.
public struct ModelWriter: Writer {
    static let limit = 700

    private let model: WriterModel

    /// Creates a writer that answers with `model`.
    public init(_ model: WriterModel) {
        self.model = model
    }

    public func write(_ request: WriteRequest) async throws -> WriterAnswer {
        let answer = try await model.answer(
            PromptBuilder().prompt(for: request), upTo: Self.limit)
        guard answer.isWhole else { throw WriterModelError.cutOff(limit: Self.limit) }
        return .write(answer.text.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
