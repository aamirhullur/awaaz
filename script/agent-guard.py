#!/usr/bin/env -S python3 -I
"""Denies an agent's shell command that would quit or replace the person's own Awaaz: pkill or
killall of Awaaz or Awaaz Dev, script/release.sh and script/run.sh. Claude Code runs it before
each Bash call (the PreToolUse hook in .claude/settings.json) with the call as JSON on stdin;
it prints a deny decision with its reason, or nothing to let the command run.

    python3 -I script/agent-guard.py --self-test   checks sample commands, and runs release.sh,
                                                    run.sh and dev-sync.sh with every command
                                                    they call faked, with and without a terminal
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
    "dev-sync.sh": f"script/dev-sync.sh copies the dictionary into Awaaz Dev and restarts it; {ASK}",
}
QUIT = f"this quits the person's Awaaz or Awaaz Dev; {ASK}"
PREFIXES = {"sudo", "exec", "time", "command", "env", "nice", "nohup", "timeout", "caffeinate",
            "lockf", "if", "then", "else", "elif", "fi", "do", "done", "while", "until", "!", "{",
            "}"}
TAKES_ARGUMENT = {"lockf"}
SHELLS = {"bash", "sh", "zsh"}
HEREDOC = re.compile(r"<<-?\s*(['\"]?)(\w+)\1")


def without_heredocs(command):
    kept, ends = [], []
    for line in command.split("\n"):
        if ends:
            if line.strip() == ends[0]:
                ends.pop(0)
            continue
        kept.append(line)
        ends += [match.group(2) for match in HEREDOC.finditer(line)]
    return "\n".join(kept)


def substitution(command, index):
    depth, cursor = 0, index
    while cursor < len(command):
        depth += {"(": 1, ")": -1}.get(command[cursor], 0)
        if depth == 0:
            return command[index + 1:cursor], cursor
        cursor += 1
    return command[index + 1:], cursor


def segments(command):
    found, current, quote, index = [], [], None, 0
    while index < len(command):
        char = command[index]
        if quote == "'":
            quote = None if char == "'" else quote
        elif char == "\\":
            current.append(command[index:index + 2])
            index += 2
            continue
        elif quote == '"' and command.startswith("$(", index):
            inner, index = substitution(command, index + 1)
            found.append(inner)
            current.append("x")
            index += 1
            continue
        elif quote == '"' and char == "`":
            close = command.find("`", index + 1)
            close = len(command) if close == -1 else close
            found.append(command[index + 1:close])
            current.append("x")
            index = close + 1
            continue
        elif quote == '"':
            quote = None if char == '"' else quote
        elif char in "'\"":
            quote = char
        elif char in ";&|()\n`":
            found.append("".join(current))
            current = []
            index += 1
            continue
        current.append(char)
        index += 1
    found.append("".join(current))
    return found


def program(segment):
    try:
        words = shlex.split(segment)
    except ValueError:
        words = segment.split()
    index, skip = 0, 0
    while index < len(words):
        word = os.path.basename(words[index])
        if word in SHELLS or word == "eval":
            rest = words[index + 1:]
            flags = [flag for flag in rest if flag.startswith("-")]
            if word == "eval":
                return ["eval", " ".join(rest)]
            if any("c" in flag for flag in flags if not flag.startswith("--")):
                return ["eval", next((part for part in rest if not part.startswith("-")), "")]
            index += 1
        elif words[index].startswith("-") or re.fullmatch(r"\w+=.*|[\d.]+[smhd]?", words[index]):
            index += 1
        elif word in PREFIXES:
            skip += word in TAKES_ARGUMENT
            index += 1
        elif skip:
            skip -= 1
            index += 1
        else:
            return words[index:]
    return []


# ADR 0014 D118
def reason(command, depth=0):
    for segment in segments(without_heredocs(command)):
        words = program(segment)
        if not words:
            continue
        name = os.path.basename(words[0])
        if name == "eval" and depth < 5:
            found = reason(words[1], depth + 1)
            if found:
                return found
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
    "killall 'Awaaz Dev'", "script/dev-sync.sh",
    "if true; then script/run.sh; fi", "for x in 1; do pkill -x Awaaz; done",
    "bash -c 'pkill -x Awaaz'", "sh -lc \"script/release.sh\"", "eval 'script/run.sh'",
    'echo "$(script/run.sh)"', "{ script/run.sh; }", 'pkill -f "Awaaz Dev"', "sudo killall Awaaz",
]
ALLOWED = [
    "sed -n 1,10p script/run.sh", "git grep run.sh", "cat script/release.sh",
    "echo 'script/release.sh'", "git commit -m 'fix(release): ask before release.sh'",
    "pkill -x Finder", "pgrep -x Awaaz", "script/build.sh", "script/e2e.sh --i-am-away",
    "grep -n pkill script/release.sh", "cat script/dev-sync.sh", "",
    "git commit -F - <<'EOF'\nfix(release): ask first\n\nscript/run.sh now asks first\nEOF",
    "git commit -m 'one\nscript/run.sh; pkill -x Awaaz\ntwo'", "echo 'a; script/run.sh'",
    "cat <<EOF > notes.txt\npkill -x Awaaz\nEOF",
]


COPIED = ("release.sh", "run.sh", "dev-sync.sh", "person-only.sh")
APPS = ("Applications/Awaaz.app/Contents/MacOS/Awaaz", "dist/Awaaz Dev.app/Contents/MacOS/Awaaz Dev")
FAKED = ("bin/pkill", "bin/pgrep", "bin/rm", "bin/ditto", "bin/open", "bin/plutil", "bin/mktemp",
         "script/verify.py", "script/build.sh") + APPS
REFUSED = "for a person at a terminal"
RUNS = [
    ("release.sh", False, []),
    ("run.sh", False, []),
    ("dev-sync.sh", False, []),
    ("run.sh", True, ["pkill -x Awaaz Dev", "Awaaz Dev --prewarm", "open --env"]),
    ("dev-sync.sh", True, ["--export-vocabulary", "--import-vocabulary", "pkill -x Awaaz Dev", "open --env"]),
]


def sandboxed(root, name, terminal):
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
            with open(path, "w") as handle:
                handle.write(f'#!/bin/sh\necho "$(basename "$0") $*" >> "{record}"\n{printed}')
            os.chmod(path, 0o755)
        command = ["bash", os.path.join(folder, "script", name)]
        if terminal:
            command = (["script", "-q", "/dev/null", *command] if sys.platform == "darwin"
                       else ["script", "-qec", shlex.join(command), "/dev/null"])
        result = subprocess.run(
            command, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60,
            env={"PATH": os.path.join(folder, "bin") + os.pathsep + os.environ["PATH"],
                 "HOME": folder})
        ran = open(record).read() if os.path.exists(record) else ""
        return result, ran


def run_failure(root, name, terminal, expected):
    result, ran = sandboxed(root, name, terminal)
    output = (result.stdout + result.stderr).strip()
    if terminal:
        missing = [step for step in expected if step not in ran]
        if result.returncode == 0 and not missing:
            return None
        return f"{name} at a terminal: exit {result.returncode}, missing {missing}, output {output!r}"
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
