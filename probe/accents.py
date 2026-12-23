"""Short everyday speech from people with many accents (EdAcc test), cut to the lengths people dictate."""
import collections, io, json, random, sys
from pathlib import Path
import pyarrow.parquet as pq, soundfile as sf, soxr
from huggingface_hub import HfApi, hf_hub_download

out = Path(sys.argv[1]); out.mkdir(parents=True, exist_ok=True)
random.seed(23)
repo = "edinburghcstr/edacc"
found = []
for name in sorted(f for f in HfApi().list_repo_files(repo, repo_type="dataset") if "test-" in f):
    parquet = pq.ParquetFile(hf_hub_download(repo, name, repo_type="dataset"))
    for group in range(parquet.num_row_groups):
        for row in parquet.read_row_group(group).to_pylist():
            text = row["text"] or ""
            if any(c in text for c in "<>[]()_") or "IGNORE" in text or not row["audio"]["bytes"]:
                continue
            info = sf.info(io.BytesIO(row["audio"]["bytes"])); s = info.frames / info.samplerate
            words = len(text.split())
            kind = "accent" if 0.8 <= s <= 3.2 and words >= 3 else "accent-mid" if 4 <= s <= 12 and words >= 6 else None
            if kind:
                found.append((kind, row["speaker"], row["accent"], text, row["audio"]["bytes"]))
random.shuffle(found)
kept, per = [], collections.Counter()
for kind, count, most in (("accent", 450, 12), ("accent-mid", 150, 5)):
    n = 0
    for item in found:
        if item[0] == kind and per[kind, item[1]] < most and n < count:
            per[kind, item[1]] += 1; n += 1; kept.append(item)
manifest = []
for i, (kind, speaker, accent, text, data) in enumerate(kept):
    x, rate = sf.read(io.BytesIO(data), dtype="float32", always_2d=True); x = x.mean(1)
    if rate != 16000: x = soxr.resample(x, rate, 16000)
    file = f"{i:05d}-{kind}.wav"; sf.write(out / file, x, 16000, subtype="PCM_16")
    manifest.append({"file": file, "set": kind, "key": speaker, "accent": accent, "text": text, "seconds": len(x) / 16000})
(out / "manifest.jsonl").write_text("".join(json.dumps(m) + "\n" for m in manifest))
print(len(found), "candidates", collections.Counter(m["set"] for m in manifest), len({m["key"] for m in manifest}), "speakers", collections.Counter(m["accent"] for m in manifest).most_common(30))
