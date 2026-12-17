import AwaazCore

// ADR 0008 D138
/// A stand-in writer that gives one scripted reply to every request, for tests and the E2E app.
public struct ScriptedWriter: Writer {
    /// What the writer does with every request.
    public enum Reply: Sendable, Equatable {
        /// Writes this text.
        case write(String)
        /// Answers with this text instead of writing.
        case answer(String)
        /// Refuses, with this reason.
        case cannotApply(String)
        /// Throws `ScriptedWriter.Failure` with this message.
        case failure(String)
        /// Never answers; stops only when its task is cancelled.
        case hang
        /// Writes the input over and over, well past any sane length.
        case overLong
    }

    /// The error a `.failure` reply throws.
    public struct Failure: Error, Equatable {
        /// What went wrong, as scripted.
        public var message: String
    }

    private let reply: Reply

    /// Creates a writer that gives `reply` to every request.
    public init(_ reply: Reply) {
        self.reply = reply
    }

    public func write(_ request: WriteRequest) async throws -> WriterAnswer {
        switch reply {
        case .write(let text):
            return .write(text)
        case .answer(let text):
            return .answer(text)
        case .cannotApply(let reason):
            return .cannotApply(reason: reason)
        case .failure(let message):
            throw Failure(message: message)
        case .hang:
            try await Task.sleep(for: .seconds(1_000_000_000))
            throw CancellationError()
        case .overLong:
            let input = request.material
            var text = input
            while text.count <= input.count * 2 + 20 { text += " " + input }
            return .write(text)
        }
    }
}
