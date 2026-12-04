#!/usr/bin/env bash
# ADR 0013 D6
set -uo pipefail

ROOT="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"
ARGS=(--keep)
FILTER=""
AWAY=0
USAGE="usage: drive.sh --i-am-away --filter <regex> [--rebuild] [--allow-skips] [--simulate-full-screen <app>]"
while [ $# -gt 0 ]; do
  case "$1" in
    --i-am-away) AWAY=1; ARGS+=("$1") ;;
    --rebuild | --allow-skips) ARGS+=("$1") ;;
    --filter | --simulate-full-screen)
      [ $# -ge 2 ] && [ -n "$2" ] && [ "${2#--}" = "$2" ] ||
        { echo "error: $1 needs a value" >&2; echo "$USAGE" >&2; exit 2; }
      [ "$1" = "--filter" ] && FILTER="$2"
      ARGS+=("$1" "$2"); shift ;;
    *) echo "error: unknown option $1" >&2; echo "$USAGE" >&2; exit 2 ;;
  esac
  shift
done
if [ "$AWAY" = "0" ] || [ -z "$FILTER" ]; then
  echo "$USAGE" >&2
  exit 2
fi

LOG="$(mktemp "${TMPDIR:-/tmp}/awaaz-drive.XXXXXX")"
"$ROOT/script/e2e.sh" "${ARGS[@]}" 2>&1 | tee "$LOG"
STATUS="${PIPESTATUS[0]}"

EVIDENCE="$(sed -n 's/^==> artifacts: //p' "$LOG" | tail -1)"
rm -f "$LOG"
if [ -z "$EVIDENCE" ] || [ ! -d "$EVIDENCE" ]; then
  echo "error: script/e2e.sh printed no artifacts folder (exit $STATUS); see its output above" >&2
  exit "${STATUS:-1}"
fi

TESTLOG="$EVIDENCE/test.log"
source "$ROOT/script/e2e-paths.sh"
SCRATCH="$(e2e_scratch "$ROOT")" || exit 2
{
  echo "# Awaaz E2E proof"
  echo
  echo "- filter: \`$FILTER\`"
  echo "- commit: $(git -C "$ROOT" rev-parse --short HEAD)$([ -n "$(git -C "$ROOT" status --porcelain -- Sources Resources Package.swift)" ] && echo ' (dirty tree)')"
  echo "- app: $(/usr/libexec/PlistBuddy -c 'Print :AwaazCommit' "$SCRATCH/dist/Awaaz E2E.app/Contents/Info.plist" 2>/dev/null)"
  echo "- exit status: $STATUS"
  if [ -s "$EVIDENCE/verdict.txt" ]; then
    sed 's/^==> /- /' "$EVIDENCE/verdict.txt"
  fi
  echo "- isolation: $([ -f "$EVIDENCE/isolation.diff" ] && echo 'CHANGED, see isolation.diff' || echo 'Awaaz and Awaaz Dev data and settings untouched')"
  echo
  echo "## Results"
  echo
  # ADR 0013 D7
  grep -E '(Test|Suite) .* (passed|failed|skipped|was cancelled|recorded an issue)|with [0-9]+ issues?|Test run with' "$TESTLOG" \
    | sed 's/^/    /' || echo "    (no Swift Testing result lines; read test.log)"
  echo
  echo "## Files"
  echo
  (cd "$EVIDENCE" && find tests screens -type f 2>/dev/null | sort | sed 's/^/- /')
} > "$EVIDENCE/proof.md"

echo "==> proof: $EVIDENCE/proof.md"
echo "==> evidence: $EVIDENCE"
exit "$STATUS"
