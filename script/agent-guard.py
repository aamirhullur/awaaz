#!/usr/bin/env -S python3 -I
"""Denies an agent's shell command that would quit or replace the person's own Awaaz: pkill or
killall of Awaaz or Awaaz Dev, script/release.sh and script/run.sh. Claude Code runs it before
each Bash call (the PreToolUse hook in .claude/settings.json) with the call as JSON on stdin;
it prints a deny decision with its reason, or nothing to let the command run.

    python3 -I script/agent-guard.py --self-test   checks sample commands, and that
                                                    release.sh refuses without a terminal
"""

import json
import os
import re
import shlex
import subprocess
import sys
import tempfile

ASK = "ask the person to run it in their own terminal"
SCRIPTS = {
    "release.sh": f"script/release.sh quits Awaaz and replaces /Applications/Awaaz.app; {ASK}",
    "run.sh": f"script/run.sh quits Awaaz Dev and opens a new build; {ASK}",
}
QUIT = f"this quits the person's Awaaz or Awaaz Dev; {ASK}"
PREFIXES = {"sudo", "exec", "time", "command", "env", "nice", "nohup", "timeout", "caffeinate",
            "bash", "sh", "zsh", "lockf"}
TAKES_ARGUMENT = {"lockf"}


def program(segment):
    try:
        words = shlex.split(segment)
    except ValueError:
        words = segment.split()
    index, skip = 0, 0
    while index < len(words):
        word = words[index]
        if word.startswith("-") or re.fullmatch(r"\w+=.*|[\d.]+[smhd]?", word):
            index += 1
        elif os.path.basename(word) in PREFIXES:
            skip += os.path.basename(word) in TAKES_ARGUMENT
            index += 1
        elif skip:
            skip -= 1
            index += 1
        else:
            return words[index:]
    return []


# ADR 0014 D118
def reason(command):
    for segment in re.split(r"&&|\|\||\$\(|[;|&\n()`]", command):
        words = program(segment)
        if not words:
            continue
        name = os.path.basename(words[0])
        if name in SCRIPTS:
            return SCRIPTS[name]
        if name in ("pkill", "killall") and any("awaaz" in word.lower() for word in words[1:]):
            return QUIT
    return None


def decide(event):
    found = reason(str((event.get("tool_input") or {}).get("command", "")))
    if not found:
        return None
    return {"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
                                   "permissionDecisionReason": found}}


DENIED = [
    "script/release.sh", "./script/run.sh --fast", "AWAAZ_FLAVOR=e2e script/run.sh",
    "bash script/release.sh", "cd /repo && script/run.sh", "script/build.sh; script/run.sh",
    "/opt/awaaz/script/release.sh", "timeout 60 lockf -k /tmp/x.lock script/run.sh",
    "nice -n 10 script/release.sh", "echo $(script/run.sh)", "pkill -x Awaaz",
    "killall 'Awaaz Dev'", 'pkill -f "Awaaz Dev"', "sudo killall Awaaz",
]
ALLOWED = [
    "sed -n 1,10p script/run.sh", "git grep run.sh", "cat script/release.sh",
    "echo 'script/release.sh'", "git commit -m 'fix(release): ask before release.sh'",
    "pkill -x Finder", "pgrep -x Awaaz", "script/build.sh", "script/e2e.sh --i-am-away",
    "grep -n pkill script/release.sh", "",
]


def release_refuses(root):
    with tempfile.TemporaryDirectory() as folder:
        record = os.path.join(folder, "ran")
        os.makedirs(os.path.join(folder, "script"))
        os.makedirs(os.path.join(folder, "bin"))
        with open(os.path.join(root, "script", "release.sh")) as handle:
            text = handle.read().replace("/Applications/Awaaz.app", os.path.join(folder, "Awaaz.app"))
        with open(os.path.join(folder, "script", "release.sh"), "w") as handle:
            handle.write(text)
        stubs = [os.path.join(folder, "script", name) for name in ("verify.py", "build.sh")]
        stubs += [os.path.join(folder, "bin", name) for name in ("pkill", "rm", "ditto", "open")]
        for stub in stubs:
            with open(stub, "w") as handle:
                handle.write(f'#!/bin/sh\necho "$0 $*" >> "{record}"\n')
            os.chmod(stub, 0o755)
        result = subprocess.run(
            ["bash", os.path.join(folder, "script", "release.sh")], stdin=subprocess.DEVNULL,
            capture_output=True, text=True,
            env={"PATH": os.path.join(folder, "bin") + os.pathsep + os.environ["PATH"]})
        ran = open(record).read() if os.path.exists(record) else ""
        return result.returncode != 0 and "terminal" in result.stderr and not ran, result, ran


def self_test():
    failures = [f"not denied: {command}" for command in DENIED
                if not decide({"tool_input": {"command": command}})]
    failures += [f"denied: {command}" for command in ALLOWED
                 if decide({"tool_input": {"command": command}})]
    refused, result, ran = release_refuses(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    if not refused:
        failures.append(f"release.sh without a terminal: exit {result.returncode}, "
                        f"stderr {result.stderr.strip()!r}, ran {ran.strip()!r}")
    for failure in failures:
        print(failure)
    print(f"agent-guard: {len(DENIED) + len(ALLOWED) + 1 - len(failures)} passed, "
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
