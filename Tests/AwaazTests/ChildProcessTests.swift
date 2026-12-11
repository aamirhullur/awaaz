import AwaazTestSupport
import Foundation
import Testing

// ADR 0013 D405
@Suite nonisolated struct ChildProcessTests {
    static let owner = "AwaazTestSupport/ChildProcess.swift"

    static var start: Regex<AnyRegexOutput> {
        let called = SourceScan.name("Process") + #"\s*(?:\.\s*(?:init|run|launchedProcess)\s*)?\("#
        let typed = #":\s*(?:(?:\#(SourceScan.modules))\s*\.\s*)?Process\s*=\s*\.\s*init\s*\("#
        return SourceScan.regex("(?:\(called))|(?:\(typed))")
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
        "let process = Foundation.Process()",
        "let process = Foundation . Process.init()",
        #"let ls = Process.launchedProcess(launchPath: "/bin/ls", arguments: [])"#,
        "let process: Process = .init()",
        "let process: Foundation.Process = .init()",
        "let process: Process = Process()",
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
        "let shown: ChildProcess = .init(executable)",
        "let process: Process? = nil",
        "let kind: ProcessInfo.ThermalState = .nominal",
        "Mine.Process()",
    ])
    func aChildFromTheOwnerIsNotFound(code: String) {
        #expect(Self.starts(in: code) == 0, "counted: \(code)")
    }

    @Test(.scan) func onlyChildProcessStartsAProcess() throws {
        for file in SourceScan.testFiles() where file != Self.owner {
            let found = Self.starts(in: try SourceScan.testText(of: file))
            if found > 0 {
                Issue.record(
                    "\(file) starts a Process by hand \(found) times; use ChildProcess, which keeps the child's stderr for the failure message (ADR 0013 D405)"
                )
            }
        }
    }

    static let shell = URL(filePath: "/bin/sh")

    // ADR 0013 D421
    static func holders(ofPipesIn pid: pid_t) async -> String {
        let lsof = URL(filePath: "/usr/sbin/lsof")
        guard let own = try? await ChildProcess.run(lsof, ["-nP", "-p", "\(pid)"]),
            let every = try? await ChildProcess.run(lsof, ["-nP"])
        else { return "lsof did not run" }
        let ends = Set(
            own.text.split(separator: "\n").filter { $0.contains("PIPE") }.flatMap {
                $0.matches(of: /0x[0-9a-f]+/).map { String($0.output) }
            })
        return every.text.split(separator: "\n").filter { line in
            line.contains("PIPE") && ends.contains { line.contains($0) }
        }.joined(separator: "\n")
    }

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

    @Test(.timeLimit(.minutes(1))) func moreOutputThanAPipeHoldsNeverStallsTheChild() async throws {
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

    @Test(.timeLimit(.minutes(1))) func aChildReadsWhatTheTestWritesAndStopsWhenAsked() async throws
    {
        let echo = try ChildProcess(Self.shell, ["-c", "read line; echo got $line"], input: true)
        try echo.write(Data("hello\n".utf8))
        let finished = await echo.finished()
        #expect(finished.succeeded, "\(finished.report)")
        #expect(finished.text == "got hello\n")
        let waiting = try ChildProcess(Self.shell, ["-c", "read line"], input: true)
        let stopped = await waiting.stop()
        #expect(!stopped.exited && stopped.status == SIGTERM)
    }

    @Test(.timeLimit(.minutes(1))) func itsScratchFolderIsGoneOnceItFinishes() async throws {
        let child = try ChildProcess(
            Self.shell, ["-c", "echo out; echo err >&2; read line"], input: true)
        let folder = child.folder.path(percentEncoded: false)
        #expect(FileManager.default.fileExists(atPath: folder))
        try child.write(Data("go\n".utf8))
        try child.closeInput()
        let finished = await child.finished()
        #expect(finished.succeeded, "\(finished.report)")
        #expect(!FileManager.default.fileExists(atPath: folder))
    }

    @Test(.timeLimit(.minutes(1))) func whatAChildSaidIsThereBeforeTheTestWaitsForIt() async throws
    {
        let child = try ChildProcess(
            Self.shell, ["-c", "echo early >&2; read line; exit 4"], input: true)
        #expect(await eventually { child.errorsSoFar == "early\n" }, "\(child.errorsSoFar)")
        #expect(child.reportSoFar == "the child is still running, its stderr so far: early\n")
        try child.write(Data("go\n".utf8))
        let finished = await child.finished()
        #expect(!FileManager.default.fileExists(atPath: child.folder.path(percentEncoded: false)))
        #expect(child.errorsSoFar == "early\n")
        #expect(child.reportSoFar == finished.report)
        #expect(finished.report == "the child exited 4, its stderr: early\n")
    }

    @Test(.timeLimit(.minutes(1))) func aChildPastItsDeadlineIsStoppedAndSaysSo() async throws {
        let waiting = try ChildProcess(
            Self.shell, ["-c", "echo waiting >&2; read line"], input: true)
        #expect(await eventually { waiting.errorsSoFar == "waiting\n" })
        let stopped = await waiting.finished(within: .milliseconds(100))
        #expect(stopped.stoppedPastDeadline)
        #expect(!stopped.exited && stopped.status == SIGTERM)
        #expect(
            stopped.report == "the child was stopped past its deadline 15, its stderr: waiting\n")
        let quick = try ChildProcess(Self.shell, ["-c", "exit 0"])
        let ended = await quick.finished(within: .seconds(50))
        #expect(!ended.stoppedPastDeadline)
        #expect(ended.succeeded, "\(ended.report)")
    }

    @Test(.timeLimit(.minutes(1))) func aChildThatIgnoresTheStopIsKilledAfterTheGrace()
        async throws
    {
        let deaf = try ChildProcess(
            Self.shell, ["-c", "trap '' TERM; echo deaf >&2; read line"], input: true)
        #expect(await eventually { deaf.errorsSoFar == "deaf\n" })
        let killed = await deaf.finished(
            within: .milliseconds(100), killingAfter: .milliseconds(100))
        #expect(killed.stoppedPastDeadline)
        #expect(!killed.exited && killed.status == SIGKILL)
        #expect(killed.report == "the child was stopped past its deadline 9, its stderr: deaf\n")
    }

    @Test(.timeLimit(.minutes(1))) func aCancelledWaitStopsTheChildAndStillReports() async throws {
        let child = try ChildProcess(
            Self.shell, ["-c", "echo waiting >&2; read line"], input: true)
        #expect(await eventually { child.errorsSoFar == "waiting\n" })
        let waiting = Task { await child.finished() }
        waiting.cancel()
        let stopped = await waiting.value
        #expect(!stopped.exited && stopped.status == SIGTERM)
        #expect(stopped.report == "the child died on signal 15, its stderr: waiting\n")
    }

    // ADR 0013 D405
    @Test(.timeLimit(.minutes(1))) func aWriteToAChildThatIsGoneFailsWithItsReport() async throws {
        let child = try ChildProcess(
            Self.shell, ["-c", "echo gone >&2; exit 5"], input: true)
        let finished = await child.finished()
        #expect(finished.report == "the child exited 5, its stderr: gone\n")
        let error = try #require(throws: ChildProcess.WriteFailed.self) {
            try child.write(Data(#"{"type":"left"}"#.utf8))
        }
        #expect(error.report == finished.report)
        #expect(error.description.hasSuffix("): \(finished.report)"), "\(error)")
        let silent = try ChildProcess(Self.shell, ["-c", "exit 0"])
        let unwritable = try #require(throws: ChildProcess.WriteFailed.self) {
            try silent.write(Data("hello\n".utf8))
        }
        #expect(unwritable.cause == "it was started without input: true")
        _ = await silent.finished()
    }

    // ADR 0013 D412
    @Test(.timeLimit(.minutes(1)))
    func aWriteToAChildThatIsGoneFailsWhileAnotherProcessStillHoldsItsInput() async throws {
        let child = try ChildProcess(
            Self.shell, ["-c", "exec 3<&0; cat <&3 >/dev/null & echo gone >&2; exit 5"],
            input: true)
        defer { try? child.closeInput() }
        let finished = await child.finished()
        #expect(finished.report == "the child exited 5, its stderr: gone\n")
        let error = try #require(throws: ChildProcess.WriteFailed.self) {
            try child.write(Data(#"{"type":"left"}"#.utf8))
        }
        #expect(error.report == finished.report)
        #expect(error.cause == "the child has ended")
    }

    // ADR 0013 D412
    @Test(.timeLimit(.minutes(1))) func aChildHoldsNoFileOfTheTestProcessButItsOwnThree()
        async throws
    {
        let opened = open("/dev/null", O_RDONLY)
        try #require(opened != -1)
        defer { close(opened) }
        let marked = fcntl(opened, F_DUPFD, 200)
        defer { if marked != -1 { close(marked) } }
        try #require(marked >= 200 && marked < 256, "file \(marked)")
        try #require(
            fcntl(marked, F_GETFD) & FD_CLOEXEC == 0, "file \(marked) stays open at launch")
        let reading = try ChildProcess(Self.shell, ["-c", "read line"], input: true)
        let listed = try await ChildProcess.run(
            Self.shell,
            [
                "-c",
                "exec 9</dev/null; fd=3; while [ $fd -lt 256 ]; do [ -e /dev/fd/$fd ] && echo $fd; fd=$((fd + 1)); done; exit 0",
            ])
        _ = await reading.stop()
        #expect(listed.succeeded, "\(listed.report)")
        #expect(
            listed.text == "9\n",
            "the child lists only its own file 9, not the test process's file \(marked): \(listed.text)"
        )
    }

    // ADR 0013 D412
    @Test(.timeLimit(.minutes(1)))
    func aWriteToARunningChildThatClosedItsInputFailsOnTheBrokenPipe() async throws {
        let child = try ChildProcess(
            Self.shell, ["-c", "exec 0<&-; echo closed >&2; exec sleep 60"], input: true)
        let closed = await eventually { child.errorsSoFar == "closed\n" }
        var failure: ChildProcess.WriteFailed?
        if closed {
            do {
                try child.write(Data(#"{"type":"left"}"#.utf8))
            } catch {
                failure = error as? ChildProcess.WriteFailed
            }
        }
        var pipes = "not listed"
        // ADR 0013 D421
        if closed, failure == nil {
            pipes = await Self.holders(ofPipesIn: getpid())
        }
        _ = await child.stop()
        try #require(closed, "the child closed its input")
        let error = try #require(
            failure, "a write to a closed input fails; the pipes held then:\n\(pipes)")
        #expect(error.cause != "the child has ended")
        #expect(error.report == "the child is still running, its stderr so far: closed\n")
    }
}
