import AwaazRemote
import Darwin
import Foundation
import Testing

@testable import AwaazCommand
@testable import AwaazRemote

extension SocketTests {
    @Suite struct CommandTests {
        final class Marker {}

        struct Run: Sendable {
            let status: Int32
            let output: String
            let errors: String
        }

        final class Command: Sendable {
            let process = Process()
            let finished: AsyncStream<Run>
            private let output = Pipe()
            private let errors = Pipe()

            static func screen() throws -> (screen: Int32, output: FileHandle) {
                var screen: Int32 = 0
                var output: Int32 = 0
                guard openpty(&screen, &output, nil, nil, nil) == 0 else {
                    throw RemoteError.system(call: "openpty", errno: errno)
                }
                Posix.nonBlocking(screen)
                return (screen, FileHandle(fileDescriptor: output, closeOnDealloc: true))
            }

            static func shown(on screen: Int32) -> String {
                var bytes: [UInt8] = []
                var chunk = [UInt8](repeating: 0, count: 4096)
                while true {
                    let count = chunk.withUnsafeMutableBytes {
                        Darwin.read(screen, $0.baseAddress, $0.count)
                    }
                    guard count > 0 else { break }
                    bytes += chunk[..<count]
                }
                close(screen)
                return String(decoding: bytes, as: UTF8.self)
            }

            init(_ arguments: [String], in directory: URL? = nil, onTerminal: Bool = false) throws {
                let executable = Bundle(for: Marker.self).bundleURL.deletingLastPathComponent()
                    .appending(path: "AwaazCommand")
                let (finished, sink) = AsyncStream.makeStream(of: Run.self)
                self.finished = finished
                process.executableURL = executable
                process.arguments = arguments
                process.currentDirectoryURL = directory
                let terminal = onTerminal ? try Self.screen() : nil
                process.standardOutput = terminal?.output ?? output
                process.standardError = errors
                let (output, errors) = (output, errors)
                let screen = terminal?.screen
                process.terminationHandler = { process in
                    sink.yield(
                        Run(
                            status: process.terminationStatus,
                            output: screen.map(Self.shown(on:))
                                ?? String(
                                    decoding: output.fileHandleForReading.readDataToEndOfFile(),
                                    as: UTF8.self),
                            errors: String(
                                decoding: errors.fileHandleForReading.readDataToEndOfFile(),
                                as: UTF8.self)))
                    sink.finish()
                }
                try process.run()
            }

            func run() async -> Run? { await finished.first() }
        }

        let heard = Transcript(text: "Hello world.", heard: .seconds(2), engine: .parakeet)

        @Test func statusPrintsALine() async throws {
            let rig = try Rig()
            let run = try #require(await Command(["--socket", rig.path, "status"]).run())
            #expect(run.status == 0)
            #expect(run.output == "Awaaz 9.9, protocol 1: English models ready, idle\n")
            let json = try #require(
                await Command(["status", "--json", "--socket", rig.path]).run())
            #expect(
                json.output
                    == #"{"app":"9.9","english":"ready","take":false,"type":"status","v":1}"# + "\n"
            )
        }

        func audio(named name: String = "note.wav") throws -> URL {
            let folder = URL(filePath: try Rig.makeFolder())
            let file = folder.appending(path: name)
            try Data("audio bytes".utf8).write(to: file)
            return file
        }

        @Test func transcribeSendsTheFileOfARelativePathAndPrintsTheText() async throws {
            let rig = try Rig()
            let file = try audio()
            defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
            let command = try Command(
                ["--socket", rig.path, "transcribe", "note.wav", "--raw", "--locale", "en-GB"],
                in: file.deletingLastPathComponent())
            let call = try #require(await rig.nextCall())
            #expect(call.request == TranscribeRequest(locale: "en-GB", shaped: false))
            #expect(call.content == Array("audio bytes".utf8))
            call.steps.yield(.finish(heard))
            let run = try #require(await command.run())
            #expect(run.status == 0)
            #expect(run.output == "Hello world.\n")
        }

        @Test func liveJSONPrintsEveryEventAsALine() async throws {
            let rig = try Rig()
            let file = try audio()
            let command = try Command([
                "--socket", rig.path, "transcribe", file.path(percentEncoded: false), "--live",
                "--json",
            ])
            let call = try #require(await rig.nextCall())
            call.steps.yield(.update(TranscriptUpdate(text: "Hello wor")))
            call.steps.yield(.finish(heard))
            let run = try #require(await command.run())
            #expect(run.status == 0)
            #expect(
                run.output.split(separator: "\n") == [
                    #"{"text":"Hello wor","type":"update","v":1}"#,
                    #"{"engine":"parakeet","heard":2,"text":"Hello world.","type":"finished","v":1}"#,
                ])
        }

        @Test func aTranscriptsHiddenCharactersAreEscapedInJSONAndReplacedOnATerminal()
            async throws
        {
            let rig = try Rig()
            let file = try audio()
            let said = Transcript(text: "pay \u{202E}321", heard: .seconds(1), engine: .apple)
            let json = try Command([
                "--socket", rig.path, "transcribe", file.path(percentEncoded: false), "--json",
            ])
            try #require(await rig.nextCall()).steps.yield(.finish(said))
            let printed = try #require(await json.run())
            #expect(printed.output.contains(#""text":"pay \u202E321""#))
            #expect(!printed.output.unicodeScalars.contains("\u{202E}"))
            let terminal = try Command(
                ["--socket", rig.path, "transcribe", file.path(percentEncoded: false)],
                onTerminal: true)
            try #require(await rig.nextCall()).steps.yield(.finish(said))
            let shown = try #require(await terminal.run())
            #expect(shown.output == "pay \u{FFFD}321\r\n")
        }

        @Test(arguments: [
            (TranscribeFailure.busy, Outcome.busy), (.off, .off), (.modelsPreparing, .notReady),
            (.fileUnreadable, .failed), (.unsupportedAudio, .failed), (.unsupportedLocale, .failed),
            (.tooLong, .failed),
        ])
        func aFailureExitsWithItsCodeAndOneLine(
            failure: TranscribeFailure, outcome: Outcome
        ) async throws {
            let rig = try Rig()
            let file = try audio()
            let command = try Command([
                "--socket", rig.path, "transcribe", file.path(percentEncoded: false),
            ])
            let call = try #require(await rig.nextCall())
            call.steps.yield(.fail(failure))
            let run = try #require(await command.run())
            #expect(run.status == outcome.rawValue)
            #expect(run.output.isEmpty)
            #expect(run.errors == Outcome.message(failure) + "\n")
        }

        @Test func aFileTheCallerCannotOpenFailsBeforeAwaazIsAsked() async throws {
            let rig = try Rig()
            let file = try audio()
            chmod(file.path(percentEncoded: false), 0)
            let run = try #require(
                await Command([
                    "--socket", rig.path, "transcribe", file.path(percentEncoded: false),
                ]).run())
            #expect(run.status == Outcome.failed.rawValue)
            #expect(
                run.errors
                    == "awaaz could not open \(file.path(percentEncoded: false)): permission denied.\n"
            )
            #expect(try await rig.connect().ask(.status) == .status(rig.hearing.report))
        }

        @Test func aMissingFileIsNamedAndStillAJSONLine() async throws {
            let rig = try Rig()
            let file = try audio()
            try FileManager.default.removeItem(at: file)
            let run = try #require(
                await Command([
                    "--socket", rig.path, "transcribe", file.path(percentEncoded: false), "--json",
                ]).run())
            #expect(run.status == Outcome.failed.rawValue)
            #expect(run.output == #"{"reason":"fileUnreadable","type":"failed","v":1}"# + "\n")
            #expect(
                run.errors
                    == "awaaz could not open \(file.path(percentEncoded: false)): it does not exist.\n"
            )
        }

        @Test func aLocaleAwaazCannotHearIsNamed() async throws {
            let rig = try Rig()
            let file = try audio()
            let command = try Command([
                "--socket", rig.path, "transcribe", file.path(percentEncoded: false),
                "--locale", "fr-FR",
            ])
            let call = try #require(await rig.nextCall())
            call.steps.yield(.fail(.unsupportedLocale))
            let run = try #require(await command.run())
            #expect(run.status == Outcome.failed.rawValue)
            #expect(run.errors == "Awaaz cannot hear fr-FR on this Mac.\n")
        }

        @Test func noAppExitsAsNotRunning() async throws {
            let rig = try Rig()
            rig.server.stop()
            let run = try #require(await Command(["--socket", rig.path, "status"]).run())
            #expect(run.status == Outcome.notRunning.rawValue)
            #expect(run.errors == Session.notReachable + "\n")
        }

        @Test func controlCCancelsTheRequest() async throws {
            let rig = try Rig()
            let file = try audio()
            let command = try Command([
                "--socket", rig.path, "transcribe", file.path(percentEncoded: false),
            ])
            let call = try #require(await rig.nextCall())
            command.process.interrupt()
            #expect(await call.ending.first() == .failed(.cancelled))
            let run = try #require(await command.run())
            #expect(run.status == Outcome.cancelled.rawValue)
            #expect(run.errors == "Cancelled.\n")
        }

        @Test func aRequestATakeCutOffSaysToTryAgainNotCancelled() async throws {
            let rig = try Rig()
            let file = try audio()
            let command = try Command([
                "--socket", rig.path, "transcribe", file.path(percentEncoded: false),
            ])
            let call = try #require(await rig.nextCall())
            call.steps.yield(.fail(.cancelled))
            let run = try #require(await command.run())
            #expect(run.status == Outcome.busy.rawValue)
            #expect(run.errors == Outcome.takenBack + "\n")
        }

        @Test func anAppOlderThanAReadSaysToUpdateAwaaz() async throws {
            let folder = try Rig.makeFolder()
            defer { try? FileManager.default.removeItem(atPath: folder) }
            let path = folder + "/" + SocketPlace.fileName
            let listener = try Posix.streamSocket()
            defer { close(listener) }
            try Posix.bind(listener, to: path)
            try #require(Darwin.listen(listener, 1) == 0)
            let app = Task.detached {
                let fd = accept(listener, nil, nil)
                var byte: UInt8 = 0
                while read(fd, &byte, 1) > 0, byte != 10 {}
                let line = Array(#"{"v":1,"type":"rejected","reason":"unreadableLine"}"#.utf8)
                _ = (line + [10]).withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
                while read(fd, &byte, 1) > 0 {}
                close(fd)
            }
            let run = try #require(await Command(["--socket", path, "meetings", "list"]).run())
            await app.value
            #expect(run.status == Outcome.failed.rawValue)
            #expect(
                run.errors == "The running Awaaz is older than this awaaz command; update Awaaz.\n")
        }

        @Test func markdownPrintsEachPieceAsItArrives() async throws {
            let folder = try Rig.makeFolder()
            defer { try? FileManager.default.removeItem(atPath: folder) }
            let path = folder + "/" + SocketPlace.fileName
            let listener = try Posix.streamSocket()
            defer { close(listener) }
            try Posix.bind(listener, to: path)
            try #require(Darwin.listen(listener, 1) == 0)
            let app = Task.detached {
                let fd = accept(listener, nil, nil)
                var byte: UInt8 = 0
                while read(fd, &byte, 1) > 0, byte != 10 {}
                let line = Array(##"{"v":1,"type":"text","text":"# Launch\n\n"}"##.utf8)
                _ = (line + [10]).withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
                close(fd)
            }
            let run = try #require(
                await Command(["--socket", path, "meetings", "show", "last"]).run())
            await app.value
            #expect(run.output == "# Launch\n\n")
            #expect(run.errors == "Awaaz closed the connection.\n")
            #expect(run.status == Outcome.failed.rawValue)
        }

        @Test func anAppNewerThanTheCommandSaysToUseTheAppsCommand() async throws {
            let folder = try Rig.makeFolder()
            defer { try? FileManager.default.removeItem(atPath: folder) }
            let path = folder + "/" + SocketPlace.fileName
            let listener = try Posix.streamSocket()
            defer { close(listener) }
            try Posix.bind(listener, to: path)
            try #require(Darwin.listen(listener, 1) == 0)
            let app = Task.detached {
                let fd = accept(listener, nil, nil)
                let line = Array(
                    #"{"v":2,"type":"status","app":"9.9","english":"ready","take":false}"#.utf8)
                _ = (line + [10]).withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
                var byte: UInt8 = 0
                while read(fd, &byte, 1) > 0 {}
                close(fd)
            }
            let run = try #require(await Command(["--socket", path, "status"]).run())
            await app.value
            #expect(run.status == Outcome.failed.rawValue)
            #expect(
                run.errors
                    == "This awaaz command is older than the running app; use the awaaz inside Awaaz.app.\n"
            )
        }

        @Test func aLiveLineStaysOnOneRow() {
            #expect(LiveLine.fitting("Hello there", columns: 80) == "Hello there")
            #expect(LiveLine.fitting("one\ntwo\u{1B}[2J", columns: 80) == "one two [2J")
            let long = String(repeating: "word ", count: 100) + "end"
            let fitted = LiveLine.fitting(long, columns: 40)
            #expect(fitted.count == 39)
            #expect(fitted.hasPrefix("...") && fitted.hasSuffix("word end"))
            let wide = LiveLine.fitting(String(repeating: "\u{4F60}", count: 100), columns: 21)
            #expect(wide == "..." + String(repeating: "\u{4F60}", count: 8))
            #expect(LiveLine.fitting("abc\u{202E}def\u{200B}", columns: 80) == "abc def ")
            for columns in 1...6 {
                let narrow = LiveLine.fitting(long, columns: columns)
                #expect(narrow.count <= max(columns - 1, 0), "\(columns) columns: \(narrow)")
            }
        }

        @Test(arguments: [
            ["status", "extra"], ["transcribe"], ["transcribe", "a.wav", "--loud"],
            ["status", "--raw"],
            ["--socket"], [],
        ])
        func aWrongInvocationIsUsage(arguments: [String]) {
            #expect(Invocation.parse(arguments, directory: URL(filePath: "/tmp/")) == nil)
        }
    }
}
