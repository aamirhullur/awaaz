#!/usr/bin/env bash
# ADR 0014 D111
set -euo pipefail

usage() {
  echo "usage: script/check.sh [--tests]" >&2
  echo "  Compiles the app and its helpers in debug, the quick check that a change builds." >&2
  echo "  --tests also compiles the test targets, about seven times the work." >&2
  echo "  Stops the build past AWAAZ_HEAVY_TIMEOUT seconds (900 when unset), so a hang never holds the lock." >&2
}

[ $# -le 1 ] || { usage; exit 2; }
FLAGS=()
case "${1:-}" in
  "") ;;
  --tests) FLAGS=(--build-tests) ;;
  -h|--help) usage; exit 0 ;;
  *) usage; exit 2 ;;
esac

if [ "$(uname -s)" != "Darwin" ]; then
  echo "error: Awaaz builds only on macOS" >&2
  exit 1
fi

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=script/e2e-paths.sh
source "$ROOT_DIR/script/e2e-paths.sh"
export AWAAZ_SCRATCH_PATH="${AWAAZ_SCRATCH_PATH:-.build}"
SCRATCH="$(e2e_scratch "$ROOT_DIR")" || exit 2

FREE_GB="$(python3 -I -c 'import shutil, sys; print(shutil.disk_usage(sys.argv[1]).free // 2**30)' "$ROOT_DIR")" || FREE_GB=""
case "$FREE_GB" in
  ''|*[!0-9]*) echo "error: could not read the free space on $ROOT_DIR" >&2; exit 1 ;;
esac
if [ "$FREE_GB" -lt 6 ]; then
  echo "error: only ${FREE_GB} GB free, a build needs 6" >&2
  exit 1
fi

LOCK=/private/tmp/awaaz-heavy.lock
if ! /usr/bin/lockf -k -t 0 "$LOCK" /usr/bin/true 2> /dev/null; then
  echo "==> waiting for $LOCK, another build holds it" >&2
fi

cd "$ROOT_DIR"
# ADR 0014 D112
exec nice -n 10 /usr/bin/lockf -k "$LOCK" \
  python3 -I "$ROOT_DIR/script/bounded.py" heavy \
  swift build --scratch-path "$SCRATCH" "${FLAGS[@]+"${FLAGS[@]}"}"
