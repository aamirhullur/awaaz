#!/usr/bin/env bash
# ADR 0013 D302
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRATCH="$ROOT_DIR/.build-e2e"
DIST="$SCRATCH/dist"
APP="$DIST/Awaaz E2E.app"
BUNDLE_ID="com.razah.awaaz.e2e.dev"
AWAY=0
REBUILD=0
RECORD=0
KEEP=0
FILTER=""
while [ $# -gt 0 ]; do
  case "$1" in
    --i-am-away) AWAY=1 ;;
    --rebuild) REBUILD=1 ;;
    --record) RECORD=1 ;;
    --keep) KEEP=1 ;;
    --filter) FILTER="$2"; shift ;;
    *) echo "error: unknown option $1" >&2; exit 1 ;;
  esac
  shift
done

if [ "$AWAY" = "0" ]; then
  cat >&2 <<'WARNING'
warning: script/e2e.sh builds and drives the real Awaaz E2E app in the background. Its windows
appear on screen, behind your apps, without taking the focus, for several minutes, and it
reads and restores the clipboard. Run it only while you are away from the Mac:

  script/e2e.sh --i-am-away [--rebuild] [--record] [--keep] [--filter <regex>]

The default `swift test` already covers the UI offscreen and opens no window.
WARNING
  exit 2
fi

STAMP="$(date +%Y%m%d-%H%M%S)"
ARTIFACTS="$SCRATCH/artifacts/$STAMP"
mkdir -p "$ARTIFACTS"

if [ "$REBUILD" = "0" ] && [ -d "$APP" ] &&
  [ -z "$(find "$ROOT_DIR/Sources" "$ROOT_DIR/Resources" "$ROOT_DIR/Package.swift" \
    -newer "$APP/Contents/Info.plist" -print -quit)" ]; then
  echo "==> reusing $APP"
else
  AWAAZ_FLAVOR=e2e AWAAZ_NO_MODELS=1 AWAAZ_CONFIG=debug AWAAZ_SCRATCH_PATH="$SCRATCH" \
    AWAAZ_DIST_DIR="$DIST" "$ROOT_DIR/script/build.sh" > "$ARTIFACTS/build.log" 2>&1 ||
    { tail -40 "$ARTIFACTS/build.log"; exit 1; }
  echo "==> built $APP"
fi

# ADR 0013 D303
snapshot() {
  local support="$HOME/Library/Application Support"
  for folder in "$support/Awaaz Dev" "$support/Awaaz"; do
    if [ -d "$folder" ]; then
      find "$folder" -exec stat -f '%m %z %N' {} + | sort
    fi
  done
  for domain in com.razah.awaaz.dev com.razah.awaaz; do
    echo "$domain $(defaults export "$domain" - 2>/dev/null | shasum | cut -d' ' -f1)"
  done
  if [ -d /Applications/Awaaz.app ]; then
    stat -f '%m %z %N' /Applications/Awaaz.app/Contents/Info.plist \
      "/Applications/Awaaz.app/Contents/MacOS/Awaaz"
  fi
  # ADR 0013 D304
  pgrep -lf 'Awaaz Dev.app/Contents/MacOS|Awaaz.app/Contents/MacOS' | sed 's/^/process /' || true
}
snapshot > "$ARTIFACTS/isolation-before.txt"

echo "==> swift test (E2E), artifacts in $ARTIFACTS"
STATUS=0
AWAAZ_E2E=1 AWAAZ_E2E_RECORD="$RECORD" AWAAZ_E2E_ARTIFACTS="$ARTIFACTS" AWAAZ_E2E_APP="$APP" \
  swift test --scratch-path "$SCRATCH" --no-parallel \
  --filter "AwaazE2ETests${FILTER:+.*$FILTER}" 2>&1 | tee "$ARTIFACTS/test.log" || STATUS=$?

snapshot > "$ARTIFACTS/isolation-after.txt"
if diff -q "$ARTIFACTS/isolation-before.txt" "$ARTIFACTS/isolation-after.txt" >/dev/null; then
  echo "==> isolation: Awaaz and Awaaz Dev data, settings and /Applications/Awaaz.app untouched"
else
  echo "==> isolation: something outside the E2E run changed (a running Awaaz or Awaaz Dev can"
  echo "    do this on its own), see $ARTIFACTS/isolation.diff"
  diff "$ARTIFACTS/isolation-before.txt" "$ARTIFACTS/isolation-after.txt" \
    > "$ARTIFACTS/isolation.diff" || true
fi

# ADR 0013 D305
pkill -f "$APP/Contents/MacOS/" >/dev/null 2>&1 || true
defaults delete "$BUNDLE_ID" >/dev/null 2>&1 || true
rm -rf "$HOME/Library/Saved Application State/$BUNDLE_ID.savedState"
if [ "$KEEP" = "0" ]; then
  rm -rf "$ARTIFACTS/roots"
fi

echo "==> artifacts: $ARTIFACTS"
echo "    screenshots: $ARTIFACTS/screens"
exit "$STATUS"
