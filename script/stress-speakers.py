#!/usr/bin/env -S python3 -I
"""Throwaway: runs the speaker test bundle with the models again and again until a run ends badly.

Usage: script/stress-speakers.py <scratch> <minutes> <jobs> [--sanitize=address] [--scribble]
                                 [--env NAME=VALUE]...
"""

import concurrent.futures
import os
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import verify  # noqa: E402

scratch, minutes, jobs = sys.argv[1], float(sys.argv[2]), int(sys.argv[3])
rest = sys.argv[4:]
flags = [each for each in rest if each.startswith("--sanitize")]
scribble = "--scribble" in rest
extra = {"AWAAZ_SPEAKER_MODELS": os.environ["AWAAZ_SPEAKER_MODELS"]}
for index, each in enumerate(rest):
    if each == "--env":
        name, value = rest[index + 1].split("=", 1)
        extra[name] = value
filters = ["AwaazSpeakersTests"]
bundles = verify.Bundles(scratch, flags)
tag = os.environ.get("STRESS_TAG", "loop")
logs = Path("stress-logs")
logs.mkdir(exist_ok=True)
print(f"stress {tag}: {jobs} at once for {minutes} min, env {extra}, scribble {scribble}", flush=True)
# Every other process runs with the allocator's scribbling and guard pages, so a use after free
# or an overrun of a large buffer is likelier to fault where it happens.
scribbled = {"MallocScribble": "1", "MallocPreScribble": "1", "MallocGuardEdges": "1"}
deadline = time.monotonic() + minutes * 60
ran = 0
bad = 0
with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
    while time.monotonic() < deadline:
        started = time.time()
        rounds = []
        for slot in range(jobs):
            number = ran + slot + 1
            scribbling = scribble and slot % 2 == 1
            env = dict(extra, **(scribbled if scribbling else {}))
            log = logs / f"{tag}-{number}{'-scribbled' if scribbling else ''}.log"
            rounds.append((number, log, pool.submit(
                bundles.run, "AwaazSpeakersTests", filters, log, 600, env)))
        for number, log, future in rounds:
            status, seconds, pid = future.result()
            text = log.read_text(errors="replace")
            passed = "Suite SpeakerPassTests passed" in text
            print(f"round {number} ({log.name}): {verify.ended(status) if status is not None else 'hung'}"
                  f" in {seconds:.0f} s, pid {pid}, SpeakerPassTests "
                  f"{'passed' if passed else 'DID NOT PASS'}", flush=True)
            if status == 0 and passed:
                continue
            bad += 1
            if status is not None:
                print(f"    {verify.ending(status, text)}", flush=True)
            if verify.crash_signal(status):
                for line in verify.crash_lines(pid, started, log.with_suffix(".crash.ips")):
                    print(f"    {line}", flush=True)
            print(f"==> tail of {log}", flush=True)
            print("\n".join(text.splitlines()[-400:]), flush=True)
        ran += jobs
        if bad:
            break
print(f"stress {tag}: {ran} runs, {bad} ended badly", flush=True)
sys.exit(1 if bad else 0)
