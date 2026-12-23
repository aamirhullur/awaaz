"""The full Cohere model, compressed, on the clips: gguf.py <out.jsonl> <model.gguf> <backend> <shard> <shards> <seconds> <clips folder>..."""
import json, resource, sys, time
from pathlib import Path
import soundfile as sf
import transcribe_cpp

out, name, backend, shard, shards, limit = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4]), int(sys.argv[5]), float(sys.argv[6])
clips = [(d, json.loads(l)) for d in map(Path, sys.argv[7:]) for l in (d / "manifest.jsonl").open()]
clips = [c for c in clips if not c[1]["set"].endswith("-tight")][shard::shards]
cpu = lambda: sum(resource.getrusage(resource.RUSAGE_SELF)[:2])
t = time.time()
model = transcribe_cpp.Model(name, backend=backend)
print("device", model.device, "loaded in", round(time.time() - t, 2), "s", file=sys.stderr)
began = time.time()
with model.session(n_threads=4) as session, open(out, "w") as f:
    for d, m in clips:
        x, rate = sf.read(d / m["file"], dtype="float32")
        assert rate == 16000 and x.ndim == 1
        t, c = time.time(), cpu()
        r = session.run(x, language="en", transcript_style="verbatim", timestamps="none")
        f.write(json.dumps({"from": d.name, "file": m["file"], "seconds": m["seconds"], "text": r.text,
                            "ms": round((time.time() - t) * 1000), "cpu_ms": round((cpu() - c) * 1000)}) + "\n"); f.flush()
        if time.time() - began > limit: break
print("peak", resource.getrusage(resource.RUSAGE_SELF).ru_maxrss, file=sys.stderr)
