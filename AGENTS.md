# Awaaz

Awaaz is a macOS menu bar app for on-device dictation and meeting transcripts.

## Checks run on GitHub CI

Builds and tests run on GitHub's macOS runners (ADR 0014 D123). An agent never runs anything that invokes `swift`, `swiftc` or `xcodebuild` on the maintainer's Mac, directly or through a script: no `swift build` or `swift test`, and no `script/build.sh`, `script/check.sh`, `script/verify.py` or `script/fetch-models.sh`, nor any of the maintainer's tools below.

- Open a pull request and push to it. Lint runs on every change. CI (`.github/workflows/ci.yml`: the format check, strict lint, every test suite but the screenshot suite AwaazUITests, and the flake gate) runs unless the change is only Markdown, `docs/`, `LICENSE`, `assets/`, `.greptile/` or `.gitignore`. E2E (`.github/workflows/e2e.yml`) runs when the app, its resources, the package or the E2E tests change. A push to a branch with no pull request starts nothing.
- Start a run on any pushed branch, with or without a pull request: `gh workflow run CI --ref <branch>`, and `gh workflow run E2E --ref <branch>` for the end-to-end suites. A CI run started this way skips the flake gate unless it is given `-f gate_base=<sha>`, the commit to compare with.
- Read the results with gh: `gh pr checks <number>`, `gh run list --branch <branch>`, `gh run view <run-id> --log-failed`, and `gh run download <run-id>` for the logs and screenshots a run uploads.
- Lint locally, which builds nothing: `python3 -I script/lint-repo.py` for the repo's text, ADR pointers and Markdown, and the source-scan registries of Tests/AwaazTests (IdleFreeTests, ConcurrencyEscapesTests and the rest, ADR 0014 D125), on any machine with Python 3. Run it before every push: a registry left unchanged fails CI's Mac job about 10 minutes later. `--commit <rev>` lints a commit's tree instead of the working tree. On a Mac with Xcode 27, CI's format check is `xcrun swift-format format --configuration .swift-format -i <files>` on the Swift files you changed and then `git diff --exit-code`, and its lint is `xcrun swift-format lint --strict --configuration .swift-format <files>`.

## What only the maintainer runs

Some checks need the maintainer's own Mac, data, grants or display. They run only when the maintainer runs them at a terminal, or asks an agent at that moment to run one for him, so a pull request's CI proof does not include them:

- `script/release.sh`, the one local build of the app. It refuses without a terminal, and before it installs it runs every test suite, AwaazUITests included, and both sanitizers.
- The post-commit hook `script/install-hooks.sh` installs, which runs the tests in the background after each of the maintainer's commits to main in the main checkout.
- `script/e2e.sh`, the only run of the seven E2E tests that skip on the runner (`.github/e2e-expected-skips.tsv`) and of the comparison of E2E screenshots with their references. A pull request's E2E run covers neither.
- `script/dictionary-replay.py`, `script/motion-strip.sh`, `script/snapshot-review.sh`, `script/probe-system-audio.sh` and `script/profile-probe.sh`, and the opt-in `swift test` runs that some ADR records describe: the benchmarks, the check over real transcripts, and the speaker models.

AwaazUITests compares screenshots with references that match only on the Mac that recorded them, so agents cannot re-record them. A pull request that changes a view says in its Verification that its snapshot references are not re-recorded and names the snapshot tests it affects, and the maintainer re-records them on that Mac before the next `script/release.sh` run.

The reasons behind the code are in [docs/adr](docs/adr/).
