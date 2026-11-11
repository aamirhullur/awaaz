#!/usr/bin/env bash
# Read-only: says whether this Mac and checkout are fit to drive Awaaz E2E.app right now.
# Changes nothing: builds nothing, launches nothing, kills nothing.
# Usage: .claude/skills/verify-awaaz/scripts/doctor.sh
# Exit 0 when every check passes, 1 when one fails. WARN lines do not fail it.
set -uo pipefail

ROOT="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"
APP="$ROOT/.build-e2e/dist/Awaaz E2E.app"
BUNDLE_ID="com.razah.awaaz.e2e.dev"
FAIL=0
ok() { echo "OK    $*"; }
warn() { echo "WARN  $*"; }
bad() { echo "FAIL  $*"; FAIL=1; }

echo "checkout: $ROOT"

[ "$(uname -m)" = "arm64" ] && ok "Apple Silicon" || bad "not Apple Silicon ($(uname -m))"
xcrun --find swift >/dev/null 2>&1 && ok "swift toolchain: $(xcrun swift --version 2>/dev/null | head -1)" \
  || bad "no swift toolchain (xcode-select)"

if security find-identity -v -p codesigning 2>/dev/null | grep -q "Apple Development"; then
  ok "an Apple Development signing identity is in the keychain"
else
  bad "no Apple Development signing identity; script/build.sh cannot sign"
fi

# The grants belong to the app that owns this shell (Terminal, T3, an IDE), which every
# process it starts inherits, so a tiny Swift script asks on its behalf.
GRANTS="$(mktemp -t awaaz-grants).swift"
cat > "$GRANTS" <<'EOF'
import AppKit
import ApplicationServices
import CoreGraphics

// Accessibility lists only the windows on the Space in front, so a full-screen app in front
// hides the main window, and every suite but Hotkey, which opens none, fails on its first wait.
var fullScreen = "unknown"
var front = "unknown"
if let app = NSWorkspace.shared.frontmostApplication {
    front = (app.localizedName ?? "unknown").replacingOccurrences(of: " ", with: "_")
    let element = AXUIElementCreateApplication(app.processIdentifier)
    var window: CFTypeRef?
    if AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &window)
        == .success, let window
    {
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(
            window as! AXUIElement, "AXFullScreen" as CFString, &value) == .success
        {
            fullScreen = (value as? Bool) == true ? "true" : "false"
        }
    }
}
print("\(AXIsProcessTrusted()) \(CGPreflightScreenCaptureAccess()) \(fullScreen) \(front)")
EOF
read -r AX SCREEN FULL FRONT < <(xcrun swift "$GRANTS" 2>/dev/null \
  || echo "unknown unknown unknown unknown")
rm -f "$GRANTS"
[ "$AX" = "true" ] && ok "Accessibility granted to this shell's app" \
  || bad "Accessibility not granted to this shell's app (System Settings > Privacy > Accessibility)"
[ "$SCREEN" = "true" ] && ok "Screen Recording granted to this shell's app" \
  || bad "Screen Recording not granted to this shell's app (screenshots will be blank)"
case "$FULL" in
  false) ok "the app in front ($FRONT) is not full screen" ;;
  true) warn "the app in front ($FRONT) is full screen: the Hotkey suite opens no window and runs; every other suite needs the main window and fails with 'the main window opened off screen' (ask the person before those, never change their windows)" ;;
  *) warn "could not tell whether the app in front ($FRONT) is full screen" ;;
esac

if [ -d "$APP" ]; then
  PLIST="$APP/Contents/Info.plist"
  ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$PLIST" 2>/dev/null)"
  BUILT="$(/usr/libexec/PlistBuddy -c 'Print :AwaazCommit' "$PLIST" 2>/dev/null)"
  HEAD="$(git -C "$ROOT" rev-parse --short HEAD)"
  DIRTY=""
  [ -n "$(git -C "$ROOT" status --porcelain -- Sources Resources Package.swift)" ] && DIRTY="-dirty"
  [ "$ID" = "$BUNDLE_ID" ] && ok "bundle id $ID" || bad "bundle id is $ID, want $BUNDLE_ID"
  if [ -n "$(find "$ROOT/Sources" "$ROOT/Resources" "$ROOT/Package.swift" -newer "$PLIST" -print -quit)" ]; then
    warn "app built from $BUILT is older than the sources (HEAD $HEAD$DIRTY); drive.sh rebuilds it"
  else
    ok "app is fresh: built from $BUILT, HEAD $HEAD$DIRTY"
  fi
else
  warn "no $APP yet; drive.sh builds it (about 2 to 10 minutes)"
fi

STRAYS="$(pgrep -f "$APP/Contents/MacOS/" || true)"
[ -z "$STRAYS" ] && ok "no Awaaz E2E process running" \
  || warn "Awaaz E2E already running (pid $STRAYS): another run may be driving it; do not start a second, ask"
if pgrep -f "swift test --scratch-path $ROOT/.build-e2e" >/dev/null; then
  bad "an E2E swift test is already running from this checkout; two runs share the screen and pasteboard"
fi

RUNNING="$(pgrep -lf 'Awaaz Dev.app/Contents/MacOS|/Awaaz.app/Contents/MacOS' | sed 's/^[0-9]* //' | tr '\n' ';' || true)"
[ -n "$RUNNING" ] && echo "INFO  also running, never touched by this skill: $RUNNING"
# Evidence folders are named for the run's moment; SwiftPM keeps its binary artifacts beside them.
LATEST="$(ls -1d "$ROOT"/.build-e2e/artifacts/[0-9]*-[0-9]*/ 2>/dev/null | tail -1)"
[ -n "$LATEST" ] && echo "INFO  latest evidence: $LATEST"

exit "$FAIL"
