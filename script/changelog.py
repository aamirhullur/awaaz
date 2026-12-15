#!/usr/bin/env -S python3 -I
"""Change files: one file per change under changes/, folded into CHANGELOG.md's Unreleased section
(ADR 0014 D136). Two pull requests that each add a line at the top of the same CHANGELOG.md list
conflict on GitHub, which runs no merge driver; two pull requests that each add a file never do.

A change file is changes/<name>.md, the name in lowercase letters, digits and hyphens (the
branch's name fits), holding one or more of the Keep a Changelog sections, each a `### <Section>`
heading, a blank line and its items, one `- ` line each:

    ### Fixed

    - The pill's edges never step back while it grows.

Usage: script/changelog.py fold        move every change file into CHANGELOG.md under Unreleased,
                                       newest on top, and delete the files; commit both together
       script/changelog.py --self-test
"""

import os
import re
import subprocess
import sys

USAGE = "usage: changelog.py fold | --self-test"
SECTIONS = ("Added", "Changed", "Deprecated", "Removed", "Fixed", "Security")
FOLDER = "changes/"
NAME = re.compile(r"changes/[a-z0-9][a-z0-9-]*\.md")
UNRELEASED = re.compile(r"## \[?Unreleased\]?\s*$", re.IGNORECASE)


def is_change_file(path):
    return NAME.fullmatch(path) is not None


def parse(text):
    """The sections of a change file in its order, {section: [item, ...]}, and its problems as
    (line, message); the file is only headings, blank lines and one-line `- ` items."""
    sections, problems = {}, []
    current = None
    lines = text.split("\n")
    for number, line in enumerate(lines, 1):
        if not line.strip():
            continue
        heading = re.fullmatch(r"### (\S+)", line)
        if heading:
            name = heading.group(1)
            if name not in SECTIONS:
                problems.append((number, f"`### {name}` is not a section; use one of {', '.join(SECTIONS)}"))
            elif name in sections:
                problems.append((number, f"a second `### {name}`; put its items under the first"))
            elif number < len(lines) and lines[number].strip():
                problems.append((number, "no blank line after this heading"))
            else:
                current = name
                sections[name] = []
            continue
        if current is None:
            problems.append((number, "text before the first `### <Section>` heading"))
        elif not line.startswith("- ") or not line[2:].strip():
            problems.append((number, "not an item; each item is one line that starts with `- `"))
        else:
            sections[current].append(line)
    for name, items in sections.items():
        if not items:
            problems.append((1, f"`### {name}` has no items"))
    if not sections and not problems:
        problems.append((1, "no `### <Section>` heading with items"))
    return sections, problems


def unreleased_bounds(lines):
    start = next((i for i, line in enumerate(lines) if UNRELEASED.match(line)), None)
    if start is None:
        return None, None
    end = next((i for i in range(start + 1, len(lines)) if lines[i].startswith("## ")), len(lines))
    return start, end


def unreleased_items(text):
    lines = (text or "").split("\n")
    start, end = unreleased_bounds(lines)
    if start is None:
        return []
    return [line for line in lines[start + 1:end] if re.match(r"\s*(?:[-*+]|\d+[.)])\s", line)]


def insert(lines, section, items):
    start, end = unreleased_bounds(lines)
    if start is None:
        at = next((i for i, line in enumerate(lines) if line.startswith("## ")), len(lines))
        lines[at:at] = ["## [Unreleased]", ""]
        start, end = at, at + 2
    rank = SECTIONS.index(section)
    for index in range(start + 1, end):
        heading = re.fullmatch(r"### (\S+)\s*", lines[index])
        if not heading:
            continue
        if heading.group(1) == section:
            at = index + 1
            while at < end and not lines[at].strip():
                at += 1
            lines[at:at] = items if at < end and lines[at].startswith("- ") else items + [""]
            return
        if heading.group(1) not in SECTIONS or SECTIONS.index(heading.group(1)) > rank:
            lines[index:index] = [f"### {section}", "", *items, ""]
            return
    at = end
    while at > start + 1 and not lines[at - 1].strip():
        at -= 1
    lines[at:at] = ["", f"### {section}", "", *items] + ([""] if at == end and end < len(lines) else [])


# ADR 0014 D136
def fold(changelog, changes):
    """CHANGELOG.md's text with each change's items at the top of its section under Unreleased;
    changes are oldest first, so the newest ends on top as a line added by hand did."""
    lines = changelog.split("\n")
    for sections in changes:
        for section, items in sections.items():
            insert(lines, section, items)
    return "\n".join(lines)


def added_at(root, path):
    """When the file landed, as a commit time; a file no commit added yet is the newest."""
    found = subprocess.run(
        ["git", "-C", root, "log", "-1", "--diff-filter=A", "--format=%ct", "--", path],
        capture_output=True, text=True)
    stamp = found.stdout.strip() if found.returncode == 0 else ""
    return int(stamp) if stamp else float("inf")


def run_fold(root):
    folder = os.path.join(root, FOLDER)
    paths = sorted(FOLDER + name for name in (os.listdir(folder) if os.path.isdir(folder) else []))
    if not paths:
        print("no change files to fold")
        return 0
    changes, problems = [], []
    for path in paths:
        if not is_change_file(path):
            problems.append(f"{path}: not a change file name (changes/<lowercase-hyphenated-name>.md)")
            continue
        with open(os.path.join(root, path), encoding="utf-8") as handle:
            sections, found = parse(handle.read())
        problems += [f"{path}:{line}: {message}" for line, message in found]
        changes.append((added_at(root, path), path, sections))
    if problems:
        print("\n".join(problems + ["nothing folded"]), file=sys.stderr)
        return 1
    target = os.path.join(root, "CHANGELOG.md")
    with open(target, encoding="utf-8") as handle:
        text = handle.read()
    with open(target, "w", encoding="utf-8") as handle:
        handle.write(fold(text, [sections for _, _, sections in sorted(changes, key=lambda c: (c[0], c[1]))]))
    for _, path, _ in changes:
        os.remove(os.path.join(root, path))
    print(f"folded {len(changes)} change file{'' if len(changes) == 1 else 's'} into CHANGELOG.md; commit it with the deletions")
    return 0


def self_test():
    failures = []
    base = "# Changelog\n\nIntro.\n\n## [Unreleased]\n\n### Added\n\n- Old add.\n\n### Fixed\n\n- Old fix.\n\n## [0.1.0] - 2026-10-28\n\n- Old.\n"
    one = parse("### Fixed\n\n- New fix.\n")[0]
    two = parse("### Added\n\n- New add.\n- Second add.\n\n### Changed\n\n- New change.\n")[0]
    three = parse("### Security\n\n- Patched.\n")[0]
    cases = [
        ("top of a section", fold(base, [one]), "### Fixed\n\n- New fix.\n- Old fix.\n\n## [0.1.0]"),
        ("newest on top", fold(base, [parse("### Fixed\n\n- Older.\n")[0], one]), "- New fix.\n- Older.\n- Old fix.\n"),
        ("items keep their order", fold(base, [two]), "### Added\n\n- New add.\n- Second add.\n- Old add.\n\n### Changed\n\n- New change.\n\n### Fixed\n"),
        ("a section after the last", fold(base, [three]), "- Old fix.\n\n### Security\n\n- Patched.\n\n## [0.1.0]"),
        ("no Unreleased yet", fold("# Changelog\n\n## [0.1.0] - 2026-10-28\n\n- Old.\n", [one]), "# Changelog\n\n## [Unreleased]\n\n### Fixed\n\n- New fix.\n\n## [0.1.0]"),
        ("Unreleased at the end", fold("# Changelog\n\n## [Unreleased]\n", [one]), "## [Unreleased]\n\n### Fixed\n\n- New fix.\n"),
        ("an empty section", fold("## [Unreleased]\n\n### Fixed\n\n### Security\n\n- S.\n", [one]), "### Fixed\n\n- New fix.\n\n### Security\n"),
    ]
    for label, text, wanted in cases:
        if wanted not in text:
            failures.append(f"self-test: fold: {label}: wanted {wanted!r} in {text!r}")
    if fold(base, []) != base:
        failures.append("self-test: fold: no changes changed the text")
    if len(unreleased_items(fold(base, [one, two, three]))) != 7 or unreleased_items(base) != ["- Old add.", "- Old fix."]:
        failures.append("self-test: unreleased_items miscounted")
    good = ["### Fixed\n\n- A.\n", "### Added\n\n- A.\n- B.\n\n### Fixed\n\n- C.\n"]
    bad = ["- A.\n", "### Fixes\n\n- A.\n", "### Fixed\n- A.\n", "### Fixed\n\n", "### Fixed\n\n- A.\nmore\n",
           "### Fixed\n\n- A.\n\n### Fixed\n\n- B.\n", "### Fixed\n\nA.\n", "", "### Fixed\n\n-\n"]
    failures += [f"self-test: parse: good sample failed: {t!r}" for t in good if parse(t)[1]]
    failures += [f"self-test: parse: bad sample passed: {t!r}" for t in bad if not parse(t)[1]]
    names = [("changes/fix-pill-2.md", True), ("changes/Fix.md", False), ("changes/a/b.md", False), ("changes/a.txt", False), ("CHANGELOG.md", False)]
    failures += [f"self-test: name: {p}" for p, wanted in names if is_change_file(p) != wanted]
    return failures


def main(argv):
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    if argv[1:] == ["--self-test"]:
        failures = self_test()
        print("\n".join(failures) if failures else "changelog self-test passed")
        return 1 if failures else 0
    if argv[1:] == ["fold"]:
        return run_fold(root)
    print(USAGE, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
