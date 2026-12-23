"""Sentences people really said, all public, and dictionaries and screens to run them past."""
import io, json, random, sys, urllib.request, zipfile
from pathlib import Path
import pyarrow.parquet as pq
from huggingface_hub import HfApi, hf_hub_download

out = Path(sys.argv[1])
random.seed(5)
api = HfApi()

def texts(repo, prefix, column):
    found = []
    for name in sorted(api.list_repo_files(repo, repo_type="dataset")):
        if name.startswith(prefix) and "test" in name and name.endswith(".parquet") and "train" not in name:
            table = pq.read_table(hf_hub_download(repo, name, repo_type="dataset"), columns=[column])
            found += table[column].to_pylist()
    return [t.strip() for t in dict.fromkeys(found) if t and t.strip()]

ASKS = {"what", "how", "when", "where", "who", "why", "is", "are", "can", "do", "does"}

def sentence(t):
    t = " ".join("I" + w[1:] if w == "i" or w.startswith("i'") else w for w in t.lower().split())
    return t[0].upper() + t[1:] + ("?" if t.split()[0].lower() in ASKS else ".")

rows = []
for name, found, most in [("slurp", texts("marcel-gohsen/slurp", "", "transcript"), 3500),
                          ("ami", texts("edinburghcstr/ami", "ihm/", "text"), 3000),
                          ("libri", texts("openslr/librispeech_asr", "all/", "text"), 1500)]:
    found = [t for t in found if 2 <= len(t.split()) <= 25]
    random.shuffle(found)
    rows += [{"set": name, "text": sentence(t)} for t in found[:most]]
    print(name, len(found), flush=True)
man = {m["file"]: m for m in map(json.loads, Path("clips/manifest.jsonl").open())}
for f in sorted(Path("heard").rglob("heard-*.jsonl")):
    for line in f.open():
        if line.startswith("{"):
            r = json.loads(line)
            t = r["ways"]["zeros3"]["text"].strip()
            if t:
                rows.append({"set": "heard", "text": t, "said": man[Path(r["file"]).name]["text"]})

icons = json.load(urllib.request.urlopen("https://cdn.jsdelivr.net/npm/simple-icons@13.21.0/_data/simple-icons.json"))["icons"]
brands = random.sample([i["title"] for i in icons if 3 <= len(i["title"]) and i["title"].isascii()], 200)
names = zipfile.ZipFile(io.BytesIO(urllib.request.urlopen(
    "https://raw.githubusercontent.com/nltk/nltk_data/gh-pages/packages/corpora/names.zip").read()))
people = random.sample([l.strip() for f in ("names/male.txt", "names/female.txt")
                        for l in names.read(f).decode().splitlines() if l.strip() and l[0] != "#"], 100)
screens = {}
for i, name in enumerate(["0003-audio.md", "0009-fix-learning.md", "0014-build.md", "0017-meetings.md"]):
    t = (Path("docs/adr") / name).read_text()
    screens[f"screen{i}"] = t[len(t) // 3:][:6000]
out.write_text(json.dumps({"rows": rows, "dictionaries": {"none": [], "tools": brands, "all": brands + people}, "screens": screens}))
print(len(rows), "texts", len(brands), "brands", len(people), "people")
