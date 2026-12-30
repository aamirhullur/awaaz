#!/usr/bin/env bash
# Runs Awaaz-Blood.app on GitHub's Mac the way a person would, and keeps what it printed and drew.
#   blood/scripts/ci-app.sh OUT_FOLDER MODEL_FOLDER [SPEAKER_MODEL_FOLDER]
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "ci-app.sh runs on GitHub's runners only" >&2; exit 2; }
mkdir -p "$1"
out="$(cd "$1" && pwd)"
models="$2"
speakers="${3:-}"
work="$(mktemp -d)"
if [ -n "$speakers" ] && [ -f "$speakers/plda-parameters.json" ]; then
  # bundle.sh takes them from here, as the Swift app's build does.
  mkdir -p "$here/../Resources/Models"
  rm -rf "$here/../Resources/Models/speaker-diarization"
  cp -R "$speakers" "$here/../Resources/Models/speaker-diarization"
  speakers="$work/Awaaz-Blood.app/Contents/Resources/Models/speaker-diarization"
else
  echo "no speaker models: the call's lines stay unsorted" >&2
  speakers=""
fi
"$here/scripts/bundle.sh" "$work" --opt 3 2>&1 | tail -30 | tee "$out/bundle.txt"
app="$work/Awaaz-Blood.app/Contents/MacOS/Awaaz-Blood"
ls -l "$app" | tee -a "$out/bundle.txt"
say -v Samantha -o "$work/one.wav" --data-format=LEI16@16000 "Could we move the review to Thursday morning instead?"
say -v Samantha -o "$work/two.wav" --data-format=LEI16@16000 "Remember to water the ferns before the weekend."

# A call of two voices that take turns, and the person's own words at its start.
other=Fred
for voice in Moira Karen Tessa; do
  if say -v '?' | grep -q "^$voice "; then other="$voice"; fi
done
echo "the call's voices: Daniel and $other"
say -v Samantha -o "$work/you.wav" --data-format=LEI16@16000 "Hi, can you hear me all right? [[slnc 3000]] Great. Shall we start with the release date?"
turn=0
while IFS='|' read -r voice words; do
  turn=$((turn + 1))
  say -v "$voice" -o "$work/turn$turn.wav" --data-format=LEI16@16000 "$words"
done <<T
Daniel|[[slnc 3000]] Yes, loud and clear. I have the plan in front of me, and most of the work for the beta is finished now.
$other|[[slnc 800]] Hello everyone. I looked at the numbers this morning, and the new version starts twice as fast as the old one.
Daniel|[[slnc 800]] That is very good news. I think we can ship the beta on the twentieth, if the last two problems are fixed by Friday.
$other|[[slnc 800]] I can take both of them. The first one is small, and the second one needs a day of careful testing.
Daniel|[[slnc 800]] Perfect. Then let us meet again on Monday and decide about the announcement together.
T
python3 -I - "$work/call.wav" "$work"/turn[1-5].wav <<'P'
import sys, wave
with wave.open(sys.argv[1], "wb") as out:
    for number, path in enumerate(sys.argv[2:]):
        with wave.open(path, "rb") as turn:
            if number == 0:
                out.setparams(turn.getparams())
            out.writeframes(turn.readframes(turn.getnframes()))
P
call_ms="$(python3 -I -c 'import sys, wave; w = wave.open(sys.argv[1]); print(w.getnframes() * 1000 // w.getframerate())' "$work/call.wav")"
echo "the call lasts $call_ms ms"

cat > "$work/steps" <<S
wait-for model within 180000
say $work/one.wav
press
wait-for listening
wait 2500
screenshot $out/pill.png pill
wait 2500
release
wait-for stored 1 within 30000
open takes
wait-for window
wait 700
see Could we move
screenshot $out/takes.png
say $work/two.wav
press
wait 4000
release
wait-for stored 2 within 30000
see Remember to water
click Today
wait 500
screenshot $out/today.png
click Dictionary
wait 500
click Add a word
wait 500
screenshot $out/add-word.png
key escape
wait 300
screenshot $out/dictionary.png
click Settings
wait 500
screenshot $out/settings.png
click Keys
wait 300
screenshot $out/settings-keys.png
click Privacy
wait 500
screenshot $out/privacy.png
click Takes
key cmd+f
type ferns
wait 700
screenshot $out/search.png
meeting hear call $work/call.wav
meeting hear you $work/you.wav
meeting start
wait-for recording
meeting panel
wait-for lines 2 within 40000
screenshot $out/panel.png meeting
wait $call_ms
meeting stop
wait-for sorted within 90000
click Meetings
wait 700
screenshot $out/meetings.png
click Parley
wait 700
screenshot $out/meeting.png
see Speaker 1
see Speaker 2
quit
S
# The shortcut is pressed on the Mac's own keyboard and reaches the app through the system. Its text goes to the Mac's clipboard.
cat > "$work/shortcut.steps" <<S
wait-for model within 180000
say $work/one.wav
press
wait 5000
release
wait-for stored 1 within 30000
wait 1500
clipboard something else
wait-for clipboard something else
press-keys ctrl+opt+shift+c
wait-for clipboard Could we move within 5000
wait 300
screenshot $out/shortcut-pill.png pill
quit
S

failed=0
# One run of the app: its name, its script, its flags. One that fails or hangs stops no other.
play() {
  local name="$1" steps="$2" status=0
  shift 2
  echo "=== $name"
  "$app" --e2e "$work/$name" --e2e-steps "$steps" "$@" > "$out/$name.jsonl" 2> "$out/$name.err" &
  local pid=$!
  # What it leaves behind must not hold the job's output open.
  ( sleep 270; kill -9 "$pid" ) > /dev/null 2>&1 &
  local watchdog=$!
  wait "$pid" || status=$?
  kill "$watchdog" 2> /dev/null || true
  cat "$out/$name.jsonl"
  head -c 6000 "$out/$name.err"
  echo "=== $name: exit $status, $(grep -c '"ok":false' "$out/$name.jsonl" || true) failed"
  if [ "$status" -ne 0 ]; then failed=1; fi
}

# Waits until a run has said this, 200 seconds at most.
after() {
  for _ in $(seq 1000); do
    if grep -qF "$2" "$out/$1.jsonl" 2> /dev/null; then return 0; fi
    sleep 0.2
  done
  return 1
}

( if after app '"step":"click Dictionary"'; then screencapture -x "$out/screen.png"; fi ) > /dev/null 2>&1 &
play app "$work/steps" --e2e-models "$models" ${speakers:+--e2e-speaker-models "$speakers"}
play shortcut "$work/shortcut.steps" --e2e-models "$models" --e2e-reads-focus --e2e-real-key
echo "the Mac's clipboard: $(pbpaste | head -c 300)"
echo "=== every step that failed"
grep -H '"ok":false' "$out"/*.jsonl || echo none
exit "$failed"
