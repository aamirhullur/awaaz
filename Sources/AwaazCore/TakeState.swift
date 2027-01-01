/// Where a take is and what it holds, from the hotkey going down to the text being stored.
public struct TakeState: Sendable, Equatable {
    // ADR 0012 D27
    /// A take's steps, in order, named for the log.
    public enum Stage: String, Sendable {
        /// The hotkey is down and capture is starting; no words yet.
        case armed
        /// Words are streaming in.
        case recording
        /// The hotkey is up and the recognizer is flushing its final results.
        case finalizing
        /// The deterministic shaping pass is running on the raw transcript.
        case shaping
        case inserting
        case storing

        /// Whether the microphone still hears the take.
        public var records: Bool { self == .armed || self == .recording }
    }

    // ADR 0001 D83
    /// What Escape does to a take.
    public enum Escape: Sendable, Equatable {
        /// Nothing was said: it goes with nothing pasted or saved.
        case drop
        /// Its recording ends here, and it is heard out and saved, never pasted.
        case hearOut
        /// It goes on by itself, unpasted unless its text already landed.
        case keep
    }

    public private(set) var stage = Stage.armed
    public private(set) var context: TakeContext
    public private(set) var mode: TakeMode
    /// The text to show and in the end to store: the committed words, the transcript, then the shaped text.
    public private(set) var text = ""
    /// The tail of the live words that may still change.
    public private(set) var volatile = ""
    /// The whole transcript as heard.
    public private(set) var raw = ""
    // ADR 0001 D83
    /// Whether the person cancelled the take after words were heard: it is saved, and never pasted.
    public private(set) var isCancelled = false

    /// A take whose key just went down with this context and mode.
    public init(_ context: TakeContext, _ mode: TakeMode) {
        self.context = context
        self.mode = mode
    }

    // ADR 0006 D46
    /// Takes the press's context and mode, read once Awaaz's own panel gave the keys back.
    public mutating func read(_ context: TakeContext, _ mode: TakeMode) {
        guard stage.records || stage == .finalizing else { return }
        self.context = context
        self.mode = mode
    }

    /// Takes the live words so far.
    public mutating func hear(committed: String, volatile: String) {
        guard stage.records else { return }
        stage = .recording
        text = committed
        self.volatile = volatile
    }

    /// Ends the recording; false when it had ended.
    public mutating func release() -> Bool {
        guard stage.records else { return false }
        stage = .finalizing
        volatile = ""
        return true
    }

    // ADR 0001 D83
    /// Cancels the take, and says what becomes of it.
    public mutating func escape() -> Escape {
        guard stage != .storing else { return .keep }
        guard stage.records else {
            isCancelled = true
            return .keep
        }
        guard !(text + volatile).allSatisfy(\.isWhitespace) else { return .drop }
        isCancelled = true
        _ = release()
        return .hearOut
    }

    /// Takes the whole transcript; false, changing nothing, when nothing was heard.
    public mutating func transcribed(_ transcript: String) -> Bool {
        guard stage == .finalizing, !transcript.allSatisfy(\.isWhitespace) else { return false }
        stage = .shaping
        raw = transcript
        text = transcript
        return true
    }

    // ADR 0001 D60
    /// Takes the shaped text; false, changing nothing, when the shaping left nothing.
    public mutating func shaped(_ shaped: String) -> Bool {
        guard stage == .shaping, !shaped.allSatisfy(\.isWhitespace) else { return false }
        // ADR 0001 D83
        stage = isCancelled ? .storing : .inserting
        text = shaped
        return true
    }

    // ADR 0008 D154
    /// Takes the list laid out on lines of its own for the field it is about to be pasted into.
    public mutating func laidOut(_ list: String) {
        if stage == .inserting { text = list }
    }

    /// The insert is over, pasted or not.
    public mutating func inserted() {
        if stage == .inserting { stage = .storing }
    }
}
