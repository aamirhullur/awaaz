#!/usr/bin/env bash
# Installs the post-commit hook that verifies main in the background: each commit on main, in
# the main checkout, starts script/verify.py --background, which runs the tests and both
# sanitizers at background priority, one run at a time, and keeps each target's result by
# content. By the time script/release.sh ships, the code is usually verified already, and the
# release only looks the results up. Commits on other branches and in worktrees start nothing.
# Its log is ~/Library/Logs/Awaaz/verify.log. Safe to run again; it replaces only its own hook.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOKS="$(git -C "$ROOT_DIR" rev-parse --path-format=absolute --git-common-dir)/hooks"
HOOK="$HOOKS/post-commit"
MARK="# awaaz verify hook"

if [ -e "$HOOK" ] && ! grep -q "$MARK" "$HOOK"; then
  echo "error: $HOOK exists and is not this script's; merge it by hand" >&2
  exit 1
fi
mkdir -p "$HOOKS"
cat > "$HOOK" <<HOOK
#!/usr/bin/env bash
$MARK
# Only main, only in the main checkout: a worktree's commits are verified when they land.
[ "\$(git rev-parse --abbrev-ref HEAD)" = main ] || exit 0
[ "\$(git rev-parse --show-toplevel)" = "$ROOT_DIR" ] || exit 0
mkdir -p "\$HOME/Library/Logs/Awaaz"
nohup "$ROOT_DIR/script/verify.py" --background >>"\$HOME/Library/Logs/Awaaz/verify.log" 2>&1 &
exit 0
HOOK
chmod +x "$HOOK"
echo "==> installed $HOOK"
