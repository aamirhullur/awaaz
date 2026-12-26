#!/usr/bin/env bash
# ADR 0014 D44
set -euo pipefail

PRODUCT="Awaaz"
# ADR 0014 D45
HELPER="AwaazRelaunch"
# ADR 0014 D102
COMMAND="AwaazCommand"
FLAVOR="${AWAAZ_FLAVOR:-dev}"
case "$FLAVOR" in
  dev) APP_NAME="Awaaz Dev"; BUNDLE_ID="com.razah.awaaz.dev" ;;
  prod) APP_NAME="Awaaz"; BUNDLE_ID="com.razah.awaaz" ;;
  e2e) APP_NAME="Awaaz E2E"; BUNDLE_ID="com.razah.awaaz.e2e.dev" ;;
  *) echo "error: AWAAZ_FLAVOR must be dev, prod or e2e, not $FLAVOR" >&2; exit 1 ;;
esac
VERSION="${AWAAZ_VERSION:-0.1.0}"
CONFIG="${AWAAZ_CONFIG:-release}"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=script/person-only.sh
source "$ROOT_DIR/script/person-only.sh"
may_build
# ADR 0014 D113
if [ "${AWAAZ_SIGN_IDENTITY:-}" = "-" ] && [ "$FLAVOR" != "e2e" ]; then
  echo "error: ad hoc signing is only for the e2e flavor, not $FLAVOR" >&2
  exit 1
fi
if [ "${AWAAZ_SIGN_IDENTITY:-}" = "-" ]; then
  SIGN_IDENTITY="-"
  TEAM_ID="ad hoc"
else
  # shellcheck source=script/signing.sh
  source "$ROOT_DIR/script/signing.sh"
fi
RESOURCES_DIR="$ROOT_DIR/Resources"
DIST_DIR="${AWAAZ_DIST_DIR:-$ROOT_DIR/dist}"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"

# ADR 0014 D46
MODELS_DIR="${AWAAZ_MODELS_DIR:-$HOME/Library/Application Support/awaaz/models}"
# shellcheck source=script/model-layout.sh
source "$ROOT_DIR/script/model-layout.sh"
BUNDLE_MODELS="${AWAAZ_BUNDLE_MODELS:-1}"
case "$BUNDLE_MODELS" in
  0 | 1) ;;
  *) echo "error: AWAAZ_BUNDLE_MODELS must be 0 or 1, not $BUNDLE_MODELS" >&2; exit 1 ;;
esac
if [ "${AWAAZ_NO_MODELS:-0}" = "1" ]; then
  echo "==> AWAAZ_NO_MODELS=1, building without the Parakeet models"
elif [ "$BUNDLE_MODELS" = "0" ]; then
  echo "==> AWAAZ_BUNDLE_MODELS=0, the app downloads $UNIFIED during onboarding"
else
  "$ROOT_DIR/script/fetch-models.sh" unified
  "$ROOT_DIR/script/unified-shared.sh"
  # ADR 0016 D11
  "$ROOT_DIR/script/fetch-models.sh" speakers
fi

# ADR 0014 D47
BUILD_FLAGS=()
if [ -n "${AWAAZ_SCRATCH_PATH:-}" ]; then
  BUILD_FLAGS=(--scratch-path "$AWAAZ_SCRATCH_PATH")
fi
if [ -n "${AWAAZ_SANITIZE:-}" ]; then
  if [ "$FLAVOR" = "prod" ]; then
    echo "error: AWAAZ_SANITIZE is for the dev flavor only" >&2
    exit 1
  fi
  BUILD_FLAGS+=(--sanitize="$AWAAZ_SANITIZE")
fi

echo "==> swift build ($CONFIG, $FLAVOR${AWAAZ_SANITIZE:+, $AWAAZ_SANITIZE sanitizer})"
swift build -c "$CONFIG" --product "$PRODUCT" "${BUILD_FLAGS[@]+"${BUILD_FLAGS[@]}"}"
swift build -c "$CONFIG" --product "$HELPER" "${BUILD_FLAGS[@]+"${BUILD_FLAGS[@]}"}"
swift build -c "$CONFIG" --product "$COMMAND" "${BUILD_FLAGS[@]+"${BUILD_FLAGS[@]}"}"
BIN_DIR="$(swift build -c "$CONFIG" "${BUILD_FLAGS[@]+"${BUILD_FLAGS[@]}"}" --show-bin-path)"

echo "==> assemble $APP_BUNDLE"
rm -rf "$APP_BUNDLE"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Helpers" "$CONTENTS/Resources"
cp "$BIN_DIR/$PRODUCT" "$CONTENTS/MacOS/$APP_NAME"
chmod +x "$CONTENTS/MacOS/$APP_NAME"
cp "$BIN_DIR/$HELPER" "$CONTENTS/Helpers/$HELPER"
chmod +x "$CONTENTS/Helpers/$HELPER"
cp "$BIN_DIR/$COMMAND" "$CONTENTS/Helpers/awaaz"
chmod +x "$CONTENTS/Helpers/awaaz"

for bundle in "$BIN_DIR"/*.bundle; do
  [ -d "$bundle" ] || continue
  # ADR 0016 D2
  [ "${bundle##*/}" != "Awaaz_AwaazSpeakersTests.bundle" ] || continue
  cp -R "$bundle" "$CONTENTS/Resources/"
done

FRAMEWORKS=()
for framework in "$BIN_DIR"/*.framework; do
  [ -d "$framework" ] || continue
  mkdir -p "$CONTENTS/Frameworks"
  cp -R "$framework" "$CONTENTS/Frameworks/"
  FRAMEWORKS+=("$CONTENTS/Frameworks/$(basename "$framework")")
done
# ADR 0014 D48
if [ -n "${AWAAZ_SANITIZE:-}" ]; then
  RUNTIME="libclang_rt.${AWAAZ_SANITIZE/address/asan}_osx_dynamic.dylib"
  RUNTIME="${RUNTIME/thread/tsan}"
  FOUND="$(find "$(dirname "$(xcrun --find swiftc)")/../lib" -name "$RUNTIME" | head -1)"
  mkdir -p "$CONTENTS/Frameworks"
  cp "$FOUND" "$CONTENTS/Frameworks/"
  FRAMEWORKS+=("$CONTENTS/Frameworks/$RUNTIME")
fi
if [ "${#FRAMEWORKS[@]}" -gt 0 ]; then
  # ADR 0014 D49
  for BINARY in "$CONTENTS/MacOS/$APP_NAME" "$CONTENTS/Helpers/$HELPER" "$CONTENTS/Helpers/awaaz"; do
    for rpath in $(otool -l "$BINARY" | awk '/LC_RPATH/{getline; getline; print $2}' | grep '^/' || true); do
      install_name_tool -delete_rpath "$rpath" "$BINARY"
    done
    install_name_tool -add_rpath "@executable_path/../Frameworks" "$BINARY"
  done
fi

# ADR 0014 D50
for framework in "${FRAMEWORKS[@]+"${FRAMEWORKS[@]}"}"; do
  [[ "$framework" == *.framework ]] || continue
  name="$(basename "$framework" .framework)"
  rm -rf "$framework"/{Headers,Modules,PrivateHeaders} \
    "$framework"/Versions/*/{Headers,Modules,PrivateHeaders}
  for binary in "$framework"/Versions/*/"$name"; do
    if [ "$(lipo -archs "$binary")" != "arm64" ]; then
      lipo "$binary" -thin arm64 -output "$binary"
    fi
  done
done
if [ "$CONFIG" = "release" ] && [ -z "${AWAAZ_SANITIZE:-}" ]; then
  strip -S "$CONTENTS/MacOS/$APP_NAME" "$CONTENTS/Helpers/$HELPER" "$CONTENTS/Helpers/awaaz"
fi

if [ "${AWAAZ_NO_MODELS:-0}" != "1" ] && [ "$BUNDLE_MODELS" = "1" ]; then
  echo "==> bundling $UNIFIED"
  stage_unified "$MODELS_DIR" "$CONTENTS/Resources/Models/$UNIFIED"
  echo "==> bundling $SPEAKERS"
  stage_speakers "$MODELS_DIR" "$CONTENTS/Resources/Models/$SPEAKERS"
fi

if [ -n "${AWAAZ_BENCH_MODEL:-}" ]; then
  mkdir -p "$CONTENTS/Resources/Models"
  cp -R "$AWAAZ_BENCH_MODEL" "$CONTENTS/Resources/Models/$UNIFIED"
fi

BUILD_NUMBER="$(git -C "$ROOT_DIR" rev-list --count HEAD 2>/dev/null || echo 1)"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD_NUMBER/" \
  -e "s/__BUNDLE_ID__/$BUNDLE_ID/" -e "s/__NAME__/$APP_NAME/" -e "s/__EXECUTABLE__/$APP_NAME/" \
  "$RESOURCES_DIR/Info.plist" > "$CONTENTS/Info.plist"
# ADR 0014 D51
COMMIT="$(git -C "$ROOT_DIR" rev-parse --short HEAD 2>/dev/null || echo unknown)"
if [ -n "$(git -C "$ROOT_DIR" status --porcelain 2>/dev/null)" ]; then COMMIT="$COMMIT-dirty"; fi
plutil -insert AwaazCommit -string "$COMMIT" "$CONTENTS/Info.plist"
# ADR 0014 D52
if [ "${AWAAZ_NO_MODELS:-0}" != "1" ] && [ "$BUNDLE_MODELS" = "0" ]; then
  plutil -insert AwaazDownloadsModels -bool YES "$CONTENTS/Info.plist"
fi
plutil -lint "$CONTENTS/Info.plist" >/dev/null

# ADR 0014 D53
cp "$RESOURCES_DIR/Icons/$APP_NAME.icns" "$CONTENTS/Resources/AppIcon.icns"

# ADR 0014 D54
ENTITLEMENTS="$RESOURCES_DIR/$PRODUCT.entitlements"
PROFILE="$RESOURCES_DIR/embedded.provisionprofile"
if [ "${AWAAZ_KEYCHAIN:-0}" = "1" ] && [ "$FLAVOR" != "prod" ]; then
  echo "error: AWAAZ_KEYCHAIN=1 needs the prod flavor, the profile is for com.razah.awaaz" >&2
  exit 1
fi
if [ "${AWAAZ_KEYCHAIN:-0}" = "1" ] && [ "$SIGN_IDENTITY" = "-" ]; then
  echo "error: AWAAZ_KEYCHAIN=1 needs an Apple Development identity, not ad hoc signing" >&2
  exit 1
fi
if [ "${AWAAZ_KEYCHAIN:-0}" = "1" ] && [ ! -f "$PROFILE" ]; then
  echo "error: AWAAZ_KEYCHAIN=1 needs $PROFILE, run script/profile-probe.sh" >&2
  exit 1
fi
if [ "${AWAAZ_KEYCHAIN:-0}" = "1" ]; then
  echo "==> embedding provisioning profile, signing with keychain entitlements"
  cp "$PROFILE" "$CONTENTS/embedded.provisionprofile"
  ENTITLEMENTS="$(mktemp -t awaaz-entitlements).plist"
  sed -e "s/\$(AppIdentifierPrefix)/$TEAM_ID./g" -e "s/\$(TeamIdentifier)/$TEAM_ID/g" \
    "$RESOURCES_DIR/$PRODUCT.keychain.entitlements" > "$ENTITLEMENTS"
fi

# ADR 0014 D55
if [ "$FLAVOR" = "e2e" ]; then
  E2E_ENTITLEMENTS="$(mktemp -t awaaz-e2e-entitlements).plist"
  cp "$ENTITLEMENTS" "$E2E_ENTITLEMENTS"
  /usr/libexec/PlistBuddy -c "Add :com.apple.security.get-task-allow bool true" "$E2E_ENTITLEMENTS"
  ENTITLEMENTS="$E2E_ENTITLEMENTS"
fi

echo "==> codesign as $SIGN_IDENTITY (team $TEAM_ID)"
IDENTITY="$SIGN_IDENTITY"
for framework in "${FRAMEWORKS[@]+"${FRAMEWORKS[@]}"}"; do
  codesign --force --sign "$IDENTITY" --options runtime --timestamp=none "$framework"
done
codesign --force --sign "$IDENTITY" --identifier "$BUNDLE_ID.relaunch" --options runtime \
  --timestamp=none "$CONTENTS/Helpers/$HELPER"
codesign --force --sign "$IDENTITY" --identifier "$BUNDLE_ID.command" --options runtime \
  --timestamp=none "$CONTENTS/Helpers/awaaz"
codesign --force --sign "$IDENTITY" --identifier "$BUNDLE_ID" --options runtime \
  --timestamp=none --entitlements "$ENTITLEMENTS" "$APP_BUNDLE"
codesign --verify --strict --verbose=1 "$APP_BUNDLE"
codesign -dv --entitlements - "$APP_BUNDLE"
echo "==> built $APP_BUNDLE"
