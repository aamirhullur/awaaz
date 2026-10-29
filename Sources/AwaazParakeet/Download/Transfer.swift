import Foundation

/// One HTTP or file transfer as a stream of what arrives: the response's status and the start
/// of the range it carries, then the body in the pieces URLSession hands over. The stream ends
/// with the transfer, throwing its error; ending the stream early cancels the transfer.
enum Transfer {
    enum Event: Sendable {
        /// The status, nil for a source that is not HTTP (file://), and the first byte of a
        /// 206's Content-Range.
        case response(status: Int?, rangeStart: Int64?)
        case data(Data)
    }

    static func events(
        for request: URLRequest, in configuration: URLSessionConfiguration
    ) -> AsyncThrowingStream<Event, any Error> {
        let (stream, continuation) = AsyncThrowingStream<Event, any Error>.makeStream()
        let relay = Relay(continuation: continuation)
        let session = URLSession(configuration: configuration, delegate: relay, delegateQueue: nil)
        let task = session.dataTask(with: request)
        continuation.onTermination = { _ in
            task.cancel()
            session.finishTasksAndInvalidate()
        }
        task.resume()
        return stream
    }

    /// The first byte of a `Content-Range: bytes <start>-<end>/<total>` header.
    static func rangeStart(_ header: String?) -> Int64? {
        guard let header, header.hasPrefix("bytes ") else { return nil }
        return header.dropFirst("bytes ".count).split(separator: "-").first.flatMap {
            Int64($0)
        }
    }

    /// The session's delegate, handing each callback to the stream; it holds nothing else.
    private final class Relay: NSObject, URLSessionDataDelegate, Sendable {
        let continuation: AsyncThrowingStream<Event, any Error>.Continuation

        init(continuation: AsyncThrowingStream<Event, any Error>.Continuation) {
            self.continuation = continuation
        }

        func urlSession(
            _ session: URLSession, dataTask: URLSessionDataTask,
            didReceive response: URLResponse
        ) async -> URLSession.ResponseDisposition {
            let http = response as? HTTPURLResponse
            continuation.yield(
                .response(
                    status: http?.statusCode,
                    rangeStart: rangeStart(http?.value(forHTTPHeaderField: "Content-Range"))))
            return .allow
        }

        func urlSession(
            _ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data
        ) {
            continuation.yield(.data(data))
        }

        func urlSession(
            _ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?
        ) {
            continuation.finish(throwing: error)
        }
    }
}
