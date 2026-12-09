#!/usr/bin/env -S python3 -I
"""Runs AwaazUITests round after round on one machine, the way script/verify.py runs it (the
text reader's warm-up, then the shards at verify.py's width and job count), with
AWAAZ_SNAPSHOT_CAPTURE set, so each snapshot test writes its render instead of comparing it
with a reference. Unlike verify.py it runs the shards even when the warm-up read nothing, so
a round says what every test does. A round passes only when every listed test ended, passed
or skipped, and at least one test was listed; a shard that crashed is named by the test it was
running, what it printed as it died and how many of its tests never ran. It builds nothing:
build the tests first.

Usage: script/ui-rounds.py ROUNDS OUT
  ROUNDS  how many rounds to run, one after another
  OUT     where each round's logs, captures and motion strips go, and summary.md
"""

import concurrent.futures
import hashlib
import json
import os
import re
import shutil
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "script"))
import verify  # noqa: E402

# ADR 0013 D413
TARGET = "AwaazUITests"
CAPTURE_KEY = "AWAAZ_SNAPSHOT_CAPTURE"
READER = re.compile(r"e5rt|nilError|create_precompiled_compute_operation")
ENDED = re.compile(
    r"^\S+ Test (?!run with |case )(.+?)(?: with \d+ test cases?)?"
    r" (?:(passed|failed) after |(skipped)\b)", re.MULTILINE)
SKIPPED = re.compile(r'^\S+ Test (.+?) skipped(?:: "(.*)")?', re.MULTILINE)
ABORT = re.compile(r"Terminating app due to|Fatal error:|libc\+\+abi: terminating")
SHOWN = 300


def first_issue(lines):
    """The first issue line of a test and the detail lines under it that say what failed."""
    head = lines[0].split(" recorded an issue ", 1)[-1]
    details = []
    for line in lines[1:]:
        if " recorded an issue " in line or len(details) == 3:
            break
        details.append(line.strip())
    return " | ".join([head, *details])[:SHOWN]


def abort_message(text):
    """What a test process printed as it died: an uncaught exception and its reason, a Swift
    fatal error or a C++ terminate, with the lines its message runs on to; or None."""
    lines = text.splitlines()
    for index, line in enumerate(lines):
        if ABORT.search(line):
            taken = [line.strip()]
            for more in lines[index + 1:index + 4]:
                if more.startswith(("*** First throw", "(")):
                    break
                taken.append(more.strip())
            return " ".join(taken)[:SHOWN]
    return None


def shard_ending(status, text, pid, since, folder, log):
    """How a shard that did not exit 0 ended: what verify.py would say of it, which names the
    tests it was running, what it printed as it died, and for a crash signal the crash report
    macOS wrote, copied beside its log."""
    if status is None:
        running = verify.unfinished(text)
        return {"why": f"stopped past its limit, running {', '.join(running) or 'no test'}",
                "abort": None, "crash": []}
    return {
        "why": verify.ending(status, text) or f"tests failed and it exited {verify.ended(status)}",
        "abort": abort_message(text),
        "crash": (verify.crash_lines(pid, since, str(folder / f"{log.stem}.crash.ips"))
                  if verify.crash_signal(status) else []),
    }


def one_round(bundles, groups, folder, limit, jobs):
    folder.mkdir(parents=True, exist_ok=True)
    since = time.time()
    captures = folder / "captures"
    strips = ROOT / ".build/motion-strip"
    shutil.rmtree(strips, ignore_errors=True)
    began = time.monotonic()
    unwarmed = verify.warm_text_reader(bundles, folder, limit)
    warm_logs = "\n".join(log.read_text(errors="replace")
                          for log in sorted(folder.glob(f"{TARGET}-warm-*.log")))
    if unwarmed is not None:
        warm_up, warm = "read nothing", unwarmed
    elif verify.WARMED in warm_logs:
        warm_up, warm = "read", "read a line"
    else:
        # ADR 0013 D414
        warm_up = "skipped"
        warm = f"skipped, as every test that reads text does: {verify.NO_READER}"
    warm_seconds = time.monotonic() - began
    extra = {CAPTURE_KEY: str(captures.resolve())}
    logs = [folder / f"{TARGET}-{index}.log" for index in range(len(groups))]
    with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
        futures = [pool.submit(bundles.run, TARGET, filters, log, limit, extra)
                   for filters, log in zip(groups, logs)]
        runs = [future.result() for future in futures]
    seconds = time.monotonic() - began
    if strips.exists():
        shutil.copytree(strips, folder / "motion-strip")
    texts = [log.read_text(errors="replace") for log in logs]
    shards = []
    for (status, spent, pid), log, filters, shard_text in zip(runs, logs, groups, texts):
        ended = len(ENDED.findall(shard_text))
        shard = {"status": status, "seconds": round(spent, 1), "log": log.name,
                 "listed": len(filters), "never_ran": max(0, len(filters) - ended)}
        if status != 0:
            shard.update(shard_ending(status, shard_text, pid, since, folder, log))
        shards.append(shard)
    text = "\n".join(texts)
    warm_text = warm_logs
    outcomes = [done or skipped for _, done, skipped in ENDED.findall(text)]
    listed = sum(shard["listed"] for shard in shards)
    passed = outcomes.count("passed")
    skipped = outcomes.count("skipped")
    issues = dict(verify.test_issues(text))
    failed = verify.failures(text)
    reader = []
    for line in (warm_text + "\n" + text).splitlines():
        if READER.search(line) and line.strip()[:SHOWN] not in reader:
            reader.append(line.strip()[:SHOWN])
    return {
        "warm_up": warm_up,
        "warm": warm,
        "warm_seconds": round(warm_seconds, 1),
        "seconds": round(seconds, 1),
        "shards": shards,
        "listed": listed,
        "passed": passed,
        "failed": failed,
        "skipped": skipped,
        "skipped_names": sorted({f"{name}: {why or 'no reason given'}"[:SHOWN]
                                 for name, why in SKIPPED.findall(text)}),
        "never_ran": sum(shard["never_ran"] for shard in shards),
        "crashed": sum(1 for shard in shards if shard["status"] is None or shard["status"] < 0),
        "issues": {name: first_issue(issues[name]) for name in failed if name in issues},
        "reader": reader,
        "captures": len(list(captures.rglob("*.png"))) if captures.exists() else 0,
        "ok": unwarmed is None and not failed and listed > 0 and passed + skipped == listed
              and all(shard["status"] == 0 for shard in shards),
    }


def stability(out, count):
    """How many captures came out byte for byte the same in every round."""
    digests = {}
    for number in range(1, count + 1):
        captures = out / f"round-{number}" / "captures"
        for png in sorted(captures.rglob("*.png")) if captures.exists() else []:
            name = str(png.relative_to(captures))
            digests.setdefault(name, []).append(hashlib.sha256(png.read_bytes()).hexdigest())
    complete = {name: found for name, found in digests.items() if len(found) == count}
    same = sorted(name for name, found in complete.items() if len(set(found)) == 1)
    varied = sorted(name for name, found in complete.items() if len(set(found)) > 1)
    partial = sorted(name for name, found in digests.items() if len(found) != count)
    return {"same": len(same), "varied": varied, "partial": partial}


def summary(rounds, stable, limit):
    lines = ["| Round | Result | Warm-up | Listed | Passed | Failed | Skipped | Never ran | "
             "Crashed shards | Captures | Round s | Slowest shard s | Text reader lines |",
             "| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |"]
    for number, found in enumerate(rounds, 1):
        slowest = max((shard["seconds"] for shard in found["shards"]), default=0)
        lines.append(
            f"| {number} | {'pass' if found['ok'] else 'FAIL'} | "
            f"{found['warm_up']} ({found['warm_seconds']} s) | "
            f"{found['listed']} | {found['passed']} | {len(found['failed'])} | "
            f"{found['skipped']} | {found['never_ran']} | {found['crashed']} | "
            f"{found['captures']} | {found['seconds']} | {slowest} | {len(found['reader'])} |")
    lines.append("")
    lines.append(f"Each shard's limit was {limit} s; CI's own limit for a test bundle is 300 s.")
    lines.append("")
    for number, found in enumerate(rounds, 1):
        lines.append(f"Round {number}:")
        if found["warm_up"] == "read nothing":
            lines.append(f"- warm-up, where verify.py would stop and this script goes on: "
                         f"{found['warm']}")
        if found["listed"] == 0:
            lines.append("- no test was listed, so the round ran nothing")
        for shard in found["shards"]:
            if shard["status"] != 0:
                lines.append(f"- shard {shard['log']} after {shard['seconds']} s: {shard['why']}; "
                             f"{shard['never_ran']} of its {shard['listed']} tests "
                             f"never ran")
                if shard["abort"]:
                    lines.append(f"  - it printed: {shard['abort']}")
                lines.extend(f"  - {line.strip()}" for line in shard["crash"])
        for name in found["failed"]:
            lines.append(f"- failed `{name}`: {found['issues'].get(name, 'no issue line')}")
        for line in found["reader"]:
            lines.append(f"- text reader: {line}")
        if found["warm_up"] == "skipped":
            lines.append(f"- warm-up: {found['warm']}")
        for name in found["skipped_names"]:
            lines.append(f"- skipped `{name}`")
        lines.append("")
    lines.append(f"Captures the same byte for byte in every round: {stable['same']}; "
                 f"different between rounds: {len(stable['varied'])}; "
                 f"missing from some round: {len(stable['partial'])}.")
    for name in stable["varied"]:
        lines.append(f"- varied: {name}")
    for name in stable["partial"]:
        lines.append(f"- missing from some round: {name}")
    return "\n".join(lines) + "\n"


def main():
    if len(sys.argv) != 3 or not sys.argv[1].isdigit() or int(sys.argv[1]) < 1:
        print(__doc__)
        return 2
    count, out = int(sys.argv[1]), Path(sys.argv[2])
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir(parents=True)
    limit = verify.TIME_LIMITS["tests"]
    jobs = max(2, (os.cpu_count() or 4) // 2)
    bundles = verify.Bundles(verify.CHECKS["tests"]["scratch"], verify.CHECKS["tests"]["flags"])
    groups = verify.shards(bundles.tests(TARGET), verify.UI_SHARDS)
    print(f"{len(groups)} shards, {jobs} at a time, {limit} s each, {count} rounds", flush=True)
    rounds = []
    for number in range(1, count + 1):
        print(f"== round {number}", flush=True)
        found = one_round(bundles, groups, out / f"round-{number}", limit, jobs)
        rounds.append(found)
        print(json.dumps({key: found[key] for key in
                          ("ok", "warm", "seconds", "listed", "passed", "failed", "skipped",
                           "never_ran", "crashed", "captures")}),
              flush=True)
    stable = stability(out, count)
    text = summary(rounds, stable, limit)
    (out / "summary.md").write_text(text)
    (out / "summary.json").write_text(json.dumps({"rounds": rounds, "stability": stable},
                                                 indent=2))
    print(text)
    step = os.environ.get("GITHUB_STEP_SUMMARY")
    if step:
        with open(step, "a") as handle:
            handle.write(text)
    return 0 if all(found["ok"] for found in rounds) else 1


if __name__ == "__main__":
    sys.exit(main())
