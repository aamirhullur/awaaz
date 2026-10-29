#!/usr/bin/env python3
"""Merge offline + streaming_70_7_1 encoder mlpackages into one multifunction mlpackage.

Functions: 'offline' (default) and 'streaming_70_7_1'. coremltools dedups identical consts across
functions so the shared weights are stored once. Requires macOS 15 / iOS 18 to load.
Usage: .venv/bin/python -I scripts/make_multifunction.py OFFLINE.mlpackage STREAMING.mlpackage OUT.mlpackage
"""
import sys, time
import coremltools as ct

off, stream, out = sys.argv[1:4]
t = time.time()
d = ct.utils.MultiFunctionDescriptor()
d.add_function(off, src_function_name="main", target_function_name="offline")
d.add_function(stream, src_function_name="main", target_function_name="streaming_70_7_1")
d.default_function_name = "offline"
ct.utils.save_multifunction(d, out)
print(f"saved {out} in {time.time()-t:.0f}s")
