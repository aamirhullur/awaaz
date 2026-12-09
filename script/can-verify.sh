#!/usr/bin/env bash
# ADR 0014 D56
# ADR 0014 D123
set -uo pipefail

echo "Awaaz checks run on GitHub CI, not on this machine: never run anything that invokes swift, swiftc or xcodebuild here, directly or through a script (swift build, swift test, script/build.sh, script/check.sh, script/verify.py, script/fetch-models.sh). script/release.sh, script/e2e.sh and the other tools AGENTS.md lists are the maintainer's, run at a terminal."
echo "Run them: a pull request runs Lint on every change, CI unless only Markdown, docs or other files no test reads changed, and E2E when the app changes. On any pushed branch: gh workflow run CI --ref <branch> (add -f gate_base=<sha> for the flake gate) and gh workflow run E2E --ref <branch>. A push with no pull request starts nothing."
echo "Read them: gh pr checks <number>, gh run list --branch <branch>, gh run view <run-id> --log-failed."
if [ "$(uname -s)" = Darwin ] && xcrun --find swift-format >/dev/null 2>&1; then
  echo "Lint here, which builds nothing: python3 -I script/lint-repo.py, and for the Swift files you changed xcrun swift-format format --configuration .swift-format -i <files> then git diff --exit-code, and xcrun swift-format lint --strict --configuration .swift-format <files>."
else
  echo "Lint here, which builds nothing: python3 -I script/lint-repo.py. swift-format needs Xcode, so CI runs it."
fi
