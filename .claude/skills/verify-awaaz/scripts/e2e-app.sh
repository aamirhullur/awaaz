#!/usr/bin/env bash
# ADR 0014 D120
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT_DIR/script/e2e-paths.sh"
SCRATCH="$(e2e_scratch "$ROOT_DIR")" || exit 2
DIST="$SCRATCH/dist"
APP="$DIST/Awaaz E2E.app"
COMMAND="$APP/Contents/Helpers/awaaz"
BUNDLE_ID="com.razah.awaaz.e2e.dev"
RUNS="$SCRATCH/drives"
LOGS="$HOME/Library/Logs/Awaaz E2E"
AWAY_SECONDS=300

usage() {
  cat >&2 <<'USAGE'
usage: e2e-app.sh build
       e2e-app.sh launch <name> [--root <run folder>] [app flags...]
       e2e-app.sh doctor [<run folder>]
       e2e-app.sh keys <press|release|tap|escape>
       e2e-app.sh awaaz <run folder> <awaaz arguments...>
       e2e-app.sh lines <run folder>
       e2e-app.sh pulse <run folder> <seconds>
       e2e-app.sh log <run folder>
       e2e-app.sh load <seconds>
       e2e-app.sh stop <run folder> [--keep-root]

Drives the Awaaz E2E app (bundle com.razah.awaaz.e2e.dev) one run at a time, for the
verify-awaaz skill. It never opens, quits or reads the data of Awaaz or Awaaz Dev.
  build   builds the E2E app into .build-e2e/dist the way script/e2e.sh does (no models)
  launch  starts the E2E app in the background on a fresh throwaway data folder (or the
          folder of an earlier run, with --root, for a relaunch) and prints the run folder;
          app flags pass through, such as --e2e-meeting, --e2e-ask-call, --e2e-hold-to-talk,
          --e2e-answers-other-apps, --e2e-heard <words>, --open takes. It refuses while any
          Awaaz E2E app runs: they share one settings domain and every keys post. A relaunch
          puts back the settings stop --keep-root saved; --e2e-hold-to-talk and
          --e2e-answers-other-apps set settings only on a fresh folder
  doctor  read-only: is the build there and current, is the run's app alive, unchanged and
          answering, is the person away
  keys    posts the dictation key to the E2E app only (never the real keyboard); it
          refuses unless exactly one E2E app runs
  awaaz   runs the bundled awaaz command against the run's socket and keeps a transcript;
          its stderr goes to stderr, never into the output it prints
  lines   reads the newest meeting's lines and prints the longest gap between lines per side
  pulse   asks the app once a second for <seconds> and times each answer; the E2E app runs no
          hang watchdog, so an answer over 5 s is where the installed app would restart
  log     saves the app's log since launch and says whether the hang watchdog spoke
  load    keeps every core busy for <seconds>, then stops what it started
  stop    ends only the processes this run started; the evidence folder stays; with
          --keep-root it also saves the run's settings for a --root relaunch
USAGE
  exit 2
}

fail() {
  echo "error: $*" >&2
  exit 1
}

run_folder() {
  [ $# -ge 1 ] && [ -n "$1" ] || usage
  [ -f "$1/root-path" ] || fail "$1 is not a run folder made by e2e-app.sh launch"
  (cd "$1" && pwd)
}

e2e_alive() {
  e2e_pids "$APP" | grep -qx "$1"
}

any_e2e_pids() {
  local pid command
  ps -axo pid=,comm= | while read -r pid command; do
    case "$command" in */"Awaaz E2E.app/Contents/MacOS/Awaaz E2E") printf '%s\n' "$pid" ;; esac
  done
  return 0
}

idle_seconds() {
  ioreg -c IOHIDSystem | awk '/HIDIdleTime/ && !found { print int($NF / 1000000000); found = 1 }'
}

stale_inputs() {
  e2e_build_inputs "$ROOT_DIR" | xargs -0 -I{} find {} -newer "$APP/Contents/Info.plist" -print | head -1
}

build() {
  mkdir -p "$SCRATCH"
  AWAAZ_FLAVOR=e2e AWAAZ_NO_MODELS=1 AWAAZ_CONFIG=debug AWAAZ_SCRATCH_PATH="$SCRATCH" \
    AWAAZ_DIST_DIR="$DIST" nice -n 10 "$ROOT_DIR/script/build.sh"
  echo "==> built $APP"
}

launch() {
  [ $# -ge 1 ] && [ -n "$1" ] && [ "${1#--}" = "$1" ] || usage
  local name="$1" run root now running flag pid waited
  shift
  [ -x "$APP/Contents/MacOS/Awaaz E2E" ] || fail "no E2E app at $APP; run e2e-app.sh build"
  running="$(any_e2e_pids | tr '\n' ' ')"
  [ -z "${running// /}" ] || fail "an Awaaz E2E app is running (pid ${running% }): every E2E app shares the settings domain $BUNDLE_ID and hears every keys post, so run one at a time; stop that run, or wait for script/e2e.sh to end"
  if [ "${1:-}" = "--root" ]; then
    [ $# -ge 2 ] || usage
    run="$(run_folder "$2")"
    shift 2
    root="$(cat "$run/root-path")"
    now="$(cat "$run/now")"
    [ -d "$root/store" ] || fail "the run's data folder is gone: $root"
    for flag in "$@"; do
      case "$flag" in
        --e2e-hold-to-talk | --e2e-answers-other-apps)
          echo "note: $flag sets settings only on a fresh folder; this relaunch keeps the run's own settings" >&2 ;;
      esac
    done
    if [ -f "$run/settings.plist" ]; then
      defaults import "$BUNDLE_ID" "$run/settings.plist"
      rm -f "$run/settings.plist"
      echo "==> put back the settings stop --keep-root saved"
    fi
  else
    run="$RUNS/$(date +%Y%m%d-%H%M%S)-$name"
    mkdir -p "$run/evidence"
    root="$(mktemp -d "${TMPDIR:-/tmp/}ae-XXXXXXXX")"
    now="$(date +%s)"
    printf '%s\n' "$root" > "$run/root-path"
    printf '%s\n' "$now" > "$run/now"
  fi
  date '+%Y-%m-%d %H:%M:%S' >> "$run/launched-at"
  printf '%s\n' "$*" >> "$run/arguments"
  open -n -g "$APP" --args --e2e "$root" --e2e-now "$now" -ApplePersistenceIgnoreState YES "$@"
  pid=""
  waited=0
  while [ -z "$pid" ] && [ "$waited" -lt 100 ]; do
    pid="$(e2e_pids "$APP" | head -1)"
    [ -n "$pid" ] || { sleep 0.2; waited=$((waited + 1)); }
  done
  [ -n "$pid" ] || fail "the E2E app did not start; see Console for $BUNDLE_ID"
  printf '%s\n' "$pid" >> "$run/pids"
  waited=0
  while [ ! -s "$root/stored-takes.txt" ] && [ "$waited" -lt 100 ]; do
    e2e_alive "$pid" || fail "the E2E app (pid $pid) ended while starting"
    sleep 0.2
    waited=$((waited + 1))
  done
  [ -s "$root/stored-takes.txt" ] || fail "the E2E app (pid $pid) never wrote its store"
  echo "run: $run"
  echo "pid: $pid"
  echo "data: $root"
  echo "socket: $root/store/remote.sock"
  echo "evidence: $run/evidence"
}

doctor() {
  local problems=0 idle
  "$ROOT_DIR/script/can-verify.sh"
  if [ ! -x "$APP/Contents/MacOS/Awaaz E2E" ]; then
    echo "FAIL build: no E2E app at $APP; run e2e-app.sh build"
    problems=$((problems + 1))
  else
    local id
    id="$(defaults read "$APP/Contents/Info" CFBundleIdentifier 2>/dev/null || true)"
    if [ "$id" != "$BUNDLE_ID" ]; then
      echo "FAIL build: bundle id is '$id', not $BUNDLE_ID"
      problems=$((problems + 1))
    elif [ -n "$(stale_inputs)" ]; then
      echo "FAIL build: sources changed since $APP was built; run e2e-app.sh build"
      problems=$((problems + 1))
    else
      echo "ok   build: $APP is current"
    fi
    if [ -x "$COMMAND" ]; then
      echo "ok   command: $COMMAND"
    else
      echo "FAIL command: no $COMMAND"
      problems=$((problems + 1))
    fi
  fi
  echo "info E2E app processes now, any worktree: $(any_e2e_pids | tr '\n' ' ')"
  for other in "Awaaz" "Awaaz Dev"; do
    if pgrep -x "$other" >/dev/null 2>&1; then
      echo "info $other is running: the person's app, never touch it or its data"
    fi
  done
  idle="$(idle_seconds)"
  if [ "${idle:-0}" -ge "$AWAY_SECONDS" ]; then
    echo "ok   presence: no input for $idle s, the person looks away"
  else
    echo "info presence: input $idle s ago; a drive that opens menus, posts keys or writes the clipboard waits until the person is away ($AWAY_SECONDS s) and has said yes"
  fi
  if command -v agent-desktop >/dev/null 2>&1; then
    echo "ok   agent-desktop: $(agent-desktop --version 2>/dev/null | head -1)"
  else
    echo "FAIL agent-desktop: not on PATH; it is the driver for windows and menus"
    problems=$((problems + 1))
  fi
  if [ $# -ge 1 ]; then
    local run root pid since
    run="$(run_folder "$1")"
    root="$(cat "$run/root-path")"
    pid="$(tail -1 "$run/pids" 2>/dev/null || true)"
    since="$(tail -1 "$run/launched-at")"
    if [ -n "$pid" ] && e2e_alive "$pid"; then
      echo "ok   app: pid $pid alive since $since"
    else
      echo "FAIL app: pid ${pid:-none} is not running; a hang watchdog restart or crash ends it (an E2E app relaunched without --e2e quits at once)"
      problems=$((problems + 1))
    fi
    if [ -S "$root/store/remote.sock" ]; then
      echo "ok   socket: $root/store/remote.sock"
    else
      echo "info socket: none (other apps' switches all off, or the app is down)"
    fi
    echo "info stored takes: $(cat "$root/stored-takes.txt" 2>/dev/null || echo none)"
    if [ -d "$LOGS" ] && [ -n "$(find "$LOGS" -type f -newer "$run/launched-at" 2>/dev/null | head -1)" ]; then
      echo "FAIL watchdog: new reports in $LOGS:"
      find "$LOGS" -type f -newer "$run/launched-at" | sed 's/^/       /'
      problems=$((problems + 1))
    else
      echo "ok   watchdog: no freeze, busy or memory report since launch"
    fi
  fi
  [ "$problems" -eq 0 ] || { echo "doctor: $problems problem(s); fix them before driving"; return 1; }
  echo "doctor: ready"
}

keys() {
  local running
  [ $# -eq 1 ] || usage
  case "$1" in press | release | tap | escape) ;; *) usage ;; esac
  running="$(any_e2e_pids | tr '\n' ' ')"
  [ "$(printf '%s' "$running" | wc -w | tr -d ' ')" -eq 1 ] ||
    fail "keys reaches every running Awaaz E2E app, so it needs exactly one; running now: ${running:-none}"
  xcrun swift - "$1" <<'SWIFT'
import Foundation

let step = CommandLine.arguments.last ?? ""
let keys = step == "tap" ? ["press", "release"] : [step]
let start = ProcessInfo.processInfo.systemUptime
let times = keys.indices.map { start + Double($0) * 0.05 }
DistributedNotificationCenter.default().postNotificationName(
    Notification.Name("com.razah.awaaz.e2e.dev.keys"), object: nil,
    userInfo: ["keys": keys, "times": times], deliverImmediately: true)
RunLoop.current.run(until: Date().addingTimeInterval(0.3))
print("posted \(keys.joined(separator: ", ")) to the E2E app")
SWIFT
}

awaaz() {
  local run root status=0 output errors
  run="$(run_folder "${1:-}")"
  shift
  root="$(cat "$run/root-path")"
  [ -x "$COMMAND" ] || fail "no $COMMAND; run e2e-app.sh build"
  errors="$(mktemp "$run/stderr-XXXXXX")"
  output="$("$COMMAND" --socket "$root/store/remote.sock" "$@" 2>"$errors")" || status=$?
  {
    echo "$ awaaz $*   ($(date '+%H:%M:%S'))"
    printf '%s\n' "$output"
    if [ -s "$errors" ]; then
      echo "[stderr]"
      cat "$errors"
    fi
    echo "[exit $status]"
    echo
  } >> "$run/evidence/awaaz.txt"
  cat "$errors" >&2
  rm -f "$errors"
  printf '%s\n' "$output"
  return "$status"
}

lines() {
  local run file
  run="$(run_folder "${1:-}")"
  file="$run/evidence/lines-$(date +%H%M%S).json"
  awaaz "$run" meetings show last --json > "$file"
  python3 -I - "$file" <<'PY'
import json, sys

meeting = json.load(open(sys.argv[1]))
lines = meeting.get("lines", [])
print(f"meeting: {meeting.get('title')} state {meeting.get('state')}, {len(lines)} lines")
for track in ("them", "you"):
    starts = sorted(line["start"] for line in lines if line["track"] == track)
    gaps = [b - a for a, b in zip(starts, starts[1:])]
    last = starts[-1] if starts else None
    print(f"{track}: {len(starts)} lines, last at {last}, longest gap {max(gaps, default=0):.1f} s")
PY
  echo "saved: $file"
}

pulse() {
  local run root out
  run="$(run_folder "${1:-}")"
  [ $# -eq 2 ] && [ "$2" -gt 0 ] 2>/dev/null || usage
  root="$(cat "$run/root-path")"
  out="$run/evidence/pulse-$(date +%H%M%S).txt"
  python3 -I - "$COMMAND" "$root/store/remote.sock" "$2" "$out" <<'PY2'
import subprocess, sys, time

command, socket, seconds, out = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4]
limit = 5.0
rows, slowest = [], 0.0
end = time.monotonic() + seconds
while time.monotonic() < end:
    asked = time.monotonic()
    try:
        done = subprocess.run([command, "--socket", socket, "meetings", "list", "--limit", "1"],
                              capture_output=True, timeout=limit + 5)
        took, status = time.monotonic() - asked, str(done.returncode)
    except subprocess.TimeoutExpired:
        took, status = time.monotonic() - asked, "timeout"
    slowest = max(slowest, took)
    rows.append(f"{time.strftime('%H:%M:%S')} answered in {took:.2f} s, exit {status}")
    time.sleep(max(0.0, 1.0 - took))
verdict = (f"FAIL: an answer took {slowest:.1f} s; the main queue went silent past the watchdog's {limit:.0f} s"
           if slowest > limit else f"ok: slowest answer {slowest:.2f} s")
open(out, "w").write("\n".join(rows + [verdict]) + "\n")
print("\n".join(rows + [verdict, f"saved: {out}"]))
sys.exit(1 if slowest > limit else 0)
PY2
}

log_since() {
  local run since out
  run="$(run_folder "${1:-}")"
  since="$(head -1 "$run/launched-at")"
  out="$run/evidence/app-$(date +%H%M%S).log"
  log show --style compact --start "$since" --predicate "subsystem == \"$BUNDLE_ID\"" > "$out" 2>&1 || true
  echo "saved: $out ($(wc -l < "$out" | tr -d ' ') lines)"
  if grep -E "main thread silent|restarting|freeze sample" "$out"; then
    echo "watchdog: the main thread stalled (lines above)"
    return 1
  fi
  echo "watchdog: no stall; hitches over 250 ms: $(grep -c 'main thread hitch' "$out" || true)"
}

load() {
  [ $# -eq 1 ] && [ "$1" -gt 0 ] 2>/dev/null || usage
  local cores pids=()
  cores="$(sysctl -n hw.ncpu)"
  for _ in $(seq "$cores"); do
    yes > /dev/null &
    pids+=("$!")
  done
  trap 'kill "${pids[@]}" 2>/dev/null || true' EXIT
  echo "==> $cores busy processes for $1 s"
  sleep "$1"
}

stop() {
  local run root keep=0 others
  run="$(run_folder "${1:-}")"
  [ "${2:-}" = "--keep-root" ] && keep=1
  root="$(cat "$run/root-path")"
  while read -r pid; do
    [ -n "$pid" ] || continue
    if e2e_alive "$pid"; then
      kill -TERM "$pid"
      for _ in $(seq 25); do e2e_alive "$pid" || break; sleep 0.2; done
      if e2e_alive "$pid"; then kill -KILL "$pid"; fi
      echo "==> ended pid $pid"
    fi
  done < "$run/pids"
  if [ "$keep" = "1" ]; then
    if defaults export "$BUNDLE_ID" "$run/settings.plist" >/dev/null 2>&1; then
      echo "==> saved the run's settings for a --root relaunch: $run/settings.plist"
    else
      echo "==> could not save the E2E settings; a --root relaunch starts with none"
    fi
  fi
  others="$(any_e2e_pids | tr '\n' ' ')"
  if [ -n "${others// /}" ]; then
    echo "==> other E2E app processes are running ($others), not this run's: left alone, and so are the E2E settings"
  else
    defaults delete "$BUNDLE_ID" >/dev/null 2>&1 || true
    rm -rf "$HOME/Library/Saved Application State/$BUNDLE_ID.savedState"
  fi
  if [ "$keep" = "0" ]; then
    case "$root" in */ae-*) rm -rf "$root" ;; *) echo "==> left $root: not a folder launch made" ;; esac
  fi
  echo "evidence: $run/evidence"
}

[ $# -ge 1 ] || usage
command="$1"
shift
case "$command" in
  build) build ;;
  launch) launch "$@" ;;
  doctor) doctor "$@" ;;
  keys) keys "$@" ;;
  awaaz) awaaz "$@" ;;
  lines) lines "$@" ;;
  pulse) pulse "$@" ;;
  log) log_since "$@" ;;
  load) load "$@" ;;
  stop) stop "$@" ;;
  *) usage ;;
esac
