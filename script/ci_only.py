#!/usr/bin/env -S python3 -I
"""Keeps Awaaz's builds and tests on GitHub CI. The maintainer's Mac runs lint, self-tests,
dry runs, git and gh, a `swift test --filter` of one unit suite through script/when_away.py,
which runs it only while nobody uses the Mac, and script/release.sh, the install, which runs the
whole gate by design. Everything else that builds or tests is refused. Package.swift refuses to
load for a build this lets through by mistake (ADR 0014 D137), so this only says so sooner.

Two ways in, one policy:
  - Claude Code runs this before each Bash call (the PreToolUse hook in .claude/settings.json)
    with the call as JSON on stdin; it prints a deny decision with its reason, or nothing.
  - script/verify.py, script/flake-gate.py and script/e2e.sh call gate() first, so a person or
    an agent without the hook gets the same answer: they run only on CI (GITHUB_ACTIONS=true),
    and verify.py also when script/release.sh passes --from-release.

    python3 -I script/ci_only.py --self-test     checks sample commands and the three scripts
    python3 -I script/ci_only.py --gate NAME     exits 2 with the reason unless on CI
"""

import json
import os
import re
import shlex
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BUILD = re.compile(r"\bswift\s+(build|run)\b|\bswift-(build|test|run)\b|\bswiftc\b|\bxcodebuild\b")
TEST = re.compile(r"\bswift\s+test\b")
SCRIPT = re.compile(r"(^|[\s/'\"])(script/)?(verify\.py|flake-gate\.py|e2e\.sh|build\.sh|check\.sh|"
                    r"run\.sh|fetch-models\.sh|profile-probe\.sh|motion-strip\.sh|"
                    r"snapshot-review\.sh|snapshot-record\.sh|probe-system-audio\.sh|dictionary-replay\.py)\b")
SAFE_FLAGS = re.compile(r"--self-test\b|--dry-run\b")
READERS = {"grep", "egrep", "fgrep", "rg", "ag", "git", "gh", "sed", "awk", "cat", "head", "tail",
           "less", "more", "echo", "printf", "find", "ls", "wc", "jq", "diff", "file", "stat",
           "which", "type", "man", "tr", "sort", "uniq", "cut"}
WRAPPERS = {"sudo", "time", "nohup", "env", "caffeinate", "exec", "command", "xcrun", "nice"}
SHELLS = {"bash", "sh", "zsh"}
HEAVY_TARGETS = ("AwaazE2ETests", "AwaazUITests")
NOT_UNIT = HEAVY_TARGETS + ("AwaazTestSupport", "Emulators")
TEST_FLAGS_WITH_VALUE = {"--package-path", "--scratch-path"}
TEST_FLAGS = {"--skip-build", "-q", "--quiet", "-v", "--verbose", "--parallel"}
FILTER = re.compile(r"(?:([A-Za-z_]\w*)\.)?([A-Za-z_]\w*)(?:/[\w().:, ]*)?")
DECLARED = re.compile(r"\b(?:struct|class|enum|actor)\s+([A-Za-z_]\w*)")
PATH = re.compile(r"(?:~|/)[^\s'\";|&()<>]*")
ASSIGNED = re.compile(r"([A-Za-z_]\w*)=(.*)", re.DOTALL)
VARIABLE = re.compile(r"\$(?:\{(\w+)\}|(\w+))")
REDIRECT = re.compile(r"&?[<>]+[&|]?")
AWAY = "when_away.py"
REASON = ("Awaaz builds and tests run on GitHub CI, not on this Mac. Push to the pull request "
          "and read the results: gh pr checks <number>, gh run view <run-id> --log-failed. "
          "Allowed here: python3 -I script/lint-repo.py, any script's --self-test or --dry-run, "
          "git, gh, script/release.sh, and script/when_away.py swift test --filter naming one unit "
          "suite or test outside AwaazE2ETests and AwaazUITests, which waits until nobody uses the "
          "Mac, so run it in the background. If the command only mentions a build in text, write "
          "that text to a file with the Write tool.")


# ADR 0014 D128
def gate(name):
    """Returns when on CI; otherwise says why and exits 2, before anything runs."""
    if os.environ.get("GITHUB_ACTIONS") == "true":
        return
    print(f"{name} runs on GitHub CI only, so it did nothing. {REASON}", file=sys.stderr)
    sys.exit(2)


def package_root(path):
    """The Awaaz package folder that holds path, or None: the nearest Package.swift above it,
    when that package is named Awaaz, so every worktree and branch counts, old or new."""
    path = os.path.abspath(os.path.expanduser(path))
    while True:
        manifest = os.path.join(path, "Package.swift")
        if os.path.isfile(manifest):
            try:
                with open(manifest, encoding="utf-8") as handle:
                    named = re.search(r"Package\(\s*name:\s*\"Awaaz\"", handle.read())
            except OSError:
                named = None
            return path if named else None
        parent = os.path.dirname(path)
        if parent == path:
            return None
        path = parent


def declared(root, targets):
    names = set()
    for target in targets:
        for folder, _, files in os.walk(os.path.join(root, "Tests", target)):
            for name in files:
                if name.endswith(".swift"):
                    with open(os.path.join(folder, name), encoding="utf-8", errors="replace") as handle:
                        names |= set(DECLARED.findall(handle.read()))
    return names


def without_redirects(words):
    kept, i = [], 0
    while i < len(words):
        if words[i].isdigit() and i + 1 < len(words) and REDIRECT.fullmatch(words[i + 1]):
            i += 1
        if REDIRECT.fullmatch(words[i]):
            i += 2
        else:
            kept.append(words[i])
            i += 1
    return kept


def expanded(words, known):
    """The words with each variable the command or the environment sets written out, and the
    command's own assignments added to `known`. One set from a command's output stays as it is."""
    words = [VARIABLE.sub(lambda m: known.get(m[1] or m[2], m[0]), word) for word in words]
    for word in words:
        match = ASSIGNED.fullmatch(word)
        if match and "$" not in match[2] and "`" not in match[2]:
            known[match[1]] = match[2]
    return words


def small_test(words, root):
    """True for `swift test --filter X` where X names one suite (or a test in it) declared in a
    unit test target, and matches nothing in AwaazE2ETests or AwaazUITests, since swift test
    reads the filter as a regex over every target's test ids."""
    at = next((i for i in range(len(words) - 1) if words[i] == "swift" and words[i + 1] == "test"), None)
    if at is None:
        return False
    rest, filters, i = without_redirects(words[at + 2:]), [], 0
    while i < len(rest):
        word = rest[i]
        if word == "--filter" and i + 1 < len(rest):
            filters.append(rest[i + 1])
            i += 2
        elif word.startswith("--filter="):
            filters.append(word.split("=", 1)[1])
            i += 1
        elif word in TEST_FLAGS_WITH_VALUE and i + 1 < len(rest):
            i += 2
        elif word in TEST_FLAGS:
            i += 1
        else:
            return False
    if len(filters) != 1:
        return False
    match = FILTER.fullmatch(filters[0])
    if not match:
        return False
    module, suite = match.groups()
    tests = os.path.join(root, "Tests")
    units = [name for name in sorted(os.listdir(tests)) if name not in NOT_UNIT
             and os.path.isdir(os.path.join(tests, name))] if os.path.isdir(tests) else []
    if module and module not in units:
        return False
    if suite not in declared(root, [module] if module else units):
        return False
    heavy = declared(root, HEAVY_TARGETS) | set(HEAVY_TARGETS)
    return not any(suite in name for name in heavy)


def strip_heredocs(command):
    """Drops here-document bodies, unless a shell or tmux reads them as commands."""
    lines = command.split("\n")
    kept, i = [], 0
    while i < len(lines):
        line = lines[i]
        kept.append(line)
        i += 1
        match = re.search(r"<<-?\s*['\"]?(\w+)['\"]?", line)
        if not match:
            continue
        words = line[:match.start()].split()
        runs_it = any(os.path.basename(w) in SHELLS | {"tmux", "python3", "python"} for w in words[-3:])
        end = match.group(1)
        while i < len(lines) and lines[i].strip() != end:
            if runs_it:
                kept.append(lines[i])
            i += 1
        if i < len(lines):
            kept.append(lines[i])
            i += 1
    return "\n".join(kept)


def segments(command):
    lexer = shlex.shlex(command, posix=True, punctuation_chars="();<>|&\n")
    lexer.whitespace = " \t\r"
    lexer.whitespace_split = True
    parts, current = [], []
    for token in lexer:
        if token and set(token) <= set("();|&\n") and token not in ("<", ">"):
            if current:
                parts.append(current)
            current = []
        else:
            current.append(token)
    if current:
        parts.append(current)
    return parts


def program(words):
    i = 0
    while i < len(words):
        word = words[i]
        if re.match(r"^\w+=", word) or os.path.basename(word) in WRAPPERS or word.startswith("-"):
            i += 1
        elif word == "timeout":
            i += 2
        else:
            return os.path.basename(word), i
    return "", i


def heavy(text, root):
    """Whether one command part builds or tests beyond what the Mac may run."""
    if BUILD.search(text):
        return True
    if TEST.search(text):
        try:
            words = shlex.split(text)
        except ValueError:
            return True
        if "-c" in words and any(os.path.basename(w) in SHELLS for w in words):
            return True
        if "swift" not in words or AWAY not in map(os.path.basename, words[:words.index("swift")]):
            return True
        return not small_test(words, root)
    return bool(SCRIPT.search(text)) and not SAFE_FLAGS.search(text)


def package(words, here):
    """The Awaaz package folder a command part works in, or None: the one --package-path names,
    else the one around the folder it runs in, else the one around the first path it names."""
    if "--package-path" in words[:-1]:
        named = os.path.expanduser(words[words.index("--package-path") + 1])
        return package_root(os.path.join(here or "/", named))
    paths = [path for path in PATH.findall(" ".join(words)) if len(path) > 1]
    return next(filter(None, map(package_root, [here or "/", *paths])), None)


def denied(command, cwd):
    command = strip_heredocs(command)
    try:
        parts = segments(command)
    except ValueError:
        parts = [command.split()]
    here, known = cwd, dict(os.environ)
    for words in parts:
        words = expanded(words, known)
        name, at = program(words)
        if name == "cd" and at + 1 < len(words):
            target = os.path.expanduser(words[at + 1])
            here = target if os.path.isabs(target) else os.path.join(here or "/", target)
            continue
        if name in READERS:
            continue
        if any(word.startswith("AWAAZ_BUILD_BY=") for word in words):
            return True
        root = package(words, here)
        if root and heavy(" ".join(words), root):
            return True
    return False


def decide(event):
    command = str((event.get("tool_input") or {}).get("command", ""))
    if not denied(command, event.get("cwd") or os.getcwd()):
        return None
    return {"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
                                   "permissionDecisionReason": REASON}}


AWAY_RUN = "script/when_away.py "


def command_cases(repo, other, unit, e2e, ui):
    tree = repo + "/.worktree/some-branch"
    return [
        ("swift build", repo, True),
        ("swift test", repo, True),
        ("swift test --filter " + e2e, repo, True),
        ("swift test --filter " + ui, repo, True),
        ("swift test --filter AwaazUITests", repo, True),
        ("swift test --filter AwaazE2ETests." + e2e, repo, True),
        ("swift test --filter 'Verify.*'", repo, True),
        ("swift test --filter " + unit + " --filter " + e2e, repo, True),
        ("swift test --filter " + unit + " --sanitize=thread", repo, True),
        ("swift test --filter " + unit + " -c release", repo, True),
        ("swift test --skip " + ui, repo, True),
        ("swift test list", repo, True),
        ("swift test --filter NoSuchSuiteAnywhere", repo, True),
        ("cd " + tree + " && swift test", other, True),
        ("swift build --package-path " + repo, other, True),
        ("python3 script/verify.py tests", repo, True),
        ("script/verify.py tests --from-release", repo, True),
        ("python3 -I script/flake-gate.py origin/main --rounds 3", repo, True),
        ("bash script/e2e.sh --i-am-away", repo, True),
        ("script/build.sh", repo, True),
        ("script/check.sh --tests", repo, True),
        ("script/motion-strip.sh", repo, True),
        ("SNAPSHOT_TESTING_RECORD=all script/snapshot-record.sh", repo, True),
        ("xcodebuild -scheme Awaaz", repo, True),
        ("tmux new -d -s t 'cd " + repo + " && swift test'", other, True),
        ("bash -c 'swift build'", repo, True),
        ("bash -c 'swift test --filter " + unit + "'", repo, True),
        ("swift test --filter " + unit, repo, True),
        ("W=" + repo + "; swift test --package-path $W --filter " + unit, other, True),
        ("W=" + repo + "\nnice -n 19 swift build --package-path \"$W\"", other, True),
        ("export W=" + repo + " && cd ${W} && swift build", other, True),
        ("W=" + repo + "; X=$W/.worktree/some-branch; swift build --package-path $X", other, True),
        ("AWAAZ_BUILD_BY=me swift build", repo, True),
        ("export AWAAZ_BUILD_BY=me; swift build", other, True),
        (AWAY_RUN + "swift build", repo, True),
        (AWAY_RUN + "swift test", repo, True),
        (AWAY_RUN + "swift test --filter " + e2e, repo, True),
        (AWAY_RUN + "swift test --filter " + unit + " && swift test --filter " + unit, repo, True),
        ("git status\nswift build", repo, True),
        ("SWIFT_DETERMINISTIC=1 swift build -c release", repo, True),
        ("xcrun swift build", repo, True),
        (AWAY_RUN + "swift test --filter " + unit, repo, False),
        ("python3 -I " + AWAY_RUN + "swift test --filter=" + unit, repo, False),
        (AWAY_RUN + "swift test --filter AwaazTests." + unit, repo, False),
        (AWAY_RUN + "swift test --filter '" + unit + "/aTest()'", repo, False),
        (AWAY_RUN + "swift test --filter " + unit + " 2>&1 | tail -5", repo, False),
        (AWAY_RUN + "swift test --filter " + unit + " > out.txt 2>&1", repo, False),
        ("W=" + tree + "; " + repo + "/" + AWAY_RUN + "swift test --package-path $W --filter "
         "NewTests", other, False),
        ("W=" + other + "; swift build --package-path $W", repo, False),
        (AWAY_RUN + "--self-test", repo, False),
        ("git -C " + repo + " status && swift build", other, False),
        ("swift build", other, False),
        ("script/release.sh", repo, False),
        ("script/snapshot-pull.sh 123", repo, False),
        ("AWAAZ_SKIP_SANITIZERS=1 script/release.sh", repo, False),
        ("python3 -I script/flake-gate.py origin/main --dry-run", repo, False),
        ("python3 -I script/verify.py tests --dry-run", repo, False),
        ("python3 script/verify.py --self-test", repo, False),
        ("python3 -I script/ci_only.py --self-test", repo, False),
        ("python3 -I script/lint-repo.py --pr", repo, False),
        ("xcrun swift-format lint --strict --configuration .swift-format a.swift", repo, False),
        ("grep -n 'swift build' script/*.sh", repo, False),
        ("git commit -m 'test(remote): swift test keeps status wait'", repo, False),
        ("gh pr create --body \"$(cat <<'EOF'\n## Verification\nswift test ran on CI\nEOF\n)\"", repo, False),
        ("cat > notes.md <<'EOF'\nrun swift build\nEOF", repo, False),
        ("gh run view 123 --log-failed | grep 'swift test'", repo, False),
        ("ls -la", repo, False),
    ]


def script_cases(folder):
    """Each heavy script refuses off CI with nothing run, and lets CI and release.sh through.
    A fake xcode-select that fails stands in for verify.py's first real step, so getting past
    the gate is seen without building."""
    fake = os.path.join(folder, "bin")
    os.makedirs(fake)
    with open(os.path.join(fake, "xcode-select"), "w") as handle:
        handle.write("#!/bin/sh\necho reached-xcode-select >&2\nexit 9\n")
    os.chmod(os.path.join(fake, "xcode-select"), 0o755)
    base = {key: value for key, value in os.environ.items() if key != "GITHUB_ACTIONS"}
    base.update(HOME=folder, PATH=fake + os.pathsep + os.environ.get("PATH", ""))
    ci = dict(base, GITHUB_ACTIONS="true")
    script = os.path.join(ROOT, "script")
    verify = ["python3", "-I", os.path.join(script, "verify.py")]
    flake = ["python3", "-I", os.path.join(script, "flake-gate.py")]
    e2e = ["bash", os.path.join(script, "e2e.sh")]
    refused = "runs on GitHub CI only"
    return [
        ("verify.py tests off CI refuses", verify + ["tests"], base, 2, refused),
        ("verify.py with no checks off CI refuses", verify, base, 2, refused),
        ("verify.py from release.sh passes the gate", verify + ["tests", "--from-release"], base, 1, "xcode-select -p: reached"),
        ("verify.py on CI passes the gate", verify + ["tests"], ci, 1, "xcode-select -p: reached"),
        ("flake-gate.py off CI refuses", flake + ["origin/main"], base, 2, refused),
        ("flake-gate.py on CI passes the gate", flake, ci, 2, "BASE is needed"),
        ("e2e.sh off CI refuses", e2e + ["--i-am-away"], base, 2, refused),
        ("snapshot-record.sh off CI refuses", ["bash", os.path.join(script, "snapshot-record.sh")],
         base, 2, refused),
        ("e2e.sh on CI passes the gate", e2e, ci, 2, "Run it only while you are away"),
    ]


def run_script_case(label, command, env, code, wanted):
    result = subprocess.run(command, env=env, cwd=ROOT, capture_output=True, text=True, timeout=60,
                            stdin=subprocess.DEVNULL)
    output = result.stdout + result.stderr
    if result.returncode == code and wanted in output:
        return None
    return f"{label}: exit {result.returncode}, wanted {code} and {wanted!r}; output {output.strip()[-400:]!r}"


def release_passes_marker():
    with open(os.path.join(ROOT, "script", "release.sh"), encoding="utf-8") as handle:
        calls = [line for line in handle if "verify.py" in line and not line.lstrip().startswith("#")]
    bare = [line.strip() for line in calls if "--from-release" not in line]
    if not calls:
        return ["release.sh: calls verify.py nowhere; this check reads nothing"]
    return [f"release.sh calls verify.py without --from-release: {line}" for line in bare]


def self_test():
    with tempfile.TemporaryDirectory() as folder:
        repo = os.path.join(folder, "awaaz")
        other = os.path.join(folder, "other")
        os.makedirs(os.path.join(repo, ".worktree", "some-branch"))
        os.makedirs(other)
        with open(os.path.join(repo, "Package.swift"), "w") as handle:
            handle.write('let package = Package(\n    name: "Awaaz",\n)\n')
        with open(os.path.join(repo, ".worktree", "some-branch", "Package.swift"), "w") as handle:
            handle.write('let package = Package(name: "Awaaz")\n')
        os.makedirs(os.path.join(repo, ".worktree", "some-branch", "Tests", "AwaazTests"))
        with open(os.path.join(repo, ".worktree", "some-branch", "Tests", "AwaazTests", "New.swift"),
                  "w") as handle:
            handle.write("@Suite struct NewTests {}\n")
        with open(os.path.join(other, "Package.swift"), "w") as handle:
            handle.write('let package = Package(name: "Other")\n')
        suites = {"AwaazTests": "@Suite struct ClockTests {}\n@Suite struct LayoutTests {}\n",
                  "AwaazCoreTests": "@Suite struct StoreTests {}\n",
                  "AwaazE2ETests": "@Suite struct LayoutTests {}\n@Suite struct E2ETodayTests {}\n",
                  "AwaazUITests": "@Suite struct SnapshotPanelTests {}\n"}
        for target, text in suites.items():
            os.makedirs(os.path.join(repo, "Tests", target))
            with open(os.path.join(repo, "Tests", target, "Suites.swift"), "w") as handle:
                handle.write(text)
        cases = command_cases(repo, other, "ClockTests", "E2ETodayTests", "SnapshotPanelTests")
        cases += [(AWAY_RUN + "swift test --filter LayoutTests", repo, True),
                  (AWAY_RUN + "swift test --filter PanelTests", repo, True),
                  (AWAY_RUN + "swift test --filter AwaazCoreTests.StoreTests", repo, False),
                  (AWAY_RUN + "swift test --filter AwaazCoreTests.ClockTests", repo, True),
                  (AWAY_RUN + "swift test --filter VerifyScriptTests", ROOT, False),
                  (AWAY_RUN + "swift test --filter LayoutTests", ROOT, True)]
        failures = []
        for command, cwd, want in cases:
            got = denied(command, cwd)
            if got != want:
                failures.append(f"{'deny' if want else 'allow'} expected, got "
                                f"{'deny' if got else 'allow'}: {command!r} in {cwd}")
        scripts = script_cases(os.path.join(folder, "scripts"))
        failures += [failure for case in scripts for failure in [run_script_case(*case)] if failure]
        failures += release_passes_marker()
    for failure in failures:
        print("FAIL", failure)
    total = len(cases) + len(scripts) + 1
    print(f"ci_only: {total - len(failures)} of {total} cases right")
    return 1 if failures else 0


def main():
    if sys.argv[1:] == ["--self-test"]:
        return self_test()
    if len(sys.argv) == 3 and sys.argv[1] == "--gate":
        gate(sys.argv[2])
        return 0
    try:
        event = json.load(sys.stdin)
    except ValueError:
        return 0
    decision = decide(event)
    if decision:
        print(json.dumps(decision))
    return 0


if __name__ == "__main__":
    sys.exit(main())
