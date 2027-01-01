#!/usr/bin/env bash
# Times the Swift and the Blood code on the same GitHub Mac, one after the other, and compares what they print.
#   blood/scripts/ci-bench.sh OUT_FOLDER [MODEL_FOLDER]
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "ci-bench.sh runs on GitHub's runners only" >&2; exit 2; }
mkdir -p "$1"
out="$(cd "$1" && pwd)"
models="${2:-}"
work="$(mktemp -d)"
cd "$here"

seconds() { python3 -I -c 'import time; print(time.time())'; }
{
  sw_vers
  sysctl -n machdep.cpu.brand_string hw.ncpu hw.memsize
  xcrun swift --version 2>&1 | head -1
  blood --version
} > "$out/machine.txt"

began="$(seconds)"
swift build -c release --package-path swift-bench --scratch-path "$work/swift" 2>&1 | tail -20
swift_built="$(seconds)"
swift="$(swift build -c release --package-path swift-bench --scratch-path "$work/swift" --show-bin-path)/bench"
blood_began="$(seconds)"
for program in cli store.bench speakers.bench bench transcribe; do
  blood build "awaaz.$program.main" --opt 3 -o "$work/$program"
done
blood_built="$(seconds)"
python3 -I -c 'import sys; a = list(map(float, sys.argv[1:])); print(f"swift bench build {a[1]-a[0]:.1f} s\nblood programs build {a[3]-a[2]:.1f} s")' \
  "$began" "$swift_built" "$blood_began" "$blood_built" > "$out/build.txt"
stat -f '%z %N' "$swift" "$work"/{cli,store.bench,speakers.bench,bench,transcribe} | sed "s|$work/||" >> "$out/build.txt"

# Each pair runs in turn, three rounds, so a slow minute on the runner falls on both.
"$swift" shape cases/shaping.jsonl > "$out/shape-swift.jsonl"
"$work/cli" cases/shaping.jsonl > "$out/shape-blood.jsonl"
for round in 1 2 3; do
  for side in swift blood; do
    echo "== round $round" | tee -a "$out/shape-$side.txt" "$out/linkage-$side.txt" "$out/mel-$side.txt" > /dev/null
  done
  /usr/bin/time -l "$swift" shape-time cases/shaping.jsonl 20 >> "$out/shape-swift.txt" 2>&1
  /usr/bin/time -l "$work/cli" --repeat 20 cases/shaping.jsonl >> "$out/shape-blood.txt" 2>&1
  /usr/bin/time -l "$swift" linkage 1800 5 >> "$out/linkage-swift.txt" 2>&1
  /usr/bin/time -l "$work/speakers.bench" 1800 5 >> "$out/linkage-blood.txt" 2>&1
  /usr/bin/time -l "$swift" mel 15 >> "$out/mel-swift.txt" 2>&1
  /usr/bin/time -l "$work/bench" 15 >> "$out/mel-blood.txt" 2>&1
  /usr/bin/time -l "$swift" store 10000 "$work/store-swift-$round" >> "$out/store-swift.txt" 2>&1
  /usr/bin/time -l "$work/store.bench" cipher 10000 "$work/store-blood-$round" >> "$out/store-blood.txt" 2>&1
done
# Each reads the store the other made, which only works when both keep the same encrypted format.
"$swift" store 10000 "$work/store-blood-1" > "$out/swift-reads-blood.txt" 2>&1 || echo "failed" >> "$out/swift-reads-blood.txt"
"$work/store.bench" cipher 10000 "$work/store-swift-1" > "$out/blood-reads-swift.txt" 2>&1 || echo "failed" >> "$out/blood-reads-swift.txt"

if [ -n "$models" ]; then
  # Two lengths of the system voice reading made-up text.
  say -v Samantha -o "$work/short.wav" --data-format=LEI16@16000 \
    "Hi Sam, thanks for the notes. The release moves to Thursday, so please check the budget and send me the list before noon."
  say -v Samantha -o "$work/long.wav" --data-format=LEI16@16000 "$(python3 -I -c '
import json
lines = open("cases/shaping.jsonl", encoding="utf-8").read().splitlines()
print(" ".join(json.loads(line)["text"] for line in lines[:12]))')"
  for clip in short long; do
    for round in 1 2 3; do
      "$swift" transcribe "$models" "$work/$clip.wav" 5 >> "$out/transcribe-$clip-swift.jsonl" 2>> "$out/transcribe-errors.txt" || echo '{"failed":true}' >> "$out/transcribe-$clip-swift.jsonl"
      "$work/transcribe" "$models" "$work/$clip.wav" 5 >> "$out/transcribe-$clip-blood.jsonl" 2>> "$out/transcribe-errors.txt" || echo '{"failed":true}' >> "$out/transcribe-$clip-blood.jsonl"
    done
  done
fi
if cmp "$out/shape-swift.jsonl" "$out/shape-blood.jsonl"; then echo "shaping: all lines the same"; else
  python3 -I - "$out" <<'P'
import sys
a, b = ([line for line in open(f"{sys.argv[1]}/shape-{side}.jsonl", encoding="utf-8")] for side in ("swift", "blood"))
print(f"shaping: {sum(x != y for x, y in zip(a, b))} of {len(a)} lines differ")
P
fi | tee "$out/same.txt"
