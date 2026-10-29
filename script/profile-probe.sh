#!/usr/bin/env bash
# Tries to obtain a Mac Development provisioning profile for com.razah.awaaz with the keychain
# access group entitlement, without the Xcode GUI. Needs the Apple ID for the certificate's team
# signed in under Xcode, Settings, Accounts. Copies the profile to Resources/embedded.provisionprofile.
set -euo pipefail

BUNDLE_ID="com.razah.awaaz"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=script/signing.sh
source "$ROOT_DIR/script/signing.sh"
WORK_DIR="$(mktemp -d -t awaaz-profile-probe)"
PROFILE_DIRS=(
  "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
  "$HOME/Library/MobileDevice/Provisioning Profiles"
)

command -v xcodegen >/dev/null || { echo "error: xcodegen is not installed" >&2; exit 1; }

mkdir -p "$WORK_DIR/Sources"
cat >"$WORK_DIR/Sources/main.swift" <<'SWIFT'
import AppKit

let app = NSApplication.shared
app.run()
SWIFT
cat >"$WORK_DIR/project.yml" <<YAML
name: AwaazProbe
options:
  deploymentTarget:
    macOS: "27.0"
targets:
  AwaazProbe:
    type: application
    platform: macOS
    sources: [Sources]
    entitlements:
      path: AwaazProbe.entitlements
      properties:
        com.apple.security.device.audio-input: true
        keychain-access-groups:
          - \$(AppIdentifierPrefix)$BUNDLE_ID
    info:
      path: Info.plist
      properties:
        LSUIElement: true
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: $BUNDLE_ID
        DEVELOPMENT_TEAM: $TEAM_ID
        CODE_SIGN_STYLE: Automatic
        CODE_SIGN_IDENTITY: Apple Development
        ENABLE_HARDENED_RUNTIME: YES
YAML

echo "==> probe project in $WORK_DIR for team $TEAM_ID"
(cd "$WORK_DIR" && xcodegen generate >/dev/null)
set +e
xcodebuild -allowProvisioningUpdates -project "$WORK_DIR/AwaazProbe.xcodeproj" \
  -scheme AwaazProbe -destination 'platform=macOS' build 2>&1 | grep -E 'error:|warning:.*provision|BUILD'
set -e

FOUND=""
for dir in "${PROFILE_DIRS[@]}"; do
  [ -d "$dir" ] || continue
  for profile in "$dir"/*.provisionprofile; do
    [ -f "$profile" ] || continue
    if security cms -D -i "$profile" 2>/dev/null | grep -q "$TEAM_ID.$BUNDLE_ID"; then
      FOUND="$profile"
    fi
  done
done

if [ -z "$FOUND" ]; then
  echo "==> no profile for $BUNDLE_ID appeared; sign in to the team in Xcode and run again" >&2
  exit 1
fi
cp "$FOUND" "$ROOT_DIR/Resources/embedded.provisionprofile"
echo "==> copied $FOUND to Resources/embedded.provisionprofile"
