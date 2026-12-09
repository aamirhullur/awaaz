#!/usr/bin/env bash
# ADR 0014 D56
# ADR 0014 D123
set -uo pipefail

echo "Awaaz checks run on GitHub CI, not on this machine: do not run swift build, swift test, xcodebuild, script/build.sh, script/check.sh, script/verify.py, script/e2e.sh, script/run.sh or script/fetch-models.sh here. The one local build is script/release.sh, the maintainer's install at a terminal."
echo "Run them: open a pull request (Lint, CI and, when the app changes, E2E start on each push), or start a run on any pushed branch with gh workflow run CI --ref <branch> and gh workflow run E2E --ref <branch>."
echo "Read them: gh pr checks <number>, gh run list --branch <branch>, gh run view <run-id> --log-failed."
if [ "$(uname -s)" = Darwin ] && xcrun --find swift-format >/dev/null 2>&1; then
  echo "Lint here, which builds nothing: python3 -I script/lint-repo.py, and xcrun swift-format lint --strict --configuration .swift-format <files> for the Swift files you changed."
else
  echo "Lint here, which builds nothing: python3 -I script/lint-repo.py. swift-format needs Xcode, so CI runs it."
fi
