#!/usr/bin/env bash
# Drives the real Awaaz E2E app through script/e2e.sh for the tests matching a filter, keeps the
# throwaway folders, and writes proof.md beside the evidence: which tests ran, passed, failed or
# skipped, and every screenshot and Accessibility dump the run left.
# Usage: .claude/skills/verify-awaaz/scripts/drive.sh --i-am-away --filter <regex> [--rebuild]
#   --i-am-away  pass it only once the person said they are away or approved windows on screen
#   --filter     Swift Testing filter under AwaazE2ETests, e.g. 'Dictionary' or
#                'Dictionary/addAWordThroughTheSheet'
#   --rebuild    rebuild Awaaz E2E.app even when it looks fresh
# Prints the evidence folder last. Exit status is the test run's.
set -uo pipefail

ROOT="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"
ARGS=(--keep)
FILTER=""
AWAY=0
while [ $# -gt 0 ]; do
  case "$1" in
    --i-am-away) AWAY=1; ARGS+=("$1") ;;
    --rebuild) ARGS+=("$1") ;;
    --filter) FILTER="$2"; ARGS+=(--filter "$2"); shift ;;
    *) echo "error: unknown option $1" >&2; exit 2 ;;
  esac
  shift
done
if [ "$AWAY" = "0" ] || [ -z "$FILTER" ]; then
  sed -n '5,9p' "${BASH_SOURCE[0]}" | sed 's/^# //' >&2
  exit 2
fi

LOG="$(mktemp -t awaaz-drive)"
"$ROOT/script/e2e.sh" "${ARGS[@]}" 2>&1 | tee "$LOG"
STATUS="${PIPESTATUS[0]}"

EVIDENCE="$(sed -n 's/^==> artifacts: //p' "$LOG" | tail -1)"
rm -f "$LOG"
if [ -z "$EVIDENCE" ] || [ ! -d "$EVIDENCE" ]; then
  echo "error: script/e2e.sh printed no artifacts folder (exit $STATUS); see its output above" >&2
  exit "${STATUS:-1}"
fi

TESTLOG="$EVIDENCE/test.log"
{
  echo "# Awaaz E2E proof"
  echo
  echo "- filter: \`$FILTER\`"
  echo "- commit: $(git -C "$ROOT" rev-parse --short HEAD)$([ -n "$(git -C "$ROOT" status --porcelain -- Sources Resources Package.swift)" ] && echo ' (dirty tree)')"
  echo "- app: $(/usr/libexec/PlistBuddy -c 'Print :AwaazCommit' "$ROOT/.build-e2e/dist/Awaaz E2E.app/Contents/Info.plist" 2>/dev/null)"
  echo "- exit status: $STATUS"
  echo "- isolation: $([ -f "$EVIDENCE/isolation.diff" ] && echo 'CHANGED, see isolation.diff' || echo 'Awaaz and Awaaz Dev data and settings untouched')"
  echo
  echo "## Results"
  echo
  # Swift Testing reports a skip (Test.cancel) as "was cancelled"; it is not a pass.
  grep -E '(Test|Suite) .* (passed|failed|skipped|was cancelled|recorded an issue)|with [0-9]+ issues?|Test run with' "$TESTLOG" \
    | sed 's/^/    /' || echo "    (no Swift Testing result lines; read test.log)"
  echo
  echo "## Files"
  echo
  (cd "$EVIDENCE" && find tests screens -type f 2>/dev/null | sort | sed 's/^/- /')
} > "$EVIDENCE/proof.md"

if grep -q 'Test run with 0 tests' "$TESTLOG"; then
  echo "error: the filter '$FILTER' matched no test; nothing was verified" >&2
  STATUS=3
fi
SKIPPED="$(grep -c 'Test .* was cancelled' "$TESTLOG" || true)"
[ "$SKIPPED" -gt 0 ] && echo "==> $SKIPPED test(s) skipped, so not verified: see proof.md for why"
echo "==> proof: $EVIDENCE/proof.md"
echo "==> evidence: $EVIDENCE"
exit "$STATUS"
