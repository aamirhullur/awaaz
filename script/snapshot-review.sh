#!/usr/bin/env bash
# ADR 0013 D311
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
  echo "usage: script/snapshot-review.sh [<base>] [<head>]"
  echo "Writes before, after and diff sheets for every snapshot that differs to .build/snapshot-review."
  echo "CI's record-snapshots job runs it on GitHub's runner after recording the references there, and uploads the sheets; script/snapshot-pull.sh <run-id> fetches them. Start one with: gh workflow run CI --ref <branch> -f record_snapshots=true"
  exit 0
fi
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
