import AwaazCore

// ADR 0008 D133
/// Turns one write request into an answer, stopping when its task is cancelled.
public protocol Writer: Sendable {
    /// The writer's answer to `request`.
    func write(_ request: WriteRequest) async throws -> WriterAnswer
}

/// The three ways a writer can answer, so a question or a refusal is never typed into a field.
public enum WriterAnswer: Sendable, Equatable {
    /// Text to type in place of the shaped text.
    case write(String)
    /// A reply to show the person, never typed.
    case answer(String)
    /// The writer could not apply the request, with a short reason.
    case cannotApply(reason: String)
}

extension WriteRequest {
    /// The text the writer works on: the selection in a rewrite, the shaped text otherwise.
    var material: String {
        if case .rewrite(let selection) = mode { selection } else { shaped }
    }
}
