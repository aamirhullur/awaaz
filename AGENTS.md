# Awaaz

Awaaz is a macOS menu bar app for on-device dictation and meeting transcripts.

## Checks run on GitHub CI

Builds and tests run on GitHub's macOS runners. `script/ci_only.py` refuses them on any other machine and says what may run there (ADR 0014 D128), and Package.swift does not load for a build that was not let in (ADR 0014 D137).

One unit suite may run on the maintainer's Mac, only through `script/when_away.py swift test --filter <suite>`: it waits until nobody uses the Mac and pauses when someone does, so run it in the background and expect it to take hours in the daytime.

- Open a pull request and push to it. Lint runs on every change. CI (`.github/workflows/ci.yml`: the format check, strict lint, every test suite, the screenshot suite AwaazUITests included, and the flake gate) runs unless the change is only Markdown, `docs/`, `LICENSE`, `assets/`, `.greptile/` or `.gitignore`. E2E (`.github/workflows/e2e.yml`) runs when the app, its resources, the package or the E2E tests change, on main, and on a pull request only while it has the label `e2e` (ADR 0014 D147). A push to a branch with no pull request starts nothing.
- Start a run on any pushed branch, with or without a pull request: `gh workflow run CI --ref <branch>`, and `gh workflow run E2E --ref <branch>` for the end-to-end suites. A CI run started this way skips the flake gate unless it is given `-f gate_base=<sha>`, the commit to compare with.
- The label is optional. Add it once the work is finished, when a change could break what only E2E drives, such as windows, hotkeys, pasting or permissions: `gh api -X POST repos/aamirhullur/awaaz/issues/<number>/labels -f 'labels[]=e2e'`. A push while the label is on runs E2E again. Main runs E2E after a merge either way, and `script/release.sh` installs only code it passed on. When it fails on main, fix that before anything else merges.
- Run a benchmark only from a branch named `bench/<name>`, and a run that shows a test fails without its fix from `red/<name>`, each cut from a main that has `.github/workflows/bench-turn.yml`, started with `gh workflow run`. Its `turn` job holds it on Ubuntu until no other run waits for a Mac and no earlier one of these runs (ADR 0014 D146). A job you add to the workflow on that branch needs `needs: turn`, and a matrix needs `max-parallel: 1`, or it takes Macs from pull requests.
- Read the results with gh: `gh pr checks <number>`, `gh run list --branch <branch>`, `gh run view <run-id> --log-failed`, and `gh run download <run-id>` for the logs and screenshots a run uploads.
- Lint locally, which builds nothing: `python3 -I script/lint-repo.py` for the repo's text, ADR pointers and Markdown, and the source-scan registries of Tests/AwaazTests (IdleFreeTests, ConcurrencyEscapesTests and the rest, ADR 0014 D125), and a mutating call as the whole condition of `#expect` or `#require`, which does not compile (ADR 0014 D129), and a closure whose only `try` is inside `#expect(...)` or `#require(...)`, which Swift infers as non-throwing so the build fails (ADR 0014 D135), and a declaration in Sources that only Tests use (ADR 0014 D130), and an `exclude:` entry in Package.swift that names no file (ADR 0014 D132), and a module a file uses and does not import, or a main-actor constant that `@Test(arguments:)` reads (ADR 0014 D138), and a kind of mistake that once reached main (`script/past-bugs.py`, ADR 0014 D144), on any machine with Python 3. Run it before every push: a registry left unchanged fails CI's Mac job about 10 minutes later. `--commit <rev>` lints a commit's tree instead of the working tree. On a Mac with Xcode 27, CI's format check is `xcrun swift-format format --configuration .swift-format -i <files>` on the Swift files you changed and then `git diff --exit-code`, and its lint is `xcrun swift-format lint --strict --configuration .swift-format <files>`.

## Regress: the app before and after a change

Regress (`.github/workflows/regress.yml`, ADR 0013 D458) builds the app before and after a change, uses both on one Mac as a person does, and reports what got worse in features, looks, speed and the words heard. Run it for a change that is large or that touches takes, pages or performance.

1. Add the label `regress` to the pull request, or run `gh workflow run Regress --ref main -f head=<branch>`. It takes over an hour, and a push while the label is on starts it again, so add the label once the work is finished.
2. Read the summary of its report job (in the run itself: another label on the pull request adds a newer run that is skipped), then `gh run download <run-id> -n regress-report` and open `report.html`, which shows every picture before and after.
3. `broken` must be fixed. `different` is fine only when the change meant it: look at each one. `unknown` was not seen, or failed before and after in two ways: run it again or look yourself. `already` failed before the change for the same reason.
4. A new page, setting or feature gets a step in `script/regress/collect.py`. After a change to those scripts, add the label `regress-faults`: it breaks the app on purpose and fails unless the report notices.

## Changelog

A pull request says what it changes for the person in a change file of its own, never in CHANGELOG.md: two pull requests that each add a line to the same CHANGELOG.md list conflict on GitHub, which then runs no CI on them and will not merge them (ADR 0014 D136).

1. Add `changes/<name>.md`, the name in lowercase letters, digits and hyphens (the branch's name fits). It holds a Keep a Changelog section heading such as `### Added`, `### Changed` or `### Fixed`, a blank line, and one `- ` line per change, written as a line under Unreleased in CHANGELOG.md was. One file may hold more than one section. `script/changelog.py` shows the form.
2. The lint checks each change file's form. On a `feat`, `fix` or `perf` pull request that touches Sources/ or Resources/, it fails when the pull request adds no change file, and on any pull request it fails when a line is added under Unreleased in CHANGELOG.md without folding.
3. Before a release, or whenever CHANGELOG.md should be current, run `python3 -I script/changelog.py fold` on fresh main and open a `docs(changelog)` pull request with CHANGELOG.md and the deleted change files. It puts each file's lines at the top of their section under Unreleased, the file that landed last on top, as lines added by hand were.

## Snapshot references

AwaazUITests compares screenshots with references recorded on GitHub's `xcode-27` runner, which draws every screen the same on every run. A pull request that changes a view carries its own new references, recorded by CI's record-snapshots job and reviewed in the pull request:

1. Push the change, then run `gh workflow run CI --ref <branch> -f record_snapshots=true`. It records every reference on the runner and writes a review sheet for each one that differs from main.
2. When the run succeeds, run `script/snapshot-pull.sh <run-id>`. It replaces `Tests/AwaazUITests/__Snapshots__` with the run's references, so one no test draws any more is deleted, copies the sheets into `.build/snapshot-review`, and prints each sheet's path.
3. Look at every sheet, then commit the PNGs and the deletions and push. Name the changed screens in the pull request's Verification.

`script/lint-repo.py` fails on a reference no test draws and on a compare with no reference, before any build. Delete a test's references with the test.

Never record references on a Mac, the maintainer's included: a Mac draws a pixel apart from the runner, so CI fails on its references. When CI's comparison fails because GitHub updated the runner's image, the same three steps fix it; the failure message says so.

## What only the maintainer runs

Some checks need the maintainer's own Mac, data, grants or display. They run only when the maintainer runs them at a terminal, so a pull request's CI proof does not include them:

- `script/release.sh`, the one local build of the app. It refuses without a terminal, and when GitHub has not passed E2E on the same code, unless `AWAAZ_SKIP_E2E=1` is set. Before it installs it runs the UI tests, and any of the other tests and the two sanitizers that GitHub has not passed on the same code. After it installs it deletes the build folders. It draws AwaazUITests' screenshots but does not compare them, since they match only the runner's drawing.
- `script/dictionary-replay.py`, `script/motion-strip.sh`, `script/probe-system-audio.sh` and `script/profile-probe.sh`, and the opt-in `swift test` runs that some ADR records describe: the benchmarks, the check over real transcripts, and the speaker models.

The reasons behind the code are in [docs/adr](docs/adr/).
