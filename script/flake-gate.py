#!/usr/bin/env -S python3 -I
"""Runs the test suites a pull request adds or changes ten times under load, and fails on any
failure (ADR 0013 D393). A suite is a type named `...Tests` declared or extended in a Swift file under
`Tests/` that the pull request adds or changes, leaving out the UI snapshots, whose references
match only the Mac that recorded them, and the end-to-end tests, which need the built app. When the pull request changes a shared test file
(anything in `Tests/AwaazTestSupport`, or a changed test file that declares no suite: a fake, a
rig, a fixture), every test target but the UI snapshots runs three times instead. The machine is
kept busy with one process per core for every round, the load main passes ten times out of ten,
so a test that assumes how fast the machine is fails here, before it lands.

A round passes only once it ran tests and every suite asked for reported a result (ADR 0014
D95): `swift test` exits 0 when its filter matches nothing.

Usage: script/flake-gate.py BASE [--rounds N] [--dry-run]
       script/flake-gate.py --self-test
"""
import argparse
import os
import re
import signal
import subprocess
import sys
import time

SUITE = re.compile(r"\b(?:struct|class|enum|actor|extension)\s+(\w+Tests)\b")
TESTS = re.compile(r"@Test\b|@Suite\b|\bXCTestCase\b")
LEFT_OUT = ("Tests/AwaazUITests/", "Tests/AwaazE2ETests/")
SCRATCH = os.environ.get("AWAAZ_SCRATCH_PATH", ".build-verify")
ROUND_LIMIT = 15 * 60


def changed_suites(base):
    names = subprocess.run(
        ["git", "diff", "--name-only", "--diff-filter=AMR", f"{base}...HEAD", "--", "Tests/"],
        capture_output=True, text=True, check=True).stdout.split()
    suites = set()
    shared = []
    for name in names:
        if not name.endswith(".swift") or not os.path.exists(name) or name.startswith(LEFT_OUT):
            continue
        with open(name, encoding="utf-8") as source:
            text = source.read()
        suites.update(SUITE.findall(text))
        if name.startswith("Tests/AwaazTestSupport/") or not TESTS.search(text):
            shared.append(name)
    return sorted(suites), shared


# ADR 0013 D393
HOGS_PER_CORE = 1


def suite_filter(suites):
    """The `swift test` filter for these suites. Swift Testing matches it against each test's
    id, as in AwaazTests.LinesFollowTests/aNudgeWithinTheSlackKeepsFollowing(); a `\\b` in it
    matched nothing there, so every round ran no test and passed."""
    return "|".join(re.escape(suite) for suite in suites)


# ADR 0014 D95
def unrun(output, suites):
    """What a round that exited 0 left unrun: nothing ran, or a suite asked for reported no
    result. None when every suite ran."""
    if not any(int(count) > 0 for count in re.findall(r"Test run with (\d+) tests? ", output)):
        return "no test ran: the filter matched none"
    missing = [suite for suite in suites
               if not re.search(rf"Suite {re.escape(suite)} (?:passed|failed)", output)]
    return f"no result for {', '.join(missing)}" if missing else None


def self_test():
    problems = []
    pattern = suite_filter(["LinesFollowTests", "ModalLoopTests"])
    for test, wanted in [("AwaazTests.LinesFollowTests/aNudgeWithinTheSlackKeepsFollowing()", True),
                         ("AwaazTests.ModalLoopTests/everyNestedLoopIsReviewed()", True),
                         ("AwaazTests.CodeRulesTests/noLibraryPrints()", False)]:
        if bool(re.search(pattern, test)) != wanted:
            problems.append(f"the filter {pattern} {'misses' if wanted else 'matches'} {test}")
    if "\\b" in pattern:
        problems.append(f"the filter {pattern} has a word boundary")
    both = ("\u25c7 Suite LinesFollowTests started.\n\u2714 Suite LinesFollowTests passed after 0.1 s.\n"
            "\u2714 Suite ModalLoopTests passed after 6 s.\n"
            "\u2714 Test run with 51 tests in 2 suites passed after 6 seconds.\n")
    for label, output, wanted in [
        ("both suites ran", both, None),
        ("the filter matched nothing",
         "warning: No matching test cases were run\n", "no test ran: the filter matched none"),
        ("zero tests", "\u2714 Test run with 0 tests in 0 suites passed after 0.001 seconds.\n",
         "no test ran: the filter matched none"),
        ("one suite missing", both.replace("ModalLoopTests passed", "OtherTests passed"),
         "no result for ModalLoopTests"),
    ]:
        shown = unrun(output, ["LinesFollowTests", "ModalLoopTests"])
        if shown != wanted:
            problems.append(f"{label}: {shown!r}, not {wanted!r}")
    for problem in problems:
        print(f"self-test: {problem}")
    print("self-test: passed" if not problems else "self-test: FAILED")
    return 1 if problems else 0


def loaded():
    return [subprocess.Popen(["yes"], stdout=subprocess.DEVNULL)
            for _ in range(HOGS_PER_CORE * (os.cpu_count() or 1))]


def run_round(command):
    """Runs one round with a time limit, so a test that hangs under load fails its round with
    what it printed instead of being cut off silently by the job's own limit."""
    process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                               text=True, start_new_session=True)
    try:
        output, _ = process.communicate(timeout=ROUND_LIMIT)
        return process.returncode, output, False
    except subprocess.TimeoutExpired:
        os.killpg(process.pid, signal.SIGKILL)
        output, _ = process.communicate()
        return 1, output, True


def issues(output):
    """Each issue line with the indented lines under it, which hold the values and messages."""
    found = []
    taking = False
    for line in output.splitlines():
        if " recorded an issue" in line or ": error: -[" in line:
            found.append(line)
            taking = True
        elif taking and line[:1].isspace():
            found.append(line)
        else:
            taking = False
    return found


def whole(rounds, dry_run):
    if dry_run:
        return 0
    started = time.monotonic()
    subprocess.run(["swift", "build", "--build-tests", "--scratch-path", SCRATCH], check=True)
    built = time.monotonic()
    hogs = loaded()
    failed = []
    try:
        for round in range(1, rounds + 1):
            result = subprocess.run(
                ["script/verify.py", "tests", "--force", "--skip", "AwaazUITests"],
                env={**os.environ, "AWAAZ_TESTS_LIMIT": "900"})
            print(f"round {round}: {'passed' if result.returncode == 0 else 'FAILED'}")
            if result.returncode != 0:
                failed.append(round)
    finally:
        for hog in hogs:
            hog.kill()
    print(f"flake gate: build {built - started:.0f} s, {rounds} whole rounds "
          f"{time.monotonic() - built:.0f} s")
    if failed:
        print(f"flake gate: FAILED in rounds {failed}; a test that fails under load is flaky")
        return 1
    print("flake gate: passed every round")
    return 0


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("base", nargs="?")
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--rounds", type=int, default=10)
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    if not args.base:
        parser.error("BASE is needed unless --self-test")
    suites, shared = changed_suites(args.base)
    if shared:
        print(f"flake gate: shared test files changed ({', '.join(shared)}); every test target, "
              "3 rounds")
        return whole(3, args.dry_run)
    if not suites:
        print("flake gate: the pull request adds or changes no test suite")
        return 0
    print(f"flake gate: {len(suites)} suites, {args.rounds} rounds: {', '.join(suites)}")
    if args.dry_run:
        return 0
    started = time.monotonic()
    subprocess.run(["swift", "build", "--build-tests", "--scratch-path", SCRATCH], check=True)
    built = time.monotonic()
    hogs = loaded()
    failed = []
    try:
        pattern = suite_filter(suites)
        for round in range(1, args.rounds + 1):
            code, output, hung = run_round(
                ["swift", "test", "--skip-build", "--scratch-path", SCRATCH, "--filter", pattern])
            short = unrun(output, suites) if code == 0 else None
            if short:
                code = 1
            print(f"round {round}: {'passed' if code == 0 else 'FAILED'}"
                  f"{f' (still running after {ROUND_LIMIT} s, stopped)' if hung else ''}")
            if code != 0:
                failed.append(round)
                if short:
                    print(f"    {short}")
                for line in (issues(output) or output.splitlines()[-40:])[:120]:
                    print(f"    {line[:300]}")
    finally:
        for hog in hogs:
            hog.kill()
    done = time.monotonic()
    print(f"flake gate: build {built - started:.0f} s, {args.rounds} rounds {done - built:.0f} s")
    if failed:
        print(f"flake gate: FAILED in rounds {failed}; a test that fails under load is flaky")
        return 1
    print("flake gate: passed every round")
    return 0


if __name__ == "__main__":
    sys.exit(main())
