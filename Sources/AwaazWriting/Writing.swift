/// A writer turns a request into a stream of text tokens; the stream finishes when the text is complete.
public protocol Writing: Sendable {
    /// Streams the written text for `request`, token by token.
    func write(_ request: WriteRequest) -> AsyncThrowingStream<String, any Error>
}
