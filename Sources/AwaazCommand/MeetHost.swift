import AwaazRemote
import Darwin
import Foundation
import Synchronization

struct MeetHost {
    struct Manifest: Encodable {
        let name: String
        let description: String
        let path: String
        let type: String
        let allowedOrigins: [String]

        enum CodingKeys: String, CodingKey {
            case name, description, path, type
            case allowedOrigins = "allowed_origins"
        }
    }

    enum Step: Sendable {
        case signal(MeetSignal)
        case closed(ObjectIdentifier)
        case ended
    }

    struct Link {
        let client: RemoteClient
        let replies: Task<Void, Never>

        var id: ObjectIdentifier { ObjectIdentifier(client) }

        init(_ client: RemoteClient, output: FileHandle, steps: AsyncStream<Step>.Continuation) {
            self.client = client
            replies = Task {
                do {
                    for try await event in client.events {
                        try output.write(contentsOf: MeetHost.frame(Wire.line(event).dropLast()))
                    }
                } catch {}
                steps.yield(.closed(ObjectIdentifier(client)))
            }
        }
    }

    static let name = "com.razah.awaaz.meet"
    // ADR 0015 D22
    static let extensionID = "blcliebjnpmobfcgbkaaoobiebhcjmoa"
    static let origin = "chrome-extension://\(extensionID)/"

    let socket: String
    let output: FileHandle
    var drainLimit = DispatchTimeInterval.seconds(2)
    // ADR 0015 D30
    var handled: @Sendable () -> Void = {}

    static func frame(_ message: some Collection<UInt8>) -> [UInt8] {
        let length = UInt32(message.count)
        return (0..<4).map { UInt8(truncatingIfNeeded: length >> ($0 * 8)) } + message
    }

    static func manifest(path: String) -> [UInt8] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let manifest = Manifest(
            name: name, description: "Awaaz: names from Google Meet", path: path, type: "stdio",
            allowedOrigins: [origin])
        guard let data = try? encoder.encode(manifest) else { return [] }
        return Array(data) + [UInt8(ascii: "\n")]
    }

    static func serve(_ arguments: [String], executable: URL) async -> Outcome {
        var words = arguments[...]
        guard words.popFirst() == origin else {
            FileHandle.standardError.write(
                Data("awaaz answers only the Awaaz Meet extension.\n".utf8))
            return .usage
        }
        var socket: String?
        while let word = words.popFirst() {
            guard word == "--socket" else { continue }
            guard let value = words.popFirst() else { return .usage }
            socket = value
        }
        guard let socket = socket ?? SocketPlace.path(executable: executable) else {
            FileHandle.standardError.write(
                Data("awaaz is not inside Awaaz.app; pass --socket <path>.\n".utf8))
            return .usage
        }
        signal(SIGPIPE, SIG_IGN)
        let host = MeetHost(socket: socket, output: .standardOutput)
        return await host.run(FileHandle.standardInput.bytes.makeAsyncIterator())
    }

    // ADR 0015 D26
    func run<Input: AsyncIteratorProtocol<UInt8, any Error>>(
        _ input: sending Input
    ) async
        -> Outcome
    {
        let (steps, sink) = AsyncStream.makeStream(of: Step.self)
        let reader = Task {
            var frames = NativeFrames(input)
            while let frame = try? await frames.next() {
                guard case .message(let bytes) = frame, let signal = MeetSignal(message: bytes)
                else { continue }
                sink.yield(.signal(signal))
            }
            sink.yield(.ended)
        }
        defer { reader.cancel() }
        var link: Link?
        var roster: MeetSignal?
        var muted: MeetSignal?
        var left = false
        var quiet = false
        loop: for await step in steps {
            defer { handled() }
            switch step {
            case .ended:
                break loop
            case .closed(let closed):
                guard let current = link, current.id == closed, !quiet else { continue }
                quiet = true
                let kept = [roster, muted].compactMap(\.self)
                link = kept.isEmpty ? nil : connect(sending: kept, steps: sink)
            case .signal(let signal):
                quiet = false
                switch signal {
                case .roster: roster = signal
                case .muted: muted = signal
                case .speaking, .stopped, .left: break
                }
                let kept = [roster, muted].compactMap(\.self)
                if let current = link, current.client.offer(.meet(signal)) {
                    link = current
                } else {
                    link = connect(
                        sending: kept.contains(signal) ? kept : kept + [signal], steps: sink)
                }
                if signal == .left {
                    left = true
                    break loop
                }
            }
        }
        if !left, let link { link.client.offer(.meet(.left)) }
        if let link {
            // ADR 0015 D28
            link.client.finish(within: drainLimit)
            await link.replies.value
        }
        return .done
    }

    // ADR 0015 D26
    private func connect(
        sending signals: [MeetSignal], steps: AsyncStream<Step>.Continuation
    )
        -> Link?
    {
        guard let client = try? RemoteClient(path: socket) else { return nil }
        let made = Link(client, output: output, steps: steps)
        for signal in signals { client.offer(.meet(signal)) }
        return made
    }
}
