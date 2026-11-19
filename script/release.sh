#!/usr/bin/env bash
# Builds Awaaz (the prod flavor) and installs it as /Applications/Awaaz.app, replacing the
# running copy. The only way the app you dictate with changes; run it only to ship.
# History, dictionary, settings and grants carry over: same bundle id, same data folder.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILT="$ROOT_DIR/dist/Awaaz.app"
TARGET="/Applications/Awaaz.app"

# Nothing ships that fails a test, or that Thread or Address Sanitizer finds a race or a memory
# error in (2026-10-28: a main actor color resolved off the main thread crashed Awaaz twice).
# script/verify.py keeps each target's result under a hash of what it reads, and the
# post-commit hook (script/install-hooks.sh) runs the tests on main in the background, so only
# what changed since runs here. The sanitized builds run on this Mac only here, so they can take
# 20 minutes. AWAAZ_SKIP_SANITIZERS=1 skips them for an urgent fix, never the tests.
if [ "${AWAAZ_SKIP_SANITIZERS:-0}" = "1" ]; then
  echo "warning: AWAAZ_SKIP_SANITIZERS=1, shipping without the sanitized checks" >&2
  "$ROOT_DIR/script/verify.py" tests
else
  "$ROOT_DIR/script/verify.py" tests thread address
fi

AWAAZ_FLAVOR=prod "$ROOT_DIR/script/build.sh"

# Quit Awaaz wherever it runs from and wait for it to go, so the copy below replaces nothing
# in use. The exact name leaves Awaaz Dev alone.
pkill -x Awaaz >/dev/null 2>&1 || true
for _ in $(seq 50); do
  pgrep -x Awaaz >/dev/null || break
  sleep 0.1
done

echo "==> install $TARGET"
rm -rf "$TARGET"
ditto "$BUILT" "$TARGET"
# One copy of com.razah.awaaz on disk, so Launch Services and the login item find this one.
rm -rf "$BUILT"
# Compile the English models before the app opens, so the first takes after a release never
# meet a Neural Engine compile; the app refuses English takes until the models are ready.
echo "==> prewarm the English models"
"$TARGET/Contents/MacOS/Awaaz" --prewarm \
  || echo "warning: prewarm failed, the app will prepare the models itself" >&2
open "$TARGET"
echo "==> Awaaz $(plutil -extract AwaazCommit raw "$TARGET/Contents/Info.plist") is running"
