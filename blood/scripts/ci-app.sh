#!/usr/bin/env bash
# Runs Awaaz-Blood.app on GitHub's Mac the way a person would, and keeps what it printed and drew.
#   blood/scripts/ci-app.sh OUT_FOLDER MODEL_FOLDER
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "ci-app.sh runs on GitHub's runners only" >&2; exit 2; }
mkdir -p "$1"
out="$(cd "$1" && pwd)"
models="$2"
work="$(mktemp -d)"
"$here/scripts/bundle.sh" "$work" --opt 3 2>&1 | tail -30 | tee "$out/bundle.txt"
app="$work/Awaaz-Blood.app/Contents/MacOS/Awaaz-Blood"
ls -l "$app" | tee -a "$out/bundle.txt"
say -v Samantha -o "$work/one.wav" --data-format=LEI16@16000 "Could we move the review to Thursday morning instead?"
say -v Samantha -o "$work/two.wav" --data-format=LEI16@16000 "Remember to water the ferns before the weekend."

say -v Samantha -o "$work/you.wav" --data-format=LEI16@16000 "Hi, can you hear me all right? [[slnc 3000]] Great. Shall we start with the release date?"
say -v Daniel -o "$work/call.wav" --data-format=LEI16@16000 "[[slnc 3000]] Yes, loud and clear. [[slnc 4000]] I think we can ship the beta on the twentieth."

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
wait 6000
meeting stop
wait-for sorted within 60000
click Meetings
wait 700
screenshot $out/meetings.png
quit
S
status=0
"$app" --e2e "$work/run" --e2e-models "$models" --e2e-steps "$work/steps" > "$out/app.jsonl" 2> "$out/app.err" &
pid=$!
( sleep 40; screencapture -x "$out/screen.png" ) &
wait "$pid" || status=$?
echo "exit $status" | tee -a "$out/app.jsonl"
cat "$out/app.jsonl"
head -c 6000 "$out/app.err"
exit "$status"
