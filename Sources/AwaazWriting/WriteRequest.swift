import AwaazCore

/// One call to the writer: the shaped text plus everything the prompt is built from.
public struct WriteRequest: Sendable, Equatable {
    /// The transcript after the shaping pass.
    public var shaped: String
    /// Dictate, raw or rewrite; raw never reaches a writer.
    public var mode: TakeMode = .dictate
    /// The profile of the app the text is going into.
    public var profile: AppProfile = .default
    /// What was on screen when the take started.
    public var context: TakeContext
    /// Personal dictionary words the writer must spell this way.
    public var vocabulary: [String] = []
    /// The previous take's text when this take continues it.
    public var previousTake: String?
}
