#!/bin/bash
# Loads the extension in a throwaway headless Chromium (agent-browser) on the fixtures, served as
# meet.google.com from this machine, and prints what a stand-in host received. No window opens and
# no request leaves the machine: every other host name fails to resolve.
# Usage: browser/run.sh [--no-host]. EXTENSION=<dir> loads another copy of the extension.
# CHROMIUM=<binary> picks the browser; by default Playwright's Chrome for Testing, never an installed Chrome.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
extension=${EXTENSION:-$(cd "$here/../extension" && pwd)}
id=blcliebjnpmobfcgbkaaoobiebhcjmoa
port=${PORT:-18443}
session="meet-extension-$$"
chromium=${CHROMIUM:-}
if [ -z "$chromium" ]; then
  for app in "$HOME"/Library/Caches/ms-playwright/chromium-*/chrome-mac*/"Google Chrome for Testing.app"; do
    [ -d "$app" ] && chromium="$app/Contents/MacOS/Google Chrome for Testing"
  done
fi
if [ ! -x "$chromium" ]; then
  echo "No throwaway Chromium: run 'npx playwright install chromium' or set CHROMIUM" >&2
  exit 1
fi
work=$(mktemp -d)
record="$work/messages.jsonl"
with_host=1
[ "${1-}" = "--no-host" ] && with_host=0

cleanup() {
  local status=$?
  if [ "$status" != 0 ] && [ -f "$record" ]; then
    echo "== what the host received before the failure" >&2
    cat "$record" >&2
  fi
  agent-browser --session "$session" close >/dev/null 2>&1 || true
  pkill -f -- "--user-data-dir=$work/profile" 2>/dev/null || true
  kill "$server" 2>/dev/null && wait "$server" 2>/dev/null || true
  rm -rf "$work"
  rm -f "$HOME/.agent-browser/$session.target" "$HOME/.agent-browser/$session.config"
}

openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj "/CN=meet.google.com" \
  -addext "subjectAltName=DNS:meet.google.com" -keyout "$work/key.pem" -out "$work/cert.pem" 2>/dev/null
node "$here/serve.mjs" "$port" "$work/key.pem" "$work/cert.pem" "$work/served.log" &
server=$!
trap cleanup EXIT
trap 'exit 130' INT TERM

mkdir -p "$work/profile/NativeMessagingHosts"
if [ "$with_host" = 1 ]; then
  printf '#!/bin/sh\nexec "%s" "%s" "%s" "$@"\n' "$(command -v node)" "$here/host.mjs" "$record" > "$work/host.sh"
  chmod +x "$work/host.sh"
  cat > "$work/profile/NativeMessagingHosts/com.razah.awaaz.meet.json" <<EOF
{
  "name": "com.razah.awaaz.meet",
  "description": "Stand-in that records what Awaaz would receive",
  "path": "$work/host.sh",
  "type": "stdio",
  "allowed_origins": ["chrome-extension://$id/"]
}
EOF
fi

ab() { agent-browser --session "$session" "$@"; }

served() {
  echo "== pages this machine served as meet.google.com"
  sort "$work/served.log" | uniq -c
}

quiet_log() {
  echo "== console lines in the browser log (any is a failure)"
  if grep -E "CONSOLE|runtime\.lastError" "$work/profile/chrome_debug.log"; then
    echo "FAIL: the extension or the page logged something" >&2
    exit 1
  fi
  echo "(none)"
}

await_line() {
  local count=${2:-1}
  for _ in $(seq 1 60); do
    if [ -f "$record" ] && [ "$(grep -c -- "$1" "$record")" -ge "$count" ]; then return 0; fi
    sleep 0.1
  done
  echo "FAIL: fewer than $count lines matching $1" >&2
  return 1
}

show() {
  ab eval "fetch('/$1').then((r) => r.text()).then((t) => { document.body.innerHTML = new DOMParser().parseFromString(t, 'text/html').body.innerHTML; return '$1 shown'; })"
}

ab --executable-path "$chromium" --profile "$work/profile" --extension "$extension" --ignore-https-errors \
  --args "--headless=new
--host-resolver-rules=MAP meet.google.com:443 127.0.0.1:$port, MAP * ~NOTFOUND
--enable-logging
--v=0" open "https://meet.google.com/abc-defg-hij" >/dev/null
ab wait --load load >/dev/null
browser=$(ps -axo pid=,command= | grep -F -- "--user-data-dir=$work/profile" | grep -v -e "--type=" -e grep | head -1)
case "$browser" in
  *--headless=new*) echo "== browser runs headless, pid ${browser%% /*}, $(basename "$chromium")" ;;
  *) echo "FAIL: the browser is not headless" >&2; exit 1 ;;
esac
echo "== waiting screen: $(ab get title)"
sleep 1
[ -f "$record" ] && { echo "FAIL: the host started before the call" >&2; exit 1; }
echo "host not started before the call"

echo "== join"
show call.html
if [ "$with_host" = 0 ]; then
  sleep 2
  [ -f "$record" ] && { echo "FAIL: something was recorded with no host" >&2; exit 1; }
  echo "nothing recorded"
  echo "== Ada mutes and stops speaking, then the person leaves: the page must stay silent"
  ab eval "document.querySelector('.Oaajhc').className = 'gjg47c'; document.querySelector('[data-is-muted]').setAttribute('data-is-muted', 'true'); 'changed'"
  show left.html
  sleep 2
  echo "== the browser's own note on the missing host"
  grep -E "native messaging host" "$work/profile/chrome_debug.log" | sed -E 's/^.*\] //'
  served
  quiet_log
  exit 0
fi

await_line '"type":"roster"'
echo "== Ada goes quiet"
ab eval "document.querySelector('.Oaajhc').className = 'gjg47c'; 'quiet'"
await_line '"stopped","name":"Ada Okafor"'
echo "== the person mutes"
ab eval "document.querySelector('[data-is-muted]').setAttribute('data-is-muted', 'true'); 'muted'"
await_line '"type":"muted","value":true'
echo "== the person leaves"
show left.html
await_line '"type":"left"'
await_line "host exits"
echo "== the person rejoins, then the tab moves to another meeting code with the old tiles still drawn"
show call.html
await_line '"type":"roster"' 2
ab eval "history.pushState({}, '', '/xyz-wxyz-xyz'); location.pathname"
await_line '"type":"left"' 2
await_line "host exits" 2
ab eval "document.querySelector('.Oaajhc').className = 'gjg47c'; 'the old tiles change'"
show call.html
sleep 2
if grep -q '"code":"xyz-wxyz-xyz"' "$record"; then
  echo "FAIL: the new meeting was read from the old grid" >&2
  exit 1
fi
echo "nothing sent for the new meeting while the old grid is drawn, nor when it is drawn again"
echo "== Meet shows the new meeting's waiting screen, then its call"
show lobby.html
show call.html
await_line '"code":"xyz-wxyz-xyz"'
echo "== then the tab navigates away mid-call"
ab open "https://meet.google.com/left.html" >/dev/null
await_line '"type":"left"' 3
await_line "host exits" 3
echo "== what the host received"
cat "$record"
served
quiet_log
