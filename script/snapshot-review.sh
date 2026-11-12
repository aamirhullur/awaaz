#!/usr/bin/env bash
# Writes one review sheet for every snapshot under Tests/AwaazUITests/__Snapshots__ that differs
# between two versions: before | after | diff, each at 3x with nearest neighbour sampling, the
# changed pixels' box outlined on all three. A new image shows after only. Snapshots are 1x and
# the comparison forgives 0.5% of pixels, so a 2 pt change passes the tests and is invisible at
# a normal size (2026-11-12: Done sat on the countdown bar); the sheets are what a reviewer looks
# at before the PR opens.
#
# Usage: script/snapshot-review.sh [<base ref>] [<head ref>]
#   base defaults to origin/main; with no head the working tree is the after side.
# Sheets go to .build/snapshot-review/, one path printed per sheet.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
BASE="${1:-origin/main}"
HEAD="${2:-}"
SNAPSHOTS="Tests/AwaazUITests/__Snapshots__"
OUT="$ROOT/.build/snapshot-review"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

git rev-parse --verify --quiet "$BASE^{commit}" >/dev/null || { echo "no such ref: $BASE" >&2; exit 64; }
if [ -n "$HEAD" ]; then
  git rev-parse --verify --quiet "$HEAD^{commit}" >/dev/null || { echo "no such ref: $HEAD" >&2; exit 64; }
fi

TOOL="$(script/sheet/build.sh)"
rm -rf "$OUT"
mkdir -p "$OUT"

# Changed and added PNGs, NUL separated; with no head, untracked new ones too.
changed() {
  if [ -n "$HEAD" ]; then
    git diff -z --name-only --diff-filter=AM "$BASE" "$HEAD" -- "$SNAPSHOTS"
  else
    git diff -z --name-only --diff-filter=AM "$BASE" -- "$SNAPSHOTS"
    git ls-files -z --others --exclude-standard -- "$SNAPSHOTS"
  fi
}

count=0
while IFS= read -r -d '' path; do
  case "$path" in *.png) ;; *) continue ;; esac
  name="$(basename "$path" .png)"
  after="$WORK/after.png"
  before="$WORK/before.png"
  if [ -n "$HEAD" ]; then
    git show "$HEAD:$path" >"$after"
  else
    cp "$path" "$after"
  fi
  sheet="$OUT/$name.png"
  if git cat-file -e "$BASE:$path" 2>/dev/null; then
    git show "$BASE:$path" >"$before"
    "$TOOL" review "$sheet" "$name" "$after" "$before"
  else
    "$TOOL" review "$sheet" "$name" "$after"
  fi
  echo "$sheet"
  count=$((count + 1))
done < <(changed)

if [ "$count" = 0 ]; then
  echo "no snapshot differs from $BASE${HEAD:+ at $HEAD}" >&2
fi
