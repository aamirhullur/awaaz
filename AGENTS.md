# Awaaz

Awaaz is a macOS menu bar app for on-device dictation and meeting transcripts.

## Checks run on GitHub CI

Builds and tests run on GitHub's macOS runners. `script/ci_only.py` refuses them on any other machine and says what may run there (ADR 0014 D128).

- Open a pull request and push to it. Lint runs on every change. CI (`.github/workflows/ci.yml`: the format check, strict lint, every test suite, the screenshot suite AwaazUITests included, and the flake gate) runs unless the change is only Markdown, `docs/`, `LICENSE`, `assets/`, `.greptile/` or `.gitignore`. E2E (`.github/workflows/e2e.yml`) runs when the app, its resources, the package or the E2E tests change. A push to a branch with no pull request starts nothing.
- Start a run on any pushed branch, with or without a pull request: `gh workflow run CI --ref <branch>`, and `gh workflow run E2E --ref <branch>` for the end-to-end suites. A CI run started this way skips the flake gate unless it is given `-f gate_base=<sha>`, the commit to compare with.
- Read the results with gh: `gh pr checks <number>`, `gh run list --branch <branch>`, `gh run view <run-id> --log-failed`, and `gh run download <run-id>` for the logs and screenshots a run uploads.
- Lint locally, which builds nothing: `python3 -I script/lint-repo.py` for the repo's text, ADR pointers and Markdown, and the source-scan registries of Tests/AwaazTests (IdleFreeTests, ConcurrencyEscapesTests and the rest, ADR 0014 D125), and a mutating call as the whole condition of `#expect` or `#require`, which does not compile (ADR 0014 D129), and a closure whose only `try` is inside `#expect(...)` or `#require(...)`, which Swift infers as non-throwing so the build fails (ADR 0014 D135), and a declaration in Sources that only Tests use (ADR 0014 D130), and an `exclude:` entry in Package.swift that names no file (ADR 0014 D132), on any machine with Python 3. Run it before every push: a registry left unchanged fails CI's Mac job about 10 minutes later. `--commit <rev>` lints a commit's tree instead of the working tree. On a Mac with Xcode 27, CI's format check is `xcrun swift-format format --configuration .swift-format -i <files>` on the Swift files you changed and then `git diff --exit-code`, and its lint is `xcrun swift-format lint --strict --configuration .swift-format <files>`.

## Snapshot references

AwaazUITests compares screenshots with references recorded on GitHub's `xcode-27` runner, which draws every screen the same on every run. A pull request that changes a view carries its own new references, recorded by CI's record-snapshots job and reviewed in the pull request:

1. Push the change, then run `gh workflow run CI --ref <branch> -f record_snapshots=true`. It records every reference on the runner and writes a review sheet for each one that differs from main.
2. When the run succeeds, run `script/snapshot-pull.sh <run-id>`. It replaces `Tests/AwaazUITests/__Snapshots__` with the run's references, so one no test draws any more is deleted, copies the sheets into `.build/snapshot-review`, and prints each sheet's path.
3. Look at every sheet, then commit the PNGs and the deletions and push. Name the changed screens in the pull request's Verification.

`script/lint-repo.py` fails on a reference no test draws and on a compare with no reference, before any build. Delete a test's references with the test.

Never record references on a Mac, the maintainer's included: a Mac draws a pixel apart from the runner, so CI fails on its references. When CI's comparison fails because GitHub updated the runner's image, the same three steps fix it; the failure message says so.

## What only the maintainer runs

Some checks need the maintainer's own Mac, data, grants or display. They run only when the maintainer runs them at a terminal, so a pull request's CI proof does not include them:

- `script/release.sh`, the one local build of the app. It refuses without a terminal, and before it installs it runs every test suite and both sanitizers. It draws AwaazUITests' screenshots but does not compare them, since they match only the runner's drawing.
- `script/dictionary-replay.py`, `script/motion-strip.sh`, `script/probe-system-audio.sh` and `script/profile-probe.sh`, and the opt-in `swift test` runs that some ADR records describe: the benchmarks, the check over real transcripts, and the speaker models.

The reasons behind the code are in [docs/adr](docs/adr/).
