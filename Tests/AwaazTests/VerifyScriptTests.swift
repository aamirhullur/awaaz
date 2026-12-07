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

    static func python(
        _ arguments: [String], environment: [String: String] = [:]
    ) async throws -> (status: Int32, output: String) {
        let python = Process()
        python.executableURL = URL(filePath: "/usr/bin/python3")
        python.arguments = ["-I"] + arguments
        python.environment = ProcessInfo.processInfo.environment.filter {
            $0.key != "AWAAZ_HEAVY_TIMEOUT"
        }.merging(environment) { $1 }
        let output = Pipe()
        python.standardOutput = output
        python.standardError = output
        let status = try await withCheckedThrowingContinuation {
            (done: CheckedContinuation<Int32, any Error>) in
            python.terminationHandler = { done.resume(returning: $0.terminationStatus) }
            do { try python.run() } catch { done.resume(throwing: error) }
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        return (status, String(decoding: data, as: UTF8.self))
    }

    static let bounded = SourceScan.root.appending(path: "script/bounded.py").path(
        percentEncoded: false)

    // ADR 0014 D112
    @Test(.timeLimit(.minutes(1)))
    func aCommandPastItsBoundIsStoppedWithEverythingItStarted() async throws {
        let pidFile = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-bounded-\(UUID().uuidString).pid")
        defer { try? FileManager.default.removeItem(at: pidFile) }
        let path = pidFile.path(percentEncoded: false)
        let ran = try await Self.python([
            Self.bounded, "1", "/bin/sh", "-c", "/bin/sleep 50 & echo $! > '\(path)'; wait",
        ])
        #expect(ran.status == 124, "\(ran.output)")
        #expect(ran.output.contains("ran past 1 s and was stopped"))
        let child = try #require(
            Int32(
                try String(contentsOf: pidFile, encoding: .utf8).trimmingCharacters(
                    in: .whitespacesAndNewlines)))
        #expect(kill(child, 0) == -1, "the command's own child outlived the bound")
    }

    @Test(.timeLimit(.minutes(1)))
    func aCommandWithinItsBoundKeepsItsStatus() async throws {
        let ran = try await Self.python([Self.bounded, "30", "/bin/sh", "-c", "exit 3"])
        #expect(ran.status == 3)
    }

    @Test(.timeLimit(.minutes(1)), arguments: [(nil, "900"), ("7", "7"), ("soon", "900")])
    func theHeavyBoundIsFifteenMinutesUnlessSet(set: String?, seconds: String) async throws {
        let ran = try await Self.python(
            [
                "-c",
                "import sys; sys.path.insert(0, sys.argv[1]); import bounded; print(bounded.limit())",
                SourceScan.root.appending(path: "script").path(percentEncoded: false),
            ], environment: set.map { ["AWAAZ_HEAVY_TIMEOUT": $0] } ?? [:])
        #expect(ran.output.trimmingCharacters(in: .whitespacesAndNewlines) == seconds)
    }

    @Test func everyScriptThatTakesTheHeavyLockBoundsItsWork() throws {
        let scripts = SourceScan.root.appending(path: "script")
        let names = try FileManager.default.contentsOfDirectory(
            atPath: scripts.path(percentEncoded: false))
        var takers: [String] = []
        for name in names.sorted() {
            guard
                let text = try? String(contentsOf: scripts.appending(path: name), encoding: .utf8),
                text.contains("awaaz-heavy.lock")
            else { continue }
            takers.append(name)
            #expect(
                text.contains("bounded.py"),
                "script/\(name) takes /private/tmp/awaaz-heavy.lock without script/bounded.py, so a hang there holds every other worktree's build (ADR 0014 D112)"
            )
        }
        #expect(!takers.isEmpty, "no script takes the heavy lock; this check reads nothing")
        let verify = try String(contentsOf: scripts.appending(path: "verify.py"), encoding: .utf8)
        #expect(
            verify.contains(#"build = bounded.run(["swift", "build", "--build-tests""#),
            "script/verify.py builds its tests without a bound (ADR 0014 D112)")
    }
}
