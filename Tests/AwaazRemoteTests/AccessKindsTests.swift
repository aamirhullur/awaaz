import AwaazCore
import AwaazRemote
import Foundation
import Testing

@testable import AwaazCommand
@testable import AwaazRemote

extension SocketTests {
    @Suite struct AccessKindsTests {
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
