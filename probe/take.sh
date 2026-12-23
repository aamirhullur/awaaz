#!/bin/bash
# A real take in the built app: real microphone path, real speech model, real muting.
set -uo pipefail
cd "$(dirname "$0")/.."; mkdir -p out/take
python3 probe/voice.py out/take
export AWAAZ_PROBE_OUT="${PROBE_OUT:-BlackHole 16ch}" AWAAZ_PROBE_MIC="${PROBE_MIC:-BlackHole 2ch}"
SwitchAudioSource -t output -s "$AWAAZ_PROBE_OUT"; SwitchAudioSource -t input -s "$AWAAZ_PROBE_MIC"
out/bin/rec > out/take/devices.txt; cat out/take/devices.txt
export MIC_UID="$(awk -v mic="$AWAAZ_PROBE_MIC" '$0 ~ mic{for(i=1;i<=NF;i++) if($i ~ /_UID$/) print $i}' out/take/devices.txt)"; echo "mic uid $MIC_UID"
python3 probe/tcc.py com.razah.awaaz.e2e.dev com.example.voice > /dev/null
probe/allow.sh & allow=$!; trap 'kill $allow' EXIT
iostat -C -n 0 -w 1 > out/take/cpu.txt 2>&1 & cpu=$!; date +%s > out/take/cpu-start.txt; (while :; do date +%s; vm_stat; sleep 1; done) > out/take/vm.txt 2>&1 & vm=$!; trap 'kill $allow $cpu $vm' EXIT
if [ -n "${BUSY:-}" ]; then # as many busy loops as the Mac has cores, begun once the takes begin
  (until [ -e out/take/headphones.txt ]; do sleep 1; done; sysctl -n hw.ncpu > out/take/busy.txt; for i in $(seq $(sysctl -n hw.ncpu)); do perl -e 'alarm 420; 1 while 1' & done; wait) &
fi
AWAAZ_PROBE="$PWD" script/e2e.sh --i-am-away --allow-skips --filter RealSound; status=$?
cat out/take/typed.txt out/take/marks.txt out/take/calls.txt
if [ -n "${AWAAZ_PROBE_MANY:-}" ]; then exit $status; fi
for d in headphones microphone; do
  start=$(awk '/^start/{print $2}' out/take/$d.txt); rate=$(awk '/rate/{print $NF}' out/take/$d.txt)
  python3 -I probe/sound.py out/take/$d.f32 "$rate" "$start" out/take/$d.levels.txt video=440 call=1000 -- $(grep -v warmup out/take/marks.txt) | tee out/take/$d.summary.txt
done
exit $status
