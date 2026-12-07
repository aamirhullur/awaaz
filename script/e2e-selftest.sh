#!/usr/bin/env bash
# ADR 0013 D336
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TREE="${1:-$ROOT_DIR}"
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/awaaz-e2e-selftest.XXXXXX")" && pwd -P)"
SLEEPER_PID=""
OWN_PIDS=""
cleanup_work() {
  [ -z "$SLEEPER_PID" ] || kill "$SLEEPER_PID" 2>/dev/null || true
  for pid in $OWN_PIDS; do kill "$pid" 2>/dev/null || true; done
  [ -n "${KEEP_WORK:-}" ] || rm -rf "$WORK"
}
trap cleanup_work EXIT

REPO="$WORK/repo"
SCRIPTS=".claude/skills/verify-awaaz/scripts"
mkdir -p "$REPO/script" "$REPO/$SCRIPTS" "$WORK/bin"
cp "$TREE/script/e2e.sh" "$REPO/script/"
for optional in script/e2e-verdict.py script/e2e-paths.sh script/build.sh script/e2e-front-app.swift; do
  if [ -f "$TREE/$optional" ]; then cp "$TREE/$optional" "$REPO/$optional"; fi
done
cp "$TREE/$SCRIPTS/drive.sh" "$TREE/$SCRIPTS/cleanup.sh" "$REPO/$SCRIPTS/"
git -C "$REPO" init -q
git -C "$REPO" -c user.name=selftest -c user.email=selftest@example.invalid commit -q --allow-empty -m init
for scratch in .build-e2e .build-selftest ".build[12]" .build1; do
  mkdir -p "$REPO/$scratch/dist/Awaaz E2E.app/Contents/MacOS" "$REPO/$scratch/artifacts"
  touch "$REPO/$scratch/dist/Awaaz E2E.app/Contents/Info.plist"
done

cat > "$WORK/bin/swift" <<'STUB'
#!/usr/bin/env bash
EVENTS=""
MARK=$'\xe2\x9c\x94'
VERSION="${STUB_VERSION:-0}"
while [ $# -gt 0 ]; do
  if [ "$1" = "--event-stream-output-path" ]; then EVENTS="$2"; fi
  shift
done
echo "full-screen app: ${AWAAZ_E2E_FULL_SCREEN_APP:-none}"
echo "$AWAAZ_E2E_ARTIFACTS" >> "$STUB_SEEN"
raw() { if [ -n "$EVENTS" ]; then printf '%s\n' "$1" >> "$EVENTS"; fi; }
event() { raw "{\"kind\":\"event\",\"payload\":{\"kind\":\"$1\"${2:+,$2}},\"version\":$VERSION}"; }
ID='"testID":"AwaazE2ETests.E2E/Visual/everyScreen(appearance:)/VisualTests.swift:1:1"'
WHY='"_comments":["skipped: Probe is full screen"]'
declared() { raw "{\"kind\":\"test\",\"payload\":{\"kind\":\"function\",\"id\":\"AwaazE2ETests.E2E/Visual/everyScreen(appearance:)/VisualTests.swift:1:1\"},\"version\":$VERSION}"; }
IDB='"testID":"AwaazE2ETests.E2E/Today/other()/TodayTests.swift:1:1"'
declared_b() { raw "{\"kind\":\"test\",\"payload\":{\"kind\":\"function\",\"id\":\"AwaazE2ETests.E2E/Today/other()/TodayTests.swift:1:1\"},\"version\":$VERSION}"; }
SUITE="AwaazE2ETests.E2E/Visual"
SUITEB="AwaazE2ETests.E2E/Today"
suite() { raw "{\"kind\":\"test\",\"payload\":{\"kind\":\"suite\",\"id\":\"$1\"},\"version\":$VERSION}"; }
one_test() { event testStarted "$ID"; event testEnded "$ID"; }
passed() { echo "$MARK Test run with 1 test in 1 suite passed after 0.001 seconds."; }
case "$STUB_MODE" in
  pass) declared; event runStarted; one_test; event runEnded; passed ;;
  pass-uncompared)
    printf 'page-a-light\tthe runner draws at 1x\t\npage-b-dark\tthe runner draws at 1x\t\n' > "$AWAAZ_E2E_ARTIFACTS/uncompared.tsv"
    declared; event runStarted; one_test; event runEnded; passed ;;
  real-shape)
    event runStarted; event runEnded; declared; event runStarted; one_test; event runEnded
    event runStarted; event runEnded; passed ;;
  case-cancelled)
    declared; event runStarted; event testStarted "$ID"
    for _ in 1 2; do
      event testCaseStarted "$ID"; event testCaseCancelled "$ID,$WHY"; event testCaseEnded "$ID"
    done
    event testEnded "$ID"; event runEnded
    echo "$MARK Test everyScreen(appearance:) with 2 test cases passed after 0.003 seconds."; passed ;;
  disabled) declared; declared_b; event runStarted; one_test; event testSkipped "$IDB,$WHY"; event runEnded; passed ;;
  only-skipped) declared; event runStarted; event testSkipped "$ID,$WHY"; event runEnded; passed ;;
  suite-filtered)
    suite "$SUITE"; declared; suite "$SUITEB"; declared_b; event runStarted
    event testStarted "\"testID\":\"$SUITE\""; one_test; event testEnded "\"testID\":\"$SUITE\""
    event testSkipped "\"testID\":\"$SUITEB\",$WHY"; event testSkipped "$IDB,$WHY"; event runEnded; passed ;;
  suite-only-started)
    suite "$SUITE"; declared; event runStarted; event testStarted "\"testID\":\"$SUITE\""
    event testSkipped "$ID,$WHY"; event testEnded "\"testID\":\"$SUITE\""; event runEnded; passed ;;
  declared-never-ran) declared; declared_b; event runStarted; one_test; event runEnded; passed ;;
  declared-before-empty-run) declared; event runStarted; one_test; event runEnded; declared_b; event runStarted; event runEnded; passed ;;
  declared-after-end) declared; event runStarted; one_test; event runEnded; declared_b; passed ;;
  ran-declared-after-end) declared; event runStarted; one_test; event runEnded; declared; passed ;;
  declared-inside-run) event runStarted; declared; one_test; event runEnded; passed ;;
  no-end) event runStarted; one_test; passed ;;
  killed) kill -TERM $$ ;;
  zero) event runStarted; event runEnded ;;
  pass-quoting-zero)
    declared; event runStarted; one_test; event runEnded; passed
    echo "$MARK Test run with 0 tests in 0 suites passed after 0.001 seconds." ;;
  broken-middle) event runStarted; event testStarted "$ID"; raw '{"kind":"ev'; event testEnded "$ID"; event runEnded; passed ;;
  fragment-after) event runStarted; one_test; event runEnded; raw '{"kind":'; passed ;;
  ended-first) event runEnded; event runStarted; one_test; event runEnded; passed ;;
  unfinished-test) event runStarted; event testStarted "$ID"; event runEnded; passed ;;
  failed-log-zero)
    echo "note: a line that says Test run with 0 tests is not the result"
    exit 1 ;;
esac
exit 0
STUB
chmod +x "$WORK/bin/swift"

printf '#include <unistd.h>\nint main(void) { sleep(900); return 0; }\n' > "$WORK/sleeper.c"
SLEEPER="$REPO/.build1/dist/Awaaz E2E.app/Contents/MacOS/Awaaz E2E"
OWN="$REPO/.build-selftest/dist/Awaaz E2E.app/Contents/MacOS/Awaaz E2E"
xcrun clang -o "$SLEEPER" "$WORK/sleeper.c"
"$SLEEPER" &
SLEEPER_PID=$!
disown "$SLEEPER_PID"
set +e

FAILS=0
export PATH="$WORK/bin:$PATH" AWAAZ_SCRATCH_PATH=.build-selftest STUB_SEEN="$WORK/seen"
check() {
  local name="$1" want="$2" got="$3"
  if [ "$got" = "$want" ]; then echo "pass  $name ($got)"; else echo "FAIL  $name: want $want, got $got"; FAILS=$((FAILS + 1)); fi
}
e2e() { STUB_MODE="$1"; shift; STUB_MODE="$STUB_MODE" "$REPO/script/e2e.sh" "$@" > "$WORK/out" 2>&1; echo $?; }
drive() { STUB_MODE="$1"; shift; STUB_MODE="$STUB_MODE" "$REPO/$SCRIPTS/drive.sh" "$@" > "$WORK/out" 2>&1; echo $?; }
clean() { "$REPO/$SCRIPTS/cleanup.sh" "$@" > "$WORK/out" 2>&1; echo $?; }
proof() { sed -n 's/^==> proof: //p' "$WORK/out" | tail -1; }
count() { grep -c "$1" "$2" 2>/dev/null || true; }
state() {
  case "$(ps -o stat= -p "$1" 2>/dev/null | tr -d ' ')" in
    "" | Z*) echo stopped ;;
    *) echo alive ;;
  esac
}
alive() { state "$SLEEPER_PID"; }

check "every test ran and passed: exit 0" 0 "$(e2e pass --i-am-away)"
check "no NOT VERIFIED line when every test ran" 0 "$(count 'NOT VERIFIED' "$WORK/out")"
check "a real stream of several runs: exit 0" 0 "$(e2e real-shape --i-am-away)"
check "cases cancelled, no skipped.tsv: exit 4" 4 "$(e2e case-cancelled --i-am-away)"
check "--allow-skips with cases cancelled: exit 0" 0 "$(e2e case-cancelled --i-am-away --allow-skips)"
check "a .disabled test beside one that ran: exit 4" 4 "$(e2e disabled --i-am-away)"
check "only a skipped test: exit 3" 3 "$(e2e only-skipped --i-am-away)"
check "only a skipped test, --allow-skips: exit 3" 3 "$(e2e only-skipped --i-am-away --allow-skips)"
check "a skipped suite beside one that ran: exit 4" 4 "$(e2e suite-filtered --i-am-away)"
check "the NOT VERIFIED line counts tests, not suites" 1 "$(count '1 test(s) did not run' "$WORK/out")"
check "a skipped suite beside one that ran, --allow-skips: exit 0" 0 "$(e2e suite-filtered --i-am-away --allow-skips)"
check "only a suite started, its test skipped: exit 3" 3 "$(e2e suite-only-started --i-am-away)"
check "a declared test that never ran: exit 4" 4 "$(e2e declared-never-ran --i-am-away)"
check "the NOT VERIFIED line names the test that never ran" 1 "$(count 'other()' "$WORK/out")"
check "a declared test before an empty run: exit 4" 4 "$(e2e declared-before-empty-run --i-am-away)"
check "a test declared after the last run: exit 4" 4 "$(e2e declared-after-end --i-am-away)"
check "a test that ran, declared again after the last run: exit 4" 4 "$(e2e ran-declared-after-end --i-am-away)"
check "a test declared inside a run: exit 4" 4 "$(e2e declared-inside-run --i-am-away)"
check "no test ran (filter matched none): exit 3" 3 "$(e2e zero --i-am-away --filter DoesNotExist)"
check "event stream with no run end: exit 4" 4 "$(e2e no-end --i-am-away)"
check "a broken record between valid ones: exit 4" 4 "$(e2e broken-middle --i-am-away)"
check "a fragment after runEnded: exit 4" 4 "$(e2e fragment-after --i-am-away)"
check "version \"6.3\" on every record: exit 4" 4 "$(STUB_VERSION='"6.3"' e2e pass --i-am-away)"
check "runEnded first: exit 4" 4 "$(e2e ended-first --i-am-away)"
check "a test that started and never ended: exit 4" 4 "$(e2e unfinished-test --i-am-away)"
check "--allow-skips does not pass a broken stream: exit 4" 4 "$(e2e broken-middle --i-am-away --allow-skips)"
check "runner killed by a signal: exit 1" 1 "$(e2e killed --i-am-away)"
check "screenshots not compared: exit 0" 0 "$(e2e pass-uncompared --i-am-away)"
check "the verdict counts the screenshots not compared" 1 "$(count 'NOT COMPARED: 2 screenshot(s) captured but not compared with the references (the runner draws at 1x)' "$WORK/out")"
LISTED="$WORK/expected-skips.tsv"
OTHER="$WORK/expected-other.tsv"
EMPTY="$WORK/expected-empty.tsv"
printf 'AwaazE2ETests.E2E/Visual/everyScreen(appearance:)\ttests did not run: skipped: Probe is full screen\n' > "$LISTED"
printf 'AwaazE2ETests.E2E/Visual/everyScreen(appearance:)\ttests did not run: some other reason\n' > "$OTHER"
: > "$EMPTY"
check "a skip on the expected list: exit 0" 0 "$(e2e case-cancelled --i-am-away --expected-skips "$LISTED")"
check "a skip not on the expected list: exit 4" 4 "$(e2e case-cancelled --i-am-away --expected-skips "$EMPTY")"
check "the verdict names the unlisted skip" 1 "$(count 'not on the expected list' "$WORK/out")"
check "a listed test skipped for another reason: exit 4" 4 "$(e2e case-cancelled --i-am-away --expected-skips "$OTHER")"
check "a listed test that ran: exit 4" 4 "$(e2e pass --i-am-away --expected-skips "$LISTED")"
check "the verdict names the listed test that ran" 1 "$(count 'ran, so take it off the expected list' "$WORK/out")"
check "a failure beside listed skips: exit 1" 1 "$(e2e failed-log-zero --i-am-away --expected-skips "$LISTED")"
check "--expected-skips does not pass a broken stream: exit 4" 4 "$(e2e broken-middle --i-am-away --expected-skips "$LISTED")"
GONE="$WORK/expected-gone.tsv"
cat "$LISTED" > "$GONE"
printf 'AwaazE2ETests.E2E/Gone/aDeletedTest()\ttests did not run: skipped: Probe is full screen\n' >> "$GONE"
check "a listed test that is not in the run: exit 4" 4 "$(e2e case-cancelled --i-am-away --expected-skips "$GONE")"
check "the verdict names the listed test that is not in the run" 1 "$(count 'is in no test of this run' "$WORK/out")"
check "--expected-skips with --filter: exit 2" 2 "$(e2e case-cancelled --i-am-away --expected-skips "$LISTED" --filter x)"
check "--expected-skips with no file: exit 2" 2 "$(e2e pass --i-am-away --expected-skips "$WORK/missing.tsv")"
check "--expected-skips with --allow-skips: exit 2" 2 "$(e2e pass --i-am-away --expected-skips "$LISTED" --allow-skips)"
CRLF="$WORK/expected-crlf.tsv"
sed 's/$/\r/' "$LISTED" > "$CRLF"
check "an expected list with Windows line ends reads the same: exit 0" 0 "$(e2e case-cancelled --i-am-away --expected-skips "$CRLF")"
NOTAB="$WORK/expected-notab.tsv"
printf 'AwaazE2ETests.E2E/Visual/everyScreen(appearance:) tests did not run\n' > "$NOTAB"
check "an expected list line with no tab: exit 2" 2 "$(e2e case-cancelled --i-am-away --expected-skips "$NOTAB")"
check "the usage error names the line with no tab" 1 "$(count 'line 1 of .*expected-notab.tsv: no tab between the test and its reason' "$WORK/out")"
check "a bad expected list stops before the build" 0 "$(count '^==> \(built\|reusing\|swift test\)' "$WORK/out")"
TWICE="$WORK/expected-twice.tsv"
cat "$LISTED" "$LISTED" > "$TWICE"
check "a test listed twice: exit 2" 2 "$(e2e case-cancelled --i-am-away --expected-skips "$TWICE")"
check "the usage error names the second line" 1 "$(count 'line 2 of .*expected-twice.tsv: .* is listed twice' "$WORK/out")"
TABONLY="$WORK/expected-tabonly.tsv"
printf '\t\n' > "$TABONLY"
check "an expected list row of only a tab: exit 2" 2 "$(e2e case-cancelled --i-am-away --expected-skips "$TABONLY")"
check "the usage error names the empty row" 1 "$(count 'line 1 of .*expected-tabonly.tsv: the test or its reason is empty' "$WORK/out")"
THREE="$WORK/expected-three.tsv"
printf 'AwaazE2ETests.E2E/Visual/everyScreen(appearance:)\ttests did not run: skipped: Probe is full screen\textra\n' > "$THREE"
check "an expected list row with a third column: exit 2" 2 "$(e2e case-cancelled --i-am-away --expected-skips "$THREE")"
check "the usage error names the third column" 1 "$(count 'line 1 of .*expected-three.tsv: more than one tab' "$WORK/out")"
NOTUTF8="$WORK/expected-notutf8.tsv"
printf 'AwaazE2ETests.E2E/Visual/everyScreen(appearance:)\ttests did not run \377\n' > "$NOTUTF8"
check "an expected list that is not UTF-8: exit 2" 2 "$(e2e case-cancelled --i-am-away --expected-skips "$NOTUTF8")"
check "the usage error says it is not UTF-8" 1 "$(count 'expected-notutf8.tsv is not UTF-8' "$WORK/out")"
check "build.sh: ad hoc signing outside the e2e flavor: exit 1" 1 "$(cd "$REPO" && AWAAZ_SIGN_IDENTITY=- AWAAZ_FLAVOR=dev script/build.sh > "$WORK/out" 2>&1; echo $?)"
check "build.sh: names the refusal" 1 "$(count 'ad hoc signing is only for the e2e flavor' "$WORK/out")"
check "build.sh: ad hoc signing of prod: exit 1" 1 "$(cd "$REPO" && AWAAZ_SIGN_IDENTITY=- AWAAZ_FLAVOR=prod script/build.sh > "$WORK/out" 2>&1; echo $?)"
e2e pass --i-am-away > /dev/null
check "an app newer than its inputs is reused" 1 "$(count '^==> reusing' "$WORK/out")"
touch "$REPO/script/build.sh"
e2e pass --i-am-away > /dev/null
check "a build script newer than the app rebuilds it" 0 "$(count '^==> reusing' "$WORK/out")"
touch "$REPO/.build-selftest/dist/Awaaz E2E.app/Contents/Info.plist"
check "unknown option: exit 2" 2 "$(e2e pass --i-am-away --bogus)"
check "--filter with no value: exit 2" 2 "$(e2e pass --i-am-away --filter)"
check "--filter with an empty value: exit 2" 2 "$(e2e pass --i-am-away --filter '')"
check "--filter followed by a flag: exit 2" 2 "$(e2e pass --i-am-away --filter --allow-skips)"
check "--simulate-full-screen followed by a flag: exit 2" 2 "$(e2e pass --i-am-away --simulate-full-screen --allow-skips)"
AWAAZ_E2E_FULL_SCREEN_APP=Inherited e2e pass --i-am-away > /dev/null
check "an inherited full-screen app is cleared" "full-screen app: none" "$(grep -m1 '^full-screen app:' "$WORK/out")"
e2e pass --i-am-away --simulate-full-screen Probe > /dev/null
check "--simulate-full-screen reaches the tests" "full-screen app: Probe" "$(grep -m1 '^full-screen app:' "$WORK/out")"
: > "$STUB_SEEN"
(STUB_MODE=pass "$REPO/script/e2e.sh" --i-am-away > /dev/null 2>&1 &
  STUB_MODE=pass "$REPO/script/e2e.sh" --i-am-away > /dev/null 2>&1 & wait)
check "two runs at once get two artifacts folders" 2 "$(sort -u "$STUB_SEEN" | grep -c .)"

check "drive.sh: --filter with no value: exit 2" 2 "$(drive pass --i-am-away --filter)"
check "drive.sh: --filter followed by a flag: exit 2" 2 "$(drive pass --i-am-away --filter --allow-skips)"
check "drive.sh: a failed run quoting 'Test run with 0 tests': exit 1" 1 "$(drive failed-log-zero --i-am-away --filter x)"
check "drive.sh: a one-test run quoting 'Test run with 0 tests': exit 0" 0 "$(drive pass-quoting-zero --i-am-away --filter x)"
check "drive.sh: no test ran: exit 3" 3 "$(drive zero --i-am-away --filter x)"
check "drive.sh: proof.md records exit 3" 1 "$(count '^- exit status: 3$' "$(proof)")"
drive pass --i-am-away --filter x > /dev/null
check "drive.sh: no NOT VERIFIED line when every test ran" 0 "$(count 'NOT VERIFIED' "$(proof)")"
check "drive.sh: cases cancelled: exit 4" 4 "$(drive case-cancelled --i-am-away --filter x)"
check "drive.sh: proof.md names events.jsonl as the evidence" 1 "$(count 'events.jsonl' "$(proof)")"

mkdir -p "$WORK/artifacts/20260101-000000-aaaaaa/roots" "$WORK/outside/roots"
touch "$WORK/artifacts/20260101-000000-aaaaaa/roots/marker" "$WORK/outside/roots/marker"
check "cleanup.sh: a build folder above the repo is refused: exit 2" 2 "$(AWAAZ_SCRATCH_PATH=.. clean --all-evidence)"
check "cleanup.sh: nothing above the repo is deleted" yes "$([ -f "$WORK/artifacts/20260101-000000-aaaaaa/roots/marker" ] && echo yes || echo no)"
check "cleanup.sh: / is refused: exit 2" 2 "$(AWAAZ_SCRATCH_PATH=/ clean)"
check "cleanup.sh: the repo itself is refused: exit 2" 2 "$(AWAAZ_SCRATCH_PATH=. clean)"
ln -s "$WORK/outside" "$REPO/.build-selftest/artifacts/20260101-000001-bbbbbb"
clean > /dev/null
check "cleanup.sh: a symlinked run is not followed" yes "$([ -f "$WORK/outside/roots/marker" ] && echo yes || echo no)"
cp "$SLEEPER" "$OWN"
"$OWN" &
OWN_PID=$!
OWN_PIDS="$OWN_PIDS $OWN_PID"
disown "$OWN_PID"
clean > /dev/null
check "cleanup.sh: stops the E2E app in the build folder in use" stopped "$(state "$OWN_PID")"
"$OWN" &
OWN_PID=$!
OWN_PIDS="$OWN_PIDS $OWN_PID"
disown "$OWN_PID"
e2e pass --i-am-away > /dev/null
check "e2e.sh: stops the E2E app in the build folder in use" stopped "$(state "$OWN_PID")"
mkdir -p "$REPO/Sources"
touch "$REPO/Sources/Tracked.swift"
git -C "$REPO" add Sources/Tracked.swift
git -C "$REPO" -c user.name=selftest -c user.email=selftest@example.invalid commit -q -m tracked
check "cleanup.sh: a folder with tracked files is refused: exit 2" 2 "$(AWAAZ_SCRATCH_PATH=Sources clean)"
check "e2e_scratch: refused when git cannot say what is tracked: exit 2" 2 "$(GIT_DIR="$WORK/no-git" bash -c 'source "$1/script/e2e-paths.sh"; e2e_scratch "$1" > /dev/null 2>&1; echo $?' _ "$REPO")"
mkdir -p "$REPO/S*"
check "cleanup.sh: a path read as a glob is not refused: exit 0" 0 "$(AWAAZ_SCRATCH_PATH='S*' clean)"
check "cleanup.sh: .git is refused: exit 2" 2 "$(AWAAZ_SCRATCH_PATH=.git clean)"
check "cleanup.sh: inside .git is refused: exit 2" 2 "$(AWAAZ_SCRATCH_PATH=.git/objects clean)"
AWAAZ_SCRATCH_PATH='.build[12]' clean > /dev/null
check "cleanup.sh: a path read as a regex stops no other process" alive "$(alive)"
AWAAZ_SCRATCH_PATH='.build[12]' e2e pass --i-am-away > /dev/null
check "e2e.sh: a path read as a regex stops no other process" alive "$(alive)"

echo "==> $FAILS check(s) failed"
[ "$FAILS" = "0" ]
