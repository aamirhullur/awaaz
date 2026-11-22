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
    ;;
  *)
    echo "error: unknown model ${1}, expected unified" >&2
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

checked() {
  if ! matches "$1" "$2"; then
    echo "error: $1 does not match the expected files and sizes" >&2
    exit 1
  fi
  hashes_match "$1" "$2" || exit 1
}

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

# ADR 0014 D66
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
    # ADR 0014 D67
    cp -c "$FLUID_CACHE/$path" "$STAGING/$path" 2>/dev/null ||
      cp "$FLUID_CACHE/$path" "$STAGING/$path"
  done < "$EXPECTED"
  checked "$STAGING" "$EXPECTED"
  settle "$STAGING" "$EXPECTED"
  echo "==> copied into $DEST ($(summary "$EXPECTED")), no download"
  exit 0
fi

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
