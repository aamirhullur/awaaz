#!/usr/bin/env python3
"""Compress fp16 parakeet-unified encoder mlpackages.

Modes:
  int8   linear_symmetric per_channel int8 (exact shipped recipe, mobius quantize_int8.py)
  pal6   kmeans palettization 6-bit, per_grouped_channel group_size G (iOS18 op)
  pal4   kmeans palettization 4-bit, per_grouped_channel group_size G (iOS18 op)

Usage: .venv/bin/python -I scripts/quantize.py --src X.mlpackage --dst Y.mlpackage --mode pal4 --group-size 32
"""
import argparse, time
import coremltools as ct
from coremltools.optimize.coreml import (OpLinearQuantizerConfig, OpPalettizerConfig,
                                         OptimizationConfig, linear_quantize_weights, palettize_weights)

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", required=True)
    ap.add_argument("--dst", required=True)
    ap.add_argument("--mode", choices=["int8", "pal6", "pal4"], required=True)
    ap.add_argument("--group-size", type=int, default=32)
    ap.add_argument("--workers", type=int, default=8)
    a = ap.parse_args()

    t = time.time()
    m = ct.models.MLModel(a.src, compute_units=ct.ComputeUnit.CPU_ONLY, skip_model_load=True)
    if a.mode == "int8":
        cfg = OptimizationConfig(global_config=OpLinearQuantizerConfig(
            mode="linear_symmetric", granularity="per_channel", dtype="int8"))
        out = linear_quantize_weights(m, cfg)
    else:
        nbits = 6 if a.mode == "pal6" else 4
        cfg = OptimizationConfig(global_config=OpPalettizerConfig(
            mode="kmeans", nbits=nbits, granularity="per_grouped_channel", group_size=a.group_size,
            num_kmeans_workers=a.workers))
        out = palettize_weights(m, cfg)
    out.save(a.dst)
    print(f"saved {a.dst} in {time.time()-t:.0f}s", flush=True)


if __name__ == "__main__":
    main()
