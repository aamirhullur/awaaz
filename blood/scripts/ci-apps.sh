#!/usr/bin/env bash
# Measures the whole Swift app and the whole Blood app side by side on one GitHub Mac.
#   blood/scripts/ci-apps.sh OUT_FOLDER MODEL_FOLDER      after ci-setup.sh; MODEL_FOLDER holds vocab.json
# OUT_FOLDER gets measures.jsonl (every raw sample), report.txt (apps-report.py over it), the build logs and what the apps printed.
# A measure that fails is written down as failed and the rest go on. It leaves with 1 only when an app was not built.
#
# HOW. Both are optimized builds of the same commit, made in one copy of the source and signed ad hoc without model files.
# apps-watch.c starts each and times it from outside, the same way for both, so no number is an app's own. The apps take turns,
# and the one that goes first changes each round. Each keeps an empty store of its own, and both read the same model folder.
# The Swift app is its end-to-end flavor. That one hears a tone and says fixed words, so apps-swift.patch, applied to the copy
# only, gives it a WAV file as the microphone below its own capture code, its real English model, no made-up history, and one
# printed line for "the model is ready" and for each key, as the Blood app's script prints.
#
# WHAT THE NUMBERS SAY, AND WHAT THEY DO NOT
#   The Blood app is not finished (desk/STATUS.txt): fewer pages, a short menu, no calendar, no updates. Size, memory, build time
#     and lines of code would grow with the rest, so a smaller number there is no proof that Blood is smaller for the same app.
#   The runner is a virtual Mac with a 1024 by 768 display. Ratios may carry over to a real Mac; milliseconds do not.
#   bundle, executable   Bytes on disk without model files, which are the same 600 MB for both. Swift's bundle also has a helper
#                        and a command-line tool; Blood's has none. `stripped` drops the local symbols of both.
#   clean build          From empty build folders, dependencies fetched before. Swift builds GRDB with its SQLCipher; Blood's
#                        SQLCipher is a separate C build, listed alone, with its download. Blood also makes its own standard
#                        library here, which Swift's toolchain has ready.
#   incremental build    The words of one menu line changed, then the executable built again, optimized. Not a debug build, which
#                        is what a person waits for most in Swift.
#   launch to item       From posix_spawn until the app itself names its menu bar item through Accessibility, so its loop runs.
#                        `look_ms` beside each sample is how often it looked, so its error. No window of it was ever seen on macOS 27.
#   launch to window     To a window of the app on screen. Not to its content: a window may show before its first frame is drawn.
#   cold                 After `purge`, so the files come from disk. The system's shared library cache stays warm. The very first
#                        launch after the build, with the system's check of the signature and an empty store, is apart.
#   model ready          Until the app says it hears. The first load, when CoreML may prepare the model for this Mac, is apart.
#                        `quiet` is when the process first used under 5% of a core for 2 s: all work of the launch is over.
#   memory               phys_footprint is what Activity Monitor shows and what counts against the process; rss counts shared pages
#                        too. Model weights that are mapped, or held by another process for the Neural Engine, may be in neither.
#   peak in a take       The most seen every 4 ms from the key's press to the text, not the peak of a whole run.
#   idle                 CPU time and wakeups over 30 s from the kernel's counts. No energy: a virtual Mac has no meter.
#   release to text      From the app's line for the key let go to the text in landings.txt, where a pretend field writes it.
#                        `sent` starts a little earlier: at the key sent to Swift, and at the script's line before it for Blood. The
#                        truth is between the two. No real key tap, pasteboard or other app is in it. The key is let go 0.7 s
#                        after the voice ends, so the wait for a last word is not in it either.
#   lines of code        Lines that are not blank or only a comment. Not the same features on both sides.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# What the watcher asks of a process it watches: `METRIC VALUE` lines.
if [ "${1:-}" = --hook ]; then
  pid="$2" name="$3" kept="${APPS_OUT:?}/tools"
  mkdir -p "$kept"
  ps -o rss= -p "$pid" | awk '{ printf "ps_rss_mb %.3f\n", $1 / 1024 }'
  footprint "$pid" > "$kept/footprint-$name.txt" 2>&1 || sudo -n footprint "$pid" > "$kept/footprint-$name.txt" 2>&1
  awk 'match($0, /Footprint: [0-9.]+ [KMG]B/) {
    split(substr($0, RSTART, RLENGTH), part, " ")
    print "footprint_tool_mb", part[2] * (part[3] == "KB" ? 1 / 1024 : part[3] == "GB" ? 1024 : 1); exit }' "$kept/footprint-$name.txt"
  { sudo -n vmmap -w "$pid" || vmmap -w "$pid"; } > "$kept/vmmap.txt" 2> /dev/null
  images="$(awk '/^__TEXT / && match($0, / \/.*/) { print substr($0, RSTART + 1) }' "$kept/vmmap.txt" | sort -u | tee "$kept/images-$name.txt" | wc -l)"
  # The program itself is one of them.
  [ "$images" -gt 1 ] && echo "images $((images - 1))"
  case "$name" in
    *-idle-1 | *-window-open-1)
      sudo -n powermetrics --samplers tasks -n 1 -i 5000 2> /dev/null | grep -E "^Name|Awaaz" > "$kept/powermetrics-$name.txt" ;;
  esac
  exit 0
fi

[ "${GITHUB_ACTIONS:-}" = true ] || { echo "ci-apps.sh runs on GitHub's runners only" >&2; exit 2; }
[ $# -eq 2 ] || { echo "usage: ci-apps.sh OUT_FOLDER MODEL_FOLDER" >&2; exit 64; }
mkdir -p "$1"
out="$(cd "$1" && pwd)"
models="$(cd "$2" && pwd)" || exit 64
export APPS_OUT="$out"
# No new round starts after this many seconds. The builds after the takes may go on longer: the first round of them always
# runs, and the job's step ends at 4500.
budget="${APPS_BUDGET_S:-3000}"
build_budget="${APPS_BUILD_BUDGET_S:-3600}"
launch_rounds="${APPS_LAUNCH_ROUNDS:-5}"
idle_rounds="${APPS_IDLE_ROUNDS:-3}"
model_rounds="${APPS_MODEL_ROUNDS:-3}"
take_rounds="${APPS_TAKE_ROUNDS:-3}"
build_rounds="${APPS_BUILD_ROUNDS:-2}"
idle_ms=30000

data="$out/measures.jsonl"
: > "$data"
# Short, since a socket in the Swift app's folder may have 104 bytes for its path.
work="$(mktemp -d /tmp/apps.XXXXXX)"
# macOS names /tmp by its real path in places.
work="$(cd "$work" && pwd -P)"
copy="$work/copy"
swift_build="$work/swift-build"
watch="$work/apps-watch"

# number APP STATE ROUND METRIC VALUE
number() { printf '{"app":"%s","state":"%s","round":%d,"metric":"%s","value":%s}\n' "$1" "$2" "$3" "$4" "$5" >> "$data"; }
failed() { printf '{"app":"%s","state":"%s","round":%d,"metric":"%s","failed":"%s"}\n' "$1" "$2" "$3" "$4" "$5" >> "$data"; echo "failed: $*"; }
was_over=0
over() { [ "$SECONDS" -gt "$budget" ] && was_over=1; }
# The app that goes first changes each round.
turns() { if [ $(($1 % 2)) = 1 ]; then echo "swift blood"; else echo "blood swift"; fi; }

# timed APP STATE ROUND METRIC FOLDER COMMAND...: seconds by the clock, and of CPU in METRIC_cpu.
timed() {
  local app="$1" state="$2" round="$3" metric="$4" folder="$5" log took
  shift 5
  log="$out/$metric-$app.log"
  if took="$(cd "$folder" && python3 -I -c '
import resource, subprocess, sys, time
began = time.monotonic()
with open(sys.argv[1], "a") as log:
    code = subprocess.call(sys.argv[2:], stdout=log, stderr=log)
used = resource.getrusage(resource.RUSAGE_CHILDREN)
print(f"{time.monotonic() - began:.3f} {used.ru_utime + used.ru_stime:.3f}")
sys.exit(code)' "$log" "$@")"; then
    number "$app" "$state" "$round" "$metric" "${took% *}"
    number "$app" "$state" "$round" "${metric}_cpu" "${took#* }"
    return 0
  fi
  failed "$app" "$state" "$round" "$metric" "the build failed"
  tail -30 "$log"
  return 1
}

{
  sw_vers
  sysctl -n machdep.cpu.brand_string hw.ncpu hw.memsize
  xcrun swift --version 2>&1 | head -1
  blood --version
  git -C "$here" log -1 --format='%H'
} > "$out/machine.txt" 2>&1
cat "$out/machine.txt"

echo "== copy and watcher"
mkdir -p "$copy"
git -C "$here/.." archive HEAD | tar -x -C "$copy"
is_patched=1
patch -p1 -s -d "$copy" < "$here/scripts/apps-swift.patch" || { is_patched=0; failed swift build 1 patch "apps-swift.patch does not fit, so no model and no take"; }
python3 -I "$here/scripts/apps-report.py" --lines "$here/.." >> "$data" || true
xcrun clang -O2 -Wall -o "$watch" "$here/scripts/apps-watch.c" -framework ApplicationServices || { echo "the watcher did not compile" >&2; exit 1; }

echo "== builds"
export BLOOD_CACHE_DIR="$work/blood-cache"
timed blood build 1 sqlcipher_build_s "$copy/blood" scripts/build-sqlcipher.sh ||
  { mkdir -p "$copy/blood/store-cipher/vendor" && cp -R "$here/store-cipher/vendor/lib" "$copy/blood/store-cipher/vendor/"; }
swift_build_command=(swift build -c release --product Awaaz --scratch-path "$swift_build")
blood_build_command=(blood build awaaz.desk.main --opt 3 -o "$work/blood-exe")
(cd "$copy" && swift package --scratch-path "$swift_build" resolve) > "$out/resolve.log" 2>&1
timed swift build 1 clean_build_s "$copy" "${swift_build_command[@]}"
timed blood build 1 clean_build_s "$copy/blood" "${blood_build_command[@]}"
# build.sh builds the package of the current folder, so from anywhere else it is not the patched one.
(cd "$copy" && AWAAZ_FLAVOR=e2e AWAAZ_NO_MODELS=1 AWAAZ_CONFIG=release AWAAZ_SIGN_IDENTITY=- AWAAZ_SCRATCH_PATH="$swift_build" \
  AWAAZ_DIST_DIR="$work/apps" script/build.sh) > "$out/bundle-swift.log" 2>&1 || { failed swift build 1 bundle "script/build.sh failed"; tail -30 "$out/bundle-swift.log"; }
"$copy/blood/scripts/bundle.sh" "$work/apps" --opt 3 > "$out/bundle-blood.log" 2>&1 || { failed blood build 1 bundle "bundle.sh failed"; tail -30 "$out/bundle-blood.log"; }

swift_app="$work/apps/Awaaz E2E.app"
blood_app="$work/apps/Awaaz-Blood.app"
swift_exe="$swift_app/Contents/MacOS/Awaaz E2E"
blood_exe="$blood_app/Contents/MacOS/Awaaz-Blood"
# Words only the patch has. Only said, since the model's wait shows it too.
if [ "$is_patched" = 1 ] && [ -x "$swift_exe" ] && ! grep -aqF "model-failed: no model in " "$swift_exe"; then
  failed swift build 1 patch "its words are not in the app, so the app may be built from the wrong source"
fi
bytes() { find "$1" -type f ${2:+-not -path "$2"} -exec stat -f %z {} + | awk '{ sum += $1 } END { printf "%.3f", sum / 1048576 }'; }

sizes() {
  local app="$1" bundle="$2" exe="$3"
  [ -x "$exe" ] || { failed "$app" size 1 bundle_mb "no app"; return; }
  number "$app" size 1 bundle_mb "$(bytes "$bundle" '*/Resources/Models/*')"
  number "$app" size 1 bundle_with_model_mb "$(python3 -I -c 'import sys; print(sum(map(float, sys.argv[1:])))' "$(bytes "$bundle")" "$(bytes "$models")")"
  number "$app" size 1 executable_mb "$(bytes "$exe")"
  cp "$exe" "$work/stripped" && strip -x "$work/stripped" 2> /dev/null && number "$app" size 1 executable_stripped_mb "$(bytes "$work/stripped")"
  number "$app" size 1 linked_libraries "$(otool -L "$exe" | tail -n +2 | wc -l | tr -d ' ')"
}
sizes swift "$swift_app" "$swift_exe"
sizes blood "$blood_app" "$blood_exe"

# watched APP STATE ROUND PLAN [arguments of the app]: fails when the app's model was not ready.
# The Swift app starts its folder with a key that a tap turns on and off, so it is told to hold; the Blood app's script is past that.
watched() {
  local app="$1" state="$2" round="$3" plan="$4" exe="$swift_exe" root="$work/s" own="--drive" holds="--e2e-hold-to-talk"
  shift 4
  over && return
  if [ "$app" = blood ]; then exe="$blood_exe" root="$work/b" own="" holds=""; fi
  [ -x "$exe" ] || return
  mkdir -p "$root"
  # shellcheck disable=SC2086
  "$watch" --app "$app" --state "$state" --round "$round" --root "$root" --log "$out/said.txt" --hook "$here/scripts/ci-apps.sh" $own \
    --plan "$plan" -- "$exe" --e2e "$root" $holds --e2e-appearance light -ApplePersistenceIgnoreState YES ${1+"$@"} \
    2>> "$out/errors-$app.txt" | tee -a "$data"
}

echo "== launches"
sleep 15
for app in swift blood; do watched "$app" first 1 "await-ax 60000; quiet 60000 launch_quiet_ms; sleep 1000"; done
for app in swift blood; do watched "$app" settle 1 "await-window 60000; sleep 3000" --open takes; done
can_purge=1
sudo -n purge || { can_purge=0; echo "no purge, so no cold launches"; }
for ((round = 1; round <= launch_rounds; round++)); do
  for app in $(turns "$round"); do
    if [ "$can_purge" = 1 ]; then
      sudo -n purge; sleep 1
      watched "$app" cold "$round" "await-ax 30000; sleep 300"
      sudo -n purge; sleep 1
      watched "$app" cold "$round" "await-window 30000; sleep 300" --open takes
    fi
    # One launch between, so that these find their files in memory.
    watched "$app" settle "$round" "await-ax 30000; sleep 300"
    watched "$app" warm "$round" "await-ax 30000; sleep 300"
    watched "$app" settle "$round" "await-window 30000; sleep 300" --open takes
    watched "$app" warm "$round" "await-window 30000; sleep 300" --open takes
  done
done

echo "== idle"
for ((round = 1; round <= idle_rounds; round++)); do
  for app in $(turns "$round"); do
    watched "$app" idle "$round" "await-ax 30000; quiet 20000 launch_quiet_ms; sleep 2000; sample; idle $idle_ms; hook"
    watched "$app" window-open "$round" "await-window 30000; quiet 20000 launch_quiet_ms; sleep 2000; sample; idle $idle_ms; hook" --open takes
  done
done

echo "== model"
# Where the Swift app keeps a model it downloaded, named after its archive and with its mark. Blood is given the same folder.
sha="$(sed -n 's/.*sha256: "\([0-9a-f]*\)".*/\1/p' "$copy/Sources/AwaazParakeet/Download/PinnedModel.swift" | head -1)"
english="$work/s/models/parakeet-unified-en-0.6b-${sha:0:12}"
mkdir -p "$work/s/models"
cp -Rc "$models" "$english" 2> /dev/null || { rm -rf "$english"; cp -R "$models" "$english"; }
printf %s "$sha" > "$english/.archive-sha256"
echo "wait-for model within 180000" > "$work/steps-model"

# The apps whose model was not ready once. They are not asked again: each wait would be as long.
deaf=""
# with_model APP STATE ROUND PLAN STEPS
with_model() {
  case " $deaf " in *" $1 "*) return ;; esac
  if [ "$1" = blood ]; then watched "$1" "$2" "$3" "$4" --e2e-models "$english" --e2e-steps "$5"
  elif [ "$is_patched" = 1 ]; then watched "$1" "$2" "$3" "$4"; fi || {
    deaf="$deaf $1"
    failed "$1" "$2" "$3" model "not ready, so the rest with a model is left out"
  }
}
for app in swift blood; do with_model "$app" model-first 1 "await-line model 180000 launch_model_ms; quiet 60000 launch_quiet_ms; sleep 1000" "$work/steps-model"; done
for ((round = 1; round <= model_rounds; round++)); do
  for app in $(turns "$round"); do
    with_model "$app" model "$round" "await-line model 60000 launch_model_ms; quiet 60000 launch_quiet_ms; sleep 2000; sample; idle 10000; hook" "$work/steps-model"
  done
done

echo "== takes"
say -v Samantha -o "$work/one.wav" --data-format=LEI16@16000 "Could we move the review to Thursday morning instead?"
say -v Samantha -o "$work/two.wav" --data-format=LEI16@16000 "Remember to water the ferns before the weekend."
hold() { python3 -I -c 'import sys, wave; w = wave.open(sys.argv[1]); print(round(w.getnframes() * 1000 / w.getframerate()) + 700)' "$1" || echo 5000; }
one="$(hold "$work/one.wav")"
two="$(hold "$work/two.wav")"
echo "the keys are held $one and $two ms" | tee -a "$out/machine.txt"
cat > "$work/steps-take" <<S
wait-for model within 60000
wait 12000
say $work/one.wav
press
wait $one
release
wait-for stored 1 within 30000
wait 2500
say $work/two.wav
press
wait $two
release
wait-for stored 2 within 30000
S
for ((round = 1; round <= take_rounds; round++)); do
  for app in $(turns "$round"); do
    pause="sleep 12000; "
    [ "$app" = blood ] && pause=""
    with_model "$app" take "$round" \
      "await-line model 60000 launch_model_ms; ${pause}take one $work/one.wav $one; sleep 1500; take two $work/two.wav $two; sleep 3000; sample" "$work/steps-take"
  done
done

if grep -Eq '^\{"app":"swift","state":"(model|take)[a-z-]*",.*"failed"' "$data"; then
  echo "== what the Swift app logged"
  log show --last 20m --style compact --predicate 'subsystem == "com.razah.awaaz.e2e.dev"' > "$out/log-swift.txt" 2>&1
  tail -60 "$out/log-swift.txt" | cut -c1-300
fi

echo "== incremental builds"
menus=("$copy/Sources/Awaaz/MenuBar/MenuContent.swift" "$copy/blood/app/menu_content.blood")
for ((round = 1; round <= build_rounds; round++)); do
  [ "$round" -gt 1 ] && [ "$SECONDS" -gt "$build_budget" ] && { was_over=1; break; }
  sed -i '' "s/\"Pause Listening[ 0-9]*\"/\"Pause Listening $round\"/" "${menus[@]}"
  for app in $(turns "$round"); do
    # Without a change there is nothing to build, which would look fast.
    menu="${menus[0]}"
    [ "$app" = blood ] && menu="${menus[1]}"
    grep -q "\"Pause Listening $round\"" "$menu" || { failed "$app" build "$round" incremental_build_s "the menu line was not found"; continue; }
    if [ "$app" = swift ]; then timed swift build "$round" incremental_build_s "$copy" "${swift_build_command[@]}"
    else timed blood build "$round" incremental_build_s "$copy/blood" "${blood_build_command[@]}"; fi
  done
done
[ "$was_over" = 1 ] && failed both time 1 budget "no time left, so some rounds are missing"
echo "took $SECONDS s"

echo "== report"
# A step of the Blood app's script that failed explains a number that is missing.
grep '"ok":false' "$out/said.txt" 2> /dev/null | head -20
python3 -I "$here/scripts/apps-report.py" "$data" | tee "$out/report.txt"
defaults delete com.razah.awaaz.e2e.dev > /dev/null 2>&1
rm -rf "$work"
[ -s "$out/report.txt" ] && ! grep -q '"metric":"bundle_mb","failed"' "$data"
