#!/usr/bin/env -S python3 -I
"""Runs each suite of the slow bundles alone, for its true cost: together, tests that share the
main actor report the time they waited for it."""
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import verify  # noqa: E402

part, parts = int(sys.argv[1]), int(sys.argv[2])
bundles = verify.Bundles(".build-verify", [])
out = Path(".build-verify/profile")
out.mkdir(parents=True, exist_ok=True)
rows, work = [], []
for bundle in ["AwaazTests", "AwaazUITests", "AwaazRemoteTests", "AwaazParakeetTests",
               "AwaazAudioTests", "AwaazStoreTests"]:
    suites = sorted({test.rsplit("/", 1)[0] for test in bundles.tests(bundle)})
    work += [(bundle, suite) for suite in suites]
for bundle, suite in work[part::parts]:
    log = out / (re.sub(r"\W+", "_", suite) + ".log")
    status, seconds, _ = bundles.run(bundle, ["^" + re.escape(suite) + "/"], log, 600)
    rows.append({"bundle": bundle, "suite": suite, "status": status,
                 "seconds": round(seconds, 2)})
    print(f"{seconds:7.1f} {status} {suite}", flush=True)
(out / f"suites-{part}.json").write_text(json.dumps(rows))
