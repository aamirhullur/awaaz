// ADR 0002 D183
/// Hears one piece of a meeting's audio with each word's time: the English engine in the app, fakes in tests.
public protocol PieceHearing: Sendable {
    /// Hears `samples`, 16 kHz mono and at most one run of the engine long, refusing at once with `alreadyRunning` while a take runs and with `modelsPreparing` before the engine is loaded; throws `CancellationError` once its task is cancelled.
    func hear(piece samples: [Float]) async throws -> HeardPiece
}
