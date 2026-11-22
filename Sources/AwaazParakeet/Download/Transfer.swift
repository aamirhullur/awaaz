import Foundation

// ADR 0014 D23
enum Transfer {
    enum Event: Sendable {
        // ADR 0014 D24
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

    static func rangeStart(_ header: String?) -> Int64? {
        guard let header, header.hasPrefix("bytes ") else { return nil }
        return header.dropFirst("bytes ".count).split(separator: "-").first.flatMap {
            Int64($0)
        }
    }

    // ADR 0014 D25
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
