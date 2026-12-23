"""Short public recordings for the short-take probe: SLURP, AMI headsets, LibriSpeech."""
import io, json, random, sys
from pathlib import Path
import numpy as np, pyarrow.parquet as pq, soundfile as sf, soxr
from huggingface_hub import HfApi, hf_hub_download

out = Path(sys.argv[1]); out.mkdir(parents=True, exist_ok=True)
random.seed(11)
api = HfApi()

def shards(repo, prefix, needle):
    return [f for f in sorted(api.list_repo_files(repo, repo_type="dataset"))
            if f.startswith(prefix) and needle in f and f.endswith(".parquet")]

def rows(repo, files, text, key, most):
    for name in files[:most]:
        path = hf_hub_download(repo, name, repo_type="dataset")
        parquet = pq.ParquetFile(path)
        for group in range(parquet.num_row_groups):
            for row in parquet.read_row_group(group, columns=["audio", text, key]).to_pylist():
                yield row[key], row[text], row["audio"]["bytes"], row["audio"].get("path") or ""

def pick(source, name, low, high, words, count, unique=False):
    found = []
    for key, text, data, path in source:
        if not data or len((text or "").split()) < words:
            continue
        info = sf.info(io.BytesIO(data))
        if low <= info.frames / info.samplerate <= high:
            found.append((str(key), text, data, path))
    random.shuffle(found)
    kept, seen = [], set()
    for item in found:
        if unique and item[0] in seen:
            continue
        seen.add(item[0]); kept.append(item)
        if len(kept) == count:
            break
    print(name, "candidates", len(found), "kept", len(kept), flush=True)
    return [(name, *item) for item in kept]

def level(x):
    n = len(x) // 320
    f = x[:n * 320].reshape(n, 320)
    return 10 * np.log10((f ** 2).mean(1) + 1e-12)

def tight(x):
    db = level(x)
    floor, peak = np.percentile(db, 10), db.max()
    loud = np.flatnonzero(db > max(peak - 35, floor + 8))
    if not len(loud):
        return x
    return x[max(0, loud[0] * 320 - 4800): min(len(x), (loud[-1] + 1) * 320 + 640)]

slurp = "marcel-gohsen/slurp"
ami = "edinburghcstr/ami"
libri = "openslr/librispeech_asr"
slurp_files = [f for f in shards(slurp, "", "test") if "train" not in f]
ami_files = shards(ami, "ihm/", "test")
libri_files = shards(libri, "all/", "test.other") + shards(libri, "all/", "test.clean")
print(slurp_files, ami_files, libri_files, flush=True)
clips = pick(rows(slurp, slurp_files, "transcript", "id", 9), "slurp", 0.8, 3.2, 2, 350, True)
clips += pick(rows(ami, ami_files, "text", "audio_id", 9), "ami", 0.8, 3.2, 3, 250)
clips += pick(rows(libri, libri_files, "text", "id", 9), "libri", 0.8, 3.2, 2, 150)
clips += pick(rows(slurp, slurp_files, "transcript", "id", 9), "slurp-mid", 4, 8, 4, 80, True)
clips += pick(rows(libri, libri_files, "text", "id", 9), "libri-mid", 4, 12, 4, 80)
manifest = []
def write(name, key, text, x, path):
    file = f"{len(manifest):05d}-{name}.wav"
    sf.write(out / file, x, 16000, subtype="PCM_16")
    manifest.append({"file": file, "set": name, "key": key, "text": text, "seconds": len(x) / 16000, "path": path})
for name, key, text, data, path in clips:
    x, rate = sf.read(io.BytesIO(data), dtype="float32", always_2d=True)
    x = x.mean(1)
    if rate != 16000:
        x = soxr.resample(x, rate, 16000)
    write(name, key, text, x, path)
    if not name.endswith("-mid"):
        write(name + "-tight", key, text, tight(x), path)
(out / "manifest.jsonl").write_text("".join(json.dumps(m) + "\n" for m in manifest))
print(len(manifest), "clips", round(sum(m["seconds"] for m in manifest)), "s")
