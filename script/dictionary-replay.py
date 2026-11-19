#!/usr/bin/env -S python3 -I
"""Shows every stored take a change to the dictionary matcher or the rules would write
differently, before it ships. Each take's raw text goes through the dictionary and the rules
as a dictate take runs them (script/dictionary-replay/main.swift), and the output is compared
with a baseline saved from the code before the change. Text only, no audio and no recognizer:
4,262 takes replay in under a second, and a rebuild after a matcher change takes about 20 s on
one core; a fresh checkout builds the two modules in about 70 s (2026-11-18).
The screen a take saw is not stored, so a rule that reads screen words cannot be replayed. Every
learned replacement is replayed, while the app leaves out one the person changed back, which the
export does not say.

The takes are decrypted into a private folder outside the repo, ~/Library/Caches/awaaz-replay,
and the audio the export writes is deleted at once. `clean` deletes the folder.

Usage:
  script/dictionary-replay.py export [--app PATH]  takes and dictionary from the installed Awaaz
  script/dictionary-replay.py baseline             replays the code as it is, saved to compare with
  script/dictionary-replay.py                      replays and prints each take that changed
  script/dictionary-replay.py clean                deletes the decrypted takes
"""

import argparse
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DATA = Path.home() / "Library/Caches/awaaz-replay"


def export(app: Path) -> None:
    DATA.mkdir(mode=0o700, parents=True, exist_ok=True)
    # mkdir leaves the mode of a folder that already exists as it was.
    DATA.chmod(0o700)
    binary = app / "Contents/MacOS" / app.stem
    with tempfile.TemporaryDirectory(dir=DATA) as scratch:
        out = subprocess.run(
            [binary, "--export-takes", scratch], check=True, capture_output=True, text=True
        ).stdout.strip().splitlines()[-1]
        shutil.move(Path(out) / "takes.json", DATA / "takes.json")
    subprocess.run([binary, "--export-vocabulary", DATA / "vocabulary.json"], check=True)
    takes = json.loads((DATA / "takes.json").read_text())
    print(f"exported {len(takes)} takes and the dictionary into {DATA}")


def replay() -> dict[str, str]:
    if not (DATA / "takes.json").exists():
        sys.exit("no takes to replay: run `script/dictionary-replay.py export` first")
    # Only this product and the two modules it needs, at background priority, so the build
    # stays off the cores the person is using: `swift test` would build the whole package with
    # every dependency, whatever its filter (a fresh worktree took the machine for 6 minutes).
    subprocess.run(
        ["taskpolicy", "-b", "swift", "build", "-c", "release", "--product", "DictionaryReplay"],
        cwd=ROOT, check=True, stdout=subprocess.DEVNULL,
    )
    subprocess.run([ROOT / ".build/release/DictionaryReplay", DATA], check=True)
    lines = (DATA / "replay.jsonl").read_text().splitlines()
    return {line["id"]: line["text"] for line in map(json.loads, lines)}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("command", nargs="?", choices=["export", "baseline", "clean"])
    parser.add_argument("--app", type=Path, default=Path("/Applications/Awaaz.app"))
    args = parser.parse_args()
    if args.command == "export":
        export(args.app)
        return
    if args.command == "clean":
        shutil.rmtree(DATA, ignore_errors=True)
        print(f"deleted {DATA}")
        return
    now = replay()
    baseline_file = DATA / "baseline.jsonl"
    if args.command == "baseline":
        shutil.copy(DATA / "replay.jsonl", baseline_file)
        print(f"baseline saved: {len(now)} takes")
        return
    if not baseline_file.exists():
        sys.exit("no baseline: run `script/dictionary-replay.py baseline` on the code before the change")
    before = {l["id"]: l["text"] for l in map(json.loads, baseline_file.read_text().splitlines())}
    raw = {t["id"]: t.get("rawText") for t in json.loads((DATA / "takes.json").read_text())}
    changed = [i for i in now if i in before and before[i] != now[i]]
    for take in changed:
        print(f"\n{take}\n  heard : {raw.get(take)}\n  before: {before[take]}\n  now   : {now[take]}")
    print(f"\n{len(changed)} of {len(now)} takes write differently from the baseline")
    # A take exported after the baseline, or one the replay no longer reads, is no change.
    added, dropped = len(now.keys() - before.keys()), len(before.keys() - now.keys())
    if added or dropped:
        print(f"{added} takes are not in the baseline and {dropped} are no longer replayed:"
              " run `baseline` again after an export")


if __name__ == "__main__":
    main()
