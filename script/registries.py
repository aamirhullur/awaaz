#!/usr/bin/env -S python3 -I
"""The source-scan registries of Tests/AwaazTests, checked without building anything (ADR 0014
D125). Each registry is a Swift dictionary literal in its test file that lists, by file, the calls
a rule allows: IdleFreeTests.sleepsInLoops, ConcurrencyEscapesTests.assumeIsolated and the rest in
REGISTRIES. The Swift tests stay the rule: this script reads their dictionaries, never a copy, and
scans Sources and Tests as each test does, ported line for line (its lexer, statement split, word
bounds and per-registry scan), so that script/lint-repo.py, in the lint job and before a push,
fails where the Swift test would, minutes before CI's Mac job reaches it. `RegistryLintTests` on
CI runs `--found` and fails on any registry whose findings differ from the Swift scan's, so the two
cannot drift apart unseen.

Usage: script/registries.py            check the working tree's tracked files
       script/registries.py --found    print every registry's findings as JSON, for the parity test
       script/registries.py --self-test
"""

import json
import os
import re
import subprocess
import sys

USAGE = "usage: registries.py [--found] [--self-test]"
SUITES = "Tests/AwaazTests/"

WHITESPACE = "\t \u00a0\u1680\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2007\u2008\u2009\u200a\u202f\u205f\u3000"


def trim(text):
    return text.strip(WHITESPACE)


def tidy(text):
    return trim(re.sub(r"\s+", " ", text))


def last_line(header):
    parts = [part for part in header.split("\n") if part]
    return parts[-1] if parts else ""


UNICODE_BOUND = (
    r"(?:\b(?!(?<=[A-Za-z])(?=[.:'][A-Za-z]))(?!(?<=[A-Za-z][.:'])(?=[A-Za-z]))"
    r"(?!(?<=[0-9])(?=[.,;'][0-9]))(?!(?<=[0-9][.,;'])(?=[0-9])))"
)


def python_syntax(pattern):
    return re.sub(r"\(\?<(?=[A-Za-z])", "(?P<", pattern)


def simple(pattern):
    return re.compile(python_syntax(pattern))


def default(pattern):
    out, index, in_class = [], 0, False
    while index < len(pattern):
        char = pattern[index]
        if char == "\\":
            pair = pattern[index:index + 2]
            out.append(UNICODE_BOUND if pair == "\\b" and not in_class else pair)
            index += 2
            continue
        if char == "[" and not in_class:
            in_class = True
        elif char == "]" and in_class:
            in_class = False
        out.append(char)
        index += 1
    return re.compile(python_syntax("".join(out)))


MODULES = (
    "Swift|Foundation|Darwin|Glibc|Dispatch|os|OSLog|AVFoundation|AVFAudio|CoreAudio|AudioToolbox|"
    "ApplicationServices|Network|Security|CoreFoundation|AppKit|SwiftUI|CoreML"
)


def name(names):
    return r"(?:^|[^\w.])(?:(?:" + MODULES + r")\s*\.\s*)?(?:" + names + r")\b"


class Lexed:
    def __init__(self, code, text):
        self.code = code
        self.text = text


CODE_STOPS = re.compile(rb'[/"#`()]')
STRING_STOPS = re.compile(rb'[\\"\n]')
REGEX_STOPS = re.compile(rb"[\\/\n]")
BLOCK_STOPS = re.compile(rb"/\*|\*/")
NOT_NEWLINE = re.compile(rb"[^\n]")
BLANK_BYTES = b" \t\r"
REGEX_OPENERS = b"(,:=[{!&|^~?;"


class Lexer:
    def __init__(self, text):
        self.bytes = text.encode("utf-8")
        self.end = len(self.bytes)
        self.blanked = bytearray(self.bytes)
        self.uncommented = bytearray(self.bytes)
        self.index = 0

    def byte(self, offset=0):
        at = self.index + offset
        return self.bytes[at] if at < self.end else None

    def has(self, text, offset=0):
        start = self.index + offset
        return self.bytes.startswith(text, start)

    def hashes(self, offset=0):
        count = 0
        while self.byte(offset + count) == ord("#"):
            count += 1
        return count

    def step(self, count=1):
        self.index = min(self.index + count, self.end) if self.index < self.end else self.index

    def blank(self, start, both=False):
        stop = min(self.index, self.end)
        if start >= stop:
            return
        spaces = NOT_NEWLINE.sub(b" ", self.blanked[start:stop])
        self.blanked[start:stop] = spaces
        if both:
            self.uncommented[start:stop] = NOT_NEWLINE.sub(b" ", self.uncommented[start:stop])

    def line_comment(self):
        start = self.index
        newline = self.bytes.find(b"\n", self.index)
        self.index = self.end if newline < 0 else newline
        self.blank(start, both=True)

    def shebang(self):
        if self.has(b"#!"):
            self.line_comment()

    def swift_code(self, closing):
        depth = 0
        while self.index < self.end:
            found = CODE_STOPS.search(self.bytes, self.index)
            if not found:
                self.index = self.end
                return
            self.index = found.start()
            char = self.bytes[self.index]
            if char == ord("/"):
                after = self.byte(1)
                if after == ord("/"):
                    self.line_comment()
                elif after == ord("*"):
                    self.block_comment()
                elif self.starts_bare_regex():
                    self.regex(0)
                else:
                    self.step()
            elif char == ord('"'):
                self.swift_string(0)
            elif char == ord("#"):
                count = self.hashes()
                if self.byte(count) == ord('"'):
                    self.swift_string(count)
                elif self.byte(count) == ord("/"):
                    self.regex(count)
                else:
                    self.step(count)
            elif char == ord("`"):
                start = self.index
                self.step()
                while True:
                    inner = self.byte()
                    if inner is None or inner in (ord("`"), ord("\n")):
                        break
                    self.step()
                self.step()
                self.blank(start)
            elif char == ord("("):
                depth += 1
                self.step()
            else:
                if closing and depth == 0:
                    return
                depth -= 1
                self.step()

    def starts_bare_regex(self):
        first = self.byte(1)
        if first is None or first in BLANK_BYTES or first == ord("\n"):
            return False
        back = self.index - 1
        while back >= 0 and self.bytes[back] in BLANK_BYTES:
            back -= 1
        if back >= 0 and self.bytes[back] not in REGEX_OPENERS:
            return False
        ahead = self.index + 1
        in_class = False
        while ahead < self.end and self.bytes[ahead] != ord("\n"):
            char = self.bytes[ahead]
            if char == ord("\\"):
                ahead += 1
            elif char == ord("["):
                in_class = True
            elif char == ord("]"):
                in_class = False
            elif char == ord("/") and not in_class:
                return True
            ahead += 1
        return False

    def block_comment(self):
        start = self.index
        depth = 0
        while self.index < self.end:
            found = BLOCK_STOPS.search(self.bytes, self.index)
            if not found:
                self.index = self.end
                break
            self.index = found.end()
            if found.group(0) == b"/*":
                depth += 1
            else:
                depth -= 1
                if depth == 0:
                    break
        self.blank(start, both=True)

    def swift_string(self, count):
        piece = self.index
        self.step(count)
        multiline = self.has(b'"""')
        self.step(3 if multiline else 1)
        closer = (b'"""' if multiline else b'"') + b"#" * count
        while self.index < self.end:
            found = STRING_STOPS.search(self.bytes, self.index)
            if not found:
                self.index = self.end
                break
            self.index = found.start()
            char = self.bytes[self.index]
            if char == ord("\\") and self.hashes(1) >= count:
                if self.byte(1 + count) == ord("("):
                    self.step(2 + count)
                    self.blank(piece)
                    self.swift_code(closing=True)
                    self.step()
                    piece = self.index
                else:
                    self.step(2 + count)
            elif char == ord('"') and self.has(closer):
                self.step(len(closer))
                break
            elif char == ord("\n") and not multiline:
                break
            else:
                self.step()
        self.blank(piece)

    def regex(self, count):
        start = self.index
        self.step(count + 1)
        closer = b"/" + b"#" * count
        while self.index < self.end:
            found = REGEX_STOPS.search(self.bytes, self.index)
            if not found:
                self.index = self.end
                break
            self.index = found.start()
            char = self.bytes[self.index]
            if char == ord("\\"):
                self.step(2)
            elif self.has(closer):
                self.step(len(closer))
                break
            elif char == ord("\n") and count == 0:
                break
            else:
                self.step()
        self.blank(start)


LEXED = {}


def lex(text):
    if text not in LEXED:
        lexer = Lexer(text)
        lexer.shebang()
        lexer.swift_code(closing=False)
        LEXED[text] = Lexed(
            lexer.blanked.decode("utf-8", "replace").split("\n"),
            lexer.uncommented.decode("utf-8", "replace").split("\n"))
    return LEXED[text]


CODE = {}


def code_of(text):
    if text not in CODE:
        CODE[text] = "\n".join(lex(text).code)
    return CODE[text]


class Statement:
    def __init__(self, line, offset, code, text):
        self.line = line
        self.offset = offset
        self.code = code
        self.text = text


ENDING = ("(", "[", ",", ".", "=", "&&", "||", "+", "->")
STARTING = (".", "?.", "&&", "||", "? ", ": ", "->", ")", "]", "+ ")


def continues(statement, following):
    if not following:
        return False
    return (
        statement.endswith(ENDING)
        or any(following.startswith(s) and not following.startswith("..") for s in STARTING)
        or (statement.startswith("guard ") and " else " not in statement
            and (following.startswith("else ") or following.startswith("else{"))))


def joins(statement, following):
    return statement.endswith(("(", "[")) or following.startswith((".", "?.", ")", "]", ","))


STATEMENTS = {}


def statements(source):
    if source in STATEMENTS:
        return STATEMENTS[source]
    lexed = lex(source)
    code = lexed.code
    text = lexed.text if len(lexed.text) == len(code) else code
    starts, running = [], 0
    for line in code:
        starts.append(running)
        running += len(line) + 1
    found, index = [], 0
    while index < len(code):
        first, depth, joined_code, joined_text = index, 0, "", ""
        while True:
            piece, piece_text = trim(code[index]), trim(text[index])
            glue = "" if joins(joined_code, piece) else " "
            joined_code = piece if not joined_code else joined_code + glue + piece
            joined_text = piece_text if not joined_text else joined_text + glue + piece_text
            depth += piece.count("(") + piece.count("[") - piece.count(")") - piece.count("]")
            index += 1
            if index >= len(code):
                break
            if not (depth > 0 or continues(joined_code, trim(code[index]))):
                break
        if trim(joined_code):
            found.append(Statement(first + 1, starts[first], tidy(joined_code), tidy(joined_text)))
    STATEMENTS[source] = found
    return found


def brace_stacks(code, offsets):
    wanted = sorted(set(offsets))
    stacks, opened, position = {}, [], 0
    for offset in wanted:
        stop = min(offset, len(code))
        while position < stop:
            char = code[position]
            if char == "{":
                opened.append(position)
            elif char == "}" and opened:
                opened.pop()
            position += 1
        stacks[offset] = list(opened)
    return stacks


def headers_of(code, opened):
    found = []
    for brace in reversed(opened):
        start = brace
        while start > 0 and code[start - 1] not in "{};":
            start -= 1
        found.append(code[start:brace].strip())
    return found


def closing(code, opening):
    pairs = {"(": ")", "{": "}"}
    if code[opening] not in pairs:
        return opening
    close, depth = pairs[code[opening]], 0
    for position in range(opening, len(code)):
        if code[position] == code[opening]:
            depth += 1
        elif code[position] == close:
            depth -= 1
        if depth == 0:
            return position
    return len(code) - 1


class Tree:
    """Text files by repo-relative path, read once."""

    def __init__(self, paths, read):
        self.paths = sorted(paths)
        self.known = set(self.paths)
        self.read = read
        self.texts = {}

    @classmethod
    def from_git(cls, root, revision=None):
        if revision is None:
            out = subprocess.run(["git", "-C", root, "ls-files", "-z"], capture_output=True, check=True).stdout
            paths = [p for p in out.decode("utf-8").split("\0") if p and os.path.isfile(os.path.join(root, p))]
            return cls(paths, lambda path: read_file(root, path))
        out = subprocess.run(["git", "-C", root, "ls-tree", "-r", "-z", "--name-only", revision],
                             capture_output=True, check=True).stdout
        paths = [p for p in out.decode("utf-8").split("\0") if p]
        return cls(paths, lambda path: read_blob(root, revision, path))

    @classmethod
    def from_disk(cls, root):
        paths = []
        for top in ("Sources", "Tests"):
            for folder, _, files in os.walk(os.path.join(root, top)):
                for file in files:
                    paths.append(os.path.relpath(os.path.join(folder, file), root).replace(os.sep, "/"))
        return cls(paths, lambda path: read_file(root, path))

    def text(self, path):
        if path not in self.texts:
            self.texts[path] = self.read(path)
        return self.texts[path]

    def swift(self, top, folder=""):
        prefix = top + "/" + (folder + "/" if folder else "")
        return [p[len(top) + 1:] for p in self.paths if p.startswith(prefix) and p.endswith(".swift")]

    def sources(self, folder=""):
        return self.swift("Sources", folder)

    def tests(self, folder=""):
        return self.swift("Tests", folder)

    def source(self, file):
        return self.text("Sources/" + file) or ""

    def test(self, file):
        return self.text("Tests/" + file) or ""


def read_file(root, path):
    try:
        with open(os.path.join(root, path), "rb") as handle:
            return handle.read().decode("utf-8", "replace")
    except OSError:
        return None


def read_blob(root, revision, path):
    out = subprocess.run(["git", "-C", root, "show", f"{revision}:{path}"], capture_output=True)
    return out.stdout.decode("utf-8", "replace") if out.returncode == 0 else None


def count(tree, pattern, folder="", keep=lambda code: True):
    found = {}
    for file in tree.sources(folder):
        text = tree.source(file)
        if not pattern.search(text):
            continue
        for line in text.split("\n"):
            code = trim(line)
            if code.startswith("//") or not pattern.search(code) or not keep(code):
                continue
            found[file] = found.get(file, 0) + 1
    return found


def per_file(files, read, scan):
    found = {}
    for file in files:
        result = scan(read(file))
        if result:
            found[file] = result
    return found


TIMER = default(r"\bTimer(\.init)?\(|scheduledTimer|CFRunLoopTimerCreate|makeTimerSource|Timer\.publish")
TICKING = simple(
    r"\bTimelineView\s*\(\s*(\.\s*)?(everyMinute|periodic\b|animation\b(?!\s*\([^)]*paused:(?!\s*reduceMotion\s*\)))|PeriodicTimelineSchedule"
    r"|EveryMinuteTimelineSchedule|AnimationTimelineSchedule\s*\(\s*(minimumInterval:[^,)]*)?\))")
SLEEP = default(r"(^|[^\w.])u?sleep\(|\.sleep\(")
LOOP = default(r"(^|[^\w.])(while|repeat|for\b(?!\s*:))\b")
REPEAT_LOOP = default(r"(^|[^\w.])repeat\b")
DEFERRED = default(r"\.asyncAfter\(|\bTask(\.detached)?\s*(\([^)]*\))?\s*\{")
WHERE_CLAUSE = default(r"(^|[^\w.])where\b")
FUNCTION = default(r"\bfunc\s+(\w+)[^{]*\{")


# ADR 0012 D63
def loop_keyword(header):
    for keyword in reversed(list(LOOP.finditer(header))):
        if not header[keyword.start():keyword.end()].endswith("for"):
            return keyword
        before = header[:keyword.end() - 3].rstrip()
        if not before.endswith(("(", ",")):
            return keyword
    return None


def condition(keyword, header):
    rest = header[keyword.end():]
    if not header[keyword.start():keyword.end()].endswith("for"):
        return rest
    where = WHERE_CLAUSE.search(rest)
    return rest[where.end():] if where else ""


def sleeps_in_loops(text):
    if not SLEEP.search(text):
        return 0
    loops, header, parens, after_repeat, found = [], [], 0, False, 0
    for line in lex(text).code:
        starts = {m.end() - 1 for m in SLEEP.finditer(line)} if "sleep" in line else set()
        for offset, char in enumerate(line):
            if offset in starts and (after_repeat or any(loop[0] for loop in loops)):
                found += 1
            if char == "{":
                joined = "".join(header)
                keyword = loop_keyword(joined)
                if parens == 0 and keyword and not any(loop[0] for loop in loops):
                    found += len(list(SLEEP.finditer(condition(keyword, joined))))
                loops.append((keyword is not None, REPEAT_LOOP.search(joined) is not None, parens, header))
                header, parens = [], 0
            elif char == "}":
                opened = loops.pop() if loops else (False, False, 0, [])
                parens = opened[2]
                header = opened[3] + ["{}"] if parens else []
                after_repeat = opened[1]
            elif char == ";" and parens == 0:
                header = []
                after_repeat = False
            else:
                if char == "(":
                    parens += 1
                if char == ")":
                    parens = max(0, parens - 1)
                header.append(char)
        if after_repeat and parens == 0:
            header = []
            after_repeat = False
        header.append("\n")
    return found


def self_rescheduling_calls(text):
    if not DEFERRED.search(text):
        return 0
    code = code_of(text)
    found = set()
    calls = list(DEFERRED.finditer(code))
    for function in FUNCTION.finditer(code):
        own = re.compile(r"\b" + re.escape(function.group(1)) + r"\b")
        opening = function.end() - 1
        body = range(opening, closing(code, opening))
        for call in calls:
            start = call.end() - 1
            if start not in body or start in found:
                continue
            end = closing(code, start)
            after = end + 1
            while after < len(code) and code[after] == " ":
                after += 1
            if code[start] == "(" and after < len(code) and code[after] == "{":
                end = closing(code, after)
            extent = code[start:end + 1]
            if code[start] == "{" and not SLEEP.search(extent):
                continue
            if own.search(extent):
                found.add(start)
    return len(found)


def ticking_timelines(text):
    return [s.code for s in statements(text) if TICKING.search(s.code)]


PUBLIC = simple(r"privacy\s*:\s*\.public\b")


def public_values(text):
    code = "\n".join(lex(text).text)
    values = []
    for match in PUBLIC.finditer(code):
        depth, index = 0, match.start()
        while index > 0:
            index -= 1
            if code[index] == ")":
                depth += 1
            if code[index] == "(":
                if depth == 0:
                    break
                depth -= 1
        value = tidy(code[index + 1:match.start()])
        values.append(value[:-1] if value.endswith(",") else value)
    return values


WAIT_FORMS = [simple(p) for p in (
    r"Task\s*(<[^>]*>)?\s*\.\s*sleep\b",
    r"Thread\s*\.\s*sleep\b",
    name("u?sleep") + r"\s*\(",
    r"\.\s*asyncAfter\s*\(",
    r"(Continuous|Suspending)Clock\s*(\(\)|\.\s*now\b)",
    r"DispatchTime\s*\.\s*now\b",
    r"Date\s*(\(\)|\.\s*now\b)\s*\.\s*(addingTimeInterval|timeIntervalSince)\b",
    r"\bwhile\s+Date\s*(\(\)|\.\s*now\b)",
    r"\bwait\s*\(\s*(timeout|until)\s*:",
)]
DECLARED_SLEEP = default(r"func\s+u?sleep\s*\(")


def wait_statements(text):
    found = []
    for statement in statements(text):
        declared = len(DECLARED_SLEEP.findall(statement.code))
        waits = sum(len(list(form.finditer(statement.code))) for form in WAIT_FORMS) - declared
        found += [statement.code] * max(waits, 0)
    return found


FLAG = r"(E2EMode\s*\.\s*)?staysInBackground\b"
FRONT_CALL = simple(
    r"\.\s*activate\s*\(|" + name("activate") + r"\s*\(\s*\)|\bmakeKeyAndOrderFront\s*\(|\borderFrontRegardless\s*\("
    r"|\bsetActivationPolicy\s*\(\s*\.regular\s*\)")
NEGATED_IF = simple(r"^\s*(else\s+)?if\b[^{]*!\s*" + FLAG)
GUARD_STATEMENT = simple(r"^guard\b.*!\s*" + FLAG + r".*\belse\s*\{")
EARLY_RETURN = simple(r"^if\s+" + FLAG + r"\s*\{")
RETURN = simple(r"\breturn\b")


def unchecked_front_calls(text):
    code = code_of(text)
    every = statements(text)
    stacks = brace_stacks(code, [s.offset for s in every])
    exits = []
    for statement in every:
        is_guard = GUARD_STATEMENT.search(statement.code) is not None
        if not (is_guard or EARLY_RETURN.search(statement.code)):
            continue
        opening = code.find("{", statement.offset)
        if opening < 0:
            continue
        end = closing(code, opening)
        if not (is_guard or RETURN.search(code[opening:end + 1])):
            continue
        exits.append((stacks[statement.offset], end))
    found = []
    for statement in every:
        if not FRONT_CALL.search(statement.code):
            continue
        scopes = stacks[statement.offset]
        if any(NEGATED_IF.search(last_line(h)) for h in headers_of(code, scopes)):
            continue
        if any(end < statement.offset and len(outer) <= len(scopes) and scopes[:len(outer)] == outer
               for outer, end in exits):
            continue
        found.append(statement.code)
    return found


NESTED_LOOP = simple(
    r"popUp\(|popUpMenu\(|performClick|\.accessibilityPerformPress\(|runModal|popUpContextMenu|NSPrintOperation"
    r"|RunLoop\b[\w.]*\s*\.\s*run\(|\.\s*run\(\s*(?:mode|until):|CFRunLoopRun|waitUntilExit|nextEvent\(matching:"
    r"|trackEvents\(matching:|acceptInput\(forMode:")


def nested_loops(tree):
    found = {}
    for file in tree.sources():
        found[file] = len(NESTED_LOOP.findall(tree.source(file)))
    for file in tree.tests():
        if not file.startswith("AwaazUITests/"):
            found[file] = len(NESTED_LOOP.findall(tree.test(file)))
    return {file: n for file, n in found.items() if n > 0}


BLOCKING = default(r"\.wait\(|Thread\.sleep|usleep\(|[^.\w]sleep\(|\.sync[ ({]|waitUntilExit|\.lock\(\)")
ACCESSIBILITY_REQUEST = default(
    r"AXUIElement(Copy[A-Za-z]+|SetAttributeValue|IsAttributeSettable|PerformAction|GetAttributeValueCount)\("
    r"|AXObserver(Add|Remove)Notification\(")
ACCESSIBILITY_HELPER = simple(
    r"(AccessibilityFocusReader|AccessibilityLandingFinder|SystemAccessibility)(\(\))?\.(?!owner\()[a-z]\w*\("
    r"|\.(snapshot\(locatingCaret:|surroundings\(\)|focusedField\(\)|select\(\w+,\s*in:|selections\(of:"
    r"|replaceSelection\(with:|field\((at|matching):|focusedPrint\(\)|site\(in:|focus\(\w+\)"
    r"|focusChanges\(in:|clickFocusedField\(at:|windowTitle\(pid:"
    r"|focusedText\(\)|windowText\(pid:)")
OFF_THE_MAIN_ACTOR = simple(r"AccessibilityRequests\s*\.\s*ask(Focused)?\b|Blocking\s*\.\s*run\b|Task\s*\.\s*detached\b")
ON_THE_MAIN_ACTOR = simple(r"MainActor\s*\.\s*(run|assumeIsolated)\b")
MAIN_ACTOR_DECLARATION = simple(
    r"@MainActor\s+((public|private|fileprivate|internal|package|final|static|nonisolated|override|convenience)\s+)*"
    r"(class|struct|enum|actor|protocol|extension|func|init|var|let)\b")
NONISOLATED_DECLARATION = simple(
    r"\bnonisolated\s+((public|private|fileprivate|internal|package|final|static|override|convenience)\s+)*"
    r"(class|struct|enum|actor|protocol|extension|func|init|var|let)\b|@concurrent\b")
PROCESS_WAIT = simple(
    name(r"AXUIElementCopy\w*|SecItem(?:CopyMatching|Add|Update|Delete)|AudioDevice(?:Start|Stop)"
         r"|AudioHardware(?:Create|Destroy)\w*|flock") + r"\s*\(")


def runs_on_the_main_actor(headers, file):
    for header in headers:
        last = last_line(header)
        if OFF_THE_MAIN_ACTOR.search(last):
            return False
        if ON_THE_MAIN_ACTOR.search(last) or MAIN_ACTOR_DECLARATION.search(header):
            return True
        if NONISOLATED_DECLARATION.search(header):
            return False
    return file.startswith("Awaaz/")


def helper_calls_on_the_main_actor(text, file):
    code = code_of(text)
    offsets = [m.start() for m in ACCESSIBILITY_HELPER.finditer(code)]
    stacks = brace_stacks(code, offsets)
    return sum(1 for o in offsets if runs_on_the_main_actor(headers_of(code, stacks[o]), file))


def process_waits(text):
    return [s.code for s in statements(text) if PROCESS_WAIT.search(s.code)]


WRITER = simple(
    r"\bAVAudioFile\s*\(\s*forWriting|\bExtAudioFile(Create\w*|Write\w*)\s*\(|\bFileHandle\s*\(\s*forWriting"
    r"|\bAVAssetWriter\b|\bAudioFileCreate\w*\s*\(|\bAudioFileWrite\w*\s*\(|\.\s*write\s*\(\s*(to|contentsOf)\s*:"
    r"|\bcreateFile\s*\(|\bOutputStream\s*\(|" + name("write|pwrite|fwrite") + r"\s*\(")
MUTING = simple(r"\bmuteBehavior\s*[=:].*\.\s*muted(WhenTapped)?\b")
RECORDER = simple(r"\bTakeRecorder\b")
NAMED_FUNCTION = default(r"\bfunc\s+\w+")


def call_statements(pattern, text):
    return [s.code for s in statements(text) if pattern.search(NAMED_FUNCTION.sub("func", s.code))]


NETWORK = simple(
    r"\bURLSession|\bNWConnection\b|\bNWListener\b|\bNWBrowser\b|\bCFSocket|\bCFStream|\b(https?|wss?)://"
    r"|\bURLRequest\s*\(\s*url:\s*URL\s*\(\s*string:")


def network_reaches(text):
    return [s.text for s in statements(text) if NETWORK.search(s.text)]


PREDICTION = simple(r"\bprediction\b")
BATCH = simple(r"\bpredictions\b")
ASYNCHRONOUS = simple(r"\b(await|async)\b")


def core_ml_predictions(text):
    return [s.text for s in statements(text)
            if PREDICTION.search(s.code) or (BATCH.search(s.code) and ASYNCHRONOUS.search(s.code))]


LOG_HANDLE = simple(r"\b(Logger|OSSignposter|OSLog)\s*\(\s*subsystem:\s*(?<subsystem>[^,]+),")
SUBSYSTEM_DEFINITION = simple(r"static\s+let\s+subsystem\s*=\s*(?<value>[^\n]+)")


def foreign_subsystems(text, shared, allowed):
    raw = "\n".join(s.text for s in statements(text))
    handles = [trim(m.group("subsystem")) for m in LOG_HANDLE.finditer(raw)]
    definitions = [trim(m.group("value")) for m in SUBSYSTEM_DEFINITION.finditer(raw)]
    return [h for h in handles if h not in allowed] + [d for d in definitions if d != shared]


TIME_LIMIT = simple(r"\.\s*timeLimit\s*\(")
OFF_MAIN = simple(r"\bnonisolated\b|@concurrent\b|\bactor\s+\w")
ON_MAIN = simple(r"@MainActor\b")


def own(text):
    lines = [trim(line) for line in text.split("\n")]
    first = max((i for i, line in enumerate(lines) if line), default=0)
    while first > 0 and lines[first - 1].startswith("@"):
        first -= 1
    return " ".join(lines[first:])


def main_actor_limits(text):
    code = code_of(text)
    offsets = [m.start() for m in TIME_LIMIT.finditer(code)]
    stacks = brace_stacks(code, offsets)
    found = []
    for offset in offsets:
        start = offset
        while start > 0 and code[start - 1] not in "{};":
            start -= 1
        end, depth = offset, 0
        while end < len(code):
            char = code[end]
            if char in "([":
                depth += 1
            if char in ")]":
                depth = max(depth - 1, 0)
            if depth == 0 and char in "{};":
                break
            end += 1
        declaration = tidy(own(code[start:offset]) + code[offset:end])
        enclosing = [own(h) for h in headers_of(code, stacks[offset])]
        for each in [declaration] + enclosing:
            if OFF_MAIN.search(each):
                break
            if ON_MAIN.search(each):
                found.append(declaration)
                break
        else:
            found.append(declaration)
    return found


SPACE = re.compile(r"\s+|//[^\n]*")


class Wrong(ValueError):
    """A registry that reads but that its Swift test could not run as written; the message says what to fix."""

    def __init__(self, message, line):
        super().__init__(message)
        self.line = line


class Undeclared(ValueError):
    """A `static let` the source does not declare; suite is set when a scan read it as a helper constant."""

    def __init__(self, constant, suite=None):
        super().__init__(f"no `static let {constant}`")
        self.constant = constant
        self.suite = suite


class Literal:
    """Reads the Swift literals a registry is written in: strings, arrays, sets, dictionaries."""

    def __init__(self, text, index):
        self.text = text
        self.index = index

    def fail(self, what):
        raise ValueError(f"{what} at offset {self.index}")

    def space(self):
        while True:
            match = SPACE.match(self.text, self.index)
            if not match:
                return
            self.index = match.end()

    def peek(self, token):
        self.space()
        return self.text.startswith(token, self.index)

    def expect(self, token):
        if not self.peek(token):
            self.fail(f"expected {token!r}")
        self.index += len(token)

    def integer(self):
        self.space()
        match = re.compile(r"\d[\d_]*").match(self.text, self.index)
        if not match:
            self.fail("expected an integer")
        self.index = match.end()
        return int(match.group(0).replace("_", ""))

    def string(self):
        self.space()
        hashes = re.compile(r"#*").match(self.text, self.index).group(0)
        self.index += len(hashes)
        if self.text.startswith('"""', self.index):
            self.fail("a multi-line string")
        if not self.text.startswith('"', self.index):
            self.fail("expected a string")
        self.index += 1
        closer = '"' + hashes
        value, exact = [], True
        escape = "\\" + hashes
        while True:
            if self.index >= len(self.text) or self.text[self.index] == "\n":
                self.fail("an unclosed string")
            if self.text.startswith(closer, self.index):
                self.index += len(closer)
                return "".join(value), exact
            if self.text.startswith(escape, self.index):
                self.index += len(escape)
                char = self.text[self.index]
                if char == "(":
                    self.index += 1
                    self.skip_until(")")
                    self.index += 1
                    exact = False
                    continue
                if char == "u":
                    match = re.compile(r"u\{([0-9A-Fa-f]+)\}").match(self.text, self.index)
                    if not match:
                        self.fail("a bad unicode escape")
                    value.append(chr(int(match.group(1), 16)))
                    self.index = match.end()
                    continue
                escapes = {"n": "\n", "t": "\t", "r": "\r", "0": "\0", '"': '"', "'": "'", "\\": "\\"}
                if char not in escapes:
                    self.fail("an unknown escape")
                value.append(escapes[char])
                self.index += 1
                continue
            value.append(self.text[self.index])
            self.index += 1

    def skip_until(self, *stops):
        depth = 0
        while self.index < len(self.text):
            self.space()
            char = self.text[self.index]
            if depth == 0 and char in stops:
                return
            if char in "\"#" and re.compile(r'#*"').match(self.text, self.index):
                self.string()
                continue
            if char in "([{":
                depth += 1
            elif char in ")]}":
                depth -= 1
            self.index += 1
        self.fail("an unclosed expression")

    def strings(self):
        value, exact = self.string()
        while self.peek("+"):
            self.expect("+")
            more, also = self.string()
            value, exact = value + more, exact and also
        return value, exact

    def text_list(self):
        items = self.list_term()
        while self.peek("+"):
            self.expect("+")
            items += self.list_term()
        return items

    def list_term(self):
        if self.peek("Array(repeating:"):
            self.expect("Array(repeating:")
            item = self.exact_string()
            self.expect(",")
            self.expect("count:")
            times = self.integer()
            self.expect(")")
            return [item] * times
        self.expect("[")
        items = []
        while not self.peek("]"):
            items.append(self.exact_string())
            if not self.peek("]"):
                self.expect(",")
        self.expect("]")
        return items

    def exact_string(self):
        start = self.index
        value, exact = self.strings()
        if not exact:
            self.index = start
            self.fail("an interpolated string where the text must be exact")
        return value

    def entries(self):
        self.expect("[")
        if self.peek(":"):
            self.expect(":")
            self.expect("]")
            return []
        found = []
        seen = {}
        while not self.peek("]"):
            self.space()
            line = self.text.count("\n", 0, self.index) + 1
            key = self.exact_string()
            if key in seen:
                raise Wrong(f'"{key}" is listed at line {seen[key]} and again here, and Swift traps on a '
                            f"duplicate key in a dictionary literal; keep one entry", line)
            seen[key] = line
            self.expect(":")
            if self.peek(".init("):
                self.expect(".init(")
                value = self.text_list()
                self.expect(",")
                self.skip_until(")")
                self.expect(")")
            elif self.peek("("):
                self.expect("(")
                value = self.integer()
                self.expect(",")
                self.skip_until(")")
                self.expect(")")
            else:
                value = self.exact_string()
            found.append((key, value, line))
            if not self.peek("]"):
                self.expect(",")
        self.expect("]")
        return found


def declaration(text, constant):
    pattern = r"\bstatic\s+let\s+" + re.escape(constant) + r"\b"
    code = lex(text).code
    matches = []
    for match in re.finditer(pattern + r"\s*(:[^=]*)?=", text):
        line = text.count("\n", 0, match.start()) + 1
        if line <= len(code) and re.search(pattern, code[line - 1]):
            matches.append((match, line))
    if not matches:
        raise Undeclared(constant)
    if len(matches) > 1:
        raise Wrong(f"`static let {constant}` is declared at lines {', '.join(str(at) for _, at in matches)}, "
                    f"which Swift does not compile; keep one", matches[1][1])
    return matches[0][0].end(), matches[0][1]


def read_constant(text, constant, kind):
    start, line = declaration(text, constant)
    literal = Literal(text, start)
    if kind == "entries":
        return literal.entries(), line
    if kind == "set":
        return [(item, 1, line) for item in literal.text_list()], line
    return literal.exact_string(), line


class Registry:
    def __init__(self, suite, constant, kind, what, scan, fix):
        self.suite = suite
        self.constant = constant
        self.kind = kind
        self.what = what
        self.scan = scan
        self.fix = fix

    @property
    def name(self):
        return f"{self.suite}.{self.constant}"

    @property
    def path(self):
        return SUITES + self.suite + ".swift"


def sources_each(scan, folder=""):
    return lambda tree, _: per_file(tree.sources(folder), tree.source, scan)


def code_registries(tree, constants):
    shared = constants("CodeRulesTests", "sharedSubsystem", "string")
    allowed = set(listed(constants, "CodeRulesTests", "subsystems"))
    return per_file(tree.sources(), tree.source, lambda t: foreign_subsystems(t, shared, allowed))


def listed(constants, suite, constant):
    return tuple(item for item, _, _ in constants(suite, constant, "set"))


def time_limits(tree, constants):
    found = {}
    for target in listed(constants, "MainActorTimeLimitsTests", "mainActorTargets"):
        found.update(per_file(tree.tests(target), tree.test, main_actor_limits))
    return found


def sanitized_waits(tree, constants):
    unsanitized = listed(constants, "RealTimeWaitsTests", "unsanitized")
    files = [f for f in tree.tests() if not f.startswith(unsanitized)]
    return per_file(files, tree.test, wait_statements)


def recorder_users(tree, _):
    return [file for file in tree.sources() if RECORDER.search(code_of(tree.source(file)))]


def call_writes(tree, constants):
    folders = listed(constants, "CallAudioTests", "callFolders")
    files = [f for f in tree.sources() if f.startswith(folders)]
    return per_file(files, tree.source, lambda t: call_statements(WRITER, t))


EXIT = simple(name("_?exit|abort") + r"\s*\(")


IDLE = "Awaaz is idle-free (ADR 0012 D62): make it event driven"
REGISTRIES = [
    Registry("IdleFreeTests", "repeatingTimers", "counts", "repeating timers",
             lambda tree, _: count(tree, TIMER), IDLE),
    Registry("IdleFreeTests", "selfRescheduling", "counts", "calls that schedule their own function again",
             sources_each(self_rescheduling_calls), IDLE),
    Registry("IdleFreeTests", "sleepsInLoops", "counts", "sleeps inside a loop",
             sources_each(sleeps_in_loops), IDLE),
    Registry("IdleFreeTests", "tickingTimelines", "texts", "a timeline that ticks on its own",
             sources_each(ticking_timelines), IDLE),
    Registry("ConcurrencyEscapesTests", "assumeIsolated", "counts", "assumeIsolated calls",
             lambda tree, _: count(tree, default(r"assumeIsolated")), "each must run where main is certain (ADR 0012 D45)"),
    Registry("ConcurrencyEscapesTests", "uncheckedSendable", "counts", "unchecked Sendable conformances",
             lambda tree, _: count(tree, default(r"@unchecked Sendable|nonisolated\(unsafe\)")),
             "each must say what keeps it safe (ADR 0012 D46)"),
    Registry("ConcurrencyEscapesTests", "detachedInApp", "counts", "detached tasks and Blocking.run calls",
             lambda tree, _: count(tree, default(r"Task\.detached|Blocking\.run"), "Awaaz"),
             "the work must touch no main actor state (ADR 0012 D47)"),
    Registry("ConcurrencyEscapesTests", "hitTests", "counts", "hit tests at a point",
             lambda tree, _: count(tree, default(r"\.field\(at:|ringFrame\(at:|clickFocusedField\(at:|element\(at:"), "Awaaz"),
             "each must ask OwnWindows first (ADR 0012 D48)"),
    Registry("LogPrivacyTests", "reviewed", "texts", "a value logged with privacy: .public",
             sources_each(public_values), "logs keep private data redacted (ADR 0012 D66)"),
    Registry("RealTimeWaitsTests", "reviewed", "texts", "a real-time wait in a sanitized test target",
             sanitized_waits, "move it to a TestClock or to the event it waits for (ADR 0013 D318)"),
    Registry("RealTimeWaitsTests", "e2eReviewed", "texts", "a real-time wait in the end-to-end tests",
             lambda tree, _: per_file(tree.tests("AwaazE2ETests"), tree.test, wait_statements),
             "wait on a condition through Wait.until or Wait.value instead (ADR 0013 D175)"),
    Registry("StaysInBackgroundTests", "reviewed", "texts", "a call that takes the focus with no E2EMode.staysInBackground check before it",
             lambda tree, _: per_file([f for f in tree.sources() if f.startswith("Awaaz/")], tree.source, unchecked_front_calls),
             "an E2E run must never take the focus (ADR 0013 D35)"),
    Registry("ModalLoopTests", "reviewed", "counts", "menu, modal or run loops",
             lambda tree, _: nested_loops(tree),
             "start a menu or modal through ModalLoop, and spin a run loop only on a thread of its own or in a child process (ADR 0012 D70)"),
    Registry("BlockingCallsTests", "reviewed", "counts", "blocking calls",
             lambda tree, _: count(tree, BLOCKING, keep=lambda code: "Task.sleep" not in code),
             "a blocked main thread is a frozen app (ADR 0012 D43)"),
    Registry("BlockingCallsTests", "accessibilityRequests", "counts", "Accessibility requests",
             lambda tree, _: count(tree, ACCESSIBILITY_REQUEST), "ask it through AccessibilityRequests (ADR 0012 D72)"),
    Registry("BlockingCallsTests", "reviewedHelperCalls", "counts", "synchronous Accessibility helper calls from main actor code",
             lambda tree, _: {f: n for f in tree.sources() if (n := helper_calls_on_the_main_actor(tree.source(f), f))},
             "ask it through AccessibilityRequests (ADR 0012 D72)"),
    Registry("BlockingCallsTests", "processWaits", "texts", "a wait on another process",
             sources_each(process_waits), "say which Dispatch queue or Blocking.run reaches it (ADR 0012 D65)"),
    Registry("CallAudioTests", "writers", "texts", "a write to disk in a call or meeting folder",
             call_writes, "call and meeting audio lives only in its streams and pieces (ADR 0003 D183)"),
    Registry("CallAudioTests", "recorderUsers", "files", "a use of the take recorder", recorder_users,
             "a call never reaches the take recorder (ADR 0003 D183)"),
    Registry("CallAudioTests", "mutingTaps", "texts", "a tap set to mute",
             sources_each(lambda t: call_statements(MUTING, t)), "only the dictation muter mutes (ADR 0003 D187)"),
    Registry("LocalOnlyTests", "reviewed", "texts", "a reach to the network",
             sources_each(network_reaches), "Awaaz is local-only and only the model download leaves the Mac (ADR 0012 D68)"),
    Registry("CodeRulesTests", "reviewedSubsystems", "texts", "a log under a subsystem other than the shared one",
             code_registries, "log under the bundle id (ADR 0012 D29)"),
    Registry("CodeRulesTests", "allowedPredictions", "texts", "a Core ML prediction other than predictionNow",
             sources_each(core_ml_predictions, "AwaazSpeakers"),
             "call predictionNow, never Core ML's async prediction (ADR 0016 D27)"),
    Registry("MainActorTimeLimitsTests", "reviewed", "texts", "a time limit on a main-actor test",
             time_limits, "drop the limit (ADR 0013 D354)"),
    Registry("ProcessEndTests", "reviewed", "counts", "calls that end the process",
             lambda tree, _: count(tree, EXIT),
             "end it through Quit, which closes the store first (ADR 0012 D74)"),
]

REVIEW_VALUE = r"(?:SourceScan\s*\.\s*Review|\(\s*count\s*:\s*Int\s*,\s*why\s*:\s*String\s*\))"
REGISTRY_TYPE = (r"(?:\[\s*String\s*:\s*" + REVIEW_VALUE + r"\s*\]|Dictionary\s*<\s*String\s*,\s*"
                 + REVIEW_VALUE + r"\s*>)")
REGISTRY_ALIAS = re.compile(r"\btypealias\s+(\w+)\s*=\s*" + REGISTRY_TYPE + r"\s*$", re.M)
STATIC_LET = re.compile(r"\bstatic\s+let\s+(\w+)\s*:\s*([^=]+?)\s*=", re.S)
FILE_SET = re.compile(r"Set\s*<\s*String\s*>|\[\s*String\s*\]")


def registries_declared(tree):
    """Every suite constant written as a registry, with its line: a review dictionary in any spelling or alias, or a list
    of .swift files under a directory."""
    codes = {path: "\n".join(lex(tree.text(path) or "").code) for path in tree.paths
             if path.startswith(SUITES) and path.endswith(".swift")}
    aliases = {match.group(1) for code in codes.values() for match in REGISTRY_ALIAS.finditer(code)}
    alias = r"(?:\w+\s*\.\s*)?(?:" + "|".join(sorted(aliases)) + r")" if aliases else None
    declared = {}
    for path, code in codes.items():
        text = tree.text(path)
        suite = path[len(SUITES):-len(".swift")]
        for match in STATIC_LET.finditer(code):
            kind = match.group(2)
            line = code.count("\n", 0, match.start()) + 1
            if re.fullmatch(REGISTRY_TYPE, kind) or (alias and re.fullmatch(alias, kind)):
                declared[f"{suite}.{match.group(1)}"] = line
            elif FILE_SET.fullmatch(kind):
                try:
                    values = Literal(text, declaration(text, match.group(1))[0]).text_list()
                except ValueError:
                    continue
                if any("/" in value and value.endswith(".swift") for value in values):
                    declared[f"{suite}.{match.group(1)}"] = line
    return declared


def constants_of(tree):
    cache = {}

    def constant(suite, constant_name, kind):
        key = (suite, constant_name, kind)
        if key not in cache:
            text = tree.text(SUITES + suite + ".swift")
            if text is None:
                raise ValueError(f"no {SUITES}{suite}.swift")
            try:
                cache[key] = read_constant(text, constant_name, kind)[0]
            except Undeclared as error:
                raise Undeclared(error.constant, suite) from None
        return cache[key]
    return constant


def found_all(tree):
    constants = constants_of(tree)
    return {registry.name: registry.scan(tree, constants) for registry in REGISTRIES}


def compare(tree, registry, found, listed, line_of):
    problems = []
    at = f"{registry.path}:{line_of.get('', 1)}"
    hint = f"{registry.fix}, or review it in {registry.name} ({at})"
    if registry.kind == "files":
        for file in sorted(found):
            if file not in listed:
                problems.append(f"{registry.path}:{line_of.get('', 1)}: registry: Sources/{file} has {registry.what}, "
                                f"which {registry.name} does not list; {registry.fix}, or add it there")
        return problems
    for file in sorted(set(found) | set(listed)):
        source = file_path(tree, file)
        entry = f"{registry.path}:{line_of.get(file, line_of.get('', 1))}"
        if registry.kind == "counts":
            has, wants = found.get(file, 0), listed.get(file, 0)
            if has and has != wants:
                problems.append(f"{source}:1: registry: {has} {registry.what}, and {registry.name} lists {wants}; {hint}")
            elif not has:
                problems.append(f"{entry}: registry: {registry.name} lists {wants} {registry.what} in {file}, "
                                f"and it has none now; remove the entry")
            continue
        left = list(listed.get(file, []))
        for text in found.get(file, []):
            if text in left:
                left.remove(text)
            else:
                problems.append(f"{source}:1: registry: {text}\n  is {registry.what}, not reviewed; {hint}")
        for text in left:
            problems.append(f"{entry}: registry: {file}: {text}\n  is listed in {registry.name} but no longer found; remove it")
    return problems


def file_path(tree, file):
    return ("Sources/" if "Sources/" + file in tree.known else "Tests/") + file


SHAPES = {"counts": (int, "a (count, why) pair"), "texts": (list, "a .init([texts], why) review")}


def shape(value):
    if isinstance(value, int):
        return "a count"
    if isinstance(value, list):
        return "a list of texts"
    return "a string"


def check(tree):
    problems = []
    listed_registries = registries_declared(tree)
    known = {registry.name for registry in REGISTRIES}
    for missing in sorted(listed_registries.keys() - known):
        suite = missing.split(".")[0]
        problems.append(f"{SUITES}{suite}.swift:{listed_registries[missing]}: registry: {missing} is a registry script/registries.py does not "
                        f"scan; add its scan there so the lint checks it before CI (ADR 0014 D125)")
    constants = constants_of(tree)
    for registry in REGISTRIES:
        text = tree.text(registry.path)
        if text is None:
            continue
        try:
            entries, line = read_constant(text, registry.constant, "set" if registry.kind == "files" else "entries")
            for key, value, at in entries:
                if registry.kind in SHAPES and not isinstance(value, SHAPES[registry.kind][0]):
                    raise Wrong(f'"{key}" has {shape(value)}, and {registry.name} takes {SHAPES[registry.kind][1]}; '
                                f"write it in that form", at)
            found = registry.scan(tree, constants)
        except Wrong as error:
            problems.append(f"{registry.path}:{error.line}: registry: cannot read {registry.name}: {error}")
            continue
        except Undeclared as error:
            if error.suite is None:
                problems.append(f"{registry.path}:1: registry: {registry.name} is not declared, and script/registries.py "
                                f"scans for it; declare it or remove its scan there (ADR 0014 D125)")
            else:
                problems.append(f"{SUITES}{error.suite}.swift:1: registry: cannot read {registry.name}: its scan reads "
                                f"{error.suite}.{error.constant}, which is not declared; declare it or change the scan in "
                                f"script/registries.py (ADR 0014 D125)")
            continue
        except ValueError as error:
            problems.append(f"{registry.path}:1: registry: cannot read {registry.name} ({error}); write it as a "
                            f"dictionary literal of string keys and (count, why) or .init([texts], why) values")
            continue
        listed = {key: value for key, value, _ in entries}
        line_of = {key: at for key, _, at in entries}
        line_of[""] = line
        problems += compare(tree, registry, found, listed, line_of)
    return problems


def sample_tree(files):
    return Tree(list(files), lambda path: files.get(path))


SUITE_SAMPLE = (
    "@Suite nonisolated struct IdleFreeTests {\n"
    "    typealias Reviewed = [String: (count: Int, why: String)]\n"
    "    static let repeatingTimers: Reviewed = [:]\n"
    "    static let selfRescheduling: Reviewed = [:]\n"
    "    static let sleepsInLoops: Reviewed = [\n"
    "        \"Awaaz/A.swift\": (\n"
    "            1, \"a reason\" + \" in two parts (\\(ADR))\"\n"
    "        ),\n"
    "    ]\n"
    "    static let tickingTimelines: [String: SourceScan.Review] = [:]\n"
    "}\n")


def self_test():
    failures = []

    def expect(label, got, wanted):
        if got != wanted:
            failures.append(f"self-test: {label}: got {got!r}, wanted {wanted!r}")

    expect("a sleep counts only inside a loop", sleeps_in_loops(
        "func a() async {\n    try? await Task.sleep(for: .seconds(1))\n"
        "    for item in items.filter({ $0 > 1 }) {\n        guard item > 2 else { continue }\n"
        "        try? await clock.sleep(for: wait)\n    }\n    while true { usleep(5) }\n    repeat {\n"
        "        Thread.sleep(forTimeInterval: 1)\n    } while busy\n    let forward = items.map { $0 }\n"
        "    Task { try? await Task.sleep(for: .seconds(2)) }\n    // while waiting, Task.sleep(for: x)\n"
        "    let text = \"for x in y { Task.sleep(for: z) }\"\n}\n"), 3)
    expect("a sleep in a loop's condition counts", sleeps_in_loops(
        "func a() async {\n    try? await Task.sleep(for: .seconds(1))\n"
        "    while (try? await Task.sleep(for: .seconds(1))) != nil {\n        tick()\n    }\n    repeat {\n"
        "        tick()\n    } while (try? await clock.sleep(for: wait)) != nil\n"
        "    if (try? await Task.sleep(for: .seconds(1))) != nil { tick() }\n"
        "    while busy, items.contains(where: { $0 > 1 }) { tick() }\n    for item in items {\n"
        "        while (try? await Task.sleep(for: .seconds(1))) != nil { tick() }\n    }\n}\n"), 3)
    expect("a sleep evaluated once beside a loop does not count", sleeps_in_loops(
        "func a() async {\n    repeat { tick() } while busy; try? await Task.sleep(for: .seconds(1))\n"
        "    for item in await loaded(after: Task.sleep(for: wait)) { tick() }\n"
        "    for item in items where (try? await Task.sleep(for: wait)) != nil { tick() }\n"
        "    repeat { tick() } while (try? await clock.sleep(for: wait)) != nil; tick()\n}\n"), 2)
    expect("a for argument label is no loop", sleeps_in_loops(
        "private func startHold(for bundleID: String) {\n    Task { try? await clock.sleep(for: Self.hold) }\n}\n"
        "static func settle(\n    for archive: ModelArchive\n) async {\n    try? await Task.sleep(for: .seconds(1))\n}\n"
        "func wait(_ id: Int, for reason: String) async {\n    try? await Task.sleep(for: .seconds(1))\n}\n"
        "func reopen() async {\n    for descriptor: Int32 in 0...2 {\n        try? await Task.sleep(for: .seconds(1))\n    }\n}\n"
        "func each() async {\n    items.forEach({ for x in xs { try? await Task.sleep(for: w) } })\n}\n"
        "func both() async {\n    run({ a() }, { for x in xs { try? await Task.sleep(for: w) } })\n}\n"), 3)
    expect("a loop inside a closure argument ends with the closure", sleeps_in_loops(
        "func f() async {\n    g({ for x in xs { a() } })\n    Task { try? await Task.sleep(for: w) }\n}\n"
        "func h() async {\n    run({\n        for x in xs { a(x) }\n        Task { try? await Task.sleep(for: w) } })\n}\n"
        "func i() async {\n    items.forEach({ for x in xs { a() }; if y { try? await Task.sleep(for: w) } })\n}\n"
        "func j() async {\n    g(b: { for x in xs { a() } })\n    Task { try? await Task.sleep(for: w) }\n}\n"), 0)
    expect("a call that schedules its own function again counts", self_rescheduling_calls(
        "func tick() {\n    work()\n    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.tick() }\n}\n"
        "func poll() {\n    queue.asyncAfter(deadline: .now() + 1, execute: poll)\n}\n"
        "func retry() {\n    Task {\n        try? await Task.sleep(for: .seconds(1))\n        retry()\n    }\n}\n"
        "func later() {\n    DispatchQueue.main.asyncAfter(deadline: .now() + 5) { fatalError(\"tick\") }\n"
        "    // DispatchQueue.main.asyncAfter(deadline: .now()) { later() }\n}\n"
        "func start() {\n    Task { await retry() }\n    Task { start() }\n}\n"
        "func ticking() {\n    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { tick() }\n}\n"), 3)
    expect("a timeline counts only when it ticks on its own", len(ticking_timelines(
        "TimelineView(.everyMinute) { timeline in Text(\"a\") }\n"
        "TimelineView(.periodic(from: start, by: 1)) { context in Text(\"b\") }\n"
        "TimelineView(\n    .periodic(\n        from: start, by: 1)\n) { context in Text(\"c\") }\n"
        "TimelineView(.animation) { context in Text(\"d\") }\n"
        "TimelineView(.animation(minimumInterval: nil, paused: !isRunning)) { _ in Text(\"e\") }\n"
        "TimelineView(.animation(paused: !isPlaying)) { _ in Text(\"f\") }\n"
        "TimelineView(.explicit(dates)) { _ in Text(\"g\") }\n"
        "// TimelineView(.everyMinute) { _ in Text(\"h\") }\n"
        "TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { _ in Text(\"i\") }\n"
        "TimelineView(.animation(paused: reduceMotion || hasRested)) { _ in Text(\"j\") }\n")), 5)
    expect("a timer counts in every form", len([line for line in (
        "let a = Timer(timeInterval: 1, repeats: true) { _ in tick() }\n"
        "let b = Timer.init(timeInterval: 1, repeats: true) { _ in tick() }\n"
        "Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in tick() }\n"
        "let c = DispatchSource.makeTimerSource(queue: queue)\n"
        "let d = Timer.publish(every: 1, on: .main, in: .common)\n"
        "let timerCount = timers.count\nlet e = MyTimer(seconds: 1)").split("\n") if TIMER.search(line)]), 5)
    expect("Unicode word bounds find none at a dot", (
        bool(default(r"\bwarmUp\(").search("unified.warmUp()")), bool(simple(r"\bwarmUp\(").search("unified.warmUp()"))),
        (False, True))
    expect("a public value is named by what it logs", public_values(
        "logger.info(\"take \\(id, privacy: .public) took \\(String(format: \"%.2f\", seconds), privacy: .public)\")\n"
        "logger.info(\n    \"rate \\(rate,\n        format: .fixed(precision: 1), privacy: .public)\")\n"
        "// logger.info(\"wrote \\(written, privacy: .public)\")\n"),
        ["id", 'String(format: "%.2f", seconds)', "rate, format: .fixed(precision: 1)"])
    for code in ("try await Task<Never, Never>.sleep(nanoseconds: 1_000_000)",
                 "DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { done() }",
                 "let deadline = Date().addingTimeInterval(1)", "while Date() < deadline { poll() }",
                 "try await Task\n    .sleep(for: .milliseconds(30))", "Thread.sleep(forTimeInterval: 0.01)",
                 "let started = ContinuousClock.now", "_ = gate.wait(timeout: .now() + 4)"):
        expect(f"a real-time wait is found: {code!r}", len(wait_statements(code)), 1)
    for code in ("try await clock.sleep(for: .seconds(1))", "// try await Task.sleep(for: .seconds(1))",
                 'let fixture = "Thread.sleep(forTimeInterval: 1)"', "#expect(receipt.insertedAt <= Date.now)",
                 "public func sleep(until deadline: Instant, tolerance: Duration? = nil) async throws {}"):
        expect(f"no real-time wait: {code!r}", wait_statements(code), [])
    expect("a wait split across lines or under a module is found", wait_statements(
        "try await Task\n    .sleep(for: .seconds(1))\nDarwin.usleep(5)\ntry await clock.sleep(for: .seconds(1))\n"),
        ["try await Task.sleep(for: .seconds(1))", "Darwin.usleep(5)"])
    expect("a call that takes the focus with no check before it is found", unchecked_front_calls(
        "func open() {\n    guard !E2EMode.staysInBackground else { return }\n    NSApplication.shared.activate()\n"
        "    window.makeKeyAndOrderFront(nil)\n}\nfunc before() {\n    NSApplication.shared.activate()\n"
        "    guard !E2EMode.staysInBackground else { return }\n}\nfunc branch() {\n"
        "    if !E2EMode.staysInBackground {\n        panel.orderFrontRegardless()\n    }\n"
        "    if E2EMode.staysInBackground {\n        NSApplication.shared.setActivationPolicy(\n            .regular)\n"
        "        return\n    }\n    app.activate(from: .current)\n}\nfunc show() {\n    Darwin.activate()\n"
        "    NSApplication.shared.setActivationPolicy(.accessory)\n    // window.makeKeyAndOrderFront(nil)\n}\n"
        "func other() {\n    if E2EMode.staysInBackground { log() }\n    window.makeKeyAndOrderFront(nil)\n}\n"),
        ["NSApplication.shared.activate()", "NSApplication.shared.setActivationPolicy(.regular)", "Darwin.activate()",
         "window.makeKeyAndOrderFront(nil)"])
    expect("a wrapped or indirect loop is found", len(NESTED_LOOP.findall(
        "menu.popUp(\n    positioning: nil, at: point, in: view)\nstatusItem.popUpMenu(menu)\n"
        "button.perform(Selector((\"performClick:\")))\nbutton.accessibilityPerformPress()\n"
        "NSPrintOperation(view: view).run()\nRunLoop.current\n    .run(mode: .default, before: .distantFuture)\n"
        "CFRunLoopRunInMode(.defaultMode, 1, false)\nprocess.waitUntilExit()\n"
        "let event = NSApp.nextEvent(matching: .any, until: .distantFuture, inMode: .default, dequeue: true)\n"
        "window.trackEvents(matching: .leftMouseUp, timeout: 1, mode: .eventTracking) { _, _ in }\n"
        "RunLoop.main.acceptInput(forMode: .default, before: .distantFuture)\nlet loop = RunLoop.current\n"
        "loop.run(until: .distantFuture)\ntry child.run()\noverride func accessibilityPerformPress() -> Bool { true }\n"
        "level = .popUpMenu\n")), 12)
    pool = ("func paste() async {\n    let now = focus.snapshot(locatingCaret: true)\n"
            "    let around = await AccessibilityRequests.ask(pid) { focus.surroundings() }\n"
            "    let field = await Blocking.run { fieldEditor.focusedField() }\n"
            "    let changes = AccessibilityLandingFinder().focusChanges(in: pid)\n"
            "    let element = AccessibilityFocusReader.focusedUIElement()\n"
            "    let owner = AccessibilityLandingFinder.owner(of: element)\n"
            "    guard await AccessibilityRequests.ask(pid, { landing.focus(field) }) else { return }\n"
            "    history.select(id, scroll: true)\n    let value = await MainActor.run { fieldEditor.focusedField() }\n}\n"
            "nonisolated struct Reader {\n    func read() -> FocusSnapshot? { focus.snapshot(locatingCaret: true) }\n}\n"
            "// let x = focus.snapshot(locatingCaret: true)\n")
    expect("a helper call in main actor code is found", helper_calls_on_the_main_actor(pool, "Awaaz/Sample.swift"), 4)
    expect("a helper call in a library's main actor code is found", helper_calls_on_the_main_actor(
        "struct Undo {\n    @MainActor func undo() async {\n        _ = field.select(range, in: target)\n    }\n"
        "    func check() -> Bool { field.focusedField() != nil }\n    func later() {\n"
        "        Task.detached { _ = field.focusedField() }\n    }\n}\n", "AwaazInsert/Sample.swift"), 1)
    expect("every way to write audio is found", len(call_statements(WRITER,
        "let file = try AVAudioFile(forWriting: url, settings: settings)\n"
        "ExtAudioFileCreateWithURL(url as CFURL, kAudioFileM4AType, &format, nil, 0, &created)\n"
        "ExtAudioFileWrite(file, frames, list)\nlet handle = try FileHandle(forWritingTo: part)\n"
        "try pcm.write(to: url)\nFileManager.default.createFile(atPath: path, contents: pcm)\n"
        "handle.write(contentsOf: pcm)\nwrite(fd, bytes, count)\nfunc write(_ buffer: AVAudioPCMBuffer) {}\n"
        "let input = try AVAudioFile(forReading: url)\n// ExtAudioFileWrite(file, frames, list)\n")), 8)
    expect("a tap that mutes is found across lines", len(call_statements(MUTING,
        "description.muteBehavior = .unmuted\ndescription.muteBehavior = muting ? .muted : .unmuted\n"
        "description.muteBehavior = .mutedWhenTapped\ndescription.muteBehavior =\n    .muted\n"
        "configure(muteBehavior:\n    .muted)\n")), 4)
    expect("every form of the network is found with its address", network_reaches(
        "let session = URLSession(configuration: .default)\n"
        "let connection = NWConnection(host: host, port: 443, using: .tls)\n"
        "let listener = try NWListener(using: .tcp)\nlet url = URL(string: \"https://example.com/a\")!\n"
        "let other = Foundation.URLSession.shared\n// URLSession.shared.data(from: url)\n"
        "let socket = UnixSocket(path: path)\n"),
        ["let session = URLSession(configuration: .default)",
         "let connection = NWConnection(host: host, port: 443, using: .tls)",
         "let listener = try NWListener(using: .tcp)", 'let url = URL(string: "https://example.com/a")!',
         "let other = Foundation.URLSession.shared"])
    expect("every Core ML prediction but the synchronous one is found", len(core_ml_predictions(
        "let output = try await model.prediction(from: provider, options: options)\n"
        "_ = try await self.pldaRhoModel\n    .prediction(from: provider, options: options)\n"
        "let maybe = try await model?.prediction(from: provider)\n"
        "let first = try await models[0].prediction(from: provider)\n"
        "async let later = model.prediction(from: provider)\n"
        "let typed = try await segmentation.prediction(input: input)\n"
        "protocol Encoding { func prediction(from input: any MLFeatureProvider) async throws -> any MLFeatureProvider }\n"
        "let batches = try await model.predictions(from: batch, options: options)\n"
        "let now = try model.predictionNow(from: provider, options: options)\n"
        "let batch = try fbankModel.predictions(from: batch, options: options)\n"
        "let said = \"a prediction\"  // the prediction\n")), 8)
    expect("a foreign subsystem is found", len(foreign_subsystems(
        "static let subsystem = Bundle.main.bundleIdentifier ?? \"com.razah.awaaz\"\n"
        "static let audio = Logger(subsystem: subsystem, category: \"audio\")\n"
        "private let signposter = OSSignposter(\n    subsystem: \"com.fluidaudio.diarization\",\n"
        "    category: .pointsOfInterest\n)\nstatic let other = Logger(subsystem: \"com.example.other\", category: \"x\")\n"
        "nonisolated static let app = Logger(subsystem: Logger.subsystem, category: \"app\")\n",
        'Bundle.main.bundleIdentifier ?? "com.razah.awaaz"', {"subsystem", "Log.subsystem", "Logger.subsystem"})), 2)
    for code in ("@Suite(.timeLimit(.minutes(1))) struct CardTests {\n@Test func a() {}\n}",
                 "@MainActor @Suite struct CardTests {\n@Test(.timeLimit(.minutes(3)))\nfunc a() async {}\n}",
                 "struct CardTests {\n@Test(.timeLimit(.minutes(1)), arguments: [false, true])\nfunc a(on: Bool) throws {}\n}",
                 "nonisolated struct CardTests {\n@MainActor @Test(.timeLimit(.minutes(1))) func a() {}\n}",
                 "@Suite struct Outer {\n@Suite(.timeLimit(.minutes(1))) struct Inner {\n@Test func a() {}\n}\n}",
                 "@MainActor struct CardTests {\nnonisolated static let said = 1\n@Test(.timeLimit(.minutes(1)))\nfunc a() {}\n}",
                 "nonisolated let said = 1\n@MainActor struct CardTests {\n@Test(.timeLimit(.minutes(1))) func a() {}\n}"):
        expect(f"a limit on a main-actor test is found: {code!r}", len(main_actor_limits(code)), 1)
    for code in ("@Suite nonisolated struct CardTests {\n@Test(.timeLimit(.minutes(1))) func a() {}\n}",
                 "@MainActor struct CardTests {\n@Test(.timeLimit(.minutes(1))) nonisolated func a() {}\n}",
                 "@Suite(.timeLimit(.minutes(10)))\nnonisolated struct SoakTests {\n@Test func a() {}\n}",
                 "struct CardTests {\n@Test(.timeLimit(.minutes(1))) @concurrent func a() async {}\n}",
                 "struct CardTests {\n// @Test(.timeLimit(.minutes(1)))\n@Test func a() {}\n}",
                 'let fixture = "@Test(.timeLimit(.minutes(1))) func a() {}"'):
        expect(f"no main-actor limit: {code!r}", main_actor_limits(code), [])
    expect("a limit is reported as its declaration alone", main_actor_limits(
        "@MainActor @Suite(.timeLimit(.minutes(1))) struct CardTests {\n@Test func a() {}\n}"),
        ["@MainActor @Suite(.timeLimit(.minutes(1))) struct CardTests"])
    split = [s.code for s in statements(
        "description.muteBehavior =\n    muting\n    ? .muted : .unmuted\nTimelineView(\n"
        "    .periodic(from: start, by: 1)\n) { context in\n    Text(\"a\")\n}\nlet value = items\n"
        "    .filter { $0 > 1 }\n")]
    expect("a statement split across lines is one statement", [c in split for c in (
        "description.muteBehavior = muting ? .muted : .unmuted", "TimelineView(.periodic(from: start, by: 1)) { context in",
        "let value = items.filter { $0 > 1 }")], [True, True, True])
    url = statements("let a = 1\n// URLSession.shared\nlet url = URL(string: \"https://example.com\") // a comment\n")
    expect("a statement keeps its line and tells code from strings", (
        [s.line for s in url], url[-1].text, "example" in url[-1].code), (
        [1, 3], 'let url = URL(string: "https://example.com")', False))
    expect("a registry literal is read", read_constant(
        "static let reviewed: [String: SourceScan.Review] = [\n    \"A.swift\": .init(\n"
        "        Array(repeating: \"let a = 1\", count: 2) + [\"x(\\\"y\\\")\", #\"z\\w\"#],\n"
        "        \"why, with \\(ids) and (parens)\"),\n    \"B.swift\": .init([\"b\"], \"why\"),\n]\n",
        "reviewed", "entries")[0], [("A.swift", ["let a = 1", "let a = 1", 'x("y")', "z\\w"], 2), ("B.swift", ["b"], 5)])
    sample = {"Tests/AwaazTests/" + s.suite + ".swift": "" for s in REGISTRIES}
    sample["Tests/AwaazTests/IdleFreeTests.swift"] = SUITE_SAMPLE
    sample["Tests/AwaazTests/CodeRulesTests.swift"] = (
        "static let sharedSubsystem = #\"Bundle.main.bundleIdentifier ?? \"x\"\"#\n"
        "static let subsystems: Set<String> = [\"subsystem\"]\n")
    loop = "func a() async {\n    while true {\n        try? await Task.sleep(for: .seconds(1))\n    }\n}\n"
    good = dict(sample, **{"Sources/Awaaz/A.swift": loop})
    bad = dict(sample, **{"Sources/Awaaz/A.swift": loop + loop.replace("func a", "func b")})
    sleeps = [p for p in check(sample_tree(good)) if "sleepsInLoops" in p]
    expect("a reviewed sleep in a loop passes", sleeps, [])
    sleeps = [p for p in check(sample_tree(bad)) if "sleepsInLoops" in p]
    expect("an unreviewed sleep in a loop fails", len(sleeps), 1)
    stale = [p for p in check(sample_tree(sample)) if "sleepsInLoops" in p]
    expect("a stale entry fails", len(stale), 1)
    unscanned = dict(good, **{"Tests/AwaazTests/IdleFreeTests.swift": SUITE_SAMPLE.replace(
        "static let tickingTimelines", "static let newRule: Reviewed = [:]\n    static let tickingTimelines")})
    expect("a registry with no scan here fails", len([p for p in check(sample_tree(unscanned)) if "newRule" in p]), 1)
    shapes = dict(good, **{"Tests/AwaazTests/NewTests.swift": (
        "struct NewTests {\n    typealias Counted = [String: (count: Int, why: String)]\n"
        "    static let files: Set<String> = [\n        \"Awaaz/A.swift\"\n    ]\n"
        "    static let words: Set<String> = [\"uh\", \"um\"]\n"
        "    static let spelled: Dictionary<String, SourceScan.Review> = [:]\n"
        "    static let aliased: Counted = [:]\n"
        "    static let borrowed: IdleFreeTests.Reviewed = [:]\n"
        "    static let sample = \"static let quoted: Set<String> = [\\\"Awaaz/A.swift\\\"]\"\n"
        "    static let scanned: [String] = [\"Sources\", \"Tests\", \"Package.swift\"]\n}\n")})
    unscanned = sorted(p.split(" ")[2] for p in check(sample_tree(shapes)) if "does not scan" in p)
    expect("every registry shape with no scan here fails", unscanned,
           ["NewTests.aliased", "NewTests.borrowed", "NewTests.files", "NewTests.spelled"])
    expect("a registry with no scan here fails at its declaration",
           sorted(p.split(" ")[0] for p in check(sample_tree(shapes)) if "does not scan" in p),
           ["Tests/AwaazTests/NewTests.swift:3:", "Tests/AwaazTests/NewTests.swift:7:",
            "Tests/AwaazTests/NewTests.swift:8:", "Tests/AwaazTests/NewTests.swift:9:"])
    twice = dict(good, **{"Tests/AwaazTests/IdleFreeTests.swift": SUITE_SAMPLE.replace(
        "        ),\n    ]", "        ),\n        \"Awaaz/A.swift\": (1, \"again\"),\n    ]")})
    expect("a key listed twice fails at its second line", [p.split(" registry")[0] for p in check(sample_tree(twice))
                                                           if "listed at line" in p], ["Tests/AwaazTests/IdleFreeTests.swift:9:"])
    declared = dict(good, **{"Tests/AwaazTests/IdleFreeTests.swift": SUITE_SAMPLE.replace(
        "    static let tickingTimelines", "    static let selfRescheduling: Reviewed = [:]\n    static let tickingTimelines")})
    expect("a registry declared twice fails", len([p for p in check(sample_tree(declared)) if "declared at lines 4, 10" in p]), 1)
    shaped = dict(good, **{"Tests/AwaazTests/IdleFreeTests.swift": SUITE_SAMPLE.replace(
        "\"Awaaz/A.swift\": (\n", "\"Awaaz/A.swift\": .init(\n            [\"x\"],\n")})
    expect("a value of the wrong shape is named, not a crash", [p for p in check(sample_tree(shaped)) if "has a list of texts" in p],
           ["Tests/AwaazTests/IdleFreeTests.swift:6: registry: cannot read IdleFreeTests.sleepsInLoops: \"Awaaz/A.swift\" has "
            "a list of texts, and IdleFreeTests.sleepsInLoops takes a (count, why) pair; write it in that form"])
    gone = dict(good, **{"Tests/AwaazTests/IdleFreeTests.swift": SUITE_SAMPLE.replace(
        "    static let repeatingTimers: Reviewed = [:]\n", "")})
    expect("a registry missing from its suite is named as not declared",
           [p.split(": ", 2)[2] for p in check(sample_tree(gone)) if "repeatingTimers" in p],
           ["IdleFreeTests.repeatingTimers is not declared, and script/registries.py scans for it; declare it or "
            "remove its scan there (ADR 0014 D125)"])
    helper = dict(good, **{"Tests/AwaazTests/CodeRulesTests.swift": (
        "static let shared = #\"Bundle.main.bundleIdentifier ?? \"x\"\"#\n"
        "static let reviewedSubsystems: [String: SourceScan.Review] = [:]\n"
        "static let allowedPredictions: [String: SourceScan.Review] = [:]\n")})
    expect("a missing helper constant is named, not its registry",
           [p.split(": ", 2)[2] for p in check(sample_tree(helper)) if "CodeRulesTests" in p],
           ["cannot read CodeRulesTests.reviewedSubsystems: its scan reads CodeRulesTests.sharedSubsystem, which "
            "is not declared; declare it or change the scan in script/registries.py (ADR 0014 D125)"])
    return failures


def main(argv):
    args = argv[1:]
    if args not in ([], ["--found"], ["--self-test"]):
        print(USAGE, file=sys.stderr)
        return 2
    if args == ["--self-test"]:
        failures = self_test()
        for failure in failures:
            print(failure)
        return 1 if failures else 0
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    if args == ["--found"]:
        print(json.dumps(found_all(Tree.from_disk(root)), sort_keys=True))
        return 0
    problems = check(Tree.from_git(root))
    for line in problems:
        print(line)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
