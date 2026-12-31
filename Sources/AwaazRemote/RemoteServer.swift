import AwaazCore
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

    private struct Running {
        let token: Int
        let what: Ask.What
        var task: Task<Void, Never>?
        var handed = false
        var revoked = false
        var waiting: [[UInt8]] = []

        var isRead: Bool { what != .hearFile }
        var isPendingRead: Bool { isRead && !handed }
    }

    private struct MeetCall {
        let signals: AsyncStream<MeetSignal>.Continuation
        let permit = Permit()
        var pending = 0
        var left = false
    }

    private struct Peer {
        let socket: LineSocket
        let caller: String?
        var running: Running?
        var meet: MeetCall?

        // ADR 0015 D24
        func end() {
            guard let meet, !meet.left else { return }
            meet.signals.yield(.left)
            meet.signals.finish()
        }
    }

    // ADR 0015 D29
    final class Permit: Sendable {
        private enum Answer {
            case asking(granted: Bool)
            case allowed
            case refused(wasAllowed: Bool)

            var isAllowed: Bool { if case .allowed = self { true } else { false } }

            var everAllowed: Bool {
                switch self {
                case .asking: false
                case .allowed: true
                case .refused(let wasAllowed): wasAllowed
                }
            }
        }

        private let state = Mutex(Answer.asking(granted: false))

        var allowed: Bool { state.withLock { $0.isAllowed } }
        var everAllowed: Bool { state.withLock { $0.everAllowed } }

        func answer(_ allowed: Bool) -> Bool {
            state.withLock { state in
                guard case .asking(let granted) = state else { return false }
                state = allowed ? .allowed : .refused(wasAllowed: false)
                return !allowed && granted
            }
        }

        func revoke() {
            state.withLock { state in state = .refused(wasAllowed: state.everAllowed) }
        }

        func grant() -> Bool {
            state.withLock { state in
                switch state {
                case .asking:
                    state = .asking(granted: true)
                    return false
                case .allowed: return false
                case .refused: return true
                }
            }
        }
    }

    private struct State {
        var listening: Listening?
        var peers: [Int: Peer] = [:]
        var holder: Int?
        var nextID = 0
        var nextToken = 0

        var meetPending: Int { peers.values.reduce(0) { $0 + ($1.meet?.pending ?? 0) } }

        // ADR 0015 D16
        mutating func claim(_ id: Int, for what: Ask.What) -> Int? {
            guard let peer = peers[id], peer.running == nil else { return nil }
            nextToken += 1
            peers[id]?.running = Running(token: nextToken, what: what)
            return nextToken
        }

        mutating func keep(_ task: Task<Void, Never>, for id: Int, token: Int) {
            guard peers[id]?.running?.token == token else { return task.cancel() }
            peers[id]?.running?.task = task
        }

        mutating func release(_ id: Int, token: Int) {
            guard peers[id]?.running?.token == token else { return }
            peers[id]?.running = nil
        }
    }

    /// The socket's path.
    public let path: String
    private let hearing: Hearing
    private let user: uid_t
    private let queue = DispatchQueue(label: "awaaz.remote.server")
    private let outboxLimit: Int
    private let state = Mutex(State())
    private let handing: @Sendable () async -> Void
    // ADR 0015 D21
    private let meetBacklog: Int
    private let meetBudget: Int

    /// Makes a server for the socket at path that admits only the given user.
    public convenience init(path: String, hearing: Hearing, user: uid_t = geteuid()) {
        self.init(path: path, hearing: hearing, user: user, outboxLimit: LineSocket.outboxLimit)
    }

    init(
        path: String, hearing: Hearing, user: uid_t, outboxLimit: Int,
        meetBacklog: Int = 1024, meetBudget: Int = 4096,
        handing: @escaping @Sendable () async -> Void = {}
    ) {
        self.path = path
        self.meetBacklog = meetBacklog
        self.meetBudget = meetBudget
        self.hearing = hearing
        self.user = user
        self.outboxLimit = outboxLimit
        self.handing = handing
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

    /// Ends every running request whose kind is in kinds with failed off, and every Meet connection when Names from Meet is among them; the person turned those switches off.
    public func revoke(_ kinds: Set<Access>) {
        // ADR 0015 D20
        queue.async { [self] in
            let ended = state.withLock { state -> [(LineSocket, Running)] in
                var ended: [(LineSocket, Running)] = []
                for (id, peer) in state.peers {
                    guard let running = peer.running, !running.revoked,
                        kinds.contains(running.what.access)
                    else { continue }
                    if running.isPendingRead {
                        state.peers[id]?.running = nil
                    } else {
                        state.peers[id]?.running?.revoked = true
                    }
                    ended.append((peer.socket, running))
                }
                return ended
            }
            for (socket, running) in ended {
                running.task?.cancel()
                if running.isRead { Self.end(running, on: socket, as: .off) }
            }
        }
        guard kinds.contains(.meetNames) else { return }
        // ADR 0015 D29
        ending { permit in
            permit.revoke()
            return true
        }
    }

    /// Ends every Meet connection that was refused, so its helper connects again and sends its call afresh; the person turned those switches on.
    public func grant(_ kinds: Set<Access>) {
        guard kinds.contains(.meetNames) else { return }
        // ADR 0015 D29
        ending { $0.grant() }
    }

    private func ending(_ which: @escaping @Sendable (Permit) -> Bool) {
        queue.async { [self] in
            let sockets = state.withLock { state in
                state.peers.values.filter { $0.meet.map { which($0.permit) } == true }.map(\.socket)
            }
            for socket in sockets { socket.close() }
        }
    }

    private static func end(
        _ running: Running, on socket: LineSocket, as reason: TranscribeFailure
    ) {
        let ending = Wire.line(.failed(reason))
        if running.handed {
            socket.cancelAnswer(with: ending)
        } else {
            socket.put(ending, as: running.isRead ? .event : .end)
            for line in running.waiting { socket.put(line) }
        }
    }

    /// Stops listening, ends every running request with failed off, then every connection, and removes the socket; safe to call again.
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
        // ADR 0015 D21
        queue.async {
            for peer in peers {
                if let running = peer.running, !(running.isRead && running.revoked) {
                    running.task?.cancel()
                    Self.end(running, on: peer.socket, as: .off)
                }
                peer.end()
                peer.socket.finish()
            }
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
            admit(
                LineSocket(fd: fd, queue: queue, outboxLimit: outboxLimit),
                caller: Posix.caller(of: fd))
        }
    }

    private func admit(_ socket: LineSocket, caller: String?) {
        let id: Int? = state.withLock { state in
            guard state.listening != nil else { return nil }
            state.nextID += 1
            state.peers[state.nextID] = Peer(socket: socket, caller: caller)
            return state.nextID
        }
        guard let id else { return socket.close() }
        socket.start(
            onLine: { [self] received in handle(received, from: id, on: socket) },
            onClose: { [self] in drop(id) })
    }

    private func handle(_ received: LineSocket.Received, from id: Int, on socket: LineSocket) {
        var files = received.files
        defer { for file in files { Darwin.close(file) } }
        let parsed: Result<Request, Rejection> =
            switch received.line {
            case .tooLong: .failure(.lineTooLong)
            case .text(let bytes): Wire.request(from: bytes)
            }
        switch parsed {
        case .failure(let rejection):
            reply(.rejected(rejection), to: id, on: socket)
        case .success(.status):
            Task { [self] in reply(.status(await hearing.status()), to: id, on: socket) }
        case .success(.cancel):
            cancel(id, on: socket)
        case .success(.transcribe(let request)):
            // ADR 0010 D101
            guard files.count == 1, let audio = files.first else {
                return reply(.rejected(.noFile), to: id, on: socket)
            }
            guard let token = claimRecognizer(for: id) else {
                return reply(.failed(.busy), to: id, on: socket)
            }
            files = []
            start(request, audio: audio, from: id, token: token, on: socket)
        case .success(.meetings(let request)):
            read(request, from: id, on: socket)
        case .success(.meet(let signal)):
            meet(signal, from: id, on: socket)
        }
    }

    // ADR 0015 D25
    private func meet(_ signal: MeetSignal, from id: Int, on socket: LineSocket) {
        let overflowed = state.withLock { state in
            guard let peer = state.peers[id], peer.meet?.left != true else { return false }
            var call = peer.meet ?? openCall(id, caller: peer.caller, on: socket)
            let fits = call.pending < meetBacklog && state.meetPending < meetBudget
            guard signal == .left || fits, case .enqueued = call.signals.yield(signal) else {
                return true
            }
            call.pending += 1
            call.left = signal == .left
            if call.left { call.signals.finish() }
            state.peers[id]?.meet = call
            return false
        }
        guard overflowed else { return }
        Log.remote.error("closed a connection that sent Meet signals faster than the app took them")
        socket.close()
    }

    private func openCall(_ id: Int, caller: String?, on socket: LineSocket) -> MeetCall {
        let (signals, sink) = AsyncStream.makeStream(
            of: MeetSignal.self, bufferingPolicy: .bufferingOldest(meetBacklog + 1))
        let call = MeetCall(signals: sink)
        Task { [self, permit = call.permit] in
            // ADR 0015 D29
            let allowed = await hearing.allows(Ask(.meetCall, caller: caller))
            if permit.answer(allowed) { socket.close() }
            for await signal in signals {
                state.withLock { state -> Void in state.peers[id]?.meet?.pending -= 1 }
                if signal == .left ? permit.everAllowed : permit.allowed {
                    await hearing.meet(signal, call: id)
                } else if signal != .left {
                    reply(.failed(.off), to: id, on: socket)
                }
            }
        }
        return call
    }

    // ADR 0015 D16
    private func reply(_ event: Event, to id: Int, on socket: LineSocket) {
        let line = Wire.line(event)
        state.withLock { state in
            guard state.peers[id]?.running?.isPendingRead == true else { return socket.write(line) }
            state.peers[id]?.running?.waiting.append(line)
        }
    }

    // ADR 0015 D16
    private func cancel(_ id: Int, on socket: LineSocket) {
        let running = state.withLock { state -> Running? in
            let running = state.peers[id]?.running
            if running?.isPendingRead == true { state.peers[id]?.running = nil }
            return running
        }
        guard let running else { return }
        running.task?.cancel()
        if running.isPendingRead {
            queue.async { Self.end(running, on: socket, as: .cancelled) }
        } else if running.isRead {
            Self.end(running, on: socket, as: .cancelled)
        }
    }

    // ADR 0015 D14
    private func read(_ request: MeetingsRequest, from id: Int, on socket: LineSocket) {
        guard let token = state.withLock({ $0.claim(id, for: request.what) }) else {
            return reply(.failed(.busy), to: id, on: socket)
        }
        let task = Task { [self] in
            let answer: [Event]
            if await hearing.allows(Ask(request.what, caller: caller(of: id))) {
                do throws(TranscribeFailure) {
                    answer = try await hearing.meetings(request).events + [.done]
                } catch {
                    answer = [.failed(error)]
                }
            } else {
                answer = [.failed(.off)]
            }
            let lines = answer.map(Wire.line)
            await handing()
            socket.write(
                answer: lines,
                accepted: { [self] in
                    self.state.withLock { state -> [[UInt8]]? in
                        guard let running = state.peers[id]?.running, running.token == token
                        else { return nil }
                        state.peers[id]?.running?.handed = true
                        state.peers[id]?.running?.waiting = []
                        return running.waiting
                    }
                },
                drained: { [self] in self.state.withLock { $0.release(id, token: token) } })
        }
        state.withLock { $0.keep(task, for: id, token: token) }
    }

    private func claimRecognizer(for id: Int) -> Int? {
        state.withLock { state in
            guard state.holder == nil, let token = state.claim(id, for: .hearFile) else {
                return nil
            }
            state.holder = id
            return token
        }
    }

    private func start(
        _ request: TranscribeRequest, audio: Int32, from id: Int, token: Int, on socket: LineSocket
    ) {
        let task = Task { [self] in
            let ending = await transcribe(
                request, audio: audio, from: id, token: token, on: socket)
            close(audio)
            queue.async { [self] in
                let revoked = state.withLock { state in
                    let running = state.peers[id]?.running
                    if state.holder == id { state.holder = nil }
                    state.release(id, token: token)
                    return running?.token == token && running?.revoked == true
                }
                socket.put(Wire.line(revoked ? .failed(.off) : ending), as: .end)
            }
        }
        state.withLock { $0.keep(task, for: id, token: token) }
    }

    private func transcribe(
        _ request: TranscribeRequest, audio: Int32, from id: Int, token: Int, on socket: LineSocket
    ) async -> Event {
        // ADR 0015 D18
        guard await hearing.allows(Ask(.hearFile, caller: caller(of: id))) else {
            return .failed(.off)
        }
        do {
            let transcript = try await hearing.transcribe(request, audio: audio) { [self] update in
                guard request.live else { return }
                let line = Wire.line(.update(update))
                // ADR 0015 D20
                queue.async { [self] in
                    let current = state.withLock { state in
                        state.peers[id]?.running.map { $0.token == token && !$0.revoked } ?? false
                    }
                    if current { socket.put(line, as: .update) }
                }
            }
            return .finished(transcript)
        } catch {
            return .failed(error)
        }
    }

    private func caller(of id: Int) -> String? {
        state.withLock { $0.peers[id]?.caller }
    }

    private func drop(_ id: Int) {
        let peer = state.withLock { $0.peers.removeValue(forKey: id) }
        peer?.running?.task?.cancel()
        peer?.end()
    }
}
