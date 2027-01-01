#!/usr/bin/env -S python3 -I
"""Reruns the jobs of a finished run that no hosted Mac ever took (ADR 0014 D133), and leaves a
job that ran and failed alone: a red test is a bug to find, never a rerun.

A run on a push or a pull request is rerun only when every job that did not pass was dropped, and
only while its commit is the newest. A run on a schedule (ADR 0014 D148) is the only one of its
day, so its dropped job is rerun even beside one that failed, and until a newer run of the same
workflow starts, however many commits main gains meanwhile.

Usage: script/runner-retry.py RUN ATTEMPT [--dry-run]   with GH_TOKEN and GITHUB_REPOSITORY set
       script/runner-retry.py --self-test
  --dry-run   says what it would rerun, and reruns nothing.
"""
import json
import os
import subprocess
import sys

DROPPED = "not acquired by Runner of type hosted"
BAD = ("failure", "cancelled", "timed_out")


def gh(path, *options):
    result = subprocess.run(["gh", "api", path, *options], text=True, capture_output=True,
                            timeout=60)
    if result.returncode:
        raise RuntimeError(result.stderr.strip() or f"gh exited {result.returncode}")
    return json.loads(result.stdout or "null")


def superseded(repo, run, ask):
    """Why a newer run or commit makes this run not worth a Mac, or None."""
    if run["event"] == "schedule":
        newest = ask(f"repos/{repo}/actions/workflows/{run['workflow_id']}/runs"
                     f"?branch={run['head_branch']}&per_page=1")["workflow_runs"]
        return "a newer run exists" if newest and newest[0]["id"] != run["id"] else None
    if run["pull_requests"]:
        head = ask(f"repos/{repo}/pulls/{run['pull_requests'][0]['number']}")["head"]["sha"]
    else:
        name = f"heads/{run['head_branch']}"
        refs = ask(f"repos/{repo}/git/matching-refs/{name}")
        head = next((ref["object"]["sha"] for ref in refs if ref["ref"] == f"refs/{name}"), None)
        if head is None:
            return "its branch is gone"
    return "a newer commit exists" if head != run["head_sha"] else None


def was_dropped(repo, job, ask):
    """Whether GitHub gave up on finding a Mac for the job, so not one step of it ran."""
    return (not job["runner_name"] and not job["steps"]
            and any(DROPPED in note["message"]
                    for note in ask(f"repos/{repo}/check-runs/{job['id']}/annotations")))


# ADR 0014 D133
def to_rerun(repo, number, attempt, ask):
    """What to rerun, as the path to post to, or None, and why in words."""
    run = ask(f"repos/{repo}/actions/runs/{number}")
    reason = superseded(repo, run, ask)
    if reason:
        return None, reason
    jobs = ask(f"repos/{repo}/actions/runs/{number}/attempts/{attempt}/jobs?per_page=100")["jobs"]
    bad = [job for job in jobs if job["conclusion"] in BAD]
    dropped = [job for job in bad if was_dropped(repo, job, ask)]
    ran = [job["name"] for job in bad if job not in dropped]
    if not dropped:
        return None, f"no job was dropped; failed on its own: {', '.join(ran) or 'none'}"
    daily = run["event"] == "schedule"
    if ran and not daily:
        return None, f"{', '.join(ran)} ran and failed"
    # ADR 0014 D148
    if daily and (ran or len(dropped) == 1):
        return (f"repos/{repo}/actions/jobs/{dropped[0]['id']}/rerun",
                f"no Mac took {dropped[0]['name']}; failed on its own: {', '.join(ran) or 'none'}")
    return (f"repos/{repo}/actions/runs/{number}/rerun-failed-jobs",
            f"no Mac took {', '.join(job['name'] for job in dropped)}")


def self_test():
    problems = []

    def job(number, conclusion, dropped=False, note=DROPPED):
        return {"id": number, "name": f"job{number}", "conclusion": conclusion,
                "runner_name": "" if dropped else "mac", "steps": [] if dropped else [{}],
                "note": note if dropped else "Process completed with exit code 1."}

    good, red = job(1, "success"), job(2, "failure")
    lost, lost_too = job(3, "cancelled", dropped=True), job(4, "cancelled", dropped=True)
    stopped = job(5, "cancelled", dropped=True, note="Canceling since a higher priority request")
    every, one = "runs/7/rerun-failed-jobs", "jobs/3/rerun"
    cases = [
        ("a dropped job", "push", [good, lost], {}, every),
        ("two dropped jobs", "push", [lost, lost_too], {}, every),
        ("a dropped job beside a red one", "push", [red, lost], {}, None),
        ("a red job", "push", [good, red], {}, None),
        ("a job a newer run cancelled", "push", [stopped], {}, None),
        ("main moved on", "push", [lost], {"head": "new"}, None),
        ("a branch that is gone", "push", [lost], {"head": None}, None),
        ("a pull request", "pull_request", [lost], {"pull": True}, every),
        ("a pull request with a newer commit", "pull_request", [lost],
         {"pull": True, "head": "new"}, None),
        ("a daily run, both dropped", "schedule", [good, lost, lost_too], {}, every),
        ("a daily run, one dropped and one red", "schedule", [good, red, lost], {}, one),
        ("a daily run, one red", "schedule", [good, red], {}, None),
        ("a daily run, one dropped again, an earlier red one not listed", "schedule", [lost], {},
         one),
        ("a daily run after main moved on", "schedule", [lost], {"head": "new"}, one),
        ("a daily run after a newer one", "schedule", [lost], {"newest": 8}, None),
    ]
    for label, event, jobs, given, wanted in cases:
        def ask(path):
            if path.endswith("/annotations"):
                number = int(path.split("/check-runs/")[1].split("/")[0])
                return [{"message": next(each["note"] for each in jobs if each["id"] == number)}]
            if "/attempts/1/jobs" in path:
                return {"jobs": jobs}
            if "/workflows/" in path:
                return {"workflow_runs": [{"id": given.get("newest", 7)}]}
            if "/pulls/" in path:
                return {"head": {"sha": given.get("head", "old")}}
            if "/matching-refs/" in path:
                heads = [("main-2", "other"), ("main", given.get("head", "old"))]
                return [{"ref": f"refs/heads/{name}", "object": {"sha": sha}}
                        for name, sha in heads if sha]
            return {"id": 7, "workflow_id": 9, "event": event, "head_branch": "main",
                    "head_sha": "old", "pull_requests": [{"number": 5}] if "pull" in given else []}
        path, why = to_rerun("o/awaaz", 7, 1, ask)
        if path != (wanted and f"repos/o/awaaz/actions/{wanted}"):
            problems.append(f"{label}: {path} ({why})")
    for problem in problems:
        print(f"self-test: {problem}")
    print(f"self-test: {'FAILED' if problems else 'passed'}")
    return 1 if problems else 0


def main():
    args = sys.argv[1:]
    if args == ["--self-test"]:
        return self_test()
    dry = "--dry-run" in args
    args = [arg for arg in args if arg != "--dry-run"]
    if len(args) != 2 or not all(arg.isdigit() for arg in args):
        print(__doc__, file=sys.stderr)
        return 2
    path, why = to_rerun(os.environ["GITHUB_REPOSITORY"], *args, gh)
    print(f"==> {why}; {'not rerunning' if not path else 'would rerun' if dry else 'rerunning'}")
    if path and not dry:
        gh(path, "-X", "POST")
    return 0


if __name__ == "__main__":
    sys.exit(main())
