#!/usr/bin/env bash
# Throwaway, on GitHub's runner only: each case in a process of its own, so what one process keeps
# loaded never helps the next.
set -uo pipefail

export AWAAZ_BENCH_SPEECH="$RUNNER_TEMP/speech/en.wav"
export AWAAZ_BENCH_SPEECH_DE="$RUNNER_TEMP/speech/de.wav"
export AWAAZ_BENCH_PURGE="$RUNNER_TEMP/purge"

(
  while sleep 0.2; do
    if [ -e "$AWAAZ_BENCH_PURGE" ]; then
      sudo purge
      rm -f "$AWAAZ_BENCH_PURGE"
    fi
  done
) &
purger=$!
trap 'kill "$purger"' EXIT

forget() {
  find "$HOME/Library/Caches" "$(getconf DARWIN_USER_CACHE_DIR)" -name '*e5bundlecache*' -prune \
    -print -exec rm -rf {} + 2>/dev/null | sed 's#.*/#BENCH forgot #' | tee -a bench.log
}

run() {
  echo "BENCH life $1 | begins, $(uptime | sed 's/.*load/load/')" | tee -a bench.log
  AWAAZ_BENCH_LIFE="$1" perl -e 'alarm shift @ARGV; exec @ARGV' "$2" \
    swift test -c release --skip-build --no-parallel -Xswiftc -enable-testing \
    --scratch-path .build-bench --filter "$(head -1 bench/filter)" 2>&1 | tee -a bench.log
}

for case in apple-present apple-present-2 apple-lingering apple-process apple-ready; do
  run "$case" 300
done
forget
run engines-cold 240
run engines-warm 240
forget
run engines-together-cold 240
run engines-together-warm 240
forget
run speakers-cold 240
run speakers-warm 240
run takes-1 420
run takes-2 420
exit 0
