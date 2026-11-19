#!/usr/bin/env -S python3 -I
"""Sets file times so a build folder restored from the CI cache recompiles only what changed.
A fresh checkout stamps every file with the clone's time, so the restored build would see
every source as changed and compile them all again. `manifest`, kept in the build folder and
cached with it, records each file's content hash and the time it was given. A file whose
content is the one recorded gets its recorded time back; any other file gets a new time,
above every time the manifest ever gave out whatever the clock says, so the build can only
take a file as unchanged when the build saw that very content under that very time. A time
made from the content alone would not do: two different contents can share one (2026-11-19
review), and the compiler checks times before content.

Usage: script/restore-mtimes.py <manifest>
"""
import json
import os
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SECOND = 1_000_000_000


def main():
    manifest = ROOT / sys.argv[1]
    stored = json.loads(manifest.read_text()) if manifest.exists() else {}
    recorded = stored.get("files", {})
    listing = subprocess.run(["git", "ls-files", "-s", "-z"], cwd=ROOT, check=True,
                             capture_output=True, text=True).stdout
    # The highest time any run of this cache gave out, kept even for files since deleted, so a
    # clock that repeats or runs behind can never hand out a time a build already saw.
    # Whole seconds, a second apart, in case a tool compares times to the second.
    highest = stored.get("highest", 0)
    now = max(-(-time.time_ns() // SECOND) * SECOND, highest + SECOND)
    given, kept = {}, 0
    for entry in listing.split("\0"):
        if not entry:
            continue
        meta, path = entry.split("\t", 1)
        mode, blob = meta.split()[:2]
        # Only regular files: a submodule or link has no content of its own to stamp.
        if not mode.startswith("100"):
            continue
        before = recorded.get(path)
        if before and before["blob"] == blob:
            when = before["ns"]
            kept += 1
        else:
            when = now
        os.utime(ROOT / path, ns=(when, when))
        given[path] = {"blob": blob, "ns": when}
    manifest.parent.mkdir(parents=True, exist_ok=True)
    manifest.write_text(json.dumps({"highest": max(highest, now), "files": given}))
    print(f"==> {kept} of {len(given)} files unchanged since the cached build")


if __name__ == "__main__":
    main()
