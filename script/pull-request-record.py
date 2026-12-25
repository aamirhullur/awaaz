#!/usr/bin/env -S python3 -I
"""Brings the test results of the pull request a commit of main came from to main's CI run, so
script/verify.py does not run a test target again on the very content it passed on (ADR 0014
D142). The results are verify.py's own record: a file for each target that passed, named by a
hash of everything the target reads, the Xcode and the macOS build. verify.py works the hash out
again from main's files and runs every target whose hash is not in the record, so a record of
other code changes nothing.

It takes the record only from a CI run of this repository's own branch, never a fork's, and when
there is none, or GitHub does not answer, it says so and exits 0: the tests then run as before.

Usage: script/pull-request-record.py COMMIT FOLDER
       script/pull-request-record.py --self-test
"""
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

WORKFLOW = ".github/workflows/ci.yml"
ARTIFACT = "test-record"
DIGEST = re.compile(r"[0-9a-f]{64}")


def gh(*args):
    result = subprocess.run(["gh", *args], text=True, capture_output=True, timeout=120)
    if result.returncode:
        raise RuntimeError(result.stderr.strip() or f"gh exited {result.returncode}")
    return result.stdout


# ADR 0014 D142
def record_runs(repo, commit, ask):
    """The CI runs of the merged pull request `commit` came from, newest first, that ran on this
    repository's own branch and still hold a record."""
    found = []
    for pull in ask(f"repos/{repo}/commits/{commit}/pulls"):
        if pull.get("merge_commit_sha") != commit or not pull.get("merged_at"):
            continue
        head = pull["head"]["sha"]
        runs = ask(f"repos/{repo}/actions/runs?event=pull_request&head_sha={head}")["workflow_runs"]
        for run in sorted(runs, key=lambda run: run["id"], reverse=True):
            source = (run.get("head_repository") or {}).get("full_name")
            if run["path"] != WORKFLOW or source != repo:
                continue
            artifacts = ask(f"repos/{repo}/actions/runs/{run['id']}/artifacts")["artifacts"]
            if any(each["name"] == ARTIFACT and not each["expired"] for each in artifacts):
                found.append(run["id"])
    return found


# ADR 0014 D142
def keep(source, folder):
    """Copies each result, a file named by a hash, from source into folder; the count copied."""
    Path(folder).mkdir(parents=True, exist_ok=True)
    kept = 0
    for file in sorted(Path(source).iterdir()):
        if file.is_file() and not file.is_symlink() and DIGEST.fullmatch(file.name):
            (Path(folder) / file.name).write_bytes(file.read_bytes())
            kept += 1
    return kept


def self_test():
    problems = []
    ours, head, commit = "o/awaaz", "a" * 40, "c" * 40
    pull = {"merge_commit_sha": commit, "merged_at": "2026-01-01", "head": {"sha": head}}

    def run(number, path=WORKFLOW, repo=ours):
        return {"id": number, "path": path, "head_repository": {"full_name": repo} if repo else None}

    held = [{"name": ARTIFACT, "expired": False}]
    for label, pulls, runs, artifacts, wanted in [
        ("the newest run first", [pull], [run(1), run(2)], held, [2, 1]),
        ("a fork's run", [pull], [run(1, repo="x/awaaz")], held, []),
        ("a run whose fork is gone", [pull], [run(1, repo=None)], held, []),
        ("another workflow", [pull], [run(1, path=".github/workflows/e2e.yml")], held, []),
        ("an expired record", [pull], [run(1)], [{"name": ARTIFACT, "expired": True}], []),
        ("no record", [pull], [run(1)], [{"name": "verify-logs", "expired": False}], []),
        ("a commit pushed to main by hand", [], [run(1)], held, []),
        ("a pull request that only holds the commit", [{**pull, "merge_commit_sha": "d" * 40}],
         [run(1)], held, []),
        ("a pull request not merged", [{**pull, "merged_at": None}], [run(1)], held, []),
    ]:
        def ask(path):
            if path.endswith("/pulls"):
                return pulls
            return {"artifacts": artifacts} if path.endswith("/artifacts") else {"workflow_runs": runs}
        found = record_runs(ours, commit, ask)
        if found != wanted:
            problems.append(f"{label}: {found}, not {wanted}")
    with tempfile.TemporaryDirectory() as root:
        source, folder = Path(root, "from"), Path(root, "to/tests")
        source.mkdir()
        (source / ("e" * 64)).write_text("{}")
        (source / "lock").write_text("")
        (source / ("f" * 64)).symlink_to("/etc/hosts")
        if keep(source, folder) != 1 or [each.name for each in folder.iterdir()] != ["e" * 64]:
            problems.append(f"files kept: {[each.name for each in folder.iterdir()]}")
    for problem in problems:
        print(f"self-test: {problem}")
    print(f"self-test: {'FAILED' if problems else 'passed'}")
    return 1 if problems else 0


def main():
    args = sys.argv[1:]
    if args == ["--self-test"]:
        return self_test()
    if len(args) != 2:
        print(__doc__, file=sys.stderr)
        return 2
    commit, folder = args
    try:
        runs = record_runs(os.environ["GITHUB_REPOSITORY"], commit,
                           lambda path: json.loads(gh("api", path)))
        if not runs:
            print("==> no pull request results for this commit; every changed target runs")
            return 0
        with tempfile.TemporaryDirectory() as fetched:
            gh("run", "download", str(runs[0]), "--name", ARTIFACT, "--dir", fetched)
            print(f"==> {keep(fetched, folder)} results from pull request run {runs[0]}")
    except (AttributeError, OSError, RuntimeError, LookupError, TypeError, ValueError,
            subprocess.SubprocessError) as error:
        print(f"==> no pull request results ({error}); every changed target runs")
    return 0


if __name__ == "__main__":
    sys.exit(main())
