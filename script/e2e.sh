#!/usr/bin/env bash
# ADR 0013 D302
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# ADR 0014 D128
python3 -I "$ROOT_DIR/script/ci_only.py" --gate e2e.sh || exit 2
# ADR 0013 D337
source "$ROOT_DIR/script/e2e-paths.sh"
SCRATCH="$(e2e_scratch "$ROOT_DIR")" || exit 2
DIST="$SCRATCH/dist"
APP="$DIST/Awaaz E2E.app"
FRONT="$DIST/Awaaz E2E Front.app"
BUNDLE_ID="com.razah.awaaz.e2e.dev"
AWAY=0
REBUILD=0
RECORD=0
KEEP=0
ALLOW_SKIPS=0
EXPECTED_SKIPS=""
FILTER=""
SIMULATE=""
usage_error() {
  echo "error: $1" >&2
  echo "usage: script/e2e.sh --i-am-away [--rebuild] [--record] [--keep] [--allow-skips | --expected-skips <file>] [--simulate-full-screen <app>] [--filter <regex>]" >&2
  exit 2
}
while [ $# -gt 0 ]; do
  case "$1" in
    --i-am-away) AWAY=1 ;;
    --rebuild) REBUILD=1 ;;
    --record) RECORD=1 ;;
    --keep) KEEP=1 ;;
    --allow-skips) ALLOW_SKIPS=1 ;;
    --expected-skips)
      [ $# -ge 2 ] && [ -n "$2" ] && [ "${2#--}" = "$2" ] || usage_error "--expected-skips needs a file"
      [ -f "$2" ] || usage_error "no expected skips file at $2"
      EXPECTED_SKIPS="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"; shift ;;
    --filter)
      [ $# -ge 2 ] && [ -n "$2" ] && [ "${2#--}" = "$2" ] || usage_error "--filter needs a regex"
      FILTER="$2"; shift ;;
    --simulate-full-screen)
      [ $# -ge 2 ] && [ -n "$2" ] && [ "${2#--}" = "$2" ] || usage_error "--simulate-full-screen needs an app name"
      SIMULATE="$2"; shift ;;
    *) usage_error "unknown option $1" ;;
  esac
  shift
done

if [ "$ALLOW_SKIPS" = "1" ] && [ -n "$EXPECTED_SKIPS" ]; then
  usage_error "--allow-skips and --expected-skips do not go together"
fi
if [ -n "$FILTER" ] && [ -n "$EXPECTED_SKIPS" ]; then
  usage_error "--expected-skips checks a whole run, so it does not go with --filter"
fi
if [ -n "$EXPECTED_SKIPS" ]; then
  python3 -I "$ROOT_DIR/script/e2e-verdict.py" --check-list "$EXPECTED_SKIPS" || exit 2
fi
if [ "$AWAY" = "0" ]; then
  cat >&2 <<'WARNING'
warning: script/e2e.sh builds and drives the real Awaaz E2E app in the background. Its windows
appear on screen, behind your apps, without taking the focus, for several minutes, and it
reads and restores the clipboard. Run it only while you are away from the Mac:

  script/e2e.sh --i-am-away [--rebuild] [--record] [--keep]
    [--allow-skips | --expected-skips <file>] [--simulate-full-screen <app>] [--filter <regex>]

The default `swift test` already covers the UI offscreen and opens no window.
WARNING
  exit 2
fi

STAMP="$(date +%Y%m%d-%H%M%S)"
mkdir -p "$SCRATCH/artifacts"
ARTIFACTS="$(mktemp -d "$SCRATCH/artifacts/$STAMP-XXXXXX")"

# ADR 0013 D334
unset AWAAZ_E2E_FULL_SCREEN_APP
if [ -n "$SIMULATE" ]; then
  export AWAAZ_E2E_FULL_SCREEN_APP="$SIMULATE"
  echo "==> simulating a full-screen $SIMULATE in front: every window test will skip"
fi

if [ "$REBUILD" = "0" ] && [ -d "$APP" ] &&
  [ -z "$(e2e_build_inputs "$ROOT_DIR" | xargs -0 -I{} find {} -newer "$APP/Contents/Info.plist" -print | head -1)" ]; then
  echo "==> reusing $APP"
else
  AWAAZ_FLAVOR=e2e AWAAZ_NO_MODELS="${AWAAZ_NO_MODELS:-1}" AWAAZ_CONFIG=debug AWAAZ_SCRATCH_PATH="$SCRATCH" \
    AWAAZ_DIST_DIR="$DIST" "$ROOT_DIR/script/build.sh" > "$ARTIFACTS/build.log" 2>&1 ||
    { tail -40 "$ARTIFACTS/build.log"; exit 1; }
  echo "==> built $APP"
fi

# ADR 0013 D352
FRONT_SOURCE="$ROOT_DIR/script/e2e-front-app.swift"
if [ ! -x "$FRONT/Contents/MacOS/front" ] || [ "$FRONT_SOURCE" -nt "$FRONT/Contents/MacOS/front" ]; then
  mkdir -p "$FRONT/Contents/MacOS"
  xcrun swiftc -O -o "$FRONT/Contents/MacOS/front" "$FRONT_SOURCE" >> "$ARTIFACTS/build.log" 2>&1 ||
    { tail -20 "$ARTIFACTS/build.log"; exit 1; }
  cat > "$FRONT/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>front</string>
  <key>CFBundleIdentifier</key><string>com.razah.awaaz.e2e.front</string>
  <key>CFBundleName</key><string>Awaaz E2E Front</string>
  <key>CFBundlePackageType</key><string>APPL</string>
</dict>
</plist>
PLIST
  codesign --force --sign - "$FRONT" >> "$ARTIFACTS/build.log" 2>&1 ||
    { tail -20 "$ARTIFACTS/build.log"; exit 1; }
  echo "==> built $FRONT"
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
  AWAAZ_E2E_FRONT_APP="$FRONT" \
  swift test --scratch-path "$SCRATCH" --no-parallel \
  --event-stream-output-path "$ARTIFACTS/events.jsonl" --event-stream-version 0 \
  --filter "AwaazE2ETests${FILTER:+.*$FILTER}" 2>&1 | tee "$ARTIFACTS/test.log" || STATUS=$?
if [ "$STATUS" -gt 128 ]; then
  echo "==> the test run was stopped by signal $((STATUS - 128)); counting it as a failure"
  STATUS=1
fi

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
STRAYS="$(e2e_pids "$APP") $(e2e_pids "$FRONT")"
[ -z "${STRAYS// /}" ] || kill $STRAYS >/dev/null 2>&1 || true
defaults delete "$BUNDLE_ID" >/dev/null 2>&1 || true
defaults delete com.razah.awaaz.e2e.front >/dev/null 2>&1 || true
rm -rf "$HOME/Library/Saved Application State/$BUNDLE_ID.savedState"
if [ "$KEEP" = "0" ]; then
  rm -rf "$ARTIFACTS/roots"
fi

echo "==> artifacts: $ARTIFACTS"
echo "    screenshots: $ARTIFACTS/screens"

# ADR 0013 D335
VERDICT=0
python3 -I "$ROOT_DIR/script/e2e-verdict.py" "$ARTIFACTS" "$STATUS" "$ALLOW_SKIPS" \
  ${EXPECTED_SKIPS:+"$EXPECTED_SKIPS"} || VERDICT=$?
exit "$VERDICT"
