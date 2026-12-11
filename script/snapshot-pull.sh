#!/usr/bin/env bash
# ADR 0013 D425
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ "$#" -ne 1 ] || [ "$1" = "-h" ] || [ "$1" = "--help" ]; then
  echo "usage: script/snapshot-pull.sh <run-id>"
  echo "Copies the references a Snapshots workflow run recorded into Tests/AwaazUITests/__Snapshots__,"
  echo "and its review sheets into .build/snapshot-review, one path printed per sheet. The run must"
  echo "have recorded this checkout's HEAD. Start one with: gh workflow run Snapshots --ref <branch>"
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

read -r workflow conclusion sha < <(gh run view "$RUN" --json workflowName,conclusion,headSha \
  --jq '"\(.workflowName) \(.conclusion) \(.headSha)"')
if [ "$workflow" != "Snapshots" ]; then
  echo "run $RUN is a $workflow run, not a Snapshots run" >&2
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
cp -R "$WORK/snapshots/." "$SNAPSHOTS/"
rm -rf "$OUT"
mkdir -p "$OUT"
cp -R "$WORK/review/." "$OUT/"

find "$OUT" -name '*.png' | sort
git status --short --untracked-files=all -- "$SNAPSHOTS"
echo "$(git status --porcelain --untracked-files=all -- "$SNAPSHOTS" | grep -c . || true) references changed; look at every sheet above before you commit them"
