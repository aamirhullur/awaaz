# Lays out Parakeet Unified as the app loads it, for script/build.sh (into the bundle) and
# script/package-model.sh (into the release archive), so both carry the same files. Sourced,
# not run: defines UNIFIED and stage_unified.

UNIFIED="parakeet-unified-en-0.6b"

# Copies the model from model folder $1 (fetch-models.sh, unified-shared.sh) into folder $2.
stage_unified() {
  local models_dir="$1" dest="$2"
  mkdir -p "$dest"
  # The decoder, joint and vocabulary. The encoder is the shared file alone: it holds the
  # whole-take pass and the live words at UnifiedLatency.standard (1.12 s) as two functions over
  # one set of weights, 601 MB (601,077,977 bytes, script/unified-shared.manifest) where the
  # two published encoders were 1.13 GB, and on 3,947 real takes it heard exactly what they did
  # (2026-10-29).
  local parts="parakeet_unified_decoder.mlmodelc parakeet_unified_joint_decision_single_step.mlmodelc vocab.json metadata.json config.json"
  local part
  for part in $parts; do
    # A clone on APFS, so the copy costs no extra disk; a plain copy elsewhere.
    cp -Rc "$models_dir/$UNIFIED/$part" "$dest/" 2>/dev/null ||
      cp -R "$models_dir/$UNIFIED/$part" "$dest/"
  done
  # The shared encoder under the offline encoder's name, so the whole-take pass loads its
  # default function unchanged; the live engine asks for streaming_70_7_7 by name.
  cp -Rc "$models_dir/$UNIFIED-shared" "$dest/parakeet_unified_encoder_int8.mlmodelc" 2>/dev/null ||
    cp -R "$models_dir/$UNIFIED-shared" "$dest/parakeet_unified_encoder_int8.mlmodelc"
}
