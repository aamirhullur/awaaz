#!/usr/bin/env bash
# ADR 0014 D56
# ADR 0014 D123
# ADR 0014 D128
set -uo pipefail

echo "Awaaz builds and tests run on GitHub CI; script/ci_only.py refuses them here and says what is allowed."
echo "Run them: a pull request runs Lint on every change, CI unless only Markdown, docs or other files no test reads changed, and E2E when the app changes. On any pushed branch: gh workflow run CI --ref <branch> (add -f gate_base=<sha> for the flake gate) and gh workflow run E2E --ref <branch>. A push with no pull request starts nothing."
echo "Read them: gh pr checks <number>, gh run list --branch <branch>, gh run view <run-id> --log-failed."
if [ "$(uname -s)" = Darwin ] && xcrun --find swift-format >/dev/null 2>&1; then
  echo "Lint here, which builds nothing: python3 -I script/lint-repo.py, and for the Swift files you changed xcrun swift-format format --configuration .swift-format -i <files> then git diff --exit-code, and xcrun swift-format lint --strict --configuration .swift-format <files>."
else
  echo "Lint here, which builds nothing: python3 -I script/lint-repo.py. swift-format needs Xcode, so CI runs it."
fi
