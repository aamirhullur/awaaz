#!/usr/bin/env python3
"""Merge the offline and one streaming encoder mlpackage into one multifunction mlpackage.

Functions: 'offline' (default) and the streaming one, streaming_70_7_7 by default. coremltools dedups identical consts across
functions so the shared weights are stored once. Requires macOS 15 / iOS 18 to load.
Usage: .venv/bin/python -I scripts/make_multifunction.py OFFLINE.mlpackage STREAMING.mlpackage OUT.mlpackage [FUNCTION]
(FUNCTION is the streaming function's name, streaming_70_7_7 by default.)
"""
import sys, time
import coremltools as ct

off, stream, out = sys.argv[1:4]
function = sys.argv[4] if len(sys.argv) > 4 else "streaming_70_7_7"
t = time.time()
d = ct.utils.MultiFunctionDescriptor()
d.add_function(off, src_function_name="main", target_function_name="offline")
d.add_function(stream, src_function_name="main", target_function_name=function)
d.default_function_name = "offline"
ct.utils.save_multifunction(d, out)
print(f"saved {out} in {time.time()-t:.0f}s")
