# Lays out Parakeet Unified as the app loads it, for script/build.sh (into the bundle) and
# script/package-model.sh (into the release archive), so both carry the same files. Sourced,
# not run: defines UNIFIED and stage_unified.

UNIFIED="parakeet-unified-en-0.6b"

# Copies the model from model folder $1 (fetch-models.sh, unified-shared.sh) into folder $2.
stage_unified() {
  local models_dir="$1" dest="$2"
  mkdir -p "$dest"
  # Both apps carry one Unified latency, UnifiedLatency.standard (1.12 s), its own 563 MB file:
  # the shared encoder's streaming function is 0.64 s, the default before 2026-10-22, until it
  # is rebuilt with 1.12 s.
  local parts="parakeet_unified_decoder.mlmodelc parakeet_unified_joint_decision_single_step.mlmodelc vocab.json metadata.json config.json parakeet_unified_encoder_streaming_70_7_7_int8.mlmodelc"
  local part
  for part in $parts; do
    # A clone on APFS, so the copy costs no extra disk; a plain copy elsewhere.
    cp -Rc "$models_dir/$UNIFIED/$part" "$dest/" 2>/dev/null ||
      cp -R "$models_dir/$UNIFIED/$part" "$dest/"
  done
  # The shared encoder under the offline encoder's name, so FluidAudio's whole-take pass loads
  # its default function unchanged; the live engine asks for streaming_70_7_1 by name at 0.64 s.
  cp -Rc "$models_dir/$UNIFIED-shared" "$dest/parakeet_unified_encoder_int8.mlmodelc" 2>/dev/null ||
    cp -R "$models_dir/$UNIFIED-shared" "$dest/parakeet_unified_encoder_int8.mlmodelc"
}
