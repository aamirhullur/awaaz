#!/usr/bin/env -S python3 -I
"""Denies an agent's shell command that looks like it quits or kills the person's own Awaaz or
Awaaz Dev: a kill word (pkill, killall, kill, an osascript quit, launchctl stop, kill or bootout)
and the word Awaaz anywhere in the same command text. Claude Code runs it before each Bash call
(the PreToolUse hook in .claude/settings.json) with the call as JSON on stdin; it prints a deny
decision with its reason, or nothing to let the command run. Nothing is parsed, so a command in
a here-document, a substitution, eval or bash -c is caught the same.

    python3 -I script/agent-guard.py --self-test   checks sample commands, and runs release.sh,
                                                    run.sh and dev-sync.sh with every command
                                                    they call faked, with and without a terminal
"""

import json
import os
import pty
import re
import shlex
import subprocess
import sys
import tempfile

KILL = re.compile(r"(?<![\w-])(pkill|killall|kill)(?![\w-])|\blaunchctl\s+(stop|kill|bootout)\b")
OSASCRIPT_QUIT = re.compile(r"\bquit\b", re.IGNORECASE)
AWAAZ = re.compile(r"awaaz", re.IGNORECASE)
REASON = ("this looks like it quits or kills the person's Awaaz or Awaaz Dev, which they are "
          "using; ask them to do it. If it only mentions that in text, such as a commit message, "
          "write the text to a file with the Write tool and pass the file, as in git commit -F")


# ADR 0014 D118
def trips(command):
    kills = KILL.search(command) or ("osascript" in command and OSASCRIPT_QUIT.search(command))
    return bool(kills and AWAAZ.search(command))


def decide(event):
    if not trips(str((event.get("tool_input") or {}).get("command", ""))):
        return None
    return {"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
                                   "permissionDecisionReason": REASON}}


DENIED = [
    "pkill -x Awaaz", "pkill -x 'Awaaz Dev'", "killall Awaaz", "sudo killall 'Awaaz Dev'",
    "kill $(pgrep -x Awaaz)", "pkill -f awaaz", "osascript -e 'quit app \"Awaaz\"'",
    "osascript -e 'quit application \"Awaaz Dev\"'",
    "osascript -e 'tell application \"Awaaz\" to quit'",
    "launchctl stop com.razah.awaaz", "launchctl kill TERM gui/501/com.razah.awaaz",
    "launchctl bootout gui/501/com.razah.awaaz",
    "bash <<'EOF'\npkill -x Awaaz\nEOF", 'echo "$(true; pkill -x Awaaz)"',
    "eval 'pkill -x Awaaz'", "bash -c 'killall Awaaz'", "if true; then pkill -x Awaaz; fi",
    "for x in 1; do killall 'Awaaz Dev'; done",
]
ALLOWED = [
    "pkill -x Finder", "killall Dock", "kill 1234", "bash <<'EOF'\npkill -x Finder\nEOF",
    'echo "$(true; pkill -x Finder)"', "eval 'kill 1234'", "bash -c 'killall Dock'",
    "osascript -e 'quit app \"Notes\"'", "launchctl stop com.example.tool",
    "git commit -F commit-message.txt", "pgrep -x Awaaz", "open -a Awaaz",
    "tmux kill-session -t awaaz-tests", "cat script/release.sh", "sed -n 1,10p script/run.sh",
    "git grep -n pkill -- script", "script/run.sh", "script/release.sh", "script/dev-sync.sh", "",
]


COPIED = ("release.sh", "run.sh", "dev-sync.sh", "person-only.sh")
APPS = ("Applications/Awaaz.app/Contents/MacOS/Awaaz", "dist/Awaaz Dev.app/Contents/MacOS/Awaaz Dev")
FAKED = ("bin/pkill", "bin/pgrep", "bin/rm", "bin/ditto", "bin/open", "bin/plutil", "bin/mktemp",
         "script/verify.py", "script/build.sh", "script/github-checks.py") + APPS
REFUSED = "for a person at a terminal"
TIDIED = "/.build "
UI_ONLY = "verify.py tests --only AwaazUITests --from-release"
# ADR 0014 D139
RUNS = [
    ("release.sh", False, []),
    ("run.sh", False, []),
    ("dev-sync.sh", False, []),
    ("release.sh", True, [UI_ONLY, "build.sh", "pkill -x Awaaz", "ditto", TIDIED],
     {"typed": "yes", "missing": "", "never": ["verify.py thread", "verify.py address"]}),
    ("release.sh", True, ["verify.py tests --from-release", "verify.py thread", "verify.py address", "ditto", TIDIED],
     {"typed": "yes", "missing": "tests thread address", "never": [UI_ONLY]}),
    ("release.sh", True, [UI_ONLY, "verify.py address", "ditto", TIDIED],
     {"typed": "yes", "missing": "address", "never": ["verify.py thread"]}),
    ("release.sh", True, ["verify.py tests --from-release", "ditto"],
     {"typed": "yes", "missing": None, "skip": "1", "skip_e2e": "1", "never": ["verify.py thread", "verify.py address"]}),
    # ADR 0014 D147
    ("release.sh", True, [UI_ONLY, "ditto", TIDIED], {"typed": "yes", "missing": "e2e", "skip_e2e": "1"}),
    ("release.sh", True, [], {"typed": "yes", "missing": "e2e", "stops": "end-to-end tests"}),
    ("release.sh", True, [], {"typed": "yes", "missing": None, "stops": "end-to-end tests"}),
    ("run.sh", True, ["pkill -x Awaaz Dev", "Awaaz Dev --prewarm", "open --env"]),
    ("dev-sync.sh", True, ["--export-vocabulary", "--import-vocabulary", "pkill -x Awaaz Dev", "open --env"]),
]


def sandboxed(root, name, terminal, typed=None, missing="", skip="0", skip_e2e="0"):
    with tempfile.TemporaryDirectory() as folder:
        record = os.path.join(folder, "ran")
        for copied in COPIED:
            with open(os.path.join(root, "script", copied)) as handle:
                text = handle.read().replace("/Applications/", os.path.join(folder, "Applications") + "/")
            os.makedirs(os.path.join(folder, "script"), exist_ok=True)
            with open(os.path.join(folder, "script", copied), "w") as handle:
                handle.write(text)
            os.chmod(os.path.join(folder, "script", copied), 0o755)
        for fake in FAKED:
            path = os.path.join(folder, fake)
            os.makedirs(os.path.dirname(path), exist_ok=True)
            printed = 'echo "$HOME/made"\n' if fake == "bin/mktemp" else ""
            if fake == "script/github-checks.py":
                printed = "exit 1\n" if missing is None else f"echo {shlex.quote(missing)}\n"
            with open(path, "w") as handle:
                handle.write(f'#!/bin/sh\necho "$(basename "$0") $*" >> "{record}"\n{printed}')
            os.chmod(path, 0o755)
        command = ["bash", os.path.join(folder, "script", name)]
        stdin = subprocess.DEVNULL
        if typed:
            master, stdin = pty.openpty()
            os.write(master, f"{typed}\n".encode())
        elif terminal:
            command = (["script", "-q", "/dev/null", *command] if sys.platform == "darwin"
                       else ["script", "-qec", shlex.join(command), "/dev/null"])
        result = subprocess.run(
            command, stdin=stdin, capture_output=True, text=True, timeout=60,
            env={"PATH": os.path.join(folder, "bin") + os.pathsep + os.environ["PATH"],
                 "HOME": folder, "AWAAZ_SKIP_SANITIZERS": skip, "AWAAZ_SKIP_E2E": skip_e2e})
        if typed:
            os.close(master)
            os.close(stdin)
        ran = open(record).read() if os.path.exists(record) else ""
        return result, ran


def run_failure(root, name, terminal, expected, given=None):
    given = dict(given or {})
    never, stops = given.pop("never", []), given.pop("stops", None)
    result, ran = sandboxed(root, name, terminal, **given)
    output = (result.stdout + result.stderr).strip()
    if stops:
        ran = [line for line in ran.splitlines() if not line.startswith("github-checks.py")]
        if result.returncode != 0 and stops in result.stderr and not ran:
            return None
        return f"{name} should have stopped, given {given}: exit {result.returncode}, output {output!r}, ran {ran}"
    if terminal:
        missing = [step for step in expected if step not in ran]
        extra = [step for step in never if step in ran]
        if result.returncode == 0 and not missing and not extra:
            return None
        return (f"{name} at a terminal, given {given}: exit {result.returncode}, missing {missing}, "
                f"ran but should not have {extra}, output {output!r}")
    if result.returncode != 0 and REFUSED in result.stderr and not ran:
        return None
    return f"{name} without a terminal: exit {result.returncode}, output {output!r}, ran {ran.strip()!r}"


def self_test():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    failures = [f"not denied: {command}" for command in DENIED
                if not decide({"tool_input": {"command": command}})]
    failures += [f"denied: {command}" for command in ALLOWED
                 if decide({"tool_input": {"command": command}})]
    failures += [failure for run in RUNS for failure in [run_failure(root, *run)] if failure]
    for failure in failures:
        print(failure)
    print(f"agent-guard: {len(DENIED) + len(ALLOWED) + len(RUNS) - len(failures)} passed, "
          f"{len(failures)} failed")
    return 1 if failures else 0


def main():
    if sys.argv[1:] == ["--self-test"]:
        return self_test()
    decision = decide(json.load(sys.stdin))
    if decision:
        print(json.dumps(decision))
    return 0


if __name__ == "__main__":
    sys.exit(main())
