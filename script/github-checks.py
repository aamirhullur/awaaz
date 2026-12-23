#!/usr/bin/env -S python3 -I
"""Says which of the checks an install needs GitHub has already passed on this code: the tests,
Thread Sanitizer and Address Sanitizer. script/release.sh runs only the ones it has not.

GitHub skips a commit that changes only docs, and a commit may change only scripts, so a check
also counts when it passed on an earlier commit of the branch whose app files are the same as
this one's. Files changed and not committed are code GitHub never saw, so then nothing counts.

Usage: script/github-checks.py [--missing] [COMMIT]   (HEAD when unset)
       script/github-checks.py --self-test
  --missing   prints the checks still to run on standard output, and the rest on standard error.
"""
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CHECKS = {"tests": ("ci.yml", "test"), "thread": ("sanitizers.yml", "thread"),
          "address": ("sanitizers.yml", "address")}
APP_FILES = ("Package.swift", "Package.resolved", "Sources", "Tests", "Resources", "Extensions")
LOOK_BACK = 20


def output(*args):
    result = subprocess.run(args, cwd=ROOT, text=True, capture_output=True, timeout=60)
    if result.returncode:
        raise RuntimeError(result.stderr.strip() or f"{args[0]} exited {result.returncode}")
    return result.stdout


def app_files(sha):
    """What git holds for the app's files at `sha`: the same text means the same files."""
    return output("git", "ls-tree", sha, "--", *APP_FILES)


# ADR 0014 D139
def same_app(commit):
    """`commit` and the commits before it that hold the same app files, newest first; none when
    files changed on disk differ from the commit."""
    if output("git", "status", "--porcelain", "--", *APP_FILES).strip():
        return []
    commits = output("git", "rev-list", "--first-parent", f"--max-count={LOOK_BACK}", commit).split()
    wanted, found = app_files(commits[0]), []
    for sha in commits:
        if app_files(sha) != wanted:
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
        commits = same_app(commit)
        if not commits:
            print("==> GitHub: app files here are changed and not committed, so its results do not "
                  "count", file=sys.stderr)
        for check in CHECKS if commits else ():
            passed, line = verdict(check, commits, runs_of, jobs_of)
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
