"""Reads the raw samples of ci-apps.sh and prints both apps side by side.

usage: python3 -I apps-report.py <measures.jsonl>     the table: median (least to most, samples), and Blood over Swift
       python3 -I apps-report.py --lines <repo>       lines of code as samples, for the same file
       python3 -I apps-report.py --self-test

A ratio of 0.50 means that the Blood app's median is half of the Swift app's. What each number proves is at the top of ci-apps.sh.
"""

import json
import os
import re
import sys
from collections import defaultdict
from statistics import median

APPS = ("swift", "blood")
# (state, metric, name, unit), in the order they are printed. One of these without samples is said to be missing.
EXPECTED = [
    ("Size", None, None, None),
    ("size", "bundle_mb", "bundle without model files", "MB"),
    ("size", "bundle_with_model_mb", "bundle with the English model", "MB"),
    ("size", "executable_mb", "executable", "MB"),
    ("size", "executable_stripped_mb", "executable, stripped", "MB"),
    ("size", "linked_libraries", "libraries it links by name", ""),
    ("Build, optimized", None, None, None),
    ("build", "clean_build_s", "clean build", "s"),
    ("build", "clean_build_s_cpu", "clean build, CPU", "s"),
    ("build", "incremental_build_s", "after a change in one file", "s"),
    ("build", "incremental_build_s_cpu", "after a change in one file, CPU", "s"),
    ("Launch", None, None, None),
    ("first", "launch_item_ms", "to the menu bar item, first ever", "ms"),
    ("cold", "launch_item_ms", "to the menu bar item, cold", "ms"),
    ("warm", "launch_item_ms", "to the menu bar item, warm", "ms"),
    ("warm", "launch_item_answers_ms", "until the item answers, warm", "ms"),
    ("cold", "launch_window_ms", "to the window, cold", "ms"),
    ("warm", "launch_window_ms", "to the window, warm", "ms"),
    ("idle", "launch_quiet_ms", "until quiet, no window", "ms"),
    ("window-open", "launch_quiet_ms", "until quiet, window open", "ms"),
    ("model-first", "launch_model_ms", "to model ready, first ever", "ms"),
    ("model", "launch_model_ms", "to model ready", "ms"),
    ("model", "launch_quiet_ms", "until quiet, with the model", "ms"),
    ("Memory", None, None, None),
    ("idle", "footprint_mb", "footprint, no window", "MB"),
    ("window-open", "footprint_mb", "footprint, window open", "MB"),
    ("model", "footprint_mb", "footprint, model loaded", "MB"),
    ("model", "lifetime_peak_mb", "footprint, peak while loading", "MB"),
    ("take-one", "take_peak_footprint_mb", "footprint, peak in take one", "MB"),
    ("take-two", "take_peak_footprint_mb", "footprint, peak in take two", "MB"),
    ("take", "footprint_mb", "footprint, after two takes", "MB"),
    ("idle", "ps_rss_mb", "rss (ps), no window", "MB"),
    ("window-open", "ps_rss_mb", "rss (ps), window open", "MB"),
    ("model", "ps_rss_mb", "rss (ps), model loaded", "MB"),
    ("idle", "footprint_tool_mb", "check: `footprint`, no window", "MB"),
    ("Idle", None, None, None),
    ("idle", "idle_cpu_ms_per_s", "CPU, no window", "ms/s"),
    ("window-open", "idle_cpu_ms_per_s", "CPU, window open", "ms/s"),
    ("model", "idle_cpu_ms_per_s", "CPU, model loaded", "ms/s"),
    ("idle", "idle_wakeups_per_s", "wakeups, no window", "/s"),
    ("window-open", "idle_wakeups_per_s", "wakeups, window open", "/s"),
    ("model", "idle_wakeups_per_s", "wakeups, model loaded", "/s"),
    ("idle", "threads", "threads, no window", ""),
    ("window-open", "threads", "threads, window open", ""),
    ("model", "threads", "threads, model loaded", ""),
    ("idle", "images", "loaded libraries, no window", ""),
    ("window-open", "images", "loaded libraries, window open", ""),
    ("model", "images", "loaded libraries, model loaded", ""),
    ("Takes", None, None, None),
    ("take-one", "release_to_text_ms", "key release to text, one", "ms"),
    ("take-one", "release_sent_to_text_ms", "the same from the key sent, one", "ms"),
    ("take-two", "release_to_text_ms", "key release to text, two", "ms"),
    ("take-two", "release_sent_to_text_ms", "the same from the key sent, two", "ms"),
    ("take-one", "take_cpu_ms", "CPU of take one", "ms"),
    ("take-two", "take_cpu_ms", "CPU of take two", "ms"),
    ("Lines of code", None, None, None),
    ("app", "lines", "the app", ""),
    ("tests", "lines", "tests", ""),
]
# Measured on one side only, or by the way: shown when there, never missed.
EXTRA = {
    ("build", "sqlcipher_build_s"): ("Blood's SQLCipher, with its download", "s"),
    ("build", "sqlcipher_build_s_cpu"): ("Blood's SQLCipher, CPU", "s"),
    ("first", "launch_quiet_ms"): ("until quiet, first ever", "ms"),
    ("model-first", "launch_quiet_ms"): ("until quiet, first model load", "ms"),
}
# Setting the scene, not measuring.
UNSHOWN_STATES = {"settle"}

TOOLS = {"bench", "capture_check", "cli", "probe", "snap", "speakers-bench", "store-bench", "store-plain", "swift-bench", "take_demo", "transcribe"}
LANGUAGES = {
    ".swift": "Swift", ".blood": "Blood", ".js": "JavaScript", ".mjs": "JavaScript", ".html": "HTML", ".css": "CSS",
    ".py": "Python", ".sh": "Shell", ".c": "C", ".h": "C", ".m": "Objective-C",
}
HASH_COMMENTS = {"Python", "Shell"}


def code_lines(text: str, language: str) -> int:
    """Lines that hold more than blanks and comments. A `/*` inside a string would fool it."""
    is_in_block = False
    count = 0
    mark = "#" if language in HASH_COMMENTS else "//"
    for line in text.splitlines():
        rest = line.strip()
        if language not in HASH_COMMENTS:
            if is_in_block:
                before, end, rest = rest.partition("*/")
                if not end:
                    continue
                is_in_block = False
                rest = rest.strip()
            if rest.startswith("/*"):
                before, end, rest = rest.partition("*/")
                is_in_block = not end
                rest = rest.strip() if end else ""
        if rest and not rest.startswith(mark):
            count += 1
    return count


def kind_of(app: str, path: str) -> str:
    """Whether a file is the app, a test or a tool. `path` is below the repo."""
    parts = path.split("/")
    name = parts[-1]
    if re.search(r"(_tests?\.blood|\.test\.m?js)$", name) or parts[0] == "Tests" or "test" in parts[:-1] or "tests" in parts[:-1]:
        return "tests"
    if app == "blood" and (parts[1] in TOOLS or parts[1] == "scripts"):
        return "tools"
    return "app"


def count_lines(repo: str) -> list[dict]:
    totals: dict[tuple[str, str, str], int] = defaultdict(int)
    for app, folders in (("swift", ("Sources", "Extensions", "Tests")), ("blood", ("blood",))):
        for folder in folders:
            for at, below, names in os.walk(os.path.join(repo, folder)):
                below[:] = [one for one in below if not one.startswith(".") and one not in ("vendor", "node_modules")]
                for name in names:
                    language = LANGUAGES.get(os.path.splitext(name)[1])
                    if not language:
                        continue
                    full = os.path.join(at, name)
                    with open(full, encoding="utf-8", errors="replace") as handle:
                        count = code_lines(handle.read(), language)
                    totals[(app, kind_of(app, os.path.relpath(full, repo).replace(os.sep, "/")), language)] += count
    samples = []
    for (app, kind), languages in sorted({(app, kind): None for app, kind, _ in totals}.items()):
        found = {language: count for (a, k, language), count in sorted(totals.items()) if (a, k) == (app, kind)}
        samples.append({"app": app, "state": kind, "round": 1, "metric": "lines", "value": sum(found.values()), "languages": found})
    return samples


def shown(value: float) -> str:
    if value == int(value) and abs(value) >= 1 or value == 0:
        return str(int(value))
    return f"{value:.0f}" if abs(value) >= 1000 else f"{value:.1f}" if abs(value) >= 10 else f"{value:.2f}"


def cell(values: list[float]) -> str:
    if not values:
        return "missing"
    if len(values) == 1:
        return f"{shown(values[0])} (1)"
    return f"{shown(median(values))} ({shown(min(values))} to {shown(max(values))}, {len(values)})"


def ratio(sides: dict[str, list[float]]) -> str:
    if not sides["swift"] or not sides["blood"]:
        return "-"
    swift, blood = median(sides["swift"]), median(sides["blood"])
    if swift <= 0:
        return "same" if blood == swift else "-"
    # Ranges that overlap may be chance.
    apart = min(sides["swift"]) > max(sides["blood"]) or min(sides["blood"]) > max(sides["swift"])
    return f"{blood / swift:.2f}" + ("" if apart or len(sides["swift"]) == len(sides["blood"]) == 1 else " ~")


def report(lines: list[str]) -> str:
    values: dict[tuple[str, str], dict[str, list[float]]] = defaultdict(lambda: {app: [] for app in APPS})
    failures: dict[tuple[str, str, str, str], int] = defaultdict(int)
    texts: dict[tuple[str, str], dict[str, int]] = defaultdict(lambda: defaultdict(int))
    owners: dict[tuple[str, str], int] = defaultdict(int)
    looks: list[float] = []
    languages = []
    unread = 0
    for line in lines:
        if not line.strip():
            continue
        try:
            one = json.loads(line)
            app, state, metric = one["app"], one["state"], one["metric"]
            if "failed" in one:
                failures[(app, state, metric, str(one["failed"]))] += 1
            elif "text" in one:
                texts[(state, app)][one["text"]] += 1
            else:
                values[(state, metric)][app].append(float(one["value"]))
                if "owner" in one:
                    owners[(app, one["owner"])] += 1
                if "look_ms" in one:
                    looks.append(float(one["look_ms"]))
                if "languages" in one:
                    languages.append(one)
        except (ValueError, KeyError, TypeError):
            unread += 1

    rows: list[tuple[str, ...]] = [("", "Swift", "Blood", "Blood / Swift")]
    missing: dict[str, list[str]] = {app: [] for app in APPS}
    group = ""
    listed = set()
    for state, metric, name, unit in EXPECTED:
        if metric is None:
            group = state
            rows.append((state.upper(),))
            continue
        listed.add((state, metric))
        sides = values.get((state, metric)) or {app: [] for app in APPS}
        for app in APPS:
            if not sides[app]:
                missing[app].append(f"{group}: {name}")
        rows.append((f"  {name}{', ' + unit if unit else ''}", cell(sides["swift"]), cell(sides["blood"]), ratio(sides)))
    others = [key for key in values if key not in listed and key[0] not in UNSHOWN_STATES]
    if others:
        rows.append(("OTHER",))
        for state, metric in sorted(others):
            name, unit = EXTRA.get((state, metric), (f"{metric} ({state})", ""))
            sides = values[(state, metric)]
            rows.append((f"  {name}{', ' + unit if unit else ''}", *(cell(sides[app]) if sides[app] else "-" for app in APPS), ratio(sides)))

    widths = [max(len(row[i]) for row in rows if len(row) > i) for i in range(4)]
    said = ["Median (least to most, samples). ~ means that the ranges of the two overlap, so the difference may be chance.", ""]
    said += ["  ".join(text.ljust(widths[i]) for i, text in enumerate(row)).rstrip() for row in rows]
    for one in languages:
        said += ["", f"{one['app']} {one['state']}: " + ", ".join(f"{language} {count}" for language, count in one["languages"].items())] if one["languages"] else []
    if looks:
        said += ["", f"The outside look for windows came every {median(looks):.1f} ms (at most {max(looks):.1f} on average in a launch), so a launch time is off by up to that."]
    if owners:
        said += ["The menu bar item's window belonged to: " + ", ".join(f"{app} {owner} {count}x" for (app, owner), count in sorted(owners.items()))]
    if texts:
        said += ["", "WHAT WAS HEARD"]
        for (state, app), heard in sorted(texts.items()):
            said += [f"  {state} {app} {count}x: {text}" for text, count in heard.items()]
        for state in sorted({state for state, _ in texts}):
            sides_heard = [set(texts.get((state, app), {})) for app in APPS]
            if all(sides_heard) and sides_heard[0] != sides_heard[1]:
                said.append(f"  {state}: THE TWO DID NOT HEAR THE SAME WORDS")
    said += [""]
    for app in APPS:
        said.append(f"{app.capitalize()} is missing nothing." if not missing[app] else f"{app.capitalize()} is missing {len(missing[app])}: " + "; ".join(missing[app]))
    if failures:
        said += ["", "FAILED"] + [f"  {app} {state} {metric}: {why} ({count}x)" for (app, state, metric, why), count in sorted(failures.items())]
    if unread:
        said += ["", f"{unread} lines were not read."]
    return "\n".join(said)


def self_test() -> int:
    def one(app: str, state: str, metric: str, **more: object) -> str:
        return json.dumps({"app": app, "state": state, "round": 1, "metric": metric, **more})

    lines = [one("swift", "warm", "launch_item_ms", value=value, look_ms=1.5, owner="system") for value in (300, 100, 200)]
    lines += [one("blood", "warm", "launch_item_ms", value=value, look_ms=2.5, owner="app") for value in (50, 40, 60, 90)]
    lines += [one("swift", "idle", "threads", value=8), one("blood", "idle", "threads", value=12)]
    lines += [one("swift", "idle", "idle_cpu_ms_per_s", value=0), one("blood", "idle", "idle_cpu_ms_per_s", value=0)]
    lines += [one("swift", "window-open", "footprint_mb", value=value) for value in (10, 30)] + [one("blood", "window-open", "footprint_mb", value=value) for value in (20, 40)]
    lines += [one("swift", "size", "bundle_mb", value=0.5), one("swift", "settle", "launch_item_ms", value=9999), one("blood", "build", "sqlcipher_build_s", value=31.25)]
    lines += [one("blood", "take", "release_to_text_ms", failed="no text landed")] * 2
    lines += [one("swift", "take-one", "text", text="Hello."), one("blood", "take-one", "text", text="Hallo."), "not json", "", '{"app":"swift"}']
    got = report(lines)
    rows = [re.sub(r" {2,}", " | ", line.strip()) for line in got.splitlines()]
    wanted = [
        "to the menu bar item, warm, ms | 200 (100 to 300, 3) | 55 (40 to 90, 4) | 0.28",
        "threads, no window | 8 (1) | 12 (1) | 1.50",
        "CPU, no window, ms/s | 0 (1) | 0 (1) | same",
        "footprint, window open, MB | 20 (10 to 30, 2) | 30 (20 to 40, 2) | 1.50 ~",
        "bundle without model files, MB | 0.50 (1) | missing | -",
        "Blood's SQLCipher, with its download, s | - | 31.2 (1) | -",
        "blood take release_to_text_ms: no text landed (2x)",
        "take-one: THE TWO DID NOT HEAR THE SAME WORDS",
        "2 lines were not read.",
    ]
    wrong = [line for line in wanted if line not in rows]
    if "9999" in got:
        wrong.append("a settling launch is shown")
    blood_missing = next(line for line in got.splitlines() if line.startswith("Blood is missing"))
    if "bundle without model files" not in blood_missing or "threads, no window" in blood_missing:
        wrong.append("what Blood is missing")
    if code_lines("// a\n\n/* b\n c */ let x = 1\nlet y = 2 // d\n/* e */\n", "Swift") != 2 or code_lines("#!/x\n# a\nb\n", "Shell") != 1:
        wrong.append("code_lines")
    kinds = [kind_of("blood", "blood/desk/desk_tests.blood"), kind_of("blood", "blood/desk/desk.blood"), kind_of("blood", "blood/probe/main.blood"), kind_of("swift", "Tests/A/B.swift")]
    if kinds != ["tests", "app", "tools", "tests"]:
        wrong.append(f"kind_of: {kinds}")
    if "Swift is missing" not in report([]) or "Blood is missing" not in report([]):
        wrong.append("an empty file")
    for line in wrong:
        print(f"wrong: {line}")
    if wrong:
        print(got)
        return 1
    print("apps-report: self-test passed")
    return 0


def main() -> int:
    if sys.argv[1:] == ["--self-test"]:
        return self_test()
    if len(sys.argv) == 3 and sys.argv[1] == "--lines":
        for sample in count_lines(sys.argv[2]):
            print(json.dumps(sample))
        return 0
    if len(sys.argv) != 2 or sys.argv[1].startswith("-"):
        print(__doc__, file=sys.stderr)
        return 64
    with open(sys.argv[1], encoding="utf-8", errors="replace") as handle:
        print(report(handle.readlines()))
    return 0


if __name__ == "__main__":
    sys.exit(main())
