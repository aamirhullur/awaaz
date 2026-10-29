import AwaazCore

/// One call to the writer: the shaped text plus everything the prompt is built from.
public struct WriteRequest: Sendable, Equatable {
    /// The transcript after the shaping pass.
    public var shaped: String
    /// Dictate, raw or rewrite; raw never reaches a writer.
    public var mode: TakeMode
    /// The profile of the app the text is going into.
    public var profile: AppProfile
    /// What was on screen when the take started.
    public var context: TakeContext
    /// Personal dictionary words the writer must spell this way.
    public var vocabulary: [String]
    /// The previous take's text when this take continues it.
    public var previousTake: String?

    /// Creates a request; the mode defaults to dictate and the profile to the default one.
    public init(
        shaped: String,
        mode: TakeMode = .dictate,
        profile: AppProfile = .default,
        context: TakeContext,
        vocabulary: [String] = [],
        previousTake: String? = nil
    ) {
        self.shaped = shaped
        self.mode = mode
        self.profile = profile
        self.context = context
        self.vocabulary = vocabulary
        self.previousTake = previousTake
    }
}
