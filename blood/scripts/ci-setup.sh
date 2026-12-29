#!/usr/bin/env bash
# Installs the pinned Blood compiler on a GitHub runner, and the SQLCipher library the store links.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "ci-setup.sh runs on GitHub's runners only" >&2; exit 2; }

version=0.0.26
# The commit of v0.0.26, so the installer read is the one reviewed.
commit=5e39bf1df33b6f948a10ad29dc8060682bf0233d
installer="$RUNNER_TEMP/blood-install.sh"
curl -fsSL "https://raw.githubusercontent.com/anomalyco/blood/$commit/tools/install/install.sh" -o "$installer"
sh "$installer" --version "$version"
echo "$HOME/.blood/bin" >> "$GITHUB_PATH"
"$HOME/.blood/bin/blood" --version
if [ "$(uname)" = Linux ]; then
  sudo apt-get update -qq
  sudo apt-get install -y -qq libsqlcipher-dev
else
  "$here/scripts/build-sqlcipher.sh"
fi
