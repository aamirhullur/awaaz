import os

/// A writer that yields the shaped text unchanged in one token; used until a model is chosen.
public struct PassthroughWriter: Writing {
    /// Creates a passthrough writer.
    public init() {}

    /// Yields `request.shaped` once and finishes.
    public func write(_ request: WriteRequest) -> AsyncThrowingStream<String, any Error> {
        Log.writing.debug("passthrough write of \(request.shaped.count) characters")
        return AsyncThrowingStream { continuation in
            continuation.yield(request.shaped)
            continuation.finish()
        }
    }
}
