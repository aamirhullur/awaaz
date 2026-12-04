import AwaazRemote
import Foundation
import Testing

@testable import Awaaz

extension E2E {
    @Suite @MainActor struct RemoteMeetings {
        struct Run: Sendable {
            let status: Int32
            let output: String
            let errors: String
        }

        static var command: URL {
            E2EEnvironment.appBundle.appending(path: "Contents/Helpers/awaaz")
        }

        static func awaaz(_ arguments: [String]) async throws -> Run {
            let process = Process()
            let (output, errors) = (Pipe(), Pipe())
            process.executableURL = command
            process.arguments = arguments
            process.standardOutput = output
            process.standardError = errors
            let (finished, sink) = AsyncStream.makeStream(of: Run.self)
            process.terminationHandler = { process in
                sink.yield(
                    Run(
                        status: process.terminationStatus,
                        output: String(
                            decoding: output.fileHandleForReading.readDataToEndOfFile(),
                            as: UTF8.self),
                        errors: String(
                            decoding: errors.fileHandleForReading.readDataToEndOfFile(),
                            as: UTF8.self)))
                sink.finish()
            }
            try process.run()
            for await run in finished { return run }
            throw E2EError("awaaz \(arguments.joined(separator: " ")) never ended")
        }

        static func shortRoot() -> URL {
            URL(filePath: NSTemporaryDirectory()).appending(
                path: "ae-\(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
        }

        static func socket(in root: URL) -> String {
            E2EMode.storeDirectory(in: root).appending(path: SocketPlace.fileName)
                .path(percentEncoded: false)
        }

        static func transcript(_ runs: [(String, Run)]) -> String {
            runs.map { command, run in
                "$ awaaz \(command)\n\(run.output)\(run.errors)[exit \(run.status)]\n"
            }.joined(separator: "\n")
        }

        @Test func theCommandReadsTheFixtureMeetingsFromTheRunningApp() async throws {
            let root = Self.shortRoot()
            defer { try? FileManager.default.removeItem(at: root) }
            try await withApp(
                opensWindow: false, root: root,
                arguments: { _ in
                    [E2EMode.answersOtherAppsFlag]
                }
            ) { app in
                let socket = Self.socket(in: root)
                try await Wait.until("the socket", timeout: .seconds(10)) {
                    FileManager.default.fileExists(atPath: socket)
                }
                var runs: [(String, Run)] = []
                for words in [
                    ["meetings", "list"], ["meetings", "show", "last"],
                    ["meetings", "show", "last", "--json"],
                    ["meetings", "show", E2EFixture.unsortedMeetingID.uuidString],
                    ["meetings", "show", "00000000-0000-4000-8000-000000000000"],
                ] {
                    runs.append(
                        (
                            words.joined(separator: " "),
                            try await Self.awaaz(["--socket", socket] + words)
                        ))
                }
                try Self.transcript(runs).write(
                    to: app.artifacts.appending(path: "awaaz-meetings.txt"), atomically: true,
                    encoding: .utf8)
                let list = runs[0].1
                #expect(list.status == 0)
                let rows = list.output.split(separator: "\n")
                #expect(rows.count == 3)
                #expect(rows.first?.hasPrefix(E2EFixture.namedMeetingID.uuidString) == true)
                #expect(rows.first?.hasSuffix("24 min  ready  8 lines  Safari call") == true)
                #expect(rows.last?.contains("interrupted") == true)
                let markdown = runs[1].1
                #expect(markdown.status == 0)
                #expect(markdown.output.hasPrefix("# Safari call\n\n"))
                #expect(markdown.output.contains("With You, Priya, and Speaker 3."))
                #expect(
                    markdown.output.contains("**You** (0:04): Hi both, can you hear me all right?"))
                let json = runs[2].1
                #expect(json.status == 0)
                let object = try #require(
                    try JSONSerialization.jsonObject(with: Data(json.output.utf8))
                        as? [String: Any])
                #expect(object["id"] as? String == E2EFixture.namedMeetingID.uuidString)
                #expect(object["marks"] as? [Double] == [207])
                let lines = try #require(object["lines"] as? [[String: Any]])
                #expect(lines.count == 8)
                #expect(lines.map { $0["track"] as? String }.contains("you"))
                #expect(lines[1]["speaker"] as? String == "Priya")
                #expect(lines[1]["track"] as? String == "them")
                #expect(lines[4]["marks"] as? [Double] == [207])
                let unsorted = runs[3].1
                #expect(unsorted.status == 0)
                #expect(
                    unsorted.output.contains("**Them** (0:03): Morning! Did the parcel arrive?"))
                let missing = runs[4].1
                #expect(missing.status == 1)
                #expect(
                    missing.errors == "Awaaz has no meeting 00000000-0000-4000-8000-000000000000.\n"
                )
            }
        }

        @Test func withTheSwitchOffTheCommandNamesIt() async throws {
            let root = Self.shortRoot()
            defer { try? FileManager.default.removeItem(at: root) }
            try await withApp(opensWindow: false, root: root) { app in
                let run = try await Self.awaaz(
                    ["--socket", Self.socket(in: root), "meetings", "show", "last"])
                try Self.transcript([("meetings show last", run)]).write(
                    to: app.artifacts.appending(path: "awaaz-meetings-off.txt"), atomically: true,
                    encoding: .utf8)
                #expect(run.status == 3)
                #expect(run.output.isEmpty)
                #expect(
                    run.errors
                        == "Awaaz is not running, or Let other apps use awaaz is off in its Settings, General.\n"
                )
            }
        }
    }
}
