#!/usr/bin/env -S python3 -I
"""Runs Awaaz's checks once per content: the test suite, and the suite under Thread and Address
Sanitizer. Each test target's result is kept under a hash of everything it reads (its tests,
the sources it depends on, the package, the toolchain), so a target whose inputs have not
changed since it last passed is not run again, and shipping code that was already verified
costs a second (2026-10-28: the release gate took 16 minutes, re-running checks that had
passed on the same code).

The bundles run straight from the build, in parallel, with the helper `swift test` itself
uses: `swift test` holds a lock on the build folder and spends about 20 s per call before a
test runs, so several of it can neither overlap nor be cheap. The UI snapshot suite, all main
thread rendering, is split across processes, and is left out of the sanitized runs, where it
cost minutes and can find no race. Every bundle runs at most TEST_WIDTH tests at once
(ADR 0013 D395).

Usage: script/verify.py [tests] [thread] [address] [--jobs N] [--force] [--dry-run]
                        [--skip TARGET] [--only TARGET] [--self-test] [--from-release]
  (all three checks when none is named)
  --force       runs every target, cached or not.
  --dry-run     says which targets would run, and runs nothing.
  --skip T      leaves the test target T out.
  --only T      runs the test target T and no other.
  --self-test   checks the failure report against the logs in script/tests/fixtures, and
                runs nothing else.
  --from-release  runs off GitHub CI; only script/release.sh passes it (script/ci_only.py).
  AWAAZ_SCRATCH_PATH  the build folder for tests, .build-verify when unset; in a worktree,
                set it to .build so swift test, this script and script/e2e.sh share one build.
"""

import argparse
import concurrent.futures
import contextlib
import fcntl
import hashlib
import io
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import xml.etree.ElementTree
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "script"))
import bounded  # noqa: E402
import ci_only  # noqa: E402
CACHE = Path.home() / "Library/Caches/awaaz-verify"
SYSTEM_VERSION = Path("/System/Library/CoreServices/SystemVersion.plist")
CHECKS = {
    # ADR 0014 D83
    "tests": {"scratch": os.environ.get("AWAAZ_SCRATCH_PATH", ".build-verify"), "flags": []},
    "thread": {"scratch": ".build-tsan", "flags": ["--sanitize=thread"]},
    "address": {"scratch": ".build-asan", "flags": ["--sanitize=address"]},
}
# ADR 0014 D84
SKIPPED = {"tests": {"AwaazE2ETests"}, "thread": {"AwaazE2ETests", "AwaazUITests"},
           "address": {"AwaazE2ETests", "AwaazUITests"}}
# ADR 0014 D85
EXTRA_TREES = {"AwaazTests": ["Sources", "Tests", "script", ".github", ".claude", "Extensions",
                              "docs/adr"]}
EXTRA_FILES = {"AwaazTests": ["Package.swift"]}
# ADR 0014 D143
SHARDS = {"AwaazTests": 3, "AwaazUITests": 4}
FEWEST_AT_ONCE = {"tests": 4, "thread": 2, "address": 2}
# ADR 0014 D145
ONE_AT_A_TIME = {"AwaazUITests"}
# ADR 0014 D86
# ADR 0013 D392
TIME_LIMITS = {"tests": int(os.environ.get("AWAAZ_TESTS_LIMIT", 5 * 60)), "thread": 15 * 60,
               "address": 15 * 60}
# ADR 0013 D395
TEST_WIDTH = 16
# ADR 0014 D87
MARKERS = {"thread": "WARNING: ThreadSanitizer", "address": "ERROR: AddressSanitizer"}
# ADR 0013 D399
WARM_TEST = "warmsTheTextReader"
WARM_KEY = "AWAAZ_WARM_TEXT_READER"
WARMED = "TextCheckWarmUp: the text reader read a line"
COMPILE_FAILED = "create_precompiled_compute_operation"
# ADR 0013 D427
READS_TEXT = os.environ.get("GITHUB_ACTIONS") != "true"
# ADR 0014 D149
SLOW_BESIDE = 35
SLOW_ALONE = 30
SLOW_ALLOWED = {
    "AwaazUITests.OffscreenUI.PreviewTailTests.everyFrameIsTheWholeTextsLastLines(_:scale:)": 60}
# ADR 0014 D112
SHOWN_PER_FAILURE = 40
SHOWN_IN_ALL = 400
SHOWN_WIDTH = 300
FIXTURES = Path(__file__).resolve().parent / "tests/fixtures"
DIAGNOSTIC = re.compile(r"\S.*?:\d+(?::\d+)?: (error|warning|note): ")
PROGRESS = re.compile(r"\[\d+\s*/\s*\d+\]|\[[A-Z][^\]]*\]$|(?:error|warning): ")
GUTTER = re.compile(r"\s*\d*\s*\|")
ISSUE = re.compile(r"\S+ Test (.+?) recorded an issue\b")
# ADR 0014 D121
FRAMES_SHOWN = 10
RUNNING_SHOWN = 5
FRAME = re.compile(r"\s*#(\d+) 0x[0-9a-f]+ in (.+)$")
SANITIZERS = {"thread": "ThreadSanitizer", "address": "AddressSanitizer"}
CRASH_REPORTS = Path.home() / "Library/Logs/DiagnosticReports"
CRASH_WAIT = 30
XCTEST_ISSUE = re.compile(r"\S.*?:\d+: error: -\[(\S+) (\S+)\] : ")
# ADR 0014 D124
SUMMARY = re.compile(r"Test run with (\d+) tests? in \d+ suites? (passed|failed)\b")
NO_TESTS = 69
CRASH_SIGNALS = {signal.SIGABRT, signal.SIGSEGV, signal.SIGBUS, signal.SIGILL, signal.SIGTRAP,
                 signal.SIGFPE, signal.SIGSYS}


def run(args, check=False, **kwargs):
    result = subprocess.run(args, cwd=ROOT, text=True, capture_output=True, **kwargs)
    if check and result.returncode:
        # ADR 0014 D88
        say(f"error: {' '.join(map(str, args))}: {result.stderr.strip()}")
        result.check_returncode()
    return result


def say(text):
    print(text, flush=True)


def tree():
    """The hash of every file and folder in the working tree as git would commit it now,
    tracked and untracked alike, by path, without touching the real index. A copy of the real
    index is the start, so git hashes only the files changed since it, not every file."""
    with tempfile.TemporaryDirectory() as folder:
        index = os.path.join(folder, "index")
        real = run(["git", "rev-parse", "--git-path", "index"], check=True).stdout.strip()
        if os.path.exists(ROOT / real):
            shutil.copyfile(ROOT / real, index)
        env = dict(os.environ, GIT_INDEX_FILE=index)
        subprocess.run(["git", "add", "-A"], cwd=ROOT, env=env, check=True)
        root_tree = subprocess.run(
            ["git", "write-tree"], cwd=ROOT, env=env, check=True, text=True,
            capture_output=True).stdout.strip()
    # ADR 0014 D89
    listing = run(["git", "ls-tree", "-r", "-t", root_tree], check=True).stdout
    hashes = {}
    for line in listing.splitlines():
        meta, path = line.split("\t", 1)
        hashes[path] = meta.split()[2]
    return hashes


def subtree(hashes, path):
    return hashes.get(path, "absent")


def graph(root_tree):
    """Each target's direct dependencies and folder, from `swift package describe`, kept
    under the hash of Package.swift since describing costs 20 s."""
    key = subtree(root_tree, "Package.swift")
    stored = CACHE / "graph" / f"{key}.json"
    if stored.exists():
        return json.loads(stored.read_text())
    described = json.loads(run(["swift", "package", "describe", "--type", "json"],
                               check=True).stdout)
    targets = {target["name"]: {"type": target["type"], "path": target["path"],
                                "dependencies": target.get("target_dependencies", [])}
               for target in described["targets"]}
    stored.parent.mkdir(parents=True, exist_ok=True)
    stored.write_text(json.dumps(targets))
    return targets


def inputs(name, targets):
    """Every folder the test target `name` reads: its own, and every target it depends on."""
    folders, pending = set(), [name]
    while pending:
        target = pending.pop()
        if targets[target]["path"] in folders:
            continue
        folders.add(targets[target]["path"])
        pending.extend(targets[target]["dependencies"])
    return sorted(folders | set(EXTRA_TREES.get(name, [])))


def key(check, name, root_tree, targets, toolchain):
    digest = hashlib.sha256()
    for part in [check, name, toolchain]:
        digest.update(part.encode() + b"\0")
    # ADR 0014 D90
    digest.update(hashlib.sha256(Path(__file__).read_bytes()).digest())
    for path in ["Package.swift", "Package.resolved", "Resources", *inputs(name, targets)]:
        digest.update(f"{path}={subtree(root_tree, path)}\0".encode())
    for path in EXTRA_FILES.get(name, []):
        file = ROOT / path
        content = file.read_bytes() if file.exists() else b"absent"
        digest.update(path.encode() + b"=" + hashlib.sha256(content).digest())
    return digest.hexdigest()


def passed(check, digest):
    return (CACHE / check / digest).exists()


def forget(check, digest):
    (CACHE / check / digest).unlink(missing_ok=True)


def remember(check, digest, seconds, name, times):
    (CACHE / check).mkdir(parents=True, exist_ok=True)
    (CACHE / check / digest).write_text(json.dumps(
        {"seconds": seconds, "at": time.time(), "name": name, "times": times}))


# ADR 0014 D145
def last_times(folder, name):
    """The seconds each test of the target took when it last passed, from the newest result in
    `folder` that has them; none when no result does."""
    newest, times = 0, {}
    for file in folder.glob("[0-9a-f]*"):
        try:
            result = json.loads(file.read_text())
        except (OSError, ValueError):
            continue
        if result.get("name") == name and result.get("times") and result.get("at", 0) > newest:
            newest, times = result["at"], result["times"]
    return times


# ADR 0014 D145
def report_of(log):
    return Path(log).with_suffix(".xml")


# ADR 0014 D145
def times_in(reports):
    """The seconds each test took, by the name --list-tests gives it with dots for slashes, from
    the test library's reports; a report that is missing or cut short adds none."""
    times = {}
    for report in reports:
        try:
            cases = xml.etree.ElementTree.parse(report).iter("testcase")
        except (OSError, xml.etree.ElementTree.ParseError):
            continue
        times.update((f"{case.get('classname')}.{case.get('name')}", float(case.get("time")))
                     for case in cases if case.get("time"))
    return times


# ADR 0014 D149
def too_slow(bundles, name, times, logs, limit):
    """The target's tests that take longer than they may with nothing else running, which is
    SLOW_ALONE or what SLOW_ALLOWED gives the test, each with what it did. A test's time beside the
    other bundles changes threefold from run to run, so `times` only picks the tests to run again by
    themselves, and that second run decides; one that does not pass then is named too."""
    slow = []
    picked = sorted(test for test, seconds in times.items()
                    if seconds > max(SLOW_BESIDE, SLOW_ALLOWED.get(test, 0)))
    listed = {test.replace("/", "."): test for test in bundles.tests(name)} if picked else {}
    for index, test in enumerate(each for each in picked if each in listed):
        log = logs / f"{name}-alone-{index}.log"
        status, seconds, _ = bundles.run(name, ["^" + re.escape(listed[test])], log, limit)
        took = times_in([report_of(log)]).get(test)
        if status != 0 or took is None:
            what = f"did not pass alone in {seconds:.0f} s, log {log}"
        else:
            what = f"took {took:.0f} s alone"
        say(f"    {test} took {times[test]:.0f} s beside the other tests and {what}")
        if status != 0 or took is None or took > SLOW_ALLOWED.get(test, SLOW_ALONE):
            slow.append((test, what))
    return slow


# ADR 0013 D395
def width_environment():
    """What caps a test bundle at TEST_WIDTH tests at once, and tells TestWidthTests the width
    asked for; the flake gate's rounds run through Bundles, so they take it from here too."""
    return {"SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH": str(TEST_WIDTH),
            "AWAAZ_TEST_WIDTH": str(TEST_WIDTH)}


class Bundles:
    """Runs a built test bundle directly, as `swift test` does underneath."""

    def __init__(self, scratch, flags):
        swift = Path(run(["xcrun", "--find", "swift"], check=True).stdout.strip())
        self.helper = swift.parent.parent / "libexec/swift/pm/swiftpm-testing-helper"
        # ADR 0014 D91
        platform = Path(run(["xcrun", "--sdk", "macosx", "--show-sdk-platform-path"],
                            check=True).stdout.strip())
        self.env = dict(os.environ,
                        DYLD_FRAMEWORK_PATH=str(platform / "Developer/Library/Frameworks"),
                        DYLD_LIBRARY_PATH=str(platform / "Developer/usr/lib"),
                        TSAN_OPTIONS="halt_on_error=0:second_deadlock_stack=1")
        bin_path = run(["swift", "build", "--scratch-path", scratch, *flags, "--show-bin-path"],
                       check=True).stdout.strip()
        self.products = Path(bin_path)

    def executable(self, name):
        return self.products / f"{name}.xctest/Contents/MacOS/{name}"

    def command(self, name, filters=()):
        executable = str(self.executable(name))
        command = [str(self.helper), "--test-bundle-path", executable, executable,
                   "--testing-library", "swift-testing"]
        for pattern in filters:
            command += ["--filter", pattern]
        return command

    def tests(self, name):
        listed = subprocess.run(self.command(name) + ["--list-tests"],
                                env=self.environment(name), text=True, capture_output=True)
        return [line.strip() for line in listed.stdout.splitlines() if line.strip()]

    def environment(self, name):
        """The bundle's environment: a sanitized bundle needs its sanitizer's runtime inserted
        at launch, which `swift test` does and a direct run must do itself, or no test runs."""
        env = dict(self.env)
        # ADR 0016 D13
        env.pop("AWAAZ_SPEAKER_MODELS", None)
        # ADR 0017 D18
        env.pop("AWAAZ_CALL_AUDIO", None)
        env.pop("AWAAZ_ENGLISH_MODELS", None)
        # ADR 0019 D11
        env.pop("AWAAZ_CUTS_MODEL", None)
        env.update(width_environment())
        frameworks = self.executable(name).parent.parent / "Frameworks"
        runtimes = sorted(frameworks.glob("libclang_rt.*_osx_dynamic.dylib"))
        if runtimes:
            env["DYLD_INSERT_LIBRARIES"] = ":".join(str(runtime) for runtime in runtimes)
            # ADR 0013 D397
            env["XCTestBundleInjectPath"] = env["DYLD_INSERT_LIBRARIES"]
        return env

    def run(self, name, filters, log, limit, extra=None):
        """The bundle's exit status, seconds and process id; a status of None when it ran past
        `limit` seconds and was stopped."""
        started = time.monotonic()
        command = self.command(name, filters)
        if name in ONE_AT_A_TIME:
            command += ["--xunit-output", str(report_of(log))]
        with open(log, "w") as output:
            process = subprocess.Popen(command,
                                       env={**self.environment(name), **(extra or {})},
                                       cwd=ROOT, stdout=output, stderr=subprocess.STDOUT)
            try:
                status = process.wait(timeout=limit)
            except subprocess.TimeoutExpired:
                pids = [process.pid]
                try:
                    pids = tree_of(process.pid)
                    stacks(pids, Path(log).with_suffix(".stacks.txt"))
                except (OSError, subprocess.SubprocessError) as error:
                    say(f"    could not sample the hung process: {error}")
                finally:
                    for each in reversed(pids):
                        try:
                            os.kill(each, 9)
                        except ProcessLookupError:
                            pass
                    process.wait()
                return None, time.monotonic() - started, process.pid
        return status, time.monotonic() - started, process.pid


def warm_failure(status, text, limit):
    """What a warm-up that read no text did instead, for its FAIL line."""
    if status is None:
        return f"hung past {limit} s and was stopped"
    if COMPILE_FAILED in text:
        return f"failed in its Core ML compile ({COMPILE_FAILED}), exit status {status}"
    if status < 0:
        return f"crashed (signal {-status})"
    ran = re.search(r"Test run with (\d+) tests? ", text)
    if not ran or ran.group(1) == "0":
        return f"ran no test, exit status {status}"
    if status:
        return f"failed, exit status {status}: {', '.join(failures(text)) or 'no test named'}"
    return f"passed without reading any text, as it does when {WARM_KEY} is not set"


# ADR 0013 D399
def warm_text_reader(bundles, logs, limit):
    """Reads text once in a process of its own before the UI shards start, so the shards find
    the text reader's model compiled: None once it has read, else what each try did instead.
    The first compile on a Mac can fail in Core ML and a new process then finds the model
    compiled, so a try that failed in that compile is tried once more, and nothing else is."""
    tries = []
    for attempt in (1, 2):
        log = logs / f"AwaazUITests-warm-{attempt}.log"
        status, _, _ = bundles.run("AwaazUITests", [WARM_TEST], log, limit, {WARM_KEY: "1"})
        text = Path(log).read_text(errors="replace")
        if status == 0 and WARMED in text:
            return None
        what = warm_failure(status, text, limit)
        tries.append(f"try {attempt} {what}, log {log}")
        again = attempt == 1 and COMPILE_FAILED in text
        say(f"    the text reader's warm-up {what}"
            f"{', trying once more in a new process' if again else ''}: {log}")
        if not again:
            break
    return ("the text reader's warm-up read nothing, so the UI shards did not start: "
            + "; ".join(tries))


def tree_of(pid):
    """`pid` and every process it started, parents before their children."""
    pids, pending = [], [pid]
    while pending:
        parent = pending.pop()
        pids.append(parent)
        children = subprocess.run(["pgrep", "-P", str(parent)], text=True, capture_output=True)
        pending += [int(child) for child in children.stdout.split()]
    return pids


def stacks(pids, path):
    """Every thread's stack in the hung test processes `pids`, written to `path` beside its
    log, so a hang names the waits it is stuck in, not only its tests."""
    # ADR 0014 D109
    with open(path, "w") as output:
        for each in pids:
            output.write(f"==> sample {each}\n")
            output.flush()
            subprocess.run(["sample", str(each), "3", "-mayDie"], stdout=output,
                           stderr=subprocess.STDOUT, timeout=120, check=False)
    say(f"    stacks of the hung process: {path}")


def unfinished(text):
    """The tests a log shows started and never ending, in the order they started: what a hung
    bundle was waiting in."""
    open_tests = []
    for line in text.splitlines():
        started = re.match(r"\S+ Test (.+) started\.$", line)
        # ADR 0014 D92
        if started and started.group(1) != "run":
            open_tests.append(started.group(1))
            continue
        ended = re.match(r"\S+ Test (.+?) (?:passed|failed|skipped|recorded)", line)
        if ended and "recorded an issue" not in line and ended.group(1) in open_tests:
            open_tests.remove(ended.group(1))
    return open_tests


# ADR 0014 D124
def ended(status):
    """A test process's exit as a report says it: `status 3`, or `signal 6 (SIGABRT)` for one a
    signal ended, which subprocess gives as a negative status."""
    if status >= 0:
        return f"status {status}"
    try:
        return f"signal {-status} ({signal.Signals(-status).name})"
    except ValueError:
        return f"signal {-status}"


# ADR 0014 D124
def crash_signal(status):
    """Whether a process that ended with status died on a signal macOS writes a crash report
    for; SIGKILL, SIGTERM, SIGINT, SIGPIPE, SIGHUP, SIGALRM and the user signals write none."""
    return status is not None and status < 0 and -status in CRASH_SIGNALS


# ADR 0014 D124
def ending(status, text):
    """What a report says of a test process that exited with `status`, not 0, and printed
    `text`, when a failed test does not explain it: the filter matched no test, which Swift
    Testing says with NO_TESTS, every test passed and the process still exited badly, the process
    ended before its run did and in which tests, or a signal ended it after tests failed. None
    when tests failed and the process exited as a failed run does. A SIGKILL is said to come
    from outside, maybe the system short of memory, not from the code."""
    if status == NO_TESTS:
        return f"no test matched the filter (status {NO_TESTS})"
    how = ended(status)
    runs = SUMMARY.findall(text)
    if not runs:
        running = unfinished(text)
        more = len(running) - RUNNING_SHOWN
        said = (f"the test process exited with {how} before its run ended"
                + (f", running {', '.join(running[:RUNNING_SHOWN])}" if running else "")
                + (f" and {more} more" if more > 0 else ""))
    elif all(verdict == "passed" for _, verdict in runs):
        said = (f"every test passed but the test process exited with {how}"
                if any(int(count) for count, _ in runs)
                else f"no test ran, and the test process exited with {how}")
    elif status < 0:
        said = f"the test process exited with {how} after its tests failed"
    else:
        return None
    if status == -signal.SIGKILL:
        said += "; something killed it, possibly the system under memory pressure"
    return said


# ADR 0014 D94
# ADR 0014 D124
def what_failed(runs, reports, limit):
    """Why a target whose runs did not all pass failed, for its FAIL line. runs holds each run's
    (status, log, text), a status of None for one stopped past limit seconds. A hang names the
    tests it was in, sanitizer reports are counted, and otherwise the failed tests are named,
    then how each run ended that did not end as a failed run does (ending), its log named when
    the target ran in more than one, so a shard that passed and exited badly never hides another
    shard's failed tests."""
    text = "".join(each for _, _, each in runs)
    hung = [each for status, _, each in runs if status is None]
    if hung:
        stuck = [test for each in hung for test in unfinished(each)]
        return (f"hung past {limit} s and was stopped, still in: "
                f"{', '.join(stuck) or 'no test, before or after the run'}")
    if reports:
        return f"{reports} sanitizer reports"
    notes = []
    for status, log, each in runs:
        said = ending(status, each) if status else None
        if said:
            notes.append(f"{Path(log).name}: {said}" if len(runs) > 1 else said)
    names = failures(text)
    if names or any(verdict == "failed" for _, verdict in SUMMARY.findall(text)):
        return "; ".join([f"tests failed: {', '.join(names) or 'none named'}", *notes])
    return "; ".join(notes) or "the tests did not run"


def failures(text):
    """The tests a log shows failed, each once, in the order they ended."""
    names = []
    # ADR 0014 D101
    for event in re.split(r"\n(?=\S+ (?:Test|Suite) )", text):
        ended = (re.match(r"\S+ Test (.+?)(?: with \d+ test cases?)? failed after ", event)
                 or re.match(r'\S+ Test (".+?")(?: with \d+ test cases?)? failed after ', event,
                             re.S))
        if ended and not ended.group(1).startswith(("run with ", "case ")):
            name = ended.group(1).replace("\n", "\\n")
            if name not in names:
                names.append(name)
    return names


def compiler_errors(text):
    """Each compiler error in a build log, once, with the lines that show where it is: the
    source and caret lines under it, and its notes."""
    errors = {}
    lines = text.splitlines()
    for index, line in enumerate(lines):
        found = DIAGNOSTIC.match(line)
        if not found or found.group(1) != "error" or line in errors:
            continue
        block = [line]
        for following in lines[index + 1:]:
            diagnostic = DIAGNOSTIC.match(following)
            if (not following.strip() or PROGRESS.match(following)
                    or (diagnostic and diagnostic.group(1) != "note")
                    or len(following) > 4 * SHOWN_WIDTH):
                break
            if not (diagnostic or GUTTER.match(following) or following[0].isspace()
                    or len(block) == 1):
                break
            block.append(following)
        errors[line] = block
    return list(errors.items())


# ADR 0013 D425
def test_issues(text):
    """Every issue a test log records, with its detail lines, by test, in the order each test
    first recorded one: Swift Testing's `recorded an issue` with the lines under it, and
    XCTest's `file:line: error:`. An indented line with nothing on it is a blank line inside
    a message of many paragraphs, so it is left out and the issue goes on past it."""
    issues = {}
    current = None
    for line in text.splitlines():
        swift_testing = ISSUE.match(line)
        xctest = XCTEST_ISSUE.match(line)
        if swift_testing or xctest:
            name = (swift_testing.group(1) if swift_testing
                    else f"{xctest.group(1)}.{xctest.group(2)}")
            current = issues.setdefault(name, [])
            current.append(line)
        elif current is not None and line[:1] in ("\u21b3", " ", "\t"):
            if line.strip():
                current.append(line)
        else:
            current = None
    return list(issues.items())


def excerpt(groups, logs, budget):
    """The lines of `groups`, (name, lines) pairs, to print under a FAIL line: at most
    SHOWN_PER_FAILURE of each group and `budget[0]` in all, which it spends, each cut said
    with where the full log is."""
    shown, cut, groups_cut = [], 0, 0
    where = ", ".join(str(log) for log in logs)
    for name, lines in groups:
        room = min(SHOWN_PER_FAILURE, max(budget[0], 0))
        shown += ["        " + line[:SHOWN_WIDTH] for line in lines[:room]]
        budget[0] -= min(room, len(lines))
        if len(lines) > room and room == SHOWN_PER_FAILURE:
            shown.append(f"        ... {len(lines) - room} more lines of {name}; full log: {where}")
        elif len(lines) > room:
            cut += len(lines) - room
            groups_cut += 1
    if cut:
        shown.append(f"        ... {cut} more lines of {groups_cut} more failures cut, past "
                     f"{SHOWN_IN_ALL} lines in all; full log: {where}")
    return shown


def build_report(stdout, stderr, log, budget):
    """What a failed build prints: each compiler error with its source lines, or the end of
    its output when it names none."""
    errors = compiler_errors(stdout + stderr)
    if not errors:
        return (stdout[-4000:] + stderr[-4000:]).splitlines()
    return excerpt(errors, [log], budget)


def first_report(text, marker):
    """The sanitizer's first report in a log: its error line, the line saying what was
    accessed, its stack's frames (none when the sanitizer could not walk it), and the tests
    started and not ended before it."""
    lines = text.splitlines()
    start = next(index for index, line in enumerate(lines) if marker in line)
    rest = iter(lines[start + 1:])
    access = next((line.strip() for line in rest if line.strip()), "")
    frames = []
    for line in rest:
        found = FRAME.match(line)
        if not found:
            break
        frames.append(f"#{found.group(1)} {found.group(2)}")
    return lines[start].strip(), access, frames, unfinished("\n".join(lines[:start]))


# ADR 0014 D121
def crash_frames(report):
    """The faulting thread's frames in a macOS crash report (.ips), from the first one past the
    sanitizer's runtime and the system libraries that stopped the process."""
    try:
        data = json.loads(report.split("\n", 1)[1])
    except (IndexError, ValueError):
        return []
    images = [image.get("name", "?") for image in data.get("usedImages", [])]
    thread = next((each for each in data.get("threads", []) if each.get("triggered")), {})
    frames = []
    for frame in thread.get("frames", []):
        index = frame.get("imageIndex", -1)
        image = images[index] if 0 <= index < len(images) else "?"
        if not frames and image.startswith(("libclang_rt.", "libsystem_")):
            continue
        symbol = frame.get("symbol", f"{image}+{frame.get('imageOffset', 0)}")
        where = (f"{frame['sourceFile']}:{frame['sourceLine']}"
                 if frame.get("sourceFile") and frame.get("sourceLine") else f"({image})")
        frames.append(f"#{len(frames)} {symbol} {where}")
    return frames


def crash_report(pid, since, wait=CRASH_WAIT):
    """The crash report macOS wrote for the test process `pid`, which ended after `since`, or
    None. ReportCrash writes it a moment after the process dies, so it is waited for, up to
    `wait` seconds."""
    give_up = time.monotonic() + wait
    while True:
        for path in sorted(CRASH_REPORTS.glob("*.ips"), reverse=True):
            try:
                if path.stat().st_mtime < since:
                    continue
                text = path.read_text(errors="replace")
                if json.loads(text.split("\n", 1)[1]).get("pid") == pid:
                    return path
            except (OSError, IndexError, ValueError):
                continue
        if time.monotonic() > give_up:
            return None
        time.sleep(0.5)


# ADR 0014 D124
def crash_lines(pid, since, kept):
    """For a test process a crash signal ended: the crash report macOS wrote for it, found by
    its pid and waited for, copied to kept, with its process and the top frames of its crashed
    thread; or a line saying none came."""
    found = crash_report(pid, since, CRASH_WAIT)
    if not found:
        return [f"no crash report for pid {pid} came within {CRASH_WAIT} s"]
    shutil.copyfile(found, kept)
    report = Path(kept).read_text(errors="replace")
    try:
        process = json.loads(report.split("\n", 1)[1]).get("procName", "?")
    except (IndexError, ValueError):
        process = "?"
    return ([f"crash report: {kept} ({process}, pid {pid})"]
            + [f"    {frame}" for frame in crash_frames(report)[:FRAMES_SHOWN]])


def sanitizer_report(text, marker, crash=None):
    """The sanitizer's first report as printed under a FAIL line: what it found, the first
    FRAMES_SHOWN frames, and the tests that were running. A thread the sanitizer never
    registered, as Swift concurrency's pool threads are, has no stack in the report, since on
    macOS it can only walk a stack whose bounds it knows; then the frames come from `crash`,
    the text of the process's crash report, which has them with file and line."""
    error, access, frames, running = first_report(text, marker)
    shown = [error, access]
    if not frames:
        frames = crash_frames(crash) if crash else []
        shown.append("the sanitizer could not walk this thread's stack; "
                     + ("the crash report's frames:" if frames else "no crash report was found"))
    shown += frames[:FRAMES_SHOWN]
    if running:
        more = len(running) - RUNNING_SHOWN
        shown.append("running at the report: " + ", ".join(running[:RUNNING_SHOWN])
                     + (f" and {more} more" if more > 0 else ""))
    return ["        " + line[:SHOWN_WIDTH] for line in shown]


def annotation(check, text, marker, crash=None):
    """The GitHub workflow command that puts the sanitizer's finding in the run's summary as an
    error of its own, apart from failed tests."""
    error, _, frames, running = first_report(text, marker)
    frames = frames or (crash_frames(crash) if crash else [])
    found = re.search(re.escape(marker) + r":? *(.+?)(?= on | \(|$)", error)
    message = found.group(1) if found else error
    if frames:
        message += " at " + frames[0].split(" ", 1)[1]
    if running:
        message += ", running " + ", ".join(running[:RUNNING_SHOWN])
    message = message.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")
    return f"::error title={SANITIZERS.get(check, check)}::{message[:SHOWN_WIDTH]}"


def test_report(text, marker, logs, budget, crash=None):
    """What a failed test bundle prints under its FAIL line: the sanitizer's first report when
    `marker` is set, every issue each test recorded, or else the log's first line."""
    lines = text.splitlines()
    shown = []
    if marker:
        shown += sanitizer_report(text, marker, crash)
    issues = test_issues(text)
    if issues:
        shown += excerpt(issues, logs, budget)
    elif not marker:
        shown.append("        " + (lines[0][:SHOWN_WIDTH] if lines else "no output"))
    return shown


# ADR 0014 D95
def tests_ran(text):
    """Whether a log shows at least one test run: a filter that matched none, or a bundle that
    started nothing, still prints a "Test run with 0 tests" line."""
    return any(int(count) > 0 for count in re.findall(r"Test run with (\d+) tests? ", text))


def fixture(name):
    """A log under script/tests/fixtures, its non-ASCII characters kept there as \\uXXXX."""
    text = (FIXTURES / name).read_text()
    return re.sub(r"\\u([0-9a-f]{4})", lambda found: chr(int(found.group(1), 16)), text)


def self_test():
    """The failure report checked against real CI logs, trimmed; the problems found."""
    problems = []

    def expect(label, wanted, shown):
        missing = [line for line in wanted if not any(line in each for each in shown)]
        if missing:
            problems.append(f"self-test: {label}: the report leaves out {missing}; it shows:\n"
                            + "\n".join(shown[:30]))

    build = fixture("build-compiler-error.log")
    error = "cannot convert value of type 'String' to expected argument type 'Character'"
    shown = build_report("", build, Path("build.log"), [SHOWN_IN_ALL])
    expect("compiler error", [
        "CaretSurroundingsTests.swift:29:94: error: " + error,
        '29 |         #expect(CaretSurroundings.read(from: field) == CaretSurroundings(',
        "`- error: " + error], shown)
    if any("-load-resolved-plugin" in line for line in shown):
        problems.append("self-test: compiler error: the report shows the compile command")

    llvm = ("Compiling A.swift\n/w/A.swift:3:18: error: cannot assign\nlet a: Int = \"s\"\n"
            "                 ^~~\n/w/A.swift:1:1: note: declared here\n/w/B.swift:2:1: warning: x\n")
    shown = build_report(llvm, "", Path("build.log"), [SHOWN_IN_ALL])
    expect("compiler error, one line form", ["A.swift:3:18: error: cannot assign",
                                             'let a: Int = "s"', "^~~", "note: declared here"],
           shown)
    if any("warning" in line for line in shown):
        problems.append("self-test: compiler error, one line form: the report shows a warning")

    tests = fixture("swift-testing-failures.log")
    shown = test_report(tests, None, [Path("AwaazTests.log")], [SHOWN_IN_ALL])
    expect("test issues", [
        "Test everyADREntryHasAPointer() recorded an issue at CommentRuleTests.swift:17:9",
        "docs/adr/0003-audio.md:1245 ADR entry 0003/D207 that no pointer names",
        "orphans \u2192 [",
        "Test everySleepInALoopIsReviewed() recorded an issue at IdleFreeTests.swift:189:13",
        "reviewed[file]?.count \u2192 nil",
        "Test noWriteAwaitsInTheMiddle() recorded an issue at AwaitInWriteTests.swift:28:9",
        "found \u2192 [\"CallWatcher.swift:85\"]",
        "Test everyBlockingCallIsReviewed() recorded an issue at BlockingCallsTests.swift:38:13",
        "Awaaz/Meetings/CallWatcher.swift has 1 blocking calls",
        "AwaazMeetings/CallWatch.swift has 1 blocking calls"], shown)
    if len(shown) != 6 + 5 + 5 + 10 or any("\u25c7" in line for line in shown):
        problems.append("self-test: test issues: the report shows other lines:\n"
                        + "\n".join(shown))

    xctest = ("Test Case '-[AwaazTests.ATests testB]' started.\n"
              "/w/ATests.swift:9: error: -[AwaazTests.ATests testB] : XCTAssertEqual failed: "
              "(\"1\") is not equal to (\"2\")\nTest Case '-[AwaazTests.ATests testB]' failed\n")
    expect("XCTest issue", ["ATests.swift:9: error: -[AwaazTests.ATests testB]"],
           test_report(xctest, None, [Path("a.log")], [SHOWN_IN_ALL]))

    # ADR 0014 D121
    marker = MARKERS["address"]
    main_actor = fixture("asan-main-actor.log")
    shown = test_report(main_actor, marker, [Path("a.log")], [SHOWN_IN_ALL])
    expect("address report", [
        "ERROR: AddressSanitizer: heap-use-after-free on address",
        "READ of size 8 at 0x604000002a98 thread T0",
        "#0 readAfterFree() Buffer.swift:5",
        "#2 MainBufferTests.aFreedBufferIsReadOnTheMainActor() BufferTests.swift:16",
        "running at the report: aFreedBufferIsReadOnTheMainActor()"], shown)
    if any("Shadow" in line or "freed by thread" in line for line in shown):
        problems.append("self-test: address report: the report shows more than the access:\n"
                        + "\n".join(shown))
    pool = fixture("asan-pool-thread.log")
    crash = fixture("asan-pool-thread.ips")
    shown = test_report(pool, marker, [Path("a.log")], [SHOWN_IN_ALL], crash)
    expect("address report, pool thread", [
        "READ of size 8 at 0x60400000fe58 thread T-1",
        "could not walk this thread's stack; the crash report's frames:",
        "#0 readAfterFree() Buffer.swift:5",
        "#2 BufferTests.aFreedBufferIsReadBack() BufferTests.swift:10",
        "running at the report: aFreedBufferIsReadBack()"], shown)
    if any(word in line for line in shown
           for word in ("aWrittenBufferReadsBack", "pthread_kill", "__asan", "#10 ")):
        problems.append("self-test: address report, pool thread: it shows other lines:\n"
                        + "\n".join(shown))
    expect("address report, no crash report", ["no crash report was found",
                                                "running at the report: aFreedBufferIsReadBack()"],
           test_report(pool, marker, [Path("a.log")], [SHOWN_IN_ALL]))
    expect("address annotation", [
        "::error title=AddressSanitizer::heap-use-after-free at readAfterFree() Buffer.swift:5, "
        "running aFreedBufferIsReadBack()"], [annotation("address", pool, marker, crash)])
    expect("address annotation, main actor", [
        "::error title=AddressSanitizer::heap-use-after-free at readAfterFree() Buffer.swift:5, "
        "running aFreedBufferIsReadOnTheMainActor()"], [annotation("address", main_actor, marker)])

    # ADR 0013 D425
    paragraphs = ("\u2718 Test a() recorded an issue at A.swift:1:1: Issue recorded\n"
                  "\u21b3 Snapshot \"a\" does not match reference.\n  \n  @\u2212\n  \n"
                  "  record them again there: gh workflow run CI\n"
                  "\u2718 Test run with 1 test in 1 suite failed after 0.1 seconds with 1 issue.\n")
    shown = test_report(paragraphs, None, [Path("a.log")], [SHOWN_IN_ALL])
    expect("issue of many paragraphs", ["does not match reference.", "record them again there"],
           shown)
    if len(shown) != 4 or any("Test run with" in line for line in shown):
        problems.append("self-test: issue of many paragraphs: the report shows other lines:\n"
                        + "\n".join(shown))

    many = "".join(f"\u2718 Test t{n}() recorded an issue at A.swift:1:1: Expectation failed\n"
                   + "\u21b3 detail\n" * 49 for n in range(12))
    shown = test_report(many, None, [Path("a.log")], [SHOWN_IN_ALL])
    expect("cap", ["... 10 more lines of t0(); full log: a.log",
                   f"... 100 more lines of 2 more failures cut, past {SHOWN_IN_ALL} lines in all; "
                   "full log: a.log"],
           shown)
    if len([line for line in shown if "..." not in line]) != SHOWN_IN_ALL:
        problems.append(f"self-test: cap: the report shows {len(shown)} lines")

    # ADR 0014 D124
    passed = "\u2714 Test run with 3 tests in 1 suite passed after 0.1 seconds.\n"
    started = "\u25c7 Test run started.\n\u25c7 Test a() started.\n"
    failed = "\u2718 Test run with 3 tests in 1 suite failed after 0.1 seconds with 1 issue.\n"
    for label, status, text, wanted in [
        ("every test passed, then the process exited 3", 3, passed,
         "every test passed but the test process exited with status 3"),
        ("every test passed, then a signal ended the process", -6, passed,
         "every test passed but the test process exited with signal 6 (SIGABRT)"),
        ("a signal ended the process in a test", -11, started,
         "the test process exited with signal 11 (SIGSEGV) before its run ended, running a()"),
        ("tests failed, then a signal ended the process", -6, failed,
         "the test process exited with signal 6 (SIGABRT) after its tests failed"),
        ("a filter that matched nothing exits 69", 69, "",
         "no test matched the filter (status 69)"),
        ("SIGKILL after every test passed", -9, passed,
         "every test passed but the test process exited with signal 9 (SIGKILL); something "
         "killed it, possibly the system under memory pressure"),
        ("no test ran and the process exited 3", 3,
         "\u2714 Test run with 0 tests in 0 suites passed after 0.001 seconds.\n",
         "no test ran, and the test process exited with status 3"),
        ("tests failed and the process exited 1, as a failed run does", 1, failed, None),
    ]:
        if ending(status, text) != wanted:
            problems.append(f"self-test: ending: {label}: {ending(status, text)!r}, not {wanted!r}")
    for status, wanted in [(-6, True), (-11, True), (-int(signal.SIGBUS), True),
                           (-9, False), (-15, False), (-13, False), (-1, False), (-14, False),
                           (3, False), (None, False)]:
        if crash_signal(status) != wanted:
            problems.append(f"self-test: crash_signal({status}) is {not wanted}")
    named = "\u2718 Test a() failed after 0.1 seconds with 1 issue.\n" + failed
    for label, runs, wanted in [
        ("a run that passed every test and exited 3", [(3, "a.log", passed)],
         "every test passed but the test process exited with status 3"),
        ("a shard that exited badly does not hide another shard's failed test",
         [(1, "s-0.log", named), (3, "s-1.log", passed)],
         "tests failed: a(); s-1.log: every test passed but the test process exited with status 3"),
        ("a failed test, then a signal", [(-6, "a.log", named)],
         "tests failed: a(); the test process exited with signal 6 (SIGABRT) after its tests "
         "failed"),
        ("a filter that matched nothing", [(NO_TESTS, "a.log", "")],
         f"no test matched the filter (status {NO_TESTS})"),
        ("a run that hung", [(None, "a.log", started)],
         "hung past 300 s and was stopped, still in: a()"),
        ("a run that exited 0 having run nothing", [(0, "a.log", "")], "the tests did not run"),
    ]:
        if what_failed(runs, 0, 300) != wanted:
            problems.append(f"self-test: FAIL line: {label}: {what_failed(runs, 0, 300)!r}, "
                            f"not {wanted!r}")

    listed = [f"T.Suite{n}/t{i}()" for n in range(5) for i in range(n + 1)]
    listed += ["T.alone()", "T.Outer/a()", "T.Outer/Inner/a()", "T.Outer/Inner/b()"]
    listed += [f"T.Large/t{i}()" for i in range(12)]
    timed = {"T.Suite4.t0()": 50.0, "T.Suite3.t0()": 40.0, "T.Outer.Inner.b()": 45.0,
             **{f"T.Large.t{i}()": 1.0 for i in range(12)}}

    def holders(dealt):
        return {test: [n for n, group in enumerate(dealt)
                       if any(re.search(f, test) for f in group)] for test in listed}

    for label, times in [("no times", {}), ("times of some tests", timed)]:
        wrong = [test for test, where in holders(shards(listed, 3, times)).items()
                 if len(where) != 1]
        if wrong:
            problems.append(f"self-test: shards: {label}: run by no shard or by two: {wrong}")
    slow = [holders(shards(listed, 3, timed))[test]
            for test in ("T.Suite4/t0()", "T.Suite3/t0()", "T.Outer/Inner/b()")]
    if len({n for where in slow for n in where}) != 3:
        problems.append(f"self-test: shards: the three slow tests share a shard: {slow}")
    with tempfile.TemporaryDirectory() as folder:
        report, cut = Path(folder, "a.xml"), Path(folder, "b.xml")
        report.write_text('<testsuites><testsuite><testcase classname="T.Suite4" name="t0()" '
                          'time="50.0" /><testcase classname="T" name="skipped()" >'
                          '<skipped /></testcase></testsuite></testsuites>')
        cut.write_text('<testsuites><testsuite>')
        found = times_in([report, cut, Path(folder, "missing.xml")])
        if found != {"T.Suite4.t0()": 50.0}:
            problems.append(f"self-test: times read from the reports: {found}")
        for file, result in [("a1", {"name": "UI", "at": 1, "times": {"old": 1.0}}),
                             ("a2", {"name": "UI", "at": 2, "times": {"new": 2.0}}),
                             ("a3", {"name": "UI", "at": 3, "times": {}}), ("a4", {"at": 4}),
                             ("a5", {"name": "Other", "at": 5, "times": {"other": 5.0}})]:
            Path(folder, file).write_text(json.dumps(result))
        Path(folder, "a6").write_text("cut short")
        if last_times(Path(folder), "UI") != {"new": 2.0}:
            problems.append(f"self-test: the last times: {last_times(Path(folder), 'UI')}")
    dealt = shards(listed, 3)
    taken = holders(dealt)
    if any(len({n for test, where in taken.items() if test.startswith(f"T.Suite{suite}/")
                for n in where}) != 1 for suite in range(5)):
        problems.append(f"self-test: shards: a suite that fits one shard was split: {dealt}")
    if max(map(len, dealt)) > 9:
        problems.append(f"self-test: shards: a whole suite took a filter per test: {dealt}")
    order = in_order(["AwaazAudioTests", "AwaazTests", "AwaazUITests", "AwaazWritingTests"])
    if order != ["AwaazTests", "AwaazUITests", "AwaazAudioTests", "AwaazWritingTests"]:
        problems.append(f"self-test: the sharded bundles do not start first: {order}")

    for label, text, wanted in [
        ("tests ran", "\u2714 Test run with 12 tests in 2 suites passed after 0.1 seconds.\n", True),
        ("one test ran", "\u2714 Test run with 1 test in 1 suite passed after 0.1 seconds.\n", True),
        ("a filter that matched none",
         "\u2714 Test run with 0 tests in 0 suites passed after 0.001 seconds.\n", False),
        ("a run with no result line", "warning: No matching test cases were run\n", False),
    ]:
        if tests_ran(text) != wanted:
            problems.append(f"self-test: {label}: counted as {'run' if not wanted else 'not run'}")
    return problems + verdict_self_test() + hang_self_test() + slow_self_test()


# ADR 0014 D144
def verdict_self_test():
    """`verify` with a stand-in for the build and the bundle, for each way a bundle can end: only a
    run that passed may count, and any other must drop the pass an earlier run left behind."""
    ran = "\u2714 Test run with 3 tests in 1 suite passed after 0.1 seconds.\n"
    missed = "\u2718 Test run with 3 tests in 1 suite failed after 0.1 seconds with 1 issue.\n"
    problems = []
    real = {name: globals()[name] for name in ("Bundles", "CACHE", "ROOT", "key", "bounded",
                                              "crash_report")}
    for label, check, status, log, wanted in [
        ("a pass", "tests", 0, ran, True),
        ("failed tests", "tests", 1, missed, False),
        ("failed tests under a sanitizer with no report", "thread", 1, missed, False),
        ("a sanitizer report in a run that passed", "thread", 0, ran + MARKERS["thread"], False),
        ("a hang", "tests", None, "", False),
        ("no test ran", "tests", 0, "", False),
    ]:
        class StandIn:
            def __init__(self, scratch, flags):
                pass

            def run(self, name, filters, path, limit, extra=None):
                Path(path).write_text(log)
                return status, 0.1, 0

        class Built:
            TIMED_OUT, LEFT_RUNNING = real["bounded"].TIMED_OUT, real["bounded"].LEFT_RUNNING
            limit = staticmethod(real["bounded"].limit)

            @staticmethod
            def run(command, seconds, **options):
                return subprocess.CompletedProcess(command, 0, "", "")

        with tempfile.TemporaryDirectory() as folder:
            globals().update(Bundles=StandIn, bounded=Built, CACHE=Path(folder, "cache"),
                             ROOT=Path(folder), key=lambda *_: "digest",
                             crash_report=lambda *_: None)
            args = argparse.Namespace(skip=[], only=[], force=True, dry_run=False, jobs=1)
            shown = io.StringIO()
            try:
                remember(check, "digest", 1, "AwaazCoreTests", {})
                with contextlib.redirect_stdout(shown):
                    good = verify(check, args, None, {"AwaazCoreTests": {"type": "test"}}, "")
                kept = passed(check, "digest")
            finally:
                globals().update(real)
        if good != wanted or kept != wanted:
            problems.append(f"self-test: {label}: verify says {'pass' if good else 'fail'} and "
                            f"{'keeps' if kept else 'drops'} the earlier pass:\n{shown.getvalue()}")
    return problems


# ADR 0014 D144
def hang_self_test():
    """A bundle that never ends is stopped at the limit with the process it started."""
    bundles = object.__new__(Bundles)
    bundles.command = lambda name, filters=(): ["/bin/sh", "-c", "sleep 60 & echo $!; wait"]
    bundles.environment = lambda name: dict(os.environ)
    real = globals()["stacks"]
    globals()["stacks"] = lambda pids, path: None
    try:
        with tempfile.TemporaryDirectory() as folder:
            log = Path(folder, "hang.log")
            status, seconds, _ = bundles.run("AwaazCoreTests", [], log, 1)
            child = int(log.read_text())
    finally:
        globals()["stacks"] = real
    problems = []
    if status is not None or seconds > 20:
        problems.append(f"self-test: a hung bundle ended with {status} after {seconds:.0f} s")
    state = subprocess.run(["ps", "-o", "stat=", "-p", str(child)], text=True,
                           capture_output=True).stdout.strip()
    if state and not state.startswith("Z"):
        problems.append("self-test: a hung bundle left the process it started running")
    return problems


# ADR 0014 D149
def slow_self_test():
    """Only a test that is slow or does not pass by itself is named, and one quick beside others, or
    within its own allowance, is not run again."""
    allowed = next(iter(SLOW_ALLOWED))
    alone = {"T.S/busy()": (0, SLOW_ALONE - 1), "T.S/slow()": (0, SLOW_ALONE + 1),
             "T.S/hung()": (None, None), "T.S/red()": (1, 1), "T.S/crashed()": (-6, None),
             "T.S/untimed()": (0, None)}
    ran = []

    class StandIn:
        def tests(self, name):
            return [*alone, "T.S/quick()", allowed]

        def run(self, name, filters, log, limit):
            test = next(each for each in self.tests(name) if re.match(filters[0], each))
            ran.append(test)
            status, took = alone[test]
            if took is not None:
                report_of(log).write_text(
                    f'<testsuites><testcase classname="T.S" name="{test.split("/")[1]}" '
                    f'time="{took}" /></testsuites>')
            return status, limit if status is None else 2, 0

    times = {test.replace("/", "."): SLOW_BESIDE + 1 for test in alone}
    times["T.S.quick()"] = SLOW_BESIDE - 1
    times[allowed] = SLOW_ALLOWED[allowed] - 1
    with tempfile.TemporaryDirectory() as folder, contextlib.redirect_stdout(io.StringIO()):
        found = too_slow(StandIn(), "T", times, Path(folder), 300)
    wanted = ["T.S.crashed()", "T.S.hung()", "T.S.red()", "T.S.slow()", "T.S.untimed()"]
    if [test for test, _ in found] != wanted or sorted(ran) != sorted(alone):
        return [f"self-test: too slow: found {found}, ran {ran}"]
    return []


def shards(tests, count, times=None):
    """A bundle's tests dealt into `count` lists of filters by suite, so a suite's setup is
    shared, the longest suites first onto the emptiest shard. A suite's length is the seconds its
    tests took in `times`, a test not in it counting as an average one; with no times it is the
    number of tests. A suite that lands whole is one filter, since the bundle tries every filter
    on every test; one longer than a shard, or with a suite inside it, is one filter per test."""
    known = {test: times[test.replace("/", ".")] for test in tests
             if times and test.replace("/", ".") in times}
    usual = sum(known.values()) / len(known) if known else 1
    length = {test: known.get(test, usual) for test in tests}
    suites = {}
    for test in tests:
        suites.setdefault(test.rsplit("/", 1)[0] if "/" in test else "", []).append(test)
    groups = [[] for _ in range(count)]
    sizes = [0] * count
    share = max(usual, sum(length.values()) / count)
    pieces = []
    for suite, members in suites.items():
        whole = suite and not any(other.startswith(suite + "/") for other in suites)
        size = sum(length[member] for member in members)
        if size > share:
            pieces += [([member], length[member]) for member in members]
        else:
            pieces.append(([suite + "/"] if whole else members, size))
    for piece, size in sorted(pieces, key=lambda each: each[1], reverse=True):
        emptiest = sizes.index(min(sizes))
        groups[emptiest] += piece
        sizes[emptiest] += size
    # ADR 0014 D93
    return [["^" + re.escape(each) for each in group] for group in groups if group]


# ADR 0014 D143
def at_once(check, cores):
    """How many bundles of the check run at once on a machine with that many cores."""
    return max(FEWEST_AT_ONCE[check], (cores or 4) // 2)


# ADR 0014 D143
def in_order(names):
    """The bundles in the order they start: the ones split into shards first, in SHARDS' order,
    since a long bundle started last runs on alone after every other has ended."""
    return [name for name in SHARDS if name in names] + [n for n in names if n not in SHARDS]


def verify(check, args, root_tree, targets, toolchain):
    config = CHECKS[check]
    tests = sorted(name for name, target in targets.items()
                   if target["type"] == "test" and name not in SKIPPED[check]
                   and name not in args.skip and (not args.only or name in args.only))
    digests = {name: key(check, name, root_tree, targets, toolchain) for name in tests}
    pending = [name for name in tests if args.force or not passed(check, digests[name])]
    if not pending:
        say(f"==> {check}: every target passed before on this code, nothing to run")
        return True
    say(f"==> {check}: {len(pending)} of {len(tests)} targets changed: {', '.join(pending)}")
    if args.dry_run:
        return True
    started = time.monotonic()
    logs = ROOT / config["scratch"] / "verify-logs"
    shutil.rmtree(logs, ignore_errors=True)
    logs.mkdir(parents=True, exist_ok=True)
    budget = [SHOWN_IN_ALL]
    # ADR 0014 D114
    build = bounded.run(["swift", "build", "--build-tests", "--scratch-path", config["scratch"],
                         *config["flags"]], bounded.limit(), cwd=ROOT, text=True,
                        stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if build.returncode == bounded.TIMED_OUT:
        say(f"error: the {check} build ran past {bounded.limit()} s and was stopped"
            " (AWAAZ_HEAVY_TIMEOUT)")
        return False
    if build.returncode == bounded.LEFT_RUNNING:
        say(f"error: a process of the {check} build could not be stopped; the error above names it")
        return False
    if build.returncode != 0:
        build_log = logs / "build.log"
        build_log.write_text(build.stdout + build.stderr)
        for line in build_report(build.stdout, build.stderr, build_log, budget):
            say(line)
        say(f"error: the {check} build failed; full log: {build_log}")
        return False
    say(f"    built in {time.monotonic() - started:.0f} s")
    bundles = Bundles(config["scratch"], config["flags"])
    unwarmed = None
    if "AwaazUITests" in pending and READS_TEXT:
        unwarmed = warm_text_reader(bundles, logs, TIME_LIMITS[check])
    elif "AwaazUITests" in pending:
        say("    no text reader warm-up: GitHub's runner cannot read text, so the UI tests that"
            " read it are skipped here and run in script/release.sh")
    jobs = []
    for name in in_order(pending):
        if name == "AwaazUITests" and unwarmed:
            continue
        if name in SHARDS:
            dealt = shards(bundles.tests(name), SHARDS[name], last_times(CACHE / check, name))
            for index, filters in enumerate(dealt):
                jobs.append((name, filters, logs / f"{name}-{index}.log"))
        else:
            jobs.append((name, [], logs / f"{name}.log"))
    results = {}
    began = time.time()
    width = args.jobs or at_once(check, os.cpu_count())
    with concurrent.futures.ThreadPoolExecutor(max_workers=width) as pool:
        futures = {pool.submit(bundles.run, name, filters, log, TIME_LIMITS[check]): (name, log)
                   for name, filters, log in jobs}
        for future in concurrent.futures.as_completed(futures):
            name, log = futures[future]
            status, seconds, pid = future.result()
            results.setdefault(name, []).append((status, seconds, log, pid))
    ok = True
    for name in pending:
        if name == "AwaazUITests" and unwarmed:
            forget(check, digests[name])
            ok = False
            say(f"    FAIL {name}: {unwarmed}")
            continue
        runs = results[name]
        seconds = max(seconds for _, seconds, _, _ in runs)
        texts = [(status, log, Path(log).read_text(errors="replace"))
                 for status, _, log, _ in runs]
        text = "".join(each for _, _, each in texts)
        reports = text.count(MARKERS[check]) if check in MARKERS else 0
        hung = [log for status, _, log, _ in runs if status is None]
        # ADR 0014 D94
        failed = [status for status, _, _, _ in runs if status != 0 and status is not None]
        # ADR 0014 D95
        ran = all(tests_ran(each) for _, _, each in texts)
        good = not hung and ran and not failed and reports == 0
        times = times_in(report_of(log) for _, _, log, _ in runs)
        # ADR 0014 D149
        slow = (too_slow(bundles, name, times, logs, TIME_LIMITS[check])
                if good and check == "tests" and os.environ.get("GITHUB_ACTIONS") == "true" else [])
        if slow:
            forget(check, digests[name])
            ok = False
            say(f"    FAIL {name}: a test may take {SLOW_ALONE} s alone (ADR 0014 D149): "
                + "; ".join(f"{test} {what}" for test, what in slow))
        elif good:
            remember(check, digests[name], seconds, name, times)
            say(f"    pass {name} in {seconds:.0f} s")
        else:
            forget(check, digests[name])
            ok = False
            what = what_failed(texts, reports, TIME_LIMITS[check])
            say(f"    FAIL {name}: {what}; logs: {', '.join(str(log) for _, _, log, _ in runs)}")
            marker = MARKERS.get(check) if reports else None
            # ADR 0014 D124
            crashed = [] if marker else [(log, pid) for status, _, log, pid in runs
                                         if crash_signal(status)]
            for log, pid in crashed:
                for line in crash_lines(pid, began, Path(log).with_suffix(".crash.ips")):
                    say(f"    {line}")
            crash = None
            # ADR 0014 D121
            if marker and not first_report(text, marker)[2]:
                for _, _, log, pid in runs:
                    found = crash_report(pid, began)
                    if found:
                        kept = Path(log).with_suffix(".crash.ips")
                        shutil.copyfile(found, kept)
                        say(f"    crash report: {kept}")
                        crash = kept.read_text(errors="replace")
                        break
            for line in test_report(text, marker, [log for _, _, log, _ in runs], budget, crash):
                say(line)
            if marker and os.environ.get("GITHUB_ACTIONS") == "true":
                say(annotation(check, text, marker, crash))
    say(f"==> {check}: {'passed' if ok else 'FAILED'} in {time.monotonic() - started:.0f} s")
    return ok


def parser():
    made = argparse.ArgumentParser(description=__doc__,
                                   formatter_class=argparse.RawDescriptionHelpFormatter)
    made.add_argument("checks", nargs="*", default=[])
    made.add_argument("--force", action="store_true")
    made.add_argument("--dry-run", action="store_true")
    made.add_argument("--skip", action="append", default=[], metavar="TARGET")
    made.add_argument("--only", action="append", default=[], metavar="TARGET")
    made.add_argument("--jobs", type=int)
    made.add_argument("--self-test", action="store_true")
    made.add_argument("--from-release", action="store_true")
    return made


def main():
    args = parser().parse_args()
    if args.self_test:
        problems = self_test()
        for problem in problems:
            say(problem)
        say(f"self-test: {'FAILED' if problems else 'passed'}")
        return 1 if problems else 0
    # ADR 0014 D128
    if not args.dry_run and not args.from_release:
        ci_only.gate("verify.py")
    # ADR 0014 D137
    os.environ.setdefault("AWAAZ_BUILD_BY", "verify.py")
    checks = args.checks or list(CHECKS)
    unknown = [check for check in checks if check not in CHECKS]
    if unknown:
        parser().error(f"the checks are {', '.join(CHECKS)}, not {', '.join(unknown)}")
    CACHE.mkdir(parents=True, exist_ok=True)
    lock = open(CACHE / "lock", "w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        say("==> waiting for the verify already running")
        fcntl.flock(lock, fcntl.LOCK_EX)
    # ADR 0014 D97
    developer = Path(run(["xcode-select", "-p"], check=True).stdout.strip())
    version = developer.parent / "version.plist"
    toolchain = str(developer) + (version.read_text() if version.exists() else "")
    # ADR 0014 D131
    toolchain += SYSTEM_VERSION.read_text() if SYSTEM_VERSION.exists() else ""
    root_tree = tree()
    targets = graph(root_tree)
    unknown = [name for name in [*args.skip, *args.only] if name not in targets]
    if unknown:
        say(f"error: --skip or --only names no target: {', '.join(unknown)}")
        return 2
    ok = all([verify(check, args, root_tree, targets, toolchain) for check in checks])
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
