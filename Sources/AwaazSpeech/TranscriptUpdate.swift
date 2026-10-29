/// The transcript so far: `committed` only grows, `volatile` is the tail that may still change.
public struct TranscriptUpdate: Sendable, Equatable {
    public var committed: String
    public var volatile: String
    /// For each word of `volatile`, the engine's lowest token confidence in it, 0 to 1, when the
    /// engine reports one (Unified's early words); empty otherwise.
    public var volatileConfidence: [Float]

    public init(committed: String, volatile: String, volatileConfidence: [Float] = []) {
        self.committed = committed
        self.volatile = volatile
        self.volatileConfidence = volatileConfidence
    }

    /// Committed and volatile text joined, for display.
    public var text: String { committed + volatile }
}
