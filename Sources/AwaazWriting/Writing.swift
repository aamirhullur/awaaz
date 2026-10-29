/// A writer turns a request into a stream of text tokens; the stream finishes when the text is
/// complete. The passthrough writer and the model backends chosen in phase 1.5 sit behind it.
public protocol Writing: Sendable {
    /// Streams the written text for `request`, token by token.
    func write(_ request: WriteRequest) -> AsyncThrowingStream<String, any Error>
}
