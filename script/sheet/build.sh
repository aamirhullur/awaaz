#!/usr/bin/env bash
# Compiles the review sheet tool (Sheet.swift from the UI test harness, with main.swift here)
# into .build/sheet-tool/sheet when either source is newer than it, and prints its path.
# script/snapshot-review.sh and script/motion-strip.sh call it.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SOURCES=("$ROOT/Tests/AwaazUITests/Harness/Sheet.swift" "$ROOT/script/sheet/main.swift")
TOOL="$ROOT/.build/sheet-tool/sheet"

stale=0
[ -x "$TOOL" ] || stale=1
for source in "${SOURCES[@]}"; do
  [ "$source" -nt "$TOOL" ] && stale=1
done
if [ "$stale" = 1 ]; then
  mkdir -p "$(dirname "$TOOL")"
  xcrun swiftc -O -swift-version 6 -o "$TOOL" "${SOURCES[@]}" >&2
fi
echo "$TOOL"
