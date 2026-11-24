import Foundation
import Testing

@Suite nonisolated struct VerifyScriptTests {
    static func failures(in log: String) async throws -> [String] {
        let file = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-verify-log-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: file) }
        try log.write(to: file, atomically: true, encoding: .utf8)
        let python = Process()
        python.executableURL = URL(filePath: "/usr/bin/python3")
        python.arguments = [
            "-I", "-c",
            """
            import importlib.util, json, sys
            spec = importlib.util.spec_from_file_location("verify", sys.argv[1])
            verify = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(verify)
            print(json.dumps(verify.failures(open(sys.argv[2], encoding="utf-8").read())))
            """,
            SourceScan.root.appending(path: "script/verify.py").path(percentEncoded: false),
            file.path(percentEncoded: false),
        ]
        let output = Pipe()
        python.standardOutput = output
        let status = try await withCheckedThrowingContinuation {
            (done: CheckedContinuation<Int32, any Error>) in
            python.terminationHandler = { done.resume(returning: $0.terminationStatus) }
            do { try python.run() } catch { done.resume(throwing: error) }
        }
        try #require(status == 0)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        return try JSONDecoder().decode([String].self, from: data)
    }

    @Test func failedTestsAreNamedOnce() async throws {
        let log = """
            \u{25C7} Test plain() started.
            \u{2718} Test plain() recorded an issue at A.swift:1:1: Expectation failed
            \u{2718} Test plain() failed after 0.001 seconds with 1 issue.
            \u{2718} Test "say "hi"" with 2 test cases failed after 0.001 seconds with 2 issues.
            \u{2714} Test passing() passed after 0.001 seconds.
            \u{2718} Test run with 3 tests in 0 suites failed after 0.001 seconds with 3 issues.
            """
        #expect(try await Self.failures(in: log) == ["plain()", #""say "hi"""#])
    }

    @Test func aNameAcrossLinesIsNamedOnOneLine() async throws {
        let log = """
            \u{25C7} Test "two
            lines" started.
            \u{2718} Test "two
            lines" recorded an issue at A.swift:3:43: Expectation failed: Bool(false)
            \u{2718} Test "two
            lines" failed after 0.001 seconds with 1 issue.
            \u{2718} Test run with 1 test in 0 suites failed after 0.001 seconds with 1 issue.
            """
        #expect(try await Self.failures(in: log) == [#""two\nlines""#])
    }
}
