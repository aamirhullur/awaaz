// ADR 0017 D1
/// The pieces of a call waiting to be heard, from both tracks in the order they started, holding at most `limit` seconds of audio.
public struct PieceQueue: Sendable {
    /// One stretch of one track, cut at the speaker's pauses, waiting to be heard.
    public struct Piece: Sendable, Equatable {
        public let track: Track
        /// Seconds from the meeting's start to its first sample.
        public let start: Double
        /// Its samples, mono, at the rate it was cut at.
        public let samples: [Float]
        /// How long it lasts, in seconds.
        public let duration: Double
        /// The RMS of its voiced stretches, to tell the call's echo from the person.
        public let level: Float

        /// Creates a piece.
        public init(track: Track, start: Double, samples: [Float], duration: Double, level: Float) {
            self.track = track
            self.start = start
            self.samples = samples
            self.duration = duration
            self.level = level
        }

        /// Seconds from the meeting's start to its end.
        public var end: Double { start + duration }
    }

    // ADR 0017 D2
    /// The most audio the queue holds, in seconds: about 19 MB at 16 kHz. Past it the oldest pieces are dropped unheard.
    public static let limit: Double = 300

    /// The pieces, oldest start first.
    public private(set) var pieces: [Piece] = []
    /// The seconds of audio queued.
    public private(set) var seconds: Double = 0

    /// Creates an empty queue.
    public init() {}

    /// Whether no piece waits.
    public var isEmpty: Bool { pieces.isEmpty }

    /// Adds a piece in start order and returns the oldest pieces dropped to keep within `limit`, oldest first.
    public mutating func add(_ piece: Piece) -> [Piece] {
        let index = pieces.lastIndex { $0.start <= piece.start }.map { $0 + 1 } ?? 0
        pieces.insert(piece, at: index)
        seconds += piece.duration
        var dropped: [Piece] = []
        while seconds > Self.limit, pieces.count > 1 {
            let oldest = pieces.removeFirst()
            seconds -= oldest.duration
            dropped.append(oldest)
        }
        return dropped
    }

    /// Takes the oldest piece out.
    public mutating func next() -> Piece? {
        guard !pieces.isEmpty else { return nil }
        let piece = pieces.removeFirst()
        seconds -= piece.duration
        return piece
    }

    // ADR 0017 D3
    /// Puts a piece taken out back at the front, to be heard next, as after a press took the recognizer back mid-piece.
    public mutating func putBack(_ piece: Piece) {
        pieces.insert(piece, at: 0)
        seconds += piece.duration
    }

    /// The start of the oldest piece of `track` waiting, or nil when none waits.
    public func oldestStart(of track: Track) -> Double? {
        pieces.first { $0.track == track }?.start
    }

    /// Takes every piece out, oldest first.
    public mutating func removeAll() -> [Piece] {
        defer {
            pieces = []
            seconds = 0
        }
        return pieces
    }
}
