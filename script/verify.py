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
cost minutes and can find no race.

Usage: script/verify.py [tests] [thread] [address] [--background] [--jobs N] [--force] [--dry-run]
                        [--skip TARGET]
  (all three checks when none is named)
  --background  runs at background priority, one at a time, and waits for nothing; for the
                post-commit hook.
  --force       runs every target, cached or not.
  --dry-run     says which targets would run, and runs nothing.
  --skip T      leaves the test target T out; CI skips AwaazUITests, whose references match
                only the Mac that recorded them.
"""

import argparse
import concurrent.futures
import fcntl
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "script"))
import bounded  # noqa: E402
CACHE = Path.home() / "Library/Caches/awaaz-verify"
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
UI_SHARDS = 4
# ADR 0014 D86
TIME_LIMITS = {"tests": 5 * 60, "thread": 15 * 60, "address": 15 * 60}
# ADR 0014 D87
MARKERS = {"thread": "WARNING: ThreadSanitizer", "address": "ERROR: AddressSanitizer"}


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


def remember(check, digest, seconds):
    (CACHE / check).mkdir(parents=True, exist_ok=True)
    (CACHE / check / digest).write_text(json.dumps({"seconds": seconds, "at": time.time()}))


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
        frameworks = self.executable(name).parent.parent / "Frameworks"
        runtimes = sorted(frameworks.glob("libclang_rt.*_osx_dynamic.dylib"))
        if runtimes:
            env["DYLD_INSERT_LIBRARIES"] = ":".join(str(runtime) for runtime in runtimes)
        return env

    def run(self, name, filters, log, limit):
        """The bundle's exit status and seconds; a status of None when it ran past `limit`
        seconds and was stopped."""
        started = time.monotonic()
        with open(log, "w") as output:
            process = subprocess.Popen(self.command(name, filters), env=self.environment(name),
                                       cwd=ROOT, stdout=output, stderr=subprocess.STDOUT)
            try:
                status = process.wait(timeout=limit)
            except subprocess.TimeoutExpired:
                pids = tree_of(process.pid)
                try:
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
                return None, time.monotonic() - started
        return status, time.monotonic() - started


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


def shards(tests, count):
    """The UI suite's tests dealt into `count` filters, one regex per test, by suite so a
    suite's setup is shared, the largest suites first onto the emptiest shard."""
    suites = {}
    for test in tests:
        suites.setdefault(test.rsplit("/", 1)[0], []).append(test)
    groups = [[] for _ in range(count)]
    share = max(1, len(tests) // count)
    pieces = []
    for suite, members in suites.items():
        pieces += [[member] for member in members] if len(members) > share else [members]
    for piece in sorted(pieces, key=len, reverse=True):
        min(groups, key=len).extend(piece)
    # ADR 0014 D93
    return [["^" + re.escape(test) for test in group] for group in groups if group]


def verify(check, args, root_tree, targets, toolchain):
    config = CHECKS[check]
    tests = sorted(name for name, target in targets.items()
                   if target["type"] == "test" and name not in SKIPPED[check]
                   and name not in args.skip)
    digests = {name: key(check, name, root_tree, targets, toolchain) for name in tests}
    pending = [name for name in tests if args.force or not passed(check, digests[name])]
    if not pending:
        say(f"==> {check}: every target passed before on this code, nothing to run")
        return True
    say(f"==> {check}: {len(pending)} of {len(tests)} targets changed: {', '.join(pending)}")
    if args.dry_run:
        return True
    started = time.monotonic()
    # ADR 0014 D112
    build = bounded.run(["swift", "build", "--build-tests", "--scratch-path", config["scratch"],
                         *config["flags"]], bounded.limit(), cwd=ROOT, text=True,
                        stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if build.returncode == bounded.TIMED_OUT:
        say(f"error: the {check} build ran past {bounded.limit()} s and was stopped"
            " (AWAAZ_HEAVY_TIMEOUT)")
        return False
    if build.returncode != 0:
        say(build.stdout[-4000:] + build.stderr[-4000:])
        say(f"error: the {check} build failed")
        return False
    say(f"    built in {time.monotonic() - started:.0f} s")
    bundles = Bundles(config["scratch"], config["flags"])
    logs = ROOT / config["scratch"] / "verify-logs"
    logs.mkdir(parents=True, exist_ok=True)
    jobs = []
    for name in pending:
        if name == "AwaazUITests":
            for index, filters in enumerate(shards(bundles.tests(name), UI_SHARDS)):
                jobs.append((name, filters, logs / f"{name}-{index}.log"))
        else:
            jobs.append((name, [], logs / f"{name}.log"))
    results = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        futures = {pool.submit(bundles.run, name, filters, log, TIME_LIMITS[check]): (name, log)
                   for name, filters, log in jobs}
        for future in concurrent.futures.as_completed(futures):
            name, log = futures[future]
            status, seconds = future.result()
            results.setdefault(name, []).append((status, seconds, log))
    ok = True
    for name in pending:
        runs = results[name]
        seconds = max(seconds for _, seconds, _ in runs)
        text = "".join(Path(log).read_text(errors="replace") for _, _, log in runs)
        reports = text.count(MARKERS[check]) if check in MARKERS else 0
        hung = [log for status, _, log in runs if status is None]
        failed = [status for status, _, _ in runs if status != 0 and status is not None]
        # ADR 0014 D94
        crashed = [status for status in failed if status < 0]
        # ADR 0014 D95
        ran = all("Test run with" in Path(log).read_text(errors="replace") for _, _, log in runs)
        good = not hung and ran and not failed and reports == 0
        if good:
            remember(check, digests[name], seconds)
            say(f"    pass {name} in {seconds:.0f} s")
        else:
            forget(check, digests[name])
            ok = False
            stuck = [test for log in hung
                     for test in unfinished(Path(log).read_text(errors="replace"))]
            what = (f"hung past {TIME_LIMITS[check]} s and was stopped, still in: "
                    f"{', '.join(stuck) or 'no test, before or after the run'}" if hung
                    else f"{reports} sanitizer reports" if reports
                    else f"the tests crashed (signal {-crashed[0]})" if crashed
                    else f"tests failed: {', '.join(failures(text)) or 'none named'}" if ran
                    else "the tests did not run")
            say(f"    FAIL {name}: {what}; logs: {', '.join(str(log) for _, _, log in runs)}")
            first = MARKERS.get(check) if reports else None
            lines = text.splitlines()
            for line in lines:
                if (first and first in line) or (not first and "recorded an issue" in line):
                    say("        " + line[:300])
                    break
            else:
                say("        " + (lines[0][:300] if lines else "no output"))
    say(f"==> {check}: {'passed' if ok else 'FAILED'} in {time.monotonic() - started:.0f} s")
    return ok


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("checks", nargs="*", default=[])
    parser.add_argument("--background", action="store_true")
    parser.add_argument("--force", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--skip", action="append", default=[], metavar="TARGET")
    parser.add_argument("--jobs", type=int, default=max(2, (os.cpu_count() or 4) // 2))
    args = parser.parse_args()
    checks = args.checks or list(CHECKS)
    unknown = [check for check in checks if check not in CHECKS]
    if unknown:
        parser.error(f"the checks are {', '.join(CHECKS)}, not {', '.join(unknown)}")
    CACHE.mkdir(parents=True, exist_ok=True)
    lock = open(CACHE / "lock", "w")
    if args.background:
        # ADR 0014 D96
        subprocess.run(["taskpolicy", "-b", "-p", str(os.getpid())], check=False)
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            say("another verify is running; it will cover this code or the next commit will")
            return 0
    else:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            say("==> waiting for the verify already running")
            fcntl.flock(lock, fcntl.LOCK_EX)
    # ADR 0014 D97
    developer = Path(run(["xcode-select", "-p"], check=True).stdout.strip())
    version = developer.parent / "version.plist"
    toolchain = str(developer) + (version.read_text() if version.exists() else "")
    root_tree = tree()
    targets = graph(root_tree)
    unknown = [name for name in args.skip if name not in targets]
    if unknown:
        say(f"error: --skip names no target: {', '.join(unknown)}")
        return 2
    ok = all([verify(check, args, root_tree, targets, toolchain) for check in checks])
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
