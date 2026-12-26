import pathlib
import re
import sys

root = pathlib.Path(sys.argv[1])
keep = re.compile(
    r"^-(O\w*|whole-module-optimization|enable-testing|enable-batch-mode|assert-config|"
    r"enforce-exclusivity.*|enable-cmo.*|cross-module-optimization|D.*|sanitize.*|"
    r"enable-default-cmo|lto.*|package-cmo)$"
)
seen = {}
for path in sorted(root.rglob("*.yaml")):
    for line in path.read_text(errors="replace").splitlines():
        words = re.findall(r'"((?:[^"\\]|\\.)*)"', line)
        if "-module-name" not in words:
            continue
        name = words[words.index("-module-name") + 1]
        seen.setdefault(name, set()).update(word for word in words if keep.match(word))
for name, flags in sorted(seen.items()):
    print(name, " ".join(sorted(flags)))
print(len(seen), "modules")
for path in list(root.rglob("*.yaml"))[:4] + list(root.rglob("*.xcbuilddata"))[:4]:
    print(path)
