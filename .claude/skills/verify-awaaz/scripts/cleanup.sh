#!/usr/bin/env bash
# ADR 0013 D1
set -uo pipefail

ROOT="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"
source "$ROOT/script/e2e-paths.sh"
SCRATCH="$(e2e_scratch "$ROOT")" || exit 2
APP="$SCRATCH/dist/Awaaz E2E.app"
BUNDLE_ID="com.razah.awaaz.e2e.dev"
ARTIFACTS="$SCRATCH/artifacts"

PIDS="$(e2e_pids "$APP")"
if [ -n "$PIDS" ]; then
  echo "==> ending Awaaz E2E: $(echo $PIDS)"
  kill $PIDS 2>/dev/null || true
  sleep 2
  LEFT="$(e2e_pids "$APP")"
  [ -n "$LEFT" ] && kill -9 $LEFT 2>/dev/null || true
fi
defaults delete "$BUNDLE_ID" >/dev/null 2>&1 || true
rm -rf "$HOME/Library/Saved Application State/$BUNDLE_ID.savedState"

if [ -d "$ARTIFACTS" ] && [ ! -L "$ARTIFACTS" ]; then
  # ADR 0013 D2
  for run in "$ARTIFACTS"/[0-9]*-[0-9]*; do
    [ -d "$run" ] && [ ! -L "$run" ] || continue
    if [ "${1:-}" = "--all-evidence" ]; then
      e2e_remove_inside "$run" "$ARTIFACTS"
    else
      e2e_remove_inside "$run/roots" "$ARTIFACTS"
    fi
  done
  [ "${1:-}" = "--all-evidence" ] && echo "==> removed every evidence folder"
fi

LEFT="$(e2e_pids "$APP")"
[ -z "$LEFT" ] && echo "==> no Awaaz E2E process left" || echo "warning: still running: $(echo $LEFT)" >&2
[ "${1:-}" != "--all-evidence" ] && echo "==> evidence kept in $ARTIFACTS/<YYYYMMDD-HHMMSS-XXXXXX>/"
exit 0
