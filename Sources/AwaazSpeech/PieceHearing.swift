// ADR 0002 D183
/// Hears one piece of a meeting's audio with each word's time: the English engine in the app, fakes in tests.
public protocol PieceHearing: Sendable {
    /// Hears `samples`, 16 kHz mono and at most one run of the engine long, refusing at once with `alreadyRunning` while a take runs and with `modelsPreparing` before the engine is loaded; throws `CancellationError` once its task is cancelled.
    func hear(piece samples: [Float]) async throws -> HeardPiece
    /// Waits for a load of the engine already running, never starting one, and returns whether a piece can be heard: false at once when the engine is not loaded and no load runs.
    func piecesReady() async -> Bool
}
