#!/usr/bin/env bash
# ADR 0013 D425
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
  echo "usage: script/snapshot-record.sh"
  echo "Records every AwaazUITests reference on GitHub's runner, after the build in CI's record-snapshots job."
  echo "Start it with: gh workflow run CI --ref <branch> -f record_snapshots=true, then script/snapshot-pull.sh <run-id>"
  exit 0
fi
python3 -I "$ROOT/script/ci_only.py" --gate snapshot-record.sh || exit 2
cd "$ROOT"

SNAPSHOTS="Tests/AwaazUITests/__Snapshots__"
LOG=".build-verify/snapshot-record.log"
SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/null}"
mkdir -p "$(dirname "$LOG")"

# ADR 0014 D134
find "$SNAPSHOTS" -name '*.png' -delete
status=0
SNAPSHOT_TESTING_RECORD=all swift test --scratch-path .build-verify --skip-build \
  --filter AwaazUITests >"$LOG" 2>&1 || status=$?
finished="$(grep -E 'Test run with [0-9]+ tests? ' "$LOG" | tail -1 || true)"
if [ -z "$finished" ]; then
  echo "error: the UI tests did not finish (exit status $status), so the references are not complete; log: $LOG" >&2
  tail -60 "$LOG" >&2
  exit 1
fi
echo "$finished"

other="$(awk '
  /recorded an issue at / { if (held != "") print held; held = $0; next }
  held != "" && /(Record mode is on|No reference was found on disk)/ { held = ""; next }
  held != "" { print held; held = "" }
  END { if (held != "") print held }
' "$LOG" | grep -v -e 'Record mode is on' -e 'No reference was found on disk' || true)"
changed="$(git status --porcelain --untracked-files=all -- "$SNAPSHOTS")"
{
  echo "## Snapshot references recorded on the runner"
  echo
  echo "$(printf '%s' "$changed" | grep -c . || true) references differ from this commit."
  echo
  echo "Pull them into your branch, look at every sheet, and commit the PNGs:"
  echo
  echo "    script/snapshot-pull.sh ${GITHUB_RUN_ID:-<run-id>}"
  if [ -n "$changed" ]; then
    echo
    echo '```'
    echo "$changed"
    echo '```'
  fi
  if [ -n "$other" ]; then
    echo
    echo "Tests that failed for a reason other than recording (CI's comparison will fail on them too):"
    echo
    echo '```'
    echo "$other"
    echo '```'
  fi
} >>"$SUMMARY"
if [ -n "$other" ]; then
  echo "warning: tests failed for a reason other than recording:" >&2
  echo "$other" >&2
fi
echo "$(printf '%s' "$changed" | grep -c . || true) references differ from this commit"
