#!/bin/bash
# The real muting code, old and new, against a virtual output that Awaaz counts as headphones.
set -uo pipefail
O=out; mkdir -p $O/bin; cd "$(dirname "$0")/.."
A=Sources/AwaazAudio
app() { # name bundle-id source...
  local d="$O/bin/$1.app/Contents"; mkdir -p "$d/MacOS"; local name=$1 id=$2; shift 2
  xcrun swiftc -swift-version 6 -enable-upcoming-feature NonisolatedNonsendingByDefault -O -o "$d/MacOS/$name" "$@" 2>&1 | grep -E "error" ; 
  printf '<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleExecutable</key><string>%s</string><key>CFBundleIdentifier</key><string>%s</string><key>CFBundlePackageType</key><string>APPL</string><key>LSUIElement</key><true/><key>NSMicrophoneUsageDescription</key><string>probe</string><key>NSAudioCaptureUsageDescription</key><string>probe</string></dict></plist>' "$name" "$id" > "$d/Info.plist"
  codesign --force --sign - "$O/bin/$name.app" 2>/dev/null
}
mkdir -p $O/new $O/old
cp probe/mute-new.swift $O/new/main.swift; cp $A/OtherAudioMuter.swift $A/AudioProperty.swift $A/Log.swift $O/new/
cp probe/mute-old.swift $O/old/main.swift; cp $A/AudioProperty.swift $A/Log.swift $O/old/
git show "$OLD":$A/OtherAudioMuter.swift > $O/old/OtherAudioMuter.swift
app MuteNew com.example.mute.new $O/new/*.swift
app MuteOld com.example.mute.old $O/old/*.swift
app Video com.example.video probe/player.swift
app Call com.example.call probe/player.swift
app Voice com.example.voice probe/player.swift
xcrun swiftc -O -o $O/bin/rec probe/rec.swift
xcrun swiftc -O -o $O/bin/ax probe/ax.swift
python3 probe/tcc.py com.example.mute.new com.example.mute.old com.example.call com.example.video com.example.voice /bin/bash
ps -o pid,ppid,comm -p $$ ; P=$$; while [ "${P:-1}" -gt 1 ]; do P=$(ps -o ppid= -p $P | tr -d ' '); ps -o pid=,comm= -p $P; done
sox -n -r 48000 -c 2 $O/video.wav synth 2 sine 440 gain -12
sox -n -r 48000 -c 2 $O/call.wav synth 2 sine 1000 gain -12
SwitchAudioSource -t output -s "BlackHole 2ch"; SwitchAudioSource -t input -s "BlackHole 16ch"
$O/bin/rec > $O/devices.txt; cat $O/devices.txt
[ -z "${ONLY_TOOLS:-}" ] || exit 0
probe/allow.sh & allow=$!; trap 'kill $allow' EXIT
case_() { # name muter players...
  local n=$1 m=$2 wait=3.5 len=13; shift 2; echo "== $n"
  [[ " $* " == *" chrome"* ]] && { wait=14; len=24; }
  $O/bin/rec "BlackHole 2ch" $len $O/$n.f32 > $O/$n.rec.txt & local rec=$!
  sleep 1
  for p in "$@"; do
    case $p in
      video) $O/bin/Video.app/Contents/MacOS/Video $O/video.wav --loop --seconds $((len-2)) > $O/$n.video.txt 2>&1 & ;;
      call) $O/bin/Call.app/Contents/MacOS/Call $O/call.wav --loop --mic --seconds $((len-2)) > $O/$n.call.txt 2>&1 & ;;
      chrome) open -g -na "Google Chrome" --args --user-data-dir="$PWD/$O/chrome-$n" --no-first-run --no-default-browser-check --use-mock-keychain --autoplay-policy=no-user-gesture-required "file://$PWD/$O/video.html" & ;;
    esac
  done
  sleep $wait; screencapture -x $O/$n.png & sleep 1
  open -W -g --stdout "$PWD/$O/$n.mute.txt" --stderr "$PWD/$O/$n.mute.err" "$O/bin/$m.app" --args 3 us.zoom.xos
  wait $rec; pkill -f "user-data-dir=$PWD/$O/chrome-$n" 2>/dev/null; sleep 1
  cat $O/$n.*.txt | cut -c1-900
  local start rate press release
  start=$(awk '/^start/{print $2}' $O/$n.rec.txt); rate=$(awk '/rate/{print $NF}' $O/$n.rec.txt)
  press=$(awk '/^press/{print $2}' $O/$n.mute.txt); release=$(awk '/^release/{print $2}' $O/$n.mute.txt)
  python3 -I probe/sound.py $O/$n.f32 "$rate" "$start" $O/$n.levels.txt video=440 call=1000 -- begin=$(python3 -c "print($press-1.6)") press="$press" release="$release" | tee $O/$n.summary.txt
}
echo '<title>A video</title><body><video id=v autoplay loop controls src="video.mp4"></video>' > $O/video.html
ffmpeg -loglevel error -y -f lavfi -i testsrc=size=640x360:rate=30 -i $O/video.wav -shortest -c:v libx264 -pix_fmt yuv420p -c:a aac -t 2 $O/video.mp4 || echo "no ffmpeg"
echo "== the permission question, answered like a person would"
"$O/bin/Video.app/Contents/MacOS/Video" $O/video.wav --loop --seconds 25 > /dev/null & 
sleep 1; for m in MuteOld MuteNew; do open -W -g "$O/bin/$m.app" --args 8; done; wait $!
echo "== Chrome's first launch"
sudo xattr -dr com.apple.quarantine "/Applications/Google Chrome.app"
open -g -na "Google Chrome" --args --user-data-dir="$PWD/$O/chrome-warm" --no-first-run --no-default-browser-check --use-mock-keychain about:blank &
sleep 40; screencapture -x $O/chrome-warm.png & sleep 2; pkill -f chrome-warm; sleep 2
if [ -n "${GAPS:-}" ]; then
  $O/bin/rec "BlackHole 2ch" 325 $O/gaps.f32 > $O/gaps.rec.txt & rec=$!
  $O/bin/Call.app/Contents/MacOS/Call $O/call.wav --loop --mic --seconds 322 > $O/gaps.call.txt 2>&1 &
  open -g -na "Google Chrome" --args --user-data-dir="$PWD/$O/chrome-gaps" --no-first-run --no-default-browser-check --use-mock-keychain --autoplay-policy=no-user-gesture-required "file://$PWD/$O/video.html" &
  sleep 20; screencapture -x $O/gaps.png; top -l 2 -n 8 -o cpu | tail -12 > $O/gaps.top.txt
  open -W -g --stdout "$PWD/$O/gaps.mute.txt" --stderr "$PWD/$O/gaps.mute.err" "$O/bin/MuteNew.app" --args 3 --many 22
  wait $rec; pkill -f chrome-gaps; sleep 1; cat $O/gaps.*.txt | cut -c1-200; rm -rf $O/chrome-*; exit 0
fi
if [ -z "${CHROME_ONLY:-}" ]; then
case_ old-video MuteOld video
case_ new-video MuteNew video
case_ new-video-call MuteNew video call
fi
case_ old-chrome MuteOld chrome
case_ new-chrome MuteNew chrome
case_ new-chrome-call MuteNew chrome call
case_ new-call-only MuteNew call
log show --last 6m --style compact --predicate 'subsystem BEGINSWITH "com.example" OR (process == "tccd" AND eventMessage CONTAINS "com.example")' > $O/log.txt
grep -i "other audio" $O/log.txt | cut -c1-240
rm -rf $O/chrome-*
