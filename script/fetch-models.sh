#!/usr/bin/env bash
# ADR 0014 D62
set -euo pipefail

REVISION="main"
CACHE_ROOT="${AWAAZ_MODELS_DIR:-$HOME/Library/Application Support/awaaz/models}"
OLD_ROOT="$HOME/Library/Caches/awaaz/models"
case "${1:-unified}" in
  unified)
    REPO="FluidInference/parakeet-unified-en-0.6b-coreml"
    NAME="parakeet-unified-en-0.6b"
    FLUID_CACHE="$HOME/Library/Caches/awaaz/eval/models/unified/$NAME"
    # ADR 0002 D144
    MODELS="parakeet_unified_decoder.mlmodelc parakeet_unified_joint_decision_single_step.mlmodelc"
    FILES="vocab.json metadata.json config.json"
    LABEL="Parakeet models"
    PINNED=""
    ;;
  # ADR 0016 D12
  speakers)
    REPO="FluidInference/speaker-diarization-coreml"
    REVISION="7eab74f3463c736418d0eb10296261ae581146c9"
    NAME="speaker-diarization"
    FLUID_CACHE="$HOME/Library/Application Support/FluidAudio/Models/$NAME"
    MODELS="Segmentation.mlmodelc Embedding.mlmodelc FBank.mlmodelc PldaRho.mlmodelc"
    FILES="plda-parameters.json"
    LABEL="speaker models"
    PINNED="$(cd "$(dirname "$0")" && pwd)/speakers.manifest"
    ;;
  *)
    echo "error: unknown model ${1}, expected unified or speakers" >&2
    exit 1
    ;;
esac
DEST="$CACHE_ROOT/$NAME"
# ADR 0014 D63
MANIFEST="$CACHE_ROOT/$NAME.manifest"
STAGING="$CACHE_ROOT/$NAME.partial"

WORK="$(mktemp -d -t awaaz-models)"
trap 'rm -rf "$WORK"' EXIT

size_of() {
  stat -f %z "$1" 2>/dev/null || echo -1
}

matches() {
  local dir="$1" manifest="$2" path size sha
  [ -s "$manifest" ] || return 1
  while IFS=$'\t' read -r path size sha; do
    [ "$(size_of "$dir/$path")" = "$size" ] || return 1
  done < "$manifest"
}

# ADR 0014 D64
hashes_match() {
  local dir="$1" manifest="$2" path size sha
  while IFS=$'\t' read -r path size sha; do
    [ -z "$sha" ] && continue
    [ "$(shasum -a 256 "$dir/$path" | cut -d ' ' -f 1)" = "$sha" ] || {
      echo "error: $path does not match its SHA-256" >&2
      return 1
    }
  done < "$manifest"
}

# ADR 0014 D103
holds() {
  local file="$1" size="$2" sha="$3"
  [ "$(size_of "$file")" = "$size" ] || return 1
  [ -z "$sha" ] || [ "$(shasum -a 256 "$file" | cut -d ' ' -f 1)" = "$sha" ]
}

download_part() {
  local path="$1" size="$2" part="$3" actual
  curl -fL --retry 3 --connect-timeout 15 --continue-at - --silent --show-error \
    "https://huggingface.co/$REPO/resolve/$REVISION/$path" -o "$part"
  actual="$(size_of "$part")"
  if [ "$actual" != "$size" ]; then
    rm -f "$part"
    echo "error: $path is $actual bytes, expected $size" >&2
    exit 1
  fi
}

checked() {
  if ! matches "$1" "$2"; then
    echo "error: $1 does not match the expected files and sizes" >&2
    exit 1
  fi
  hashes_match "$1" "$2" || exit 1
}

settle() {
  local source="$1" manifest="$2" part
  if [ "$source" != "$DEST" ]; then
    # ADR 0014 D103
    cut -f 1 "$manifest" > "$WORK/paths"
    find "$source" \( -type f -o -type l \) -name '*.part' -print0 > "$WORK/partials"
    while IFS= read -r -d '' part; do
      grep -Fxq -- "${part#"$source/"}" "$WORK/paths" || rm -f "$part"
    done < "$WORK/partials"
    rm -rf "$DEST"
    mv "$source" "$DEST"
  fi
  cp "$manifest" "$MANIFEST.tmp"
  mv "$MANIFEST.tmp" "$MANIFEST"
}

summary() {
  echo "$(wc -l < "$1" | tr -d ' ') files, $(du -sh "$DEST" | cut -f1)"
}

# ADR 0014 D65
lists_all() {
  local manifest="$1" top file
  [ -s "$manifest" ] || return 1
  for top in $MODELS; do
    grep -q "^$top/" "$manifest" || return 1
  done
  for file in $FILES; do
    grep -q "^$file"$'\t' "$manifest" || return 1
  done
}

# ADR 0016 D12
if [ -n "$PINNED" ]; then
  mkdir -p "$CACHE_ROOT"
  exec 9>>"$CACHE_ROOT/$NAME.lock"
  /usr/bin/lockf 9
fi

# ADR 0014 D66
if [ ! -e "$DEST" ] && [ -d "$OLD_ROOT/$NAME" ] && [ "$CACHE_ROOT" != "$OLD_ROOT" ]; then
  mkdir -p "$CACHE_ROOT"
  mv "$OLD_ROOT/$NAME" "$DEST"
  [ -f "$OLD_ROOT/$NAME.manifest" ] && mv "$OLD_ROOT/$NAME.manifest" "$MANIFEST"
  echo "==> moved $NAME from $OLD_ROOT into $CACHE_ROOT"
fi

# ADR 0016 D12
pinned_as() {
  [ -z "$PINNED" ] || cmp -s "$PINNED" "$1"
}

if lists_all "$MANIFEST" && pinned_as "$MANIFEST" && matches "$DEST" "$MANIFEST" &&
  { [ -z "$PINNED" ] || hashes_match "$DEST" "$MANIFEST" 2>/dev/null; }; then
  echo "==> $LABEL already in $DEST ($(summary "$MANIFEST")), nothing to do"
  exit 0
fi
mkdir -p "$CACHE_ROOT"

EXPECTED="$WORK/expected"
if [ -n "$PINNED" ]; then
  EXPECTED="$PINNED"
elif curl -fsSL --retry 3 --connect-timeout 15 --max-time 120 \
  "https://huggingface.co/api/models/$REPO/tree/$REVISION?recursive=true" -o "$WORK/tree.json"; then
  jq -r --arg models "$MODELS" --arg files "$FILES" '
    ($models | split(" ")) as $models | ($files | split(" ")) as $files
    | .[] | select(.type == "file") | .path as $path | ($path | split("/")[0]) as $top
    | select(
        ($path | contains("/")) and ($models | any(.[]; . == $top))
        or ($files | any(.[]; . == $path)))
    | "\($path)\t\(.size)\t\(.lfs.oid // "")"' "$WORK/tree.json" | sort > "$EXPECTED"
  for top in $MODELS; do
    if ! grep -q "^$top/coremldata.bin"$'\t' "$EXPECTED"; then
      echo "error: the Hugging Face listing of $REPO has no $top" >&2
      exit 1
    fi
  done
  for file in $FILES; do
    if ! grep -q "^$file"$'\t' "$EXPECTED"; then
      echo "error: the Hugging Face listing of $REPO has no $file" >&2
      exit 1
    fi
  done
else
  echo "warning: could not list $REPO on Hugging Face, trusting the cache at $FLUID_CACHE" >&2
  for top in $MODELS; do
    if [ ! -f "$FLUID_CACHE/$top/coremldata.bin" ]; then
      echo "error: offline and $FLUID_CACHE has no $top" >&2
      exit 1
    fi
  done
  (
    cd "$FLUID_CACHE"
    # shellcheck disable=SC2086
    find $MODELS $FILES -type f | sort | while read -r path; do
      printf '%s\t%s\n' "$path" "$(size_of "$path")"
    done
  ) > "$EXPECTED"
fi
TOTAL_MB=$(awk -F '\t' '{ sum += $2 } END { printf "%.0f", sum / 1000000 }' "$EXPECTED")

if matches "$DEST" "$EXPECTED" && hashes_match "$DEST" "$EXPECTED"; then
  settle "$DEST" "$EXPECTED"
  echo "==> $LABEL already in $DEST ($(summary "$EXPECTED")), recorded the manifest"
  exit 0
fi

if matches "$FLUID_CACHE" "$EXPECTED"; then
  echo "==> copying $LABEL ($TOTAL_MB MB) from the cache at $FLUID_CACHE"
  # ADR 0014 D103
  if [ -z "$PINNED" ] && hashes_match "$FLUID_CACHE" "$EXPECTED" 2>/dev/null; then
    rm -rf "$STAGING"
  fi
  while IFS=$'\t' read -r path size sha; do
    if holds "$STAGING/$path" "$size" "$sha"; then
      continue
    fi
    mkdir -p "$(dirname "$STAGING/$path")"
    # ADR 0014 D67
    cp -c "$FLUID_CACHE/$path" "$STAGING/$path" 2>/dev/null ||
      cp "$FLUID_CACHE/$path" "$STAGING/$path"
  done < "$EXPECTED"
  # ADR 0014 D103
  if matches "$STAGING" "$EXPECTED" && hashes_match "$STAGING" "$EXPECTED"; then
    settle "$STAGING" "$EXPECTED"
    echo "==> copied into $DEST ($(summary "$EXPECTED")), no download"
    exit 0
  fi
  echo "warning: the cache at $FLUID_CACHE does not match, downloading what differs" >&2
fi

echo "==> downloading $LABEL ($TOTAL_MB MB) from huggingface.co/$REPO into $DEST"
mkdir -p "$STAGING"
fetched=0
while IFS=$'\t' read -r path size sha; do
  target="$STAGING/$path"
  if holds "$target" "$size" "$sha"; then
    continue
  fi
  mkdir -p "$(dirname "$target")"
  rm -f "$target"
  part="$target.part"
  part_size="$(size_of "$part")"
  if [ "$part_size" -ge "$size" ]; then
    if holds "$part" "$size" "$sha"; then
      mv "$part" "$target"
      continue
    fi
    rm -f "$part"
    part_size=0
  fi
  echo "    $path ($size bytes)"
  download_part "$path" "$size" "$part"
  # ADR 0014 D103
  if ! holds "$part" "$size" "$sha"; then
    rm -f "$part"
    if [ "$part_size" -gt 0 ]; then
      echo "warning: $path failed its SHA-256 after resuming, downloading from the start" >&2
      download_part "$path" "$size" "$part"
    fi
    if ! holds "$part" "$size" "$sha"; then
      rm -f "$part"
      echo "error: $path does not match its SHA-256" >&2
      exit 1
    fi
  fi
  mv "$part" "$target"
  fetched=$((fetched + 1))
done < "$EXPECTED"
checked "$STAGING" "$EXPECTED"
settle "$STAGING" "$EXPECTED"
echo "==> downloaded $fetched files into $DEST ($(summary "$EXPECTED"))"
