#!/usr/bin/env bash
# ADR 0013 D425
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ "$#" -ne 1 ] || [ "$1" = "-h" ] || [ "$1" = "--help" ]; then
  echo "usage: script/snapshot-pull.sh <run-id>"
  echo "Replaces Tests/AwaazUITests/__Snapshots__ with the references a CI record-snapshots run recorded,"
  echo "and copies its review sheets into .build/snapshot-review, one path printed per sheet. The run must"
  echo "have recorded this checkout's HEAD. Start one with: gh workflow run CI --ref <branch> -f record_snapshots=true"
  [ "$#" -eq 1 ] && exit 0
  exit 64
fi
RUN="$1"
case "$RUN" in *[!0-9]*) echo "not a run id: $RUN" >&2; exit 64 ;; esac
cd "$ROOT"

SNAPSHOTS="Tests/AwaazUITests/__Snapshots__"
OUT="$ROOT/.build/snapshot-review"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

read -r recorded conclusion sha < <(gh run view "$RUN" --json jobs,conclusion,headSha \
  --jq '"\([.jobs[] | select(.name == "record-snapshots")] | length) \(.conclusion) \(.headSha)"')
if [ "$recorded" != "1" ]; then
  echo "run $RUN recorded no references; start one with: gh workflow run CI --ref <branch> -f record_snapshots=true" >&2
  exit 1
fi
if [ "$conclusion" != "success" ]; then
  echo "run $RUN did not succeed ($conclusion): gh run view $RUN --log-failed" >&2
  exit 1
fi
head="$(git rev-parse HEAD)"
if [ "$sha" != "$head" ]; then
  echo "run $RUN recorded $sha, but HEAD is $head: push HEAD and record again" >&2
  exit 1
fi
if [ -n "$(git status --porcelain --untracked-files=all -- "$SNAPSHOTS")" ]; then
  echo "$SNAPSHOTS has uncommitted changes; commit or discard them first" >&2
  exit 1
fi

gh run download "$RUN" --name snapshots --dir "$WORK/snapshots"
gh run download "$RUN" --name snapshot-review --dir "$WORK/review" 2>/dev/null || mkdir -p "$WORK/review"
# ADR 0014 D134
rm -rf "$SNAPSHOTS"
mkdir -p "$SNAPSHOTS"
cp -R "$WORK/snapshots/." "$SNAPSHOTS/"
rm -rf "$OUT"
mkdir -p "$OUT"
cp -R "$WORK/review/." "$OUT/"

find "$OUT" -name '*.png' | sort
git status --short --untracked-files=all -- "$SNAPSHOTS"
echo "$(git status --porcelain --untracked-files=all -- "$SNAPSHOTS" | grep -c . || true) references changed; look at every sheet above before you commit them"
