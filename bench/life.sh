#!/usr/bin/env bash
# Throwaway, on GitHub's runner only: each case in a process of its own, so what one process keeps
# loaded never helps the next. The first run's cases are in this file's history.
set -uo pipefail

export AWAAZ_BENCH_SPEECH="$RUNNER_TEMP/speech/en.wav"
export AWAAZ_BENCH_HEAP="$RUNNER_TEMP/heap"

(
  while [ ! -e "$RUNNER_TEMP/benched" ]; do
    sleep 0.2
    if [ -s "$AWAAZ_BENCH_HEAP" ]; then
      sudo heap --sortBySize "$(cat "$AWAAZ_BENCH_HEAP")" 2>&1 | head -45 | sed 's/^/BENCH heap /' |
        tee -a bench.log
      rm -f "$AWAAZ_BENCH_HEAP"
    fi
  done
) &

run() {
  echo "BENCH life $1 | begins, $(uptime | sed 's/.*load/load/')" | tee -a bench.log
  AWAAZ_BENCH_LIFE="$1" perl -e 'alarm shift @ARGV; exec @ARGV' "$2" \
    swift test -c release --skip-build --no-parallel -Xswiftc -enable-testing \
    --scratch-path .build-bench --filter "$(head -1 bench/filter)" 2>&1 | tee -a bench.log
}

for case in memory-parts memory-paced memory-paced-pooled memory-long memory-long-pooled; do
  run "$case" 300
done
touch "$RUNNER_TEMP/benched"
exit 0
