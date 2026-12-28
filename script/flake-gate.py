#!/usr/bin/env -S python3 -I
"""Runs the test suites a pull request adds or changes ten times under load, and fails on any
failure (ADR 0013 D393). The suites are read from the code of each Swift file under `Tests/` the
pull request adds or changes, its strings and comments left out: every type named `...Tests` it
declares, and every one it extends with something of its own, a test or a helper. An extension
that only nests suites asks for those, not for every suite in the outer one. The suites of other
test files that name a changed suite run too, since they use its helpers. The UI snapshots, whose
references match only the Mac that recorded them, and the end-to-end tests, which need the built
app, are left out. When the pull request changes a shared test file (one that declares no suite: a
fake, a rig, a fixture), the suites that can reach what it declares run three times (ADR 0013
D456). When the gate cannot tell which those are (anything in `Tests/AwaazTestSupport`, a file
whose braces it cannot balance, or a declaration used without being named), every test target but
the UI snapshots runs three times instead. The machine is kept busy with two processes per core for every round, the load
main passes ten times out of ten, and each round runs at most as many tests at once as
script/verify.py asks of every bundle (ADR 0013 D395), so a test that assumes how fast the
machine is fails here, before it lands. A suite whose own files can only read source, naming
only types from a short allowed list and calling no clock, wait, lock, process, random or
file-writing function, runs in the first round only (ADR 0013 D419), since every round would
read the same files.

A round passes only once every suite asked for reported a result (ADR 0014 D95): a test bundle
exits 0 when its filter matches nothing. A suite skipped by its own condition counts as a result and
is named in the log. The names asked for are only those `swift test list` shows as a suite, and
the gate fails if none is left. When every suite asked for skips itself here, as the soak and live
audio suites do on CI, nothing can run: the gate stops after the first round and passes, saying it
ran nothing.

Each round runs the test bundle of every target that holds a suite asked for, straight from the
build as script/verify.py runs it, so the gate sees how the process itself ended (ADR 0014 D124).
A failed round says it: every test passed but the process exited with a status or a signal, or it
ended before its run did and in which test, with every line of its output that names an error, a
signal or a crash, and for a crash signal the crash report of that process, found by its pid and
copied beside the round logs in .build-verify/flake-gate-logs. Such a round fails the gate as a
bug to fix, or, after a SIGKILL, as a kill from outside, maybe the system's; a round in which a
test failed is still named flaky. A bundle that exits 69, Swift Testing's code for a filter that
matched no test, counts as 0, so D95 says which suite has no result.

Usage: script/flake-gate.py BASE [--rounds N] [--dry-run]
       script/flake-gate.py --self-test
"""
import argparse
import contextlib
import functools
import importlib.util
import io
import json
import os
import pathlib
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ci_only  # noqa: E402
import registries  # noqa: E402

TESTS = re.compile(r"@Test\b|@Suite\b|\bXCTestCase\b")
LEFT_OUT = ("Tests/AwaazUITests/", "Tests/AwaazE2ETests/")
SCRATCH = os.environ.get("AWAAZ_SCRATCH_PATH", ".build-verify")
ROUND_LIMIT = 15 * 60
# ADR 0014 D124
LOGS = os.path.join(SCRATCH, "flake-gate-logs")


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


# ADR 0013 D456
SHARED_ROUNDS = 3
UNTRACED = re.compile(
    r"\boperator\b|\bprecedencegroup\b|\bmacro\b|@_\w+|\bfunc\s+[^\w\s`]|@objc\b"
    r"|\b(?:ExpressibleBy|TestScoping|TestTrait|SuiteTrait|XCTestObservation)\w*|\bimport\s+XCTest\b")
DECLARATION = re.compile(
    r"\b(struct|class(?!\s+(?:func|var|let|subscript)\b)|enum|actor|protocol|extension|typealias"
    r"|func|var|let|case|init|subscript"
    r"|associatedtype)\b[ \t]*(`?[A-Za-z_][\w.]*`?)?|([{}()\[\],])")
TYPES = {"struct", "class", "enum", "actor", "protocol"}
WORD = re.compile(r"\w+")
CALLED_UNNAMED = re.compile(r"callAsFunction|appendInterpolation|build[A-Z]\w*|make\w*Iterator"
                            r"|wrappedValue|projectedValue|hash|encode|description|next")


# ADR 0013 D456
@functools.cache
def app_types():
    """The types Sources declares that are not protocols, and the two of Swift's own that the
    tests extend. A protocol's extension can give a type
    a method that nothing using it names."""
    kinds = {"AsyncStream": {"struct"}, "UInt8": {"struct"}}
    for folder, _, files in os.walk("Sources"):
        for file in files:
            if file.endswith(".swift"):
                with open(os.path.join(folder, file), encoding="utf-8") as source:
                    for kind, name in re.findall(
                            r"\b(struct|class|enum|actor|protocol)\s+([A-Z]\w*)", source.read()):
                        kinds.setdefault(name, set()).add(kind)
    return {name for name, found in kinds.items() if "protocol" not in found}


# ADR 0013 D456
def declared_names(text, own, concrete):
    """The names through which code in another file can first reach what a shared test file
    declares: its outermost types, functions and values, and the members it adds in an extension
    of a type outside own, the outermost types its test target declares, with that type's name. A
    member of its own type is reached through a value of that type, which some file on the way had
    to name. None when a use need not name anything: an operator, a macro, a member Swift calls by
    itself, a conformance or an initializer added to another type, any extension of a type not in
    concrete, which may be a protocol, several values bound in one declaration, or a declaration
    the reader cannot place."""
    code = code_only(text)
    if UNTRACED.search(code):
        return None
    names, stack, pending, last = set(), [], None, None
    for token in DECLARATION.finditer(code):
        keyword, name, bracket = token.groups()
        if bracket == ",":
            if last in ("var", "let") and all(each == "foreign" for each in stack):
                return None
            continue
        if bracket:
            if bracket == "{":
                stack.append(pending or "body")
                pending = None
            elif bracket in "([":
                stack.append(bracket)
            elif not stack or (stack.pop() in "([") != (bracket in ")]"):
                return None
            continue
        if any(each != "foreign" for each in stack):
            continue
        last = keyword
        before = re.split(r"[\n;}]", code[:token.start()])[-1]
        head = code[token.end():code.find("{", token.end()) if "{" in code[token.end():] else None]
        if keyword == "extension":
            if name is None or ":" in head:
                return None
            pending = "own" if name.split(".")[0] in own else "foreign"
            if pending == "foreign" and name.split(".")[-1] not in concrete:
                return None
            names.add(name.split(".")[0 if pending == "own" else -1])
            continue
        if keyword in ("init", "subscript") or name is None:
            return None
        if stack and CALLED_UNNAMED.fullmatch(name):
            return None
        if keyword in TYPES:
            pending = "own"
        if re.search(r"\b(?:private|fileprivate)\b(?!\s*\()", before):
            continue
        names.add(name.strip("`"))
    return None if stack else names


# ADR 0013 D456
def unfiltered_test(text):
    """Whether a test in the file is in no type named `...Tests`, so that no filter the gate
    writes from suites_of's names would run it."""
    stack, pending = [], None
    for keyword, name, test, member, brace in TOKEN.findall(code_only(text)):
        if test:
            if not any(each and each.endswith("Tests") for each in stack):
                return True
        elif keyword and not name[0].islower():
            pending = name.split(".")[-1]
        elif brace == "{":
            stack.append(pending)
            pending = None
        elif brace and stack:
            stack.pop()
    return False


# ADR 0013 D456
def reached(shared, files, concrete=None):
    """The suites that can reach what the shared test files declare, or None when that cannot be
    told. A test file of the same target that names one of the declared names reaches it; a test
    target cannot see another's files. What each file on the way declares is followed in turn, a
    suite's file included, since other suites use its helpers, until no file is added. Names are
    matched as words, so a chance match adds a suite and never drops one. Each shared file must
    reach a suite of its own, so one that reaches none is not hidden by another."""
    suites = set()
    for path in shared:
        found = reached_from(path, files, app_types() if concrete is None else concrete)
        if not found:
            return None
        suites |= found
    return suites


# ADR 0013 D456
def reached_from(start, files, concrete):
    """reached for one shared file; an empty set when no suite names what it declares."""
    if start.startswith("Tests/AwaazTestSupport/"):
        return None
    target = start.split("/")[1]
    files = {path: text for path, text in files.items() if path.split("/")[1] == target}
    code = {path: code_only(text) for path, text in files.items()}
    words = {path: set(WORD.findall(with_interpolations(text))) | set(re.findall(r"`(\w+)`", text))
             for path, text in files.items()}
    own = {name for text in code.values() for name in re.findall(
        r"^(?:\S[^\n{]*?\b)?(?:struct|class|enum|actor|protocol)[ \t]+([A-Z]\w*)", text, re.M)}
    found, pending, suites = {start}, [start], set()
    while pending:
        path = pending.pop()
        mine, names = suites_of(files[path]), declared_names(files[path], own, concrete)
        if mine is None or names is None:
            return None
        if TESTS.search(code[path]):
            if not mine or unfiltered_test(files[path]):
                return None
            suites |= mine
            names = names | mine
        elif not names:
            return None
        for other in files:
            if other not in found and names & words[other]:
                found.add(other)
                pending.append(other)
    return suites


SCAN_IMPORTS = {"Foundation", "Testing"}
IMPORT = re.compile(
    r"^[ \t]*(?:@\w+[ \t]+)*import[ \t]+(?:(?:struct|class|enum|protocol|typealias|func|var|let)[ \t]+)?"
    r"(\w+)", re.M)
IMPORT_LINE = re.compile(r"^[ \t]*(?:@\w+[ \t]+)*import\b.*$", re.M)
# ADR 0013 D419
SCAN_TYPES = {
    "AnyRegexOutput", "Array", "Bool", "Character", "Dictionary", "Double", "Equatable", "Error",
    "Hashable", "Int", "Optional", "Range", "Regex", "Self", "Sendable", "Set", "String",
    "Substring", "UInt8", "UTF8",
    "CharacterSet", "FileManager", "URL",
    "Comment", "Issue", "SourceLocation", "Suite", "Tag", "Test",
    "CodeComment", "CommentLexer", "CommentRule", "Lexed", "SourceScan"}
TYPE_NAME = re.compile(r"(?<![\w.$])([A-Z]\w*)")
OWN_TYPE = re.compile(r"\b(?:struct|enum|protocol|typealias)\s+([A-Za-z_]\w*)")
GENERIC = re.compile(r"\b(?:func|struct|enum)\s+\w+\s*<([^>]*)>")
UNSAFE = re.compile(
    r"\b(?:async|await|actor|lazy|deinit|timeLimit|confirmation|temporaryDirectory)\b"
    r"|@unchecked\b|\bnonisolated\s*\(\s*unsafe\b|\bclass\s+(?!func\b|var\b|let\b)\w"
    r"|\b(?:static|class)\s+(?:[\w()]+\s+)*var\s+\w+\s*(?::[^={\n]*)?(?:=|\n)"
    r"|^(?:(?:private|fileprivate|internal|public|nonisolated)\s+)*var\b"
    r"|(?<![\w.])(?:sleep|usleep|nanosleep|system|popen|fork|exec\w*|time|getenv|setenv|unsetenv"
    r"|rand|drand48|posix_\w+|pthread_\w+|os_\w+|dispatch_\w+|mach_\w+|clock_\w+)\s*\("
    r"|\b(?:os|pthread|mach|dispatch|clock)_\w+"
    r"|\b(?:random|arc4random|shuffle)\w*\s*\("
    r"|\b(?:write|createFile|createDirectory|removeItem|moveItem|copyItem|replaceItem|trashItem"
    r"|setAttributes)\s*\("
    r"|\bURL\s*\(\s*string\s*:", re.M)
DECLARED = re.compile(r"\b(?:struct|class|enum|actor|extension)\s+[A-Za-z_]")


def interpolated(text, at, end):
    """The string literal from at to end blanked, the code in its interpolations `\\( )` kept."""
    kept = list(re.sub(r"[^\n]", " ", text[at:end]))
    opening = re.compile(r'(#*)("""|")').match(text, at)
    if not opening:
        return "".join(kept)
    escape = "\\" + "#" * len(opening.group(1))
    at = opening.end()
    while at < end:
        if not text.startswith(escape, at):
            at += 1
            continue
        at += len(escape)
        if not text.startswith("(", at):
            at += 1
            continue
        close = code_end(text, at + 1, ")")
        inner = with_interpolations(text[at + 1:close - 1])
        start = at + 1 - (end - len(kept))
        kept[start:start + len(inner)] = inner
        at = close
    return "".join(kept)


def with_interpolations(text):
    """code_only, but the code inside each string's interpolations kept, so a call there is read
    as the code it is."""
    parts = []
    at = done = 0
    while at < len(text):
        end = literal_end(text, at) if text[at] in '/"#`' else None
        if end is None:
            at += 1
            continue
        parts += [text[done:at], interpolated(text, at, end)]
        at = done = end
    parts.append(text[done:])
    return "".join(parts)


# ADR 0013 D419
def source_scan(text, scans=frozenset()):
    """Whether a test file can only be a source scan, whose result is a function of the files it
    reads. An allow-list for what it names: it imports nothing but Foundation and Testing, so
    neither the app nor the test rigs; every type it declares or extends is a nonisolated struct
    or enum, off the main actor the test target defaults to; and every type its code names,
    interpolations included, is one it declares, one of SCAN_TYPES, values, the file system's
    reading side, Testing's own and the repo's source scan helpers, or a suite in scans. A deny-list for the calls,
    too many to list as allowed: its code, interpolations included, makes no async call, keeps
    no stored static or global var, no class, actor or unchecked state, and calls no C clock,
    sleep, lock, thread, process, environment, random or file-writing function. These checks
    cover the suite's own files; the helpers it calls are taken on trust. Such a file gives the
    same answer on every round, so one round under load shows all ten would."""
    code = with_interpolations(text)
    if set(IMPORT.findall(code)) - SCAN_IMPORTS or UNSAFE.search(code):
        return False
    named = TYPE_NAME.findall(IMPORT_LINE.sub("", code))
    own = set(OWN_TYPE.findall(code)) | {
        name.split(":")[0].strip() for group in GENERIC.findall(code) for name in group.split(",")}
    if set(named) - SCAN_TYPES - own - set(scans):
        return False
    return all("nonisolated" in code[code.rfind("\n", 0, found.start()) + 1:found.start()]
               for found in DECLARED.finditer(code))


# ADR 0013 D419
def scan_suites(files):
    """The suites every file that declares or extends them is a source scan, so a suite with a
    test or a helper in any of its own files that can depend on timing is not one. A file may
    name another suite, for its helpers, only when that suite is a scan too: the scans shrink
    until none names a suite that is not one. A helper type it calls from another file that is
    not a suite is not traced."""
    found = [(suites_of(text) or set(), text) for text in files.values()]
    scans = set().union(*(suites for suites, _ in found))
    while True:
        timed = set().union(*(suites for suites, text in found if not source_scan(text, scans)))
        if not scans & timed:
            return scans
        scans -= timed


# ADR 0014 D125
def lint_list(path, text):
    """Whether a test file holds nothing but the lint's reviewed lists, which no test reads."""
    lists = {registry.path for registry in registries.REGISTRIES}
    return path in lists and not re.search(r"@Test\b|\bfunc\b|(?<!\.)\binit\b|#expect|#require",
                                           code_only(text))


def changed_suites(base):
    names = subprocess.run(
        ["git", "diff", "--name-only", "--diff-filter=AMR", f"{base}...HEAD", "--", "Tests/"],
        capture_output=True, text=True, check=True).stdout.split()
    files = test_files()
    names = [name for name in names if not lint_list(name, files.get(name, ""))]
    return suites_asked(names, files)


def suites_asked(names, files, concrete=None):
    """The suites the changed files ask for, the shared files among them that cannot be traced to
    suites, the suites asked for that are source scans (ADR 0013 D419), and those asked for only
    because a changed shared file reaches them (ADR 0013 D456)."""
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
    traced = reached(shared, files, concrete) if shared else set()
    if traced:
        print(f"flake gate: shared test files changed ({', '.join(shared)}), which reach "
              f"{len(traced)} suites")
        shared = []
    using = users(suites, files, changed) - suites
    if using and not shared:
        print(f"flake gate: also {', '.join(sorted(using))}, which name a changed suite")
    asked = suites | using
    few = (traced or set()) - asked
    asked |= few
    return sorted(asked), shared, sorted(asked & scan_suites(files)), sorted(few)


# ADR 0013 D393
HOGS_PER_CORE = 2


def suite_filter(suites):
    """The `swift test` filter for these suites. Swift Testing matches it against each test's
    id, as in AwaazTests.LinesFollowTests/aNudgeWithinTheSlackKeepsFollowing() or, nested,
    AwaazRemoteTests.SocketTests/CommandTests/aFailureExitsWithItsCodeAndOneLine(failure:outcome:).
    A `\\b` in it matched nothing there, so every round ran no test and passed. Each name sits
    between the id's separators, so CommandTests does not also run MeetingsCommandTests."""
    return f"(?:^|[./])(?:{'|'.join(re.escape(suite) for suite in suites)})(?:/|$)"


LISTED = re.compile(r"^(\w+)\.([\w/]+)/[^/(\s]+\(")


def suites_in(listing):
    """Every suite name in `swift test list` output: each part of an id between the module and
    the test, so an outer suite and the one nested in it both count."""
    names = set()
    for line in listing.splitlines():
        match = LISTED.match(line)
        if match:
            names.update(match.group(2).split("/"))
    return names


# ADR 0014 D124
def targets_of(listing, suites):
    """The test targets whose bundles hold a suite asked for: the module each id in `swift test
    list` output starts with."""
    found = set()
    for line in listing.splitlines():
        match = LISTED.match(line)
        if match and set(suites) & set(match.group(2).split("/")):
            found.add(match.group(1))
    return sorted(found)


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
    a test bundle exits 0 when its filter matches nothing. A round that exits otherwise fails on
    its code, and failed_round says how the process ended, not a reason of this verdict's."""
    why, skipped = unrun(output, suites)
    if code != 0:
        return "failed", None, skipped
    if why:
        return "failed", why, skipped
    if skipped and len(skipped) == len(suites):
        return "ran nothing", None, skipped
    return "passed", None, skipped


# ADR 0014 D95
def gate(changed, listing, rounds, run, crashes=None, once=(), few=()):
    """Runs the changed names that `swift test list` shows as a suite, rounds times, each round
    through run(pattern, target) for every test target that holds one, which returns the bundle's
    exit status, negative for a signal, its output and whether it hung, and returns the gate's
    exit code. A bundle that exits NO_TESTS, as Swift Testing does when its filter matched no
    test and `swift test` took as no failure, counts as 0, so D95 says which suite has no result.
    crashes(target, status, since), when given, names the crash report of a bundle a crash signal
    ended. It fails when no name is left, since nothing would run. When every suite asked for
    skips itself here, it stops after the first round and passes, saying it ran nothing. The
    suites in once, source scans (ADR 0013 D419), run in the first round only; the rest run every
    round, and when none is left the gate stops after the first round. The suites in few, those a
    changed shared file reaches (ADR 0013 D456), run in the first SHARED_ROUNDS rounds."""
    suites, dropped = requested(changed, suites_in(listing))
    if dropped:
        print(f"flake gate: not a suite in `swift test list`, left out: {', '.join(dropped)}")
    if not suites:
        print("flake gate: FAILED: no name the pull request changes is a suite `swift test list` "
              "shows, so there is nothing to run")
        return 1
    print(f"flake gate: {len(suites)} suites, {rounds} rounds: {', '.join(suites)}")
    timed = [suite for suite in suites if suite not in once]
    if len(timed) < len(suites):
        print(f"    source scans, 1 round (ADR 0013 D419): "
              f"{', '.join(suite for suite in suites if suite in once)}")
    lasts = {suite: 1 if suite in once else min(rounds, SHARED_ROUNDS) if suite in few else rounds
             for suite in suites}
    reach = [suite for suite in timed if suite in few]
    if reach:
        print(f"    reached from a shared file, {min(rounds, SHARED_ROUNDS)} rounds (ADR 0013 "
              f"D456): {', '.join(reach)}")
    nothing = verify_script().NO_TESTS
    started = time.monotonic()
    failed, died, killed = [], [], []
    done = 0
    for round in range(1, max(lasts.values()) + 1):
        asked = [suite for suite in suites if lasts[suite] >= round]
        targets, pattern = targets_of(listing, asked), suite_filter(asked)
        done = round
        began = time.time()
        ran = [(target, 0 if status == nothing else status, each, stuck)
               for target in targets for status, each, stuck in [run(pattern, target)]]
        output = "".join(each for _, _, each, _ in ran)
        hung = any(stuck for _, _, _, stuck in ran)
        code = next((status for _, status, _, _ in ran if status), 0)
        verdict, why, skipped = round_verdict(code, output, asked)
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
            shown, tested, broke, stopped = failed_round(ran, output, why, crashes, began)
            if tested or not (broke or stopped):
                failed.append(round)
            if broke:
                died.append(round)
            if stopped:
                killed.append(round)
            for line in shown:
                print(f"    {line[:300]}")
    print(f"flake gate: {done} rounds {time.monotonic() - started:.0f} s")
    if failed:
        print(f"flake gate: FAILED in rounds {failed}; a test that fails under load is flaky")
    if died:
        print(f"flake gate: FAILED in rounds {died}; the test process did not exit cleanly, "
              "which is a bug to fix, not a flaky test")
    if killed:
        print(f"flake gate: FAILED in rounds {killed}; something killed the test process "
              "(SIGKILL), possibly the system under memory pressure, not a test")
    if failed or died or killed:
        return 1
    print("flake gate: passed every round")
    return 0


# ADR 0014 D124
NOTICED = re.compile(r"\berror: |(?i:fatal error)|\bsignal (?:code )?\d+|\bcrashed\b")
NOTICED_SHOWN = 20


# ADR 0014 D124
def failed_round(ran, output, why, crashes, began):
    """What a failed round prints, whether a test failed in it, whether its test process exited
    badly, and whether something killed it (SIGKILL). ran holds each bundle's (target, status,
    output, hung). First why the gate failed a round that exited 0; how each bundle ended when
    that is not how a failed run ends, as script/verify.py says it; every line of the whole output
    naming an error, a signal or a crash, wherever it is; the crash report of each bundle a crash
    signal ended; then each issue, or the end of the output when it names none."""
    verify = verify_script()
    shown = [why] if why else []
    broke = stopped = False
    for target, status, text, stuck in ran:
        said = verify.ending(status, text) if status and not stuck else None
        if said:
            shown.append(f"{target}: {said}")
            stopped = stopped or status == -signal.SIGKILL
            broke = broke or status != -signal.SIGKILL
    tail = issues(output) or output.splitlines()[-40:]
    noticed = [line for line in output.splitlines() if NOTICED.search(line) and line not in tail]
    shown += noticed[:NOTICED_SHOWN]
    if len(noticed) > NOTICED_SHOWN:
        shown.append(f"... {len(noticed) - NOTICED_SHOWN} more lines naming an error, a signal "
                      "or a crash")
    for target, status, _, stuck in ran if crashes else []:
        if not stuck and verify.crash_signal(status):
            shown += crashes(target, status, began)
    tested = bool(issues(output)) or any(verdict == "failed"
                                         for _, verdict in verify.SUMMARY.findall(output))
    return shown + tail[:120], tested, broke, stopped


def suites_self_test():
    """Which suites a changed file asks for, on Swift shaped like the repo's tests."""
    problems = []
    listed = "nonisolated struct IdleFreeTests {\n    static let loops = [\"func a()\": .init([], \"b\")]\n}\n"
    path = "Tests/AwaazTests/IdleFreeTests.swift"
    for label, name, text, wanted in [
        ("a file with only the lint's lists runs nothing", path, listed, True),
        ("a list beside a helper runs", path, listed.replace("}\n", "    static func b() {}\n}\n"), False),
        ("a list beside a test runs", path, listed.replace("}\n", "    @Test(arguments: x) }\n"), False),
        ("a file the lint reads no list from runs", "Tests/AwaazTests/Fake.swift", listed, False),
    ]:
        if lint_list(name, text) != wanted:
            problems.append(f"lint lists: {label}: {not wanted}, not {wanted}")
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


# ADR 0013 D456
def reached_self_test(both):
    """Which suites a changed shared file reaches, when the gate must not guess, and how many
    rounds each suite gets."""
    problems = []
    fake = "final class FakeClock {\n    func tick() {}\n    struct State { var at = 0 }\n}\n"
    files = {
        "Tests/R/FakeClock.swift": fake,
        "Tests/R/FakeClock+More.swift": "extension FakeClock {\n    func tock() {}\n}\n",
        "Tests/R/Rig.swift": "struct Rig {\n    let time = FakeClock()\n}\n",
        "Tests/R/Devices.swift": "extension AudioDevice {\n    static let desk = AudioDevice()\n}\n",
        "Tests/R/DirectTests.swift": "struct DirectTests {\n    @Test func a() { FakeClock().tick() }\n}\n",
        "Tests/R/RigTests.swift": "struct RigTests {\n    struct Kit {}\n    @Test func b() { _ = Rig() }\n}\n",
        "Tests/R/HelperTests.swift": "struct HelperTests {\n    @Test func c() { _ = RigTests.Kit() }\n}\n",
        "Tests/R/DeviceTests.swift": "struct DeviceTests {\n    @Test func d() { pick(.desk) }\n}\n",
        "Tests/R/QuietTests.swift": "struct QuietTests {\n    // FakeClock\n    let s = \"FakeClock\"\n    @Test func e() {}\n}\n",
        "Tests/Other/FarTests.swift": "struct FarTests {\n    @Test func f() { FakeClock().tick() }\n}\n",
    }
    clock = {"DirectTests", "RigTests", "HelperTests"}
    for label, changed, extra, wanted in [
        ("a fake reaches suites directly, through a rig, and through a suite's helper",
         "Tests/R/FakeClock.swift", {}, clock),
        ("an extension of a shared type reaches that type's suites",
         "Tests/R/FakeClock+More.swift", {}, clock),
        ("a member added to an app type reaches the suites that name it",
         "Tests/R/Devices.swift", {}, {"DeviceTests"}),
        ("a file nothing names is not traced", "Tests/R/Lost.swift",
         {"Tests/R/Lost.swift": "struct Lost {}\n"}, None),
        ("a default method added to an app protocol is not traced", "Tests/R/Read.swift",
         {"Tests/R/Read.swift": "extension Reader {\n    func read() -> Int { 1 }\n}\n"}, None),
        ("a member Swift calls by itself is not traced", "Tests/R/Call.swift",
         {"Tests/R/Call.swift": "extension AudioDevice {\n    func callAsFunction() {}\n}\n"}, None),
        ("an app type sharing a nested test type's name is still an app type", "Tests/R/Desk.swift",
         {"Tests/R/Desk.swift": "extension State {\n    static let desk = State()\n}\n"},
         clock | {"DeviceTests"}),
        ("an extension of a suite with traits is the target's own", "Tests/R/FakeClock.swift",
         {"Tests/R/BaseTests.swift": "@Suite(.serialized, .timeLimit(.minutes(1))) struct BaseTests {}\n",
          "Tests/R/MoreTests.swift": "extension BaseTests {\n    struct MoreTests {\n"
          "        @Test func k() { FakeClock() }\n    }\n}\n"}, clock | {"BaseTests", "MoreTests"}),
        ("a member of an app type reaches a suite that names only the type", "Tests/R/Read.swift",
         {"Tests/R/Read.swift": "extension AudioDevice {\n    func read() {}\n}\n",
          "Tests/R/KindTests.swift": "struct KindTests {\n    @Test func g() { go(AudioDevice()) }\n}\n"},
         {"DeviceTests", "KindTests"}),
        ("a suite not named Tests is not traced", "Tests/R/FakeClock.swift",
         {"Tests/R/Bench.swift": "struct Bench {\n    @Test func h() { FakeClock() }\n}\n"}, None),
        ("a test outside any suite is not traced", "Tests/R/FakeClock.swift",
         {"Tests/R/LooseTests.swift": "struct LooseTests {}\n@Test func i() { FakeClock() }\n"}, None),
        ("a suite not named Tests beside one that is, is not traced", "Tests/R/FakeClock.swift",
         {"Tests/R/MixedTests.swift": "struct MixedTests {\n    @Test func l() {}\n}\n"
          "@Suite struct Bench {\n    @Test func m() { FakeClock() }\n}\n"}, None),
        ("a suite inside one named Tests is traced to the outer one", "Tests/R/FakeClock.swift",
         {"Tests/R/OuterTests.swift": "struct OuterTests {\n    struct Inner {\n"
          "        @Test func n() { FakeClock() }\n    }\n}\n"}, clock | {"OuterTests"}),
        ("a class member added to an app type reaches the suites that name it", "Tests/R/Desk.swift",
         {"Tests/R/Desk.swift": "extension AudioDevice {\n    class var desk: Int { 1 }\n"
          "    class func shelf() {}\n}\n",
          "Tests/R/ShelfTests.swift": "struct ShelfTests {\n    @Test func o() { pick(.shelf()) }\n}\n"},
         {"DeviceTests", "ShelfTests"}),
        ("a value bound on the next line is not traced", "Tests/R/Two.swift",
         {"Tests/R/Two.swift": "let one = make(\n    1), two = 2\n"}, None),
        ("a private type does not hide the one after it", "Tests/R/Pair.swift",
         {"Tests/R/Pair.swift": "private struct A {}; struct Desk {}\n",
          "Tests/R/PairTests.swift": "struct PairTests {\n    @Test func j() { `Desk`() }\n}\n"},
         {"PairTests"}),
        ("a file in AwaazTestSupport is not traced", "Tests/AwaazTestSupport/Wait.swift",
         {"Tests/AwaazTestSupport/Wait.swift": "func wait() {}\n"}, None),
        ("a conformance added to an app type is not traced", "Tests/R/Same.swift",
         {"Tests/R/Same.swift": "extension AudioDevice: Marked {}\n"}, None),
        ("an initializer added to an app type is not traced", "Tests/R/Made.swift",
         {"Tests/R/Made.swift": "extension AudioDevice {\n    init(a: Int) { self.init() }\n}\n"}, None),
        ("an operator is not traced", "Tests/R/Plus.swift",
         {"Tests/R/Plus.swift": "func + (a: Lost, b: Lost) -> Lost { a }\n"}, None),
        ("values bound together are not traced", "Tests/R/Two.swift",
         {"Tests/R/Two.swift": "let one = 1, two = 2\n"}, None),
        ("a suite trait is not traced", "Tests/R/Turn.swift",
         {"Tests/R/Turn.swift": "struct Turn: SuiteTrait {}\n"}, None),
        ("braces that do not balance are not traced", "Tests/R/Half.swift",
         {"Tests/R/Half.swift": "struct Half {\n"}, None),
        ("a file with nothing another file can name is not traced", "Tests/R/None.swift",
         {"Tests/R/None.swift": "private struct Hidden {}\n"}, None),
        ("a file on the way that cannot be traced stops the trace", "Tests/R/FakeClock.swift",
         {"Tests/R/Bad.swift": "extension FakeClock: Marked {}\nextension Int: Marked {}\n"}, None),
    ]:
        found = reached([changed], {**files, **extra}, {"AudioDevice", "State"})
        if found != wanted:
            problems.append(f"reached: {label}: {found}, not {wanted}")
    with contextlib.redirect_stdout(io.StringIO()):
        asked = suites_asked(["Tests/R/FakeClock.swift", "Tests/R/DirectTests.swift"], files)
        lost = suites_asked(["Tests/R/FakeClock.swift", "Tests/R/Lost.swift"],
                            {**files, "Tests/R/Lost.swift": "struct Lost {}\n"})
    if asked[:2] != (sorted(clock), []) or asked[3] != ["HelperTests", "RigTests"]:
        problems.append(f"reached: a changed suite beside a changed fake: {asked}")
    if lost[1] != ["Tests/R/FakeClock.swift", "Tests/R/Lost.swift"]:
        problems.append(f"reached: a shared file that reaches no suite was let through: {lost}")
    listing = ("AwaazTests.LinesFollowTests/a()\nAwaazTests.ModalLoopTests/b()\n")
    ran = []

    def run(pattern, target):
        ran.append([suite for suite in ("LinesFollowTests", "ModalLoopTests") if suite in pattern])
        return 0, both, False
    with contextlib.redirect_stdout(io.StringIO()):
        code = gate(["LinesFollowTests", "ModalLoopTests"], listing, 5, run, few=["ModalLoopTests"])
    if code or ran != [["LinesFollowTests", "ModalLoopTests"]] * 3 + [["LinesFollowTests"]] * 2:
        problems.append(f"reached: rounds: exit {code}, {ran}")
    return problems


# ADR 0013 D419
def scans_self_test():
    """Which suites run once as source scans, and that the gate runs them in the first round only
    while every other suite asked for runs every round."""
    problems = []
    scan = ("import Foundation\nimport Testing\n\n@Suite nonisolated struct ScanTests {\n"
            "    static let said = \"await Task.sleep(for: .seconds(1)) // Date()\"\n"
            "    static let shown = \"\\(SourceScan.files().count) files\"\n"
            "    // DispatchQueue.main.async { }\n"
            "    static var sleep: Regex<AnyRegexOutput> { SourceScan.regex(#\"sleep\\(\"#) }\n"
            "    @Test func everyFileIsRead() throws {\n"
            "        var read: [String: Int] = [:]\n"
            "        for file in SourceScan.files() { read[file] = try SourceScan.text(of: file).count }\n"
            "        #expect(read.count == SourceScan.files().count)\n"
            "    }\n}\n")
    if not source_scan(scan):
        problems.append("scans: a file that only reads source, its clock and waits in strings, "
                        "comments and member names, is not a scan")
    body = "    @Test func everyFileIsRead() throws {\n"

    def line(code):
        return scan.replace(body, body + f"        {code}\n")
    for label, text in [
        ("an app import", scan.replace("import Testing\n", "import Testing\n@testable import Awaaz\n")),
        ("the test rigs", scan.replace("import Testing\n", "import Testing\nimport AwaazTestSupport\n")),
        ("a suite on the main actor", scan.replace("@Suite nonisolated struct", "@Suite struct")),
        ("a nested type on the main actor",
         scan.replace(body, "    struct Helper {}\n" + body)),
        ("an async test", scan.replace("func everyFileIsRead() throws", "func everyFileIsRead() async throws")),
        ("a task", line("Task { }")),
        ("a clock read", line("_ = Date()")),
        ("a sleep call", line("sleep(1)")),
        ("a child process", line("_ = Process()")),
        ("a dispatch queue", line("DispatchQueue.main.sync {}")),
        ("a time limit", scan.replace("@Test func", "@Test(.timeLimit(.minutes(1))) func")),
        ("a lock", line("let lock = NSLock()")),
        ("a dispatch wall time", line("_ = DispatchWallTime.now()")),
        ("a dispatch source", line("_ = DispatchSource.makeTimerSource()")),
        ("a dispatch work item", line("_ = DispatchWorkItem {}")),
        ("a pthread call", line("_ = pthread_self()")),
        ("an unfair lock", line("var lock = os_unfair_lock()")),
        ("a condition", line("_ = NSCondition()")),
        ("a recursive lock", line("_ = NSRecursiveLock()")),
        ("a mach clock", line("_ = mach_absolute_time()")),
        ("a C clock", line("clock_gettime(CLOCK_MONOTONIC, &now)")),
        ("the time of day", line("_ = time(nil)")),
        ("a URL session", line("_ = URLSession.shared")),
        ("a data read", line("_ = try Data(contentsOf: URL(filePath: \"/a\"))")),
        ("a shell call", line("_ = system(\"true\")")),
        ("a spawned process", line("posix_spawn(&pid, \"/bin/true\", nil, nil, nil, nil)")),
        ("the temporary directory", line("_ = FileManager.default.temporaryDirectory")),
        ("a file write", line("try \"a\".write(to: URL(filePath: \"/a\"), atomically: true, encoding: .utf8)")),
        ("a created file", line("_ = FileManager.default.createFile(atPath: \"/a\", contents: nil)")),
        ("a random number", line("_ = Int.random(in: 0..<9)")),
        ("an environment read", line("_ = getenv(\"HOME\")")),
        ("a network address", line("_ = try String(contentsOf: URL(string: \"https://example.com\")!)")),
        ("a notification", line("_ = NotificationCenter.default")),
        ("unsafe nonisolated state", scan.replace(body, "    nonisolated(unsafe) static let x = [1]\n" + body)),
        ("a stored static var", scan.replace(body, "    static var count = 0\n" + body)),
        ("a stored static var with a type", scan.replace(body, "    static var count: Int\n" + body)),
        ("a stored global var", scan + "var calls = 0\n"),
        ("a class suite", scan.replace("@Suite nonisolated struct", "@Suite nonisolated final class")),
        ("an unchecked sendable", scan + "nonisolated struct Box: @unchecked Sendable {}\n"),
        ("a clock read inside a string's interpolation", line("_ = \"\\(Date())\"")),
        ("a sleep inside a raw string's interpolation", line("_ = #\"\\#(sleep(1))\"#")),
        ("a module-qualified sleep", line("Foundation.sleep(1)")),
    ]:
        if source_scan(text):
            problems.append(f"scans: a file with {label} counts as a scan")
    files = {"Tests/A/ScanTests.swift": scan,
             "Tests/A/ScanTests+Wait.swift": "import Testing\n\nextension ScanTests {\n"
                                             "    @Test func waits() async {}\n}\n",
             "Tests/A/OtherTests.swift": scan.replace("ScanTests", "OtherTests"),
             "Tests/A/LoneTests.swift": scan.replace("ScanTests", "LoneTests"),
             "Tests/A/UserTests.swift": scan.replace("ScanTests", "UserTests").replace(
                 "SourceScan.files().count", "ScanTests.said.count"),
             "Tests/A/FriendTests.swift": scan.replace("ScanTests", "FriendTests").replace(
                 "SourceScan.files().count", "OtherTests.said.count")}
    if scan_suites(files) != {"OtherTests", "FriendTests", "LoneTests"}:
        problems.append(f"scans: a scan extended elsewhere with a timed test, or one that names "
                        f"it: {sorted(scan_suites(files))}")
    with contextlib.redirect_stdout(io.StringIO()):
        asked = suites_asked(["Tests/A/OtherTests.swift", "Tests/A/ScanTests+Wait.swift"], files)
    if asked != (["FriendTests", "OtherTests", "ScanTests", "UserTests"], [],
                 ["FriendTests", "OtherTests"], []):
        problems.append(f"scans: the changed suites' scans are those asked for that are scans: {asked}")
    listing = ("AwaazTests.LinesFollowTests/a()\nAwaazTests.ModalLoopTests/b()\n")
    suites = ["LinesFollowTests", "ModalLoopTests"]

    def answering(pattern, silent=()):
        named = [suite for suite in suites
                 if re.search(pattern, f"AwaazTests.{suite}/a()") and suite not in silent]
        return "".join(f"\u2714 Suite {suite} passed after 0.1 s.\n" for suite in named) + (
            f"\u2714 Test run with {len(named)} tests in {len(named)} suites passed after 1 s.\n")
    for label, once, wanted, rounds in [
        ("a scan runs in the first round, the other suite every round", ["LinesFollowTests"],
         [suite_filter(suites)] + [suite_filter(["ModalLoopTests"])] * 9, 10),
        ("only scans stop after the first round", suites, [suite_filter(suites)], 1),
        ("no scan runs every suite every round", [], [suite_filter(suites)] * 10, 10),
    ]:
        asked = []

        def run(pattern, target=None):
            asked.append(pattern)
            return 0, answering(pattern), False
        log = io.StringIO()
        with contextlib.redirect_stdout(log):
            code = gate(suites, listing, 10, run, once=once)
        if (code, asked) != (0, wanted) or f"flake gate: {rounds} rounds " not in log.getvalue():
            problems.append(f"scans: {label}: exit {code}, ran {asked}: {log.getvalue()[-200:]}")

    def mute(pattern, target=None):
        return 0, answering(pattern, ["LinesFollowTests"]), False
    log = io.StringIO()
    with contextlib.redirect_stdout(log):
        code = gate(suites, listing, 10, mute, once=["LinesFollowTests"])
    if code != 1 or "FAILED in rounds [1]" not in log.getvalue():
        problems.append("scans: a scan that reports nothing in round 1 still fails the gate: "
                        + log.getvalue()[-300:])

    def late(pattern, target=None):
        late.calls += 1
        output = answering(pattern)
        if late.calls == 7:
            return 1, output.replace("ModalLoopTests passed", "ModalLoopTests failed"), False
        return 0, output, False
    late.calls = 0
    log = io.StringIO()
    with contextlib.redirect_stdout(log):
        code = gate(suites, listing, 10, late, once=["LinesFollowTests"])
    if code != 1 or "FAILED in rounds [7]" not in log.getvalue():
        problems.append("scans: a timed suite that fails in round 7 still fails the gate: "
                        + log.getvalue()[-300:])
    return problems


def gate_self_test(both, skipping):
    """The gate's exit, run on a listing and rounds given here in place of swift's. Every round
    exits 0, as a test bundle does when its filter matches nothing."""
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

        def run(pattern, target=None):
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
    flaky = "flake gate: FAILED in rounds [1, 2, 3]; a test that fails under load is flaky"
    killed = ("flake gate: FAILED in rounds [1, 2, 3]; something killed the test process "
              "(SIGKILL), possibly the system under memory pressure, not a test")
    for label, code, output, wanted, unwanted in [
        ("a bundle whose filter matched nothing exits 69, and D95 says so", 69, "",
         ["    no test ran: the filter matched none", flaky], ["status 69", "exit cleanly"]),
        ("a failed test is reported as one, with the bad exit noted", -6, failing,
         [f"    {issue}", "exited with signal 6 (SIGABRT)", flaky, died], []),
        ("SIGKILL reads as killed, maybe by the system, not as a sure bug", -9, tests + passed,
         ["exited with signal 9 (SIGKILL)", killed], ["bug to fix", "flaky"]),
    ]:
        log = failed_rounds(listing, suites, output, code)
        missing = [line for line in wanted if not any(line in each for each in log)]
        found = [line for line in unwanted if any(line in each for each in log)]
        if missing or found:
            problems.append(f"failed round: {label}: missing {missing}, has {found}; it printed:\n"
                            + "\n".join(log[-12:]))
    for label, code, looks in [("SIGPIPE, which writes no crash report", -13, 0),
                               ("SIGKILL, which writes no crash report", -9, 0),
                               ("SIGABRT, which writes one", -6, 3)]:
        calls = []
        failed_rounds(listing, suites, tests + passed, code,
                      crashes=lambda *args, calls=calls: calls.append(args) or [])
        if len(calls) != looks:
            problems.append(f"failed round: a round ended by {label} looked for a crash report "
                            f"{len(calls)} times in 3 rounds, not {looks}")
    asked = []

    def each_target(pattern, target=None):
        asked.append(target)
        if target == "AwaazCoreTests":
            return 69, "", False
        return 0, ("\u2714 Suite LinesFollowTests passed after 0.1 seconds.\n"
                   "\u2714 Test run with 1 test in 1 suite passed after 0.1 seconds.\n"), False
    log = failed_rounds("AwaazTests.LinesFollowTests/a()\nAwaazCoreTests.ModalLoopTests/b()\n",
                        suites, run=each_target)
    missing = [line for line in ["    no result for ModalLoopTests", flaky]
               if not any(line in each for each in log)]
    if asked != ["AwaazCoreTests", "AwaazTests"] * 3 or missing:
        problems.append("failed round: each target runs as itself, and the one whose filter "
                        f"matched nothing has no result: ran {asked}, missing {missing}; it "
                        "printed:\n" + "\n".join(log[-12:]))
    return problems + crash_self_test(listing, suites, tests + passed, died)


# ADR 0014 D124
def crash_self_test(listing, suites, output, died):
    """A round whose bundle a signal ended after every test passed names the signal, and the
    crash report of that round's process, by its pid: not another app's written in the same
    round, and not one from an earlier round, even when the first round's report comes late,
    after the round. The report is a real one, the fixture verify.py's own self-test reads."""
    verify = verify_script()
    with tempfile.TemporaryDirectory() as folder:
        reports, kept = pathlib.Path(folder, "reports"), pathlib.Path(folder, "kept")
        reports.mkdir()
        kept.mkdir()
        written, late = [], []

        class Crashing:
            def run(self, name, filters, log, limit):
                pid = 1001 + len(written)
                late.append(write_report(reports, pid, "swiftpm-testing-helper",
                                         0.6 if pid == 1001 else 0))
                write_report(reports, 4000 + pid, "xctest", 0)
                written.append(pid)
                pathlib.Path(log).write_text(output, encoding="utf-8")
                return -6, 0.1, pid
        rounds = Rounds(Crashing(), str(kept))
        home, wait = verify.CRASH_REPORTS, verify.CRASH_WAIT
        verify.CRASH_REPORTS, verify.CRASH_WAIT = reports, 3
        try:
            log = failed_rounds(listing, suites, run=rounds, crashes=rounds.crashes)
        finally:
            verify.CRASH_REPORTS, verify.CRASH_WAIT = home, wait
            for timer in late:
                timer.join()
    wanted = ["    AwaazTests: every test passed but the test process exited with signal 6 (SIGABRT)",
              f"    crash report: {kept / 'round-2-AwaazTests.crash.ips'} "
              "(swiftpm-testing-helper, pid 1002)",
              "        #0 readAfterFree() Buffer.swift:5", died]
    missing = [line for line in wanted if line not in log]
    order = [line[len("round "):].split(":")[0] if line.startswith("round ") else
             line.split("pid ")[-1].rstrip(")") for line in log
             if line.startswith("round ") or "crash report:" in line]
    if missing or order != ["1", "1001", "2", "1002", "3", "1003"]:
        return [f"failed round: each round names its own process's crash report: "
                f"{missing or order}; it printed:\n" + "\n".join(log[-16:])]
    return []


def write_report(folder, pid, process, after):
    """Writes the fixture's crash report as one for process pid into folder, after seconds from
    now, as ReportCrash writes one a moment after the process dies; the thread that writes it."""
    verify = verify_script()
    header, body = (verify.FIXTURES / "asan-pool-thread.ips").read_text().split("\n", 1)
    report = json.loads(body)
    report.update(pid=pid, procName=process)

    def write():
        path = pathlib.Path(folder, f"{process}-{pid}.ips")
        path.write_text(header + "\n" + json.dumps(report))
        now = time.time()
        os.utime(path, (now, now))
    timer = threading.Timer(after, write)
    timer.start()
    if not after:
        timer.join()
    return timer


def whole_logs_self_test():
    """A round of every target keeps verify.py's logs, which verify.py clears at its next run,
    in a folder of its own."""
    keep = globals().get("keep_round_logs")
    if keep is None:
        return ["whole rounds: verify.py's logs are not kept per round, so only the last survives"]
    with tempfile.TemporaryDirectory() as folder:
        source, kept = pathlib.Path(folder, "verify-logs"), pathlib.Path(folder, "kept")
        source.mkdir()
        (source / "AwaazTests.log").write_text("round two")
        keep(2, str(source), str(kept))
        copied = kept / "round-2" / "AwaazTests.log"
        if not copied.exists() or copied.read_text() != "round two":
            return [f"whole rounds: round 2's verify.py logs are not in {copied}"]
    return []


def failed_rounds(listing, suites, output="", code=1, run=None, crashes=None):
    """The gate's log for three rounds that each exit with code and output, or that run runs."""
    def exits(pattern, target=None):
        return code, output, False
    log = io.StringIO()
    with contextlib.redirect_stdout(log):
        gate(suites, listing, 3, run or exits, crashes)
    return log.getvalue().splitlines()


# ADR 0013 D395
# ADR 0014 D124
def runner_self_test():
    """A round's bundle runs as script/verify.py runs every bundle, here with a Python child in
    place of the testing helper: it is the target's bundle, it gets the filter, it sees both
    width variables, at the one width verify.py sets, the gate gets the process's own exit, a
    status, or a signal as a negative one, and the runner keeps its pid for its crash report."""
    verify = verify_script()
    width = verify.width_environment()
    names = ["SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH", "AWAAZ_TEST_WIDTH"]
    if sorted(width) != sorted(names) or len(set(width.values())) != 1 \
            or not all(value.isdigit() and int(value) > 0 for value in width.values()):
        return [f"width: script/verify.py sets {width!r}, not both names at one width"]
    problems = []
    bundles = object.__new__(verify.Bundles)
    with tempfile.TemporaryDirectory() as logs:
        bundles.env, bundles.products = dict(os.environ), pathlib.Path(logs)
        rounds = Rounds(bundles, logs)
        for label, code, wanted in [
            ("the width", f"print(' '.join(os.environ.get(name, '-') for name in {names!r}))",
             (0, [width[name] for name in names], False)),
            ("the target's bundle, with the filter", "print(' '.join(sys.argv[1:]))",
             (0, ["AwaazTests", "pattern"], False)),
            ("an exit after the run", "print('ran', flush=True); os._exit(3)", (3, ["ran"], False)),
            ("a signal after the run", "print('ran', flush=True); os.kill(os.getpid(), 15)",
             (-15, ["ran"], False)),
            ("its pid", "print(os.getpid())", None),
        ]:
            bundles.command = lambda name, filters=(), code=code: [
                sys.executable, "-I", "-c", f"import os, sys; {code}", name, *filters]
            status, output, hung = rounds("pattern", "AwaazTests")
            wanted = wanted or (0, [str(rounds.pids["AwaazTests"])], False)
            if (status, output.split(), hung) != wanted:
                problems.append(f"runner: {label}: {(status, output.split(), hung)!r}, "
                                f"not {wanted!r}")
    return problems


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
    problems += scans_self_test()
    problems += failed_round_self_test()
    problems += whole_logs_self_test()
    problems += suites_self_test()
    problems += reached_self_test(both)
    problems += runner_self_test()
    for problem in problems:
        print(f"self-test: {problem}")
    print("self-test: passed" if not problems else "self-test: FAILED")
    return 1 if problems else 0


def loaded():
    return [subprocess.Popen(["yes"], stdout=subprocess.DEVNULL)
            for _ in range(HOGS_PER_CORE * (os.cpu_count() or 1))]


@functools.cache
def verify_script():
    """script/verify.py, loaded once: the one owner of how a test bundle runs, at what width
    (ADR 0013 D395), and how a report says its process ended (ADR 0014 D124)."""
    spec = importlib.util.spec_from_file_location(
        "verify", os.path.join(os.path.dirname(os.path.abspath(__file__)), "verify.py"))
    verify = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(verify)
    return verify


# ADR 0014 D124
class Rounds:
    """The gate's run(pattern, target) and crashes(target, status, since) on the bundles of a
    real build. A run runs the target's test bundle with the filter, straight from the build as
    script/verify.py runs every bundle, in its environment and so at its width, and returns the
    process's own exit status, negative for a signal, its output, and whether it ran past
    ROUND_LIMIT and was stopped, with the stacks verify.py samples beside its log. It keeps the
    process's id, so crashes finds the crash report of that process and no other. Each run's log
    and report stay in logs, for the job to upload."""

    def __init__(self, bundles, logs):
        self.bundles, self.logs, self.runs, self.pids = bundles, logs, {}, {}

    def log(self, target, suffix):
        return os.path.join(self.logs, f"round-{self.runs[target]}-{target}{suffix}")

    def __call__(self, pattern, target):
        self.runs[target] = self.runs.get(target, 0) + 1
        status, _, self.pids[target] = self.bundles.run(
            target, [pattern], self.log(target, ".log"), ROUND_LIMIT)
        with open(self.log(target, ".log"), encoding="utf-8", errors="replace") as text:
            output = text.read()
        return (1, output, True) if status is None else (status, output, False)

    def crashes(self, target, status, since):
        return [f"{target}: {line}" if line.startswith("no ") else line
                for line in verify_script().crash_lines(
                    self.pids[target], since, self.log(target, ".crash.ips"))]


# ADR 0014 D124
def keep_round_logs(round, source, kept):
    """Copies verify.py's logs of a round of every target into kept/round-N, since verify.py
    clears its log folder at its next run."""
    if os.path.isdir(source):
        shutil.copytree(source, os.path.join(kept, f"round-{round}"), dirs_exist_ok=True)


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
            keep_round_logs(round, os.path.join(SCRATCH, "verify-logs"), LOGS)
    finally:
        for hog in hogs:
            hog.kill()
    print(f"flake gate: build {built - started:.0f} s, {rounds} whole rounds "
          f"{time.monotonic() - built:.0f} s")
    if failed:
        print(f"flake gate: FAILED in rounds {failed}; each FAIL line above says whether a test "
              "failed, which under load is flaky, or its process did not exit cleanly, which is a "
              "bug to fix")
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
    sys.stdout.reconfigure(line_buffering=True)
    if args.self_test:
        return self_test()
    # ADR 0014 D128
    if not args.dry_run:
        ci_only.gate("flake-gate.py")
    if not args.base:
        parser.error("BASE is needed unless --self-test")
    suites, shared, once, few = changed_suites(args.base)
    if shared:
        print(f"flake gate: shared test files changed ({', '.join(shared)}) that cannot be traced "
              f"to suites; every test target, {SHARED_ROUNDS} rounds")
        if not args.dry_run:
            shutil.rmtree(LOGS, ignore_errors=True)
            os.makedirs(LOGS)
        return whole(SHARED_ROUNDS, args.dry_run)
    if not suites:
        print("flake gate: the pull request adds or changes no test suite")
        return 0
    if args.dry_run:
        print(f"flake gate: {len(suites)} names, {args.rounds} rounds: {', '.join(suites)} "
              "(not yet checked against `swift test list`)")
        if once:
            print(f"    source scans, 1 round (ADR 0013 D419): {', '.join(once)}")
        if few:
            print(f"    reached from a shared file, {SHARED_ROUNDS} rounds (ADR 0013 D456): "
                  f"{', '.join(few)}")
        return 0
    started = time.monotonic()
    subprocess.run(["swift", "build", "--build-tests", "--scratch-path", SCRATCH], check=True)
    print(f"flake gate: build {time.monotonic() - started:.0f} s")
    listing = subprocess.run(["swift", "test", "list", "--skip-build", "--scratch-path", SCRATCH],
                             capture_output=True, text=True, check=True).stdout
    bundles = verify_script().Bundles(SCRATCH, [])
    shutil.rmtree(LOGS, ignore_errors=True)
    os.makedirs(LOGS)
    hogs = loaded()
    rounds = Rounds(bundles, LOGS)
    try:
        return gate(suites, listing, args.rounds, rounds, rounds.crashes, once, few)
    finally:
        for hog in hogs:
            hog.kill()


if __name__ == "__main__":
    sys.exit(main())
