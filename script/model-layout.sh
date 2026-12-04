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

# ADR 0016 D11
SPEAKERS="speaker-diarization"
SPEAKERS_MANIFEST="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/speakers.manifest"

stage_speakers() {
  local models_dir="$1" dest="$2" part size sha target
  while IFS=$'\t' read -r part size sha; do
    target="$dest/$part"
    mkdir -p "$(dirname "$target")" || return 1
    # ADR 0014 D70
    cp -c "$models_dir/$SPEAKERS/$part" "$target" 2>/dev/null ||
      cp "$models_dir/$SPEAKERS/$part" "$target" || return 1
    # ADR 0016 D11
    if [ "$(stat -f %z "$target")" != "$size" ]; then
      echo "error: staged speaker model $part does not match its expected size" >&2
      return 1
    fi
    if [ "$(shasum -a 256 "$target" | cut -d ' ' -f 1)" != "$sha" ]; then
      echo "error: staged speaker model $part does not match its SHA-256" >&2
      return 1
    fi
  done < "$SPEAKERS_MANIFEST"
}
