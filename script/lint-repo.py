#!/usr/bin/env python3
"""Checks the repo's text and metadata: python3 -I script/lint-repo.py [--self-test] [--pr] [--commit REV].

With --commit it checks the tree of that commit instead of the working tree's tracked files, so a
pre-push hook can lint the commit it pushes. The registry rule is script/registries.py."""

import concurrent.futures
import fnmatch
import functools
import importlib.util
import io
import multiprocessing
import os
import re
import subprocess
import sys
import time
import tokenize

USAGE = "usage: lint-repo.py [--self-test] [--pr] [--commit REV]"

BINARY_EXTENSIONS = {
    ".png", ".jpg", ".jpeg", ".gif", ".heic", ".webp", ".tiff", ".icns", ".mov", ".mp4", ".m4v",
    ".wav", ".m4a", ".caf", ".aiff", ".flac", ".mp3", ".f64", ".aar",
}

ASCII_ALLOWED = {
    "THIRD_PARTY_LICENSES.md": "copied license texts keep their own characters",
}
ASCII_ALLOWED_PREFIXES = {
    "Sources/AwaazParakeet/FluidAudio/": "copied third-party code keeps its upstream text",
    "Sources/AwaazSpeakers/FluidAudio/": "copied third-party code keeps its upstream text",
}

AUDIO_EXTENSIONS = {".wav", ".m4a", ".caf", ".aiff", ".flac", ".mp3"}
AUDIO_ALLOWED = {
    "Tests/AwaazSpeakersTests/Fixtures/synth.flac": "synthetic voices made for the speaker tests",
}
PICTURE_EXTENSIONS = {
    ".png", ".jpg", ".jpeg", ".gif", ".heic", ".webp", ".tiff", ".icns",
    ".mov", ".mp4", ".m4v",
}
PICTURE_FOLDERS = ("/__Snapshots__/", "Tests/AwaazE2ETests/References/")
PICTURE_ALLOWED = {
    "assets/*.png": "README screenshots of the fixture's made-up takes, and the icon",
    "Sources/Awaaz/Resources/menubar*.png": "menu bar icons the app ships",
    "Resources/Icons/*.icns": "app icons the app ships",
}

MARKDOWN_ROOT_ALLOWED = {
    "AGENTS.md", "CLAUDE.md", "README.md", "CHANGELOG.md", "SECURITY.md",
    "THIRD_PARTY_LICENSES.md",
}

PERSONAL_ALLOWED = {
    "THIRD_PARTY_LICENSES.md": "copyright lines of copied code name their upstream authors",
}
EMAIL_DOMAINS_ALLOWED = {
    "zoom.us": "a call service's own host: the meeting tests show an address there is no call link",
    "meet.google.com": "a call service's own host: the meeting tests show an address there is no call link",
}

ENV_ALLOWED = {
    "SNAPSHOT_TESTING_RECORD": "read by the swift-snapshot-testing package, not by this repo",
}

ADR_SCANNED = ("Sources/", "Tests/", "script/", ".github/", ".claude/", "Extensions/", "Package.swift")

GENERATED_PATHS = {
    "Resources/embedded.provisionprofile": "written by script/profile-probe.sh, machine bound and ignored",
    "Resources/Models/": "the model folder a build copies into the app bundle",
}

TITLE_TYPES = ("feat", "fix", "perf", "docs", "refactor", "chore", "test", "ci", "style")
CHANGELOG_EXEMPT = {"test", "ci", "chore", "docs", "refactor", "style"}
BODY_HEADINGS = ("## Why", "## Scope", "## Verification")


class Repo:
    def __init__(self, root, paths, texts=None, disk=True):
        self.root = root
        self.paths = sorted(paths)
        self._texts = dict(texts or {})
        self._undecodable = set()
        self._disk = disk

    @classmethod
    def from_git(cls, root):
        out = subprocess.run(
            ["git", "-C", root, "ls-files", "-z"], capture_output=True, check=True
        ).stdout
        paths = [p for p in out.decode("utf-8").split("\0") if p]
        return cls(root, [p for p in paths if os.path.isfile(os.path.join(root, p))])

    # ADR 0014 D125
    @classmethod
    def from_commit(cls, root, revision):
        listing = subprocess.run(
            ["git", "-C", root, "ls-tree", "-r", "-z", revision], capture_output=True, check=True
        ).stdout
        blobs = []
        for entry in listing.split(b"\0"):
            if not entry:
                continue
            meta, path = entry.split(b"\t", 1)
            mode, kind, sha = meta.split(b" ")
            if kind == b"blob" and mode != b"120000":
                blobs.append((path.decode("utf-8"), sha))
        batch = subprocess.run(
            ["git", "-C", root, "cat-file", "--batch"], input=b"".join(sha + b"\n" for _, sha in blobs),
            capture_output=True, check=True,
        ).stdout
        repo = cls(root, [path for path, _ in blobs], disk=False)
        index = 0
        for path, _ in blobs:
            header_end = batch.index(b"\n", index)
            size = int(batch[index:header_end].split(b" ")[2])
            data = batch[header_end + 1:header_end + 1 + size]
            index = header_end + 1 + size + 1
            try:
                repo._texts[path] = None if b"\0" in data else data.decode("utf-8")
            except UnicodeDecodeError:
                repo._undecodable.add(path)
                repo._texts[path] = None
        return repo

    def text(self, path):
        if path not in self._texts and not self._disk:
            return None
        if path not in self._texts:
            try:
                with open(os.path.join(self.root, path), "rb") as handle:
                    data = handle.read()
                self._texts[path] = None if b"\0" in data else data.decode("utf-8")
            except UnicodeDecodeError:
                self._undecodable.add(path)
                self._texts[path] = None
            except OSError:
                self._texts[path] = None
        return self._texts[path]

    def is_text(self, path):
        if os.path.splitext(path)[1].lower() in BINARY_EXTENSIONS:
            return False
        return self.text(path) is not None

    def undecodable(self, path):
        self.text(path)
        return path in self._undecodable

    def words(self, prefixes):
        found = set()
        for path in self.paths:
            if path.startswith(prefixes) and path.endswith((".swift", ".sh", ".py", ".mjs", ".js", ".yml")):
                found.update(re.findall(r"[A-Za-z_][A-Za-z0-9_]*", self.text(path) or ""))
        return found



def problem(path, line, rule, message):
    return f"{path}:{line}: {rule}: {message}"


def line_of(text, index):
    return text.count("\n", 0, index) + 1



POINTER = re.compile(r"(?://|#) ADR (\d{4}) D(\d+)")


def comment_language(path, text):
    extension = os.path.splitext(path)[1]
    languages = {".swift": "swift", ".py": "python", ".sh": "shell", ".bash": "shell", ".zsh": "shell",
                 ".yml": "yaml", ".yaml": "yaml", ".js": "javascript", ".mjs": "javascript"}
    if extension:
        return languages.get(extension)
    first = text.split("\n", 1)[0]
    if not first.startswith("#!"):
        return None
    if "python" in first:
        return "python"
    return "shell" if re.search(r"\b(ba|z)?sh\b", first) else None


def hash_comment(line):
    quote, escaped = None, False
    for index, char in enumerate(line):
        if escaped:
            escaped = False
        elif quote:
            if char == "\\" and quote == '"':
                escaped = True
            elif char == quote:
                quote = None
        elif char == "#" and (index == 0 or line[index - 1] in " \t"):
            return index
        elif char in "'\"" and (index == 0 or line[index - 1] in " \t:,-[{=("):
            quote = char
    return None


def comments(path, text):
    language = comment_language(path, text)
    lines = text.split("\n")
    if language == "python":
        try:
            tokens = list(tokenize.generate_tokens(io.StringIO(text).readline))
        except (tokenize.TokenError, SyntaxError):
            return []
        return [(token.start[0], token.string.strip()) for token in tokens if token.type == tokenize.COMMENT]
    if language == "javascript":
        return [(number, line.strip()) for number, line in enumerate(lines, 1) if line.strip().startswith("//")]
    found = []
    if language == "swift":
        blocks = []
        quoted = swift_strings(text, blocks) + blocks
        offset = 0
        for number, line in enumerate(lines, 1):
            index = line.find("//")
            while index >= 0 and any(start <= offset + index < end for start, end in quoted):
                index = line.find("//", index + 1)
            if index >= 0:
                found.append((number, line[index:].strip()))
            offset += len(line) + 1
    elif language == "shell":
        for number, line in enumerate(lines, 1):
            index = hash_comment(line)
            if index is not None:
                found.append((number, line[index:].strip()))
    elif language == "yaml":
        block = None
        for number, line in enumerate(lines, 1):
            indent = len(line) - len(line.lstrip(" "))
            if not line[indent:].strip():
                continue
            if block is not None:
                if indent > block:
                    continue
                block = None
            index = hash_comment(line)
            if index is not None:
                found.append((number, line[index:].strip()))
            content = (line if index is None else line[:index]).strip(" ")
            if re.search(r"(^|[:\-\s])[|>][+\-]?[0-9]?[+\-]?$", content):
                block = len(re.match(r"(?: |- )*", line).group(0))
    return found


def check_adr(repo):
    problems = []
    decisions = {}
    records = {}
    headings = {}
    for path in repo.paths:
        match = re.fullmatch(r"docs/adr/(\d{4})-.+\.md", path)
        if not match:
            continue
        if match.group(1) in records:
            problems.append(problem(path, 1, "adr", f"record number {match.group(1)} is also {records[match.group(1)]}"))
        records[match.group(1)] = path
        seen = {}
        for number, line in enumerate((repo.text(path) or "").split("\n"), 1):
            heading = re.match(r"### D(\d+)\.", line)
            if not heading:
                continue
            decision = int(heading.group(1))
            if decision in seen:
                problems.append(problem(path, number, "adr", f"D{decision} is also at line {seen[decision]}"))
            seen[decision] = number
            headings[(match.group(1), decision)] = (path, number)
        decisions[match.group(1)] = decisions.get(match.group(1), set()) | set(seen)
    named = set()
    for path in repo.paths:
        if not path.startswith(ADR_SCANNED) or not repo.is_text(path):
            continue
        text = repo.text(path) or ""
        for _, comment in comments(path, text):
            match = POINTER.fullmatch(comment)
            if match:
                named.add((match.group(1), int(match.group(2))))
        quoted = None
        for pointer in re.finditer(r"\bADR (\d{4}) D(\d+)\b", text):
            record, decision = pointer.group(1), int(pointer.group(2))
            if path.startswith("Tests/") and path.endswith(".swift"):
                quoted = swift_strings(text) if quoted is None else quoted
                if any(start <= pointer.start() < end for start, end in quoted):
                    continue
            if decision in decisions.get(record, set()):
                continue
            problems.append(problem(
                path, line_of(text, pointer.start()), "adr",
                f"ADR {record} D{decision} names no ### D{decision}. in docs/adr/{record}-*.md"))
    for (record, decision), (path, number) in sorted(headings.items()):
        if (record, decision) not in named:
            problems.append(problem(
                path, number, "adr", f"D{decision} has no ADR {record} D{decision} pointer beside the code it governs"))
    return problems



# ADR 0014 D141
SWIFT_OPENING = re.compile(r'//|/\*|#*"')
SWIFT_BLOCK_EDGE = re.compile(r"/\*|\*/")


# ADR 0014 D141
@functools.cache
def swift_string_edge(delimiter, hashes):
    """What the scan of an open string stops at: its closer, an escape unless the string is raw,
    and the end of the line unless it is multi-line."""
    edges = [re.escape(delimiter + hashes)]
    if not hashes:
        edges.append(r"\\")
    if delimiter == '"':
        edges.append(r"\n")
    return re.compile("|".join(edges))


# ADR 0014 D141
def swift_strings(text, blocks=None):
    """The (start, end) of each string literal, and in blocks of each block comment, jumping from
    one opening to the next."""
    ranges = []
    index = 0
    while opening := SWIFT_OPENING.search(text, index):
        start, found = opening.start(), opening.group()
        if found == "//":
            end = text.find("\n", start)
            index = len(text) if end < 0 else end
            continue
        if found == "/*":
            depth, index = 1, start + 2
            while depth:
                edge = SWIFT_BLOCK_EDGE.search(text, index)
                if not edge:
                    index = len(text)
                    break
                depth += 1 if edge.group() == "/*" else -1
                index = edge.end()
            if blocks is not None:
                blocks.append((start, index))
            continue
        quote = opening.end() - 1
        delimiter = '"""' if text.startswith('"""', quote) else '"'
        edges = swift_string_edge(delimiter, found[:-1])
        cursor = quote + len(delimiter)
        while edge := edges.search(text, cursor):
            if edge.group() == "\\":
                cursor = edge.start() + 2
                continue
            cursor = edge.start() if edge.group() == "\n" else edge.end()
            break
        else:
            cursor = max(cursor, len(text))
        ranges.append((start, cursor))
        index = cursor
    return ranges


def ascii_allowed(path):
    return path in ASCII_ALLOWED or path.startswith(tuple(ASCII_ALLOWED_PREFIXES))


def check_ascii(repo):
    problems = []
    for path in repo.paths:
        if repo.undecodable(path) and os.path.splitext(path)[1].lower() not in BINARY_EXTENSIONS:
            problems.append(problem(path, 1, "ascii", "not UTF-8 text and not a known binary type"))
            continue
        if not repo.is_text(path) or ascii_allowed(path):
            continue
        text = repo.text(path)
        if text is None:
            continue
        for number, line in enumerate(text.split("\n"), 1):
            bad = sorted({c for c in line if ord(c) > 127})
            if bad:
                names = ", ".join(f"U+{ord(c):04X}" for c in bad)
                problems.append(problem(path, number, "ascii", f"non-ASCII {names}"))
    return problems



def is_plain(line):
    stripped = line.strip()
    if not stripped:
        return False
    if re.match(r"(#{1,6}\s|[-*+]\s|\d+[.)]\s|\||>|<|---|\*\*\*|___|\[[^\]]+\]:)", stripped):
        return False
    return True


TABLE_DELIMITER = re.compile(r"\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)+\|?\s*")


def not_paragraph_lines(lines):
    skipped = set()
    for index, line in enumerate(lines):
        if index and TABLE_DELIMITER.fullmatch(line) and "|" in lines[index - 1]:
            row = index - 1
            while row < len(lines) and "|" in lines[row] and lines[row].strip():
                skipped.add(row)
                row += 1
    block = False
    for index, line in enumerate(lines):
        indented = re.match(r"( {4,}|\t)\S", line) is not None
        if not line.strip():
            continue
        if indented and (block or index == 0 or not lines[index - 1].strip()):
            block = True
            skipped.add(index)
        else:
            block = False
    return skipped


def check_paragraphs(repo):
    problems = []
    for path in repo.paths:
        if not path.endswith(".md"):
            continue
        lines = (repo.text(path) or "").split("\n")
        fence = None
        previous_plain = False
        start = 0
        if lines and lines[0] == "---":
            end = next((i for i in range(1, len(lines)) if lines[i] == "---"), 0)
            start = end + 1
        skipped = not_paragraph_lines(lines)
        for number in range(start, len(lines)):
            line = lines[number]
            opener = re.match(r"\s*(```+|~~~+)", line)
            if number in skipped and not fence and not opener:
                previous_plain = False
                continue
            if fence:
                if opener and opener.group(1)[0] == fence[0] and len(opener.group(1)) >= len(fence):
                    fence = None
                previous_plain = False
                continue
            if opener:
                fence = opener.group(1)
                previous_plain = False
                continue
            plain = is_plain(line)
            if plain and previous_plain:
                problems.append(problem(path, number + 1, "paragraph", "a paragraph continues on a second line; join it to the line above"))
            previous_plain = plain
    return problems


def front_matter_end(lines):
    if lines and lines[0] == "---":
        return next((i for i in range(1, len(lines)) if lines[i] == "---"), 0) + 1
    return 0


def prose_lines(lines):
    fence = None
    for index in range(front_matter_end(lines), len(lines)):
        opener = re.match(r"\s*(```+|~~~+)", lines[index])
        if fence:
            if opener and opener.group(1)[0] == fence[0] and len(opener.group(1)) >= len(fence):
                fence = None
            continue
        if opener:
            fence = opener.group(1)
            continue
        yield index, lines[index]


def check_heading_blanks(repo):
    problems = []
    for path in repo.paths:
        if not path.endswith(".md"):
            continue
        lines = (repo.text(path) or "").split("\n")
        start = front_matter_end(lines)
        for index, line in prose_lines(lines):
            if not re.match(r"#{1,6}(\s|$)", line):
                continue
            if index > start and lines[index - 1].strip():
                problems.append(problem(path, index + 1, "heading-blank", "no blank line before this heading; a merge that joins two additions drops it"))
            if index + 1 < len(lines) and lines[index + 1].strip():
                problems.append(problem(path, index + 1, "heading-blank", "no blank line after this heading"))
    return problems


LIST_ITEM = re.compile(r"\s*(?:[-*+]|\d+[.)])\s")


def check_changelog_lists(repo):
    if "CHANGELOG.md" not in repo.paths:
        return []
    lines = (repo.text("CHANGELOG.md") or "").split("\n")
    problems = []
    last_item = None
    for index, line in prose_lines(lines):
        if not line.strip():
            continue
        item = LIST_ITEM.match(line) is not None
        if item and last_item is not None and index > last_item + 1 and not any(lines[i].strip() for i in range(last_item + 1, index)):
            problems.append(problem("CHANGELOG.md", last_item + 2, "changelog-list", "a blank line splits one section's list; delete it so the items stay one list"))
        last_item = index if item else None
    return problems


# ADR 0014 D136
def check_change_files(repo):
    changelog = script_module("changelog")
    problems = []
    for path in repo.paths:
        if not path.startswith(changelog.FOLDER):
            continue
        if not changelog.is_change_file(path):
            problems.append(problem(path, 1, "change-file", "a change file is changes/<name>.md, the name in lowercase letters, digits and hyphens, with nothing else in changes/"))
            continue
        for line, message in changelog.parse(repo.text(path) or "")[1]:
            problems.append(problem(path, line, "change-file", f"{message} (script/changelog.py shows the form)"))
    return problems



HOME_PATH = re.compile(r"/(?:Users|home)/([A-Za-z0-9._-]+)/")
EMAIL = re.compile(r"[A-Za-z0-9._%+-]+@([A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,})")
EXAMPLE_DOMAIN = re.compile(r"(^|\.)(example\.(com|org|net)|[a-z0-9-]+\.example|example|invalid|test|localhost)$")


def check_personal(repo):
    problems = []
    for path in repo.paths:
        if not repo.is_text(path) or path in PERSONAL_ALLOWED:
            continue
        text = repo.text(path)
        if text is None:
            continue
        for match in HOME_PATH.finditer(text):
            if match.group(0).startswith("/home/") and match.group(1) == "runner":
                continue
            if re.search(r"https?://[A-Za-z0-9.-]+$", text[: match.start()]):
                continue
            problems.append(problem(path, line_of(text, match.start()), "personal", "absolute home path; use ~ or a variable"))
        for match in EMAIL.finditer(text):
            domain = match.group(1).lower()
            if match.group(0).startswith("git@"):
                continue
            if domain == "users.noreply.github.com" or domain in EMAIL_DOMAINS_ALLOWED or EXAMPLE_DOMAIN.search(domain):
                continue
            problems.append(problem(path, line_of(text, match.start()), "personal", "email address; use an example domain"))
    return problems



def check_media(repo):
    problems = []
    for path in repo.paths:
        ext = os.path.splitext(path)[1].lower()
        if ext in AUDIO_EXTENSIONS and path not in AUDIO_ALLOWED:
            problems.append(problem(path, 1, "media", "tracked audio; only reviewed synthetic fixtures may be committed"))
        if ext in PICTURE_EXTENSIONS:
            if any(folder in "/" + path for folder in PICTURE_FOLDERS):
                continue
            if any(fnmatch.fnmatchcase(path, pattern) for pattern in PICTURE_ALLOWED):
                continue
            problems.append(problem(path, 1, "media", "image or movie outside snapshot and reference folders; upload screenshots to the PR instead"))
    return problems



def check_markdown_placement(repo):
    problems = []
    for path in repo.paths:
        if not path.endswith(".md"):
            continue
        if path in MARKDOWN_ROOT_ALLOWED:
            continue
        if re.fullmatch(r"docs/adr/[^/]+\.md", path) or path.startswith(script_module("changelog").FOLDER):
            continue
        problems.append(problem(path, 1, "md-placement", "Markdown is only the root files, docs/adr/ and change files in changes/; put a fact in code where it is needed (a usage line, an error message, a check), and keep plans and notes out of the repo"))
    return problems



def doc_ref_files(repo):
    for path in repo.paths:
        if path in ("AGENTS.md", "CLAUDE.md", "README.md"):
            yield path
        elif re.fullmatch(r"docs/[^/]+\.md", path):
            yield path


TOP_LEVEL = ("Sources/", "Tests/", "script/", "docs/", ".github/", ".claude/", "Resources/", "assets/")
CODE_PREFIXES = ("Sources/", "Tests/", "script/", ".github/", ".claude/", "Package.swift")


def path_exists(repo, token):
    token = token.rstrip("/.,:;)")
    if not token:
        return True
    if any(token == g.rstrip("/") or token.startswith(g) for g in GENERATED_PATHS if g.endswith("/")) or token in GENERATED_PATHS:
        return True
    if any(c in token for c in "*?[<{$"):
        pattern = re.sub(r"<[^>]*>", "*", token)
        if "$" in pattern or "{" in pattern:
            return True
        return any(fnmatch.fnmatchcase(p, pattern) or fnmatch.fnmatchcase(p, pattern + "/*") for p in repo.paths)
    return token in repo.paths or any(p.startswith(token + "/") for p in repo.paths)


def script_paths(repo, name):
    return [p for p in repo.paths if p == name or p.endswith("/" + name)]


def prints_usage(text):
    return bool(re.search(r"usage:", text, re.IGNORECASE))


# ADR 0014 D127
TYPE_DECLARATION = re.compile(r"\b(?:struct|class|enum|actor|extension)\s+([A-Z][A-Za-z0-9_]*(?:\.[A-Z][A-Za-z0-9_]*)*)")
TEST_ID = re.compile(r"([A-Z][A-Za-z0-9]*(?:/[A-Z][A-Za-z0-9]*)*)/([a-z][A-Za-z0-9]*)?")


class TestIds:
    def __init__(self, repo):
        self.targets = {p.split("/")[1] for p in repo.paths if p.startswith("Tests/") and p.count("/") > 1}
        self.files = []
        for path in repo.paths:
            if path.startswith("Tests/") and path.endswith(".swift"):
                text = repo.text(path) or ""
                types = {part for name in TYPE_DECLARATION.findall(text) for part in name.split(".")}
                self.files.append((types, set(re.findall(r"\bfunc\s+([a-z][A-Za-z0-9_]*)", text))))

    def problem(self, suites, test=None):
        shown = "/".join(suites)
        if len(suites) == 1 and suites[0] in self.targets:
            return None
        declaring = [funcs for types, funcs in self.files if set(suites) <= types]
        if not declaring:
            return f"`{shown}` is no suite declared in Tests/; cite the type a --filter matches, not a file name"
        if test and not any(test in funcs for funcs in declaring):
            return f"test `{test}` is not in suite `{shown}`"
        return None


def check_doc_refs(repo):
    problems = []
    test_ids = TestIds(repo)
    code_words = repo.words(CODE_PREFIXES)
    env_cache = {}
    for path in doc_ref_files(repo):
        text = repo.text(path) or ""
        in_fence = False
        for number, line in enumerate(text.split("\n"), 1):
            if re.match(r"\s*```", line):
                in_fence = not in_fence
                continue
            spans = [line.strip()] if in_fence else re.findall(r"`([^`\n]+)`", line)
            for span in spans:
                for message in span_problems(repo, span, test_ids, code_words, env_cache, in_fence):
                    problems.append(problem(path, number, "doc-refs", message))
    problems += check_links(repo)
    return problems


LINK = re.compile(r"\]\(([^)\s]+)(?:\s+\"[^\"]*\")?\)|\b(?:src|srcset|href)=\"([^\"]+)\"")


def check_links(repo):
    problems = []
    for path in repo.paths:
        if not path.endswith(".md"):
            continue
        in_fence = False
        for number, line in enumerate((repo.text(path) or "").split("\n"), 1):
            if re.match(r"\s*(```|~~~)", line):
                in_fence = not in_fence
                continue
            if in_fence:
                continue
            for match in LINK.finditer(re.sub(r"`[^`]*`", "", line)):
                target = (match.group(1) or match.group(2)).split("#", 1)[0].split("?", 1)[0]
                if not target or re.match(r"[a-z][a-z0-9+.-]*:", target, re.IGNORECASE):
                    continue
                if target.startswith("/"):
                    resolved = target.lstrip("/")
                else:
                    resolved = os.path.normpath(os.path.join(os.path.dirname(path), target))
                if resolved == "." or path_exists(repo, resolved):
                    continue
                problems.append(problem(path, number, "doc-refs", f"link to `{target}` resolves to no tracked path"))
    return problems


def span_problems(repo, span, test_ids, code_words, env_cache, in_fence):
    tokens = re.split(r"\s+|&&|\|\||;|\(|\)", span.strip())
    tokens = [t.strip("'\"") for t in tokens if t]
    script = None
    for token in tokens:
        if token.startswith(TOP_LEVEL) or token.startswith(("./script/",)):
            clean = token[2:] if token.startswith("./") else token
            if not path_exists(repo, clean):
                yield f"`{clean}` is not a tracked path"
            elif clean.rstrip("/") in repo.paths and re.search(r"\.(sh|py)$", clean):
                script = clean
            continue
        if re.fullmatch(r"[A-Za-z0-9_-]+\.(sh|py)", token):
            found = script_paths(repo, token)
            if not found:
                yield f"`{token}` names no tracked script"
            else:
                script = found[0]
            continue
        env = re.fullmatch(r"\$?\{?([A-Z][A-Z0-9]*_[A-Z0-9_]+)\}?(=.*)?", token)
        if env:
            name = env.group(1)
            if name not in env_cache:
                env_cache[name] = name in code_words or name in ENV_ALLOWED
            if not env_cache[name]:
                yield f"`{name}` is not used anywhere in the code"
            continue
        flag = re.fullmatch(r"(--[a-z0-9][a-z0-9-]*)(=.*)?", token)
        if flag and script:
            body = repo.text(script) or ""
            if prints_usage(body) and flag.group(1) not in body:
                yield f"`{script}` has no {flag.group(1)} flag"
            continue
        test = TEST_ID.fullmatch(token)
        if test:
            message = test_ids.problem(test.group(1).split("/"), test.group(2))
            if message:
                yield message
    if in_fence:
        return
    whole = span.strip()
    if re.fullmatch(r"[A-Z][A-Za-z0-9]*(Tests|Test|Snapshots)", whole):
        message = test_ids.problem([whole])
        if message:
            yield message
    elif re.fullmatch(r"[a-z]+[A-Z][A-Za-z0-9]*", whole) and len(whole) >= 12:
        if whole not in code_words:
            yield f"`{whole}` names nothing in the code"


def check_python_isolated(repo):
    problems = []
    for path in repo.paths:
        if not (re.fullmatch(r"script/[^/]+\.sh", path) or re.fullmatch(r"\.claude/skills/.+/scripts/[^/]+\.sh", path)):
            continue
        for number, line in enumerate((repo.text(path) or "").split("\n"), 1):
            code = line.split(" #", 1)[0]
            if code.lstrip().startswith("#"):
                continue
            for call in re.finditer(r"(?<![\w/.-])python3(?![\w.-])(\s+\S+)?", code):
                before = code[: call.start()]
                if re.search(r"(command\s+-v|which|type)\s+$", before):
                    continue
                argument = (call.group(1) or "").strip()
                if argument != "-I" and not argument.startswith("-I"):
                    problems.append(problem(path, number, "python-isolated", "python3 without -I"))
    return problems



def check_title(title):
    problems = []
    if any(ord(c) > 127 for c in title):
        problems.append("the title is not ASCII")
    match = re.fullmatch(r"(%s)\([a-z0-9-]+\): (.+)" % "|".join(TITLE_TYPES), title)
    if not match:
        problems.append("the title is not `type(scope): summary` with a known type")
        return problems
    words = match.group(2).split(" ")
    if not all(re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9'.-]*[A-Za-z0-9],?|[A-Za-z0-9],?", w) for w in words):
        problems.append("the summary has something other than plain words")
    elif not 3 <= len(words) <= 6:
        problems.append(f"the summary has {len(words)} words, not 3 to 6")
    return problems


def check_commits(messages):
    problems = []
    for sha, message in messages:
        lines = message.rstrip("\n").split("\n")
        if len(lines) > 1:
            problems.append(f"commit {sha[:12]} has more than one line (no body, no trailers)")
    return problems


def check_body(body):
    text = (body or "").replace("\r\n", "\n")
    text = re.sub(r"<!--.*?-->", "", text, flags=re.DOTALL)
    text = re.sub(r"^(```|~~~).*?^\1[^\n]*$", "", text, flags=re.DOTALL | re.MULTILINE)
    lines = {line.rstrip() for line in text.split("\n")}
    return [f"the description has no `{h}` heading" for h in BODY_HEADINGS if h not in lines]


# ADR 0014 D136
def check_changelog(title, changed, added, deleted, new_items):
    """changed, added and deleted are the pull request's paths; new_items is how many more items
    CHANGELOG.md has under Unreleased at its head than where it forked from main."""
    is_change = script_module("changelog").is_change_file
    problems = []
    if new_items > 0 and not any(is_change(p) for p in deleted):
        problems.append("it adds a line under Unreleased in CHANGELOG.md, which conflicts with every open pull request that adds one; put the line in a new file under changes/ instead (script/changelog.py shows the form)")
    kind = title.split("(", 1)[0]
    if kind not in CHANGELOG_EXEMPT and any(p.startswith(("Sources/", "Resources/")) for p in changed) and not any(is_change(p) for p in added):
        problems.append(f"a {kind} change to Sources/ or Resources/ adds no file under changes/ saying what changed for the person (script/changelog.py shows the form)")
    return problems


def git(root, *args):
    return subprocess.run(["git", "-C", root, *args], capture_output=True, text=True, check=True).stdout


def changelog_at(root, rev):
    try:
        return git(root, "show", f"{rev}:CHANGELOG.md")
    except subprocess.CalledProcessError:
        return ""


def check_pull_request(root):
    title = os.environ.get("PR_TITLE", "")
    body = os.environ.get("PR_BODY", "")
    base = os.environ.get("PR_BASE_SHA", "")
    head = os.environ.get("PR_HEAD_SHA", "")
    if not (title and base and head):
        return [problem("pull-request", 1, "pr", "PR_TITLE, PR_BASE_SHA and PR_HEAD_SHA must be set")]
    fork = git(root, "merge-base", base, head).strip()
    log = git(root, "log", "--format=%H%x00%B%x01", f"{fork}..{head}")
    messages = [tuple(entry.strip("\n").split("\0", 1)) for entry in log.split("\x01") if entry.strip()]
    status = [line.split("\t") for line in git(root, "diff", "--name-status", "--no-renames", fork, head).split("\n") if line]
    changed = [path for _, path in status]
    added = [path for kind, path in status if kind == "A"]
    deleted = [path for kind, path in status if kind == "D"]
    items = [len(script_module("changelog").unreleased_items(changelog_at(root, rev))) for rev in (fork, head)]
    problems = []
    problems += [problem("pull-request", 1, "pr-title", m) for m in check_title(title)]
    problems += [problem("pull-request", 1, "pr-commits", m) for m in check_commits(messages)]
    problems += [problem("pull-request", 1, "pr-body", m) for m in check_body(body)]
    problems += [problem("pull-request", 1, "pr-changelog", m) for m in check_changelog(title, changed, added, deleted, items[1] - items[0])]
    return problems


SCRIPT_MODULES = {}


def script_module(name):
    if name not in SCRIPT_MODULES:
        path = os.path.join(os.path.dirname(os.path.abspath(__file__)), f"{name}.py")
        spec = importlib.util.spec_from_file_location(name, path)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        SCRIPT_MODULES[name] = module
    return SCRIPT_MODULES[name]


def registries_module():
    return script_module("registries")


def check_registries(repo):
    registries = registries_module()
    return registries.check(registries.Tree(repo.paths, repo.text))


# ADR 0014 D144
def check_past_bugs(repo):
    return script_module("past-bugs").problems(repo.paths, repo.text)


MUTATING_FUNC = re.compile(r"\bmutating\s+func\s+([A-Za-z_]\w*)\s*(?:<[^>(]*>)?\s*\(")
CONDITION_MACRO = re.compile(r"#(expect|require)\s*\(")
ARGUMENT_LABEL = re.compile(r"\s*([A-Za-z_]\w*)\s*:(?!:)")
EFFECT = re.compile(r"\b(?:try|await|unsafe)\b")
MEMBER_CALL = re.compile(r"(?P<receiver>[A-Za-z_]\w*(?:\s*[?!]?\s*\.\s*[A-Za-z_]\w*)*?)\s*[?!]?\s*\.\s*(?P<name>[A-Za-z_]\w*)\s*\(", re.S)


def literal_view(text):
    """Swift code with comments blanked and each string, regex or backtick byte as S, so a
    literal argument still counts as an argument; interpolations and newlines stay."""
    lexer = registries_module().Lexer(text)
    lexer.shebang()
    lexer.swift_code(closing=False)
    view = bytearray(lexer.blanked)
    for index, (blanked, kept) in enumerate(zip(lexer.blanked, lexer.uncommented)):
        if blanked != kept and kept not in (ord("\n"), ord(" ")):
            view[index] = ord("S")
    return view.decode("utf-8", "replace")


def top_level_parts(inner):
    parts, depth, start = [], 0, 0
    for index, char in enumerate(inner):
        if char in "([{":
            depth += 1
        elif char in ")]}":
            depth -= 1
        elif char == "," and depth == 0:
            parts.append(inner[start:index])
            start = index + 1
    parts.append(inner[start:])
    return [part for part in parts if part.strip()]


def matching_open(code, close):
    depth = 0
    for index in range(close, -1, -1):
        if code[index] == ")":
            depth += 1
        elif code[index] == "(":
            depth -= 1
            if depth == 0:
                return index
    return -1


def labels_of(inner):
    return tuple(found.group(1) if (found := ARGUMENT_LABEL.match(part)) else "_" for part in top_level_parts(inner))


def parameters_of(inner):
    parameters = []
    for part in top_level_parts(inner):
        head, _, rest = part.partition(":")
        if head.split():
            parameters.append((head.split()[0], "=" in rest))
    return tuple(parameters)


def fits(labels, parameters):
    taken = 0
    for label, has_default in parameters:
        if taken < len(labels) and labels[taken] == label:
            taken += 1
        elif not has_default:
            return False
    return taken == len(labels)


def unwrapped(condition):
    condition = condition.strip()
    while True:
        if condition.startswith("!"):
            condition = condition[1:].strip()
        elif condition.startswith("(") and registries_module().closing(condition, 0) == len(condition) - 1 \
                and len(top_level_parts(condition[1:-1])) == 1:
            condition = condition[1:-1].strip()
        else:
            return condition


def mutable_in_scope(code, macro, root):
    body = code[max([0] + [found.start() for found in re.finditer(r"\bfunc\s", code[:macro])]):macro]
    name = re.escape(root)
    return re.search(rf"\bvar\s+{name}\b|\b{name}\s*:\s*inout\b", body) is not None


# ADR 0014 D129
def check_expect_mutating(repo):
    swift = [path for path in repo.paths if path.endswith(".swift") and path.startswith(("Sources/", "Tests/"))]
    views = {path: literal_view(repo.text(path) or "") for path in swift}
    mutating = {}
    for code in views.values():
        for found in MUTATING_FUNC.finditer(code):
            opening = found.end() - 1
            inner = code[opening + 1:registries_module().closing(code, opening)]
            mutating.setdefault(found.group(1), set()).add(parameters_of(inner))
    problems = []
    for path in swift:
        if not path.startswith("Tests/"):
            continue
        code = views[path]
        for macro in CONDITION_MACRO.finditer(code):
            statement = re.split(r"[=;{}(\n]", code[max(0, macro.start() - 200):macro.start()])[-1]
            effects = set(EFFECT.findall(statement))
            if effects & {"await", "unsafe"} or (macro.group(1) == "expect" and "try" in effects):
                continue
            opening = macro.end() - 1
            arguments = top_level_parts(code[opening + 1:registries_module().closing(code, opening)])
            if not arguments or ARGUMENT_LABEL.match(arguments[0]) or EFFECT.search(arguments[0]):
                continue
            condition = unwrapped(arguments[0])
            if not condition.endswith(")"):
                continue
            call_open = matching_open(condition, len(condition) - 1)
            call = MEMBER_CALL.fullmatch(condition[:call_open + 1])
            if not call or call.group("name") not in mutating:
                continue
            labels = labels_of(condition[call_open + 1:-1])
            if not any(fits(labels, parameters) for parameters in mutating[call.group("name")]):
                continue
            receiver = re.sub(r"\s+", "", call.group("receiver"))
            if not mutable_in_scope(code, macro.start(), re.match(r"\w+", receiver).group(0)):
                continue
            signature = call.group("name") + "(" + "".join(label + ":" for label in labels) + ")"
            first = opening + 1 + len(arguments[0]) - len(arguments[0].lstrip())
            problems.append(problem(path, line_of(code, first), "expect-mutating",
                f"{receiver}.{signature} calls a mutating func as the whole condition of #{macro.group(1)}, which "
                "Swift Testing turns into a closure over an immutable $0, so it does not compile; "
                "put the call in a let before the macro and check the let"))
    return problems


ANY_MACRO = re.compile(r"#[A-Za-z_]\w*\s*\(")
PLAIN_TRY = re.compile(r"\btry\b(?![?!])")
THROWS_HERE = re.compile(r"\btry\b(?![?!])|\bthrow\b")
BLOCK_WORDS = {"if", "guard", "while", "for", "switch", "catch", "else", "repeat", "defer"}
BODY_WORDS = {
    "func", "init", "deinit", "subscript", "get", "set", "willSet", "didSet",
    "struct", "class", "enum", "extension", "actor", "protocol",
}
MODIFIERS = {
    "public", "private", "fileprivate", "internal", "package", "open", "static", "final", "override",
    "nonisolated", "mutating", "nonmutating", "lazy", "weak", "unowned", "convenience", "required",
    "dynamic", "indirect", "isolated",
}
VALUE_STATEMENT = re.compile(r"(?:^|\breturn|[^=!<>]=)\s*(?:(?:try|await)\s+)*(if|switch|do)\b")
CONTINUED_BY = re.compile(r"^(?:\.|\?\.|&&|\|\||->|\)|\]|(?:else|where|async|throws|rethrows)\b)")
CONTINUES = (",", "(", "[", "=", "&&", "||", "->", ".", "+")


def braces_of(code):
    pairs, opened = {}, []
    for index, char in enumerate(code):
        if char == "{":
            opened.append(index)
        elif char == "}" and opened:
            pairs[opened.pop()] = index
    return pairs


def brace_statement(code, opening):
    """The statement a brace opens, as one line, or None when the brace sits inside an
    argument list or an array, where only a closure can."""
    depth, index = 0, opening - 1
    while index >= 0:
        char = code[index]
        if char in ")]":
            depth += 1
        elif char in "([":
            if depth == 0:
                return None
            depth -= 1
        elif char in "{};" and depth == 0:
            break
        index -= 1
    lines, line, depth = [], [], 0
    for char in code[index + 1:opening]:
        depth += (char in "([") - (char in ")]")
        if char == "\n" and depth == 0:
            lines.append("".join(line).strip())
            line = []
        else:
            line.append(char)
    lines = [text for text in lines + ["".join(line).strip()] if text]
    first = len(lines) - 1
    while first > 0 and (CONTINUED_BY.match(lines[first]) or lines[first - 1].endswith(CONTINUES)):
        first -= 1
    return " ".join(lines[max(first, 0):])


def brace_kind(code, opening):
    """closure, do, block (another statement's body) or body (a declaration's)."""
    statement = brace_statement(code, opening)
    if statement is None or statement.endswith((":", "=")):
        return "closure"
    value = VALUE_STATEMENT.search(statement)
    if value:
        return "do" if value.group(1) == "do" else "block"
    index = 0
    while True:
        attribute = re.match(r"\s*@[\w.]+\s*", statement[index:])
        word = re.match(r"\s*([A-Za-z_]\w*)(?:\s*\(\s*set\s*\))?", statement[index:])
        if attribute:
            index += attribute.end()
            if statement[index:index + 1] == "(":
                index = registries_module().closing(statement, index) + 1
        elif word and word.group(1) in MODIFIERS:
            index += word.end()
        else:
            break
    first = word.group(1) if word else ""
    if first == "do":
        return "do"
    if first in BLOCK_WORDS:
        return "block"
    if first in BODY_WORDS:
        return "body"
    if first in ("var", "let"):
        rest, depth = statement[index:], 0
        for position, char in enumerate(rest):
            depth += (char in "([") - (char in ")]")
            if char == "=" and depth == 0 and rest[position - 1] not in "=!<>" and rest[position + 1:position + 2] != "=":
                return "closure"
        return "body"
    return "closure"


def macro_arguments(code):
    return [(found.end() - 1, registries_module().closing(code, found.end() - 1)) for found in ANY_MACRO.finditer(code)]


def outside(spans, code, start, stop, pattern):
    """Each match of pattern in code[start:stop] that lies in none of spans."""
    return [found for found in pattern.finditer(code, start, stop)
            if not any(left < found.start() < right for left, right in spans)]


def catches_all(code, close, pairs):
    """Whether the catch clauses after a do block's closing brace end in a bare catch."""
    while True:
        clause = re.match(r"\s*catch\b([^{]*)\{", code[close + 1:])
        if not clause:
            return False
        if not clause.group(1).strip():
            return True
        close = pairs.get(close + clause.end(), len(code))


def closure_throws(code, opening, close, pairs, kinds, macros):
    signature = code[opening + 1:close].split("\n", 1)[0]
    if re.search(r"\bthrows\b[^{}]*\bin\b", signature):
        return True
    hidden = [(left, right) for left, right in macros if opening < left < close]
    hidden += [(inner, pairs[inner]) for inner in pairs
               if opening < inner < close and (kinds[inner] in ("closure", "body")
                                                or kinds[inner] == "do" and catches_all(code, pairs[inner], pairs))]
    return bool(outside(hidden, code, opening + 1, close, THROWS_HERE))


# ADR 0014 D135
def check_try_in_expect(repo):
    problems = []
    for path in repo.paths:
        if not (path.startswith("Tests/") and path.endswith(".swift")):
            continue
        code = swift_scan(repo.text(path) or "")[0]
        if not CONDITION_MACRO.search(code):
            continue
        pairs = braces_of(code)
        kinds = {opening: brace_kind(code, opening) for opening in pairs}
        macros = macro_arguments(code)
        decided = {}
        for macro in CONDITION_MACRO.finditer(code):
            opening = macro.end() - 1
            close = registries_module().closing(code, opening)
            inner = [(left, pairs[left]) for left in pairs if opening < left < close]
            inner += [(left, right) for left, right in macros if opening < left < close]
            tries = outside(inner, code, opening + 1, close, PLAIN_TRY)
            if not tries:
                continue
            closure = None
            for brace in sorted((b for b in pairs if b < macro.start() < pairs[b]), reverse=True):
                kind = kinds[brace]
                if kind == "body" or (kind == "do" and re.match(r"\s*catch\b", code[pairs[brace] + 1:])):
                    break
                if kind == "closure":
                    closure = brace
                    break
            if closure is None:
                continue
            if closure not in decided:
                decided[closure] = closure_throws(code, closure, pairs[closure], pairs, kinds, macros)
            if decided[closure]:
                continue
            problems.append(problem(path, line_of(code, tries[0].start()), "try-in-expect",
                f"the try inside #{macro.group(1)}(...) is the only try in its closure (line {line_of(code, closure)}), "
                "and Swift decides whether a closure throws from the trys it can see, never one inside a macro's "
                "arguments, so the closure is non-throwing and the build fails with 'errors thrown from here are "
                "not handled'; hoist the call: `let x = try ...` before the macro, then check x in it"))
    return problems


TEST_ONLY_ALLOWED = {
    "Sources/Awaaz/App/AppClock.swift: freeze": "test seam: pins the app's clock and calendar for one test's body",
    "Sources/Awaaz/E2E/E2EFixture.swift: missedTodayID": "fixture data the E2E app loads; tests find the missed take by it",
    "Sources/Awaaz/E2E/E2EFixture.swift: todayWords": "fixture data the E2E app loads; tests derive the Today page's expected count from it",
    "Sources/Awaaz/E2E/E2EFixture.swift: weekTakes": "fixture data the E2E app loads; tests derive the expected week from it",
    "Sources/Awaaz/E2E/PostedHotkey.swift: appReadEveryPress": "test seam: a test waits until the app has read every posted key press",
    "Sources/Awaaz/FixAWord/FixLearning.swift: weighed": "test seam: a test waits for the fix weighing in flight to finish",
    "Sources/Awaaz/Meetings/MeetingCoordinator.swift: levelsHeld": "test seam: tests check no audio levels stay held after a phrase",
    "Sources/Awaaz/Meetings/MeetingCoordinator.swift: hasWindowDue": "test seam: tests check a phrase stays queued rather than dropped",
    "Sources/Awaaz/Meetings/MeetingCoordinator.swift: readsCallWindow": "test seam: tests check the call window is read only when it should be",
    "Sources/Awaaz/MenuBar/CardHold.swift: isHolding": "test seam: tests wait for a card's hold to start",
    "Sources/Awaaz/Take/TakeCoordinator.swift: takePhases": "test seam: tests read every take's phase (ADR 0013 D390)",
    "Sources/Awaaz/Take/TakeCoordinator.swift: carryCheck": "test seam: tests await the carry check in flight",
    "Sources/Awaaz/Take/TakeCoordinator.swift: boxLearning": "test seam: tests await the learning from a fixed box in flight",
    "Sources/Awaaz/Take/TakePruner.swift: pruning": "test seam: tests await the prune in flight",
    "Sources/AwaazHotkey/HotkeyMonitor.swift: untappedEdges": "test seam: key edges without the event tap (ADR 0013 D398)",
    "Sources/AwaazInsert/FieldWatchEngine.swift: watchCount": "test seam: tests count the field watches held",
    "Sources/AwaazInsert/FieldWatchEngine.swift: pendingCount": "test seam: tests count the field watches pending",
    "Sources/AwaazParakeet/FluidAudio/LiveUnifiedEngine.swift: waitingRuns": "test seam: tests wait for encoder runs queued for their turn",
    "Sources/AwaazParakeet/UnifiedRecognizer.swift: wholeRunsWaiting": "test seam: tests wait for whole-take runs queued (ADR 0002 D191)",
    "Sources/AwaazSpeakers/SpeakerPass.swift: mostHeldSeconds": "test seam: tests and the real-call bench bound the audio a pass holds",
    "Sources/AwaazSpeakers/SpeakerPass.swift: holdsModels": "test seam: tests check a pass lets its models go",
    "Sources/AwaazSpeakers/SpeakerPass.swift: skippedWindows": "test seam: tests count the windows a pass skipped",
    "Sources/AwaazWriting/PromptBuilder.swift: PromptBuilder": "unwired by decision until a writer exists (2026-12-11, ADR 0006 D48): the only reader of a profile's edit level, tone, lists and instruction, which no screen sets since the Apps page was removed",
    "Sources/AwaazWriting/ScriptedWriter.swift: ScriptedWriter": "unwired until the writer step lands: the stand-in writer the E2E app will run in place of a model (ADR 0008 D138)",
    "Sources/Awaaz/History/HistoryModel.swift: dayDirection": "unwired, owner decision pending: no view slides the new day in from its arrow's side (ADR 0011 D126)",
    "Sources/AwaazStore/TakeStore+Meetings.swift: updateLine": "unwired, owner decision pending: no screen lets a person fix a meeting line's text",
}
DECLARATION = re.compile(
    r"(?m)^(?P<modifiers>[ \t]*(?:@[\w.]+(?:\([^)\n]*\))?\s+)*(?:(?:public|internal|package|open|private|fileprivate|static|final"
    r"|override|nonisolated|mutating|nonmutating|lazy|weak|unowned|convenience|required|dynamic|indirect|class|isolated)"
    r"(?:\([^)\n]*\))?\s+)*)(?P<kind>func|var|let|struct|class|enum|actor|protocol|typealias)\s+(?P<name>[A-Za-z_]\w*)")
TYPE_BODY = re.compile(r"\b(?:struct|class|enum|actor|extension|protocol)\b")
DECLARED_NAME = re.compile(
    r"(?<!func )(?<!var )(?<!let )(?<!case )(?<!struct )(?<!class )(?<!enum )(?<!actor )(?<!protocol )(?<!typealias )"
    r"(?<![\w])([A-Za-z_]\w*)")
ASSIGNED_NAME = re.compile(r"(?m)(?:^|[{;])[ \t]*(?:self\.)?([A-Za-z_]\w*)[ \t]*=(?!=)")


def test_only_declarations(repo):
    registries = registries_module()
    found = []
    for path in repo.paths:
        if not (path.startswith("Sources/") and path.endswith(".swift")):
            continue
        code = registries.code_of(repo.text(path) or "")
        matches = list(DECLARATION.finditer(code))
        stacks = registries.brace_stacks(code, [match.start("kind") for match in matches])
        for match in matches:
            modifiers = match.group("modifiers")
            if re.search(r"\b(?:private|fileprivate)\b(?!\s*\()", modifiers) or re.search(r"\boverride\b|@objc\b|@IBAction\b|@main\b", modifiers):
                continue
            headers = registries.headers_of(code, stacks[match.start("kind")])
            if any(not TYPE_BODY.search(header) or re.search(r"\bprotocol\b", header) for header in headers):
                continue
            found.append((path, line_of(code, match.start("kind")), match.group("name")))
    return found


# ADR 0014 D130
def check_test_only(repo, allowed=None):
    allowed = TEST_ONLY_ALLOWED if allowed is None else allowed
    registries = registries_module()
    uses, tested = {}, set()
    for path in repo.paths:
        if not path.endswith(".swift"):
            continue
        code = registries.code_of(repo.text(path) or "")
        if path.startswith("Sources/"):
            for name in DECLARED_NAME.findall(code):
                uses[name] = uses.get(name, 0) + 1
            for name in ASSIGNED_NAME.findall(code):
                uses[name] -= 1
        elif path.startswith("Tests/"):
            tested.update(re.findall(r"[A-Za-z_]\w*", code))
    problems, flagged = [], set()
    for path, line, name in test_only_declarations(repo):
        if name not in tested or uses.get(name, 0):
            continue
        key = f"{path}: {name}"
        flagged.add(key)
        if key not in allowed:
            problems.append(problem(path, line, "test-only",
                f"{name} is used only by Tests, never by the app; wire it in, delete it, or list it in "
                "TEST_ONLY_ALLOWED in script/lint-repo.py with why only tests need it"))
    here = "script/lint-repo.py"
    source = repo.text(here) or ""
    for key in sorted(set(allowed) - flagged):
        at = source.find(f'"{key}"')
        problems.append(problem(here, line_of(source, at) if at >= 0 else 1, "test-only",
            f"TEST_ONLY_ALLOWED lists {key}, which is no longer a declaration only Tests use; remove the entry"))
    return problems

IMPORTED = re.compile(
    r"(?m)^[ \t]*(?:@\w+(?:\([^)\n]*\))?[ \t]+)*(?:(?:public|package|internal|private|fileprivate)[ \t]+)?import[ \t]+"
    r"(?:(?:struct|class|enum|protocol|func|let|var|typealias)[ \t]+)?(\w+)")
CASE_LINE = re.compile(r"(?m)^[ \t]*(?:indirect[ \t]+)?case[ \t]+([a-z]\w*.*)$")
SHARED_MEMBER = re.compile(r"\bpublic[ \t]+(?:nonisolated[ \t]+)?static[ \t]+(?:let|var|func)[ \t]+(\w+)")
MEMBER_NAME = re.compile(r"\b(?:let|var|func|case)[ \t]+`?([a-z]\w*)`?")
BARE_MEMBER = re.compile(r"(?<![\w\])?!}\"`>.])(?<!\brounded\()\.([a-z]\w*)\b")
# ADR 0014 D138
SYSTEM_MEMBERS = set(
    "all clear command commit contains control disabled down dropped element error failure fixed format general joined key "
    "limit minutes muted nanoseconds none off option shift sound standard success system type".split())
TESTING_NAME = re.compile(r"@(?:Test|Suite)\b|#(?:expect|require)\b|\bCustomTestStringConvertible\b|\bIssue\.record\b")


def target_of(path):
    return path.split("/")[1] if path.count("/") > 1 else ""


def case_names(line):
    flat, depth = [], 0
    for char in line:
        depth += (char == "(") - (char == ")")
        if depth == 0 and char != ")":
            flat.append(char)
    return re.findall(r"(?:^|,)[ \t]*`?([a-z]\w*)", re.sub(r"=[^,]*", "", "".join(flat)))


# ADR 0014 D138
def check_member_imports(repo):
    codes, homes, shared = {}, {}, set()
    for path in repo.paths:
        if not (path.startswith(("Sources/", "Tests/")) and path.endswith(".swift")):
            continue
        code = codes[path] = registries_module().code_of(repo.text(path) or "")
        for name in MEMBER_NAME.findall(code):
            homes.setdefault(name, set()).add(target_of(path))
        for line in CASE_LINE.findall(code):
            for name in case_names(line):
                homes.setdefault(name, set()).add(target_of(path))
                shared.add(name)
        shared.update(SHARED_MEMBER.findall(code))
    problems = []
    for path, code in codes.items():
        seen = set(IMPORTED.findall(code)) | {target_of(path)}
        told = set()
        testing = TESTING_NAME.search(code)
        if testing and "Testing" not in seen:
            problems.append(problem(path, line_of(code, testing.start()), "member-import",
                f"{testing.group(0)} is declared in Testing, which this file does not import; add `import Testing`"))
        for use in BARE_MEMBER.finditer(code):
            name = use.group(1)
            if name in told or name not in shared or name in SYSTEM_MEMBERS or homes[name] & seen:
                continue
            told.add(name)
            wanted = " or ".join(f"`import {home}`" for home in sorted(homes[name]) if not home.endswith("Tests"))
            problems.append(problem(path, line_of(code, use.start()), "member-import",
                f".{name} is declared in {', '.join(sorted(homes[name]))}, which this file does not import, so the build "
                f"fails with 'not available due to missing import'; add {wanted or 'the import'}, or list the name in "
                "SYSTEM_MEMBERS in script/lint-repo.py if it is the system's"))
    return problems


TEST_ARGUMENTS = re.compile(r"@Test[ \t]*\(")
TYPE_CONSTANT = re.compile(r"(?m)^[ \t]*((?:(?:private|fileprivate|package|public|nonisolated)[ \t]+)*)static[ \t]+let[ \t]+(\w+)")
TYPE_LINE = re.compile(r"[ \t]*(?:(?:@\w+(?:\([^)]*\))?|\w+)[ \t]+)*(?:struct|enum|class|actor|extension)[ \t]+(\w+)")
MAIN_ACTOR_TARGET = re.compile(r'name:\s*"(\w+Tests)"(?:(?!\bname:).)*?swiftSettings:\s*app\b', re.S)


def type_around(code, at):
    """The line that opens the type around the declaration at this offset, and the type's name."""
    line = code[code.rfind("\n", 0, at) + 1:]
    indent = len(line) - len(line.lstrip(" "))
    for line in reversed(code[:at].split("\n")):
        opens = TYPE_LINE.match(line)
        if opens and len(line) - len(line.lstrip(" ")) < indent:
            return line, opens.group(1)
    return "", ""


# ADR 0014 D138
def check_test_arguments(repo):
    targets = set(MAIN_ACTOR_TARGET.findall(repo.text("Package.swift") or "")) if "Package.swift" in repo.paths else set()
    problems = []
    for path in repo.paths:
        if not (path.startswith("Tests/") and path.endswith(".swift") and target_of(path) in targets):
            continue
        code = registries_module().code_of(repo.text(path) or "")
        held = set()
        for constant in TYPE_CONSTANT.finditer(code):
            opening, owner = type_around(code, constant.start(1))
            if "nonisolated" not in constant.group(1) + opening:
                held.add((owner, constant.group(2)))
        for test in TEST_ARGUMENTS.finditer(code) if held else ():
            close = registries_module().closing(code, test.end() - 1)
            for name in sorted(name for owner, name in held if owner == type_around(code, test.start())[1]):
                use = re.search(rf"(?<![\w.]){name}\b(?!\s*:)|\bSelf\.{name}\b", code[test.end():close])
                if use:
                    problems.append(problem(path, line_of(code, test.end() + use.start()), "test-arguments",
                        f"{name} belongs to the main actor in this target and @Test reads its arguments off it, so the "
                        f"build fails; declare it `nonisolated static let {name}`"))
    return problems


TARGET_CALL = re.compile(r"\.(?:target|executableTarget|testTarget|plugin|macro)\(")


def call_end(text, opening):
    depth, index, quoted = 0, opening, False
    while index < len(text):
        char = text[index]
        if quoted:
            if char == "\\":
                index += 1
            elif char == '"':
                quoted = False
        elif char == '"':
            quoted = True
        elif char in "([":
            depth += 1
        elif char in ")]":
            depth -= 1
            if depth == 0:
                return index
        index += 1
    return len(text)


# ADR 0014 D132
def check_package_excludes(repo):
    text = repo.text("Package.swift") or ""
    problems = []
    for call in TARGET_CALL.finditer(text):
        body = text[call.end() - 1:call_end(text, call.end() - 1) + 1]
        name = re.search(r'\bname:\s*"([^"]+)"', body)
        excluded = re.search(r"\bexclude:\s*\[([^\]]*)\]", body)
        if not name or not excluded:
            continue
        path = re.search(r'\bpath:\s*"([^"]+)"', body)
        root = path.group(1) if path else ("Tests/" if call.group(0) == ".testTarget(" else "Sources/") + name.group(1)
        for entry in re.finditer(r'"([^"]*)"', excluded.group(1)):
            wanted = f"{root.rstrip('/')}/{entry.group(1).strip('/')}"
            if wanted in repo.paths or any(other.startswith(wanted + "/") for other in repo.paths):
                continue
            at = call.end() - 1 + excluded.start(1) + entry.start()
            problems.append(problem("Package.swift", line_of(text, at), "package-exclude",
                f"{name.group(1)} excludes {entry.group(1)}, but {wanted} is not in the repo; "
                "SwiftPM warns about it on every build, so remove the entry"))
    return problems



SNAPSHOT_FOLDER = "/__Snapshots__/"
SNAPSHOT_HELPERS = {
    "Snapshots.assertImage": ((), "named: name, fileID: fileID"),
    "Snapshots.assertScreens": (("Appearance",), 'named: "\\(name)-\\(appearance.rawValue)"'),
    "Snapshots.assertWindow": (("WindowSize", "Appearance"), 'named: "\\(name)-\\(size.rawValue)"'),
}
SNAPSHOT_DIRECT = re.compile(r"\b(?:verifySnapshot|assertSnapshot|assertSnapshots)\s*\(")
SNAPSHOT_BASE_CALL = re.compile(r"(?<![\w.])Snapshots\s*\.\s*(assertImage|assertScreens|assertWindow)\s*\(")
SWIFT_FUNC = re.compile(r"\bfunc\s+([A-Za-z_]\w*)\s*(?:<[^>{]*>)?\s*\(")
SWIFT_ENUM = re.compile(r"\benum\s+(\w+)\b[^{]*\{")
WILDCARD = None


def swift_scan(text):
    """Swift code with comments blanked and each string literal's own text as S, its
    interpolations kept as code, so brackets balance; and each literal by its start, as
    (end, pieces), a piece its text or an interpolation's (start, stop)."""
    code, literals, length = list(text), {}, len(text)

    def blank(start, stop, mark):
        for index in range(start, min(stop, length)):
            if code[index] != "\n":
                code[index] = mark

    def string(start):
        hashes = len(re.match(r"#*", text[start:]).group(0))
        quote = start + hashes
        delimiter = '"""' if text.startswith('"""', quote) else '"'
        closer, escape = delimiter + "#" * hashes, "\\" + "#" * hashes
        index, pieces, piece = quote + len(delimiter), [], []
        blank(start, index, "S")
        while index < length:
            if text.startswith(closer, index):
                blank(index, index + len(closer), "S")
                index += len(closer)
                break
            if delimiter == '"' and text[index] == "\n":
                break
            if text.startswith(escape, index):
                after = index + len(escape)
                if after < length and text[after] == "(":
                    blank(index, after, "S")
                    close = scan(after + 1, ")")
                    pieces += ["".join(piece), (after + 1, close)]
                    piece = []
                    index = close + 1
                    continue
                if after < length:
                    piece.append({"n": "\n", "t": "\t", "0": "\0"}.get(text[after], text[after]))
                blank(index, after + 1, "S")
                index = after + 1
                continue
            piece.append(text[index])
            blank(index, index + 1, "S")
            index += 1
        pieces.append("".join(piece))
        literals[start] = (index, [p for p in pieces if p != ""])
        return index

    def scan(index, stop):
        depth = 0
        while index < length:
            char = text[index]
            if text.startswith("//", index):
                end = text.find("\n", index)
                end = length if end < 0 else end
                blank(index, end, " ")
                index = end
                continue
            if text.startswith("/*", index):
                start, nesting, index = index, 1, index + 2
                while index < length and nesting:
                    if text.startswith("/*", index):
                        nesting, index = nesting + 1, index + 2
                    elif text.startswith("*/", index):
                        nesting, index = nesting - 1, index + 2
                    else:
                        index += 1
                blank(start, index, " ")
                continue
            if char == '"' or (char == "#" and re.match(r"#+\"", text[index:])):
                index = string(index)
                continue
            if char in "([{":
                depth += 1
            elif char in ")]}":
                if depth == 0 and char == stop:
                    return index
                depth -= 1
            index += 1
        return length

    scan(0, None)
    return "".join(code), literals


def bracket_close(code, opening):
    pairs = {"(": ")", "{": "}", "[": "]"}
    depth = 0
    for index in range(opening, len(code)):
        if code[index] in "([{":
            depth += 1
        elif code[index] in ")]}":
            depth -= 1
            if depth == 0:
                return index if code[index] == pairs[code[opening]] else -1
    return -1


def bracket_parts(code, opening, close):
    spans, depth, start = [], 0, opening + 1
    for index in range(opening + 1, close):
        if code[index] in "([{":
            depth += 1
        elif code[index] in ")]}":
            depth -= 1
        elif code[index] == "," and depth == 0:
            spans.append((start, index))
            start = index + 1
    spans.append((start, close))
    return [(start, stop) for start, stop in spans if code[start:stop].strip()]


def argument_spans(code, opening, close):
    arguments = {}
    for start, stop in bracket_parts(code, opening, close):
        label = re.match(r"\s*([A-Za-z_]\w*)\s*:(?!:)", code[start:stop])
        arguments[label.group(1) if label else "_"] = (start + label.end() if label else start, stop)
    return arguments


def swift_functions(code):
    functions = []
    for found in SWIFT_FUNC.finditer(code):
        opening = found.end() - 1
        close = bracket_close(code, opening)
        body = code.find("{", close)
        if close < 0 or body < 0 or re.search(r"\bfunc\b|[}=;]", code[close + 1:body]):
            continue
        parameters, labels = {}, []
        for start, stop in bracket_parts(code, opening, close):
            head, _, rest = code[start:stop].partition(":")
            names = head.split()
            if names:
                labels.append(names[0])
                parameters[names[-1]] = (names[0], rest)
        functions.append({
            "name": found.group(1), "signature": found.group(1) + "(" + "".join(f"{label}:" for label in labels) + ")",
            "parameters": parameters, "body": (body, bracket_close(code, body)),
        })
    return functions


def snapshot_sanitized(name):
    return re.sub(r"^-|-$", "", re.sub(r"\W+", "-", name))


def snapshot_runs(pieces):
    runs = []
    for piece in pieces:
        if isinstance(piece, str) and runs and isinstance(runs[-1], str):
            runs[-1] += piece
        else:
            runs.append(piece)
    return runs


def snapshot_inner(pieces):
    """The regex a reference name matches once swift-snapshot-testing sanitizes it: each run
    of non-word characters one hyphen, a hyphen at either end dropped."""
    runs = snapshot_runs(pieces)
    parts = []
    for index, run in enumerate(runs):
        if run is WILDCARD:
            parts.append(r"[\w-]*")
        elif isinstance(run, tuple):
            parts.append("(?:" + "|".join(map(re.escape, run)) + ")")
        else:
            run = re.sub(r"\W+", "-", run)
            if index == 0 and run.startswith("-"):
                run = run[1:]
            if index == len(runs) - 1 and run.endswith("-"):
                run = run[:-1]
            parts.append(re.escape(run))
    return "".join(parts)


def snapshot_shown(pieces):
    return "".join("*" if run is WILDCARD else "{" + ",".join(run) + "}" if isinstance(run, tuple) else run
                   for run in snapshot_runs(pieces))


def name_alternatives(code, text, start, stop, literals):
    while start < stop and code[start].isspace():
        start += 1
    while stop > start and code[stop - 1].isspace():
        stop -= 1
    depth = 0
    for index in range(start, stop):
        if code[index] in "([{":
            depth += 1
        elif code[index] in ")]}":
            depth -= 1
        elif code[index] == "?" and depth == 0 and index > start and code[index - 1].isspace():
            inner = 0
            for colon in range(index + 1, stop):
                if code[colon] in "([{":
                    inner += 1
                elif code[colon] in ")]}":
                    inner -= 1
                elif code[colon] == ":" and inner == 0:
                    return (name_alternatives(code, text, index + 1, colon, literals)
                            + name_alternatives(code, text, colon + 1, stop, literals))
            break
    if start not in literals or literals[start][0] != stop:
        return [[WILDCARD]]
    names = [[]]
    for piece in literals[start][1]:
        if isinstance(piece, str):
            names = [name + [piece] for name in names]
            continue
        inner = name_alternatives(code, text, *piece, literals)
        if any(WILDCARD in alternative for alternative in inner):
            inner = [[WILDCARD]]
        names = [name + alternative for name in names for alternative in inner]
    return names


def enum_cases(repo, swift, name, scanned):
    for path in swift:
        if f"enum {name}" not in (repo.text(path) or ""):
            continue
        code = scanned(path)[0]
        for found in SWIFT_ENUM.finditer(code):
            if found.group(1) != name:
                continue
            text = repo.text(path)
            body = text[found.end():bracket_close(code, found.end() - 1)]
            cases = []
            for line in re.findall(r"(?m)^\s*case\s+([^\n{(]+)$", body):
                for case in line.split(","):
                    raw = re.match(r"\s*(\w+)\s*(?:=\s*\"([^\"]*)\")?", case)
                    if raw:
                        cases.append(raw.group(2) if raw.group(2) is not None else raw.group(1))
            return cases
    return None


def snapshot_sites(path, text, scan):
    """Each call that draws references: (line, test name, name alternatives, helper, any appearance)."""
    code, literals = scan
    functions = swift_functions(code)
    problems, sites = [], []

    def enclosing(offset):
        inside = [f for f in functions if f["body"][0] < offset < f["body"][1]]
        return max(inside, key=lambda f: f["body"][0]) if inside else None

    def forwards(function):
        default = function["parameters"].get("testName", ("", ""))[1]
        return "#function" in default

    wrappers = {}
    calls = []
    changed = True
    while changed:
        changed = False
        callees = [(SNAPSHOT_BASE_CALL, None)] + [
            (re.compile(rf"(?<![\w.])(?:(?:self|Self)\s*\.\s*)?{re.escape(name)}\s*\("), name) for name in wrappers]
        calls = []
        for pattern, wrapper in callees:
            for found in pattern.finditer(code):
                if re.search(r"\bfunc\s*$", code[max(0, found.start() - 40):found.start()]):
                    continue
                helper = "Snapshots." + found.group(1) if wrapper is None else wrappers[wrapper]
                calls.append((found, helper))
        for found, helper in calls:
            outer = enclosing(found.start())
            if outer is None or outer["name"] in wrappers or not forwards(outer):
                continue
            arguments = argument_spans(code, found.end() - 1, bracket_close(code, found.end() - 1))
            if "testName" in arguments and code[slice(*arguments["testName"])].strip() == "testName":
                wrappers[outer["name"]] = helper
                changed = True
    for found, helper in sorted(calls, key=lambda call: call[0].start()):
        line = line_of(text, found.start())
        opening = found.end() - 1
        close = bracket_close(code, opening)
        arguments = argument_spans(code, opening, close)
        outer = enclosing(found.start())
        if "testName" in arguments:
            value, stop = arguments["testName"]
            given = code[value:stop].strip()
            if given == "testName" and outer is not None and outer["name"] in wrappers:
                named = arguments.get("named")
                own = [internal for internal, (label, _) in outer["parameters"].items() if label == "named"]
                if named is None or code[slice(*named)].strip() not in own:
                    problems.append(problem(path, line, "snapshot",
                        f"{outer['name']} passes its test's name on but not its own named: parameter as is, so the lint cannot read the references it draws; pass named: through unchanged"))
                continue
            names = name_alternatives(code, text, value, stop, literals)
            if len(names) != 1 or WILDCARD in names[0]:
                problems.append(problem(path, line, "snapshot",
                    "testName: is not a plain string literal, so the lint cannot read the references this call draws"))
                continue
            test = "".join(names[0])
        elif outer is None:
            problems.append(problem(path, line, "snapshot",
                "this call is outside a func, so the lint cannot read the test name its references carry"))
            continue
        else:
            test = outer["signature"]
        if "named" not in arguments:
            problems.append(problem(path, line, "snapshot",
                "this call has no named: argument, so the lint cannot read the references it draws"))
            continue
        names = name_alternatives(code, text, *arguments["named"], literals)
        sites.append((line, test, names, helper, "appearances" in arguments))
    return problems, sites


# ADR 0014 D134
def check_snapshots(repo):
    swift = [path for path in repo.paths if path.startswith("Tests/") and path.endswith(".swift")
             and re.search(r"Snapshot|enum (?:Appearance|WindowSize)\b", repo.text(path) or "")]
    references = [path for path in repo.paths if SNAPSHOT_FOLDER in "/" + path and path.endswith(".png")]
    scans = {}

    def scanned(path):
        if path not in scans:
            scans[path] = swift_scan(repo.text(path) or "")
        return scans[path]

    harness = [path for path in swift if re.search(r"\benum\s+Snapshots\b", scanned(path)[0])]
    problems = []
    for path in swift:
        if path in harness:
            continue
        for found in SNAPSHOT_DIRECT.finditer(scanned(path)[0]):
            problems.append(problem(path, line_of(repo.text(path), found.start()), "snapshot",
                "compare through Snapshots.assertImage, assertScreens or assertWindow, whose references the lint can match to their test"))
    users = [path for path in swift if path not in harness and SNAPSHOT_BASE_CALL.search(scanned(path)[0])]
    if not users and not references:
        return problems
    if len(harness) != 1:
        return problems + [problem("Tests/", 1, "snapshot",
            f"found {len(harness)} files declaring enum Snapshots, so the lint cannot read how references are named")]
    harness_text = repo.text(harness[0]) or ""
    for helper, (_, naming) in SNAPSHOT_HELPERS.items():
        if naming not in harness_text:
            problems.append(problem(harness[0], 1, "snapshot",
                f"{helper} no longer names references with `{naming}`; update SNAPSHOT_HELPERS in script/lint-repo.py to match"))
    cases = {}
    for name in {name for suffix, _ in SNAPSHOT_HELPERS.values() for name in suffix}:
        cases[name] = enum_cases(repo, swift, name, scanned)
        if not cases[name]:
            problems.append(problem(harness[0], 1, "snapshot", f"found no cases of enum {name} under Tests/, which names references"))
    if problems:
        return problems
    folders = {}
    for path in references:
        folder, _, file = path.rpartition("/")
        folders.setdefault(folder, []).append(file)
    drawn = {}
    for path in users:
        text = repo.text(path) or ""
        found, sites = snapshot_sites(path, text, scanned(path))
        problems += found
        directory, _, file = path.rpartition("/")
        folder = f"{directory}/__Snapshots__/{file[:-len('.swift')]}"
        files = folders.get(folder, [])
        patterns = drawn.setdefault(folder, [])
        for line, test, names, helper, any_appearance in sites:
            suffixes = [[]]
            for name in SNAPSHOT_HELPERS[helper][0]:
                if name == "Appearance" and any_appearance:
                    suffixes = [s + ["-", tuple(cases[name])] for s in suffixes]
                else:
                    suffixes = [s + ["-", case] for s in suffixes for case in cases[name]]
            prefix = re.escape(snapshot_sanitized(test)) + r"\."
            for pieces in names:
                for suffix in suffixes:
                    whole = pieces + suffix
                    regex = re.compile(prefix + snapshot_inner(whole) + r"\.png")
                    patterns.append(regex)
                    if not any(regex.fullmatch(name) for name in files):
                        shown = snapshot_sanitized(test) + "." + snapshot_shown(whole) + ".png"
                        problems.append(problem(path, line, "snapshot",
                            f"{test} compares {shown} but {folder}/ has none; record it on the runner (AGENTS.md, Snapshot references)"))
    for folder, files in sorted(folders.items()):
        source = folder.replace("/__Snapshots__/", "/") + ".swift"
        for file in sorted(files):
            if any(regex.fullmatch(file) for regex in drawn.get(folder, [])):
                continue
            if source not in repo.paths:
                why = f"there is no {source}"
            elif folder not in drawn:
                why = f"{source} draws no references"
            else:
                why = f"no call in {source} draws it"
            problems.append(problem(f"{folder}/{file}", 1, "snapshot",
                f"{why}, so no test compares this reference; delete it, or record the references again on the runner (AGENTS.md, Snapshot references)"))
    return problems



TREE_RULES = {
    "adr": check_adr,
    "ascii": check_ascii,
    "paragraph": check_paragraphs,
    "heading-blank": check_heading_blanks,
    "changelog-list": check_changelog_lists,
    "change-file": check_change_files,
    "personal": check_personal,
    "media": check_media,
    "md-placement": check_markdown_placement,
    "doc-refs": check_doc_refs,
    "python-isolated": check_python_isolated,
    "registry": check_registries,
    "past-bug": check_past_bugs,
    "expect-mutating": check_expect_mutating,
    "try-in-expect": check_try_in_expect,
    "test-only": check_test_only,
    "member-import": check_member_imports,
    "test-arguments": check_test_arguments,
    "package-exclude": check_package_excludes,
    "snapshot": check_snapshots,
}



def sample_repo(files, binaries=()):
    base = {
        "docs/adr/0001-area.md": "# Area\n\n### D1. One\n\nWhy.\n\n### D2. Two\n\nWhy.\n",
        "Tests/AwaazTests/FooTests.swift": "import Testing\n\n@Suite struct FooTests {}\n",
        "Tests/AwaazE2ETests/PageTests.swift": "import Testing\n\nextension E2E {\n    @Suite @MainActor struct Page {}\n}\n",
        "script/run.sh": "#!/bin/bash\necho \"usage: run.sh [--fast]\"\n",
        "Sources/AwaazCore/Settings.swift": "let name = env[\"AWAAZ_FLAVOR\"]\n",
        "Sources/AwaazCore/Rules.swift": "// ADR" + " 0001 D1\nlet one = 1\n// ADR" + " 0001 D2\nlet two = 2\n",
    }
    base.update(files)
    texts = dict(base)
    for path in binaries:
        texts[path] = None
    return Repo("/nonexistent", list(texts), texts)


ROSTER = (
    "struct Roster {\n    mutating func name(by voice: Voice, against prints: [Print], taken: Set<Int>) -> Bool { true }\n"
    "    mutating func invite(_ name: String?) -> Bool { true }\n"
    "    mutating func label(by voice: Voice, voiceprints: [Print], quietly: Bool = false) -> Bool { true }\n"
    "    func take(_ count: Int) -> Row? { nil }\n    func name(of index: Int) -> Bool { true }\n}\n"
    "struct Shelf {\n    mutating func take(_ count: Int) -> Row? { nil }\n}\n")
EXPECT_BAD = [
    "#expect(!roster.name(by: voice, against: prints, taken: []), \"20 s is too little\")",
    "#expect(roster.name(by: voice, against: prints, taken: []))",
    "#expect(!roster.name(by: voice, against: prints, taken: []), \"named once\")",
    "#expect(!held.name(by: voice, against: [Fixture.ada], taken: [0]))",
    "#expect(\n            !roster.name(by: voice, against: [Fixture.nearAda], taken: []),\n            \"0.35 away is a question, not a name\")",
    "#expect(roster.name(by: voice, against: [Fixture.ada], taken: []))",
    "#expect(roster.label(by: voice, voiceprints: [bo]))",
    "#expect(roster.invite(\"Ada Quill\"))",
    "_ = try #require(roster.invite(\"Ada Quill\"))",
    "#expect((!roster.label(by: voice, voiceprints: [], quietly: true)))",
]
EXPECT_GOOD = [
    "let named = roster.name(by: voice, against: prints, taken: [])\n        #expect(!named, \"20 s is too little\")",
    "#expect(roster.name(by: voice, against: prints, taken: []) == true && roster.isEmpty)",
    "#expect(shelf.take(4) != nil)",
    "#expect(fixed.take(4) == nil)",
    "#expect(fixed.invite(\"Ada Quill\"))",
    "try #expect(roster.invite(try spelled()))",
    "#expect(await roster.invite(\"Ada Quill\"))",
    "#expect(roster.name(by: voice) { $0 })",
    "#expect(roster.call(\"Ada Quill\"))",
    "#expect(throws: Roster.Failure.self) { try roster.invite(nil) }",
    "// #expect(roster.invite(\"Ada Quill\"))",
    "let note = \"#expect(roster.invite(nil))\"",
    "try #expect(roster.invite(nil))",
    "await #expect(roster.invite(nil))",
    "#expect(roster.name(of: 1))",
    "#expect(check(roster.invite(\"Ada Quill\")))",
]


def expect_mutating_test(body):
    test = (
        "@Suite struct RosterTests {\n    let fixed = Roster()\n    @Test func names() throws {\n"
        "        var roster = Roster()\n        var held = Roster()\n        let shelf = Shelf()\n"
        f"        {body}\n    }}\n}}\n")
    return {"Sources/AwaazSpeakers/Roster.swift": ROSTER, "Tests/AwaazSpeakersTests/RosterTests.swift": test}


def expect_mutating_cases():
    good = expect_mutating_test("\n        ".join(EXPECT_GOOD))
    return [("expect-mutating", good, expect_mutating_test(bad)) for bad in EXPECT_BAD]


def expect_mutating_count():
    lines = "\n        ".join(EXPECT_BAD + EXPECT_GOOD)
    found = check_expect_mutating(sample_repo(expect_mutating_test(lines)))
    if len(found) != len(EXPECT_BAD):
        return [f"self-test: expect-mutating: {len(EXPECT_BAD)} bad forms among the good gave {len(found)}: {found}"]
    return []


TRY_BAD = [
    "try await Harbor.run { dock in\n    #expect(try await dock.ask(.show(.last)) == [.failed(.off)])\n}",
    "try await Harbor.run { dock in\n    let held = HeldWrite(in: dock.shelf)\n    await held.started()\n"
    "    #expect(await settled { dock.replied != nil })\n    #expect(Set(try dock.reopened()) == [held.first.id])\n}",
    "try await Harbor.run { dock in\n    #expect(throws: ShelfError.closed) {\n        try dock.shelf.save(late)\n    }\n"
    "    #expect(try dock.reopened().isEmpty)\n}",
    "try await Harbor.run(may: []) { dock in\n    #expect(throws: DockError.shut) { try DockClient(path: dock.socket) }\n"
    "    if dock.isOpen {\n        #expect(try await dock.ask(.list(limit: 5)) == .done)\n    }\n}",
    "Harbor.run { dock in\n    _ = try? dock.reset()\n    let read = { try dock.count() }\n    #expect(\n        try read()\n            == 1)\n}",
    "Harbor.watch {\n    1\n} set: { value in\n    #expect(try dock.store(value) == 1)\n}",
    "Task {\n    #expect(try #require(dock.first) == 1)\n}",
    "Harbor.run { dock in\n    do {\n        try dock.reset()\n    } catch ShelfError.closed {\n    } catch {\n    }\n"
    "    #expect(try dock.count() == 0)\n}",
]
TRY_GOOD = [
    "try await Harbor.run { dock in\n    let events = try await dock.ask(.show(.last))\n    #expect(events == [.failed(.off)])\n}",
    "try await Harbor.run { dock in\n    let answer = await dock.answer()\n    try #require(answer == .closed)\n"
    "    #expect(try dock.reopened().isEmpty, \"a write left rows behind\")\n}",
    "try await Harbor.run { dock in\n    try #expect(try dock.count() == 1)\n}",
    "#expect(try dock.count() == 1)",
    "for name in names {\n    #expect(try dock.count(of: name) == 1)\n}",
    "let check = { (dock: Dock) throws in\n    #expect(try dock.count() == 1)\n}",
    "Harbor.run { dock in\n    guard dock.isOpen else { throw Stop() }\n    #expect(try dock.count() == 1)\n}",
    "Harbor.run { dock in\n    do {\n        #expect(try dock.count() == 1)\n    } catch {\n        Issue.record(error)\n    }\n}",
    "Harbor.run { dock in\n    #expect((try? dock.count()) == 1)\n}",
    "Harbor.run { dock in\n    do {\n        try dock.reset()\n    } catch ShelfError.closed {\n    }\n    #expect(try dock.count() == 0)\n}",
    "Harbor.run { dock in\n    if dock.isOpen {\n        try dock.reset()\n    }\n    #expect(try dock.count() == 0)\n}",
    "Harbor.run { dock in\n    let note = \"\\(dock.name): #expect(try dock.count())\"\n    // #expect(try dock.count() == 1)\n}",
    "Harbor.run { dock in\n    let size = switch dock.kind {\n    case .small: try dock.count()\n    default: 2\n    }\n    #expect(try dock.count() == size)\n}",
]


def try_in_expect_test(body):
    return {"Tests/AwaazTests/HarborTests.swift": (
        "@Suite struct HarborTests {\n    @Test func docks() async throws {\n"
        f"        {body}\n    }}\n}}\n")}


def try_in_expect_cases():
    good = try_in_expect_test("\n".join(TRY_GOOD))
    return [("try-in-expect", good, try_in_expect_test(bad)) for bad in TRY_BAD]


def try_in_expect_count():
    found = check_try_in_expect(sample_repo(try_in_expect_test("\n".join(TRY_BAD + TRY_GOOD))))
    if len(found) != len(TRY_BAD):
        return [f"self-test: try-in-expect: {len(TRY_BAD)} bad forms among the good gave {len(found)}: {found}"]
    return []


TEST_ONLY_SOURCES = {
    "Sources/AwaazSpeakers/Sorting.swift": "protocol VoiceSorting {\n    func voicesSoFar() async -> Int?\n}\n",
    "Sources/AwaazSpeakers/Pass.swift": (
        "public struct Pass: VoiceSorting {\n    public func voicesSoFar() async -> Int? { nil }\n"
        "    private(set) var direction = 1\n    mutating func turn() { direction = -1 }\n"
        "    private func hidden() {}\n    override func spoken() {}\n"
        "    func run() {\n        let local = \"voicesSoFar\"\n    }\n}\n"),
    "Sources/Awaaz/App.swift": "let pass = Pass()\nfunc start() { print(pass) }\n",
}
TEST_ONLY_TESTS = "@Test func reads() async {\n    _ = await pass.voicesSoFar()\n    _ = pass.direction\n    _ = local\n    hidden()\n    spoken()\n}\n"


def test_only_samples():
    tests = {"Tests/AwaazSpeakersTests/PassTests.swift": TEST_ONLY_TESTS}
    wired = dict(TEST_ONLY_SOURCES, **{"Sources/Awaaz/App.swift": "let pass = Pass()\nfunc start() { print(pass) }\nfunc show() async {\n    _ = await pass.voicesSoFar()\n    _ = pass.direction\n}\n"})
    allowed = {"Sources/AwaazSpeakers/Pass.swift: voicesSoFar": "a seam", "Sources/AwaazSpeakers/Pass.swift: direction": "a seam"}
    return [
        ("only tests call it, and a protocol requirement and a string name it", dict(TEST_ONLY_SOURCES, **tests), {}, ["voicesSoFar", "direction"]),
        ("the app calls it", dict(wired, **tests), {}, []),
        ("listed with a reason", dict(TEST_ONLY_SOURCES, **tests), allowed, []),
        ("listed but the app calls it", dict(wired, **tests), allowed, ["Pass.swift: direction", "Pass.swift: voicesSoFar"]),
    ]


def test_only_self_test():
    failures = []
    for label, files, allowed, wanted in test_only_samples():
        found = check_test_only(sample_repo(files), allowed)
        if len(found) != len(wanted) or any(name not in line for name, line in zip(wanted, found)):
            failures.append(f"self-test: test-only: {label}: wanted {wanted}, found {found}")
    return failures


SNAPSHOT_HARNESS = (
    "enum Snapshots {\n    enum WindowSize: String {\n        case standard\n        case minimum\n    }\n"
    "    static func assertScreens(named name: String) {\n        assertImage(named: \"\\(name)-\\(appearance.rawValue)\", fileID: fileID)\n    }\n"
    "    static func assertImage(named name: String) {\n        verifySnapshot(named: name, fileID: fileID)\n    }\n"
    "    static func assertWindow(named name: String) {\n        assertScreens(named: \"\\(name)-\\(size.rawValue)\", testName: testName)\n    }\n}\n"
    "enum Appearance: String {\n    case light, dark\n}\n")
SNAPSHOT_TESTS = (
    "extension OffscreenUI {\n    struct Sheets {\n"
    "        @Test func add() {\n            Snapshots.assertScreens(view, size: s, named: \"add\") // named: \"gone\"\n        }\n"
    "        @Test(arguments: [true, false])\n        func tab(on: Bool) {\n"
    "            Snapshots.assertWindow(world, named: \"tab-\\(on ? \"on\" : \"off\")\")\n        }\n"
    "        @Test func kind() {\n            for kind in kinds {\n                sheet(named: \"kind-\\(kind)\")\n            }\n        }\n"
    "        @Test func row() {\n            Snapshots.assertImage(image, named: \"row\", testName: \"rows()\")\n        }\n"
    "        private func sheet(named name: String, testName: String = #function) {\n"
    "            Snapshots.assertScreens(v, size: s, named: name, testName: testName)\n        }\n    }\n}\n")


def snapshot_samples():
    folder = "Tests/AwaazUITests/__Snapshots__/SheetTests/"
    pictures = ["add.add-light", "add.add-dark", "kind.kind-x-light", "kind.kind-x-dark", "rows.row"]
    pictures += [f"tab-on.tab-{on}-{size}-{look}" for on in ("on", "off") for size in ("standard", "minimum") for look in ("light", "dark")]
    good = {"Tests/AwaazUITests/Harness/Snapshots.swift": SNAPSHOT_HARNESS, "Tests/AwaazUITests/SheetTests.swift": SNAPSHOT_TESTS}
    good.update({f"{folder}{name}.png": None for name in pictures})
    orphan = dict(good, **{f"{folder}add.gone-light.png": None})
    missing = {path: text for path, text in good.items() if not path.endswith("add.add-dark.png")}
    no_file = dict(good, **{"Tests/AwaazUITests/__Snapshots__/GoneTests/a.a-light.png": None})
    no_kind = {path: text for path, text in good.items() if "/kind." not in path}
    direct = dict(good, **{"Tests/AwaazUITests/SheetTests.swift": SNAPSHOT_TESTS.replace(
        "Snapshots.assertImage(image, named:", "assertSnapshot(of: image, as: .image, named:")})
    renamed = dict(good, **{"Tests/AwaazUITests/SheetTests.swift": SNAPSHOT_TESTS.replace("func add()", "func added()")})
    return [("snapshot", good, bad) for bad in (orphan, missing, no_file, no_kind, direct, renamed)]


# ADR 0014 D141
def scanner_self_test():
    """The strings and block comments swift_strings finds, each written out as the text it covers."""
    failures = []
    for text, strings, blocks in [
        ('let a = "x" + "y"', ['"x"', '"y"'], []),
        ('"a\\"b" + c', ['"a\\"b"'], []),
        ('#"a\\"# + "b"', ['#"a\\"#', '"b"'], []),
        ('##"a"#b"## "c"', ['##"a"#b"##', '"c"'], []),
        ('"""\na "b" c\n""" "d"', ['"""\na "b" c\n"""', '"d"'], []),
        ('"open\n"next"', ['"open', '"next"'], []),
        ('"open', ['"open'], []),
        ('// "no"\n"yes"', ['"yes"'], []),
        ('/* "a" /* b */ "c" */ "d"', ['"d"'], ['/* "a" /* b */ "c" */']),
        ('/* open "a"', [], ['/* open "a"']),
        ('#if x // "no"\n#selector(a) "b"', ['"b"'], []),
        ('"http://a" /* b */', ['"http://a"'], ['/* b */']),
    ]:
        inside = []
        found = [text[start:end] for start, end in swift_strings(text, inside)]
        covered = [text[start:end] for start, end in inside]
        if (found, covered) != (strings, blocks):
            failures.append(f"self-test: scanner: {text!r} gave {found} and {covered}")
    return failures


# ADR 0014 D141
def rule_order_self_test():
    """Rules that finish out of order still report in order, and one that raises is not lost."""
    repo = sample_repo({"a.md": "# A\n"}, [])

    def slow(_):
        time.sleep(0.2)
        return ["slow 1", "slow 2"]

    def broken(_):
        raise ValueError("a rule broke")

    found = tree_problems(repo, {"slow": slow, "none": lambda _: [], "quick": lambda _: ["quick"]})
    failures = [] if found == ["slow 1", "slow 2", "quick"] else [f"self-test: rule order: {found}"]
    try:
        tree_problems(repo, {"quick": lambda _: ["quick"], "broken": broken})
        failures.append("self-test: rule order: a rule that raised was taken as passed")
    except ValueError:
        pass
    return failures


def past_bug_cases():
    """`past-bugs.py --replay` shows that each rule fails on its own bugs, from history. These show
    that the lint runs the rules, and that they leave the right form alone."""
    note = "func note(at time: Date = %s) {}\n"
    child = "func start() {\n    let child = Process()\n    child.standardOutput = pipe\n%s}\n"
    lint = "jobs:\n  lint:\n    steps:\n      - run: python3 -I script/a.py%s\n"
    asks = 'if sys.argv[1:] == ["--self-test"]:\n    pass\n'
    return [
        ("past-bug", {"Sources/Awaaz/A.swift": "// Date() is the wall clock\n" + note % "AppClock.now"},
         {"Sources/Awaaz/A.swift": note % "Date()"}),
        ("past-bug", {"Sources/AwaazCore/A.swift": child % "    child.standardError = pipe\n"},
         {"Sources/AwaazCore/A.swift": child % ""}),
        ("past-bug", {"Sources/AwaazCore/A.swift": "let read = Task.detached { await load() }\n"},
         {"Sources/AwaazCore/A.swift": "let read = Task.detached { load() }\n"}),
        ("past-bug", {"script/a.py": asks, ".github/workflows/lint.yml": lint % " --self-test"},
         {"script/a.py": asks, ".github/workflows/lint.yml": lint % ""}),
    ]


def self_test():
    pointer = "// ADR" + " 0001 D"
    home = "/Us" + "ers/"
    at = "@"
    live_suite = "extension OffscreenUI {\n    @Suite struct LiveSnapshots {\n        @Test func aRowFits() {}\n    }\n}\n"
    escapes = (
        "static let assumeIsolated: Reviewed = [\"Awaaz/A.swift\": (%s, \"an observer on queue .main\")]\n"
        "static let uncheckedSendable: Reviewed = [:]\nstatic let detachedInApp: Reviewed = [:]\n"
        "static let hitTests: Reviewed = [:]\n")
    isolated = "MainActor.assumeIsolated { tick() }\n"
    idle = (
        "static let repeatingTimers: Reviewed = [:]\nstatic let selfRescheduling: Reviewed = [:]\n"
        "static let sleepsInLoops: Reviewed = [\"Awaaz/A.swift\": (%s, \"a reason\")]\n"
        "static let tickingTimelines: [String: SourceScan.Review] = [:]\n")
    held = "func hold(for id: String) async {\n    try? await clock.sleep(for: hold)\n}\n"
    looped = "func poll() async {\n    while true {\n        try? await Task.sleep(for: wait)\n    }\n}\n"
    held = held + looped
    pace = "public enum Pace {\n    case brisk, calm(Int)\n    public static let usual = Pace.brisk\n}\npublic func next(_ pace: Pace) -> Pace { .calm(3) }\n"
    suites = (
        "let app: [SwiftSetting] = [.defaultIsolation(MainActor.self)]\nlet p = Package(targets: [\n"
        "    .testTarget(\n        name: \"AwaazTests\", dependencies: [\"Awaaz\"], swiftSettings: app),\n"
        "    .testTarget(\n        name: \"AwaazCoreTests\", dependencies: [\"AwaazCore\"], swiftSettings: library),\n])\n")
    cases = [
        ("adr", {"Sources/A.swift": pointer + "2\n"}, {"Sources/A.swift": pointer + "3\n"}),
        ("adr", {}, {"docs/adr/0001-area.md": "### D1. One\n\n### D1. Again\n"}),
        ("adr", {"Extensions/chrome/a.js": pointer + "3\n", "docs/adr/0001-area.md": "### D1. One\n\n### D2. Two\n\n### D3. Three\n"}, {"docs/adr/0001-area.md": "### D1. One\n\n### D2. Two\n\n### D3. Three\n"}),
        ("adr", {"docs/adr/0002-next.md": "### D1. One\n", ".github/workflows/a.yml": "# ADR" + " 0002 D1\n"}, {"docs/adr/0002-next.md": "### D1. One\n", "Tests/AwaazTests/A.swift": "let quoted = \"" + pointer[3:].replace("0001", "0002") + "1\"\n"}),
        ("ascii", {"docs/a.md": "plain - text\n"}, {"docs/a.md": "an em dash \u2014 here\n"}),
        ("ascii", {"THIRD_PARTY_LICENSES.md": "\u00a9 upstream\n"}, {"script/x": "#!/bin/sh\necho \u2192\n"}),
        ("paragraph", {"docs/a.md": "One line.\n\n- item\n  more\n\n```\ncode\ncode\n```\n"}, {"docs/a.md": "One line\nwrapped.\n"}),
        ("personal", {"docs/a.md": "~/Library and /home/runner/work and a" + at + "example.com\n"}, {"docs/a.md": "see " + home + "someone/x\n"}),
        ("personal", {"docs/a.md": "1+someone" + at + "users.noreply.github.com\n"}, {"script/a.sh": "#!/bin/sh\n# someone" + at + "mail.co\n"}),
        ("media", {"Tests/AwaazSpeakersTests/Fixtures/synth.flac": None, "Tests/AwaazUITests/__Snapshots__/A/a.png": None}, {"Tests/Fixtures/take.wav": None}),
        ("media", {"assets/icon.png": None}, {"docs/shot.png": None}),
        ("md-placement", {"docs/adr/0001-area.md": "# Area\n", "README.md": "# Readme\n"}, {"notes/plan.md": "# Plan\n"}),
        ("md-placement", {}, {"docs/testing.md": "# Testing\n"}),
        ("md-placement", {}, {"Sources/AwaazSpeech/README.md": "# Speech\n"}),
        ("md-placement", {}, {".claude/skills/verify/SKILL.md": "# Skill\n"}),
        ("doc-refs", {"AGENTS.md": "Run `script/run.sh --fast` with `AWAAZ_FLAVOR=e2e`; see `FooTests`.\n"}, {"AGENTS.md": "Run `script/gone.sh`.\n"}),
        ("doc-refs", {"docs/a.md": "Run `run.sh --fast`.\n"}, {"docs/a.md": "Run `script/run.sh --slow`.\n"}),
        ("doc-refs", {}, {"docs/a.md": "Set `AWAAZ_NOWHERE=1`.\n"}),
        ("doc-refs", {}, {"docs/a.md": "See `MissingTests`.\n"}),
        ("doc-refs", {"docs/a.md": "Use `drive.sh --filter 'FooTests/'` and `Page`.\n", "script/drive.sh": "#!/bin/sh\necho usage: drive.sh --filter X\n"}, {"docs/a.md": "Use `drive.sh --filter 'Page/goneTestName'`.\n", "script/drive.sh": "#!/bin/sh\n"}),
        ("doc-refs", {"docs/a.md": "See `OffscreenUI/LiveSnapshots/aRowFits`, `AwaazUITests` and `~/Library/Application Support/Awaaz`.\n", "Tests/AwaazUITests/LiveSnapshotTests.swift": live_suite}, {"docs/a.md": "See `LiveSnapshotTests`.\n", "Tests/AwaazUITests/LiveSnapshotTests.swift": live_suite}),
        ("doc-refs", {"docs/a.md": "See `OffscreenUI/LiveSnapshots/`.\n", "Tests/AwaazUITests/LiveSnapshotTests.swift": live_suite}, {"docs/a.md": "See `LiveSnapshotTests/aRowFits`.\n", "Tests/AwaazUITests/LiveSnapshotTests.swift": live_suite}),
        ("doc-refs", {"docs/a.md": "See `LiveSnapshots/aRowFits`.\n", "Tests/AwaazUITests/LiveSnapshotTests.swift": live_suite}, {"docs/a.md": "See `FooTests/aRowFits`.\n", "Tests/AwaazUITests/LiveSnapshotTests.swift": live_suite}),
        ("doc-refs", {"docs/a.md": "Set `SNAPSHOT_TESTING_RECORD=all`.\n"}, {"docs/a.md": "Use `escapeStoresNothingAtAll`.\n"}),
        ("personal", {"Tests/A.swift": "let notes = \"help" + at + "zoom.us, someone" + at + "meet.google.com\"\n"}, {"Tests/A.swift": "let notes = \"help" + at + "notzoom.us\"\n"}),
        ("personal", {"script/a.sh": "#!/bin/sh\ngit" + at + "github.com:owner/repo\n"}, {"script/a.sh": "#!/bin/sh\necho " + "/ho" + "me/someone/x\n"}),
        ("adr", {}, {"docs/adr/0001-other.md": "### D9. Nine\n"}),
        ("adr", {"Tests/AwaazTests/CommentRuleTests.swift": "let text = \"" + pointer + "9\"\nlet raw = #\"\"\"\n" + pointer + "8\n\"\"\"#\n"}, {"Tests/AwaazTests/CommentRuleTests.swift": "let a = 1 " + pointer + "9\n"}),
        ("adr", {}, {"Sources/A.swift": "let text = \"" + pointer + "9\"\n"}),
        ("adr", {}, {"Extensions/chrome/a.js": pointer + "9\n"}),
        ("adr", {}, {"script/a.bash": "#!/bin/bash\n# ADR" + " 0001 D9\n"}),
        ("adr", {"docs/adr/0003-area.md": "### D1. One\n\n### D2. Two\n", ".github/workflows/a.yml": "# ADR" + " 0003 D1\n# ADR" + " 0003 D2\n"}, {"docs/adr/0003-area.md": "### D1. One\n\n### D2. Two\n", ".github/workflows/a.yml": "# ADR" + " 0003 D1, ADR" + " 0003 D2\n"}),
        ("adr", {"docs/adr/0003-area.md": "### D1. One\n", "Sources/A.swift": "let a = 1 // ADR" + " 0003 D1\n"}, {"docs/adr/0003-area.md": "### D1. One\n", "Sources/A.swift": "// see ADR" + " 0003 D1 for why\n"}),
        ("adr", {"docs/adr/0003-area.md": "### D1. One\n\n### D2. Two\n", "Sources/A.swift": "let a = 1// ADR" + " 0003 D1\nlet b = 2 // ADR" + " 0003 D2\n"}, {"docs/adr/0003-area.md": "### D1. One\n\n### D2. Two\n", "Sources/A.swift": "let reason = \"ADR" + " 0003 D1\" // ADR" + " 0003 D2\n"}),
        ("adr", {"docs/adr/0003-area.md": "### D1. One\n", "Sources/A.swift": "/* a note\n*/\nlet a = 1 // ADR" + " 0003 D1\n"}, {"docs/adr/0003-area.md": "### D1. One\n", "Sources/A.swift": "/*\n// ADR" + " 0003 D1\n*/\nlet a = 1\n"}),
        ("adr", {"docs/adr/0003-area.md": "### D1. One\n", ".github/workflows/a.yml": "steps:\n  # ADR" + " 0003 D1\n  - run: |\n      echo one\n"}, {"docs/adr/0003-area.md": "### D1. One\n", ".github/workflows/a.yml": "steps:\n  - run: |\n      # ADR" + " 0003 D1\n      echo one\n"}),
        ("ascii", {"Tests/Fixtures/a.rttm": "SPEAKER a 1 0.0 1.0\n"}, {"Tests/Fixtures/a.rttm": "SPEAKER \u00e9 1 0.0 1.0\n"}),
        ("paragraph", {"docs/a.md": "Text.\n\n    code\n    more code\n\nA | B\n--- | ---\n1 | 2\n3 | 4\n"}, {"docs/a.md": "Text.\n\nA | B\nwrapped\n"}),
        ("personal", {"docs/a.md": "see https://github.com" + home + "someone/x\n"}, {"docs/a.md": "see file://" + home + "someone/x\n"}),
        ("doc-refs", {"docs/a.md": "Built into `Resources/Models/speaker-diarization` and `Resources/embedded.provisionprofile`.\n"}, {"docs/a.md": "See `Resources/Other/thing`.\n"}),
        ("doc-refs", {"docs/a.md": "See [b](b.md), [run](../script/run.sh#L1), [web](https://example.com) and [top](#top).\n", "docs/b.md": "# B\n"}, {"docs/a.md": "See [gone](gone.md).\n"}),
        ("doc-refs", {}, {"README.md": "<img src=\"assets/gone.png\">\n"}),
        ("python-isolated", {"script/a.sh": "#!/bin/sh\npython3 -I x.py\ncommand -v python3\n"}, {"script/a.sh": "#!/bin/sh\npython3 x.py\n"}),
        ("heading-blank", {"docs/a.md": "---\nname: a\n---\n# A\n\nText.\n\n```sh\n# a comment\nls\n```\n\n    # indented code\n\n#hashtag\n"}, {"docs/adr/0001-area.md": "# Area\n\n### D1. One\n\nWhy.\n### D2. Two\n\nWhy.\n"}),
        ("heading-blank", {}, {"CHANGELOG.md": "# Changelog\n\n## [Unreleased]\n- One.\n"}),
        ("changelog-list", {"CHANGELOG.md": "# Changelog\n\n## [Unreleased]\n\n### Added\n\n- One.\n- Two.\n\n### Fixed\n\n- Three.\n", "docs/a.md": "- loose\n\n- list\n"}, {"CHANGELOG.md": "# Changelog\n\n### Added\n\n- One.\n\n- Two.\n"}),
        ("changelog-list", {"CHANGELOG.md": "- One.\n\n```\ncode\n```\n\n- Two.\n"}, {"CHANGELOG.md": "1. One.\n\n\n2. Two.\n"}),
        ("change-file", {"changes/fix-pill-2.md": "### Added\n\n- One.\n- Two.\n\n### Fixed\n\n- Three.\n"}, {"changes/fix-pill.md": "### Fixes\n\n- One.\n"}),
        ("change-file", {"changes/a.md": "### Fixed\n\n- One.\n"}, {"changes/Fix_Pill.md": "### Fixed\n\n- One.\n"}),
        ("change-file", {}, {"changes/notes.txt": "a\n"}),
        ("md-placement", {"changes/a.md": "### Fixed\n\n- One.\n"}, {"notes/a.md": "# A\n"}),
        ("registry", {"Tests/AwaazTests/ConcurrencyEscapesTests.swift": escapes % "1", "Sources/Awaaz/A.swift": isolated},
         {"Tests/AwaazTests/ConcurrencyEscapesTests.swift": escapes % "1", "Sources/Awaaz/A.swift": isolated * 2}),
        ("package-exclude", {"Package.swift": "let p = Package(targets: [\n    .target(name: \"AwaazCore\", exclude: [\"Rules.swift\"]),\n    .testTarget(\n        name: \"AwaazTests\", dependencies: [.product(name: \"X\", package: \"X\")],\n        exclude: [\"FooTests.swift\"]),\n    .target(name: \"Tools\", path: \"script\", exclude: [\"run.sh\"]),\n    .testTarget(name: \"AwaazUITests\", exclude: [\"__Snapshots__\"]),\n])\n", "Tests/AwaazUITests/__Snapshots__/A/a.txt": "a\n"}, {"Package.swift": "let p = Package(targets: [\n    .target(name: \"AwaazCore\", exclude: [\"Rules.swift\", \"README.md\"]),\n])\n"}),
        ("member-import", {"Sources/AwaazCore/Pace.swift": pace, "Tests/AwaazTests/PaceTests.swift": "import AwaazCore\nimport Testing\n\n@Test func slows() {\n    #expect(next(.brisk) == .calm(3))\n}\n"},
         {"Sources/AwaazCore/Pace.swift": pace, "Tests/AwaazTests/PaceTests.swift": "import Testing\n\n@Test func slows() {\n    #expect(next(.brisk) == 3)\n}\n"}),
        ("member-import", {"Sources/AwaazCore/Pace.swift": pace, "Sources/AwaazCore/Walk.swift": "let usual = Pace.brisk\nlet slow: Pace = .calm(1)\n", "Tests/AwaazTests/ToneTests.swift": "import SwiftUI\n\nlet tone = shade(.crimson)\n"},
         {"Tests/AwaazTests/PaceCase.swift": "import Foundation\n\nstruct PaceCase: CustomTestStringConvertible {}\n"}),
        ("test-arguments", {"Package.swift": suites, "Tests/AwaazTests/PaceTests.swift": "@Suite struct PaceTests {\n    nonisolated static let paces = [1, 2]\n    static let start = 3\n    @Test(arguments: paces) func walks(pace: Int) {\n        #expect(pace < Self.start)\n    }\n}\n", "Tests/AwaazTests/FreeTests.swift": "nonisolated struct FreeTests {\n    static let paces = [1, 2]\n    @Test(arguments: paces) func walks(pace: Int) {}\n}\n\nextension PaceTests {\n    static let paces = [3]\n}\n", "Tests/AwaazCoreTests/PaceTests.swift": "@Suite struct PaceTests {\n    static let paces = [1, 2]\n    @Test(arguments: paces) func walks(pace: Int) {}\n}\n"},
         {"Package.swift": suites, "Tests/AwaazTests/PaceTests.swift": "@Suite struct PaceTests {\n    static let paces = [1, 2]\n    @Test(arguments: Self.paces) func walks(pace: Int) {}\n}\n"}),
        ("package-exclude", {}, {"Package.swift": "let p = Package(targets: [\n    .testTarget(name: \"AwaazCore\", exclude: [\"Rules.swift\"]),\n])\n"}),
        ("registry", {"Tests/AwaazTests/IdleFreeTests.swift": idle % "1", "Sources/Awaaz/A.swift": held},
         {"Tests/AwaazTests/IdleFreeTests.swift": idle % "1", "Sources/Awaaz/A.swift": held + looped}),
    ]
    cases += past_bug_cases()
    cases += expect_mutating_cases()
    cases += try_in_expect_cases()
    cases += snapshot_samples()
    failures = []
    for rule, good, bad in cases:
        for label, files, wanted in (("good", good, False), ("bad", bad, True)):
            binaries = [p for p, t in files.items() if t is None]
            repo = sample_repo({p: t for p, t in files.items() if t is not None}, binaries)
            found = TREE_RULES[rule](repo)
            if bool(found) != wanted:
                failures.append(f"self-test: {rule}: the {label} sample {'passed' if wanted else 'failed'}: {found}")
    pr_cases = [
        ("pr-title", lambda: check_title("ci(lint): repo text checks job"), lambda: check_title("ci(lint): add a job \u2014 fast")),
        ("pr-title", lambda: check_title("fix(app): locked takes stop on tap"), lambda: check_title("fix(app): a locked take always stops on the next tap")),
        ("pr-title", lambda: check_title("docs(readme): real clone url, security policy"), lambda: check_title("Fix the thing quickly now")),
        ("pr-commits", lambda: check_commits([("a" * 40, "ci(lint): one line\n")]), lambda: check_commits([("b" * 40, "ci(lint): one line\n\nCo-Authored-By: X\n")])),
        ("pr-body", lambda: check_body("## Why\n\nx\n\n## Scope\n\ny\n\n## Verification\n\nz\n"), lambda: check_body("## Why\n\nx\n")),
        ("pr-body", lambda: check_body("## Why\n## Scope\n## Verification\n"), lambda: check_body("```\n## Why\n## Scope\n## Verification\n```\n")),
        ("pr-changelog", lambda: check_changelog("fix(app): a b c", ["Sources/A.swift", "changes/fix-a.md"], ["changes/fix-a.md"], [], 0), lambda: check_changelog("fix(app): a b c", ["Sources/A.swift"], [], [], 0)),
        ("pr-changelog", lambda: check_changelog("test(app): a b c", ["Sources/A.swift"], [], [], 0), lambda: check_changelog("feat(app): a b c", ["Resources/Info.plist", "changes/fix-a.md"], [], ["changes/fix-a.md"], 0)),
        ("pr-changelog", lambda: check_changelog("docs(changelog): fold change files", ["CHANGELOG.md", "changes/a.md"], [], ["changes/a.md"], 3), lambda: check_changelog("fix(app): a b c", ["Sources/A.swift", "CHANGELOG.md", "changes/a.md"], ["changes/a.md"], [], 1)),
        ("pr-changelog", lambda: check_changelog("docs(changelog): typo", ["CHANGELOG.md"], [], [], 0), lambda: check_changelog("docs(changelog): a b c", ["CHANGELOG.md"], [], [], 1)),
    ]
    for rule, good, bad in pr_cases:
        if good():
            failures.append(f"self-test: {rule}: the good sample failed: {good()}")
        if not bad():
            failures.append(f"self-test: {rule}: the bad sample passed")
    here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    if Repo(here, ["script/lint-repo.py"], {}, disk=False).text("script/lint-repo.py") is not None:
        failures.append("self-test: commit: a file missing from the commit was read from the working tree")
    failures += scanner_self_test()
    failures += rule_order_self_test()
    failures += expect_mutating_count()
    failures += try_in_expect_count()
    failures += test_only_self_test()
    checked = {c[0] for c in cases} | {c[0] for c in pr_cases} | {"test-only"}
    missing = (set(TREE_RULES) | {"pr-title", "pr-commits", "pr-body", "pr-changelog"}) - checked
    failures += [f"self-test: {rule}: no samples" for rule in sorted(missing)]
    return failures


# ADR 0014 D141
def tree_problems(repo, rules=None):
    """What every tree rule finds, in the order of the rules, each rule in a process of its own
    where the system can fork. The files are read first, so the processes share them."""
    rules = TREE_RULES if rules is None else rules
    workers = min(4, os.cpu_count() or 1)
    if workers < 2 or "fork" not in multiprocessing.get_all_start_methods():
        return [line for check in rules.values() for line in check(repo)]
    for path in repo.paths:
        repo.is_text(path)
    with concurrent.futures.ProcessPoolExecutor(
            workers, multiprocessing.get_context("fork"), forked, (repo, rules)) as pool:
        return [line for found in pool.map(run_rule, rules) for line in found]


FORKED = {}


def forked(repo, rules):
    FORKED.update(repo=repo, rules=rules)


def run_rule(name):
    return list(FORKED["rules"][name](FORKED["repo"]))


def main(argv):
    args = argv[1:]
    revision = None
    if len(args) == 2 and args[0] == "--commit":
        revision, args = args[1], []
    if any(a not in ("--self-test", "--pr") for a in args):
        print(USAGE, file=sys.stderr)
        return 2
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    if "--self-test" in args:
        failures = self_test()
        for failure in failures:
            print(failure)
        return 1 if failures else 0
    problems = []
    if "--pr" in args:
        problems += check_pull_request(root)
    else:
        repo = Repo.from_git(root) if revision is None else Repo.from_commit(root, revision)
        problems += tree_problems(repo)
    for line in problems:
        print(line)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
