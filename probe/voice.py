# Three spoken lines at known times in one file, and where each one's sound begins and ends.
import array, json, os, subprocess, sys, wave
out, rate = sys.argv[1], 48000
LINES = ["This is the first sentence of the test.", "Purple kites are flying over the harbour tonight.", "Seven green bottles are standing on the kitchen shelf."]
if os.environ.get("AWAAZ_PROBE_MANY") == "6":
    LINES = ["The report has to be ready before lunch.", "What did I say about the garden?", "We keep the drawings in Onshape."]
if os.environ.get("NAMES"):
    LINES = ["Please ask Tobe to call me.", "I met Didi at the market.", "Tobe and Didi will be there."]
AT = [3.0, 11.0, 21.0]
track = array.array("h", [0]) * (rate * 28); spans = []
for i, (line, at) in enumerate(zip(LINES, AT)):
    f = f"{out}/line{i}.wav"
    subprocess.run(["say", "-o", f, f"--data-format=LEI16@{rate}", line], check=True)
    w = wave.open(f); s = array.array("h"); s.frombytes(w.readframes(w.getnframes()))
    loud = [k for k in range(0, len(s), 48) if abs(s[k]) > 300]
    s = s[loud[0]:loud[-1] + 480]; a = int(at * rate)
    track[a:a + len(s)] = s; spans.append([at, at + len(s) / rate])
w = wave.open(f"{out}/voice.wav", "wb"); both = array.array("h", [0]) * (2 * len(track)); both[0::2] = track; both[1::2] = track
w.setnchannels(2); w.setsampwidth(2); w.setframerate(rate); w.writeframes(both.tobytes()); w.close()
json.dump(spans, open(f"{out}/lines.json", "w")); print(spans)
