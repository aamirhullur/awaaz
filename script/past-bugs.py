#!/usr/bin/env -S python3 -I
"""Kinds of mistake that once reached main, each checked as a rule (ADR 0014 D144). A rule states
the class, never the one place it came from, and names the commits that fixed it.

Usage: script/past-bugs.py             check the working tree's tracked files
       script/past-bugs.py --replay    run each rule on its bugs' own commits: it must fail on the
                                       code before the fix, and find less in the code after it
"""

import importlib.util
import os
import re
import subprocess
import sys

USAGE = "usage: past-bugs.py [--replay]"
SELF = "script/past-bugs.py"
FLAGS = "Sources/Awaaz/App/LaunchFlag.swift"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def script_module(name):
    if name in sys.modules:
        return sys.modules[name]
    spec = importlib.util.spec_from_file_location(name, os.path.join(ROOT, "script", f"{name}.py"))
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


registries = script_module("registries")


def matches(pattern):
    """A finder: it takes a file's text and its code, the same text with comments and strings
    blanked, and yields the offset of each hit."""
    compiled = re.compile(pattern)
    return lambda text, code: (m.start() for m in compiled.finditer(code))


def raw(pattern):
    compiled = re.compile(pattern)
    return lambda text, code: (m.start() for m in compiled.finditer(text))


def close(code, opening):
    """The offset of the bracket that closes the one at `opening`. Only its own kind counts: a
    blanked string can leave half of an interpolation's pair behind."""
    depth, pair = 0, {"(": ")", "{": "}"}[code[opening]]
    for index in range(opening, len(code)):
        if code[index] == code[opening]:
            depth += 1
        elif code[index] == pair:
            depth -= 1
            if depth == 0:
                return index
    return len(code) - 1


FUNCTION = re.compile(r"\b(?:func\b|init\s*[(<?!])[^{}]*\{")


def functions(code):
    for found in FUNCTION.finditer(code):
        yield found.end(), close(code, found.end() - 1)


def around(code, offset):
    """The body of the innermost function that holds `offset`, or the whole file."""
    holding = [(start, end) for start, end in functions(code) if start <= offset <= end]
    return holding[-1] if holding else (0, len(code))


def detached_sync(text, code):
    """An `await` anywhere in the body clears it, since the rule cannot tell what holds the thread."""
    for found in re.finditer(r"\bTask\.detached\b(?:\([^{}()]*\))?\s*(\{)|\bTask\.detached\([^{}()]*\boperation:\s*(\{)?", code):
        opening = found.end() - 1
        if not (found[1] or found[2]) or "await" not in code[opening:close(code, opening)]:
            yield found.start()


def loose_then_tight(text, code):
    for start, end in functions(code):
        written = re.search(r"\.write\(\s*to:", code[start:end])
        if written and re.search(r"setAttributes\(|\bchmod\(", code[start + written.end():end]):
            yield start + written.start()


def child_inherits_output(text, code):
    for found in re.finditer(r"\blet\s+(\w+)\s*=\s*Process\(\)", code):
        rest = code[found.end():around(code, found.start())[1]]
        if not all(re.search(rf"\b{found[1]}\.{pipe}\s*=", rest)
                   for pipe in ("standardOutput", "standardError")):
            yield found.start()


def job_flags():
    """The jobs in the table isHeadlessLaunch asks, LaunchFlag.all (ADR 0010 D109)."""
    with open(os.path.join(ROOT, FLAGS), encoding="utf-8") as table:
        return set(re.findall(r'"(--[a-z-]+)": \.init\(\.job\b', table.read()))


def unlisted_headless_flag(text, code):
    runs = re.search(r"func runReplay\(\)[^{]*\{", code)
    listed = re.search(r"var isHeadlessLaunch\b[^{]*\{", code)
    if not runs or not listed:
        return
    flag = r'"(--[a-z-]+)"'
    body = text[listed.end():close(code, listed.end() - 1)]
    known = job_flags() if "LaunchFlag.startsJob" in body else set(re.findall(flag, body))
    end = close(code, runs.end() - 1)
    for found in re.finditer(r"\b(if|guard)\b[^{\n]*(?:argument\(after:|arguments\.contains\()[^\n]*", code[runs.end():end]):
        start = runs.end() + found.start()
        name = re.search(flag, text[start:runs.end() + found.end()])
        opening = code.find("{", start)
        ends = re.search(r"\bQuit\.run\b|\bexit\s*\(|\breturn true\b", code[opening:close(code, opening)])
        if name and name[1] not in known and (found[1] == "guard" or ends):
            yield start


def headless_flags_moved(paths, read):
    """The rule above reads one file; renaming either half would end it with no sign."""
    where = "Sources/Awaaz/App/"
    texts = [read(p) or "" for p in paths if p.startswith(where)]
    if not any("func runReplay()" in t and "var isHeadlessLaunch" in t for t in texts):
        yield (f"{SELF}:1: past-bug: unlisted-headless-flag: no file in {where} holds both runReplay() "
               "and isHeadlessLaunch, so the rule reads nothing; name what replaced them")


def rewrites_all(text, code):
    lines = [0] + [m.end() for m in re.finditer("\n", text)]
    for start, end in functions(code):
        first, last = code.count("\n", 0, start), code.count("\n", 0, end)
        body = text[lines[first]:lines[last]]
        for deleted in re.finditer(r'DELETE FROM (\w+)\s+WHERE \w+ID = \?"', body):
            if re.search(r"\bfor\b", code[start:end]) and re.search(
                    rf"INSERT (?:OR \w+ )?INTO {deleted[1]}\b|\.insert\(", body[deleted.end():]):
                yield start


def soft_wait(text, code):
    for found in re.finditer(r"#expect\(\s*await\s+[\w.]*clock\.run\b", code):
        if re.search(r"\bawait\s+\w+\.value\b", code[found.end():around(code, found.start())[1]]):
            yield found.start()


def exact_poll(text, code):
    for found in re.finditer(r"\beventually\b(?:\([^)]*\))?\s*\{", code):
        body = code[found.end():close(code, found.end() - 1)]
        if re.match(r"\s*(?:_\s*=\s*)?(?:try\?? )?(?:await\s+)?[\w.]+\(", body) and re.search(r"\n\s*return[^\n]*==\s*\d", body):
            yield found.start()


def live_question(text, code):
    for found in re.finditer(r"\.\s*(?:awaazConfirmation|alert|confirmationDialog)\s*\(", code):
        title = re.match(r"[^{}]*?\bisPresented\b", code[found.end():])
        if not title:
            continue
        title = title[0].removesuffix("isPresented")
        first = code.count("\n", 0, found.start())
        written = "\n".join(text.split("\n")[first:first + title.count("\n") + 1]).split("isPresented")[0]
        if re.search(r"\w\s*\(\s*[^)\s]", title) or "\\(" in written:
            yield found.start()


def failed_task_kept(text, code):
    for start, end in functions(code):
        body = code[start:end]
        for guarded in re.finditer(r"\b(?:guard|if)\b[^{}]*?\b(\w+)\s*==\s*nil", body):
            name = guarded[1]
            kept = re.search(rf"(?<![\w.])(?:self\.)?{name}\s*=\s*(\w*[Tt]ask)\b", body)
            if not kept or re.search(rf"(?<!\w){name}\s*=\s*nil", code):
                continue
            made = re.search(rf"\b{name if kept[1] == 'Task' else kept[1]}\s*=\s*Task\b[^{{}}]*\{{", body)
            work = body[made.end():close(body, made.end() - 1)] if made else ""
            swallows = re.search(r"\bcatch\b[^{}]*\{(?![^{}]*\bthrow\b)", work)
            if re.search(r"\btry\s", work) and not swallows:
                yield start + guarded.start()


def refusal_only_logged(text, code):
    for found in re.finditer(r"\bif\s+\w+\s*!=\s*(?:noErr|\.success)\s*\{", code):
        end = close(code, found.end() - 1)
        body = code[found.end():end]
        besides = re.sub(r"\b(?:\w+\.)*(?:[lL]og|logger|print|NSLog)(?:\.\w+)*\([^\n]*", "", body)
        if not re.search(r"\b(?:return|throw|continue|break)\b|=|^\s*(?:\w+\??\.)*\w+\(", besides, re.M) \
                and not code[end + 1:].lstrip().startswith("else"):
            yield found.start()


def commit_per_item(text, code):
    for found in re.finditer(r"\bfor\s+[^{}\n]+\s+in\s+[^{}\n]*\{|\.forEach\s*\{", code):
        end = close(code, found.end() - 1)
        written = re.search(
            r"\btry[?!]?\s+(?:await\s+)?(?:\w+\??\.)*(?:store|takes)\??\.(?:save|delete|record|remove|add|update"
            r"|restore|insert|set)\w*\(", code[found.end():end])
        if written:
            yield found.end() + written.start()


def many_channels(text, code):
    for found in re.finditer(r"AVAudioFormat\(\s*standardFormatWithSampleRate:", code):
        made = code[found.end():close(code, code.index("(", found.start()))]
        channels = re.search(r"\bchannels:\s*(.*)$", made, re.S)
        if channels and not re.fullmatch(r"(?:[12]|Self\.\w+|min\(.*,\s*[12]\))\s*", channels[1], re.S):
            yield found.start()


def value_after_combine(text, code):
    step, opening = re.compile(r"\s*\.(\w+)"), re.compile(r"[ \t]*([({])")
    for found in re.finditer(r"\.accessibilityElement\(\s*children:\s*\.combine\s*\)", code):
        index = found.end()
        while modifier := step.match(code, index):
            if modifier[1] == "accessibilityValue":
                yield found.start()
                break
            index = modifier.end()
            while bracket := opening.match(code, index):
                index = close(code, bracket.start(1)) + 1


def untagged_keys(text, code):
    for found in re.finditer(r"\bCGEventSource\s*\(\s*stateID", code):
        start, end = around(code, found.start())
        if not re.search(r"\.\s*userData\s*=", code[start:end]):
            yield found.start()


def unretried_load(text, code):
    for found in re.finditer(r"\.loadModels\(\s*from:", code):
        start = around(code, found.start())[0]
        if not re.search(r"\bLoadRetry\b", code[start:found.start()]):
            yield found.start()


def self_test_no_workflow_runs(paths, read):
    """Each script that can check itself and that no workflow asks to. This one reads the whole
    tree, so it is not a finder."""
    lines = "\n".join(read(p) or "" for p in paths if p.startswith(".github/workflows/")).split("\n")
    run = "\n".join(line for line in lines if not line.lstrip().startswith("#"))
    for path in paths:
        if re.fullmatch(r"script/[^/]+-selftest\.sh", path):
            command = re.escape(path)
        elif re.fullmatch(r"script/[^/]+\.py", path) and re.search(r"""[\[(,=] ?["']--self-test["']""", read(path) or ""):
            command = rf"python3 -I {re.escape(path)} --self-test"
        else:
            continue
        if not re.search(rf"^\s*(?:- )?(?:run: )?{command}\s*$", run, re.M):
            yield (f"{path}:1: past-bug: orphan-self-test: no workflow runs this self-test, "
                   "so what it checks can break unseen; add a step")


class Rule:
    """`find` runs on every file under `where` that ends with `kind`. `allowed` holds, by file, how
    many hits a person has read and why they are right; `fixed` is False when the fix changed no code
    the rule reads."""

    def __init__(self, name, bugs, where, find, fix, allowed=None, kind=".swift", fixed=True):
        self.name, self.bugs, self.where, self.find = name, bugs, where, find
        self.fix, self.allowed, self.kind, self.fixed = fix, allowed or {}, kind, fixed

    def hits(self, path, text):
        if not path.startswith(self.where) or not path.endswith(self.kind):
            return []
        code = registries.code_of(text) if self.kind == ".swift" else text
        return sorted({text.count("\n", 0, code_line(text, code, at)) + 1 for at in self.find(text, code)})


def code_line(text, code, offset):
    """An offset into `code` as one into `text`: blanking keeps lines, not always their length."""
    if len(text) == len(code):
        return offset
    line = code.count("\n", 0, offset)
    index = 0
    for _ in range(line):
        index = text.index("\n", index) + 1
    return index


TOOL = "a command line tool"
RULES = [
    Rule("detached-sync", ["832079cc"], "Sources/", detached_sync,
         "a Task.detached that awaits nothing holds a thread of the Swift pool while it works; use Blocking.run"),
    Rule("loose-then-tight", ["4425d032"], "Sources/", loose_then_tight,
         "others can read a file between write(to:) and its permissions; create it with its mode, as TakeStore.writeOwnerOnly does",
         {"Sources/Awaaz/E2E/E2EMode.swift": (1, "the end-to-end build's throwaway key")}),
    Rule("child-inherits-output", ["f73cd883"], "Sources/", child_inherits_output,
         "a child left with the app's own output holds a script's pipe open after the app ends; set standardOutput and standardError",
         {"Sources/AwaazAudio/SystemAudioProbe.swift": (1, "stopped before the probe ends"),
          "Sources/AwaazRelaunch/RelaunchWatch.swift": (2, "the relaunch helper, whose own output is /dev/null")}),
    Rule("unlisted-headless-flag", ["f73cd883"], "Sources/Awaaz/App/", unlisted_headless_flag,
         "the flag runs a job without the app, so LaunchFlag.all must call it a job, or the whole app opens around the job"),
    Rule("rewrites-all", ["36135901"], "Sources/AwaazStore/", rewrites_all,
         "deleting every child row to insert them again rewrites and redraws what did not change; write the difference"),
    Rule("fixed-delay", ["36dc1806"], "Sources/", matches(r"\b(?:Task|Thread)\.sleep\b"),
         "a fixed delay is no sign that something has happened; await the event, or sleep on the injected clock",
         {"Sources/Awaaz/App/AppState.swift": (1, "holds the demo pill on screen"),
          "Sources/Awaaz/App/AwaazApp.swift": (1, "the freeze drill"),
          "Sources/Awaaz/App/Presence.swift": (1, "the Dock hop, which macOS reports no end of"),
          "Sources/Awaaz/E2E/MeetingFixture.swift": (1, "the pace of the end-to-end stand-in call"),
          "Sources/Awaaz/History/HistoryModel.swift": (2, "how long a note shows, and when a search counts as slow"),
          "Sources/Awaaz/History/HistoryView.swift": (1, "how long Copied shows"),
          "Sources/Awaaz/Meetings/MeetingDetailView.swift": (1, "how long Copied shows"),
          "Sources/Awaaz/Today/TodayTakeRow.swift": (1, "how long Copied shows"),
          "Sources/Awaaz/Pages/Settings/CalendarAddRows.swift": (1, "how long the waiting wave moves"),
          "Sources/Awaaz/Preview/PreviewSettlingWords.swift": (1, "the end of the words' own fade"),
          "Sources/Awaaz/Reliability/CrashNotice.swift": (1, "looks for the system's crash report, 30 s at most"),
          "Sources/Awaaz/Reliability/HangWatchdog.swift": (1, "the watchdog's own thread"),
          "Sources/Awaaz/Take/FocusReturn.swift": (1, "lets the focus settle once the app is in front (ADR 0001)"),
          "Sources/Awaaz/Take/TakePruner.swift": (1, "until the oldest take is due to go"),
          "Sources/Awaaz/Tools/ListenCheck.swift": (2, TOOL),
          "Sources/Awaaz/Tools/Replay.swift": (1, TOOL),
          "Sources/Awaaz/Tools/ScreenCheck.swift": (1, TOOL),
          "Sources/AwaazAudio/SystemAudioProbe.swift": (1, TOOL),
          "Sources/AwaazCuts/CutTagger.swift": (1, "a deadline"),
          "Sources/AwaazInsert/Carrier.swift": (2, "a deadline, and looking again after a click"),
          "Sources/AwaazParakeet/Download/ModelDownloader.swift": (1, "backs off before resuming a download"),
          "Sources/AwaazSpeech/AppleSpeechRecognizer.swift": (1, "a deadline"),
          "Sources/AwaazStore/KeychainKeyCustody.swift": (1, "backs off between tries at the keychain"),
          "Sources/AwaazWriting/ScriptedWriter.swift": (1, "a stand-in that hangs on purpose")}),
    Rule("ui-test-sleep", ["9641019b"], "Tests/AwaazUITests/", matches(r"\b(?:Task|Thread)\.sleep\b"),
         "a screen test sets the clock it draws with, it never waits for a real one"),
    Rule("wall-clock", ["2c2a5b34"], "Sources/Awaaz/", matches(r"(?<![\w.])Date\(\)|\bDate\.now\b|\bDate\.init\b(?!\s*\()|:\s*Date\??\s*=\s*\.now\b"),
         "read AppClock.now, so a test that sets the time sets it here too",
         {"Sources/Awaaz/FixAWord/FixLearning.swift": (2, "how recent a notice is, against the watch's own times"),
          "Sources/Awaaz/Reliability/CrashNotice.swift": (1, "how recent a crash is, at launch"),
          "Sources/Awaaz/Reliability/HangWatchdog.swift": (1, "names a report file"),
          "Sources/Awaaz/Trace/TraceLine.swift": (1, "where the moving line is now, beside CACurrentMediaTime"),
          "Sources/Awaaz/Today/TodayPage.swift": (1, "an Xcode preview"),
          "Sources/Awaaz/Tools/Replay.swift": (1, TOOL)}),
    Rule("soft-wait", ["c201f139"], "Tests/", soft_wait,
         "when the wait fails, the await after it never ends and the test hangs; make the wait `try #require`", fixed=False),
    Rule("exact-poll", ["f9542e8f"], "Tests/", exact_poll,
         "a poll that acts each time can step past an exact count; compare with >="),
    Rule("sdk-unnamed", ["12b82de2"], "script/", raw(r"xcrun(?![^\n]*--sdk)[^\n]*--show-sdk"),
         "xcrun finds no SDK on some machines unless --sdk names it", kind=".py"),
    Rule("live-question", ["69144df7", "714d3c56"], "Sources/Awaaz/", live_question,
         "a question shown by a Bool is worded again as it closes, from values already gone; show it with item:"),
    Rule("failed-task-kept", ["7ffd9eb7"], "Sources/", failed_task_kept,
         "a task kept once and never set back to nil gives its failure to every later caller"),
    Rule("refusal-only-logged", ["ca7c9ef6"], "Sources/", refusal_only_logged,
         "a call macOS refused is logged and then treated as working; stop, retry or fall back",
         {"Sources/AwaazAudio/AudioDevices.swift": (1, "an open gap: a refused device listener is not asked for again"),
          "Sources/AwaazAudio/CallTap.swift": (1, "an open gap: a refused process listener is not asked for again"),
          "Sources/AwaazAudio/SystemAudioGrant.swift": (1, "the check's tone plays on without following the output")}),
    Rule("commit-per-item", ["a114cff3"], "Sources/Awaaz/", commit_per_item,
         "each store call is a transaction of its own, so a long list freezes the window; give the store the whole list",
         {"Sources/Awaaz/E2E/E2EFixture.swift": (4, "fills the end-to-end build's store at launch"),
          "Sources/Awaaz/FixAWord/FixLearning.swift": (2, "the few words of one fix"),
          "Sources/Awaaz/Take/BoxesModel.swift": (1, "boxes remembered before the store opened"),
          "Sources/Awaaz/Take/TakeCoordinator.swift": (1, "the few takes one paste delivered"),
          "Sources/Awaaz/Tools/VocabularySync.swift": (1, TOOL)}),
    Rule("low-priority", ["55623233"], "Sources/", matches(r"(?:qos|QoS|priority)\b[^\n{]{0,40}\.(?:utility|background)\b"),
         "work a person waits for starves at this priority while the Mac is busy; use userInitiated",
         {"Sources/AwaazParakeet/UnifiedRecognizer.swift": (1, "frees a model from memory"),
          "Sources/AwaazStore/TakeStore+Housekeeping.swift": (1, "housekeeping after the store opens")}),
    Rule("clipboard-owner", ["156d18d5", "6730e7e4"], "Sources/", matches(r"\bNSPasteboard\.general\b"),
         "only the pasteboard reader and writer touch the person's clipboard, so a refused write is seen and tests never reach it",
         {"Sources/AwaazContext/GeneralPasteboardReader.swift": (2, "the reader"),
          "Sources/AwaazInsert/GeneralPasteboardWriter.swift": (3, "the writer")}),
    Rule("text-rules-owner", ["14058ed0"], "Sources/Awaaz/", matches(r"\b(?:DictionaryMatcher|Shaper)\("),
         "text is cleaned through TextRules, or a tool and a take clean it differently",
         {"Sources/Awaaz/Take/TextRules.swift": (4, "the owner")}),
    Rule("many-channels", ["87d4528e"], "Sources/", many_channels,
         "this AVAudioFormat is nil above two channels; pass 1, 2 or min(_, 2)"),
    Rule("value-after-combine", ["9fa60baa"], "Sources/", value_after_combine,
         "VoiceOver never reads a value set after .combine; put it in the label"),
    Rule("unretried-load", ["2b035679"], "Sources/AwaazParakeet/", unretried_load,
         "one failed load on a busy Mac leaves dictation without its model; load inside LoadRetry"),
    Rule("untagged-keys", ["1a27914b"], "Sources/", untagged_keys,
         "keys posted with no userData look like the person's own; tag the source"),
]


def problems(paths, read):
    found = []
    for rule in RULES:
        for path in paths:
            if not path.startswith(rule.where) or not path.endswith(rule.kind):
                continue
            lines = rule.hits(path, read(path) or "")
            allowed = rule.allowed.get(path, (0, ""))[0]
            if len(lines) > allowed:
                where = f"{path}:{lines[-1]}"
                known = f" (lines {', '.join(map(str, lines))}; {allowed} reviewed in {SELF})" if allowed else ""
                found.append(f"{where}: past-bug: {rule.name}: {rule.fix}{known}; the mistake "
                             f"{', '.join(rule.bugs)} fixed. If this one is right, list the file "
                             f"with the reason in RULES, {SELF}")
            elif len(lines) < allowed:
                found.append(f"{SELF}:1: past-bug: {rule.name} allows {allowed} in {path}, "
                             f"which has {len(lines)} now; lower it")
        if SELF in paths:
            found += [f"{SELF}:1: past-bug: {rule.name} allows {path}, which is not in the repo; remove it"
                      for path in rule.allowed if path not in paths]
    found += self_test_no_workflow_runs(paths, read)
    return found + (list(headless_flags_moved(paths, read)) if SELF in paths else [])


def git(*args, data=None):
    return subprocess.run(["git", "-C", ROOT, *args], input=data, capture_output=True, check=True).stdout


def at(revision, touched):
    """The text of each touched file at the revision, those it lacks left out."""
    texts = {}
    listing = git("cat-file", "--batch", data="".join(f"{revision}:{p}\n" for p in touched).encode())
    index = 0
    for path in touched:
        end = listing.index(b"\n", index)
        header = listing[index:end]
        index = end + 1
        if not header.endswith(b"missing"):
            size = int(header.split()[2])
            texts[path] = listing[index:index + size].decode("utf-8", "replace")
            index += size + 1
    return texts


def count(rule, texts):
    return sum(len(rule.hits(path, text)) for path, text in texts.items())


def replay():
    failures = []
    for rule in RULES:
        for bug in rule.bugs:
            touched = [p for p in git("show", "--format=", "--name-only", "-z", bug).decode().split("\0") if p]
            if not rule.fixed:
                touched = [p for p in git("ls-tree", "-r", "--name-only", bug + "^", "--", rule.where).decode().splitlines()]
            before, after = count(rule, at(bug + "^", touched)), count(rule, at(bug, touched))
            right = before > 0 and (after < before or not rule.fixed)
            print(f"{'ok  ' if right else 'FAIL'} {rule.name}: {bug} has {before} before the fix, {after} after")
            if not right:
                failures.append(rule.name)
    print(f"{len(RULES)} rules, {sum(len(r.bugs) for r in RULES)} past bugs, {len(failures)} not caught")
    return failures


def main(argv):
    if argv[1:] not in ([], ["--replay"]):
        print(USAGE, file=sys.stderr)
        return 2
    if argv[1:] == ["--replay"]:
        return 1 if replay() else 0
    paths = [p for p in git("ls-files", "-z").decode().split("\0") if os.path.isfile(os.path.join(ROOT, p))]

    def read(path):
        with open(os.path.join(ROOT, path), encoding="utf-8") as handle:
            return handle.read()
    found = problems(paths, read)
    print("\n".join(found) or "past-bugs: none found")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
