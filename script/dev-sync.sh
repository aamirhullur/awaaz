#!/usr/bin/env bash
# ADR 0014 D58
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROD="/Applications/Awaaz.app/Contents/MacOS/Awaaz"
DEV="$ROOT_DIR/dist/Awaaz Dev.app/Contents/MacOS/Awaaz Dev"
# shellcheck source=script/person-only.sh
source "$ROOT_DIR/script/person-only.sh"
person_only "copies the dictionary from Awaaz into Awaaz Dev and restarts Awaaz Dev"

for binary in "$PROD" "$DEV"; do
  if [ ! -x "$binary" ]; then
    echo "error: $binary is missing, run script/release.sh or script/build.sh first" >&2
    exit 1
  fi
done

FILE="$(mktemp -t awaaz-vocabulary)"
trap 'rm -f "$FILE"' EXIT
"$PROD" --export-vocabulary "$FILE"
"$DEV" --import-vocabulary "$FILE"

# ADR 0014 D59
if pgrep -x "Awaaz Dev" >/dev/null; then
  "$ROOT_DIR/script/run.sh"
fi
