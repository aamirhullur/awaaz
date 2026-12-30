#!/usr/bin/env bash
# ADR 0014 D73
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILT="$ROOT_DIR/dist/Awaaz.app"
TARGET="/Applications/Awaaz.app"

# shellcheck source=script/person-only.sh
source "$ROOT_DIR/script/person-only.sh"
person_only "quits Awaaz and replaces $TARGET with a new build"
# ADR 0014 D139
MISSING="$("$ROOT_DIR/script/github-checks.py" --missing)" || MISSING="tests thread address e2e"
# ADR 0014 D147
if [[ " $MISSING " == *" e2e "* ]]; then
  if [ "${AWAAZ_SKIP_E2E:-0}" != "1" ]; then
    echo "stopped, nothing changed: GitHub has not passed the end-to-end tests on this code. Wait for main's E2E run or start one with: gh workflow run E2E --ref <branch>. AWAAZ_SKIP_E2E=1 installs without them." >&2
    exit 1
  fi
  echo "warning: AWAAZ_SKIP_E2E=1, installing without the end-to-end tests" >&2
fi
# ADR 0014 D119
read -r -p "This quits Awaaz and replaces $TARGET with a new build. Type yes to go on: " answer
if [ "$answer" != "yes" ]; then
  echo "stopped, nothing changed" >&2
  exit 1
fi

# ADR 0013 D426
echo "==> AwaazUITests draws every screen here and checks its text, but compares the drawings only on GitHub's runner, which records the references"
# ADR 0014 D74
if [ "${AWAAZ_SKIP_SANITIZERS:-0}" = "1" ] && [[ "$MISSING" == *thread* || "$MISSING" == *address* ]]; then
  echo "warning: AWAAZ_SKIP_SANITIZERS=1, shipping without the sanitized checks" >&2
fi
case " $MISSING " in
  *" tests "*) "$ROOT_DIR/script/verify.py" tests --from-release ;;
  *) "$ROOT_DIR/script/verify.py" tests --only AwaazUITests --from-release ;;
esac
for check in thread address; do
  if [ "${AWAAZ_SKIP_SANITIZERS:-0}" != "1" ] && [[ " $MISSING " == *" $check "* ]]; then
    "$ROOT_DIR/script/verify.py" "$check" --from-release
  fi
done

AWAAZ_FLAVOR=prod "$ROOT_DIR/script/build.sh"

# ADR 0014 D75
pkill -x Awaaz >/dev/null 2>&1 || true
for _ in $(seq 50); do
  pgrep -x Awaaz >/dev/null || break
  sleep 0.1
done

echo "==> install $TARGET"
rm -rf "$TARGET"
ditto "$BUILT" "$TARGET"
# ADR 0014 D76
rm -rf "$BUILT"
# ADR 0002 D147
echo "==> prewarm the English models"
"$TARGET/Contents/MacOS/Awaaz" --prewarm \
  || echo "warning: prewarm failed, the app will prepare the models itself" >&2
open "$TARGET"
# ADR 0014 D140
rm -rf "$ROOT_DIR/.build" "$ROOT_DIR/.build-verify" "$ROOT_DIR/.build-tsan" "$ROOT_DIR/.build-asan"
echo "==> Awaaz $(plutil -extract AwaazCommit raw "$TARGET/Contents/Info.plist") is running"
