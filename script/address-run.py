#!/usr/bin/env -S python3 -I
"""Says what GitHub's address sanitizer job found on a commit: green, red, running, or none.
script/release.sh prints it before the person confirms, as information only: it never stops
a release, and it exits 0 whatever GitHub answers, or when gh is missing or offline.

Usage: script/address-run.py [COMMIT]   (HEAD when unset)
       script/address-run.py --self-test
"""
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WORKFLOW = "sanitizers.yml"
JOB = "address"
DISPATCH = f"gh workflow run {WORKFLOW} --ref main"


def gh(*args):
    result = subprocess.run(["gh", *args], cwd=ROOT, text=True, capture_output=True,
                            timeout=60)
    if result.returncode:
        raise RuntimeError(result.stderr.strip() or f"gh exited {result.returncode}")
    return json.loads(result.stdout)


def runs_of(sha):
    """The workflow's runs on `sha`, newest first."""
    return gh("run", "list", "--workflow", WORKFLOW, "--commit", sha, "--limit", "20",
              "--json", "databaseId,headSha,status,conclusion,url")


def jobs_of(run_id):
    return gh("run", "view", str(run_id), "--json", "jobs")["jobs"]


# ADR 0014 D121
def describe(sha, runs, jobs_of):
    """The line to print for `sha`: the address job of its newest run that ran one."""
    start = f"==> address sanitizer on GitHub for {sha[:12]}:"
    for run in runs:
        if run.get("headSha") != sha:
            continue
        job = next((job for job in jobs_of(run["databaseId"]) if job.get("name") == JOB), None)
        if job is None or job.get("conclusion") == "skipped":
            continue
        where = f"run {run['databaseId']} ({job.get('url') or run.get('url')})"
        if job.get("status") != "completed":
            return f"{start} running, {where}"
        if job.get("conclusion") == "success":
            return f"{start} green, {where}"
        return f"{start} red ({job.get('conclusion')}), {where}"
    return f"{start} none; start one with {DISPATCH}"


def self_test():
    sha = "a" * 40
    run = {"databaseId": 7, "headSha": sha, "url": "https://example.invalid/runs/7"}

    def jobs(conclusion, status="completed"):
        return lambda _: [{"name": "thread", "status": "completed", "conclusion": "failure"},
                          {"name": JOB, "status": status, "conclusion": conclusion,
                           "url": "https://example.invalid/job/9"}]

    cases = [
        ("green", [run], jobs("success"), "aaaaaaaaaaaa: green, run 7 (https://example.invalid/job/9)"),
        ("red", [run], jobs("failure"), ": red (failure), run 7"),
        ("running", [run], jobs(None, "in_progress"), ": running, run 7"),
        ("none", [], jobs("success"), f": none; start one with {DISPATCH}"),
        ("skipped", [run], jobs("skipped"), ": none;"),
        ("other commit", [dict(run, headSha="b" * 40)], jobs("success"), ": none;"),
        ("newest first", [dict(run, databaseId=8), run],
         lambda run_id: jobs("failure" if run_id == 8 else "success")(run_id), ": red (failure), run 8"),
    ]
    problems = [f"self-test: {label}: {shown!r} lacks {wanted!r}"
                for label, runs, lookup, wanted in cases
                for shown in [describe(sha, runs, lookup)] if wanted not in shown]
    for problem in problems:
        print(problem)
    print(f"self-test: {'FAILED' if problems else 'passed'}")
    return 1 if problems else 0


def main():
    args = sys.argv[1:]
    if args == ["--self-test"]:
        return self_test()
    commit = args[0] if args else "HEAD"
    try:
        sha = subprocess.run(["git", "rev-parse", f"{commit}^{{commit}}"], cwd=ROOT, text=True,
                             capture_output=True, check=True).stdout.strip()
        print(describe(sha, runs_of(sha), jobs_of), flush=True)
    except (OSError, RuntimeError, ValueError, subprocess.SubprocessError) as error:
        print(f"==> address sanitizer on GitHub for {commit}: unknown ({error})", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
