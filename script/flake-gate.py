#!/usr/bin/env -S python3 -I
"""Runs the test suites a pull request adds or changes ten times under load, and fails on any
failure (ADR 0013 D393). The suites are read from the code of each Swift file under `Tests/` the
pull request adds or changes, its strings and comments left out: every type named `...Tests` it
declares, and every one it extends with something of its own, a test or a helper. An extension
that only nests suites asks for those, not for every suite in the outer one. The suites of other
test files that name a changed suite run too, since they use its helpers. The UI snapshots, whose
references match only the Mac that recorded them, and the end-to-end tests, which need the built
app, are left out. When the pull request changes a shared test file (anything in
`Tests/AwaazTestSupport`, a changed test file that declares no suite: a fake, a rig, a fixture,
or one whose braces the gate cannot balance), every test target but the UI snapshots runs three
times instead. The machine is kept busy with two processes per core for every round, the load
main passes ten times out of ten, and each round runs at most as many tests at once as
script/verify.py asks of every bundle (ADR 0013 D395), so a test that assumes how fast the
machine is fails here, before it lands.

A round passes only once every suite asked for reported a result (ADR 0014 D95): `swift test`
exits 0 when its filter matches nothing. A suite skipped by its own condition counts as a result and
is named in the log. The names asked for are only those `swift test list` shows as a suite, and
the gate fails if none is left. When every suite asked for skips itself here, as the soak and live
audio suites do on CI, nothing can run: the gate stops after the first round and passes, saying it
ran nothing.

Usage: script/flake-gate.py BASE [--rounds N] [--dry-run]
       script/flake-gate.py --self-test
"""
import argparse
import contextlib
import importlib.util
import io
import os
import re
import signal
import subprocess
import sys
import time

TESTS = re.compile(r"@Test\b|@Suite\b|\bXCTestCase\b")
LEFT_OUT = ("Tests/AwaazUITests/", "Tests/AwaazE2ETests/")
SCRATCH = os.environ.get("AWAAZ_SCRATCH_PATH", ".build-verify")
ROUND_LIMIT = 15 * 60


def literal_end(text, at):
    """Where the comment, string or regex literal that starts at at ends, or None when none starts
    there. The rules follow the repo's own Swift lexer (Tests/AwaazTests/CommentLexer.swift):
    nested block comments, strings plain, multi-line and raw (`#"`), whose interpolations `\\( )`
    are read as code, regex literals `#/ /#` and bare `/ /`, and quoted names."""
    if text.startswith("//", at):
        end = text.find("\n", at)
        return len(text) if end < 0 else end
    if text.startswith("/*", at):
        depth = 0
        while at < len(text):
            if text.startswith("/*", at):
                depth, at = depth + 1, at + 2
            elif text.startswith("*/", at):
                depth, at = depth - 1, at + 2
                if depth == 0:
                    break
            else:
                at += 1
        return at
    if text[at] == "/" and bare_regex(text, at):
        return regex_end(text, at, 0)
    if text[at] == "`":
        end = re.compile(r"[`\n]").search(text, at + 1)
        return len(text) if not end else end.end()
    opening = re.compile(r'(#*)("""|"|/)').match(text, at)
    if not opening or text[at] == "/":
        return None
    hashes, quote = len(opening.group(1)), opening.group(2)
    if quote == "/":
        return regex_end(text, at, hashes)
    close = quote + "#" * hashes
    escape = "\\" + "#" * hashes
    at = opening.end()
    while at < len(text):
        if text.startswith(escape, at):
            at += len(escape)
            at = code_end(text, at + 1, ")") if text.startswith("(", at) else at + 1
        elif text.startswith(close, at):
            return at + len(close)
        elif text[at] == "\n" and quote == '"':
            return at
        else:
            at += 1
    return len(text)


def bare_regex(text, at):
    """Whether a `/` at at opens a regex literal, as the Swift lexer decides it: no blank after
    it, an operator or an opening before it, and a closing `/` later on the line."""
    if at + 1 >= len(text) or text[at + 1] in " \t\n":
        return False
    back = at - 1
    while back >= 0 and text[back] in " \t":
        back -= 1
    if back >= 0 and text[back] not in "(,:=[{!&|^~?;":
        return False
    ahead, in_class = at + 1, False
    while ahead < len(text) and text[ahead] != "\n":
        char = text[ahead]
        if char == "\\":
            ahead += 1
        elif char == "[":
            in_class = True
        elif char == "]":
            in_class = False
        elif char == "/" and not in_class:
            return True
        ahead += 1
    return False


def regex_end(text, at, hashes):
    close = "/" + "#" * hashes
    at += hashes + 1
    while at < len(text):
        if text[at] == "\\":
            at += 2
        elif text.startswith(close, at):
            return at + len(close)
        elif text[at] == "\n" and not hashes:
            return at
        else:
            at += 1
    return len(text)


def code_end(text, at, closer):
    """Where the code from at ends at an unmatched closer, past literals and nested brackets."""
    depth = 0
    while at < len(text):
        end = literal_end(text, at)
        if end is not None:
            at = end
            continue
        if text[at] in "([{":
            depth += 1
        elif text[at] in ")]}":
            if depth == 0 and text[at] == closer:
                return at + 1
            depth -= 1
        at += 1
    return len(text)


def code_only(text):
    """The Swift source with every comment and literal blanked, lines kept, so a brace or a type
    named inside a string (the code samples in MainActorTimeLimitsTests) is not read as code."""
    parts = []
    at = done = 0
    while at < len(text):
        end = literal_end(text, at) if text[at] in '/"#`' else None
        if end is None:
            at += 1
            continue
        parts += [text[done:at], re.sub(r"[^\n]", " ", text[at:end])]
        at = done = end
    parts.append(text[done:])
    return "".join(parts)


TOKEN = re.compile(
    r"\b(struct|class|enum|actor|extension|protocol)\s+([A-Za-z_][\w.]*)"
    r"|(@Test)\b|\b(func|var|let|init|deinit|subscript|typealias)\b|([{}])")


# ADR 0013 D393
def suites_of(text):
    """The suites a test file's tests run in: every type named `...Tests` it declares, at any
    depth, and every `...Tests` type it extends with something of its own, a test or a helper. An
    extension that only nests suites, as `extension SocketTests { struct CommandTests {...} }`,
    asks for the nested suites alone, not every suite in the outer one. None when the braces do
    not balance, which the caller takes as a shared file."""
    stack = []
    pending = None
    declared, extended = set(), set()
    for token in TOKEN.finditer(code_only(text)):
        keyword, name, test, member, brace = token.groups()
        top = stack[-1] if stack else None
        if keyword and name[0].islower():
            keyword, member = None, name
        if keyword:
            short = name.split(".")[-1]
            pending = (keyword, short)
            suite = keyword != "extension" and short.endswith("Tests")
            if suite:
                declared.add(short)
            elif top and top[0] == "extension":
                top[2] = True
        elif test or member:
            if top and top[0] == "extension":
                top[2] = True
        elif brace == "{":
            stack.append([pending[0], pending[1], False] if pending else [None, None, False])
            pending = None
        else:
            if not stack:
                return None
            kind, short, own = stack.pop()
            if kind == "extension" and own and short.endswith("Tests"):
                extended.add(short)
    return None if stack else declared | extended


def test_files():
    """Every Swift file under Tests/ the gate can run, with its code read once."""
    found = {}
    for folder, _, files in os.walk("Tests"):
        for file in files:
            path = os.path.join(folder, file)
            if file.endswith(".swift") and not path.startswith(LEFT_OUT):
                with open(path, encoding="utf-8") as source:
                    found[path] = source.read()
    return found


def users(suites, files, changed):
    """The suites of the other test files that name a changed suite, since a suite's helper (as
    `CommandTests.Command`) is used by the suites that name it. One step only: what those use in
    turn did not change."""
    if not suites:
        return set()
    named = re.compile(r"\b(?:%s)\b" % "|".join(re.escape(suite) for suite in sorted(suites)))
    found = set()
    for path, text in files.items():
        if path in changed or not named.search(code_only(text)):
            continue
        found |= suites_of(text) or set()
    return found


def changed_suites(base):
    names = subprocess.run(
        ["git", "diff", "--name-only", "--diff-filter=AMR", f"{base}...HEAD", "--", "Tests/"],
        capture_output=True, text=True, check=True).stdout.split()
    files = test_files()
    changed = [name for name in names if name in files]
    suites = set()
    shared = []
    for name in changed:
        found = suites_of(files[name])
        if (name.startswith("Tests/AwaazTestSupport/") or found is None
                or not TESTS.search(code_only(files[name]))):
            shared.append(name)
        else:
            suites |= found
    using = users(suites, files, changed) - suites
    if using and not shared:
        print(f"flake gate: also {', '.join(sorted(using))}, which name a changed suite")
    return sorted(suites | using), shared


# ADR 0013 D393
HOGS_PER_CORE = 2


def suite_filter(suites):
    """The `swift test` filter for these suites. Swift Testing matches it against each test's
    id, as in AwaazTests.LinesFollowTests/aNudgeWithinTheSlackKeepsFollowing() or, nested,
    AwaazRemoteTests.SocketTests/CommandTests/aFailureExitsWithItsCodeAndOneLine(failure:outcome:).
    A `\\b` in it matched nothing there, so every round ran no test and passed. Each name sits
    between the id's separators, so CommandTests does not also run MeetingsCommandTests."""
    return f"(?:^|[./])(?:{'|'.join(re.escape(suite) for suite in suites)})(?:/|$)"


LISTED = re.compile(r"^\w+\.([\w/]+)/[^/(\s]+\(")


def suites_in(listing):
    """Every suite name in `swift test list` output: each part of an id between the module and
    the test, so an outer suite and the one nested in it both count."""
    names = set()
    for line in listing.splitlines():
        match = LISTED.match(line)
        if match:
            names.update(match.group(1).split("/"))
    return names


def requested(changed, listed):
    """The changed names that are suites, and those that are not, such as a type named in a string."""
    return ([name for name in changed if name in listed],
            [name for name in changed if name not in listed])


# ADR 0014 D95
def unrun(output, suites):
    """What a round that exited 0 left unrun, and the suites skipped by their own condition. The
    first is None when every suite asked for reported passed, failed or skipped. A suite whose
    tests were all skipped one by one still reports passed, so it never reads as unrun. A suite
    with a display name reports under that name, not its type's, so it reads as unrun: no suite
    the gate runs has one today."""
    verdicts = {}
    for suite in suites:
        found = re.search(rf"Suite {re.escape(suite)} (passed|failed|skipped)\b", output)
        if found:
            verdicts[suite] = found.group(1)
    skipped = [suite for suite in suites if verdicts.get(suite) == "skipped"]
    missing = [suite for suite in suites if suite not in verdicts]
    if not missing:
        return None, skipped
    if not any(int(count) > 0 for count in re.findall(r"Test run with (\d+) tests? ", output)):
        return "no test ran: the filter matched none", skipped
    return f"no result for {', '.join(missing)}", skipped


# ADR 0014 D95
def round_verdict(code, output, suites):
    """One round's verdict, "failed", "passed", or "ran nothing" when every suite asked for
    skipped itself by its own condition; why a round that exited 0 failed; and the suites that
    skipped themselves. A round that exits 0 fails unless every suite asked for reported, since
    `swift test` exits 0 when its filter matches nothing. A round that exits otherwise fails on
    its code, and its log shows the issues, not a reason of the gate's."""
    why, skipped = unrun(output, suites)
    if code != 0:
        return "failed", None, skipped
    if why:
        return "failed", why, skipped
    if skipped and len(skipped) == len(suites):
        return "ran nothing", None, skipped
    return "passed", None, skipped


# ADR 0014 D95
def gate(changed, listing, rounds, run):
    """Runs the changed names that `swift test list` shows as a suite, rounds times, each round
    through run(pattern), which returns its exit code, its output and whether it hung, and returns
    the gate's exit code. It fails when no name is left, since nothing would run. When every suite
    asked for skips itself here, it stops after the first round and passes, saying it ran nothing."""
    suites, dropped = requested(changed, suites_in(listing))
    if dropped:
        print(f"flake gate: not a suite in `swift test list`, left out: {', '.join(dropped)}")
    if not suites:
        print("flake gate: FAILED: no name the pull request changes is a suite `swift test list` "
              "shows, so there is nothing to run")
        return 1
    print(f"flake gate: {len(suites)} suites, {rounds} rounds: {', '.join(suites)}")
    pattern = suite_filter(suites)
    started = time.monotonic()
    failed = []
    for round in range(1, rounds + 1):
        code, output, hung = run(pattern)
        verdict, why, skipped = round_verdict(code, output, suites)
        if verdict == "ran nothing" and round == 1:
            print(f"flake gate: 1 round {time.monotonic() - started:.0f} s")
            print(f"flake gate: ran nothing, every changed suite skips itself here "
                  f"({', '.join(skipped)})")
            return 0
        if skipped and round == 1:
            print(f"    skipped by their own condition, not run: {', '.join(skipped)}")
        print(f"round {round}: {'FAILED' if verdict == 'failed' else 'passed'}"
              f"{f' (still running after {ROUND_LIMIT} s, stopped)' if hung else ''}")
        if verdict == "failed":
            failed.append(round)
            if why:
                print(f"    {why}")
            for line in (issues(output) or output.splitlines()[-40:])[:120]:
                print(f"    {line[:300]}")
    print(f"flake gate: {rounds} rounds {time.monotonic() - started:.0f} s")
    if failed:
        print(f"flake gate: FAILED in rounds {failed}; a test that fails under load is flaky")
        return 1
    print("flake gate: passed every round")
    return 0


def suites_self_test():
    """Which suites a changed file asks for, on Swift shaped like the repo's tests."""
    problems = []
    nested = ("extension SocketTests {\n    @Suite(.timeLimit(.minutes(1))) struct CommandTests {\n"
              "        final class Marker {}\n        @Test func a() {}\n    }\n}\n")
    for label, text, wanted in [
        ("an extension that only nests a suite asks for the nested one", nested, {"CommandTests"}),
        ("a suite declared with nothing in it asks for itself, its traits reach every nested one",
         "@Suite(.serialized) struct SocketTests {}\n", {"SocketTests"}),
        ("a test added in an extension asks for the extended suite",
         "extension HotkeyTakeTests {\n    @Test func b() {}\n}\n", {"HotkeyTakeTests"}),
        ("a helper added in an extension asks for the extended suite",
         nested.replace("extension SocketTests {\n", "extension SocketTests {\n    static let x = 1\n"),
         {"CommandTests", "SocketTests"}),
        ("a helper type added beside a nested suite asks for the extended suite",
         nested.replace("extension SocketTests {\n", "extension SocketTests {\n    enum Shared {}\n"),
         {"CommandTests", "SocketTests"}),
        ("a dotted extension asks for its last part",
         "extension SocketTests.AccessKindsTests {\n    @Test func c() {}\n}\n", {"AccessKindsTests"}),
        ("`class func` is a member, not a type",
         "extension FooTests {\n    class func make() {}\n}\n", {"FooTests"}),
        ("names and braces in strings, comments and regexes are not code",
         "@Suite struct MainActorTimeLimitsTests {\n"
         "    let sample = \"struct CardTests {\\n@Test func a() {}\"\n"
         "    let raw = #\"struct SoakTests { \"quoted\" \"#\n"
         "    let lines = \"\"\"\n        extension OtherTests { }\n        \"\"\"\n"
         "    let told = \"\\(values.map { \"}\" }) {\"\n"
         "    // struct CommentTests {\n    /* nested /* struct BlockTests { */ } */\n"
         "    let pattern = #/\\bfunc\\s+(\\w+)[^{]*\\{/#\n"
         "    func bare() { _ = x.wholeMatch(of: /a{\"b/) }\n"
         "    @Test func d() {}\n}\n",
         {"MainActorTimeLimitsTests"}),
        ("a file whose braces do not balance reads as shared",
         "@Suite struct HalfTests {\n    @Test func e() {\n}\n", None),
    ]:
        found = suites_of(text)
        if found != wanted:
            problems.append(f"suites: {label}: {sorted(found) if found is not None else None}")
    files = {
        "Tests/R/CommandTests.swift": nested,
        "Tests/R/MeetingsCommandTests.swift":
            "extension SocketTests {\n    @Suite struct MeetingsCommandTests {\n"
            "        typealias Command = CommandTests.Command\n        @Test func f() {}\n    }\n}\n",
        "Tests/R/QuietTests.swift": "@Suite struct QuietTests {\n    // CommandTests.Command\n"
            "    let name = \"CommandTests\"\n    @Test func g() {}\n}\n",
    }
    found = users({"CommandTests"}, files, ["Tests/R/CommandTests.swift"])
    if found != {"MeetingsCommandTests"}:
        problems.append(f"users: a suite that names a changed suite's helper: {sorted(found)}")
    return problems


def gate_self_test(both, skipping):
    """The gate's exit, run on a listing and rounds given here in place of swift's. Every round
    exits 0, as `swift test` does when its filter matches nothing."""
    problems = []
    listing = ("AwaazTests.LinesFollowTests/a()\nAwaazTests.ModalLoopTests/b()\n"
               "AwaazTests.LiveStreamsTests/c()\nAwaazTests.MeetingSoakTests/d()\n")
    suites = ["LinesFollowTests", "ModalLoopTests"]
    for label, changed, output, wanted in [
        ("no name left after `swift test list` fails before any round", ["CardTests"], "",
         (1, 0, "flake gate: FAILED: no name the pull request changes is a suite "
                "`swift test list` shows, so there is nothing to run")),
        ("rounds that matched nothing fail the gate", suites,
         "warning: No matching test cases were run\n",
         (1, 3, "flake gate: FAILED in rounds [1, 2, 3]; a test that fails under load is flaky")),
        ("rounds in which every suite reported pass the gate", suites, both,
         (0, 3, "flake gate: passed every round")),
        ("every suite skipping itself stops after one round and passes, saying so",
         ["LiveStreamsTests", "MeetingSoakTests"], skipping,
         (0, 1, "flake gate: ran nothing, every changed suite skips itself here "
                "(LiveStreamsTests, MeetingSoakTests)")),
    ]:
        rounds = []

        def run(pattern):
            rounds.append(pattern)
            return 0, output, False
        log = io.StringIO()
        with contextlib.redirect_stdout(log):
            code = gate(changed, listing, 3, run)
        shown = (code, len(rounds), log.getvalue().splitlines()[-1])
        if shown != wanted:
            problems.append(f"gate: {label}: {shown!r}, not {wanted!r}")
    return problems


def failed_round_self_test():
    """What a failed round prints, on canned rounds that each exit 1: one in which every test
    passed says the process failed, not a test, and never calls it flaky; a line naming a signal
    far above the end of the output is shown; an ordinary failing test prints as it always has."""
    problems = []
    listing = "AwaazTests.LinesFollowTests/a()\nAwaazTests.ModalLoopTests/b()\n"
    suites = ["LinesFollowTests", "ModalLoopTests"]
    passed = ("\u2714 Suite LinesFollowTests passed after 0.1 seconds.\n"
              "\u2714 Suite ModalLoopTests passed after 0.1 seconds.\n"
              "\u2714 Test run with 32 tests in 2 suites passed after 0.1 seconds.\n"
              "Note: Some test targets reported failures:\n  - AwaazTests (Swift Testing)\n")
    tests = "".join(f"\u25c7 Test t{n}() started.\n\u2714 Test t{n}() passed after 0.1 seconds.\n"
                    for n in range(30))
    issue = ("\u2718 Test a() recorded an issue at LinesFollowTests.swift:9:5: Expectation failed: "
             "(line \u2192 3) == 4")
    failing = (f"\u25c7 Test a() started.\n{issue}\n    the value under the issue\n"
               "\u2718 Test a() failed after 0.1 seconds with 1 issue.\n"
               "\u2718 Suite LinesFollowTests failed after 0.1 seconds with 1 issue.\n"
               "\u2714 Suite ModalLoopTests passed after 0.1 seconds.\n"
               "\u2718 Test run with 2 tests in 2 suites failed after 0.1 seconds with 1 issue.\n")
    died = ("flake gate: FAILED in rounds [1, 2, 3]; the test process did not exit cleanly, "
            "which is a bug to fix, not a flaky test")
    for label, output, wanted in [
        ("every test passed but the process exited 1", tests + passed,
         ["every test passed but the test process exited with status 1", died]),
        ("a signal line far above the end of the output",
         "error: Exited with unexpected signal code 11\n" + tests + passed,
         ["    error: Exited with unexpected signal code 11", died]),
    ]:
        log = failed_rounds(listing, suites, output)
        missing = [line for line in wanted if not any(line in each for each in log)]
        if missing or any("flaky test" not in line and "flaky" in line for line in log):
            problems.append(f"failed round: {label}: {missing or 'calls it flaky'}; it printed:\n"
                            + "\n".join(log[-12:]))
    shown = [f"    {issue}", "        the value under the issue"]
    wanted = (["flake gate: 2 suites, 3 rounds: LinesFollowTests, ModalLoopTests"]
              + [line for round in (1, 2, 3) for line in [f"round {round}: FAILED", *shown]]
              + ["flake gate: 3 rounds 0 s",
                 "flake gate: FAILED in rounds [1, 2, 3]; a test that fails under load is flaky"])
    log = failed_rounds(listing, suites, failing)
    if log != wanted:
        problems.append("failed round: an ordinary failing test prints as before; it printed:\n"
                        + "\n".join(log))
    return problems


def failed_rounds(listing, suites, output):
    """The gate's log for three rounds that each exit 1 with output."""
    def run(pattern, target=None):
        return 1, output, False
    log = io.StringIO()
    with contextlib.redirect_stdout(log):
        gate(suites, listing, 3, run)
    return log.getvalue().splitlines()


# ADR 0013 D395
def width_self_test():
    """A round's process sees both width variables, at the one width script/verify.py sets."""
    width = width_environment()
    names = ["SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH", "AWAAZ_TEST_WIDTH"]
    if sorted(width) != sorted(names) or len(set(width.values())) != 1 \
            or not all(value.isdigit() and int(value) > 0 for value in width.values()):
        return [f"width: script/verify.py sets {width!r}, not both names at one width"]
    code, output, hung = run_round(
        [sys.executable, "-I", "-c",
         f"import os; print(' '.join(os.environ.get(name, '-') for name in {names!r}))"], width)
    seen = output.split()
    if code != 0 or hung or seen != [width[name] for name in names]:
        return [f"width: a round's process saw {seen}, not {[width[name] for name in names]}"]
    return []


def self_test():
    """Checks the gate's own rules. The filter cases check the pattern's shape with Python's
    `re`, which is not Swift's matcher: the old `\\b` filter matches here and matched nothing
    under swift. What swift matches is checked on a Mac (ADR 0014 D95)."""
    problems = []
    pattern = suite_filter(["LinesFollowTests", "CommandTests", "CardTests"])
    for test, wanted in [
            ("AwaazTests.LinesFollowTests/aNudgeWithinTheSlackKeepsFollowing()", True),
            ("AwaazRemoteTests.SocketTests/CommandTests/aFailureExitsWithItsCodeAndOneLine()", True),
            ("AwaazTests.CardTests", True),
            ("AwaazRemoteTests.SocketTests/MeetingsCommandTests/listsTheMeetings()", False),
            ("AwaazTests.AskCardTests/opensOnTheTake()", False),
            ("AwaazTests.CardTestsLive/x()", False),
            ("AwaazTests.CodeRulesTests/noLibraryPrints()", False)]:
        if bool(re.search(pattern, test)) != wanted:
            problems.append(f"the filter's shape: {pattern} {'misses' if wanted else 'matches'} {test}")
    if "\\b" in pattern:
        problems.append(f"the filter {pattern} has a word boundary")
    listing = ("warning: 'awaaz': Invalid Exclude 'Sources/README.md': File not found.\n"
               "AwaazTests.LinesFollowTests/aNudgeWithinTheSlackKeepsFollowing()\n"
               "AwaazTests.MainActorTimeLimitsTests/everySuiteIsTimed()\n"
               "AwaazRemoteTests.SocketTests/CommandTests/aFailureExitsWithItsCodeAndOneLine(failure:outcome:)\n"
               "AwaazWritingTests.DictionaryMatcherTests/accentMisses(text:expected:)\n")
    listed = suites_in(listing)
    wanted = {"LinesFollowTests", "MainActorTimeLimitsTests", "SocketTests", "CommandTests",
              "DictionaryMatcherTests"}
    if listed != wanted:
        problems.append(f"the listing: {sorted(listed)}, not {sorted(wanted)}")
    kept, dropped = requested(["CardTests", "MainActorTimeLimitsTests", "SoakTests"], listed)
    if (kept, dropped) != (["MainActorTimeLimitsTests"], ["CardTests", "SoakTests"]):
        problems.append(f"names in a string: kept {kept}, dropped {dropped}")
    both = ("\u25c7 Suite LinesFollowTests started.\n\u2714 Suite LinesFollowTests passed after 0.1 s.\n"
            "\u2714 Suite ModalLoopTests passed after 6 s.\n"
            "\u2714 Test run with 51 tests in 2 suites passed after 6 seconds.\n")
    suites = ["LinesFollowTests", "ModalLoopTests"]
    for label, output, asked, wanted in [
        ("both suites ran", both, suites, (None, [])),
        ("the filter matched nothing",
         "warning: No matching test cases were run\n", suites,
         ("no test ran: the filter matched none", [])),
        ("zero tests", "\u2714 Test run with 0 tests in 0 suites passed after 0.001 seconds.\n",
         suites, ("no test ran: the filter matched none", [])),
        ("one suite missing", both.replace("ModalLoopTests passed", "OtherTests passed"), suites,
         ("no result for ModalLoopTests", [])),
        ("a suite skipped by its condition",
         "\u279c Suite MeetingSoakTests skipped.\n\u2714 Suite LinesFollowTests passed after 0.1 s.\n"
         "\u2714 Test run with 30 tests in 2 suites passed after 0.1 seconds.\n",
         ["LinesFollowTests", "MeetingSoakTests"], (None, ["MeetingSoakTests"])),
        ("every test of a suite skipped one by one",
         "\u2714 Suite EnclaveKeyCustodyTests passed after 0.01 seconds.\n"
         "\u2714 Test run with 0 tests in 1 suite passed after 0.01 seconds.\n",
         ["EnclaveKeyCustodyTests"], (None, [])),
        ("known limit: a suite with a display name reports under it, so it reads as unrun",
         "\u2714 Suite \"Readable name\" passed after 0.1 s.\n"
         "\u2714 Test run with 3 tests in 1 suite passed after 0.1 seconds.\n",
         ["ReadableTests"], ("no result for ReadableTests", [])),
    ]:
        shown = unrun(output, asked)
        if shown != wanted:
            problems.append(f"{label}: {shown!r}, not {wanted!r}")
    skipping = ("\u279c Suite LiveStreamsTests skipped.\n\u279c Suite MeetingSoakTests skipped.\n"
                "\u2714 Test run with 0 tests in 2 suites passed after 0.001 seconds.\n")
    for label, code, output, asked, wanted in [
        ("a round that exits 0 having matched nothing fails", 0,
         "warning: No matching test cases were run\n", suites,
         ("failed", "no test ran: the filter matched none", [])),
        ("a round that exits 0 with every suite reported passes", 0, both, suites,
         ("passed", None, [])),
        ("a round that exits 1 fails on its code, with no unrun reason", 1,
         "error: Exited with unexpected signal code 11\n", suites, ("failed", None, [])),
        ("a round that exits 1 after every suite reported fails", 1,
         both.replace("LinesFollowTests passed", "LinesFollowTests failed"), suites,
         ("failed", None, [])),
        ("a round in which every suite skipped itself ran nothing", 0, skipping,
         ["LiveStreamsTests", "MeetingSoakTests"],
         ("ran nothing", None, ["LiveStreamsTests", "MeetingSoakTests"])),
    ]:
        shown = round_verdict(code, output, asked)
        if shown != wanted:
            problems.append(f"round: {label}: {shown!r}, not {wanted!r}")
    problems += gate_self_test(both, skipping)
    problems += failed_round_self_test()
    problems += suites_self_test()
    problems += width_self_test()
    for problem in problems:
        print(f"self-test: {problem}")
    print("self-test: passed" if not problems else "self-test: FAILED")
    return 1 if problems else 0


def loaded():
    return [subprocess.Popen(["yes"], stdout=subprocess.DEVNULL)
            for _ in range(HOGS_PER_CORE * (os.cpu_count() or 1))]


# ADR 0013 D395
def width_environment():
    """The width every bundle runs at, from script/verify.py, its one owner, for the rounds
    the gate runs with `swift test` itself. Read once per gate, not once per round."""
    spec = importlib.util.spec_from_file_location(
        "verify", os.path.join(os.path.dirname(os.path.abspath(__file__)), "verify.py"))
    verify = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(verify)
    return verify.width_environment()


def run_round(command, width):
    """Runs one round with a time limit, so a test that hangs under load fails its round with
    what it printed instead of being cut off silently by the job's own limit. The round runs
    with width, the variables that cap how many tests run at once."""
    process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                               text=True, start_new_session=True, env={**os.environ, **width})
    try:
        output, _ = process.communicate(timeout=ROUND_LIMIT)
        return process.returncode, output, False
    except subprocess.TimeoutExpired:
        os.killpg(process.pid, signal.SIGKILL)
        output, _ = process.communicate()
        return 1, output, True


def issues(output):
    """Each issue line with the indented lines under it, which hold the values and messages."""
    found = []
    taking = False
    for line in output.splitlines():
        if " recorded an issue" in line or ": error: -[" in line:
            found.append(line)
            taking = True
        elif taking and line[:1].isspace():
            found.append(line)
        else:
            taking = False
    return found


def whole(rounds, dry_run):
    if dry_run:
        return 0
    started = time.monotonic()
    subprocess.run(["swift", "build", "--build-tests", "--scratch-path", SCRATCH], check=True)
    built = time.monotonic()
    hogs = loaded()
    failed = []
    try:
        for round in range(1, rounds + 1):
            result = subprocess.run(
                ["script/verify.py", "tests", "--force", "--skip", "AwaazUITests"],
                env={**os.environ, "AWAAZ_TESTS_LIMIT": "900"})
            print(f"round {round}: {'passed' if result.returncode == 0 else 'FAILED'}")
            if result.returncode != 0:
                failed.append(round)
    finally:
        for hog in hogs:
            hog.kill()
    print(f"flake gate: build {built - started:.0f} s, {rounds} whole rounds "
          f"{time.monotonic() - built:.0f} s")
    if failed:
        print(f"flake gate: FAILED in rounds {failed}; a test that fails under load is flaky")
        return 1
    print("flake gate: passed every round")
    return 0


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("base", nargs="?")
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--rounds", type=int, default=10)
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    if not args.base:
        parser.error("BASE is needed unless --self-test")
    suites, shared = changed_suites(args.base)
    if shared:
        print(f"flake gate: shared test files changed ({', '.join(shared)}); every test target, "
              "3 rounds")
        return whole(3, args.dry_run)
    if not suites:
        print("flake gate: the pull request adds or changes no test suite")
        return 0
    if args.dry_run:
        print(f"flake gate: {len(suites)} names, {args.rounds} rounds: {', '.join(suites)} "
              "(not yet checked against `swift test list`)")
        return 0
    started = time.monotonic()
    subprocess.run(["swift", "build", "--build-tests", "--scratch-path", SCRATCH], check=True)
    print(f"flake gate: build {time.monotonic() - started:.0f} s")
    listing = subprocess.run(["swift", "test", "list", "--skip-build", "--scratch-path", SCRATCH],
                             capture_output=True, text=True, check=True).stdout
    width = width_environment()
    hogs = loaded()
    try:
        return gate(suites, listing, args.rounds, lambda pattern: run_round(
            ["swift", "test", "--skip-build", "--scratch-path", SCRATCH, "--filter", pattern],
            width))
    finally:
        for hog in hogs:
            hog.kill()


if __name__ == "__main__":
    sys.exit(main())
