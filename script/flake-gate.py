#!/usr/bin/env -S python3 -I
"""Runs the test suites a pull request adds or changes ten times under load, and fails on any
failure (ADR 0013 D392). A suite is a type named `...Tests` declared in a Swift file under
`Tests/` that the pull request adds or changes. The machine is kept busy with two processes per
core for every round, so a test that assumes how fast the machine is fails here, before it lands.

Usage: script/flake-gate.py BASE [--rounds N] [--dry-run]
"""
import argparse
import os
import re
import subprocess
import sys
import time

SUITE = re.compile(r"\b(?:struct|class|enum|actor)\s+(\w+Tests)\b")
SCRATCH = os.environ.get("AWAAZ_SCRATCH_PATH", ".build-verify")


def changed_suites(base):
    names = subprocess.run(
        ["git", "diff", "--name-only", "--diff-filter=AM", f"{base}...HEAD", "--", "Tests/"],
        capture_output=True, text=True, check=True).stdout.split()
    suites = set()
    for name in names:
        if name.endswith(".swift") and os.path.exists(name):
            with open(name, encoding="utf-8") as source:
                suites.update(SUITE.findall(source.read()))
    return sorted(suites)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("base")
    parser.add_argument("--rounds", type=int, default=10)
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    suites = changed_suites(args.base)
    if not suites:
        print("flake gate: the pull request adds or changes no test suite")
        return 0
    print(f"flake gate: {len(suites)} suites, {args.rounds} rounds: {', '.join(suites)}")
    if args.dry_run:
        return 0
    started = time.monotonic()
    subprocess.run(["swift", "build", "--build-tests", "--scratch-path", SCRATCH], check=True)
    built = time.monotonic()
    hogs = [subprocess.Popen(["yes"], stdout=subprocess.DEVNULL)
            for _ in range(2 * (os.cpu_count() or 1))]
    failed = []
    try:
        pattern = r"\b(" + "|".join(suites) + r")\b"
        for round in range(1, args.rounds + 1):
            result = subprocess.run(
                ["swift", "test", "--skip-build", "--scratch-path", SCRATCH, "--filter", pattern],
                capture_output=True, text=True)
            issues = [line for line in (result.stdout + result.stderr).splitlines()
                      if " recorded an issue" in line or ": error: -[" in line]
            print(f"round {round}: {'passed' if result.returncode == 0 else 'FAILED'}")
            if result.returncode != 0:
                failed.append(round)
                for line in issues[:40] or (result.stdout + result.stderr).splitlines()[-40:]:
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
