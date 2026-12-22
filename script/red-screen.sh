#!/usr/bin/env bash
set -euo pipefail
app="$1"; out="$2"; n=0; bad=0
root="$(mktemp -d)"
check() { # screen, heard, wanted
  n=$((n + 1)); printf '%s\n' "$1" > "$out/$n.screen.txt"
  "$app" --e2e "$root" --read-screen 0 --screen-text "$out/$n.screen.txt" --heard "$2" > "$out/$n.log" 2> "$out/$n.err" &
  local pid=$!
  for _ in $(seq 1 60); do kill -0 "$pid" 2>/dev/null || break; sleep 0.5; done
  if kill -0 "$pid" 2>/dev/null; then echo "case $n hung"; kill "$pid"; fi
  local code=0; wait "$pid" || code=$?
  if [ "$code" != 0 ]; then echo "case $n: the app ended with $code"; cat "$out/$n.err"; fi
  local got; got="$(sed -n 's/^after:  //p' "$out/$n.log")"
  if [ "$got" = "$3" ]; then verdict=ok; else verdict=WRONG; bad=1; fi
  printf '%s | screen: %s | said: %s | written: %s\n' "$verdict" "$1" "$2" "$got" | tee -a "$out/results.txt"
}
check $'a task named Wait for the build, then Wait for the tests' "How are you? What are you doing? I said what" "How are you? What are you doing? I said what"
check $'a task named Wait for it, then Wait for me' "it will whet your appetite" "it will whet your appetite"
check $'click it and then Done shows, so pause until Done appears' "slow down a bit" "slow down a bit"
check $'it says Sent there, then Sent again' "send it over" "send it over"
check $'a badge that says Staff, beside another Staff badge' "a lot of stuff to do" "a lot of stuff to do"
check $'I asked Mike about it, then Mike left' "make it smaller" "make it smaller"
check $'it says Like there, then Like again' "I told Luke about it" "I told Luke about it"
check $'Todo\nIn Progress\nDone' "What is on for today" "What is on for today"
check $'Todo\nIn Progress\nDone' "I have a lot to do, so what is left to do?" "I have a lot to do, so what is left to do?"
check $'Dreskit\nHome' "open the dres kit" "open the Dreskit"
check $'GoodStep\nHome' "put it in good step" "put it in GoodStep"
check $'Queued\nIn progress\nSuccess' "it is quite good" "it is quite good"
check $'I asked Claude to look at the logs and then Claude found it' "I can see it in cloud code" "I can see it in Claude code"
check $'Like the Dresk bot or Tamsel notes' "similar to the dresc bot" "similar to the Dresk bot"
check $'Velsar\nOkonji' "ask vilsar today" "ask Velsar today"
exit $bad
