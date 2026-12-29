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

cat > "$work/steps" <<S
wait-for model within 120000
say $work/one.wav
press
wait-for listening
wait 2000
screenshot $out/pill.png pill
wait 2500
release
wait-for stored 1 within 20000
open takes
wait-for window
wait 700
screenshot $out/takes.png
say $work/two.wav
press
wait 4000
release
wait-for stored 2 within 20000
wait 700
screenshot $out/takes-two.png
page today
wait 500
screenshot $out/today.png
page dictionary
wait 500
screenshot $out/dictionary.png
page settings
wait 500
screenshot $out/settings.png
page takes
type ferns
wait 700
screenshot $out/search.png
quit
S
status=0
"$app" --e2e "$work/run" --e2e-models "$models" --e2e-steps "$work/steps" > "$out/app.jsonl" 2> "$out/app.err" &
pid=$!
( sleep 24; screencapture -x "$out/screen.png" ) &
wait "$pid" || status=$?
echo "exit $status" | tee -a "$out/app.jsonl"
cat "$out/app.jsonl"
head -c 6000 "$out/app.err"
exit "$status"
