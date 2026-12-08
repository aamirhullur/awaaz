#!/usr/bin/env -S python3 -I
"""Runs the test suites a pull request adds or changes ten times under load, and fails on any
failure (ADR 0013 D393). A suite is a type named `...Tests` declared or extended in a Swift file
under `Tests/` that the pull request adds or changes, leaving out the UI snapshots, whose
references match only the Mac that recorded them, and the end-to-end tests, which need the built
app. When the pull request changes a shared test file (anything in `Tests/AwaazTestSupport`, or a
changed test file that declares no suite: a fake, a rig, a fixture), every test target but the UI
snapshots runs three times instead. The machine is kept busy with two processes per core for
every round, so a test that assumes how fast the machine is fails here, before it lands. Every
round runs through `script/verify.py`, which caps how many tests run at once, stops a hung
bundle and prints each failure with its values (ADR 0013 D395).

Usage: script/flake-gate.py BASE [--rounds N] [--dry-run]
"""
import argparse
import os
import re
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import verify  # noqa: E402

SUITE = re.compile(r"\b(?:struct|class|enum|actor|extension)\s+(\w+Tests)\b")
TESTS = re.compile(r"@Test\b|@Suite\b|\bXCTestCase\b")
LEFT_OUT = ("Tests/AwaazUITests/", "Tests/AwaazE2ETests/")
SCRATCH = os.environ.get("AWAAZ_SCRATCH_PATH", ".build-verify")
# ADR 0013 D393
HOGS_PER_CORE = 2
LIMIT = {**os.environ, "AWAAZ_TESTS_LIMIT": "900"}


def changed_suites(base):
    names = subprocess.run(
        ["git", "diff", "--name-only", "--diff-filter=AMR", f"{base}...HEAD", "--", "Tests/"],
        capture_output=True, text=True, check=True).stdout.split()
    suites = set()
    targets = set()
    shared = []
    for name in names:
        if not name.endswith(".swift") or not os.path.exists(name) or name.startswith(LEFT_OUT):
            continue
        with open(name, encoding="utf-8") as source:
            text = source.read()
        found = SUITE.findall(text)
        suites.update(found)
        if found:
            targets.add(name.split("/")[1])
        if name.startswith("Tests/AwaazTestSupport/") or not TESTS.search(text):
            shared.append(name)
    return sorted(suites), sorted(targets), shared


def test_targets():
    return sorted(entry.name for entry in os.scandir("Tests")
                  if entry.is_dir() and entry.name.endswith("Tests"))


def loaded():
    return [subprocess.Popen(["yes"], stdout=subprocess.DEVNULL)
            for _ in range(HOGS_PER_CORE * (os.cpu_count() or 1))]


def build():
    subprocess.run(["swift", "build", "--build-tests", "--scratch-path", SCRATCH], check=True)


def rounds(count, arguments, what, built):
    started = time.monotonic()
    hogs = loaded()
    failed = []
    try:
        for round in range(1, count + 1):
            result = subprocess.run(["script/verify.py", "tests", "--force", *arguments],
                                    env=LIMIT)
            print(f"round {round}: {'passed' if result.returncode == 0 else 'FAILED'}")
            if result.returncode != 0:
                failed.append(round)
    finally:
        for hog in hogs:
            hog.kill()
    print(f"flake gate: build {built:.0f} s, {count} {what} rounds "
          f"{time.monotonic() - started:.0f} s")
    if failed:
        print(f"flake gate: FAILED in rounds {failed}; a test that fails under load is flaky")
        return 1
    print("flake gate: passed every round")
    return 0


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("base")
    parser.add_argument("--rounds", type=int, default=10)
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    suites, targets, shared = changed_suites(args.base)
    if shared:
        print(f"flake gate: shared test files changed ({', '.join(shared)}); every test target, "
              "3 rounds")
        if args.dry_run:
            return 0
        started = time.monotonic()
        build()
        return rounds(3, ["--skip", "AwaazUITests"], "whole", time.monotonic() - started)
    if not suites:
        print("flake gate: the pull request adds or changes no test suite")
        return 0
    print(f"flake gate: {len(suites)} suites in {', '.join(targets)}, {args.rounds} rounds: "
          f"{', '.join(suites)}")
    if args.dry_run:
        return 0
    skips = [flag for target in test_targets() if target not in targets
             for flag in ("--skip", target)]
    pattern = suite_filter(suites)
    started = time.monotonic()
    build()
    built = time.monotonic() - started
    listed = [test for target in targets for test in verify.Bundles(SCRATCH, []).tests(target)]
    unmatched = [suite for suite in suites
                 if not any(re.search(suite_filter([suite]), test) for test in listed)]
    if unmatched:
        print(f"flake gate: the filter matches no test of {', '.join(unmatched)}; a suite the "
              "gate cannot run would pass without running")
        return 1
    return rounds(args.rounds, ["--filter", pattern, *skips], "suite", built)


# ADR 0013 D393
def suite_filter(suites):
    return r"(^|[./])(" + "|".join(suites) + r")([./]|$)"


if __name__ == "__main__":
    sys.exit(main())
