#!/usr/bin/env bash
# Fetches Parakeet Unified's published CoreML files once into the model folder so build.sh can
# bundle them; the app itself never downloads anything. Idempotent: a complete copy is left
# alone without touching the network. Copies from a local cache when it holds the same files
# (the evaluation's), otherwise downloads each file from Hugging Face with curl, and checks every
# file's size and, for the large ones, the SHA-256 Hugging Face lists for it.
#
# The model folder is ~/Library/Application Support/awaaz/models (AWAAZ_MODELS_DIR), which
# macOS never purges, unlike Caches: one copy on the Mac that every build and the evaluation
# read, so nothing is downloaded twice. A copy left in the old ~/Library/Caches/awaaz/models
# moves in on the first run.
set -euo pipefail

REVISION="main"
CACHE_ROOT="${AWAAZ_MODELS_DIR:-$HOME/Library/Application Support/awaaz/models}"
OLD_ROOT="$HOME/Library/Caches/awaaz/models"
case "${1:-unified}" in
  unified)
    REPO="FluidInference/parakeet-unified-en-0.6b-coreml"
    NAME="parakeet-unified-en-0.6b"
    FLUID_CACHE="$HOME/Library/Caches/awaaz/eval/models/unified/$NAME"
    # The decoder, joint and vocabulary both apps use, the int8 streaming encoder of the
    # standard latency (70_7_7, 1.12 s) and those only Awaaz Dev's menu offers (70_13_13, 2.08
    # s; 70_2_2, 0.32 s). The offline encoder and 0.64 s (70_7_1) come from the shared file,
    # script/unified-shared.sh, which holds the weights they share once.
    MODELS="parakeet_unified_encoder_streaming_70_13_13_int8.mlmodelc parakeet_unified_encoder_streaming_70_7_7_int8.mlmodelc parakeet_unified_encoder_streaming_70_2_2_int8.mlmodelc parakeet_unified_decoder.mlmodelc parakeet_unified_joint_decision_single_step.mlmodelc"
    FILES="vocab.json metadata.json config.json"
    ;;
  *)
    echo "error: unknown model ${1}, expected unified" >&2
    exit 1
    ;;
esac
DEST="$CACHE_ROOT/$NAME"
# One line per file: path, size and, where Hugging Face lists one, SHA-256, separated by tabs;
# written only once DEST is complete.
MANIFEST="$CACHE_ROOT/$NAME.manifest"
STAGING="$CACHE_ROOT/$NAME.partial"

WORK="$(mktemp -d -t awaaz-models)"
trap 'rm -rf "$WORK"' EXIT

size_of() {
  stat -f %z "$1" 2>/dev/null || echo -1
}

# Succeeds when every file in the manifest $2 is in directory $1 at its listed size.
matches() {
  local dir="$1" manifest="$2" path size sha
  [ -s "$manifest" ] || return 1
  while IFS=$'\t' read -r path size sha; do
    [ "$(size_of "$dir/$path")" = "$size" ] || return 1
  done < "$manifest"
}

# Succeeds when every file in the manifest $2 with a SHA-256 has it in directory $1: run on a
# copy before it settles, so a corrupt download or a changed cache never reaches a build.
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

# Stops the script unless directory $1 matches the manifest $2, sizes and hashes.
checked() {
  if ! matches "$1" "$2"; then
    echo "error: $1 does not match the expected files and sizes" >&2
    exit 1
  fi
  hashes_match "$1" "$2" || exit 1
}

# Moves a checked copy in $1 to DEST and records the manifest $2 beside it.
settle() {
  local source="$1" manifest="$2"
  if [ "$source" != "$DEST" ]; then
    rm -rf "$DEST"
    mv "$source" "$DEST"
  fi
  cp "$manifest" "$MANIFEST.tmp"
  mv "$MANIFEST.tmp" "$MANIFEST"
}

summary() {
  echo "$(wc -l < "$1" | tr -d ' ') files, $(du -sh "$DEST" | cut -f1)"
}

# Succeeds when the manifest $1 lists every model and file wanted now, so a longer list than
# the cached copy was made for fetches the rest.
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

# The old Caches folder's copy moves in, on the same volume a rename: no copy, no download.
if [ ! -e "$DEST" ] && [ -d "$OLD_ROOT/$NAME" ] && [ "$CACHE_ROOT" != "$OLD_ROOT" ]; then
  mkdir -p "$CACHE_ROOT"
  mv "$OLD_ROOT/$NAME" "$DEST"
  [ -f "$OLD_ROOT/$NAME.manifest" ] && mv "$OLD_ROOT/$NAME.manifest" "$MANIFEST"
  echo "==> moved $NAME from $OLD_ROOT into $CACHE_ROOT"
fi

if lists_all "$MANIFEST" && matches "$DEST" "$MANIFEST"; then
  echo "==> Parakeet models already in $DEST ($(summary "$MANIFEST")), nothing to do"
  exit 0
fi
mkdir -p "$CACHE_ROOT"

# The manifest Hugging Face publishes for the files wanted, with the SHA-256 of each large file.
EXPECTED="$WORK/expected"
if curl -fsSL --retry 3 --connect-timeout 15 --max-time 120 \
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
  # Offline: only the local cache can serve, as it is.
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
  echo "==> Parakeet models already in $DEST ($(summary "$EXPECTED")), recorded the manifest"
  exit 0
fi

if matches "$FLUID_CACHE" "$EXPECTED"; then
  echo "==> copying Parakeet models ($TOTAL_MB MB) from the cache at $FLUID_CACHE"
  rm -rf "$STAGING"
  while IFS=$'\t' read -r path size sha; do
    mkdir -p "$(dirname "$STAGING/$path")"
    # A clone on APFS, so the second copy costs no disk; a plain copy elsewhere.
    cp -c "$FLUID_CACHE/$path" "$STAGING/$path" 2>/dev/null ||
      cp "$FLUID_CACHE/$path" "$STAGING/$path"
  done < "$EXPECTED"
  checked "$STAGING" "$EXPECTED"
  settle "$STAGING" "$EXPECTED"
  echo "==> copied into $DEST ($(summary "$EXPECTED")), no download"
  exit 0
fi

# Download, resuming whatever an interrupted run left in the staging folder.
echo "==> downloading Parakeet models ($TOTAL_MB MB) from huggingface.co/$REPO into $DEST"
mkdir -p "$STAGING"
fetched=0
while IFS=$'\t' read -r path size sha; do
  target="$STAGING/$path"
  if [ "$(size_of "$target")" = "$size" ]; then
    continue
  fi
  mkdir -p "$(dirname "$target")"
  rm -f "$target"
  part="$target.part"
  if [ "$(size_of "$part")" -gt "$size" ]; then
    rm -f "$part"
  fi
  echo "    $path ($size bytes)"
  curl -fL --retry 3 --connect-timeout 15 --continue-at - --silent --show-error \
    "https://huggingface.co/$REPO/resolve/$REVISION/$path" -o "$part"
  actual="$(size_of "$part")"
  if [ "$actual" != "$size" ]; then
    rm -f "$part"
    echo "error: $path is $actual bytes, Hugging Face lists $size" >&2
    exit 1
  fi
  mv "$part" "$target"
  fetched=$((fetched + 1))
done < "$EXPECTED"
checked "$STAGING" "$EXPECTED"
settle "$STAGING" "$EXPECTED"
echo "==> downloaded $fetched files into $DEST ($(summary "$EXPECTED"))"
