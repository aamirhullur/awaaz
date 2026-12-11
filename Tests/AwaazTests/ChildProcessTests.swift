import AwaazTestSupport
import Darwin
import Foundation
import Synchronization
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

    // ADR 0013 D423
    static func pipeEnds(of pid: pid_t, _ file: Int32) -> (end: UInt64, other: UInt64)? {
        var info = pipe_fdinfo()
        let size = Int32(MemoryLayout<pipe_fdinfo>.size)
        guard proc_pidfdinfo(pid, file, PROC_PIDFDPIPEINFO, &info, size) == size else { return nil }
        return (info.pipeinfo.pipe_handle, info.pipeinfo.pipe_peerhandle)
    }

    static func pipeFiles(of pid: pid_t) -> [Int32] {
        let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard bytes > 0 else { return [] }
        let stride = MemoryLayout<proc_fdinfo>.stride
        var files = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bytes) / stride + 32)
        let got = files.withUnsafeMutableBytes {
            proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count))
        }
        guard got > 0 else { return [] }
        return files.prefix(Int(got) / stride).filter {
            $0.proc_fdtype == UInt32(PROX_FDTYPE_PIPE)
        }.map(\.proc_fd)
    }

    static func name(of pid: pid_t) -> String {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return "gone" }
        let name = withUnsafeBytes(of: info.pbi_comm) {
            String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
        }
        return pid == getpid() ? "\(name), the test process" : "\(name), parent \(info.pbi_ppid)"
    }

    static func readEnd(of child: ChildProcess) -> UInt64? {
        guard let pipe = child.process.standardInput as? Pipe else { return nil }
        return pipeEnds(of: getpid(), pipe.fileHandleForWriting.fileDescriptor)?.other
    }

    static func holders(of end: UInt64) -> [String] {
        let count = proc_listallpids(nil, 0)
        var pids = [pid_t](repeating: 0, count: Int(max(count, 0)) + 256)
        let got = pids.withUnsafeMutableBytes {
            proc_listallpids($0.baseAddress, Int32($0.count))
        }
        return pids.prefix(Int(max(got, 0))).filter { $0 > 0 }.flatMap { pid in
            pipeFiles(of: pid).filter { pipeEnds(of: pid, $0)?.end == end }.map {
                "pid \(pid) (\(name(of: pid))) file \($0)"
            }
        }
    }

    final class Race: Sendable {
        let wrote = Mutex<[String]>([])
        let writing = Mutex(3)
    }

    static let closesItsInput = ["-c", "exec 0<&-; echo closed >&2; exec sleep 60"]

    static func writeToClosedInput() async throws -> (wrote: Bool, holders: [String]) {
        let child = try ChildProcess(Self.shell, Self.closesItsInput, input: true)
        let reader = try #require(Self.readEnd(of: child))
        let closed = await eventually { child.errorsSoFar == "closed\n" }
        var wrote = false
        var holders: [String] = []
        if closed {
            do {
                try child.write(Data(#"{"type":"left"}"#.utf8))
                wrote = true
                holders = Self.holders(of: reader)
            } catch {}
        }
        _ = await child.stop()
        try #require(closed, "the child closed its input")
        return (wrote, holders)
    }

    // ADR 0013 D423
    @Test(.timeLimit(.minutes(1)))
    func noChildStartedBesideAnotherHoldsItsInputOpen() async throws {
        let race = Race()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<3 {
                group.addTask {
                    for _ in 0..<40 {
                        let tried = try await Self.writeToClosedInput()
                        if tried.wrote {
                            race.wrote.withLock {
                                $0.append(tried.holders.joined(separator: ", "))
                            }
                        }
                    }
                    race.writing.withLock { $0 -= 1 }
                }
            }
            for _ in 0..<3 {
                group.addTask {
                    while race.writing.withLock({ $0 }) > 0 {
                        _ = try await ChildProcess.run(URL(filePath: "/usr/bin/true"))
                    }
                }
            }
            try await group.waitForAll()
        }
        let found = race.wrote.withLock { $0 }
        #expect(
            found.isEmpty,
            "\(found.count) of 120 writes to a closed input went through; held by: \(found.map { $0.isEmpty ? "a holder gone before it was listed" : $0 })"
        )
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
        // ADR 0013 D423
        if closed, failure == nil, let reader = Self.readEnd(of: child) {
            pipes = Self.holders(of: reader).joined(separator: "\n")
        }
        _ = await child.stop()
        try #require(closed, "the child closed its input")
        let error = try #require(
            failure, "a write to a closed input fails; the pipes held then:\n\(pipes)")
        #expect(error.cause != "the child has ended")
        #expect(error.report == "the child is still running, its stderr so far: closed\n")
    }
}
