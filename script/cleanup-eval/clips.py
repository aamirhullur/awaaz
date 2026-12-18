#!/usr/bin/env python3
"""Clips of public speech for the cleanup eval: which rows, and their audio.

    clips.py manifest --out script/cleanup-eval/manifest.jsonl [--cache DIR]
    clips.py fetch --manifest script/cleanup-eval/manifest.jsonl --out DIR
    clips.py pace --heard heard.jsonl --seconds N
    clips.py merge --manifest script/cleanup-eval/manifest.jsonl --clips DIR --out heard.jsonl SHARD.jsonl...
    clips.py collect --clips DIR --heard heard.jsonl --out DIR

`manifest` reads only the text columns of pinned dataset files and picks the clips: about half with a
marked disfluency and half without, spread over speakers, accents, calls and voices. `fetch` reads the
audio of those rows and writes one 16 kHz mono WAV per clip plus clips.jsonl. `collect` joins the
recognizer's `--transcribe-list` lines to the clips and writes one JSON per clip, and fails unless every
clip's text came from a whole-take pass. `pace` prints a shard's speed and `merge` joins the shards' lines
in manifest order. Needs pyarrow, fsspec,
aiohttp, numpy, soundfile and soxr (see the cleanup-eval workflow).
"""

import argparse
import csv
import hashlib
import io
import json
import re
import sys
import urllib.request
from collections import Counter, defaultdict
from pathlib import Path

SALT = "awaaz-cleanup-many-speakers-v1"
RATE = 16000
GAP_SILENCE = 0.3

SOURCES = {
    "edacc": {
        "dataset": "edinburghcstr/edacc", "revision": "d9ae7bd344f0562b766ec93ee5ce8f2f9568ce66",
        "files": r"data/(test|validation)-.*\.parquet", "license": "CC BY-SA 4.0 (card: public domain, CC BY-SA)",
    },
    "ami": {
        "dataset": "edinburghcstr/ami", "revision": "46f28f2503e2ec48f8867a84eef356c70476beab",
        "files": r"ihm/(test|validation)-.*\.parquet", "license": "CC BY 4.0",
    },
    "earnings22": {
        "dataset": "distil-whisper/earnings22", "revision": "0a034f9ed86d33a3859d9025d3e621cf243773ab",
        "files": r"chunked/test-.*\.parquet", "license": "CC BY-SA 4.0",
    },
    "dictation": {
        "dataset": "ductai199x/dictation-speech", "revision": "692f01ad28a5d6f26bde093b6d717e89cfae0067",
        "files": r"data/kokoro(-restate)?/test-.*\.parquet", "license": "CC BY-SA 4.0",
    },
}
EARNINGS_META = ("https://raw.githubusercontent.com/revdotcom/speech-datasets/"
                 "c05ab6fd8b4b627d123c922a22a39e993dd37635/earnings22/metadata.csv")

FILLERS = {"um", "uh", "er", "erm", "ah", "uhm", "umm", "uhh"}
MEANT_REPEATS = {"very", "really", "much", "more", "had", "bye", "ha", "far", "long", "again", "many",
                 "way", "too", "over", "round", "around", "on", "knock", "tick", "hear", "well", "yeah",
                 "no", "yes", "okay", "ok", "right", "mm", "hmm", "so", "that"}
CUES = re.compile(r"(^| )(i mean|sorry|wait|actually|no|scratch that|or rather|let me rephrase|make that)( |$)")
TAG = re.compile(r"<[^>]*>|\[[^\]]*\]|IGNORE_TIME_SEGMENT_IN_SCORING")
ACCENT_GROUPS = {
    "US": ["Mainstream US English"],
    "UK and Ireland": ["Southern British English", "Irish English", "Scottish English"],
    "African": ["Nigerian English", "Kenyan English", "Ghanain English", "South African English"],
    "Caribbean": ["Jamaican English"],
    "South Asian": ["Indian English"],
    "East and Southeast Asian": ["Chinese", "Vietnamese", "Japanese", "Indonesian English", "Indonesian"],
    "European": ["Spanish", "Italian", "Eastern European", "Lithuanian", "Catalan", "European", "Romanian",
                 "Bulgarian", "French", "Dutch", "German"],
    "Latin American": ["Latin American", "Brazilian", "Latin"],
    "Middle Eastern": ["Egyptian", "Israeli"],
}
GROUP_OF = {a: g for g, accents in ACCENT_GROUPS.items() for a in accents}
TARGETS = {"edacc": 300, "ami": 150, "earnings22": 150}
DICTATION = [("correction", "cue", 120), ("correction", "none", 40), ("restate", "cue", 45),
             ("command", "", 45), ("disfluent", "", 100), ("natural", "", 50)]


def h(*parts):
    return hashlib.sha256((SALT + "|" + "|".join(map(str, parts))).encode()).hexdigest()


def words(text):
    return re.sub(r"[^a-z0-9' -]+", " ", text.lower().replace("-", " - ")).split()


def kind(text):
    """disfluent, clean, or None when the text holds tags or noise this eval cannot score."""
    if TAG.search(text):
        return None
    w = [x for x in words(text) if x != "-"]
    if not w:
        return None
    if any(x in FILLERS for x in w) or text.rstrip().endswith("-") or re.search(r"\w- ", text):
        return "disfluent"
    for n in (1, 2, 3):
        for i in range(len(w) - 2 * n + 1):
            if w[i:i + n] == w[i + n:i + 2 * n] and not (n == 1 and w[i] in MEANT_REPEATS):
                return "disfluent"
    if CUES.search(" ".join(w[1:])):
        return "disfluent"
    return "clean"


def hf_url(source, path):
    s = SOURCES[source]
    return f"https://huggingface.co/datasets/{s['dataset']}/resolve/{s['revision']}/{path}"


def hf_files(source):
    s = SOURCES[source]
    url = f"https://huggingface.co/api/datasets/{s['dataset']}/tree/{s['revision']}?recursive=true"
    tree = json.load(urllib.request.urlopen(url))
    return sorted(x["path"] for x in tree if x["type"] == "file" and re.fullmatch(s["files"], x["path"]))


def open_parquet(url):
    import fsspec
    import pyarrow.parquet as pq
    handle = fsspec.filesystem("https").open(url, block_size=1 << 20)
    return pq.ParquetFile(handle), handle


def text_rows(source, cache):
    rows = []
    for path in hf_files(source):
        cached = cache / source / (path.replace("/", "_") + ".jsonl") if cache else None
        if cached and cached.exists():
            part = [json.loads(line) for line in cached.read_text().splitlines()]
        else:
            pf, handle = open_parquet(hf_url(source, path))
            part = pf.read(columns=[c for c in pf.schema_arrow.names if c != "audio"]).to_pylist()
            handle.close()
            for i, r in enumerate(part):
                r["_file"], r["_row"] = path, i
            if cached:
                cached.parent.mkdir(parents=True, exist_ok=True)
                cached.write_text("".join(json.dumps(r) + "\n" for r in part))
        rows += part
        print(f"{source} {path}: {len(part)} rows", file=sys.stderr)
    return rows


def balanced(items, n, key_group, key_speaker, per_speaker):
    """Takes n items, half disfluent and half clean where it can, round robin over groups and speakers."""
    chosen, taken = [], Counter()
    for want_kind, share in (("disfluent", n - n // 2), ("clean", n // 2)):
        pool = defaultdict(lambda: defaultdict(list))
        for it in sorted((x for x in items if x["kind"] == want_kind), key=lambda x: x["_h"]):
            pool[key_group(it)][key_speaker(it)].append(it)
        picked = []
        while len(picked) < share:
            moved = False
            for g in sorted(pool):
                speakers = pool[g]
                for sp in sorted(speakers, key=lambda s: (taken[s], h(s))):
                    if speakers[sp] and taken[sp] < per_speaker:
                        picked.append(speakers[sp].pop(0))
                        taken[sp] += 1
                        moved = True
                        break
                if len(picked) >= share:
                    break
            if not moved:
                break
        chosen += picked
    return chosen


def edacc(cache):
    items = []
    for r in text_rows("edacc", cache):
        n = len(r["text"].split())
        k = kind(r["text"])
        if not k or not 20 <= n <= 65 or r["accent"] not in GROUP_OF:
            continue
        split = "test" if r["_file"].startswith("data/test") else "validation"
        items.append({"id": f"edacc-{split}-{r['_file'][len('data/' + split) + 1:][:5]}-{r['_row']}",
                      "subset": "edacc", "file": r["_file"], "rows": [r["_row"]],
                      "speaker": r["speaker"], "accent": r["accent"], "group": GROUP_OF[r["accent"]],
                      "l1": r["l1"], "kind": k, "est_s": round(n / 2.6, 1), "_h": h("edacc", r["_file"], r["_row"])})
    return balanced(items, TARGETS["edacc"], lambda x: x["group"], lambda x: x["speaker"], 5)


def runs(rows, key, start, end, text, gap, path_of=lambda r: r["_file"]):
    """Joins one speaker's consecutive utterances into clips of 8 to 25 seconds."""
    by = defaultdict(list)
    for r in rows:
        by[key(r)].append(r)
    out = []
    for k, rs in by.items():
        rs.sort(key=start)
        cur = []
        for r in rs + [None]:
            if r is not None and cur and start(r) - end(cur[-1]) <= gap and end(r) - start(cur[0]) <= 25 \
                    and not TAG.search(text(r)):
                cur.append(r)
                continue
            if cur and end(cur[-1]) - start(cur[0]) >= 8:
                out.append((k, cur))
            cur = [r] if r is not None and not TAG.search(text(r)) else []
            if cur and end(cur[0]) - start(cur[0]) > 25:
                cur = []
    return out


def ami(cache):
    rows = text_rows("ami", cache)
    items = []
    for (meeting, speaker), rs in runs(rows, lambda r: (r["meeting_id"], r["speaker_id"]),
                                       lambda r: r["begin_time"], lambda r: r["end_time"],
                                       lambda r: r["text"], 2.0):
        text = " ".join(r["text"] for r in rs)
        k = kind(text)
        if not k or len(text.split()) < 15:
            continue
        first = rs[0]
        items.append({"id": f"ami-{meeting}-{speaker}-{int(first['begin_time'] * 100):07d}", "subset": "ami",
                      "parts": [[r["_file"], r["_row"]] for r in rs],
                      "segments": [[round(r["begin_time"], 2), round(r["end_time"], 2)] for r in rs],
                      "speaker": speaker, "meeting": meeting, "group": "AMI", "kind": k,
                      "est_s": round(rs[-1]["end_time"] - first["begin_time"], 1),
                      "_h": h("ami", meeting, speaker, first["begin_time"])})
    return balanced(items, TARGETS["ami"], lambda x: x["speaker"], lambda x: x["meeting"], 5)


def earnings(cache):
    meta = {r["File ID"]: r for r in csv.DictReader(io.StringIO(
        urllib.request.urlopen(EARNINGS_META).read().decode()))}
    rows = text_rows("earnings22", cache)
    items = []
    for call, rs in runs(rows, lambda r: r["file_id"], lambda r: r["start_ts"], lambda r: r["end_ts"],
                         lambda r: r["transcription"], 1.5):
        text = " ".join(r["transcription"] for r in rs)
        k = kind(text)
        if not k or len(text.split()) < 15 or call not in meta:
            continue
        first = rs[0]
        items.append({"id": f"e22-{call}-{int(first['start_ts'] * 100):07d}", "subset": "earnings22",
                      "parts": [[r["_file"], r["_row"]] for r in rs],
                      "segments": [[round(r["start_ts"], 2), round(r["end_ts"], 2)] for r in rs],
                      "call": call, "group": meta[call]["Language Family + Area Based"],
                      "country": meta[call]["Country by Ticker"], "kind": k,
                      "est_s": round(rs[-1]["end_ts"] - first["start_ts"], 1), "_h": h("e22", call, first["start_ts"])})
    calls_by_region = defaultdict(list)
    for call in sorted({x["call"] for x in items}, key=lambda c: h("call", c)):
        calls_by_region[meta[call]["Language Family + Area Based"]].append(call)
    chosen_calls = []
    while len(chosen_calls) < 25 and any(calls_by_region.values()):
        for region in sorted(calls_by_region):
            if calls_by_region[region] and len(chosen_calls) < 25:
                chosen_calls.append(calls_by_region[region].pop(0))
    items = [x for x in items if x["call"] in chosen_calls]
    return balanced(items, TARGETS["earnings22"], lambda x: x["group"], lambda x: x["call"], 6)


def dictation(cache):
    seen, items = set(), []
    for r in text_rows("dictation", cache):
        if r["rendition_id"] in seen:
            continue
        seen.add(r["rendition_id"])
        notes = dict(a.split("=", 1) for a in r["annotations"] if "=" in a)
        cue = "" if r["category"] not in ("correction", "restate") else (
            "none" if notes.get("cue", "none") == "none" else "cue")
        items.append({"id": "dict-" + r["id"].replace("/", "-"), "subset": "dictation", "file": r["_file"],
                      "rows": [r["_row"]], "category": r["category"], "cue": cue, "voice": r["tts_voice"],
                      "group": r["tts_voice"], "kind": "clean" if r["category"] == "natural" else "disfluent",
                      "est_s": round(r["duration_s"], 2), "row_license": r["license"],
                      "_h": h("dict", r["id"])})
    chosen = []
    for category, cue, n in DICTATION:
        pool = defaultdict(list)
        for it in sorted(items, key=lambda x: x["_h"]):
            if it["category"] == category and it["cue"] == cue:
                pool[it["voice"]].append(it)
        picked = []
        while len(picked) < n and any(pool.values()):
            for v in sorted(pool):
                if pool[v] and len(picked) < n:
                    picked.append(pool[v].pop(0))
        chosen += picked
    return chosen


# ADR 0013 D448
def manifest(args):
    clips = []
    for name, pick in (("edacc", edacc), ("ami", ami), ("earnings22", earnings), ("dictation", dictation)):
        got = pick(args.cache)
        for c in got:
            c.pop("_h", None)
            s = SOURCES[c["subset"]]
            c["dataset"], c["revision"] = s["dataset"], s["revision"]
        print(f"{name}: {len(got)} clips, {dict(Counter(c['kind'] for c in got))}", file=sys.stderr)
        clips += got
    args.out.write_text("".join(json.dumps(c, sort_keys=True) + "\n" for c in clips))


# ADR 0013 D448
def fetch(args):
    import numpy as np
    import soundfile as sf
    import soxr
    clips = [json.loads(line) for line in args.manifest.read_text().splitlines() if line.strip()]
    args.out.mkdir(parents=True, exist_ok=True)
    wanted = defaultdict(set)
    for c in clips:
        for path, row in c.get("parts") or [[c["file"], r] for r in c["rows"]]:
            wanted[(c["subset"], path)].add(row)
    rows = {}
    for (subset, path), want in sorted(wanted.items()):
        pf, handle = open_parquet(hf_url(subset, path))
        names = pf.schema_arrow.names
        start = 0
        for g in range(pf.metadata.num_row_groups):
            n = pf.metadata.row_group(g).num_rows
            if any(start <= r < start + n for r in want):
                table = pf.read_row_group(g, columns=names).to_pylist()
                for r in want:
                    if start <= r < start + n:
                        rows[(subset, path, r)] = table[r - start]
            start += n
        handle.close()
        print(f"{subset} {path}: {len(want)} rows", file=sys.stderr)

    def audio(row):
        a = row["audio"]
        data, rate = sf.read(io.BytesIO(a["bytes"]), dtype="float32", always_2d=True)
        data = data.mean(axis=1)
        return soxr.resample(data, rate, RATE) if rate != RATE else data

    index = []
    for c in clips:
        parts = c.get("parts") or [[c["file"], r] for r in c["rows"]]
        pieces, texts = [], []
        for k, (path, r) in enumerate(parts):
            row = rows[(c["subset"], path, r)]
            if k:
                pieces.append(np.zeros(int(GAP_SILENCE * RATE), dtype="float32"))
            pieces.append(audio(row))
            texts.append(row.get("text") or row.get("transcription") or row.get("transcript") or "")
        wave = np.concatenate(pieces)
        wav = args.out / f"{c['id']}.wav"
        sf.write(wav, wave, RATE, subtype="PCM_16")
        extra = {}
        if c["subset"] == "dictation":
            row = rows[(c["subset"], parts[0][0], parts[0][1])]
            extra = {k: row[k] for k in ("final_text", "annotations", "source", "source_url")}
        index.append({"id": c["id"], "wav": wav.name, "seconds": round(len(wave) / RATE, 2),
                      "reference": " ".join(t.strip() for t in texts), **extra})
    (args.out / "clips.jsonl").write_text("".join(json.dumps(x) + "\n" for x in index))
    print(f"{len(index)} clips, {sum(x['seconds'] for x in index) / 3600:.2f} h", file=sys.stderr)


# ADR 0013 D453
WHOLE_TAKE = {"whole take", "head start", "quiet"}


# ADR 0013 D453
def heard_lines(path):
    """The JSON lines of a `--transcribe-list` output, skipping a last line a stopped run cut short."""
    for line in path.read_text().splitlines():
        try:
            yield line, json.loads(line)
        except ValueError:
            continue


# ADR 0013 D453
def pace(args):
    rows = [heard for _, heard in heard_lines(args.heard)]
    audio = sum(r.get("take_s", 0) for r in rows)
    minutes = args.seconds / 60
    print(f"{len(rows)} clips, {audio / 60:.1f} min of audio in {minutes:.1f} min: "
          f"{len(rows) / minutes if minutes else 0:.2f} clips per minute, "
          f"real-time factor {args.seconds / audio if audio else 0:.2f}")


# ADR 0013 D453
def merge(args):
    order = {json.loads(line)["id"]: i for i, line in enumerate(args.manifest.read_text().splitlines()) if line.strip()}
    ids = {json.loads(line)["wav"]: json.loads(line)["id"] for line in (args.clips / "clips.jsonl").read_text().splitlines()}
    lines = {}
    for path in args.shards:
        for line, heard in heard_lines(path):
            clip = ids.get(Path(heard.get("file", "")).name)
            if clip is None:
                sys.exit(f"merge: {path} has a line for no known clip: {heard.get('file')}")
            if clip in lines:
                sys.exit(f"merge: {clip} was heard twice")
            lines[clip] = line
    args.out.write_text("".join(lines[c] + "\n" for c in sorted(lines, key=order.__getitem__)))
    print(f"merge: {len(lines)} of {len(ids)} clips from {len(args.shards)} shards", file=sys.stderr)


# ADR 0013 D451
def collect(args):
    clips = {json.loads(line)["wav"]: json.loads(line) for line in (args.clips / "clips.jsonl").read_text().splitlines()}
    manifest = {json.loads(line)["id"]: json.loads(line) for line in args.manifest.read_text().splitlines() if line.strip()}
    args.out.mkdir(parents=True, exist_ok=True)
    done = 0
    passes = Counter()
    not_whole = []
    for _, heard in heard_lines(args.heard):
        clip = clips.get(Path(heard.get("file", "")).name)
        if not clip:
            continue
        if "text" not in heard:
            continue
        text = heard.pop("text")
        # ADR 0013 D453
        passes[heard.get("pass", "none")] += 1
        if heard.get("pass") not in WHOLE_TAKE:
            not_whole.append(clip["id"])
        row = {"id": clip["id"], "text": text, "heard": {k: v for k, v in heard.items() if k != "file"},
               "reference": clip["reference"], "seconds": clip["seconds"],
               "clip": manifest[clip["id"]]}
        for k in ("final_text", "annotations", "source", "source_url"):
            if k in clip:
                row[k] = clip[k]
        (args.out / f"{clip['id']}.json").write_text(json.dumps(row, sort_keys=True) + "\n")
        done += 1
    print(f"{done} of {len(clips)} clips collected, pasted by pass: "
          + ", ".join(f"{k} {v}" for k, v in sorted(passes.items())), file=sys.stderr)
    if done != len(clips):
        sys.exit(f"{len(clips) - done} clips have no transcript")
    if not_whole:
        sys.exit(f"{len(not_whole)} clips pasted text that no whole-take pass heard, such as "
                 + ", ".join(sorted(not_whole)[:5]))


# ADR 0013 D452
def join_listen(args):
    """Joins the shards' listen folders into one, clips in manifest order and rows numbered from 0 again."""
    order = {json.loads(line)["id"]: i for i, line in enumerate(args.manifest.read_text().splitlines()) if line.strip()}
    by_clip = {}
    dimension = frame_seconds = None
    for folder in args.shards:
        meta = json.loads((folder / "meta.json").read_text())
        if not meta["words"]:
            continue
        if dimension is not None and (meta["dimension"], meta["frame_seconds"]) != (dimension, frame_seconds):
            sys.exit(f"join-listen: {folder} has {meta['dimension']} dims, others {dimension}")
        dimension, frame_seconds = meta["dimension"], meta["frame_seconds"]
        size = 2 * dimension * 2
        vectors = (folder / "vectors.f16").read_bytes()
        mine = {}
        for line in (folder / "words.jsonl").read_text().splitlines():
            if not line:
                continue
            word = json.loads(line)
            mine.setdefault(word["clip"], []).append((word, vectors[word["row"] * size:(word["row"] + 1) * size]))
        for clip, words in mine.items():
            if clip in by_clip:
                sys.exit(f"join-listen: {clip} has features in more than one shard")
            by_clip[clip] = words
    args.out.mkdir(parents=True, exist_ok=True)
    row = 0
    windows = 0
    with (args.out / "words.jsonl").open("w") as words_file, (args.out / "vectors.f16").open("wb") as vectors_file:
        for clip in sorted(by_clip, key=lambda c: order.get(c, len(order))):
            windows += len({w["window"] for w, _ in by_clip[clip]})
            for word, vector in by_clip[clip]:
                word["row"] = row
                words_file.write(json.dumps(word, sort_keys=True) + "\n")
                vectors_file.write(vector)
                row += 1
    meta = {"dimension": dimension or 0, "frame_seconds": frame_seconds or 0, "words": row, "clips": len(by_clip),
            "windows": windows, "row": "encoder mean over the word, then over its gap, float16 little-endian"}
    (args.out / "meta.json").write_text(json.dumps(meta, indent=2, sort_keys=True))
    print(f"join-listen: {row} words in {len(by_clip)} clips from {len(args.shards)} shards", file=sys.stderr)


def listen(args):
    """Checks the listen probe's files (ADR 0013 D452) agree with each other and name only known clips."""
    ids = {json.loads(line)["id"] for line in (args.clips / "clips.jsonl").read_text().splitlines()}
    meta = json.loads((args.listen / "meta.json").read_text())
    rows = [json.loads(line) for line in (args.listen / "words.jsonl").read_text().splitlines() if line]
    size = (args.listen / "vectors.f16").stat().st_size
    problems = []
    if not rows:
        problems.append("no words")
    if meta["words"] != len(rows):
        problems.append(f"meta.json counts {meta['words']} words, words.jsonl holds {len(rows)}")
    if [r["row"] for r in rows] != list(range(len(rows))):
        problems.append("words.jsonl rows do not count up from 0")
    if size != len(rows) * 2 * meta["dimension"] * 2:
        problems.append(f"vectors.f16 is {size} bytes, not {len(rows)} words of 2 x {meta['dimension']} float16")
    clips = {r["clip"] for r in rows}
    if clips - ids:
        problems.append(f"{len(clips - ids)} clips are not in clips.jsonl, such as {sorted(clips - ids)[0]}")
    if args.heard:
        # ADR 0013 D452
        # Features come from the pass whose text was pasted, and from no other.
        wav_ids = {json.loads(line)["wav"]: json.loads(line)["id"]
                   for line in (args.clips / "clips.jsonl").read_text().splitlines()}
        pasted = {}
        for _, heard in heard_lines(args.heard):
            clip = wav_ids.get(Path(heard.get("file", "")).name)
            if clip:
                pasted[clip] = heard.get("pass") in {"whole take", "head start"} and bool(heard.get("text", "").strip())
        stray = sorted(c for c in clips if not pasted.get(c))
        missing = sorted(c for c, whole in pasted.items() if whole and c not in clips)
        if stray:
            problems.append(f"{len(stray)} clips have features but pasted no whole-take text, such as {stray[0]}")
        if missing:
            problems.append(f"{len(missing)} clips pasted whole-take text but have no features, such as {missing[0]}")
    print(f"listen: {len(rows)} words in {len(clips)} of {len(ids)} clips, {meta['dimension']} dims, "
          f"{size / 1e6:.1f} MB of vectors", file=sys.stderr)
    if problems:
        sys.exit("listen: " + "; ".join(problems))


def main():
    p = argparse.ArgumentParser()
    sub = p.add_subparsers(dest="command", required=True)
    m = sub.add_parser("manifest")
    m.add_argument("--out", type=Path, required=True)
    m.add_argument("--cache", type=Path)
    f = sub.add_parser("fetch")
    f.add_argument("--manifest", type=Path, required=True)
    f.add_argument("--out", type=Path, required=True)
    pc = sub.add_parser("pace")
    pc.add_argument("--heard", type=Path, required=True)
    pc.add_argument("--seconds", type=float, required=True)
    mg = sub.add_parser("merge")
    mg.add_argument("--manifest", type=Path, required=True)
    mg.add_argument("--clips", type=Path, required=True)
    mg.add_argument("--out", type=Path, required=True)
    mg.add_argument("shards", type=Path, nargs="+")
    c = sub.add_parser("collect")
    c.add_argument("--manifest", type=Path, required=True)
    c.add_argument("--clips", type=Path, required=True)
    c.add_argument("--heard", type=Path, required=True)
    c.add_argument("--out", type=Path, required=True)
    s = sub.add_parser("listen")
    s.add_argument("--clips", type=Path, required=True)
    s.add_argument("--listen", type=Path, required=True)
    s.add_argument("--heard", type=Path)
    jl = sub.add_parser("join-listen")
    jl.add_argument("--manifest", type=Path, required=True)
    jl.add_argument("--out", type=Path, required=True)
    jl.add_argument("shards", type=Path, nargs="+")
    args = p.parse_args()
    {"manifest": manifest, "fetch": fetch, "pace": pace, "merge": merge, "collect": collect,
     "listen": listen, "join-listen": join_listen}[args.command](args)


if __name__ == "__main__":
    main()
