#!/usr/bin/env bash
# Tears down what a verification run left: any Awaaz E2E process (matched by the E2E bundle's
# own executable path, never Awaaz or Awaaz Dev), the E2E bundle's defaults domain and saved
# window state, and every throwaway store folder (roots/) under the evidence folders.
# Keeps the evidence: test.log, proof.md, isolation files, tests/ and screens/.
# Usage: .claude/skills/verify-awaaz/scripts/cleanup.sh [--all-evidence]
#   --all-evidence  also delete every evidence folder (only when the person asks)
set -uo pipefail

ROOT="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"
APP="$ROOT/.build-e2e/dist/Awaaz E2E.app"
BUNDLE_ID="com.razah.awaaz.e2e.dev"
ARTIFACTS="$ROOT/.build-e2e/artifacts"

PIDS="$(pgrep -f "$APP/Contents/MacOS/" || true)"
if [ -n "$PIDS" ]; then
  echo "==> ending Awaaz E2E: $PIDS"
  kill $PIDS 2>/dev/null || true
  sleep 2
  kill -9 $(pgrep -f "$APP/Contents/MacOS/") 2>/dev/null || true
fi
defaults delete "$BUNDLE_ID" >/dev/null 2>&1 || true
rm -rf "$HOME/Library/Saved Application State/$BUNDLE_ID.savedState"

if [ -d "$ARTIFACTS" ]; then
  # Evidence folders are named for the run's moment (20261107-101500); SwiftPM keeps its binary
  # artifacts (grdb.swift and the like) in the same folder, which this never touches.
  for run in "$ARTIFACTS"/[0-9]*-[0-9]*/; do
    [ -d "$run" ] || continue
    rm -rf "$run/roots"
    [ "${1:-}" = "--all-evidence" ] && rm -rf "$run"
  done
  [ "${1:-}" = "--all-evidence" ] && echo "==> removed every evidence folder"
fi

LEFT="$(pgrep -f "$APP/Contents/MacOS/" || true)"
[ -z "$LEFT" ] && echo "==> no Awaaz E2E process left" || echo "warning: still running: $LEFT" >&2
[ "${1:-}" != "--all-evidence" ] && echo "==> evidence kept in $ARTIFACTS/<YYYYMMDD-HHMMSS>/"
exit 0
