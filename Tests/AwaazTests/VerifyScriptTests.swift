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
    static let scripts = SourceScan.root.appending(path: "script").path(percentEncoded: false)

    static func driven(_ driver: String) async throws -> String {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-bounded-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let ran = try await python([
            "-c", driver, scripts, folder.path(percentEncoded: false),
        ])
        return ran.output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // ADR 0014 D114
    @Test(.timeLimit(.minutes(1)))
    func aCommandPastItsBoundIsStoppedWithEverythingItStarted() async throws {
        let said = try await Self.driven(
            """
            import os, subprocess, sys, time
            sys.path.insert(0, sys.argv[1]); import bounded
            pid = os.path.join(sys.argv[2], "pid")
            ran = bounded.run(["/bin/sh", "-c", f"/bin/sleep 50 & echo $! > {pid}; wait"], 1)
            print(ran.returncode, "alive" if bounded.alive(int(open(pid).read())) else "gone")
            """)
        #expect(said.hasSuffix("124 gone"), "\(said)")
        #expect(said.contains("ran past 1 s and was stopped"), "\(said)")
    }

    // ADR 0014 D114
    @Test(.timeLimit(.minutes(1)))
    func aDescendantInANewSessionHoldingTheOutputIsStoppedAndCannotHoldTheRun() async throws {
        let said = try await Self.driven(
            """
            import os, subprocess, sys, time
            sys.path.insert(0, sys.argv[1]); import bounded
            pid = os.path.join(sys.argv[2], "pid")
            child = "import os, sys, time; os.setsid(); open(sys.argv[1], 'w').write(str(os.getpid())); time.sleep(50)"
            started = time.monotonic()
            ran = bounded.run(["/bin/sh", "-c", f'{sys.executable} -c "$0" "$1" & wait', child, pid], 1,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            took = time.monotonic() - started
            print(ran.returncode, "quick" if took < 15 else f"took {took:.0f} s",
                  "alive" if bounded.alive(int(open(pid).read())) else "gone")
            """)
        #expect(said.hasSuffix("124 quick gone"), "\(said)")
    }

    // ADR 0014 D114
    @Test(.timeLimit(.minutes(1)))
    func anOrphanHoldingTheOutputCannotHoldTheRun() async throws {
        let said = try await Self.driven(
            """
            import os, signal, subprocess, sys, time
            sys.path.insert(0, sys.argv[1]); import bounded
            pid = os.path.join(sys.argv[2], "pid")
            child = "import os, sys, time; os.setsid(); open(sys.argv[1], 'w').write(str(os.getpid())); time.sleep(50)"
            started = time.monotonic()
            ran = bounded.run(["/bin/sh", "-c", f'{sys.executable} -c "$0" "$1" &', child, pid], 1,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            took = time.monotonic() - started
            os.kill(int(open(pid).read()), signal.SIGKILL)
            print("quick" if took < 15 else f"took {took:.0f} s")
            """)
        #expect(said.hasSuffix("quick"), "\(said)")
    }

    // ADR 0014 D114
    @Test(.timeLimit(.minutes(1)))
    func aStoppedRunLetsTheLockGoOnlyOnceItsCommandHasEnded() async throws {
        let said = try await Self.driven(
            """
            import fcntl, os, signal, subprocess, sys, time
            sys.path.insert(0, sys.argv[1]); import bounded
            lock, pid = os.path.join(sys.argv[2], "lock"), os.path.join(sys.argv[2], "pid")
            child = "import os, signal, sys, time; signal.signal(signal.SIGTERM, signal.SIG_IGN); open(sys.argv[1], 'w').write(str(os.getpid())); time.sleep(50)"
            runner = subprocess.Popen([sys.executable, "-I", os.path.join(sys.argv[1], "bounded.py"),
                                       "--lock", lock, "60", sys.executable, "-c", child, pid])
            while not (os.path.exists(pid) and open(pid).read()):
                time.sleep(0.05)
            runner.send_signal(signal.SIGTERM)
            holder = open(lock, "a")
            fcntl.flock(holder, fcntl.LOCK_EX)
            print("alive" if bounded.alive(int(open(pid).read())) else "gone")
            runner.wait()
            """)
        #expect(said.hasSuffix("gone"), "\(said)")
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
                Self.scripts,
            ], environment: set.map { ["AWAAZ_HEAVY_TIMEOUT": $0] } ?? [:])
        #expect(ran.output.trimmingCharacters(in: .whitespacesAndNewlines) == seconds)
    }

    static func unbounded(_ name: String, _ text: String) -> [String] {
        let language = name.hasSuffix(".py") ? "python" : "shell"
        let code = CommentLexer.uncommented(text, language: language)
        var problems: [String] = []
        if code.contains("awaaz-heavy.lock") {
            if !code.contains("bounded.py\" --lock") && !code.contains("bounded.py --lock") {
                problems.append(
                    "script/\(name) takes /private/tmp/awaaz-heavy.lock without script/bounded.py --lock, so a hang there holds every other worktree's build (ADR 0014 D114)"
                )
            }
            if code.contains("lockf") {
                problems.append(
                    "script/\(name) takes the heavy lock with lockf, which lets it go on a TERM while the build runs on (ADR 0014 D114)"
                )
            }
        }
        return problems
    }

    @Test func aCommentNamingTheBoundDoesNotBoundAScript() {
        let commented = """
            LOCK=/private/tmp/awaaz-heavy.lock
            # script/bounded.py --lock is what this should use
            exec /usr/bin/lockf -k "$LOCK" swift build
            """
        #expect(Self.unbounded("check.sh", commented).count == 2)
        let bounded = """
            LOCK=/private/tmp/awaaz-heavy.lock
            exec python3 -I "$ROOT_DIR/script/bounded.py" --lock "$LOCK" heavy swift build
            """
        #expect(Self.unbounded("check.sh", bounded).isEmpty)
    }

    @Test func everyScriptThatTakesTheHeavyLockBoundsItsWork() throws {
        let folder = SourceScan.root.appending(path: "script")
        let names = try FileManager.default.contentsOfDirectory(atPath: Self.scripts)
        var takers: [String] = []
        for name in names.sorted() {
            guard
                let text = try? String(contentsOf: folder.appending(path: name), encoding: .utf8),
                text.contains("awaaz-heavy.lock")
            else { continue }
            takers.append(name)
            for problem in Self.unbounded(name, text) {
                Issue.record(Comment(rawValue: problem))
            }
        }
        #expect(!takers.isEmpty, "no script takes the heavy lock; this check reads nothing")
        let verify = CommentLexer.uncommented(
            try String(contentsOf: folder.appending(path: "verify.py"), encoding: .utf8),
            language: "python")
        #expect(
            verify.contains(#"build = bounded.run(["swift", "build", "--build-tests""#),
            "script/verify.py builds its tests without a bound (ADR 0014 D114)")
    }

    nonisolated struct Outcome: Encodable, Sendable {
        var status: Int32?
        var log: String
        var read = false
    }

    nonisolated struct WarmUp: Decodable {
        nonisolated struct Run: Decodable {
            let name: String
            let filters: [String]
            let extra: [String: String]
        }

        let failure: String?
        let runs: [Run]
        let said: [String]
        let warmed: String
    }

    static let warmDriver = #"""
        import importlib.util, json, sys
        from pathlib import Path
        spec = importlib.util.spec_from_file_location("verify", sys.argv[1])
        verify = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(verify)
        outcomes, runs, said = json.loads(sys.argv[3]), [], []
        verify.say = said.append
        class StandIn:
            def run(self, name, filters, log, limit, extra=None):
                outcome = outcomes[len(runs)]
                runs.append({"name": name, "filters": filters, "extra": extra or {}})
                Path(log).write_text(outcome["log"] + (verify.WARMED + "\n" if outcome["read"] else ""))
                return outcome.get("status"), 0.5
        failure = verify.warm_text_reader(StandIn(), Path(sys.argv[2]), 300)
        print(json.dumps({"failure": failure, "runs": runs, "said": said, "warmed": verify.WARMED}))
        """#

    static func warmUp(_ outcomes: [Outcome]) async throws -> WarmUp {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-warm-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let ran = try await python([
            "-c", warmDriver, scripts + "/verify.py", folder.path(percentEncoded: false),
            String(decoding: try JSONEncoder().encode(outcomes), as: UTF8.self),
        ])
        try #require(ran.status == 0, "\(ran.output)")
        let last = try #require(ran.output.split(separator: "\n").last, "\(ran.output)")
        return try JSONDecoder().decode(WarmUp.self, from: Data(last.utf8))
    }

    static let began = "\u{25C7} Test run started.\n\u{25C7} Test warmsTheTextReader() started.\n"
    static let reads = Outcome(
        status: 0,
        log: began + "\u{2714} Test warmsTheTextReader() passed after 0.630 seconds.\n"
            + "\u{2714} Test run with 1 test in 2 suites passed after 0.631 seconds.\n",
        read: true)
    static func failed(_ issue: String) -> Outcome {
        Outcome(
            status: 1,
            log: began
                + "\u{2718} Test warmsTheTextReader() recorded an issue at TextCheckWarmUp.swift:27:28: \(issue)\n"
                + "\u{2718} Test warmsTheTextReader() failed after 14.100 seconds with 1 issue.\n"
                + "\u{2718} Test run with 1 test in 2 suites failed after 14.101 seconds with 1 issue.\n"
        )
    }
    static let compileFailed = failed(
        "Caught error: e5rtError(create_precompiled_compute_operation: compile failed, 13)")
    static let readsNothing: [(Outcome, String)] = [
        (
            failed("Expectation failed: read.contains(\"shows in full\")"),
            "failed, exit status 1: warmsTheTextReader()"
        ),
        (
            failed("Caught error: e5rtError(load_program: no such file, 2)"),
            "failed, exit status 1: warmsTheTextReader()"
        ),
        (
            Outcome(
                status: 0,
                log:
                    "\u{25C7} Test run started.\n\u{2714} Test run with 0 tests in 0 suites passed after 0.001 seconds.\n"
            ),
            "ran no test, exit status 0"
        ),
        (Outcome(status: 6, log: "\u{25C7} Test run started.\n"), "ran no test, exit status 6"),
        (
            Outcome(
                status: 0,
                log:
                    "\u{25C7} Test run started.\n\u{279C} Test warmsTheTextReader() skipped: \"only script/verify.py runs it\"\n\u{2714} Test run with 1 test in 2 suites passed after 0.001 seconds.\n"
            ),
            "passed without reading any text"
        ),
        (Outcome(status: nil, log: began), "hung past 300 s and was stopped"),
    ]

    // ADR 0013 D399
    @Test(.timeLimit(.minutes(1)))
    func aWarmUpThatReadsPassesAtOnceAsTheWarmUpTestItNames() async throws {
        let warm = try await Self.warmUp([Self.reads])
        #expect(warm.failure == nil)
        try #require(warm.runs.count == 1)
        let run = warm.runs[0]
        let source = try String(
            contentsOf: SourceScan.root.appending(path: "Tests/AwaazUITests/TextCheckWarmUp.swift"),
            encoding: .utf8)
        #expect(run.name == "AwaazUITests")
        let test = try #require(run.filters.first, "\(run.filters)")
        #expect(run.filters.count == 1)
        #expect(
            source.contains("func \(test)()"),
            "verify.py runs \(test), which the warm-up suite lacks")
        let key = try #require(run.extra.keys.first, "\(run.extra)")
        #expect(run.extra.count == 1)
        #expect(
            source.contains("static let key = \"\(key)\""),
            "verify.py sets \(key), which the warm-up does not read")
        #expect(
            source.contains("static let warmed = \"\(warm.warmed)\""),
            "verify.py waits for \(warm.warmed), which the warm-up does not write")
    }

    // ADR 0013 D399
    @Test(.timeLimit(.minutes(1)))
    func aWarmUpThatFailsInItsCompileIsTriedOnceMore() async throws {
        let warm = try await Self.warmUp([Self.compileFailed, Self.reads])
        #expect(warm.failure == nil)
        #expect(warm.runs.count == 2)
        #expect(warm.said.count == 1, "\(warm.said)")
        #expect(warm.said.first?.contains("trying once more") == true, "\(warm.said)")
    }

    // ADR 0013 D399
    @Test(.timeLimit(.minutes(1)))
    func aWarmUpThatFailsInItsCompileTwiceFails() async throws {
        let warm = try await Self.warmUp([Self.compileFailed, Self.compileFailed])
        #expect(warm.runs.count == 2)
        let failure = try #require(warm.failure)
        #expect(failure.contains("UI shards did not start"), "\(failure)")
        #expect(failure.contains("try 1 failed in its Core ML compile"), "\(failure)")
        #expect(failure.contains("try 2 failed in its Core ML compile"), "\(failure)")
        #expect(failure.contains("AwaazUITests-warm-2.log"), "\(failure)")
    }

    // ADR 0013 D399
    @Test(.timeLimit(.minutes(1)), arguments: VerifyScriptTests.readsNothing)
    func aWarmUpThatReadsNothingOtherwiseFailsWithoutAnotherTry(
        outcome: Outcome, said: String
    ) async throws {
        let warm = try await Self.warmUp([outcome])
        #expect(warm.runs.count == 1)
        let failure = try #require(warm.failure)
        #expect(failure.contains("try 1 \(said)"), "\(failure)")
        #expect(failure.contains("AwaazUITests-warm-1.log"), "\(failure)")
    }

    static let verifyDriver = #"""
        import argparse, importlib.util, json, subprocess, sys
        from pathlib import Path
        spec = importlib.util.spec_from_file_location("verify", sys.argv[1])
        verify = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(verify)
        folder, logs, ran, said = Path(sys.argv[2]), json.loads(sys.argv[3]), [], []
        verify.say = said.append
        verify.CACHE = folder / "cache"
        verify.CHECKS = {"tests": {"scratch": str(folder / "scratch"), "flags": []}}
        verify.bounded.run = lambda command, limit, **kwargs: subprocess.CompletedProcess(command, 0, "", "")
        class StandIn:
            def __init__(self, scratch, flags):
                pass
            def tests(self, name):
                return ["AwaazUITests.OffscreenUI/aPage()"]
            def run(self, name, filters, log, limit, extra=None):
                ran.append("warm-up" if extra else name)
                Path(log).write_text(logs["warm-up" if extra else "passed"])
                return (1 if extra else 0), 0.5
        verify.Bundles = StandIn
        targets = {name: {"type": "test", "path": f"Tests/{name}", "dependencies": []}
                   for name in ["AwaazTests", "AwaazUITests"]}
        args = argparse.Namespace(skip=[], force=True, dry_run=False, jobs=2)
        ok = verify.verify("tests", args, {}, targets, "toolchain")
        print(json.dumps({"ok": ok, "ran": sorted(ran), "said": said}))
        """#

    nonisolated struct Verified: Decodable {
        let ok: Bool
        let ran: [String]
        let said: [String]
    }

    // ADR 0013 D399
    @Test(.timeLimit(.minutes(1)))
    func aWarmUpThatReadsNothingFailsOnlyTheUITestsAndTheOtherTargetsRun() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-verify-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let logs = [
            "warm-up": Self.compileFailed.log,
            "passed": "\u{2714} Test run with 1 test in 1 suite passed after 0.100 seconds.\n",
        ]
        let ran = try await Self.python([
            "-c", Self.verifyDriver, Self.scripts + "/verify.py",
            folder.path(percentEncoded: false),
            String(decoding: try JSONEncoder().encode(logs), as: UTF8.self),
        ])
        try #require(ran.status == 0, "\(ran.output)")
        let last = try #require(ran.output.split(separator: "\n").last, "\(ran.output)")
        let verified = try JSONDecoder().decode(Verified.self, from: Data(last.utf8))
        #expect(!verified.ok)
        #expect(verified.ran == ["AwaazTests", "warm-up", "warm-up"], "\(verified.ran)")
        #expect(
            verified.said.contains { $0.hasPrefix("    pass AwaazTests in ") }, "\(verified.said)")
        #expect(
            verified.said.contains {
                $0.hasPrefix("    FAIL AwaazUITests: the text reader's warm-up read nothing")
            }, "\(verified.said)")
    }
}
