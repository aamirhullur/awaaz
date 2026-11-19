#!/usr/bin/env bash
# Says which of Awaaz's checks this machine can run, so a session knows what it can prove before
# it changes anything. The session start hook in .claude/settings.json runs it. Awaaz builds only
# on macOS 27 on Apple Silicon with Xcode 27; a cloud or Linux session can edit but prove nothing.
set -uo pipefail

reason=""
if [ "$(uname -s)" != Darwin ]; then
  reason="this is $(uname -s), not macOS"
elif [ "$(uname -m)" != arm64 ]; then
  reason="this Mac is $(uname -m), not Apple Silicon"
elif [ "$(sw_vers -productVersion | cut -d. -f1)" -lt 27 ]; then
  reason="this is macOS $(sw_vers -productVersion), not 27"
elif ! xcrun --find swift >/dev/null 2>&1; then
  reason="Xcode's Swift toolchain is missing"
fi

if [ -n "$reason" ]; then
  echo "Awaaz checks: none can run here ($reason). Edit only, and report every change as not verified, naming the checks it still needs (AGENTS.md, Proving a change)."
  exit 0
fi

echo "Awaaz checks: script/verify.py tests runs here; the sanitizers run nightly in CI and in script/release.sh."
if [ -n "${SSH_CONNECTION:-}" ]; then
  echo "This is an SSH session: the app's window cannot be driven, so nothing can be proven live."
else
  echo "Live proof: the verify-awaaz skill for the window and menu bar, Awaaz Dev for the hotkey and take path."
fi
