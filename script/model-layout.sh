# ADR 0014 D69

UNIFIED="parakeet-unified-en-0.6b"

stage_unified() {
  local models_dir="$1" dest="$2"
  mkdir -p "$dest"
  # ADR 0002 D145
  local parts="parakeet_unified_decoder.mlmodelc parakeet_unified_joint_decision_single_step.mlmodelc vocab.json metadata.json config.json"
  local part
  for part in $parts; do
    # ADR 0014 D70
    cp -Rc "$models_dir/$UNIFIED/$part" "$dest/" 2>/dev/null ||
      cp -R "$models_dir/$UNIFIED/$part" "$dest/"
  done
  # ADR 0002 D146
  cp -Rc "$models_dir/$UNIFIED-shared" "$dest/parakeet_unified_encoder_int8.mlmodelc" 2>/dev/null ||
    cp -R "$models_dir/$UNIFIED-shared" "$dest/parakeet_unified_encoder_int8.mlmodelc"
}
