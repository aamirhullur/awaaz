#!/bin/bash
# A real take in the built app: real microphone path, real speech model, real muting.
set -uo pipefail
cd "$(dirname "$0")/.."; mkdir -p out/take
python3 probe/voice.py out/take
SwitchAudioSource -t output -s "BlackHole 16ch"; SwitchAudioSource -t input -s "BlackHole 2ch"
out/bin/rec > out/take/devices.txt; cat out/take/devices.txt
export MIC_UID="$(awk '/BlackHole 2ch/{for(i=1;i<=NF;i++) if($i ~ /_UID$/) print $i}' out/take/devices.txt)"; echo "mic uid $MIC_UID"
python3 probe/tcc.py com.razah.awaaz.e2e.dev com.example.voice > /dev/null
probe/allow.sh & allow=$!; trap 'kill $allow' EXIT
AWAAZ_PROBE="$PWD" script/e2e.sh --i-am-away --allow-skips --filter RealSound; status=$?
cat out/take/typed.txt out/take/marks.txt
for d in headphones microphone; do
  start=$(awk '/^start/{print $2}' out/take/$d.txt); rate=$(awk '/rate/{print $NF}' out/take/$d.txt)
  python3 -I probe/sound.py out/take/$d.f32 "$rate" "$start" out/take/$d.levels.txt video=440 call=1000 -- $(grep -v warmup out/take/marks.txt) | tee out/take/$d.summary.txt
done
exit $status
