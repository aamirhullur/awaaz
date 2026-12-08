import AwaazTestSupport
import Foundation
import Testing

// ADR 0013 D398
@Suite nonisolated struct ChildProcessTests {
    static let owner = "AwaazTestSupport/ChildProcess.swift"

    static var start: Regex<AnyRegexOutput> {
        SourceScan.regex(
            #"(^|[^\w.])Process\s*(\.\s*init\s*)?\(|(^|[^\w.])Process\s*\.\s*run\s*\("#)
    }

    static func starts(in text: String) -> Int {
        SourceScan.code(text).matches(of: start).count
    }

    @Test(arguments: [
        "let process = Process()",
        "let process = Process.init()",
        "let process = Process ()",
        #"try Process.run(URL(filePath: "/bin/sh"), arguments: [])"#,
        "running.append(Process())",
    ])
    func aProcessStartedByHandIsFound(code: String) {
        #expect(Self.starts(in: code) == 1, "missed: \(code)")
    }

    @Test(arguments: [
        "let child = try ChildProcess(executable)",
        "let name = ProcessInfo.processInfo.processName",
        "private let running = Mutex<[ChildProcess]>([])",
        "// let process = Process()",
        #"let text = "Process()""#,
        "child.process.terminate()",
    ])
    func aChildFromTheOwnerIsNotFound(code: String) {
        #expect(Self.starts(in: code) == 0, "counted: \(code)")
    }

    @Test func onlyChildProcessStartsAProcess() throws {
        for file in SourceScan.testFiles() where file != Self.owner {
            let found = Self.starts(in: try SourceScan.testText(of: file))
            if found > 0 {
                Issue.record(
                    "\(file) starts a Process by hand \(found) times; use ChildProcess, which keeps the child's stderr for the failure message (ADR 0013 D398)"
                )
            }
        }
    }

    static let shell = URL(filePath: "/bin/sh")

    @Test func aFailedChildsStderrIsInItsReport() async throws {
        let child = try await ChildProcess.run(
            Self.shell, ["-c", "echo said; echo the cause >&2; exit 3"])
        #expect(!child.succeeded)
        #expect(child.exited && child.status == 3)
        #expect(child.text == "said\n")
        #expect(child.errors == "the cause\n")
        #expect(child.report == "the child exited 3, its stderr: the cause\n")
        #expect(ChildProcess.Failed(child).description == child.report)
    }

    @Test func aChildKilledBySignalSaysSo() async throws {
        let child = try await ChildProcess.run(
            Self.shell, ["-c", "echo last words >&2; kill -9 $$"])
        #expect(!child.exited)
        #expect(child.status == SIGKILL)
        #expect(child.report.hasPrefix("the child died on signal 9"))
        #expect(child.errors == "last words\n")
    }

    @Test func moreOutputThanAPipeHoldsNeverStallsTheChild() async throws {
        let child = try await ChildProcess.run(
            Self.shell, ["-c", "head -c 300000 /dev/zero; head -c 300000 /dev/zero >&2"])
        #expect(child.succeeded, "\(child.report.prefix(200))")
        #expect(child.output.count == 300_000)
        #expect(child.errors.utf8.count == 300_000)
    }

    @Test func stderrCanJoinTheOutputInOrder() async throws {
        let child = try await ChildProcess.run(
            Self.shell, ["-c", "echo one; echo two >&2; echo three"], errorsInOutput: true)
        #expect(child.text == "one\ntwo\nthree\n")
        #expect(child.errors == child.text)
    }

    @Test func aChildReadsWhatTheTestWritesAndStopsWhenAsked() async throws {
        let echo = try ChildProcess(Self.shell, ["-c", "read line; echo got $line"], input: true)
        try #require(echo.input).write(contentsOf: Data("hello\n".utf8))
        let finished = await echo.finished()
        #expect(finished.succeeded, "\(finished.report)")
        #expect(finished.text == "got hello\n")
        let waiting = try ChildProcess(Self.shell, ["-c", "read line"], input: true)
        let stopped = await waiting.stop()
        #expect(!stopped.exited && stopped.status == SIGTERM)
    }

    @Test func itsScratchFolderIsGoneOnceItFinishes() async throws {
        let child = try ChildProcess(
            Self.shell, ["-c", "echo out; echo err >&2; read line"], input: true)
        let folder = child.folder.path(percentEncoded: false)
        #expect(FileManager.default.fileExists(atPath: folder))
        let input = try #require(child.input)
        try input.write(contentsOf: Data("go\n".utf8))
        try input.close()
        let finished = await child.finished()
        #expect(finished.succeeded, "\(finished.report)")
        #expect(!FileManager.default.fileExists(atPath: folder))
    }
}
