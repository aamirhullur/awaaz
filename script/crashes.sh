#!/usr/bin/env bash
# Groups the crash reports macOS wrote for Awaaz and Awaaz Dev by cause: the exception and the
# first frames of the app's own on the crashed thread. Each cause is one line with how often it
# crashed, when first and last, and in which builds, so a crash that keeps coming back reads as
# one problem, not twenty reports (2026-10-28: 21 reports in a week, of five causes).
#
# With --new it says only causes it has not seen before, posts a notification for them and
# remembers them: for a daily run. Without it nothing is remembered. The causes seen are kept in ~/Library/Logs/Awaaz/crash-causes.txt.
#
# Usage: script/crashes.sh [--days <n>] [--new]   (7 days by default)
set -euo pipefail

DAYS=7
NEW=0
while [ $# -gt 0 ]; do
  case "$1" in
    --days) DAYS="$2"; shift 2 ;;
    --new) NEW=1; shift ;;
    *) echo "usage: script/crashes.sh [--days <n>] [--new]" >&2; exit 64 ;;
  esac
done

REPORTS="$HOME/Library/Logs/DiagnosticReports"
SEEN="$HOME/Library/Logs/Awaaz/crash-causes.txt"
mkdir -p "$(dirname "$SEEN")"
touch "$SEEN"

# -I: the reports are data, read with no module from the working folder.
python3 -I - "$REPORTS" "$DAYS" "$NEW" "$SEEN" <<'PY'
import collections, json, os, subprocess, sys, time

reports, days, new, seen_path = sys.argv[1], float(sys.argv[2]), sys.argv[3] == "1", sys.argv[4]
since = time.time() - days * 86400
wrappers = ("partial apply for ", "thunk for ", "specialized ", "static ", "@objc ")

def readable(symbol):
    text = symbol
    changed = True
    while changed:
        changed = False
        for wrapper in wrappers:
            if text.startswith(wrapper):
                text, changed = text[len(wrapper):], True
        for closure in ("closure #", "implicit closure #"):
            if text.startswith(closure) and " in " in text:
                text, changed = text.split(" in ", 1)[1], True
    return text

causes = collections.defaultdict(list)
folders = [reports, os.path.join(reports, "Retired")]
for folder in folders:
    if not os.path.isdir(folder):
        continue
    for name in os.listdir(folder):
        if not (name.startswith("Awaaz") and name.endswith(".ips")):
            continue
        path = os.path.join(folder, name)
        if os.path.getmtime(path) < since:
            continue
        try:
            header, body = open(path, encoding="utf-8").read().split("\n", 1)
            header, body = json.loads(header), json.loads(body)
        except (OSError, ValueError):
            continue
        app = header.get("app_name") or name.split("-20")[0]
        exception = body.get("exception", {})
        kind = exception.get("signal") or exception.get("type") or "crash"
        threads, images = body.get("threads", []), body.get("usedImages", [])
        crashed = body.get("faultingThread", 0)
        frames = threads[crashed].get("frames", []) if crashed < len(threads) else []
        # The app's own frames, a compiler thunk (its symbol a bare function type) left out.
        own = [
            readable(frame["symbol"]) for frame in frames
            if "symbol" in frame and frame.get("imageIndex", -1) < len(images)
            and images[frame["imageIndex"]].get("name") == app
        ]
        own = [symbol for symbol in own if not symbol.startswith("@")][:2]
        cause = f"{kind} in {' < '.join(own)}" if own else kind
        build = header.get("build_version") or "?"
        causes[cause].append((os.path.getmtime(path), app, build))

seen = set(line.strip() for line in open(seen_path, encoding="utf-8") if line.strip())
fresh = [cause for cause in causes if cause not in seen]
shown = fresh if new else list(causes)
shown.sort(key=lambda cause: -len(causes[cause]))

def day(stamp):
    return time.strftime("%m-%d %H:%M", time.localtime(stamp))

if not shown:
    print("no new crash causes" if new else f"no Awaaz crashes in {days:g} days")
for cause in shown:
    crashes = sorted(causes[cause])
    apps = ", ".join(sorted({app for _, app, _ in crashes}))
    builds = ", ".join(sorted({build for _, _, build in crashes}))
    mark = "NEW " if cause in fresh else ""
    print(f"{mark}{len(crashes):3} x {cause}")
    print(f"        {apps}, builds {builds}, {day(crashes[0][0])} to {day(crashes[-1][0])}")

if new:
    with open(seen_path, "a", encoding="utf-8") as file:
        for cause in fresh:
            file.write(cause + "\n")

if new and fresh:
    count = sum(len(causes[cause]) for cause in fresh)
    title = f"Awaaz: {len(fresh)} new crash cause" + ("s" if len(fresh) > 1 else "")
    message = f"{count} crash reports. Run script/crashes.sh to see them."
    script = f"display notification {json.dumps(message)} with title {json.dumps(title)}"
    subprocess.run(["/usr/bin/osascript", "-e", script], check=False)
PY
