import AwaazCore
import AwaazRemote
import Foundation
import Testing

@testable import AwaazCommand
@testable import AwaazRemote

extension SocketTests {
    @Suite(.timeLimit(.minutes(1))) struct AccessKindsTests {
        typealias Command = CommandTests.Command

        let heard = Transcript(text: "Hello world.", heard: .seconds(2), engine: .parakeet)

        func rig(allowed: Set<Access>) throws -> Rig {
            try Rig(
                hearing: FakeHearing(
                    allowed: allowed, answer: SocketTests.MeetingsCommandTests.answer))
        }

        func audio() throws -> URL {
            let file = URL(filePath: try Rig.makeFolder()).appending(path: "memo.wav")
            try Data("audio bytes".utf8).write(to: file)
            return file
        }

        // ADR 0015 D18
        @Test func withOnlyHearOnMeetingsAreRefusedAndFilesAreHeard() async throws {
            let rig = try rig(allowed: [.hearFiles])
            let list = try #require(
                await Command(["--socket", rig.path, "meetings", "list"]).run())
            #expect(list.status == Outcome.off.rawValue)
            #expect(list.output.isEmpty)
            #expect(
                list.errors
                    == "Read takes and meetings is off in Awaaz Settings, General, Other apps.\n")
            let file = try audio()
            defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
            let command = try Command(
                ["--socket", rig.path, "transcribe", file.path(percentEncoded: false)])
            let call = try #require(await rig.nextCall())
            call.steps.yield(.finish(heard))
            let run = try #require(await command.run())
            #expect(run.status == 0)
            #expect(run.output == "Hello world.\n")
        }

        // ADR 0015 D18
        @Test func withOnlyReadOnFilesAreRefusedAndMeetingsAreListed() async throws {
            let rig = try rig(allowed: [.readTakes])
            let file = try audio()
            defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
            let run = try #require(
                await Command([
                    "--socket", rig.path, "transcribe", file.path(percentEncoded: false),
                ])
                .run())
            #expect(run.status == Outcome.off.rawValue)
            #expect(run.output.isEmpty)
            #expect(
                run.errors == "Hear audio files is off in Awaaz Settings, General, Other apps.\n")
            let list = try #require(
                await Command(["--socket", rig.path, "meetings", "list"]).run())
            #expect(list.status == 0)
            #expect(list.output.contains("Launch plan"))
        }

        @Test func aRefusedTranscribeEndsOffOnTheWireAndFreesTheRecognizer() async throws {
            let rig = try rig(allowed: [])
            let connection = try rig.connect()
            #expect(try await connection.askTranscribe() == .failed(.off))
            #expect(try await connection.askTranscribe() == .failed(.off))
            #expect(try await connection.ask(.status) == .status(rig.hearing.report))
        }

        // ADR 0015 D19
        @Test func everyAskNamesItsKindAndTheProgramThatSentIt() async throws {
            let rig = try rig(allowed: [.readTakes])
            let file = try audio()
            defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
            _ = try await Command(["--socket", rig.path, "meetings", "list"]).run()
            _ = try await Command(["--socket", rig.path, "meetings", "show", "last"]).run()
            _ = try await Command(
                ["--socket", rig.path, "transcribe", file.path(percentEncoded: false)]
            ).run()
            _ = try await Command(["--socket", rig.path, "status"]).run()
            #expect(rig.hearing.asks.map(\.what) == [.listMeetings, .readMeeting, .hearFile])
            #expect(rig.hearing.asks.allSatisfy { $0.caller == "AwaazCommand" })
        }
    }
}

extension SocketTests.AccessKindsTests {
    // ADR 0015 D19
    @Test func theCommandsOwnCallerIsTheProgramThatRanIt() async throws {
        let rig = try rig(allowed: [.readTakes])
        let folder = URL(filePath: try Rig.makeFolder())
        defer { try? FileManager.default.removeItem(at: folder) }
        let command = Bundle(for: SocketTests.CommandTests.Marker.self).bundleURL
            .deletingLastPathComponent().appending(path: "AwaazCommand")
        let named = folder.appending(path: Posix.commandName)
        try FileManager.default.copyItem(at: command, to: named)
        let process = Process()
        process.executableURL = named
        process.arguments = ["--socket", rig.path, "meetings", "list"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        let caller = try #require(rig.hearing.asks.first?.caller)
        #expect(caller != Posix.commandName)
        #expect(ProcessInfo.processInfo.processName.hasPrefix(caller))
    }
}

extension SocketTests.AccessKindsTests {
    typealias Lines = SocketTests.OneRequestTests

    // ADR 0015 D20
    @Test(.timeLimit(.minutes(1))) func revokingReadsEndsAReadNotYetHandedOverWithOff() async throws
    {
        let (reached, reachedSink) = AsyncStream.makeStream(of: Void.self)
        let (release, releaseSink) = AsyncStream.makeStream(of: Void.self)
        let rig = try Rig(
            hearing: Lines.hearing(Lines.lines(2_000)),
            handing: {
                reachedSink.yield()
                _ = await release.first()
            })
        let connection = try rig.connect()
        connection.client.send(Lines.read)
        _ = await reached.first()
        rig.server.revoke([.readTakes])
        #expect(try await connection.next() == .failed(.off))
        releaseSink.finish()
        guard case .status = try await connection.ask(.status) else {
            Issue.record("no line of the revoked read may follow its off")
            return
        }
    }

    // ADR 0015 D20
    @Test(.timeLimit(.minutes(1))) func revokingReadsStopsAnAnswerAlreadyHandedToASlowReader()
        async throws
    {
        let lines = Lines.lines(20_000)
        let rig = try Rig(hearing: Lines.hearing(lines))
        let connection = Connection(try RemoteClient(path: rig.path, heldEvents: 8))
        connection.client.send(Lines.read)
        guard case .meetingLine = try await connection.next() else {
            Issue.record("expected the read's first line")
            return
        }
        rig.server.revoke([.readTakes])
        let (received, end) = try await Lines.readAll(connection)
        #expect(received.count < lines.count - 1)
        #expect(end == .failed(.off))
        guard case .status = try await connection.ask(.status) else {
            Issue.record("the connection should answer after the read ended off")
            return
        }
    }

    // ADR 0015 D20
    @Test(.timeLimit(.minutes(1))) func revokingHearingEndsARunningTranscribeWithOffAndLeavesReads()
        async throws
    {
        let rig = try rig(allowed: [.hearFiles, .readTakes])
        let hearer = try rig.connect()
        hearer.transcribe()
        let call = try #require(await rig.nextCall())
        let reader = try rig.connect()
        reader.client.send(Lines.read)
        rig.server.revoke([.hearFiles])
        #expect(try await hearer.next() == .failed(.off))
        #expect(await call.ending.first() == .failed(.cancelled))
        var end: Event?
        while let event = try await reader.next() {
            end = event
            if event == .done { break }
        }
        #expect(end == .done)
    }

    // ADR 0015 D20
    @Test(.timeLimit(.minutes(1)))
    func anUpdateTheRecognizerSendsAfterTheRevokeNeverReachesTheCaller() async throws {
        let rig = try rig(allowed: [.hearFiles])
        let hearer = try rig.connect()
        hearer.transcribe(TranscribeRequest(locale: "en-US", shaped: false, live: true))
        let call = try #require(await rig.nextCall())
        rig.server.revoke([.hearFiles])
        #expect(await call.ending.first() == .failed(.cancelled))
        call.updates(TranscriptUpdate(text: "Hello wor"))
        #expect(try await hearer.next() == .failed(.off))
        guard case .status = try await hearer.ask(.status) else {
            Issue.record("no update of the revoked transcribe may follow its off")
            return
        }
    }

    // ADR 0015 D21
    @Test(.timeLimit(.minutes(1)))
    func stoppingRightAfterTheRevokeStillEndsASlowReadWithOff() async throws {
        let lines = Lines.lines(20_000)
        let rig = try Rig(hearing: Lines.hearing(lines))
        let connection = Connection(try RemoteClient(path: rig.path, heldEvents: 8))
        connection.client.send(Lines.read)
        guard case .meetingLine = try await connection.next() else {
            Issue.record("expected the read's first line")
            return
        }
        rig.server.revoke([.readTakes])
        rig.server.stop()
        let (received, end) = try await Lines.readAll(connection)
        #expect(received.count < lines.count - 1)
        #expect(end == .failed(.off))
    }
}

extension SocketTests.AccessKindsTests {
    func run(_ executable: URL, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
    }

    func command(named name: String, in folder: URL) throws -> URL {
        let built = Bundle(for: SocketTests.CommandTests.Marker.self).bundleURL
            .deletingLastPathComponent().appending(path: "AwaazCommand")
        let named = folder.appending(path: name)
        try FileManager.default.copyItem(at: built, to: named)
        return named
    }

    // ADR 0015 D19
    @Test func aShellBetweenTheProgramAndTheCommandIsWalkedPast() async throws {
        let rig = try rig(allowed: [.readTakes])
        let folder = URL(filePath: try Rig.makeFolder())
        defer { try? FileManager.default.removeItem(at: folder) }
        let awaaz = try command(named: Posix.commandName, in: folder)
        try run(
            URL(filePath: "/bin/sh"),
            [
                "-c",
                "'\(awaaz.path(percentEncoded: false))' --socket '\(rig.path)' meetings list; exit 0",
            ])
        let caller = try #require(rig.hearing.asks.first?.caller)
        #expect(caller != "sh")
        #expect(ProcessInfo.processInfo.processName.hasPrefix(caller))
    }

    // ADR 0015 D19
    @Test func aCallersNameNeverCarriesAControlOrDirectionCharacter() async throws {
        let rig = try rig(allowed: [.readTakes])
        let folder = URL(filePath: try Rig.makeFolder())
        defer { try? FileManager.default.removeItem(at: folder) }
        let tricky = try command(named: "Note\u{202E}well\u{1B}", in: folder)
        try run(tricky, ["--socket", rig.path, "meetings", "list"])
        #expect(rig.hearing.asks.first?.caller == "Note\u{FFFD}well\u{FFFD}")
    }
}
