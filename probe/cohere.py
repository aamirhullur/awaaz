"""Cohere Transcribe 2 on the short-take clips: cohere.py <clips> <out.jsonl> <model> <shard> <shards> [seconds]"""
import json, sys, time
from pathlib import Path
import soundfile as sf, torch
from transformers import AutoModelForSpeechSeq2Seq, AutoProcessor

clips, out, name, shard, shards = Path(sys.argv[1]), sys.argv[2], sys.argv[3], int(sys.argv[4]), int(sys.argv[5])
torch.set_num_threads(4)
processor = AutoProcessor.from_pretrained(name)
model = AutoModelForSpeechSeq2Seq.from_pretrained(name, dtype=torch.float32).eval()
man = [m for m in map(json.loads, (clips / "manifest.jsonl").open())][shard::shards]
man.sort(key=lambda m: m["set"].endswith("-tight"))
began = time.time()
with open(out, "w") as f:
    for m in man:
        x, rate = sf.read(clips / m["file"], dtype="float32")
        ways = {}
        for mode in ("verbatim", "clean"):
            t = time.time()
            inputs = processor.apply_transcription_request(x, language="en", transcript_mode=mode, sampling_rate=rate)
            inputs = inputs.to("cpu", dtype=torch.float32)
            with torch.inference_mode():
                o = model.generate(**inputs, max_new_tokens=128, output_scores=True, return_dict_in_generate=True)
            sure = [s.softmax(-1).max().item() for s in o.scores]
            text = processor.decode(o.sequences, skip_special_tokens=True)
            ways[mode] = {"text": text[0] if isinstance(text, list) else text, "least": min(sure or [0]),
                          "mean": sum(sure) / max(len(sure), 1), "ms": round((time.time() - t) * 1000)}
        f.write(json.dumps({"file": m["file"], "ways": ways}) + "\n"); f.flush()
        if time.time() - began > 5000: break
print(round(time.time() - began), "s", len(man), "clips")
