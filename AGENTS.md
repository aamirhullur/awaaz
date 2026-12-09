# Awaaz

Awaaz is a macOS menu bar app for on-device dictation and meeting transcripts.

## Checks run on GitHub CI

Builds and tests run on GitHub's macOS runners, never on the maintainer's Mac (ADR 0014 D123). Do not run `swift build`, `swift test`, `xcodebuild`, `script/build.sh`, `script/check.sh`, `script/verify.py`, `script/e2e.sh`, `script/run.sh` or `script/fetch-models.sh` there. The one local build is `script/release.sh`, which the maintainer runs at a terminal.

- Open a pull request and push to it. Lint runs on every change. CI (`.github/workflows/ci.yml`: the format check, strict lint, every test suite but the screenshot suite AwaazUITests, and the flake gate) runs unless only Markdown or `docs/` changed. E2E (`.github/workflows/e2e.yml`) runs when the app, its resources, the package or the E2E tests change.
- Start a run on any pushed branch, with or without a pull request: `gh workflow run CI --ref <branch>`, and `gh workflow run E2E --ref <branch>` for the end-to-end suites.
- Read the results with gh: `gh pr checks <number>`, `gh run list --branch <branch>`, `gh run view <run-id> --log-failed`, and `gh run download <run-id>` for the logs and screenshots a run uploads.
- Lint locally, which builds nothing: `python3 -I script/lint-repo.py` for the repo's text, ADR pointers and Markdown, on any machine with Python 3, and `xcrun swift-format lint --strict --configuration .swift-format <files>` for the Swift files you changed, on a Mac with Xcode 27.

AwaazUITests compares screenshots that match only on the Mac that recorded them, so it runs only in `script/release.sh`, which also runs both sanitizers before a release.

The reasons behind the code are in [docs/adr](docs/adr/).
