import Darwin
import Dispatch
import Foundation
import Synchronization

/// One connection to a running server: send requests, read the events it answers with.
public final class RemoteClient: Sendable {
    /// The events the server sends, in order, ending when the connection closes.
    public struct Events: AsyncSequence, Sendable {
        public typealias Element = Event

        let stream: AsyncThrowingStream<Event, any Error>
        let taken: @Sendable () -> Void

        /// Reads the next event; a caller that stops reading stops the client reading the socket.
        public struct AsyncIterator: AsyncIteratorProtocol {
            var base: AsyncThrowingStream<Event, any Error>.AsyncIterator
            let taken: @Sendable () -> Void

            /// The next event, or nil once the connection closed.
            public mutating func next(
                isolation actor: isolated (any Actor)? = #isolation
            ) async throws -> Event? {
                let event = try await base.next(isolation: actor)
                if event != nil { taken() }
                return event
            }
        }

        /// Starts reading the events.
        public func makeAsyncIterator() -> AsyncIterator {
            AsyncIterator(base: stream.makeAsyncIterator(), taken: taken)
        }
    }

    // ADR 0015 D5
    static let heldEvents = 1024

    /// The events the server sends, ending when the connection closes.
    public let events: Events
    private let socket: LineSocket

    /// Connects to the socket at path; throws notRunning when no server listens there.
    public convenience init(path: String) throws(RemoteError) {
        try self.init(path: path, heldEvents: Self.heldEvents)
    }

    init(
        path: String, heldEvents: Int, outboxLimit: Int = LineSocket.outboxLimit
    ) throws(RemoteError) {
        let fd = try Posix.streamSocket()
        do throws(RemoteError) {
            try Posix.connect(fd, to: path)
        } catch {
            Darwin.close(fd)
            throw error
        }
        let socket = LineSocket(
            fd: fd, queue: DispatchQueue(label: "awaaz.remote.client"), outboxLimit: outboxLimit,
            lineLimit: LineSocket.eventLineLimit)
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: Event.self)
        let waiting = Mutex(0)
        self.socket = socket
        events = Events(stream: stream) {
            waiting.withLock { count in
                count -= 1
                if count == heldEvents / 2 { socket.hold(false) }
            }
        }
        continuation.onTermination = { _ in socket.close() }
        socket.start(
            onLine: { received in
                for file in received.files { Darwin.close(file) }
                guard case .text(let bytes) = received.line else {
                    return continuation.finish(throwing: Rejection.lineTooLong)
                }
                switch Wire.event(from: bytes) {
                case .success(let event):
                    waiting.withLock { count in
                        count += 1
                        if count == heldEvents { socket.hold(true) }
                        continuation.yield(event)
                    }
                case .failure(let rejection): continuation.finish(throwing: rejection)
                }
            },
            onClose: { continuation.finish() })
    }

    /// Sends one request, with an open file for a transcribe; the caller may close its file once this returns.
    public func send(_ request: Request, file: Int32? = nil) {
        send(line: Wire.line(request), file: file)
    }

    /// Sends one request unless the connection already holds too much unsent, then drops it; false when the connection is already closed.
    @discardableResult public func offer(_ request: Request) -> Bool {
        guard !socket.isClosed else { return false }
        socket.write(Wire.line(request), dropsWhenFull: true)
        return true
    }

    /// Closes the connection, which cancels a request still running.
    public func close() {
        socket.close()
    }

    /// Stops reading and closes the connection once every request sent so far has gone out, or after limit.
    public func finish(within limit: DispatchTimeInterval) {
        socket.finish(within: limit)
    }

    func send(line: [UInt8], file: Int32? = nil) {
        socket.write(line, file: file)
    }
}
