# Releasing

`script/release.sh` ships the installed Awaaz. Run it only when the change is meant to reach the app you dictate with.

1. `script/verify.py tests thread address` runs every check whose inputs changed since it last passed. Each test target's result is kept under a hash of everything it reads, so code that was already verified costs about a second.
2. `script/build.sh` builds the prod flavor.
3. The running Awaaz quits, `/Applications/Awaaz.app` is replaced, and the built copy is removed from `dist/` so only one `com.razah.awaaz` is on disk.
4. The English model is compiled before the app opens, then Awaaz starts.

History, dictionary, settings and grants carry over: same bundle id, same data folder.

`AWAAZ_SKIP_SANITIZERS=1` skips the sanitized checks for an urgent fix, never the tests.

`script/install-hooks.sh`, run once in the main checkout, adds a post-commit hook that runs the tests on each commit on main in the background at low priority and logs to `~/Library/Logs/Awaaz/verify.log`. The sanitized builds run on this Mac only here, so a release builds and runs both for whatever changed since they last passed, which can take 20 minutes or more.

## After a crash

The `AwaazRelaunch` helper watches the app, reopens it after a crash, and the reopened app posts a notification naming the cause from the crash report. A crash loop, or a reopen that fails, shows an alert instead. `script/crashes.sh` groups the crash reports of Awaaz and Awaaz Dev by cause; `--new` reports only causes not seen before.
