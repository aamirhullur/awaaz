#!/usr/bin/env bash
# ADR 0014 D79
set -euo pipefail

APP_NAME="Awaaz Dev"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_BUNDLE="$ROOT_DIR/dist/$APP_NAME.app"
# shellcheck source=script/person-only.sh
source "$ROOT_DIR/script/person-only.sh"
person_only "quits Awaaz Dev and opens the new build"

if [ ! -d "$APP_BUNDLE" ]; then
  echo "error: $APP_BUNDLE is missing, run script/build.sh first" >&2
  exit 1
fi

pkill -x "$APP_NAME" >/dev/null 2>&1 || true
# ADR 0002 D148
echo "==> prewarm the English models"
"$APP_BUNDLE/Contents/MacOS/$APP_NAME" --prewarm \
  || echo "warning: prewarm failed, the app will prepare the models itself" >&2
# ADR 0014 D80
LOGS="$HOME/Library/Logs/awaaz-dev-sanitizer"
mkdir -p "$LOGS"
open --env "ASAN_OPTIONS=log_path=$LOGS/asan" --env "TSAN_OPTIONS=log_path=$LOGS/tsan" \
  "$APP_BUNDLE"
