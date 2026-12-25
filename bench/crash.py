import collections
import glob
import json
import os

for path in glob.glob(os.path.expanduser("~/Library/Logs/DiagnosticReports/*.ips")):
    with open(path, errors="replace") as file:
        head, body = file.read().split("\n", 1)
    if "swiftpm-testing" not in head and "xctest" not in head:
        continue
    report = json.loads(body)
    print("BENCH crash", report.get("exception"), str(report.get("vmRegionInfo", ""))[:300])
    for thread in report.get("threads", []):
        if not thread.get("triggered"):
            continue
        names = [frame.get("symbol", "?")[:160] for frame in thread["frames"]]
        print("BENCH crash thread", thread.get("queue"), len(names), "frames")
        for name in names[:8]:
            print("BENCH crash top", name)
        for name, count in collections.Counter(names).most_common(8):
            print("BENCH crash repeated", count, name)
