#!/usr/bin/env -S python3 -I
"""Holds a benchmark back until the Macs are free for it (ADR 0014 D146). A run started by hand on
a bench/ or red/ branch waits here, on Ubuntu, before its Mac job: until no other run has a job waiting
for a Mac, and no earlier benchmark still runs. It asks GitHub every three minutes and goes on
when two answers in a row are clear. After 5 hours 40 minutes it gives up and fails, so the
benchmark is started again at a quieter time.

Usage: script/bench-turn.py             in a workflow, with GH_TOKEN, GITHUB_REPOSITORY and
                                        GITHUB_RUN_ID set
       script/bench-turn.py --self-test
"""
import json
import os
import subprocess
import sys
import time

MAC = "xcode-27"
TURN = "turn / wait"
EVERY = 180
LIMIT = 340 * 60
CLEAR = 2
YIELDS = ("bench/", "red/")


def gh(path):
    result = subprocess.run(["gh", "api", path], text=True, capture_output=True, timeout=60)
    if result.returncode:
        raise RuntimeError(result.stderr.strip() or f"gh exited {result.returncode}")
    return json.loads(result.stdout)


def is_bench(run):
    return run["event"] == "workflow_dispatch" and (run["head_branch"] or "").startswith(YIELDS)


# ADR 0014 D146
def in_the_way(repo, own, ask):
    """The first run a benchmark must let go first, in words, or None when there is none."""
    for status in ("queued", "in_progress"):
        for run in ask(f"repos/{repo}/actions/runs?status={status}&per_page=100")["workflow_runs"]:
            if run["id"] == own:
                continue
            jobs = ask(f"repos/{repo}/actions/runs/{run['id']}/jobs?per_page=100")["jobs"]
            where = f"{run['name']} on {run['head_branch']}"
            if is_bench(run):
                if any(job["name"] == TURN and job["conclusion"] == "success" for job in jobs):
                    return f"the benchmark {where} is still running"
            elif any(job["status"] == "queued" and MAC in job["labels"] for job in jobs):
                return f"{where} waits for a Mac"
    return None


def wait(look, sleep, now, say=print):
    """True once `look` finds nothing in the way CLEAR times in a row, False at the limit."""
    end, clear = now() + LIMIT, 0
    while True:
        try:
            reason = look()
        except (OSError, RuntimeError, LookupError, TypeError, ValueError,
                subprocess.SubprocessError) as error:
            reason = f"GitHub did not answer ({error})"
        clear = 0 if reason else clear + 1
        say(f"==> {reason or f'nothing in the way, {clear} of {CLEAR}'}", flush=True)
        if clear == CLEAR:
            return True
        if now() + EVERY > end:
            return False
        sleep(EVERY)


def self_test():
    problems = []

    def run(number, branch, event="pull_request"):
        return {"id": number, "name": "CI", "event": event, "head_branch": branch}

    def job(name="test", status="queued", conclusion=None, label=MAC):
        return {"name": name, "status": status, "conclusion": conclusion, "labels": [label]}

    hand = "workflow_dispatch"
    done = job(TURN, "completed", "success", "ubuntu-latest")
    cases = [
        ("nothing runs", [], [], False),
        ("a pull request waits", [(run(2, "fix/a"), [job()])], [], True),
        ("a running workflow has a Mac job waiting", [], [(run(2, "main", "push"), [job()])], True),
        ("a pull request has its Mac", [], [(run(2, "fix/a"), [job(status="in_progress")])], False),
        ("only an Ubuntu job waits", [(run(2, "fix/a"), [job(label="ubuntu-latest")])], [], False),
        ("a check started by hand waits", [(run(2, "perf/a", hand), [job()])], [], True),
        ("this run itself", [(run(1, "bench/a", hand), [job()])], [], False),
        ("a benchmark waits its turn", [(run(2, "bench/b", hand), [])], [], False),
        ("a red run waits its turn", [(run(2, "red/b", hand), [])], [], False),
        ("a red run had its turn", [], [(run(2, "red/b", hand), [done])], True),
        ("a benchmark had its turn", [], [(run(2, "bench/b", hand), [done])], True),
        ("a pull request from a bench branch", [(run(2, "bench/b"), [job()])], [], True),
    ]
    for name, queued, going, expected in cases:
        def ask(path):
            if "/jobs?" in path:
                number = int(path.split("/runs/")[1].split("/")[0])
                return {"jobs": next(jobs for each, jobs in queued + going if each["id"] == number)}
            listed = queued if "status=queued" in path else going
            return {"workflow_runs": [each for each, _ in listed]}
        got = in_the_way("o/awaaz", 1, ask)
        if bool(got) != expected:
            problems.append(f"{name}: {got}")

    def waited(answers):
        clock = [0]

        def look():
            answer = answers.pop(0) if len(answers) > 1 else answers[0]
            if isinstance(answer, Exception):
                raise answer
            return answer

        def sleep(seconds):
            clock[0] += seconds
        return wait(look, sleep, lambda: clock[0], lambda *_, **__: None), clock[0]

    for name, answers, expected in [
        ("clear at once", [None], (True, EVERY)),
        ("clear, busy, clear", [None, "busy", None], (True, 3 * EVERY)),
        ("no answer is not clear", [None, RuntimeError("502"), None], (True, 3 * EVERY)),
    ]:
        got = waited(answers)
        if got != expected:
            problems.append(f"{name}: {got}")
    passed, seconds = waited(["busy"])
    if passed or not LIMIT - EVERY <= seconds <= LIMIT:
        problems.append(f"always busy: {passed} after {seconds} s")
    for problem in problems:
        print(f"self-test: {problem}")
    print(f"self-test: {'FAILED' if problems else 'passed'}")
    return 1 if problems else 0


def main():
    args = sys.argv[1:]
    if args == ["--self-test"]:
        return self_test()
    if args:
        print(__doc__, file=sys.stderr)
        return 2
    repo, own = os.environ["GITHUB_REPOSITORY"], int(os.environ["GITHUB_RUN_ID"])
    if wait(lambda: in_the_way(repo, own, gh), time.sleep, time.monotonic):
        return 0
    print("==> the Macs stayed busy; start this benchmark again at a quieter time")
    return 1


if __name__ == "__main__":
    sys.exit(main())
