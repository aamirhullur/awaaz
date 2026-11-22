#!/usr/bin/env bash
# ADR 0013 D1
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
  # ADR 0013 D2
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
