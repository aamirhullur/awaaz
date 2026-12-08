#!/usr/bin/env bash
# ADR 0013 D402
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRATCH="$ROOT_DIR/.build-e2e"
DIST="$SCRATCH/dist"
APP="$DIST/Awaaz E2E.app"

if [ "${1:-}" = "--help" ]; then
  cat <<'USAGE'
usage: script/probe-system-audio.sh

Opens the Awaaz E2E app once to report what macOS shows of its System Audio Recording grant:
the grant check's answer, each step of making a tap on itself and on another app, and what the
tap of that app reads. It plays a -100 dBFS tone and an afplay of a -90 dBFS tone, both far
below hearing, opens no window and quits. Run it with the grant on and with it off, for
Awaaz E2E only, and compare. On a Mac where Awaaz E2E's grant was never decided, the first
run brings up the macOS consent prompt for System Audio Recording.
USAGE
  exit 0
fi

if [ -d "$APP" ] &&
  [ -z "$(find "$ROOT_DIR/Sources" "$ROOT_DIR/Resources" "$ROOT_DIR/Package.swift" \
    -newer "$APP/Contents/Info.plist" -print -quit)" ]; then
  echo "==> reusing $APP" >&2
else
  mkdir -p "$SCRATCH"
  AWAAZ_FLAVOR=e2e AWAAZ_NO_MODELS=1 AWAAZ_CONFIG=debug AWAAZ_SCRATCH_PATH="$SCRATCH" \
    AWAAZ_DIST_DIR="$DIST" "$ROOT_DIR/script/build.sh" > "$SCRATCH/probe-build.log" 2>&1 ||
    { tail -40 "$SCRATCH/probe-build.log"; exit 1; }
  echo "==> built $APP" >&2
fi

FOLDER="$(mktemp -d -t awaaz-probe)"
trap 'rm -rf "$FOLDER"' EXIT
REPORT="$FOLDER/report.txt"
open -n -W -a "$APP" --args --e2e-probe-system-audio "$REPORT"
if [ ! -s "$REPORT" ]; then
  echo "error: the probe wrote no report" >&2
  exit 1
fi
cat "$REPORT"
