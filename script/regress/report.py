#!/usr/bin/env -S python3 -I
"""Compares what script/regress/collect.py wrote down of two builds of Awaaz, and says what the change made worse.

    report.py OUT            reads OUT/results.json and the pictures beside it, writes OUT/report.html and OUT/report.md,
                             and leaves with 1 when anything is worse or different
    report.py OUT --faults   for a run whose changed app was broken on purpose: leaves with 1 unless each fault was found
    report.py --self-test

Four words are used, and each finding has one of them:
  broken     worked before the change and does not after it, or is clearly slower, or hears worse
  different  looks or reads otherwise than before: fine when the change meant it, and it needs a look either way
  already    does not work before the change either, and for the same reason, so the change is not to blame
  unknown    something was not seen on one side, or failed on both sides in two ways, so nothing can be said of it
"""
import argparse
import html
import json
import re
import statistics
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image

WORSE = ("broken", "different", "unknown")
FLOORS = {"_ms": 25, "_mb": 15, "cpu_ms_per_s": 8, "wakeups_per_s": 15, "p95_ms": 8, "worst_ms": 60}
EXPECTED = {"look": ("different", "screens"), "feature": ("broken", "copy"), "words": ("broken", "take-fillers"),
            "feel": ("broken", "press_to_pill_ms"), "hearing": ("broken", "of people, whole")}
MAY_FOLLOW = re.compile(r"copy|take-fillers|take-long|meeting.*|.*_ms|(of|spoken) .*")
MONTHS = r"\b(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]* \d+"
DAYS = r"\b(?:Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*\b"
RUNNING = (r"\d+:\d\d(?::\d\d)?(?:\s?[AP]M)?", MONTHS, DAYS, r"\d+(?:\.\d+)? ?(?:ms|s|m|min|h|sec\w*|hours?|minutes?|wpm|KB|MB|GB)\b", r"\d{4,}", r"\d+\.\d+",
           r"\b(?:Just now|now|today|yesterday|a moment ago)\b")
NAMES = {
    "launch_to_menu_bar_ms": "Launch until the menu bar item is there", "launch_to_window_ms": "Launch until the window is there",
    "footprint_mb": "Memory after launch", "footprint_after_takes_mb": "Memory after two takes",
    "idle_cpu_ms_per_s": "Processor time while idle, a second", "idle_wakeups_per_s": "Wakeups while idle, a second",
    "scroll_cpu_ms_per_s": "Processor time while scrolling, a second", "scroll_p95_ms": "Answer while scrolling, 95 of 100",
    "scroll_worst_ms": "Answer while scrolling, the slowest", "press_to_pill_ms": "Key press until the pill is there",
    "release_to_text_ms": "End of a take until the text is there",
    **{f"page_{page}_ms": f"A click until {page.capitalize()} is there" for page in ("today", "dictionary", "privacy", "settings", "takes")},
}
PASSING = re.compile(r"meetings\.turn|AXValueIndicator|AXScrollBar")


def finding(kind, where, name, what):
    return {"kind": kind, "where": where, "name": name, "what": what}


def same_reason(one, two):
    """Two failures for one reason, whatever the numbers and the words heard in it."""
    return re.sub(r'\d+|".*"', "", str(one)) == re.sub(r'\d+|".*"', "", str(two))


def both_failed(where, name, title, before, after):
    return finding("already" if same_reason(before, after) else "unknown", where, name, f"{title}. Before: {before}. After: {after}")


def compare_steps(base, head, where):
    found = []
    before = {step["name"]: step for step in base}
    for step in head:
        old = before.pop(step["name"], None)
        if step["ok"]:
            continue
        if old and not old["ok"]:
            found.append(both_failed(where, step["name"], step["title"], old["why"], step["why"]))
        else:
            found.append(finding("broken", where, step["name"], f"{step['title']}: {step['why']}"))
    found += [finding("unknown", where, name, f"{step['title']}: not tried after the change") for name, step in before.items()]
    return found


def settled(line):
    """A line of a window without what differs from run to run: times, dates, lengths, sizes, and the commas and capitals of words heard live. A count stays."""
    for running in RUNNING:
        line = re.sub(running, "#", line, flags=re.I)
    return re.sub(r"[\s.,?!]+", " ", line).strip().lower()


def said_by_windows(text):
    """The settled lines of every window but the pill, which comes and goes with a take."""
    lines, in_pill = set(), False
    for line in text.splitlines():
        if line.lstrip().startswith("AXWindow"):
            in_pill = line.split()[1:2] == ["pill"]
        if not in_pill and not PASSING.search(line):
            lines.add(settled(line))
    return lines


def compare_trees(folder, skip=()):
    found = []
    for name in sorted({file.stem for side in ("base", "head") for file in (folder / side).glob("*.txt") if not file.stem.startswith("update-")}):
        if name in skip:
            continue
        before, after = folder / "base" / f"{name}.txt", folder / "head" / f"{name}.txt"
        if not before.is_file() or not after.is_file():
            found.append(finding("unknown", "walk", name, f"What the window says was read only {'before' if before.is_file() else 'after'} the change"))
            continue
        one, two = (said_by_windows(file.read_text()) for file in (before, after))
        gone, new = sorted(one - two), sorted(two - one)
        if gone or new:
            what = "; ".join([f"gone: {line}" for line in gone[:6]] + [f"new: {line}" for line in new[:6]])
            found.append(finding("different", "walk", name, f"The window says something else ({len(gone)} lines gone, {len(new)} new). {what}"))
    return found


def by_person(meeting):
    """What each person of a meeting said, whatever the order in which two who spoke at once are written."""
    words = {}
    pieces = re.split(r"(You|Speaker \d+), (?:\d+:)?\d+:\d\d, ", meeting)
    for person, text in zip(pieces[1::2], pieces[2::2]):
        words[person] = f"{words.get(person, '')} {text}".strip()
    return words


def compare_facts(base, head):
    """What the takes typed, and what the menu said. The words are heard live, so a comma may come and go; a word may not."""
    found = []
    for name in sorted(base.keys() | head.keys()):
        if name not in base or name not in head:
            found.append(finding("unknown", "walk", name, f"It was seen only {'before' if name in base else 'after'} the change"))
            continue
        one, two = base[name], head[name]
        if name == "meeting":
            before, after = by_person(one), by_person(two)
            for person in before.keys() | after.keys():
                was, now = before.get(person, ""), after.get(person, "")
                if errors(was, now) > max(3, 0.1 * len(spoken(was))):
                    found.append(finding("different", "walk", name, f"{person} said \"{now}\", before \"{was}\""))
        elif isinstance(one, str) and spoken(one) != spoken(two):
            found.append(finding("different", "walk", name, f"It wrote \"{two}\", before \"{one}\""))
        elif isinstance(one, (int, float)) and name.endswith(("_ms", "_s")):
            if two > one * 2.5 + (1500 if name.endswith("_ms") else 30):
                found.append(finding("different", "walk", name, f"It took {two:.0f} {name.rsplit('_', 1)[1]}, before {one:.0f}"))
        elif isinstance(one, (int, float)) and one != two:
            found.append(finding("different", "walk", name, f"It is {two}, before {one}"))
        elif isinstance(one, list) and [settled(str(item)) for item in one] != [settled(str(item)) for item in two]:
            found.append(finding("different", "walk", name, f"It lists {two}, before {one}"))
    return found


def spread(mask, by):
    """The mask with every spot grown by `by` pixels to each side."""
    grown = mask.copy()
    for axis in (0, 1):
        now = grown.copy()
        for step in range(1, by + 1):
            now |= np.roll(grown, step, axis) | np.roll(grown, -step, axis)
        grown = now
    return grown


def pixels(path):
    return np.asarray(Image.open(path).convert("RGB")).astype(np.int16)


def differs(one, two, by=10):
    return np.abs(one - two).max(axis=2) > by


def compare_screens(folder, problems, pictures):
    found = []
    failed = {side: {one["screen"]: one["why"] for one in problems.get(side, [])} for side in ("base", "head")}
    seen = [file.stem for side in ("base", "head") for file in sorted((folder / side).glob("*.png"))]
    if not problems.get("planned"):
        found.append(finding("unknown", "screens", "planned", "The run does not say which screens it meant to draw"))
    for name in dict.fromkeys([*problems.get("planned", []), *failed["base"], *failed["head"], *seen]):
        before, after, again = (folder / side / f"{name}.png" for side in ("base", "head", "again"))
        if name in failed["head"]:
            if name in failed["base"]:
                found.append(both_failed("screens", name, "The screen did not open", failed["base"][name], failed["head"][name]))
            else:
                found.append(finding("broken", "screens", name, f"The screen did not open: {failed['head'][name]}"))
            continue
        if not before.is_file() or not after.is_file():
            which = "at all" if not before.is_file() and not after.is_file() else "before the change" if after.is_file() else "after the change"
            found.append(finding("unknown", "screens", name, f"no picture {which}{': ' + failed['base'][name] if name in failed['base'] else ''}"))
            continue
        one, two = pixels(before), pixels(after)
        if one.shape != two.shape:
            found.append(finding("different", "screens", name, f"The window is {two.shape[1]}x{two.shape[0]}, before {one.shape[1]}x{one.shape[0]}"))
            pictures[name] = None
            continue
        noise, far = np.zeros(one.shape[:2], bool), np.zeros(one.shape[:2], bool)
        if again.is_file():
            twice = pixels(again)
            if twice.shape == one.shape:
                noise = spread(differs(one, twice), 4)
                far = differs(one, two, 60) & differs(twice, two, 60)
            else:
                found.append(finding("unknown", "screens", name, "the window of the app before has two sizes in two runs"))
        changed = differs(one, two) & (~noise | far)
        count = int(changed.sum())
        if noise.mean() > 0.05:
            found.append(finding("unknown", "screens", name, f"{noise.mean():.0%} of the picture differs between two runs of the same app"))
        if count >= 12:
            rows, columns = np.where(changed)
            box = f"{columns.min()},{rows.min()} to {columns.max()},{rows.max()}"
            found.append(finding("different", "screens", name, f"{count} pixels differ, at {box}"))
            marked = (one * 0.35 + 160).astype(np.uint8)
            marked[spread(changed, 1)] = (220, 0, 60)
            target = folder / "changed"
            target.mkdir(exist_ok=True)
            Image.fromarray(marked).save(target / f"{name}.png")
            pictures[name] = f"screens/changed/{name}.png"
    return found


def floor_of(name):
    return next(limit for end, limit in sorted(FLOORS.items(), key=lambda pair: -len(pair[0])) if name.endswith(end))


def weigh(name, base, head):
    """slower or faster when nearly every pair says so, the worst quarter of each side left out; unsure when the numbers are far apart and still overlap."""
    floor = floor_of(name)

    def clear(base, head):
        old, new = statistics.median(base), statistics.median(head)
        above = sum((b > a) + 0.5 * (b == a) for a in base for b in head) / (len(base) * len(head))
        is_far = abs(new - old) > max(floor, old / 6)
        return "slower" if is_far and above >= 0.94 else "faster" if is_far and above <= 0.06 else None

    calm, after = (sorted(values)[:len(values) - len(values) // 4] for values in (base, head))
    if verdict := clear(base, head) or clear(calm, after):
        return verdict
    old, new = statistics.median(calm), statistics.median(head)
    if new > 1.5 * old + 2 * floor or sum(value > 2 * max(calm) + 2 * floor for value in head) >= 2:
        return "unsure"
    return "same"


def compare_speed(samples):
    found, table = [], []
    for name in dict.fromkeys([*NAMES, *(sample["name"] for sample in samples if "value" in sample)]):
        base, head = ([s["value"] for s in samples if s["name"] == name and s["side"] == side and "value" in s] for side in ("base", "head"))
        if not head or not base:
            kind = "broken" if base else "unknown"
            found.append(finding(kind, "speed", name, "no number after the change" if base else "no number before the change" if head else "no number at all"))
            continue
        verdict = weigh(name, base, head)
        table.append({"name": name, "base": statistics.median(base), "head": statistics.median(head), "verdict": verdict, "n": (len(base), len(head)),
                      "range": (min(base), max(base), min(head), max(head))})
        if verdict in ("slower", "unsure"):
            what = f"{NAMES.get(name, name)}: {statistics.median(head):.0f}, before {statistics.median(base):.0f}"
            found.append(finding("broken" if verdict == "slower" else "unknown", "speed", name, what if verdict == "slower" else f"{what}, but the numbers overlap: {sorted(base)}, then {sorted(head)}"))
    for name in dict.fromkeys(sample["name"] for sample in samples if "why" in sample):
        before, after = ([s["why"] for s in samples if s["name"] == name and s["side"] == side and "why" in s] for side in ("base", "head"))
        if any(one["name"] == name and one["kind"] == "broken" for one in found):
            continue
        if len(after) > 2 * len(before):
            found.append(finding("broken", "speed", name, f"It failed {len(after)} times, before {len(before)}: {after[0]}"))
        elif before:
            found.append(finding("already", "speed", name, f"It failed {len(before)} times before the change and {len(after)} after: {before[0]}"))
    return found, table


def spoken(text):
    return re.sub(r"[^a-z0-9 ]", " ", str(text).lower().replace("'", "")).split()


def errors(reference, heard):
    one, two = spoken(reference), spoken(heard)
    row = list(range(len(two) + 1))
    for i, word in enumerate(one, 1):
        last, row[0] = row[0], i
        for j, other in enumerate(two, 1):
            last, row[j] = row[j], min(row[j] + 1, row[j - 1] + 1, last + (word != other))
    return row[-1]


def compare_words(words):
    found, table = [], []
    references = words["references"]
    for side in ("base", "head"):
        if words[side].get("why"):
            found.append(finding("broken" if side == "head" and not words["base"].get("why") else "unknown", "words", side, words[side]["why"]))
    base, head = words["base"]["heard"], words["head"]["heard"]
    for kind in dict.fromkeys(one["kind"] for one in references.values()):
        files = [name for name, one in references.items() if one["kind"] == kind and name in base and name in head]
        said = sum(len(spoken(references[name]["text"])) for name in files)
        if not said:
            continue
        old, new = (sum(errors(references[name]["text"], side[name].get("text", "")) for name in files) for side in (base, head))
        table.append({"kind": kind, "files": len(files), "words": said, "base": old / said, "head": new / said})
        if new - old >= 3 and new > old * 1.1:
            found.append(finding("broken", "words", kind, f"{new} of {said} words wrong, before {old}"))
    again = words.get("again", {}).get("heard", {})
    for name in references:
        if name not in base or name not in head:
            found.append(finding("unknown", "words", name, "It was not heard on both sides"))
            continue
        one, two = base[name].get("text", ""), head[name].get("text", "")
        twice = again.get(name, {}).get("text", one)
        if two in (one, twice):
            continue
        if one == twice or errors(references[name]["text"], two) > max(errors(references[name]["text"], text) for text in (one, twice)) + 2:
            found.append(finding("different", "words", name, f"It wrote \"{two}\", before \"{one}\""))
    return found, table


def compare_crashes(crashes):
    """A crash of the app before excuses one crash of the app after in the same place of the app's own code, and no more."""
    def place(one):
        return one["exception"], *one["at"][:3]

    before = [place(one) for one in crashes if one["side"] == "base" and one["at"]]
    found = []
    for one in crashes:
        if one["side"] == "head":
            was = place(one) in before
            if was:
                before.remove(place(one))
            found.append(finding("already" if was else "broken", "crash", one["file"], f"{one['exception']} in {', '.join(one['at'] or one.get('top', []))}"))
    return found


def compare(out):
    results = json.loads((out / "results.json").read_text())
    found, tables, pictures = [], {"speed": [], "words": []}, {}
    if "crashes" not in results:
        found.append(finding("unknown", "crash", "crashes", "The run ended before it looked for crashes"))
    found += compare_crashes(results.get("crashes", []))
    if not results["parts"]:
        found.append(finding("unknown", "run", "parts", "Nothing was compared"))
    for part in results["parts"]:
        if part not in results or "why" in results[part]:
            found.append(finding("unknown", part, part, results.get(part, {}).get("why", "it never ran")))
            if part != "walk" or "head" not in results.get(part, {}):
                continue
        data = results[part]
        if part == "walk":
            found += compare_steps(data["base"]["steps"], data["head"]["steps"], "walk")
            broken = {one["name"] for one in found}
            failed = {step["name"] for side in ("base", "head") for step in data[side]["steps"] if not step["ok"]}
            found += [one for one in compare_trees(out / "walk", failed) + compare_facts(data["base"]["facts"], data["head"]["facts"]) if one["name"] not in broken]
            if not data.get("update", {}).get("steps"):
                found.append(finding("unknown", "walk", "update", "The changed app never opened the folder of the app before it"))
            found += [finding("broken", "walk", step["name"], f"{step['title']}: {step['why']}") for step in data.get("update", {"steps": []})["steps"] if not step["ok"]]
        elif part == "screens":
            found += compare_screens(out / "screens", data, pictures)
        elif part == "speed":
            more, tables["speed"] = compare_speed(data)
            found += more
        else:
            more, tables["words"] = compare_words(data)
            found += more
    return results, found, tables, pictures


def said(results, found):
    counts = {kind: sum(one["kind"] == kind for one in found) for kind in (*WORSE, "already")}
    if not any(counts[kind] for kind in WORSE):
        line = "Nothing got worse, and nothing looks or reads different."
    else:
        line = ", ".join(f"{counts[kind]} {kind}" for kind in WORSE if counts[kind]) + "."
    if counts["already"]:
        line += f" {counts['already']} did not work before the change either."
    return line


def number(value):
    return f"{value:.0f}" if value >= 20 else f"{value:.1f}"


def markdown(results, found, tables):
    apps = results["apps"]
    lines = ["# Awaaz before and after", "", said(results, found), "",
             f"Before is {apps['base']['commit'][:9]} ({apps['base']['subject']}), after is {apps['head']['commit'][:9]} ({apps['head']['subject']})."]
    if apps["head"].get("same"):
        lines += ["", "The change leaves the app alone, so one build served for both: this run shows only how steady the checks are."]
    if apps["base"].get("file_key"):
        lines += ["", "This Mac has no Secure Enclave, so both apps kept the key of the history in a file."]
    for kind in (*WORSE, "already"):
        these = [one for one in found if one["kind"] == kind]
        if these:
            lines += ["", f"## {kind.capitalize()}", ""]
            lines += [f"- **{one['where']}, {one['name']}**: {one['what']}".replace("\n", " ") for one in these[:60]]
            if len(these) > 60:
                lines.append(f"- and {len(these) - 60} more, in report.html")
    if tables["speed"]:
        lines += ["", "## Speed", "", "| | Before | After | |", "| --- | ---: | ---: | --- |"]
        lines += [f"| {NAMES.get(row['name'], row['name'])} | {number(row['base'])} | {number(row['head'])} | {row['verdict']} |" for row in tables["speed"]]
    if tables["words"]:
        lines += ["", "## Words heard wrong", "", "| Recordings | Words | Before | After |", "| --- | ---: | ---: | ---: |"]
        lines += [f"| {row['files']} {row['kind']} | {row['words']} | {row['base']:.1%} | {row['head']:.1%} |" for row in tables["words"]]
    return "\n".join(lines) + "\n"


STYLE = """body{font:15px/1.5 -apple-system,system-ui,sans-serif;margin:32px auto;max-width:1240px;padding:0 20px;color:#1d1d1f;background:#fff}
h2{margin-top:40px}table{border-collapse:collapse}td,th{padding:5px 14px 5px 0;border-bottom:1px solid #ddd;text-align:left;vertical-align:top}
.broken,.slower,.unknown,.unsure{color:#b3001b;font-weight:600}.different{color:#8a5200;font-weight:600}.faster{color:#12652f}.already{color:#666}
.pair{display:flex;gap:12px;margin:8px 0 28px}.pair figure{flex:1;margin:0;min-width:0}.pair img{width:100%;border:1px solid #ddd}figcaption{color:#666}"""


def page(results, found, tables, pictures, out):
    def cell(text):
        return html.escape(str(text))

    def pair(title, files):
        shown = "".join(f'<figure><figcaption>{cell(name)}</figcaption><a href="{file}"><img loading="lazy" src="{file}"></a></figure>'
                        for name, file in files if file and (out / file).is_file())
        return f"<h4>{title}</h4><div class=pair>{shown}</div>" if shown else ""

    parts = [f"<!DOCTYPE html><meta charset=utf-8><title>Awaaz before and after</title><style>{STYLE}</style><h1>Awaaz before and after</h1>"
             f"<p><b>{cell(said(results, found))}</b></p>"]
    parts.append("<table>" + "".join(f"<tr><td>{cell(name)}<td>{cell(app['commit'][:9])}<td>{cell(app['subject'])}<td>{app['app_mb']} MB"
                                     for name, app in (("Before", results["apps"]["base"]), ("After", results["apps"]["head"]))) + "</table>")
    if found:
        parts.append("<h2>Findings</h2><table>" + "".join(
            f"<tr><td class={one['kind']}>{one['kind']}<td>{one['where']}<td>{cell(one['name'])}<td>{cell(one['what'])}"
            for kind in (*WORSE, "already") for one in found if one["kind"] == kind) + "</table>")
    if tables["speed"]:
        parts.append("<h2>Speed</h2><table><tr><th><th>Before<th>After<th><th>Lowest to highest, before and after" + "".join(
            f"<tr><td>{cell(NAMES.get(row['name'], row['name']))}<td>{number(row['base'])}<td>{number(row['head'])}<td class={row['verdict']}>{row['verdict']}"
            f"<td>{' to '.join(number(v) for v in row['range'][:2])}, {' to '.join(number(v) for v in row['range'][2:])}" for row in tables["speed"]) + "</table>")
    if tables["words"]:
        parts.append("<h2>Words heard wrong</h2><table>" + "".join(
            f"<tr><td>{row['files']} {cell(row['kind'])}<td>{row['words']} words<td>{row['base']:.1%}<td>{row['head']:.1%}" for row in tables["words"]) + "</table>")
    changed = [name for name in pictures]
    if changed:
        parts.append("<h2>Screens that differ</h2>" + "".join(
            pair(cell(name), [("Before", f"screens/base/{name}.png"), ("After", f"screens/head/{name}.png"), ("Where", pictures[name])]) for name in changed))
    if isinstance(results.get("walk"), dict) and "base" in results["walk"]:
        after = {step["name"]: step for step in results["walk"].get("head", {"steps": []})["steps"]}
        parts.append("<h2>The walk</h2>")
        for step in results["walk"]["base"]["steps"]:
            other = after.get(step["name"], {"ok": False})
            state = "".join(f" <span class={'faster' if one['ok'] else 'broken'}>{side} {'works' if one['ok'] else 'fails'}</span>" for side, one in (("before", step), ("after", other)))
            parts.append(pair(f"{cell(step['title'])}{state}", [("Before", f"walk/base/{step['name']}.png"), ("After", f"walk/head/{step['name']}.png")]))
        for step in results["walk"].get("update", {"steps": []})["steps"]:
            parts.append(pair(cell(step["title"]), [("After", f"walk/head/{step['name']}.png")]))
    rest = [file.stem for file in sorted((out / "screens" / "base").glob("*.png")) if file.stem not in pictures] if (out / "screens").is_dir() else []
    if rest:
        parts.append(f"<h2>The {len(rest)} screens that are the same</h2>" + "".join(
            pair(cell(name), [("Before", f"screens/base/{name}.png"), ("After", f"screens/head/{name}.png")]) for name in rest))
    return "\n".join(parts)


def missed(found):
    """The faults a broken app was given that the report did not find."""
    return [kind for kind, (verdict, place) in EXPECTED.items()
            if not any(one["kind"] == verdict and place in (one["name"], one["where"]) for one in found)]


def unplanned(found):
    """What broke that none of the faults explains."""
    return [f"{one['where']}, {one['name']}" for one in found if one["kind"] == "broken" and not MAY_FOLLOW.fullmatch(one["name"])]


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("out", type=Path, nargs="?")
    parser.add_argument("--faults", action="store_true")
    parser.add_argument("--self-test", action="store_true")
    arguments = parser.parse_args()
    if arguments.self_test:
        self_test()
        return
    if not arguments.out:
        parser.error("the folder collect.py filled is missing")
    results, found, tables, pictures = compare(arguments.out)
    text = markdown(results, found, tables)
    if arguments.faults:
        lost, more = missed(found), unplanned(found)
        text = (f"The app was broken on purpose in {len(EXPECTED)} ways, and the report {'missed ' + ', '.join(lost) if lost else 'found them all'}."
                f"{' This broke too, and no fault explains it: ' + '; '.join(more) + '.' if more else ''}\n\n{text}")
    (arguments.out / "report.md").write_text(text)
    (arguments.out / "report.html").write_text(page(results, found, tables, pictures, arguments.out))
    print(text)
    sys.exit(bool(missed(found) or unplanned(found)) if arguments.faults else any(one["kind"] in WORSE for one in found))


def self_test():
    def step(name, ok=True):
        return {"name": name, "title": name.capitalize(), "ok": ok, "why": None if ok else "it did not"}

    def kinds(found):
        return sorted((one["kind"], one["name"]) for one in found)

    def samples(name, base, head):
        return [{"side": side, "name": name, "value": value} for side, values in (("base", base), ("head", head)) for value in values]

    assert kinds(compare_steps([step("a"), step("b"), step("c", False), step("d")], [step("a"), step("b", False), step("c", False)], "walk")) == [
        ("already", "c"), ("broken", "b"), ("unknown", "d")]
    assert compare_speed(samples("press_to_pill_ms", [40, 44, 42, 47], [41, 45, 43, 44]))[1][0]["verdict"] == "same"
    assert compare_speed(samples("press_to_pill_ms", [40, 44, 42, 47], [190, 195, 200, 191]))[1][0]["verdict"] == "slower"
    assert compare_speed(samples("press_to_pill_ms", [190, 195, 200, 191], [40, 44, 42, 47]))[1][0]["verdict"] == "faster"
    assert compare_speed(samples("press_to_pill_ms", [40, 300, 42, 200], [100, 90, 250, 240]))[1][0]["verdict"] == "unsure", "they overlap"
    assert compare_speed(samples("page_today_ms", [300, 302, 298, 1900], [1500, 1510, 1490, 1505]))[1][0]["verdict"] == "slower", "one slow one hides nothing"
    assert weigh("press_to_pill_ms", [40, 41, 42, 43, 44, 45, 46, 47], [40, 41, 42, 43, 3000, 3100, 3200, 3300]) == "unsure"
    assert weigh("press_to_pill_ms", [40, 41, 42, 43, 44, 45, 46, 47], [40, 41, 42, 43, 44, 45, 3200, 3300]) == "unsure"
    assert weigh("press_to_pill_ms", [40, 41, 42, 43, 44, 45, 46, 47], [40, 41, 42, 43, 44, 45, 46, 900]) == "same", "one slow one is chance"
    assert ("broken", "page_today_ms") in kinds(compare_speed(samples("page_today_ms", [40], []))[0])
    assert {name for kind, name in kinds(compare_speed([])[0]) if kind == "unknown"} == set(NAMES)
    flaky = [{"side": side, "name": "release_to_text_ms", "why": "no text"} for side in ("base", *["head"] * 7)] + samples("release_to_text_ms", [900] * 7, [900])
    assert ("broken", "release_to_text_ms") in kinds(compare_speed(flaky)[0])
    lost = [{**step("a", False), "why": "typed nothing"}]
    assert kinds(compare_steps([{**step("a", False), "why": "the menu did not open in 4 clicks"}], lost, "walk")) == [("unknown", "a")]
    late = [{"side": "head", "name": "press_to_pill_ms", "why": "no pill"}]
    assert ("broken", "press_to_pill_ms") in kinds(compare_speed(samples("press_to_pill_ms", [40, 41], [40]) + late)[0])
    assert errors("the quick brown fox", "The quick, brown box jumps") == 2
    assert settled("AXText  Today at 3:41 PM") == settled("AXText  Today at 11:02 AM")
    assert settled("AXText takes.row Please ask about it., TextEdit, 5 s") == settled("AXText takes.row Please ask about it, TextEdit, 6 s")
    shown = "AXWindow main \n  AXButton x Save\nAXWindow pill Pill\n  AXStaticText pill.caption Inserted\n"
    assert said_by_windows(shown) == said_by_windows("AXWindow main \n  AXButton x Save\n") != said_by_windows("AXWindow main \n")
    assert settled("0 takes, 3 s") != settled("12 takes, 4 s")
    assert settled("Thu, Dec 31") == settled("Fri, Jan 1")
    words = {"references": {"a.wav": {"text": "one two three four five six", "kind": "people"}},
             "base": {"heard": {"a.wav": {"text": "One two three four five six."}}}, "head": {"heard": {"a.wav": {"text": "One six."}}}}
    assert kinds(compare_words(words)[0]) == [("broken", "people"), ("different", "a.wav")]
    assert compare_words({**words, "head": words["base"]})[0] == []
    wobbly = {**words, "head": words["base"], "again": {"heard": {"a.wav": {"text": "One two three four five fix."}}}}
    assert compare_words({**wobbly, "head": {"heard": {"a.wav": {"text": "One too three four five six."}}}})[0] == [], "the app before does not agree with itself"
    assert kinds(compare_words({**words, "head": {"heard": {}}})[0]) == [("unknown", "a.wav")]
    assert kinds(compare_facts({"n": 12, "ready_s": 8, "t_ms": 900, "l": ["at 3:41 PM"]}, {"n": 3, "ready_s": 11, "t_ms": 60000, "l": ["at 12:02 AM"]})) == [("different", "n"), ("different", "t_ms")]
    aborts = [{"side": side, "file": side, "exception": "SIGABRT", "at": [at], "top": []} for side, at in (("base", "quit"), ("head", "quit"), ("head", "quit"), ("head", "save"))]
    assert [one["kind"] for one in compare_crashes(aborts)] == ["already", "broken", "broken"]
    talk = "You, 0:03, We looked at the cabin You, 0:09, and the garden Speaker 1, 0:03, We looked at the cabin and the garden"
    swapped = "Speaker 1, 0:03, We looked at the cabin Speaker 1, 0:09, and the garden. You, 1:00:03, We looked at the cabin and the garden"
    assert compare_facts({"meeting": talk}, {"meeting": swapped}) == []
    assert kinds(compare_facts({"meeting": talk}, {"meeting": talk.replace("Speaker 1", "Speaker 2")})) == [("different", "meeting")] * 2
    assert weigh("press_to_pill_ms", [184, 186, 187, 193, 194, 195, 515, 542], [342, 360, 453, 480, 599, 610, 650, 706]) == "slower"
    assert compare_facts({"a": "Move it, please."}, {"a": "Move it please"}) == []
    assert kinds(compare_facts({"a": "Move it", "menu": ["x"]}, {"a": "Move that", "menu": []})) == [("different", "a"), ("different", "menu")]
    with tempfile.TemporaryDirectory() as place:
        out = Path(place)
        for side in ("base", "head", "again"):
            (out / "screens" / side).mkdir(parents=True)
        for side in ("base", "head"):
            (out / "walk" / side).mkdir(parents=True, exist_ok=True)
            (out / "walk" / "head").mkdir(parents=True, exist_ok=True)
            (out / "walk" / "head" / "update-open.txt").write_text("AXButton only the changed app opens the old folder\n")
            (out / "walk" / side / "page.txt").write_text(f"AXButton x {'Save' if side == 'base' else 'Keep'}\n")
        plain = np.full((80, 120, 3), 240, np.uint8)
        moved, clock = plain.copy(), plain.copy()
        moved[20:30, 40:60] = 20
        clock[60:66, 10:30] = 90
        hidden = plain.copy()
        hidden[60:66, 10:30] = 0
        for name, pictures in (("same", (plain, plain, plain)), ("moved", (plain, moved, plain)), ("clock", (plain, clock, clock)), ("under", (plain, hidden, clock))):
            for side, picture in zip(("base", "head", "again"), pictures):
                Image.fromarray(picture).save(out / "screens" / side / f"{name}.png")
        note = {"commit": "0" * 40, "subject": "s", "app_mb": 1}
        (out / "results.json").write_text(json.dumps({
            "crashes": [{"side": side, "file": side, "exception": "SIGTRAP", "at": [at]} for side, at in (("base", "a"), ("head", "a"), ("head", "b"))],
            "parts": ["walk", "screens", "speed", "words"], "apps": {"base": note, "head": note},
            "walk": {"base": {"steps": [step("copy"), step("page")], "facts": {}}, "head": {"steps": [step("copy", False), step("page")], "facts": {}},
                     "update": {"steps": [step("open", False)]}},
            "screens": {"planned": ["same", "lost"], "base": [], "head": [{"screen": "gone", "why": "no"}], "again": []},
            "speed": samples("press_to_pill_ms", [40, 41, 42, 43], [190, 191, 192, 193])}))
        results, found, tables, pictures = compare(out)
        assert set(kinds(found)) - {("unknown", name) for name in NAMES} == {
            ("already", "head"), ("broken", "copy"), ("broken", "gone"), ("broken", "head"), ("broken", "open"), ("broken", "press_to_pill_ms"),
            ("different", "moved"), ("different", "under"), ("different", "page"), ("unknown", "lost"), ("unknown", "words")}, kinds(found)
        assert missed(found) == ["words", "hearing"] and unplanned(found) == ["crash, head", "walk, open", "screens, gone"]
        assert "moved" in page(results, found, tables, pictures, out) and "## Broken" in markdown(results, found, tables)
    print("report.py: the self-test passed")


if __name__ == "__main__":
    main()
