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

    final class Flag: Sendable {
        let value = Atomic(true)
    }

    struct Link {
        let client: RemoteClient
        let replies: Task<Void, Never>
        private let open: Flag

        var isOpen: Bool { open.value.load(ordering: .acquiring) }

        init(_ client: RemoteClient, output: FileHandle) {
            self.client = client
            let open = Flag()
            self.open = open
            replies = Task {
                do {
                    for try await event in client.events {
                        try output.write(contentsOf: MeetHost.frame(Wire.line(event).dropLast()))
                    }
                } catch {}
                open.value.store(false, ordering: .releasing)
            }
        }
    }

    static let name = "com.razah.awaaz.meet"
    // ADR 0015 D18
    static let extensionID = "blcliebjnpmobfcgbkaaoobiebhcjmoa"
    static let origin = "chrome-extension://\(extensionID)/"

    let socket: String
    let output: FileHandle
    var drainLimit: Duration = .seconds(2)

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

    // ADR 0015 D22
    func run<Input: AsyncIteratorProtocol<UInt8, any Error>>(_ input: Input) async -> Outcome {
        var frames = NativeFrames(input)
        var link: Link?
        var roster: MeetSignal?
        var muted: MeetSignal?
        var left = false
        while !left, let frame = try? await frames.next() {
            guard case .message(let bytes) = frame, let signal = MeetSignal(message: bytes)
            else { continue }
            left = signal == .left
            switch signal {
            case .roster: roster = signal
            case .muted: muted = signal
            case .speaking, .stopped, .left: break
            }
            link = relay(signal, on: link, then: [roster, muted].compactMap(\.self))
        }
        if !left, let open = link, open.isOpen { open.client.offer(.meet(.left)) }
        if let link {
            await Self.drain(link.client, within: drainLimit)
            await link.replies.value
        }
        return .done
    }

    // ADR 0015 D24
    private static func drain(_ client: RemoteClient, within limit: Duration) async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await client.finish() }
            group.addTask { try? await Task.sleep(for: limit) }
            await group.next()
            group.cancelAll()
            client.close()
        }
    }

    private func relay(_ signal: MeetSignal, on link: Link?, then kept: [MeetSignal]) -> Link? {
        // ADR 0015 D24
        if let link, link.isOpen {
            link.client.offer(.meet(signal))
            return link
        }
        guard let client = try? RemoteClient(path: socket) else { return nil }
        let made = Link(client, output: output)
        for signal in kept.contains(signal) ? kept : kept + [signal] {
            client.offer(.meet(signal))
        }
        return made
    }
}
