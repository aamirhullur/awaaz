/// The transcript so far: `committed` only grows, `volatile` is the tail that may still change.
public struct TranscriptUpdate: Sendable, Equatable {
    public var committed: String
    public var volatile: String
    // ADR 0002 D176
    /// For each word of `volatile`, the engine's lowest token confidence in it, 0 to 1, or empty when the engine reports none.
    public var volatileConfidence: [Float]

    public init(committed: String, volatile: String, volatileConfidence: [Float] = []) {
        self.committed = committed
        self.volatile = volatile
        self.volatileConfidence = volatileConfidence
    }

    /// Committed and volatile text joined, for display.
    public var text: String { committed + volatile }
}
