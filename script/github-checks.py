#!/usr/bin/env -S python3 -I
"""Says which of the checks an install needs GitHub has already passed on this code: the tests,
Thread Sanitizer, Address Sanitizer and the end-to-end tests. script/release.sh runs only the ones
it has not, and stops when the end-to-end tests are one of them.

GitHub skips a commit that changes only docs, so a check also counts when it passed on an
earlier commit of the branch that holds the same files the check reads. Of those files, any
changed and not committed is code GitHub never saw, so then the check does not count.

Usage: script/github-checks.py [--missing] [COMMIT]   (HEAD when unset)
       script/github-checks.py --self-test
  --missing   prints the checks still to run on standard output, and the rest on standard error.
"""
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CHECKS = {"tests": ("ci.yml", "test"), "thread": ("sanitizers.yml", "thread"),
          "address": ("sanitizers.yml", "address"), "e2e": ("e2e.yml", "e2e")}
APP = ("Package.swift", "Package.resolved", "Sources", "Tests", "Resources", "Extensions")
# ADR 0014 D139
READS = {"tests": (*APP, "script", ".github", ".claude"), "thread": APP, "address": APP,
         # ADR 0014 D147
         "e2e": ("Sources", "Resources", "Tests/AwaazE2ETests", "Package.swift", "Package.resolved",
                 "script/build.sh", "script/signing.sh", "script/model-layout.sh", "script/e2e.sh",
                 "script/e2e-front-app.swift", "script/e2e-paths.sh", "script/e2e-selftest.sh",
                 "script/e2e-verdict.py", ".github/workflows/e2e.yml",
                 ".github/e2e-expected-skips.tsv")}
LOOK_BACK = 20


def output(*args, root=ROOT):
    """What the command prints in `root`. A git hook sets GIT_DIR and its kin, which would point
    git at the hook's repository instead."""
    env = {name: value for name, value in os.environ.items() if not name.startswith("GIT_")}
    result = subprocess.run(args, cwd=root, env=env, text=True, capture_output=True, timeout=60)
    if result.returncode:
        raise RuntimeError(result.stderr.strip() or f"{args[0]} exited {result.returncode}")
    return result.stdout


# ADR 0014 D139
def same_code(commit, reads, root=ROOT):
    """`commit` and the commits before it that hold the same `reads`, newest first; none when one
    of them is changed on disk. Two commits git lists the same trees for hold the same files."""
    def held(sha):
        return output("git", "ls-tree", sha, "--", *reads, root=root)

    if output("git", "status", "--porcelain", "--", *reads, root=root).strip():
        return []
    commits = output("git", "rev-list", "--first-parent", f"--max-count={LOOK_BACK}", commit,
                     root=root).split()
    wanted, found = held(commits[0]), []
    for sha in commits:
        if held(sha) != wanted:
            break
        found.append(sha)
    return found


def runs_of(workflow, sha):
    """The workflow's runs on `sha`, newest first."""
    return json.loads(output("gh", "run", "list", "--workflow", workflow, "--commit", sha,
                             "--limit", "20", "--json", "databaseId,headSha"))


def jobs_of(run_id):
    return json.loads(output("gh", "run", "view", str(run_id), "--json", "jobs"))["jobs"]


# ADR 0014 D121
def verdict(check, commits, runs_of, jobs_of):
    """Whether `check` passed on the newest of `commits` that has a result for it, and the line
    that says so. A job that never ran says nothing."""
    workflow, name = CHECKS[check]
    for sha in commits:
        for run in runs_of(workflow, sha):
            job = next((job for job in jobs_of(run["databaseId"]) if job.get("name") == name), None)
            if run.get("headSha") != sha or job is None or not job.get("steps") \
                    or job.get("conclusion") == "skipped":
                continue
            where = f"on {sha[:8]}, run {run['databaseId']}"
            if job.get("status") != "completed":
                return False, f"{check}: still running {where}"
            if job.get("conclusion") == "success":
                return True, f"{check}: passed {where}"
            return False, f"{check}: {job.get('conclusion')} {where}"
    return False, f"{check}: no result for this code (gh workflow run {workflow} --ref main)"


def history_problems():
    """same_code in a small repository: a commit each to Sources, docs and script, newest last."""
    def names(check):
        return [commits.index(sha) for sha in same_code("HEAD", READS[check], root)]

    with tempfile.TemporaryDirectory() as folder:
        root, commits, seen = Path(folder), [], []
        git = ("git", "-c", "user.name=t", "-c", "user.email=t@example.invalid", "-c",
               "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null")
        output(*git, "init", "-q", root=root)

        def commit(path):
            (root / path).parent.mkdir(exist_ok=True)
            (root / path).write_text(str(len(commits)))
            output(*git, "add", "-A", root=root)
            output(*git, "commit", "-qm", path, root=root)
            commits.append(output("git", "rev-parse", "HEAD", root=root).strip())

        commit("Sources/a.swift")
        commit("docs/a.txt")
        seen.append(("docs keep every result", names("tests"), names("address"), [1, 0], [1, 0]))
        commit("script/a.sh")
        seen.append(("a script keeps the sanitizers' only", names("tests"), names("address"), [2], [2, 1, 0]))
        (root / "script/a.sh").write_text("changed")
        seen.append(("a script changed on disk", names("tests"), names("address"), [], [2, 1, 0]))
        (root / "Sources/new.swift").write_text("new")
        seen.append(("a new source file on disk", names("tests"), names("address"), [], []))
        output("git", "clean", "-qfd", root=root)
        output("git", "checkout", "-q", "--", ".", root=root)
        commit("Sources/a.swift")
        seen.append(("a source keeps none", names("tests"), names("address"), [3], [3]))
    return [f"self-test: {label}: tests {tests}, address {address}, wanted {a} and {b}"
            for label, tests, address, a, b in seen if (tests, address) != (a, b)]


# ADR 0014 D147
def filter_problems():
    """The files the end-to-end tests read, against the paths that start them on main: one missing
    from either would leave an install waiting for a run that never starts, or not asking for one."""
    text = (ROOT / ".github/workflows/e2e.yml").read_text(encoding="utf-8")
    push = text.split("  push:\n", 1)[1].split("  pull_request:\n", 1)[0]
    listed = {line.strip()[3:-1].removesuffix("/**") for line in push.split("\n")
              if line.startswith('      - "')}
    return [f"self-test: e2e.yml's push paths and READS['e2e'] differ in {path}"
            for path in sorted(listed ^ set(READS["e2e"]))]


def self_test():
    new, old = "a" * 40, "b" * 40

    def job(conclusion, status="completed", steps=1, name="address"):
        return {"name": name, "status": status, "conclusion": conclusion, "steps": [{}] * steps}

    def asked(table):
        """`table` is {commit: [the jobs of each run, newest first]}."""
        runs, jobs = {}, {}
        for sha, each in table.items():
            for found in each:
                jobs[len(jobs)] = found
                runs.setdefault(sha, []).append({"databaseId": len(jobs) - 1, "headSha": sha})
        return lambda _, sha: runs.get(sha, []), jobs.__getitem__

    cases = [
        ("passed", {new: [[job("success")]]}, True, "passed on aaaaaaaa"),
        ("failed", {new: [[job("failure")]]}, False, "failure on aaaaaaaa"),
        ("running", {new: [[job(None, "in_progress")]]}, False, "still running"),
        ("no run", {}, False, "no result"),
        ("skipped", {new: [[job("skipped")]]}, False, "no result"),
        ("no Mac took it", {new: [[job("cancelled", steps=0)], [job("success")]]}, True, "passed"),
        ("another job passed", {new: [[job("success", name="thread")]]}, False, "no result"),
        ("newest run first", {new: [[job("failure")], [job("success")]]}, False, "failure"),
        ("same app before", {old: [[job("success")]]}, True, "passed on bbbbbbbb"),
        ("newest commit first", {new: [[job("failure")]], old: [[job("success")]]}, False, "failure"),
    ]
    problems = [f"self-test: {label}: {got!r}, wanted {passed} and {wanted!r}"
                for label, table, passed, wanted in cases
                for got in [verdict("address", [new, old], *asked(table))]
                if got[0] != passed or wanted not in got[1]]
    if verdict("address", [], *asked({new: [[job("success")]]}))[0]:
        problems.append("self-test: a commit whose app files are not on GitHub counted as passed")
    problems += history_problems() + filter_problems()
    for problem in problems:
        print(problem)
    print(f"self-test: {'FAILED' if problems else 'passed'}")
    return 1 if problems else 0


def main():
    args = sys.argv[1:]
    if args == ["--self-test"]:
        return self_test()
    quiet = "--missing" in args
    commit = next((arg for arg in args if not arg.startswith("-")), "HEAD")
    missing = list(CHECKS)
    try:
        for check in CHECKS:
            commits = same_code(commit, READS[check])
            passed, line = verdict(check, commits, runs_of, jobs_of) if commits else (
                False, f"{check}: files it reads are changed here and not committed, so no result counts")
            if passed:
                missing.remove(check)
            print(f"==> GitHub: {line}", file=sys.stderr if quiet else sys.stdout, flush=True)
    except (OSError, RuntimeError, LookupError, TypeError, ValueError, subprocess.SubprocessError) as error:
        missing = list(CHECKS)
        print(f"==> GitHub: unknown ({error})", file=sys.stderr)
    if quiet:
        print(" ".join(missing))
    return 0


if __name__ == "__main__":
    sys.exit(main())
