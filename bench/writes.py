"""Adds up an fs_usage trace: bytes written by process, thread and file, syncs, and when."""

import collections
import re
import sys

trace, name = sys.argv[1], sys.argv[2]
files, threads, syncs, when = (collections.Counter() for _ in range(4))
first = None
with open(trace, errors="replace") as lines:
    for line in lines:
        clock = re.match(r"(\d+):(\d+):([\d.]+)", line)
        end = re.search(r"\s\d+\.\d+\s+(?:W\s+)?(\S.*)\.(\d+)\s*$", line)
        if not clock or not end:
            continue
        process, thread = end[1], end[2]
        at = int(clock[1]) * 3600 + int(clock[2]) * 60 + float(clock[3])
        first = at if first is None else first
        size = re.search(r"B=0x([0-9a-f]+)", line)
        if not size:
            if "sync" in line.lower():
                syncs[process] += 1
            continue
        path = re.search(r"/dev/\S+\s+(/.*?)\s{2,}", line)
        where = re.sub(r"[0-9A-Fa-f-]{16,}", "ID", path[1]) if path else "(no path)"
        where = "/".join(where.split("/")[-5:])
        count = int(size[1], 16)
        files[process, where] += count
        threads[process, thread] += count
        when[process, int(at - first) // 10 * 10] += count
for (process, where), count in files.most_common(9):
    print(f"BENCH writes | {name} | {count // 1024} KB | {process} | {where}")
top = ", ".join(f"{p}.{t} {c // 1024} KB" for (p, t), c in threads.most_common(6))
print(f"BENCH threads | {name} | {top}")
print(f"BENCH syncs | {name} | " + ", ".join(f"{p} {c}" for p, c in syncs.most_common(5)))
timed = [(p, s, c >> 20) for (p, s), c in sorted(when.items(), key=lambda x: x[0][1]) if c >> 20]
print(f"BENCH when | {name} | " + ", ".join(f"{p} {s}s {c} MB" for p, s, c in timed))
