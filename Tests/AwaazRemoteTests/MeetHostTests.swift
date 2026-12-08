import AwaazCore
import AwaazRemote
import Darwin
import Foundation
import Testing

@testable import AwaazCommand
@testable import AwaazRemote

extension SocketTests {
    @Suite(.timeLimit(.minutes(1))) struct MeetHostTests {
        final class Marker {}

        static var executable: URL {
            Bundle(for: Marker.self).bundleURL.deletingLastPathComponent()
                .appending(path: "AwaazCommand")
        }

        final class Host: Sendable {
            let process = Process()
            let exited: AsyncStream<(status: Int32, output: [UInt8], errors: String)>
            private let input = Pipe()

            init(_ arguments: [String]) throws {
                let output = Pipe()
                let errors = Pipe()
                let (exited, sink) = AsyncStream.makeStream(
                    of: (status: Int32, output: [UInt8], errors: String).self)
                self.exited = exited
                process.executableURL = MeetHostTests.executable
                process.arguments = arguments
                process.standardInput = input
                process.standardOutput = output
                process.standardError = errors
                process.terminationHandler = { process in
                    sink.yield(
                        (
                            process.terminationStatus,
                            Array(output.fileHandleForReading.readDataToEndOfFile()),
                            String(
                                decoding: errors.fileHandleForReading.readDataToEndOfFile(),
                                as: UTF8.self)
                        ))
                    sink.finish()
                }
                try process.run()
            }

            func send(_ json: String) throws { try send(bytes: Array(json.utf8)) }

            func send(bytes: [UInt8]) throws {
                try input.fileHandleForWriting.write(contentsOf: MeetHost.frame(bytes))
            }

            func send(raw: [UInt8]) throws {
                try input.fileHandleForWriting.write(contentsOf: raw)
            }

            func endInput() throws { try input.fileHandleForWriting.close() }

            func exit() async -> (status: Int32, output: [UInt8], errors: String)? {
                await exited.first()
            }
        }

        final class Signals {
            private var iterator: AsyncStream<FakeHearing.Signal>.Iterator

            init(_ hearing: FakeHearing) {
                iterator = hearing.signals.makeAsyncIterator()
            }

            func next() async -> FakeHearing.Signal? {
                await iterator.next(isolation: #isolation)
            }
        }

        static let roster =
            #"{"type":"roster","code":"abc-defg-hij","names":["Rin Kato","Ada Ode"]}"#

        @Test func aRosterOnTheHelpersInputReachesTheAppAndLeftEndsTheHelper() async throws {
            let rig = try Rig()
            let signals = Signals(rig.hearing)
            let host = try Host([MeetHost.origin, "--socket", rig.path])
            try host.send(Self.roster)
            let first = try #require(await signals.next())
            #expect(first.signal == .roster(names: ["Ada Ode", "Rin Kato"], code: "abc-defg-hij"))
            try host.send(#"{"type":"speaking","name":"Ada Ode","start":1796406303411}"#)
            try host.send(#"{"type":"stopped","name":"Ada Ode","end":1796406304213}"#)
            try host.send(#"{"type":"left"}"#)
            #expect(
                await signals.next()
                    == .init(
                        signal: .speaking(name: "Ada Ode", start: 1_796_406_303_411),
                        call: first.call))
            #expect(
                await signals.next()
                    == .init(
                        signal: .stopped(name: "Ada Ode", end: 1_796_406_304_213), call: first.call)
            )
            #expect(await signals.next() == .init(signal: .left, call: first.call))
            let exit = try #require(await host.exit())
            #expect(exit.status == 0)
            #expect(exit.output.isEmpty)
            #expect(exit.errors.isEmpty)
        }

        @Test func malformedOversizedAndUnknownMessagesAreDroppedAndTheCallGoesOn() async throws {
            let rig = try Rig()
            let signals = Signals(rig.hearing)
            let host = try Host([MeetHost.origin, "--socket", rig.path])
            try host.send("{not json")
            try host.send(bytes: [0xFF, 0xFE, 0x00])
            try host.send(#"{"type":"chat","text":"hello"}"#)
            try host.send(#"{"type":"speaking","name":"","start":1}"#)
            try host.send(
                bytes: Array(#"{"type":"roster","names":[""#.utf8)
                    + [UInt8](repeating: 0x61, count: NativeFrames<MeetSignalTests.Bytes>.limit)
                    + Array(#""]}"#.utf8))
            try host.send(#"{"type":"muted","value":true}"#)
            let first = try #require(await signals.next())
            #expect(first.signal == .muted(true))
            #expect(try await rig.connect().ask(.status) == .status(rig.hearing.report))
            try host.send(raw: [5, 0, 0, 0, 0x7B])
            try host.endInput()
            #expect(await signals.next() == .init(signal: .left, call: first.call))
            let exit = try #require(await host.exit())
            #expect(exit.status == 0)
        }

        @Test func inputThatEndsWithoutLeftIsTakenAsLeft() async throws {
            let rig = try Rig()
            let signals = Signals(rig.hearing)
            let host = try Host([MeetHost.origin, "--socket", rig.path])
            try host.send(Self.roster)
            let first = try #require(await signals.next())
            try host.endInput()
            #expect(await signals.next() == .init(signal: .left, call: first.call))
            #expect(try #require(await host.exit()).status == 0)
        }

        @Test func aClientThatGoesWithoutLeftIsTakenAsLeft() async throws {
            let rig = try Rig()
            let signals = Signals(rig.hearing)
            let connection = try rig.connect()
            connection.client.send(.meet(.muted(false)))
            let first = try #require(await signals.next())
            connection.client.close()
            #expect(await signals.next() == .init(signal: .left, call: first.call))
        }

        struct Feed: AsyncIteratorProtocol {
            var chunks: AsyncStream<[UInt8]>.Iterator
            let hungry: AsyncStream<Void>.Continuation
            var buffer: [UInt8] = []

            mutating func next() async throws -> UInt8? {
                while buffer.isEmpty {
                    hungry.yield()
                    guard let chunk = await chunks.next(isolation: #isolation) else { return nil }
                    buffer = chunk
                }
                return buffer.removeFirst()
            }
        }

        static func frames(_ messages: String...) -> [UInt8] {
            messages.flatMap { MeetHost.frame(Array($0.utf8)) }
        }

        @Test func theRosterAndMuteAreSentAgainWhenTheAppComesUpMidCall() async throws {
            let rig = try Rig()
            rig.server.stop()
            let signals = Signals(rig.hearing)
            let (chunks, input) = AsyncStream.makeStream(of: [UInt8].self)
            let (hungry, asks) = AsyncStream.makeStream(of: Void.self)
            var waits = hungry.makeAsyncIterator()
            let output = try #require(FileHandle(forWritingAtPath: "/dev/null"))
            let (handled, step) = AsyncStream.makeStream(of: Void.self)
            var steps = handled.makeAsyncIterator()
            let host = Task { [path = rig.path] in
                await MeetHost(socket: path, output: output, handled: { step.yield() }).run(
                    Feed(chunks: chunks.makeAsyncIterator(), hungry: asks))
            }
            try #require(await waits.next(isolation: #isolation) != nil)
            input.yield(
                Self.frames(
                    Self.roster, #"{"type":"muted","value":false}"#,
                    #"{"type":"speaking","name":"Rin Kato","start":10}"#,
                    #"{"type":"stopped","name":"Rin Kato","end":20}"#))
            // ADR 0015 D30
            for _ in 0..<4 { try #require(await steps.next(isolation: #isolation) != nil) }
            try rig.server.start()
            input.yield(Self.frames(#"{"type":"speaking","name":"Ada Ode","start":30}"#))
            #expect(
                await signals.next()?.signal
                    == .roster(names: ["Ada Ode", "Rin Kato"], code: "abc-defg-hij"))
            #expect(await signals.next()?.signal == .muted(false))
            #expect(await signals.next()?.signal == .speaking(name: "Ada Ode", start: 30))
            input.yield(Self.frames(#"{"type":"left"}"#))
            #expect(await signals.next()?.signal == .left)
            #expect(await host.value == .done)
        }

        @Test func meetSignalsAreRefusedWhenNamesFromMeetIsOff() async throws {
            let rig = try Rig(
                hearing: FakeHearing(allowed: Set(Access.allCases).subtracting([.meetNames])))
            let connection = try rig.connect()
            #expect(try await connection.ask(.meet(.muted(true))) == .failed(.off))
            let host = try Host([MeetHost.origin, "--socket", rig.path])
            try host.send(Self.roster)
            try host.send(#"{"type":"left"}"#)
            #expect(try #require(await host.exit()).status == 0)
            rig.hearing.finishSignals()
            #expect(await Signals(rig.hearing).next() == nil)
        }

        @Test func aTranscribeIsRefusedWhenOnlyNamesFromMeetIsOn() async throws {
            let rig = try Rig(hearing: FakeHearing(allowed: [.meetNames]))
            let connection = try rig.connect()
            #expect(try await connection.askTranscribe() == .failed(.off))
            #expect(try await connection.ask(.status) == .status(rig.hearing.report))
            let signals = Signals(rig.hearing)
            connection.client.send(.meet(.muted(true)))
            #expect(await signals.next()?.signal == .muted(true))
        }

        @Test func withNothingAllowedTheHelperFindsNoAppAndEndsQuietly() async throws {
            let rig = try Rig()
            rig.server.stop()
            let host = try Host([MeetHost.origin, "--socket", rig.path])
            try host.send(Self.roster)
            try host.send(#"{"type":"left"}"#)
            let exit = try #require(await host.exit())
            #expect(exit.status == 0)
            #expect(exit.output.isEmpty)
            #expect(!FileManager.default.fileExists(atPath: rig.path))
        }

        @Test func anotherOriginIsRefusedBeforeAnythingIsRead() async throws {
            let rig = try Rig()
            let host = try Host([
                "chrome-extension://aaaabbbbccccddddeeeeffffgggghhhh/", "--socket", rig.path,
            ])
            let exit = try #require(await host.exit())
            #expect(exit.status == Outcome.usage.rawValue)
            #expect(exit.errors == "awaaz answers only the Awaaz Meet extension.\n")
        }

        @Test func theManifestNamesTheHelperAndOnlyTheExtension() async throws {
            let exit = try #require(await Host(["meet-manifest"]).exit())
            #expect(exit.status == 0)
            let manifest = try #require(
                try JSONSerialization.jsonObject(with: Data(exit.output)) as? [String: Any])
            #expect(manifest["name"] as? String == "com.razah.awaaz.meet")
            #expect(manifest["type"] as? String == "stdio")
            #expect(
                manifest["allowed_origins"] as? [String]
                    == ["chrome-extension://blcliebjnpmobfcgbkaaoobiebhcjmoa/"])
            #expect(
                manifest["path"] as? String
                    == Self.executable.resolvingSymlinksInPath().path(percentEncoded: false))
        }
    }
}
