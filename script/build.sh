#!/usr/bin/env bash
# Builds Awaaz in release, assembles it in dist/ and signs it with the Apple Development
# identity from the keychain so Microphone and Accessibility grants survive rebuilds.
# AWAAZ_FLAVOR picks the app: dev (the default) builds dist/Awaaz Dev.app, com.razah.awaaz.dev,
# with its own grants, settings and data; prod builds dist/Awaaz.app, com.razah.awaaz, which
# only script/release.sh asks for and then installs in /Applications; e2e builds Awaaz E2E.app,
# com.razah.awaaz.e2e.dev, a Dev build under its own id that only runs with --e2e <folder>, for
# script/e2e.sh. AWAAZ_DIST_DIR puts the app in another
# folder than dist/, and AWAAZ_SCRATCH_PATH gives swift build its own scratch path.
set -euo pipefail

PRODUCT="Awaaz"
# The crash relaunch helper, in Contents/Helpers; the app starts it at launch.
HELPER="AwaazRelaunch"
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
# shellcheck source=script/signing.sh
source "$ROOT_DIR/script/signing.sh"
RESOURCES_DIR="$ROOT_DIR/Resources"
DIST_DIR="${AWAAZ_DIST_DIR:-$ROOT_DIR/dist}"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"

# Parakeet Unified, the engine for English in both apps, put once into the model folder on
# this Mac and copied into the bundle below, so the app never downloads it: the published
# decoder, joint and vocabulary, and the shared encoder (script/unified-shared.sh). Every other
# language is Apple's. AWAAZ_NO_MODELS=1 skips them for a quick build: Apple's recognizer hears
# every take.
MODELS_DIR="${AWAAZ_MODELS_DIR:-$HOME/Library/Application Support/awaaz/models}"
UNIFIED="parakeet-unified-en-0.6b"
if [ "${AWAAZ_NO_MODELS:-0}" = "1" ]; then
  echo "==> AWAAZ_NO_MODELS=1, building without the Parakeet models"
else
  "$ROOT_DIR/script/fetch-models.sh" unified
  "$ROOT_DIR/script/unified-shared.sh"
fi

# AWAAZ_SANITIZE=address (or thread) builds Dev with that sanitizer, to catch a memory bug
# where it happens rather than where it crashes; script/run.sh sends the sanitizer's report to
# ~/Library/Logs/awaaz-dev-sanitizer.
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
BIN_DIR="$(swift build -c "$CONFIG" "${BUILD_FLAGS[@]+"${BUILD_FLAGS[@]}"}" --show-bin-path)"

echo "==> assemble $APP_BUNDLE"
rm -rf "$APP_BUNDLE"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Helpers" "$CONTENTS/Resources"
cp "$BIN_DIR/$PRODUCT" "$CONTENTS/MacOS/$APP_NAME"
chmod +x "$CONTENTS/MacOS/$APP_NAME"
cp "$BIN_DIR/$HELPER" "$CONTENTS/Helpers/$HELPER"
chmod +x "$CONTENTS/Helpers/$HELPER"

# SwiftPM resource bundles, if any target declares resources.
for bundle in "$BIN_DIR"/*.bundle; do
  [ -d "$bundle" ] || continue
  cp -R "$bundle" "$CONTENTS/Resources/"
done

# Dynamic frameworks from binary dependencies land next to the executable; embed and rpath them.
FRAMEWORKS=()
for framework in "$BIN_DIR"/*.framework; do
  [ -d "$framework" ] || continue
  mkdir -p "$CONTENTS/Frameworks"
  cp -R "$framework" "$CONTENTS/Frameworks/"
  FRAMEWORKS+=("$CONTENTS/Frameworks/$(basename "$framework")")
done
# A sanitizer build links the sanitizer's runtime from the toolchain; it ships in Frameworks
# like the rest, since the absolute paths are dropped below.
if [ -n "${AWAAZ_SANITIZE:-}" ]; then
  RUNTIME="libclang_rt.${AWAAZ_SANITIZE/address/asan}_osx_dynamic.dylib"
  RUNTIME="${RUNTIME/thread/tsan}"
  FOUND="$(find "$(dirname "$(xcrun --find swiftc)")/../lib" -name "$RUNTIME" | head -1)"
  mkdir -p "$CONTENTS/Frameworks"
  cp "$FOUND" "$CONTENTS/Frameworks/"
  FRAMEWORKS+=("$CONTENTS/Frameworks/$RUNTIME")
fi
if [ "${#FRAMEWORKS[@]}" -gt 0 ]; then
  # Drop the absolute rpaths SwiftPM baked in (they point into .build and would let the app load
  # an unsigned copy under library validation) and resolve through the bundle instead. The
  # helper too: a sanitizer build links the runtime into it as well.
  for BINARY in "$CONTENTS/MacOS/$APP_NAME" "$CONTENTS/Helpers/$HELPER"; do
    for rpath in $(otool -l "$BINARY" | awk '/LC_RPATH/{getline; getline; print $2}' | grep '^/' || true); do
      install_name_tool -delete_rpath "$rpath" "$BINARY"
    done
    install_name_tool -add_rpath "@executable_path/../Frameworks" "$BINARY"
  done
fi

# Only what runs goes in the bundle. A prebuilt framework ships for Intel as well and with what
# only a compiler reads (headers, module interfaces, docs): GRDB was 24 MB, 4 of them used. The
# executables lose their debug info but keep their function names, from which a crash report
# names its cause (CrashNotice, script/crashes.sh); stripping those as well saved 11 MB more.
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
  strip -S "$CONTENTS/MacOS/$APP_NAME" "$CONTENTS/Helpers/$HELPER"
fi

if [ "${AWAAZ_NO_MODELS:-0}" != "1" ]; then
  echo "==> bundling $UNIFIED"
  bundled="$CONTENTS/Resources/Models/$UNIFIED"
  mkdir -p "$bundled"
  # Both apps carry one Unified latency, UnifiedLatency.standard (1.12 s), its own 563 MB file:
  # the shared encoder's streaming function is 0.64 s, the default before 2026-10-22, until it
  # is rebuilt with 1.12 s.
  parts="parakeet_unified_decoder.mlmodelc parakeet_unified_joint_decision_single_step.mlmodelc vocab.json metadata.json config.json parakeet_unified_encoder_streaming_70_7_7_int8.mlmodelc"
  for part in $parts; do
    # A clone on APFS, so the bundle costs no extra disk; a plain copy elsewhere.
    cp -Rc "$MODELS_DIR/$UNIFIED/$part" "$bundled/" 2>/dev/null ||
      cp -R "$MODELS_DIR/$UNIFIED/$part" "$bundled/"
  done
  # The shared encoder under the offline encoder's name, so FluidAudio's whole-take pass loads
  # its default function unchanged; the live engine asks for streaming_70_7_1 by name at 0.64 s.
  cp -Rc "$MODELS_DIR/$UNIFIED-shared" "$bundled/parakeet_unified_encoder_int8.mlmodelc" 2>/dev/null ||
    cp -R "$MODELS_DIR/$UNIFIED-shared" "$bundled/parakeet_unified_encoder_int8.mlmodelc"
fi

BUILD_NUMBER="$(git -C "$ROOT_DIR" rev-list --count HEAD 2>/dev/null || echo 1)"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD_NUMBER/" \
  -e "s/__BUNDLE_ID__/$BUNDLE_ID/" -e "s/__NAME__/$APP_NAME/" -e "s/__EXECUTABLE__/$APP_NAME/" \
  "$RESOURCES_DIR/Info.plist" > "$CONTENTS/Info.plist"
# The commit the build came from, marked dirty when the tree had changes, so the installed app
# can always be traced back.
COMMIT="$(git -C "$ROOT_DIR" rev-parse --short HEAD 2>/dev/null || echo unknown)"
if [ -n "$(git -C "$ROOT_DIR" status --porcelain 2>/dev/null)" ]; then COMMIT="$COMMIT-dirty"; fi
plutil -insert AwaazCommit -string "$COMMIT" "$CONTENTS/Info.plist"
plutil -lint "$CONTENTS/Info.plist" >/dev/null

# Each app has its own icon (Awaaz Dev.icns, Awaaz E2E.icns), so neither passes for Awaaz in the
# Dock or Finder.
cp "$RESOURCES_DIR/Icons/$APP_NAME.icns" "$CONTENTS/Resources/AppIcon.icns"

# Key custody defaults to the Secure Enclave, which needs no profile. AWAAZ_KEYCHAIN=1 opts in to
# keychain custody; its access group entitlement only signs when a provisioning profile grants it.
ENTITLEMENTS="$RESOURCES_DIR/$PRODUCT.entitlements"
PROFILE="$RESOURCES_DIR/embedded.provisionprofile"
if [ "${AWAAZ_KEYCHAIN:-0}" = "1" ] && [ "$FLAVOR" != "prod" ]; then
  echo "error: AWAAZ_KEYCHAIN=1 needs the prod flavor, the profile is for com.razah.awaaz" >&2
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

# The E2E app, and only it, lets a debugger or `leaks` attach, for the E2E leak check: the
# hardened runtime refuses task_for_pid otherwise, even to its own user.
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
codesign --force --sign "$IDENTITY" --identifier "$BUNDLE_ID" --options runtime \
  --timestamp=none --entitlements "$ENTITLEMENTS" "$APP_BUNDLE"
codesign --verify --strict --verbose=1 "$APP_BUNDLE"
codesign -dv --entitlements - "$APP_BUNDLE"
echo "==> built $APP_BUNDLE"
