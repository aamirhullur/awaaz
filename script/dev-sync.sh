#!/usr/bin/env bash
# Copies Awaaz's dictionary, replacements and snippets into Awaaz Dev, adding and updating, and
# deleting only the rules for pairs Awaaz never learns. Dev's own rules never go to Awaaz, and
# history is never copied: each app keeps its own takes.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROD="/Applications/Awaaz.app/Contents/MacOS/Awaaz"
DEV="$ROOT_DIR/dist/Awaaz Dev.app/Contents/MacOS/Awaaz Dev"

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

# A running Dev read its dictionary at launch; restart it to pick up the import.
if pgrep -x "Awaaz Dev" >/dev/null; then
  "$ROOT_DIR/script/run.sh"
fi
