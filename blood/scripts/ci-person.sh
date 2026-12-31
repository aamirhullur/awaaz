#!/usr/bin/env bash
# Uses Awaaz-Blood.app on GitHub's Mac as a person does: opened from its folder with no flag, by the text on the screen, the pointer and the keyboard.
#   blood/scripts/ci-person.sh OUT_FOLDER SPEAKER_MODEL_FOLDER
# It leaves the app zipped beside OUT_FOLDER for the person to download. One step that fails stops no other; any fails the run.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "ci-person.sh runs on GitHub's runners only" >&2; exit 2; }
mkdir -p "$1"
out="$(cd "$1" && pwd)"
speakers="${2:-}"
id="com.razah.awaaz.blood"
data="$HOME/Library/Application Support/Awaaz-Blood"
work="$(mktemp -d /private/tmp/person.XXXXXX)"
if [ -f "$speakers/plda-parameters.json" ]; then
  mkdir -p "$here/../Resources/Models"
  rm -rf "$here/../Resources/Models/speaker-diarization"
  cp -R "$speakers" "$here/../Resources/Models/speaker-diarization"
fi
"$here/scripts/bundle.sh" "$work/built" --opt 3 2>&1 | tail -8 || exit 1
ditto -c -k --keepParent "$work/built/Awaaz-Blood.app" "$out/../Awaaz-Blood.zip"
mkdir -p "$HOME/Applications"
ditto -x -k "$out/../Awaaz-Blood.zip" "$HOME/Applications"
app="$HOME/Applications/Awaaz-Blood.app"
wants="$(plutil -extract LSMinimumSystemVersion raw "$app/Contents/Info.plist")"
if [ "$(sw_vers -productVersion | cut -d. -f1)" -lt "${wants%%.*}" ]; then
  echo "this Mac's macOS is older than the app asks for, so this copy asks for less"
  plutil -replace LSMinimumSystemVersion -string 26.0 "$app/Contents/Info.plist"
  codesign --force --sign - --identifier "$id" --timestamp=none "$app"
fi
swiftc -O "$here/scripts/person.swift" -o "$work/person" || exit 1

failed=0
number=0
part() { echo; echo "=== $1"; }
person() { "$work/person" "$@" 2> /dev/null || { failed=$((failed + 1)); echo "  ^ $*"; return 1; }; }
shot() {
  number=$((number + 1))
  screencapture -x -m "$out/$(printf '%02d' "$number")-$1.png"
  echo "  picture $(printf '%02d' "$number")-$1"
}
check() { if "${@:2}"; then echo "  ok: $1"; else failed=$((failed + 1)); echo "  NO: $1"; fi; }
runs() { pgrep -f "Awaaz-Blood.app/Contents/MacOS/Awaaz-Blood" > /dev/null; }
start() { open --stdout "$out/app.out" --stderr "$out/app-$number.err" "$app" "$@"; sleep 3; }
allow() {
  local db="/Library/Application Support/com.apple.TCC/TCC.db"
  if [ "$1" = Microphone ]; then db="$HOME$db"; fi
  # Who the app is, as its signature says.
  codesign -d -r- "$app" 2> /dev/null | sed -n 's/^.*designated => //p' > "$work/who"
  csreq -r "=$(cat "$work/who")" -b "$work/who.bin"
  sudo sqlite3 "$db" "INSERT OR REPLACE INTO access (service,client,client_type,auth_value,auth_reason,auth_version,csreq,flags,indirect_object_identifier) VALUES('kTCCService$1','$id',0,2,4,1,X'$(xxd -p "$work/who.bin" | tr -d '\n')',0,'UNUSED')" || echo "  not granted: $1"
  sudo sqlite3 "$db" "SELECT service,client,client_type,auth_value,auth_reason,auth_version,length(csreq),flags FROM access WHERE service='kTCCService$1'"
}
# Says a sentence out loud into the Mac's input between two taps of the key, which is how a new install listens.
dictate() {
  "$work/person" tap ropt
  sleep 1
  [ -z "${2:-}" ] || shot "$2"
  say -v Samantha "$1"
  sleep 0.6
  "$work/person" tap ropt
}
# Waits until the pill has written what it heard, and says how long that took: a shared Mac can be slow.
landed() {
  local from=$SECONDS
  person gone "Writing" 30
  echo "  written after about $((SECONDS - from)) s"
  sleep 1
}

part "The Mac"
sw_vers -productVersion
csrutil status || true
# The Mac has no microphone: what one program plays into this device, another hears from it.
brew install --quiet blackhole-2ch switchaudio-osx tesseract 2>&1 | tail -3
sudo killall coreaudiod
sleep 4
SwitchAudioSource -a || true
SwitchAudioSource -t input -s "BlackHole 2ch" 2>&1 || true
SwitchAudioSource -t output -s "BlackHole 2ch" 2>&1 || true
osascript -e "set volume output volume 100" 2>&1 || true
defaults write com.apple.TextEdit NSShowAppCentricOpenPanelInsteadOfUntitledFile -bool false
rm -rf "$data"

part "First start, opened as a person opens it"
start
check "it runs" runs
shot start
runs || exit 1
"$work/person" texts
[ -n "$("$work/person" texts)" ] || { echo "the screen cannot be read here" >&2; exit 1; }
# macOS asks for the sound of other apps first, as it does for the Swift app.
person click "Allow"
sleep 1
person see "Set up" 15
person click "Set up"
person see "Two permissions"
shot permissions
part "The microphone is allowed when macOS asks"
person click "Allow"
sleep 2
shot microphone-asked
# The dialog's own Allow stands beside its Don't Allow; the page behind has buttons of that name too.
person right-of "t Allow" 174
sleep 2
shot microphone-allowed
part "Accessibility: its button, then the switch of System Settings, which needs a password here"
person click "Allow"
sleep 3
shot accessibility-asked
person click "Open System Settings"
sleep 3
shot accessibility-settings
allow Accessibility
sudo killall tccd 2> /dev/null
sleep 2
# macOS tells a running app of the switch, but not of a grant written like this, so it starts anew.
pkill -f "MacOS/Awaaz-Blood"
pkill -x "System Settings"
sleep 2
start
person click "Set up"
person see "Two permissions"
shot permissions-given
person click "Continue"
if ! person see "Your key" 5; then
  # What macOS says itself, after a change of the grants.
  "$work/person" texts
fi
shot key

part "Setup: another key"
person click "Choose another key"
sleep 0.5
person see "press keys" 5
shot key-asks
"$work/person" down rcmd
sleep 0.4
shot key-held
person gone "press keys" 4
"$work/person" up rcmd
sleep 1
shot key-recorded
"$work/person" texts
part "Setup: back to Right Option"
person click "Choose another key"
sleep 0.5
"$work/person" down ropt
sleep 0.4
"$work/person" up ropt
sleep 1
shot key-back
person see "Right Option" 5
person click "Continue"
sleep 1
shot try
part "The English model comes by itself"
for _ in $(seq 100); do
  if [ -n "$(find "$data/models" -name vocab.json 2> /dev/null)" ]; then break; fi
  sleep 2
done
find "$data" -maxdepth 3 | head -20
sleep 20
part "Setup: try it"
person click-at 512 253
sleep 0.5
dictate "Hold a key and say it." try-listening
person see "say it" 15
sleep 2
shot try-landed
"$work/person" texts
person click "Done" || person click "Open Takes"
sleep 2
shot done

part "The history is kept"
check "no error in the log" test -z "$(grep -h "store did not open" "$out"/app-*.err)"
ls -la "$data"
grep -h "store opened\|enclave" "$out"/app-*.err

part "Into another app"
open -a TextEdit
sleep 4
dictate "Could we move the review to Thursday morning instead?" textedit-listening
landed
shot textedit
"$work/person" tap cmd+a
"$work/person" tap cmd+c
sleep 0.5
wrote="$(pbpaste | head -c 500)"
echo "  TextEdit has: $wrote"
check "the words are in TextEdit" grep -qi "review to thursday" <<< "$wrote"

part "The menu bar"
person click "Blood"
sleep 1
shot menu
person see "Quit Awaaz-Blood" 5
check "no raw error in the menu" test -z "$("$work/person" texts | grep -i "unavailable\|Error\.")"
person click "Takes..." || "$work/person" tap escape
sleep 2
shot takes
person see "review to Thursday" 8
# Setup's own box took its words as any other app's does.
person gone "Did not land" 2

part "Every page"
for page in Meetings Dictionary Today Privacy; do
  person click "$page"
  sleep 1
  shot "page-$page"
done
part "Every tab of Settings"
person click "Settings"
sleep 1
"$work/person" texts
for tab in General Microphone Models History Keys; do
  if "$work/person" click "$tab"; then sleep 1; shot "settings-$tab"; fi
done
part "A shortcut is recorded in Settings"
person click "Keys"
sleep 1
person click "Record Shortcut" || "$work/person" texts
sleep 0.5
shot shortcut-asks
"$work/person" tap ctrl+opt+k
sleep 1
shot shortcut-recorded
"$work/person" texts

part "The dictation key is changed in Settings"
person click "right option"
sleep 0.5
"$work/person" down rcmd
sleep 0.3
shot dictate-key-held
"$work/person" up rcmd
person see "right command"
shot dictate-key-changed
part "Holding the key instead of tapping it, in another app"
person click "Tap to start and stop"
sleep 1
shot holds
open -a TextEdit
sleep 2
"$work/person" tap right
"$work/person" down rcmd
sleep 1
say -v Samantha "The picnic starts at noon near the lake." &
sleep 1.2
shot pill-while-held
wait
sleep 0.6
"$work/person" up rcmd
sleep 0.4
shot pill-after
landed
shot held-landed
"$work/person" tap cmd+a
"$work/person" tap cmd+c
sleep 0.5
wrote="$(pbpaste | head -c 500)"
echo "  TextEdit has: $wrote"
check "the held take is in TextEdit" grep -qi "picnic starts at noon" <<< "$wrote"

part "Quit from the menu"
person click "Blood"
sleep 1
person click "Quit Awaaz-Blood"
sleep 3
check "it has quit" test -z "$(pgrep -f 'MacOS/Awaaz-Blood')"

part "While the normal Awaaz is open"
other="$work/Normal.app"
mkdir -p "$other/Contents/MacOS"
echo 'import AppKit; let a = NSApplication.shared; a.setActivationPolicy(.accessory); a.run()' > "$work/main.swift"
swiftc "$work/main.swift" -o "$other/Contents/MacOS/Normal"
plutil -create xml1 "$other/Contents/Info.plist"
for pair in CFBundleIdentifier=com.razah.awaaz CFBundleExecutable=Normal CFBundleName=Normal CFBundlePackageType=APPL; do plutil -insert "${pair%%=*}" -string "${pair#*=}" "$other/Contents/Info.plist"; done
codesign --force --sign - "$other"
open "$other"
sleep 2
start
shot normal-open
person see "normal Awaaz is open" 8
person click "Keep Normal Awaaz"
sleep 3
check "the Blood app has left" test -z "$(pgrep -f 'MacOS/Awaaz-Blood')"
check "the normal one still runs" pgrep -f "Normal.app/Contents/MacOS/Normal"
start
person click "Quit Normal Awaaz"
sleep 3
check "the normal one has quit" test -z "$(pgrep -f 'Normal.app/Contents/MacOS/Normal')"
check "the Blood app runs" runs
part "The second start has the history"
person click "Blood"
sleep 1
person click "Takes..."
sleep 2
shot second-start
person see "review to Thursday" 8

part "What the app said"
for one in "$out"/app*.err "$out/app.out"; do echo "--- $(basename "$one")"; head -c 9000 "$one"; done
pkill -f "MacOS/Awaaz-Blood"
echo
echo "=== $failed steps failed"
[ "$failed" -eq 0 ]
