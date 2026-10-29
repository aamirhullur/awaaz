#!/usr/bin/env python3
"""Export parakeet-unified-en-0.6b encoders (offline 15 s + one streaming latency, --context) to fp16 mlpackage.

Mirrors FluidInference/mobius models/stt/parakeet-unified-en-0.6b/coreml/convert-coreml.py
(commit 55772002), encoders only. components.py is copied verbatim from that repo.

Usage: .venv/bin/python -I scripts/export_encoders.py --nemo PATH --out build/fp16 --trace-audio audio/yc_15s.wav
"""
import argparse, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))

import coremltools as ct
import numpy as np
import soundfile as sf
import torch
import nemo.collections.asr as nemo_asr
from components import EncoderWrapper, ExportSettings, PreprocessorWrapper, coreml_convert

SR = 16000
ENC_FRAME = 1280


def load_audio(path, n):
    d, sr = sf.read(str(path), dtype="float32")
    assert sr == SR
    if d.ndim > 1:
        d = d[:, 0]
    if d.size < n:
        d = np.pad(d, (0, n - d.size))
    return torch.from_numpy(d[:n]).unsqueeze(0)


def export(asr, settings, n_samples, out_path, desc, trace_audio):
    audio = load_audio(trace_audio, n_samples)
    alen = torch.tensor([n_samples], dtype=torch.int32)
    pre = PreprocessorWrapper(asr.preprocessor.eval())
    enc = EncoderWrapper(asr.encoder.eval())
    with torch.inference_mode():
        mel, mlen = pre(audio, alen)
        mlen = mlen.to(torch.int32)
        ref, _ = enc(mel, mlen)
    mel, mlen = mel.clone(), mlen.clone()
    print(f"{out_path.name}: mel {tuple(mel.shape)} -> enc {tuple(ref.shape)}", flush=True)
    traced = torch.jit.trace(enc, (mel, mlen), strict=False)
    model = coreml_convert(
        traced,
        [ct.TensorType(name="mel", shape=tuple(mel.shape), dtype=np.float32),
         ct.TensorType(name="mel_length", shape=(1,), dtype=np.int32)],
        [ct.TensorType(name="encoder", dtype=np.float32),
         ct.TensorType(name="encoder_length", dtype=np.int32)],
        settings,
    )
    model.short_description = desc
    model.author = "Fluid Inference"
    model.save(str(out_path))
    np.save(str(out_path.with_suffix(".torch_mel.npy")), mel.numpy())
    np.save(str(out_path.with_suffix(".torch_enc.npy")), ref.numpy())
    print("saved", out_path, flush=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--nemo", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--trace-audio", type=Path, required=True)
    ap.add_argument("--context", default="70,7,1")
    ap.add_argument("--target", choices=["iOS17", "iOS18"], default="iOS17")
    ap.add_argument("--skip-offline", action="store_true")
    ap.add_argument("--skip-streaming", action="store_true")
    a = ap.parse_args()
    a.out.mkdir(parents=True, exist_ok=True)
    settings = ExportSettings(output_dir=a.out, compute_units=ct.ComputeUnit.CPU_ONLY,
                              deployment_target=getattr(ct.target, a.target), compute_precision=None,
                              max_audio_seconds=15.0, max_symbol_steps=1)
    asr = nemo_asr.models.EncDecRNNTBPEModel.restore_from(str(a.nemo), map_location="cpu")
    asr.eval()
    if not a.skip_offline:
        asr.encoder.set_default_att_context_size(att_context_size=[-1, -1, -1])
        export(asr, settings, 15 * SR, a.out / "parakeet_unified_encoder.mlpackage",
               "Parakeet-unified offline encoder (15 s window)", a.trace_audio)
    if not a.skip_streaming:
        l, c, r = [int(x) for x in a.context.split(",")]
        asr.encoder.set_default_att_context_size(att_context_size=[l, c, r])
        export(asr, settings, (l + c + r) * ENC_FRAME,
               a.out / f"parakeet_unified_encoder_streaming_{l}_{c}_{r}.mlpackage",
               f"Parakeet-unified streaming encoder ([L,C,R]=[{l},{c},{r}] encoder frames)", a.trace_audio)
        asr.encoder.set_default_att_context_size(att_context_size=[-1, -1, -1])


if __name__ == "__main__":
    main()
