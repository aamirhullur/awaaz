"""Sounds with nobody speaking: noise.py <ESC-50 folder> <out folder>. Silence, hiss, and everyday sounds, three seconds each, at two levels."""
import csv, json, sys
from pathlib import Path
import numpy as np, soundfile as sf, soxr

src, out = Path(sys.argv[1]), Path(sys.argv[2])
out.mkdir(parents=True, exist_ok=True)
rng, rate, rows = np.random.default_rng(5), 16000, []
kinds = ["keyboard_typing", "mouse_click", "breathing", "coughing", "clock_tick", "footsteps", "door_wood_knock", "vacuum_cleaner",
         "rain", "wind", "dog", "laughing", "sneezing", "crying_baby", "car_horn", "engine"]


def put(kind, x):
    name = f"{len(rows):05}-{kind}.wav"
    sf.write(out / name, np.clip(x, -1, 1).astype(np.float32), rate, subtype="PCM_16")
    rows.append({"file": name, "set": kind, "key": name, "text": "", "seconds": len(x) / rate})


for s in (0.5, 1, 2, 3, 6):
    put("silence", np.zeros(int(s * rate)))
    for db in (-70, -60, -50, -40):
        put("hiss", rng.normal(0, 10 ** (db / 20), int(s * rate)))
by = {}
for r in csv.DictReader((src / "meta/esc50.csv").open()):
    by.setdefault(r["category"], []).append(r["filename"])
for kind in kinds:
    for name in sorted(by[kind])[::4]:
        x, old = sf.read(src / "audio" / name, dtype="float32")
        x = soxr.resample(x, old, rate)[: 3 * rate]
        if np.abs(x).max() < 1e-3:
            continue
        x = x / np.abs(x).max()
        put(kind, x * 0.3)
        put(kind + "-quiet", x * 0.03)
(out / "manifest.jsonl").write_text("".join(json.dumps(r) + "\n" for r in rows))
print(len(rows), "clips")
