import AwaazTestSupport
import Foundation
import Testing

@Suite nonisolated struct VerifyScriptTests {
    static func failures(in log: String) async throws -> [String] {
        let file = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-verify-log-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: file) }
        try log.write(to: file, atomically: true, encoding: .utf8)
        let python = try await ChildProcess.run(
            URL(filePath: "/usr/bin/python3"),
            [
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
            ])
        try #require(python.succeeded, "\(python.report)")
        return try JSONDecoder().decode([String].self, from: python.output)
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
        let python = try await ChildProcess.run(
            URL(filePath: "/usr/bin/python3"), ["-I"] + arguments,
            environment: ProcessInfo.processInfo.environment.filter {
                $0.key != "AWAAZ_HEAVY_TIMEOUT"
            }.merging(environment) { $1 },
            errorsInOutput: true)
        return (python.status, python.text)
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

    // ADR 0014 D114
    @Test(.timeLimit(.minutes(1)))
    func aStopWaitsPastItsGraceUntilAKilledCommandHasEnded() async throws {
        let said = try await Self.driven(
            """
            import sys
            sys.path.insert(0, sys.argv[1]); import bounded
            real, lingering = bounded.alive, [3]
            def alive(pid):
                if real(pid):
                    return True
                if lingering[0]:
                    lingering[0] -= 1
                    return True
                return False
            bounded.alive, bounded.GRACE = alive, 0.01
            ran = bounded.run(["/bin/sh", "-c", "trap '' TERM; exec /bin/sleep 50"], 1)
            print(ran.returncode, "returned while alive" if lingering[0] else "ended")
            """)
        #expect(said.hasSuffix("124 ended"), "\(said)")
    }

    // ADR 0014 D114
    @Test(.timeLimit(.minutes(1)))
    func aCommandThatOutlivesItsKillIsNamedAndNotTakenForStopped() async throws {
        let said = try await Self.driven(
            """
            import os, sys
            sys.path.insert(0, sys.argv[1]); import bounded
            pid, real_listing = os.path.join(sys.argv[2], "pid"), bounded.listing
            def listing():
                rows = real_listing()
                if os.path.exists(pid) and open(pid).read().strip():
                    rows.pop(int(open(pid).read()), None)
                return rows
            def alive(each):
                return True
            bounded.listing, bounded.alive, bounded.GRACE, bounded.AFTER_KILL = listing, alive, 0.01, 0.3
            ran = bounded.run(["/bin/sh", "-c", f"trap '' TERM; echo $$ > {pid}; exec /bin/sleep 50"], 1)
            print(ran.returncode, open(pid).read().strip())
            """)
        let pid = said.split(separator: " ").last.map(String.init) ?? ""
        #expect(said.hasSuffix("125 \(pid)"), "\(said)")
        #expect(said.contains("process \(pid) of /bin/sh"), "\(said)")
        #expect(said.contains("still ran 0.3 s after a KILL"), "\(said)")
        #expect(said.contains("ran past 1 s and could not be stopped"), "\(said)")
    }

    // ADR 0014 D114
    @Test(.timeLimit(.minutes(1)))
    func aSignalBeforeTheCommandExistsIsHeldUntilItCanStopIt() async throws {
        let said = try await Self.driven(
            """
            import fcntl, os, signal, subprocess, sys, time
            sys.path.insert(0, sys.argv[1]); import bounded
            lock, pid = os.path.join(sys.argv[2], "lock"), os.path.join(sys.argv[2], "pid")
            runner = '''
            import os, signal, subprocess, sys
            sys.path.insert(0, sys.argv[1]); import bounded
            marker = sys.argv[3]
            class Popen(subprocess.Popen):
                def __init__(self, *arguments, **options):
                    super().__init__(*arguments, **options)
                    if not os.path.exists(marker):
                        open(marker, "w").write(str(self.pid))
                        os.kill(os.getpid(), signal.SIGTERM)
            bounded.subprocess.Popen = Popen
            sys.argv = ["bounded.py", "--lock", sys.argv[2], "60", "/bin/sleep", "50"]
            sys.exit(bounded.main())
            '''
            started = subprocess.Popen([sys.executable, "-I", "-c", runner, sys.argv[1], lock, pid])
            while not (os.path.exists(pid) and open(pid).read()):
                time.sleep(0.05)
            holder = open(lock, "a")
            fcntl.flock(holder, fcntl.LOCK_EX)
            command = int(open(pid).read())
            running = bounded.alive(command)
            if running:
                os.kill(command, signal.SIGKILL)
            print("alive" if running else "gone", started.wait())
            """)
        #expect(said.hasSuffix("gone 143"), "\(said)")
    }

    // ADR 0014 D114
    @Test(.timeLimit(.minutes(1)))
    func aProcessStartedDuringTheGraceInANewSessionIsKilledAndWaitedFor() async throws {
        let said = try await Self.driven(
            """
            import os, signal, subprocess, sys, time
            sys.path.insert(0, sys.argv[1]); import bounded
            ready, late = os.path.join(sys.argv[2], "ready"), os.path.join(sys.argv[2], "late")
            grandchild = "import os, sys, time; os.setsid(); open(sys.argv[1], 'w').write(str(os.getpid())); time.sleep(50)"
            command = ("import signal, subprocess, sys, time; "
                       "signal.signal(signal.SIGTERM, lambda *_: subprocess.Popen([sys.executable, '-c', sys.argv[1], sys.argv[2]])); "
                       "open(sys.argv[3], 'w').close(); time.sleep(50)")
            process = subprocess.Popen([sys.executable, "-c", command, grandchild, late, ready],
                                       start_new_session=True)
            while not os.path.exists(ready):
                time.sleep(0.05)
            real, real_listing, looks = bounded.alive, bounded.listing, []
            def listing():
                looks.append(1)
                while len(looks) == 2 and not (os.path.exists(late) and open(late).read()):
                    time.sleep(0.05)
                return real_listing()
            bounded.listing, bounded.GRACE = listing, 0.01
            bounded.stop(process)
            started = int(open(late).read())
            running = real(started)
            if running:
                os.kill(started, signal.SIGKILL)
            print("alive" if running else "gone")
            """)
        #expect(said.hasSuffix("gone"), "\(said)")
    }

    // ADR 0014 D114
    @Test(.timeLimit(.minutes(1)))
    func aSecondSignalDuringAStopLeavesThatStopToFinish() async throws {
        let said = try await Self.driven(
            """
            import fcntl, os, signal, subprocess, sys, time
            sys.path.insert(0, sys.argv[1]); import bounded
            lock, pid = os.path.join(sys.argv[2], "lock"), os.path.join(sys.argv[2], "pid")
            child = "import os, signal, sys, time; signal.signal(signal.SIGTERM, signal.SIG_IGN); open(sys.argv[1], 'w').write(str(os.getpid()) + ' ' + str(os.getppid())); time.sleep(50)"
            runner = '''
            import os, signal, sys, time
            sys.path.insert(0, sys.argv[1]); import bounded
            marker, real, fired = sys.argv[2], bounded.alive, []
            def alive(each):
                if not fired and each == int(open(marker).read().split()[1]):
                    while real(each):
                        time.sleep(0.05)
                    fired.append(each)
                    os.kill(os.getpid(), signal.SIGINT)
                return real(each)
            bounded.alive, bounded.GRACE = alive, 0.01
            sys.argv = ["bounded.py"] + sys.argv[3:]
            sys.exit(bounded.main())
            '''
            started = subprocess.Popen([sys.executable, "-I", "-c", runner, sys.argv[1], pid, "--lock", lock, "60",
                                        "/bin/sh", "-c", sys.executable + ' -c "$0" "$1" & wait', child, pid])
            while not (os.path.exists(pid) and len(open(pid).read().split()) == 2):
                time.sleep(0.05)
            started.send_signal(signal.SIGTERM)
            holder = open(lock, "a")
            fcntl.flock(holder, fcntl.LOCK_EX)
            command = int(open(pid).read().split()[0])
            running = bounded.alive(command)
            if running:
                os.kill(command, signal.SIGKILL)
            print("alive" if running else "gone", started.wait())
            """)
        #expect(said.hasSuffix("gone 143"), "\(said)")
    }

    // ADR 0014 D114
    @Test(.timeLimit(.minutes(1)))
    func aProcessStartedDuringTheGraceWhoseStarterEndedIsStopped() async throws {
        let said = try await Self.driven(
            """
            import os, signal, subprocess, sys, time
            sys.path.insert(0, sys.argv[1]); import bounded
            ready, late = os.path.join(sys.argv[2], "ready"), os.path.join(sys.argv[2], "late")
            helper = "import os, sys, time; open(sys.argv[1], 'w').write(str(os.getpid())); time.sleep(50)"
            command = '''
            import os, signal, subprocess, sys, time
            def ended(*_):
                subprocess.Popen([sys.executable, "-c", sys.argv[1], sys.argv[2]])
                while not (os.path.exists(sys.argv[2]) and open(sys.argv[2]).read()):
                    time.sleep(0.01)
                os._exit(0)
            signal.signal(signal.SIGTERM, ended)
            open(sys.argv[3], "w").close()
            time.sleep(50)
            '''
            process = subprocess.Popen([sys.executable, "-c", command, helper, late, ready],
                                       start_new_session=True)
            while not os.path.exists(ready):
                time.sleep(0.05)
            real, real_listing, looks = bounded.alive, bounded.listing, []
            def listing():
                looks.append(1)
                while len(looks) == 2 and real(process.pid):
                    time.sleep(0.05)
                return real_listing()
            bounded.listing, bounded.GRACE = listing, 0.01
            bounded.stop(process)
            started = int(open(late).read())
            running = real(started)
            if running:
                os.kill(started, signal.SIGKILL)
            print("alive" if running else "gone")
            """)
        #expect(said.hasSuffix("gone"), "\(said)")
    }

    // ADR 0014 D114
    @Test(.timeLimit(.minutes(1)))
    func anOrphanLeftInTheCommandsGroupIsStopped() async throws {
        let said = try await Self.driven(
            """
            import os, signal, subprocess, sys, time
            sys.path.insert(0, sys.argv[1]); import bounded
            pid = os.path.join(sys.argv[2], "pid")
            orphan = "import os, signal, sys, time; signal.signal(signal.SIGTERM, signal.SIG_IGN); open(sys.argv[1], 'w').write(str(os.getpid())); time.sleep(50)"
            process = subprocess.Popen(["/bin/sh", "-c", "( " + sys.executable + ' -c "$0" "$1" & ); exec /bin/sleep 50', orphan, pid],
                                       start_new_session=True)
            while not (os.path.exists(pid) and open(pid).read()):
                time.sleep(0.05)
            left = int(open(pid).read())
            while subprocess.run(["ps", "-o", "ppid=", "-p", str(left)], text=True, capture_output=True).stdout.strip() != "1":
                time.sleep(0.05)
            real = bounded.alive
            def alive(each):
                while each == process.pid and real(each):
                    time.sleep(0.05)
                return real(each)
            bounded.alive, bounded.GRACE = alive, 0.01
            bounded.stop(process)
            running = real(left)
            if running:
                os.kill(left, signal.SIGKILL)
            print("alive" if running else "gone")
            """)
        #expect(said.hasSuffix("gone"), "\(said)")
    }

    // ADR 0014 D114
    @Test(.timeLimit(.minutes(1)))
    func aProcessLeftRunningWhenTheCommandEndsIsStoppedAndNamed() async throws {
        let said = try await Self.driven(
            """
            import fcntl, os, signal, subprocess, sys
            sys.path.insert(0, sys.argv[1]); import bounded
            lock, pid = os.path.join(sys.argv[2], "lock"), os.path.join(sys.argv[2], "pid")
            command = '/bin/sleep 30 & until [ "$(/bin/ps -o comm= -p $!)" = /bin/sleep ]; do /bin/sleep 0.01; done; echo $! > ' + pid
            status = subprocess.call([sys.executable, "-I", os.path.join(sys.argv[1], "bounded.py"), "--lock", lock,
                                      "60", "/bin/sh", "-c", command])
            holder = open(lock, "a")
            fcntl.flock(holder, fcntl.LOCK_EX)
            left = int(open(pid).read())
            running = bounded.alive(left)
            if running:
                os.kill(left, signal.SIGKILL)
            print(status, "alive" if running else "gone", left)
            """)
        let pid = said.split(separator: " ").last.map(String.init) ?? ""
        #expect(said.hasSuffix("0 gone \(pid)"), "\(said)")
        #expect(said.contains("left process \(pid) (/bin/sleep) running"), "\(said)")
    }

    // ADR 0014 D114
    @Test(.timeLimit(.minutes(1)))
    func aLeftoverFoundWhenTheCommandEndsIsStoppedAfterItsStarterEnded() async throws {
        let said = try await Self.driven(
            """
            import os, signal, sys, time
            sys.path.insert(0, sys.argv[1]); import bounded
            starter, go, pid = (os.path.join(sys.argv[2], each) for each in ("starter", "go", "pid"))
            left = "import os, sys, time; os.setsid(); open(sys.argv[1], 'w').write(str(os.getpid())); time.sleep(50)"
            starts = '''
            import os, subprocess, sys, time
            subprocess.Popen([sys.executable, "-c", sys.argv[1], sys.argv[3]])
            for _ in range(3000):
                if os.path.exists(sys.argv[2]):
                    break
                time.sleep(0.01)
            '''
            real, real_listing = bounded.alive, bounded.listing
            def listing():
                rows = real_listing()
                if os.path.exists(starter) and int(open(starter).read()) in rows and not os.path.exists(go):
                    open(go, "w").close()
                    while real(int(open(starter).read())):
                        time.sleep(0.01)
                return rows
            bounded.listing = listing
            command = f'{sys.executable} -c "$0" "$1" "$2" "$3" & echo $! > {starter}; until [ -s "$3" ]; do /bin/sleep 0.01; done'
            ran = bounded.run(["/bin/sh", "-c", command, starts, left, go, pid], 60)
            open(go, "w").close()
            started = int(open(pid).read())
            running = real(started)
            if running:
                os.kill(started, signal.SIGKILL)
            print(ran.returncode, "alive" if running else "gone", started)
            """)
        let pid = said.split(separator: " ").last.map(String.init) ?? ""
        #expect(said.hasSuffix("0 gone \(pid)"), "\(said)")
        #expect(said.contains("left process") && said.contains("\(pid) ("), "\(said)")
    }

    // ADR 0014 D114
    @Test(.timeLimit(.minutes(1)))
    func aLeftoverInAGroupOfItsOwnIsStoppedBeforeTheLockGoes() async throws {
        let said = try await Self.driven(
            """
            import fcntl, os, signal, subprocess, sys
            sys.path.insert(0, sys.argv[1]); import bounded
            lock, pid = os.path.join(sys.argv[2], "lock"), os.path.join(sys.argv[2], "pid")
            command = "set -m; /bin/sleep 50 & echo $! $(/bin/ps -o pgid= -p $!) > " + pid
            status = subprocess.call([sys.executable, "-I", os.path.join(sys.argv[1], "bounded.py"), "--lock", lock,
                                      "60", "/bin/sh", "-c", command])
            holder = open(lock, "a")
            fcntl.flock(holder, fcntl.LOCK_EX)
            left, group = map(int, open(pid).read().split())
            running = bounded.alive(left)
            if running:
                os.kill(left, signal.SIGKILL)
            print(status, "alive" if running else "gone", "own" if group == left else "shared")
            """)
        #expect(said.hasSuffix("0 gone own"), "\(said)")
    }

    // ADR 0014 D114
    @Test(.timeLimit(.minutes(1)))
    func aLeftoverThatStartsAnotherAsItEndsIsStopped() async throws {
        let said = try await Self.driven(
            """
            import os, signal, sys, time
            sys.path.insert(0, sys.argv[1]); import bounded
            starter, go, pid = (os.path.join(sys.argv[2], each) for each in ("starter", "go", "pid"))
            starts = '''
            import os, signal, subprocess, sys, time
            signal.signal(signal.SIGTERM, signal.SIG_IGN)
            open(sys.argv[1], "w").write(str(os.getpid()))
            for _ in range(3000):
                if os.path.exists(sys.argv[2]):
                    break
                time.sleep(0.01)
            else:
                sys.exit()
            signal.signal(signal.SIGTERM, signal.SIG_DFL)
            open(sys.argv[3], "w").write(str(subprocess.Popen(["/bin/sleep", "50"], preexec_fn=os.setpgrp).pid))
            '''
            real, real_listing = bounded.alive, bounded.listing
            def listing():
                rows = real_listing()
                if os.path.exists(starter) and int(open(starter).read()) in rows and not os.path.exists(go):
                    open(go, "w").close()
                    while real(int(open(starter).read())):
                        time.sleep(0.01)
                return rows
            bounded.listing, bounded.GRACE = listing, 0.01
            command = f'{sys.executable} -c "$0" "$1" "$2" "$3" & until [ -s "$1" ]; do /bin/sleep 0.01; done'
            ran = bounded.run(["/bin/sh", "-c", command, starts, starter, go, pid], 60)
            open(go, "w").close()
            started = int(open(pid).read())
            running = real(started)
            if running:
                os.kill(started, signal.SIGKILL)
            print(ran.returncode, "alive" if running else "gone", started)
            """)
        let pid = said.split(separator: " ").last.map(String.init) ?? ""
        #expect(said.hasSuffix("0 gone \(pid)"), "\(said)")
        #expect(said.contains("left process") && said.contains("\(pid) (/bin/sleep)"), "\(said)")
    }

    // ADR 0014 D114
    @Test(.timeLimit(.minutes(1)))
    func aLookThatFailsCountsAsRunningUntilTheGiveUp() async throws {
        let said = try await Self.driven(
            """
            import os, signal, sys
            sys.path.insert(0, sys.argv[1]); import bounded
            pid = os.path.join(sys.argv[2], "pid")
            real, real_listing = bounded.alive, bounded.listing
            def listing():
                rows = real_listing()
                if os.path.exists(pid) and open(pid).read().strip():
                    rows.pop(int(open(pid).read()), None)
                return rows
            def alive(each):
                raise BlockingIOError(35, "no room to look")
            bounded.listing, bounded.alive, bounded.GRACE, bounded.AFTER_KILL = listing, alive, 0.01, 0.3
            try:
                status = bounded.run(["/bin/sh", "-c", f"trap '' TERM; echo $$ > {pid}; exec /bin/sleep 50"], 1).returncode
            except OSError:
                status = "raised"
            command = int(open(pid).read())
            running = real(command)
            if running:
                os.kill(command, signal.SIGKILL)
            print(status, "alive" if running else "gone")
            """)
        #expect(said.hasSuffix("125 gone"), "\(said)")
        #expect(said.contains("no room to look"), "\(said)")
        #expect(said.contains("ran past 1 s and could not be stopped"), "\(said)")
    }

    // ADR 0014 D114
    @Test(.timeLimit(.minutes(1)))
    func aQuitIsHeldUntilItCanStopTheCommand() async throws {
        let said = try await Self.driven(
            """
            import fcntl, os, signal, subprocess, sys, time
            sys.path.insert(0, sys.argv[1]); import bounded
            lock, pid = os.path.join(sys.argv[2], "lock"), os.path.join(sys.argv[2], "pid")
            runner = '''
            import os, signal, subprocess, sys
            sys.path.insert(0, sys.argv[1]); import bounded
            marker = sys.argv[3]
            class Popen(subprocess.Popen):
                def __init__(self, *arguments, **options):
                    super().__init__(*arguments, **options)
                    if not os.path.exists(marker):
                        open(marker, "w").write(str(self.pid))
                        os.kill(os.getpid(), signal.SIGQUIT)
            bounded.subprocess.Popen = Popen
            sys.argv = ["bounded.py", "--lock", sys.argv[2], "60", "/bin/sleep", "50"]
            sys.exit(bounded.main())
            '''
            started = subprocess.Popen([sys.executable, "-I", "-c", runner, sys.argv[1], lock, pid])
            while not (os.path.exists(pid) and open(pid).read()):
                time.sleep(0.05)
            holder = open(lock, "a")
            fcntl.flock(holder, fcntl.LOCK_EX)
            command = int(open(pid).read())
            running = bounded.alive(command)
            if running:
                os.kill(command, signal.SIGKILL)
            print("alive" if running else "gone", started.wait())
            """)
        #expect(said.hasSuffix("gone 131"), "\(said)")
    }

    // ADR 0014 D114
    @Test(.timeLimit(.minutes(1)))
    func aProcessNamedInBytesThatAreNotTextDoesNotHoldTheLock() async throws {
        let said = try await Self.driven(
            """
            import subprocess, sys
            sys.path.insert(0, sys.argv[1]); import bounded
            odd = subprocess.Popen([bytes([255, 254]) + b"odd", b"50"], executable="/bin/sleep")
            bounded.GRACE, bounded.AFTER_KILL = 0.01, 10
            try:
                print(bounded.run(["/bin/sh", "-c", "exit 0"], 30).returncode)
            finally:
                odd.kill()
                odd.wait()
            """)
        #expect(said.hasSuffix("0") && !said.contains("error"), "\(said)")
    }

    // ADR 0014 D114
    @Test(.timeLimit(.minutes(1)))
    func aProcessStartedAsTheLastOneFoundEndsIsFoundByTheSecondLook() async throws {
        let said = try await Self.driven(
            """
            import os, signal, sys, time
            sys.path.insert(0, sys.argv[1]); import bounded
            go, last, starter = (os.path.join(sys.argv[2], each) for each in ("go", "last", "starter"))
            starts = '''
            import os, signal, subprocess, sys, time
            signal.signal(signal.SIGTERM, signal.SIG_IGN)
            open(sys.argv[3], "w").write(str(os.getpid()))
            for _ in range(3000):
                if os.path.exists(sys.argv[1]):
                    break
                time.sleep(0.01)
            else:
                sys.exit()
            started = subprocess.Popen(["/bin/sh", "-c", "trap '' TERM; exec /bin/sleep 50"])
            open(sys.argv[2], "w").write(str(started.pid))
            os._exit(0)
            '''
            real_listing, real_getsid = bounded.listing, os.getsid
            def listing():
                rows = real_listing()
                if os.path.exists(starter) and int(open(starter).read()) in rows and not os.path.exists(go):
                    starting = int(open(starter).read())
                    open(go, "w").close()
                    while bounded.alive(starting) or not (os.path.exists(last) and open(last).read()):
                        time.sleep(0.01)
                    rows.pop(starting)
                return rows
            def getsid(each):
                try:
                    return real_getsid(each)
                except ProcessLookupError:
                    return 0
            bounded.listing, bounded.os.getsid, bounded.GRACE, bounded.AFTER_KILL = listing, getsid, 0.01, 10
            command = f'{sys.executable} -c "$0" "$1" "$2" "$3" & until [ -s "$3" ]; do /bin/sleep 0.01; done'
            ran = bounded.run(["/bin/sh", "-c", command, starts, go, last, starter], 60)
            open(go, "w").close()
            left = int(open(last).read())
            running = bounded.alive(left)
            if running:
                os.kill(left, signal.SIGKILL)
            print(ran.returncode, "alive" if running else "gone", left)
            """)
        let pid = said.split(separator: " ").last.map(String.init) ?? ""
        #expect(said.hasSuffix("0 gone \(pid)"), "\(said)")
    }

    // ADR 0014 D114
    @Test(.timeLimit(.minutes(1)))
    func aNormalEndWhoseProcessesCannotBeListedIsNotTakenForEnded() async throws {
        let said = try await Self.driven(
            """
            import os, sys
            sys.path.insert(0, sys.argv[1]); import bounded
            os.environ["PATH"] = sys.argv[2]
            bounded.GRACE, bounded.AFTER_KILL = 0.01, 0.3
            print(bounded.run(["/bin/sh", "-c", "exit 0"], 30).returncode)
            """)
        #expect(said.hasSuffix("125"), "\(said)")
        #expect(said.contains("No such file or directory"), "\(said)")
    }

    // ADR 0014 D114
    @Test(.timeLimit(.minutes(1)))
    func aListingThatHangsCountsAsFailedAndTheRunGivesUp() async throws {
        let said = try await Self.driven(
            """
            import os, signal, subprocess, sys
            sys.path.insert(0, sys.argv[1]); import bounded
            fake, pids = os.path.join(sys.argv[2], "ps"), os.path.join(sys.argv[2], "pids")
            open(fake, "w").write(f'''#!/bin/sh
            echo $$ >> {pids}
            exec /bin/sleep 30
            ''')
            os.chmod(fake, 0o755)
            runner = '''
            import sys
            sys.path.insert(0, sys.argv[1]); import bounded
            bounded.LOOK, bounded.GRACE, bounded.AFTER_KILL = 0.2, 0.01, 0.3
            print(bounded.run(["/bin/sh", "-c", "exit 0"], 30).returncode)
            '''
            started = subprocess.Popen([sys.executable, "-I", "-c", runner, sys.argv[1]], text=True,
                                       env=dict(os.environ, PATH=sys.argv[2] + ":/usr/bin:/bin"),
                                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            def end():
                for each in (open(pids).read().split() if os.path.exists(pids) else []):
                    try:
                        os.kill(int(each), signal.SIGKILL)
                    except OSError:
                        pass
            try:
                said = started.communicate(timeout=20)[0].strip()
            except subprocess.TimeoutExpired:
                started.kill()
                end()
                said = started.communicate()[0].strip() + " hung"
            end()
            print(said)
            """)
        #expect(said.hasSuffix("125"), "\(said)")
        #expect(said.contains("timed out"), "\(said)")
    }

    // ADR 0014 D114
    @Test(.timeLimit(.minutes(1)))
    func aStopAsksAfterOnlyTheProcessesTheListingNoLongerShows() async throws {
        let said = try await Self.driven(
            """
            import sys
            sys.path.insert(0, sys.argv[1]); import bounded
            real_listing, real_alive, shown, asked = bounded.listing, bounded.alive, [{}], []
            def listing():
                shown[0] = real_listing()
                return shown[0]
            def alive(each):
                asked.append(each in shown[0])
                return real_alive(each)
            bounded.listing, bounded.alive, bounded.GRACE = listing, alive, 0.01
            ran = bounded.run(["/bin/sh", "-c", "/bin/sleep 50 & /bin/sleep 50 & wait"], 1)
            print(ran.returncode, "asked after", sum(asked), "listed of", len(asked))
            """)
        #expect(said.contains("124 asked after 0 listed of"), "\(said)")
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
        let noReader: String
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
                return outcome.get("status"), 0.5, 4242
        failure = verify.warm_text_reader(StandIn(), Path(sys.argv[2]), 300)
        print(json.dumps({"failure": failure, "runs": runs, "said": said, "warmed": verify.WARMED,
                          "noReader": verify.NO_READER}))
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
        // ADR 0013 D414
        let skips = try String(
            contentsOf: SourceScan.root.appending(path: "Tests/AwaazUITests/Harness/Skips.swift"),
            encoding: .utf8)
        #expect(source.contains(".readsText"), "the warm-up does not skip where the tests skip")
        #expect(
            skips.contains(warm.noReader),
            "verify.py lets the shards start on \(warm.noReader), which .readsText does not say")
    }

    static let noNeuralEngine = Outcome(
        status: 0,
        log: "\u{25C7} Test run started.\n\u{279C} Test warmsTheTextReader() skipped: "
            + "\"Vision's accurate text reader compiles through the Neural Engine, and this Mac has no Neural Engine\"\n"
            + "\u{2714} Test run with 1 test in 2 suites passed after 0.001 seconds.\n")

    // ADR 0013 D414
    @Test(.timeLimit(.minutes(1)))
    func aWarmUpThatSkipsForWantOfANeuralEngineLetsTheShardsStart() async throws {
        let warm = try await Self.warmUp([Self.noNeuralEngine])
        #expect(warm.failure == nil)
        #expect(warm.runs.count == 1)
        #expect(
            warm.said.contains { $0.contains("warm-up skipped") && $0.contains(warm.noReader) },
            "\(warm.said)")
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
        captured = []
        verify.say = said.append
        verify.CACHE = folder / "cache"
        verify.CHECKS = {"tests": {"scratch": str(folder / "scratch"), "flags": []}}
        verify.bounded.run = lambda command, limit, **kwargs: subprocess.CompletedProcess(command, 0, "", "")
        class StandIn:
            def __init__(self, scratch, flags):
                pass
            def tests(self, name):
                return [] if logs.get("listed") == "none" else ["AwaazUITests.OffscreenUI/aPage()"]
            def run(self, name, filters, log, limit, extra=None):
                warm = verify.WARM_KEY in (extra or {})
                ran.append("warm-up" if warm else name)
                if verify.CAPTURE_KEY in (extra or {}):
                    captured.append(["warm-up" if warm else name, extra[verify.CAPTURE_KEY]])
                Path(log).write_text(logs["warm-up" if warm else "passed"])
                return (int(logs.get("warm-status", "1")) if warm else 0), 0.5, 4242
        verify.Bundles = StandIn
        targets = {name: {"type": "test", "path": f"Tests/{name}", "dependencies": []}
                   for name in ["AwaazTests", "AwaazUITests"]}
        def arguments(mode):
            return argparse.Namespace(
                skip=[], force="before" not in logs, dry_run=False, jobs=2,
                capture=str(folder / "captures") if mode == "capture" else None)
        if "before" in logs:
            verify.verify("tests", arguments(logs["before"]), {}, targets, "toolchain")
            ran.clear()
            captured.clear()
            said.clear()
        ok = verify.verify("tests", arguments(logs.get("mode")), {}, targets, "toolchain")
        print(json.dumps({"ok": ok, "ran": sorted(ran), "captured": captured, "said": said}))
        """#

    nonisolated struct Verified: Decodable {
        let ok: Bool
        let ran: [String]
        let captured: [[String]]
        let said: [String]
    }

    static let passedLog = "\u{2714} Test run with 1 test in 1 suite passed after 0.100 seconds.\n"

    static func verified(_ logs: [String: String]) async throws -> Verified {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-verify-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let ran = try await Self.python([
            "-c", Self.verifyDriver, Self.scripts + "/verify.py",
            folder.path(percentEncoded: false),
            String(decoding: try JSONEncoder().encode(logs), as: UTF8.self),
        ])
        try #require(ran.status == 0, "\(ran.output)")
        let last = try #require(ran.output.split(separator: "\n").last, "\(ran.output)")
        return try JSONDecoder().decode(Verified.self, from: Data(last.utf8))
    }

    // ADR 0013 D399
    @Test(.timeLimit(.minutes(1)))
    func aWarmUpThatReadsNothingFailsOnlyTheUITestsAndTheOtherTargetsRun() async throws {
        let verified = try await Self.verified([
            "warm-up": Self.compileFailed.log, "passed": Self.passedLog,
        ])
        #expect(!verified.ok)
        #expect(verified.ran == ["AwaazTests", "warm-up", "warm-up"], "\(verified.ran)")
        #expect(
            verified.said.contains { $0.hasPrefix("    pass AwaazTests in ") }, "\(verified.said)")
        #expect(
            verified.said.contains {
                $0.hasPrefix("    FAIL AwaazUITests: the text reader's warm-up read nothing")
            }, "\(verified.said)")
    }

    // ADR 0013 D414
    @Test(.timeLimit(.minutes(1)))
    func onAMacWithoutANeuralEngineTheUIShardsRunAndAPassSaysWhatItSkipped() async throws {
        let skipped =
            "\u{279C} Test aCutLabelIsSeen() skipped: \"this Mac has no Neural Engine\"\n"
        let verified = try await Self.verified([
            "warm-up": Self.noNeuralEngine.log, "warm-status": "0",
            "passed": skipped + Self.passedLog,
        ])
        #expect(verified.ok)
        #expect(verified.ran == ["AwaazTests", "AwaazUITests", "warm-up"], "\(verified.ran)")
        #expect(
            verified.said.contains { $0.contains("warm-up skipped") }, "\(verified.said)")
        #expect(
            verified.said.contains { $0.hasPrefix("    pass AwaazUITests in ") }, "\(verified.said)"
        )
        #expect(verified.said.contains("      1 skipped:"), "\(verified.said)")
        #expect(
            verified.said.contains("      - 1: this Mac has no Neural Engine: aCutLabelIsSeen()"),
            "\(verified.said)")
    }

    // ADR 0013 D414
    @Test(.timeLimit(.minutes(1)))
    func aUIBundleThatListsNoTestFailsAsOne() async throws {
        let verified = try await Self.verified([
            "warm-up": Self.noNeuralEngine.log, "warm-status": "0", "passed": Self.passedLog,
            "listed": "none",
        ])
        #expect(!verified.ok)
        #expect(
            verified.said.contains(
                "    FAIL AwaazUITests: the bundle listed no test, so nothing ran"),
            "\(verified.said)")
        #expect(
            verified.said.contains { $0.hasPrefix("    pass AwaazTests in ") }, "\(verified.said)")
    }

    // ADR 0013 D8
    @Test(.timeLimit(.minutes(1)))
    func aRunThatCapturesHandsItsFolderToTheUIShardsAlone() async throws {
        let verified = try await Self.verified([
            "warm-up": Self.noNeuralEngine.log, "warm-status": "0", "passed": Self.passedLog,
            "mode": "capture",
        ])
        #expect(verified.ok)
        #expect(verified.ran == ["AwaazTests", "AwaazUITests", "warm-up"], "\(verified.ran)")
        #expect(verified.captured.map(\.first) == ["AwaazUITests"], "\(verified.captured)")
        #expect(
            verified.captured.allSatisfy { $0.last?.hasSuffix("/captures") == true },
            "\(verified.captured)")
    }

    // ADR 0013 D8
    @Test(
        .timeLimit(.minutes(1)),
        arguments: [
            ("capture", ["AwaazUITests", "warm-up"]),
            ("compare", []),
        ])
    func aUIPassThatCapturedNeverStandsInForOneThatCompares(
        before: String, rerun: [String]
    ) async throws {
        let verified = try await Self.verified([
            "warm-up": Self.noNeuralEngine.log, "warm-status": "0", "passed": Self.passedLog,
            "before": before, "mode": "compare",
        ])
        #expect(verified.ok)
        #expect(verified.ran == rerun, "\(verified.ran)")
        #expect(verified.captured.isEmpty, "\(verified.captured)")
    }
}
