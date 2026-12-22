/// What the model wrote for one prompt.
public struct ModelAnswer: Sendable, Equatable {
    /// The text it wrote.
    public var text: String
    /// Whether it came to its own end, false when the token limit cut it off.
    public var isWhole: Bool
}

/// Why the model gave no answer; it holds no words of the prompt, so it may be logged.
public enum WriterModelError: Error, Equatable {
    /// No model file is on this Mac.
    case noModel
    /// The file could not be loaded as this writer's model.
    case notLoaded
    /// The prompt, of this many tokens, leaves no room for the answer.
    case tooLong(tokens: Int)
    /// The answer reached this many tokens before its end.
    case cutOff(limit: Int)
    /// llama.cpp stopped with this code.
    case stopped(code: Int32)
}
