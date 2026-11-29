import Darwin
import Dispatch
import Foundation

/// One connection to a running server: send requests, read the events it answers with.
public final class RemoteClient: Sendable {
    /// The events the server sends, ending when the connection closes.
    public let events: AsyncThrowingStream<Event, any Error>
    private let socket: LineSocket

    /// Connects to the socket at path; throws notRunning when no server listens there.
    public convenience init(path: String) throws(RemoteError) {
        try self.init(path: path, eventLimit: 1024)
    }

    init(path: String, eventLimit: Int) throws(RemoteError) {
        let fd = try Posix.streamSocket()
        do throws(RemoteError) {
            try Posix.connect(fd, to: path)
        } catch {
            Darwin.close(fd)
            throw error
        }
        let socket = LineSocket(
            fd: fd, queue: DispatchQueue(label: "awaaz.remote.client"),
            lineLimit: LineSocket.eventLineLimit)
        let (events, continuation) = AsyncThrowingStream.makeStream(
            of: Event.self, bufferingPolicy: .bufferingOldest(eventLimit))
        self.socket = socket
        self.events = events
        continuation.onTermination = { _ in socket.close() }
        socket.start(
            onLine: { received in
                for file in received.files { Darwin.close(file) }
                guard case .text(let bytes) = received.line else {
                    return continuation.finish(throwing: Rejection.lineTooLong)
                }
                switch Wire.event(from: bytes) {
                case .success(let event):
                    guard case .dropped = continuation.yield(event) else { return }
                    continuation.finish(throwing: RemoteError.tooManyEvents)
                    socket.close()
                case .failure(let rejection): continuation.finish(throwing: rejection)
                }
            },
            onClose: { continuation.finish() })
    }

    /// Sends one request, with an open file for a transcribe; the caller may close its file once this returns.
    public func send(_ request: Request, file: Int32? = nil) {
        send(line: Wire.line(request), file: file)
    }

    /// Closes the connection, which cancels a request still running.
    public func close() {
        socket.close()
    }

    func send(line: [UInt8], file: Int32? = nil) {
        socket.write(line, file: file)
    }
}
