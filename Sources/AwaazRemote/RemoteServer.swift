import Darwin
import Dispatch
import Synchronization
import os

/// Serves requests over a Unix domain socket to clients run by the same user.
public final class RemoteServer<Hearing: RemoteHearing>: Sendable {
    private struct Listening {
        let lock: Int32
        let accepter: any DispatchSourceRead
    }

    private struct Peer {
        let socket: LineSocket
        var task: Task<Void, Never>?
    }

    private struct State {
        var listening: Listening?
        var peers: [Int: Peer] = [:]
        var holder: Int?
        var nextID = 0
    }

    /// The socket's path.
    public let path: String
    private let hearing: Hearing
    private let user: uid_t
    private let queue = DispatchQueue(label: "awaaz.remote.server")
    private let outboxLimit: Int
    private let state = Mutex(State())

    /// Makes a server for the socket at path that admits only the given user.
    public convenience init(path: String, hearing: Hearing, user: uid_t = geteuid()) {
        self.init(path: path, hearing: hearing, user: user, outboxLimit: LineSocket.outboxLimit)
    }

    init(path: String, hearing: Hearing, user: uid_t, outboxLimit: Int) {
        self.path = path
        self.hearing = hearing
        self.user = user
        self.outboxLimit = outboxLimit
    }

    /// Takes the socket's path and listens; throws alreadyRunning when another server holds it.
    public func start() throws(RemoteError) {
        _ = try Posix.address(path)
        try state.withLock { state throws(RemoteError) in
            guard state.listening == nil else { return }
            try Posix.requireOwnFolder(Posix.folder(of: path), owner: geteuid())
            // ADR 0015 D1
            let lock = try Posix.openLock(path + ".lock")
            guard flock(lock, LOCK_EX | LOCK_NB) == 0 else {
                let code = errno
                close(lock)
                if code == EWOULDBLOCK { throw .alreadyRunning }
                throw .system(call: "flock", errno: code)
            }
            do throws(RemoteError) {
                state.listening = Listening(lock: lock, accepter: try listen())
            } catch {
                close(lock)
                throw error
            }
        }
        Log.remote.info("listening")
    }

    /// Stops listening, ends every connection and removes the socket; safe to call again.
    public func stop() {
        let (listening, peers) = state.withLock { state in
            defer {
                state.listening = nil
                state.peers = [:]
            }
            return (state.listening, state.peers.values)
        }
        guard let listening else { return }
        listening.accepter.cancel()
        unlink(path)
        close(listening.lock)
        for peer in peers {
            peer.task?.cancel()
            peer.socket.close()
        }
    }

    // ADR 0015 D2
    private func listen() throws(RemoteError) -> any DispatchSourceRead {
        let staging = path + ".new"
        for place in [staging, path] {
            guard try Posix.entry(at: place) != .other else { throw .occupied(place) }
        }
        unlink(staging)
        let fd = try Posix.streamSocket()
        do throws(RemoteError) {
            try Posix.bind(fd, to: staging)
            guard chmod(staging, 0o600) == 0 else { throw Posix.failure("chmod") }
            guard Darwin.listen(fd, 16) == 0 else { throw Posix.failure("listen") }
            guard rename(staging, path) == 0 else { throw Posix.failure("rename") }
        } catch {
            close(fd)
            unlink(staging)
            throw error
        }
        Posix.nonBlocking(fd)
        let accepter = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        accepter.setEventHandler { [self] in acceptAll(from: fd) }
        accepter.setCancelHandler { close(fd) }
        accepter.activate()
        return accepter
    }

    // ADR 0015 D3
    private func acceptAll(from listener: Int32) {
        while true {
            let fd = accept(listener, nil, nil)
            if fd < 0, errno == EINTR { continue }
            guard fd >= 0 else { return }
            _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
            var peerUser = uid_t()
            var peerGroup = gid_t()
            guard getpeereid(fd, &peerUser, &peerGroup) == 0, peerUser == user else {
                Log.remote.error("refused a peer run by user \(peerUser, privacy: .public)")
                close(fd)
                continue
            }
            admit(LineSocket(fd: fd, queue: queue, outboxLimit: outboxLimit))
        }
    }

    private func admit(_ socket: LineSocket) {
        let id: Int? = state.withLock { state in
            guard state.listening != nil else { return nil }
            state.nextID += 1
            state.peers[state.nextID] = Peer(socket: socket)
            return state.nextID
        }
        guard let id else { return socket.close() }
        socket.start(
            onLine: { [self] received in handle(received, from: id, on: socket) },
            onClose: { [self] in drop(id) })
    }

    private func handle(_ received: LineSocket.Received, from id: Int, on socket: LineSocket) {
        let parsed: Result<Request, Rejection> =
            switch received.line {
            case .tooLong: .failure(.lineTooLong)
            case .text(let bytes): Wire.request(from: bytes)
            }
        let request: Request
        switch parsed {
        case .success(let parsed):
            request = parsed
        case .failure(let rejection):
            Self.closeAll(received.files)
            return socket.write(Wire.line(.rejected(rejection)))
        }
        switch request {
        case .status:
            Self.closeAll(received.files)
            Task { [hearing] in socket.write(Wire.line(.status(await hearing.status()))) }
        case .cancel:
            Self.closeAll(received.files)
            state.withLock { $0.peers[id]?.task?.cancel() }
        case .transcribe(let transcribe):
            start(transcribe, files: received.files, from: id, on: socket)
        case .meetings(let meetings):
            Self.closeAll(received.files)
            read(meetings, from: id, on: socket)
        }
    }

    // ADR 0015 D14
    private func read(_ request: MeetingsRequest, from id: Int, on socket: LineSocket) {
        let claimed = state.withLock { state in
            guard let peer = state.peers[id], peer.task == nil else { return false }
            return true
        }
        guard claimed else { return socket.write(Wire.line(.failed(.busy))) }
        let task = Task { [self] in
            let answer: [Event]
            if await hearing.allows(.readMeetings) {
                do throws(TranscribeFailure) {
                    answer = try await hearing.meetings(request).events + [.done]
                } catch {
                    answer = [.failed(error)]
                }
            } else {
                answer = [.failed(.off)]
            }
            queue.async { [self] in
                state.withLock { $0.peers[id]?.task = nil }
                socket.write(feed: answer)
            }
        }
        state.withLock { $0.peers[id]?.task = task }
    }

    private func start(
        _ transcribe: TranscribeRequest, files: [Int32], from id: Int, on socket: LineSocket
    ) {
        // ADR 0010 D101
        guard files.count == 1, let audio = files.first else {
            Self.closeAll(files)
            return socket.write(Wire.line(.rejected(.noFile)))
        }
        let claimed = state.withLock { state in
            guard state.holder == nil, state.peers[id] != nil else { return false }
            state.holder = id
            return true
        }
        guard claimed else {
            close(audio)
            return socket.write(Wire.line(.failed(.busy)))
        }
        let task = Task { [self] in
            let ending = await self.transcribe(transcribe, audio: audio, on: socket)
            close(audio)
            queue.async { [self] in
                state.withLock { state in
                    if state.holder == id { state.holder = nil }
                    state.peers[id]?.task = nil
                }
                socket.write(Wire.line(ending), as: .end)
            }
        }
        state.withLock { $0.peers[id]?.task = task }
    }

    private func transcribe(
        _ request: TranscribeRequest, audio: Int32, on socket: LineSocket
    ) async -> Event {
        do {
            let transcript = try await hearing.transcribe(request, audio: audio) { update in
                if request.live { socket.write(Wire.line(.update(update)), as: .update) }
            }
            return .finished(transcript)
        } catch {
            return .failed(error)
        }
    }

    private static func closeAll(_ files: [Int32]) {
        for file in files { Darwin.close(file) }
    }

    private func drop(_ id: Int) {
        let task = state.withLock { $0.peers.removeValue(forKey: id)?.task }
        task?.cancel()
    }
}
