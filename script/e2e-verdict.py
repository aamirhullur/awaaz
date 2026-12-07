#!/usr/bin/env python3
# ADR 0013 D335
import json
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

NOT_RUN = ("testSkipped", "testCancelled", "testCaseCancelled")


class Stream:
    def __init__(self):
        self.problem = None
        self.started = 0
        self.not_run = {}
        self.ran = set()


def read_stream(path):
    stream = Stream()

    def fail(problem):
        stream.problem = problem
        return stream

    if not path.exists():
        return fail("there is no event stream")
    lines = path.read_text(errors="replace").splitlines()
    if not lines:
        return fail("the event stream is empty")
    in_run = False
    runs = 0
    open_tests, open_cases = Counter(), Counter()
    declared, began = {}, set()
    last = None
    for number, line in enumerate(lines, 1):
        try:
            record = json.loads(line)
        except ValueError:
            return fail(f"line {number} is not JSON")
        if not isinstance(record, dict) or not isinstance(record.get("payload"), dict):
            return fail(f"line {number} is not a Swift Testing record")
        version = record.get("version")
        if type(version) is not int or version != 0:
            return fail(f"line {number} has version {version!r}; only version 0 is read")
        payload = record["payload"]
        kind = payload.get("kind") if record.get("kind") == "event" else record.get("kind")
        last = kind
        if record.get("kind") == "test":
            if in_run:
                return fail(f"line {number} declares a test inside a run")
            declared[payload.get("id", "unknown test")] = payload.get("kind")
            continue
        if record.get("kind") != "event":
            return fail(f"line {number} is a {record.get('kind')!r} record")
        if kind == "runStarted":
            if in_run:
                return fail(f"line {number} starts a run inside a run")
            in_run, runs = True, runs + 1
            continue
        if not in_run:
            return fail(f"line {number} ({kind}) is outside a run")
        test = payload.get("testID", "unknown test")
        if kind == "runEnded":
            unfinished = sorted(+open_tests) + sorted(+open_cases)
            if unfinished:
                return fail(f"the run ended while {unfinished[0]} had started and not ended")
            in_run = False
        elif kind == "testStarted":
            open_tests[test] += 1
            began.add(test)
            if declared.get(test) != "suite":
                stream.started += 1
        elif kind == "testEnded":
            open_tests[test] -= 1
            if open_tests[test] < 0:
                return fail(f"line {number} ends {test}, which never started")
        elif kind == "testCaseStarted":
            open_cases[test] += 1
        elif kind == "testCaseEnded":
            open_cases[test] -= 1
            if open_cases[test] < 0:
                return fail(f"line {number} ends a case of {test}, which never started")
        if kind in NOT_RUN:
            comments = payload.get("_comments") or payload.get("comments") or []
            stream.not_run.setdefault(test, comments[0] if comments else "")
    if runs == 0:
        return fail("no run started")
    if in_run:
        return fail("the last run never ended")
    if last != "runEnded":
        return fail("records follow the last runEnded")
    never = sorted(test for test in declared if test not in began and test not in stream.not_run)
    if never:
        return fail(f"{len(never)} declared test(s) neither started nor were skipped, first {never[0]}")
    stream.not_run = {test: why for test, why in stream.not_run.items() if declared.get(test) != "suite"}
    stream.ran = {test for test in began if declared.get(test) != "suite" and test not in stream.not_run}
    return stream


def read_skips(path):
    groups = {}
    if path.exists():
        for line in path.read_text(errors="replace").splitlines():
            fields = line.split("\t")
            if len(fields) >= 2:
                groups.setdefault(fields[1], fields[0])
    return groups


# ADR 0013 D347
def without_place(test):
    return re.sub(r"/[^/]+\.swift:\d+:\d+$", "", test)


def read_expected(path):
    expected, problems = {}, []
    try:
        text = path.read_text(encoding="utf-8")
    except UnicodeDecodeError as error:
        return expected, [f"{path} is not UTF-8 (byte {error.start})"]
    for number, line in enumerate(text.splitlines(), 1):
        if not line.strip(" "):
            continue
        test, tab, group = line.partition("\t")
        if not tab:
            problems.append(f"line {number} of {path}: no tab between the test and its reason")
        elif "\t" in group:
            problems.append(f"line {number} of {path}: more than one tab, so more than two columns")
        elif not test.strip() or not group.strip():
            problems.append(f"line {number} of {path}: the test or its reason is empty")
        elif test != test.strip() or group != group.strip():
            problems.append(f"line {number} of {path}: spaces around the test or its reason")
        elif test in expected:
            problems.append(f"line {number} of {path}: {test} is listed twice")
        else:
            expected[test] = group
    return expected, problems


def uncompared(folder):
    path = folder / "uncompared.tsv"
    if not path.exists():
        return []
    reasons = defaultdict(int)
    for line in path.read_text(errors="replace").splitlines():
        fields = line.split("\t")
        if len(fields) >= 2:
            reasons[fields[1]] += 1
    return [f"==> NOT COMPARED: {count} screenshot(s) captured but not compared with the references ({why})"
            for why, count in sorted(reasons.items())]


def list_problems(path):
    _, problems = read_expected(path)
    for problem in problems:
        print(f"error: {problem}", file=sys.stderr)
    return 2 if problems else 0


def main():
    if sys.argv[1] == "--check-list":
        return list_problems(Path(sys.argv[2]))
    folder, status, allow_skips = Path(sys.argv[1]), int(sys.argv[2]), sys.argv[3] == "1"
    expected = None
    if len(sys.argv) > 4:
        if list_problems(Path(sys.argv[4])):
            return 2
        expected, _ = read_expected(Path(sys.argv[4]))
    events, skips = folder / "events.jsonl", folder / "skipped.tsv"
    stream = read_stream(events)
    lines = uncompared(folder)
    off_list = []

    if stream.problem:
        lines.append(f"==> NOT VERIFIED: the event stream is not a complete Swift Testing run ({stream.problem}), so nothing says every test ran")
        lines.append(f"    evidence: {events}")
    elif stream.not_run:
        recorded = read_skips(skips)
        missing = [test for test in sorted(stream.not_run) if test not in recorded]
        if missing:
            with skips.open("a") as out:
                for test in missing:
                    reason = " ".join((stream.not_run[test] or "no reason given").split())
                    out.write(f"tests did not run: {reason}\t{test}\t{reason}\n")
            recorded = read_skips(skips)
        groups = defaultdict(set)
        for test in stream.not_run:
            groups[recorded[test]].add(test)
        lines.append(f"==> NOT VERIFIED: {len(stream.not_run)} test(s) did not run, so this run proves nothing they cover:")
        for group, tests in sorted(groups.items(), key=lambda item: (-len(item[1]), item[0])):
            lines.append(f"    {len(tests)} {group}")
        lines.append(f"    evidence: {events}; reasons: {skips}")
        if expected is not None:
            for test in sorted(stream.not_run):
                if expected.get(without_place(test)) != recorded[test]:
                    off_list.append(f"    {without_place(test)} did not run ({recorded[test]}), and that is not on the expected list")
    if expected is not None and not stream.problem:
        ran = {without_place(test) for test in stream.ran}
        for test in sorted(set(expected) & ran):
            off_list.append(f"    {test} ran, so take it off the expected list")
        seen = ran | {without_place(test) for test in stream.not_run}
        for test in sorted(set(expected) - seen):
            off_list.append(f"    {test} is in no test of this run, so take it off the expected list")
    if off_list:
        lines.append("==> EXPECTED SKIPS DO NOT MATCH: the list of tests expected not to run is out of date or a test stopped running")
        lines.extend(off_list)
    if not stream.problem and stream.started == 0 and status == 0:
        why = "every selected test was skipped" if stream.not_run else "the filter matched no test"
        lines.append(f"==> NO TESTS RAN: {why}, so nothing was verified")
        lines.append(f"    evidence: {events}")

    if status != 0:
        result = status
    elif stream.problem:
        result = 4
        lines.append("==> exit 4: the run is not verified (--allow-skips does not cover an unfinished or malformed stream)")
    elif stream.started == 0:
        result = 3
        lines.append("==> exit 3: no test ran (--allow-skips does not change that)")
    elif off_list:
        result = 4
        lines.append("==> exit 4: the skips do not match the expected list")
    elif stream.not_run:
        result = 0 if allow_skips or expected is not None else 4
        if result == 4:
            lines.append("==> exit 4: tests did not run (not a failure; --allow-skips exits 0 when the rest passed)")
    else:
        result = 0

    if lines:
        text = "\n".join(lines) + "\n"
        print(text, end="")
        (folder / "verdict.txt").write_text(text)
    return result


if __name__ == "__main__":
    sys.exit(main())
