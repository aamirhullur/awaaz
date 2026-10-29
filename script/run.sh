#!/usr/bin/env bash
# Replaces the running Awaaz Dev with the one in dist/. Never touches Awaaz, the installed app.
set -euo pipefail

APP_NAME="Awaaz Dev"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_BUNDLE="$ROOT_DIR/dist/$APP_NAME.app"

if [ ! -d "$APP_BUNDLE" ]; then
  echo "error: $APP_BUNDLE is missing, run script/build.sh first" >&2
  exit 1
fi

pkill -x "$APP_NAME" >/dev/null 2>&1 || true
# Compile the English models before the app opens, so the first takes after a rebuild never
# meet a Neural Engine compile; the app refuses English takes until the models are ready.
echo "==> prewarm the English models"
"$APP_BUNDLE/Contents/MacOS/$APP_NAME" --prewarm \
  || echo "warning: prewarm failed, the app will prepare the models itself" >&2
# A sanitizer build (script/build.sh with AWAAZ_SANITIZE) writes its report here. The
# sanitizers split their options at spaces, so the path has none.
LOGS="$HOME/Library/Logs/awaaz-dev-sanitizer"
mkdir -p "$LOGS"
open --env "ASAN_OPTIONS=log_path=$LOGS/asan" --env "TSAN_OPTIONS=log_path=$LOGS/tsan" \
  "$APP_BUNDLE"
