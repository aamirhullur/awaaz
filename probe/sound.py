# sound.py <recording.f32> <rate> <start time> <out.txt> name=frequency ... -- label=time ...
# How loud each player was in what the headphones played, every 100 ms, with the presses marked.
import array, math, sys
path, rate, start, out = sys.argv[1], float(sys.argv[2]), float(sys.argv[3]), sys.argv[4]
rest = sys.argv[5:]; cut = rest.index("--")
tones = [(n, float(f)) for n, f in (a.split("=") for a in rest[:cut])]
marks = sorted((float(t) - start, l) for l, t in (a.split("=") for a in rest[cut + 1:]))
s = array.array("f"); s.frombytes(open(path, "rb").read())
step = int(rate / 10)
def level(block, f):
    k = 2 * math.cos(2 * math.pi * f / rate); a = b = 0.0
    for x in block: a, b = x + k * a - b, a
    p = a * a + b * b - k * a * b
    return 10 * math.log10(max(p, 1e-12) * 4 / len(block) ** 2 / 2 + 1e-12)
lines = ["seconds  " + "  ".join(f"{n:>8}" for n, _ in tones) + "   (dB; -120 is silence)"]
rows = []
for i in range(len(s) // step):
    t = i / 10
    for m, l in marks:
        if t <= m < t + .1: lines.append(f"  ---- {l} at {m:.2f} s")
    block = s[i * step:(i + 1) * step]
    v = [level(block, f) for _, f in tones]; rows.append((t, v))
    lines.append(f"{t:6.1f}   " + "  ".join(f"{x:8.1f}" for x in v))
open(out, "w").write("\n".join(lines) + "\n")
spans = [(marks[i], marks[i + 1] if i + 1 < len(marks) else (len(s) / rate, "end")) for i in range(len(marks))]
for (a, la), (b, lb) in spans:
    inside = [v for t, v in rows if t >= a + .5 and t + .1 <= b - .05]
    if inside: print(f"{la} to {lb}: " + ", ".join(f"{n} {sorted(x[j] for x in inside)[len(inside) // 2]:.0f} dB" for j, (n, _) in enumerate(tones)))
