#!/usr/bin/env bash
# ADR 0002 D149
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PINNED="$ROOT_DIR/script/unified-shared.manifest"
MODELS_DIR="${AWAAZ_MODELS_DIR:-$HOME/Library/Application Support/awaaz/models}"
NAME="parakeet-unified-en-0.6b-shared"
DEST="$MODELS_DIR/$NAME"
CONVERT_DIR="${AWAAZ_CONVERT_DIR:-$HOME/Library/Caches/awaaz/eval/convert}"
LIVE="${AWAAZ_UNIFIED_LIVE:-70_7_7}"
BUILT="$CONVERT_DIR/build/compiled/mf/encoder_mf_int8.mlmodelc"

size_of() {
  stat -f %z "$1" 2>/dev/null || echo -1
}

matches() {
  local dir="$1" deep="${2:-}" path size sha
  while IFS=$'\t' read -r path size sha; do
    [ "$(size_of "$dir/$path")" = "$size" ] || return 1
    if [ -n "$deep" ]; then
      [ "$(shasum -a 256 "$dir/$path" | cut -d ' ' -f 1)" = "$sha" ] || return 1
    fi
  done < "$PINNED"
}

manifest_of() {
  (
    cd "$1"
    find . -type f | sed 's|^\./||' | sort | while read -r path; do
      printf '%s\t%s\t%s\n' "$path" "$(size_of "$path")" "$(shasum -a 256 "$path" | cut -d ' ' -f 1)"
    done
  )
}

build() {
  local venv="$CONVERT_DIR/.venv/bin/python"
  local nemo="$CONVERT_DIR/third_party/nemo-ckpt/parakeet-unified-en-0.6b.nemo"
  local components="$CONVERT_DIR/third_party/mobius-unified/components.py"
  local audio="${AWAAZ_TRACE_AUDIO:-$CONVERT_DIR/audio/yc_15s.wav}"
  for needed in "$venv" "$nemo" "$components" "$audio"; do
    if [ ! -e "$needed" ]; then
      echo "error: the build needs $needed" >&2
      exit 1
    fi
  done
  local work="$CONVERT_DIR/build/recipe"
  mkdir -p "$work" "$CONVERT_DIR/build/fp16" "$CONVERT_DIR/build/int8" "$CONVERT_DIR/build/mf" \
    "$CONVERT_DIR/build/compiled/mf"
  cp "$ROOT_DIR"/script/unified-shared/*.py "$components" "$work/"
  echo "==> exporting the fp16 encoders from the checkpoint"
  "$venv" -I "$work/export_encoders.py" --nemo "$nemo" --out "$CONVERT_DIR/build/fp16" \
    --trace-audio "$audio" --context "${LIVE//_/,}"
  for encoder in parakeet_unified_encoder "parakeet_unified_encoder_streaming_$LIVE"; do
    echo "==> quantizing $encoder to int8"
    rm -rf "$CONVERT_DIR/build/int8/${encoder}_int8.mlpackage"
    "$venv" -I "$work/quantize.py" --mode int8 --src "$CONVERT_DIR/build/fp16/$encoder.mlpackage" \
      --dst "$CONVERT_DIR/build/int8/${encoder}_int8.mlpackage"
  done
  echo "==> merging them into one file"
  rm -rf "$CONVERT_DIR/build/mf/encoder_mf_int8.mlpackage" "$BUILT"
  "$venv" -I "$work/make_multifunction.py" \
    "$CONVERT_DIR/build/int8/parakeet_unified_encoder_int8.mlpackage" \
    "$CONVERT_DIR/build/int8/parakeet_unified_encoder_streaming_${LIVE}_int8.mlpackage" \
    "$CONVERT_DIR/build/mf/encoder_mf_int8.mlpackage" "streaming_$LIVE"
  xcrun coremlcompiler compile "$CONVERT_DIR/build/mf/encoder_mf_int8.mlpackage" \
    "$CONVERT_DIR/build/compiled/mf/" > /dev/null
}

case "${1:-install}" in
  install) ;;
  build) build ;;
  *)
    echo "error: unknown command ${1}, expected build or nothing" >&2
    exit 1
    ;;
esac

if matches "$DEST" && [ "${1:-install}" = "install" ]; then
  echo "==> shared Unified encoder already in $DEST, nothing to do"
  exit 0
fi
if [ ! -d "$BUILT" ]; then
  echo "error: no shared Unified encoder in $DEST, and none built at $BUILT;" \
    "run script/unified-shared.sh build" >&2
  exit 1
fi
if ! matches "$BUILT" deep; then
  echo "error: $BUILT does not match script/unified-shared.manifest. Its manifest:" >&2
  manifest_of "$BUILT" >&2
  exit 1
fi
mkdir -p "$MODELS_DIR"
rm -rf "$DEST.partial"
# ADR 0014 D67
cp -Rc "$BUILT" "$DEST.partial" 2>/dev/null || cp -R "$BUILT" "$DEST.partial"
matches "$DEST.partial" deep || {
  echo "error: the copy in $DEST.partial does not match script/unified-shared.manifest" >&2
  exit 1
}
rm -rf "$DEST"
mv "$DEST.partial" "$DEST"
echo "==> installed the shared Unified encoder into $DEST ($(du -sh "$DEST" | cut -f1))"
