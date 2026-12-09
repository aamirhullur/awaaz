#!/usr/bin/env bash
# ADR 0014 D71
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=script/model-layout.sh
source "$ROOT_DIR/script/model-layout.sh"
MODELS_DIR="${AWAAZ_MODELS_DIR:-$HOME/Library/Application Support/awaaz/models}"
OUT_DIR="${AWAAZ_MODEL_OUT:-$ROOT_DIR/dist/models}"
PIN="$ROOT_DIR/Sources/AwaazParakeet/Download/PinnedModel.swift"
REPO="${AWAAZ_MODEL_REPO:-$(git -C "$ROOT_DIR" remote get-url origin | sed -E 's#^(ssh://)?(git@github\.com[:/]|https://github\.com/)##; s#/$##; s#\.git$##')}"
if [[ ! "$REPO" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]]; then
  echo "error: could not read owner/name from the origin remote; set AWAAZ_MODEL_REPO" >&2
  exit 1
fi

"$ROOT_DIR/script/fetch-models.sh" unified
"$ROOT_DIR/script/unified-shared.sh"

STAGING="$(mktemp -d -t awaaz-model)"
trap 'rm -rf "$STAGING"' EXIT
echo "==> staging $UNIFIED"
stage_unified "$MODELS_DIR" "$STAGING/$UNIFIED"
find "$STAGING/$UNIFIED" -type d -exec chmod 700 {} +
find "$STAGING/$UNIFIED" -type f -exec chmod 600 {} +
chmod 755 "$STAGING/$UNIFIED"

mkdir -p "$OUT_DIR"
ARCHIVE="$OUT_DIR/$UNIFIED.aar"
rm -f "$ARCHIVE"
echo "==> packing $ARCHIVE"
aa archive -d "$STAGING/$UNIFIED" -o "$ARCHIVE" -a lzfse \
  -exclude-field uid,gid,flg,mtm,btm,ctm,xat,acl

SHA="$(shasum -a 256 "$ARCHIVE" | awk '{print $1}')"
SIZE="$(stat -f %z "$ARCHIVE")"
TAG="model-$UNIFIED-${SHA:0:12}"
URL="https://github.com/$REPO/releases/download/$TAG/$UNIFIED.aar"

cat > "$PIN" <<SWIFT
import Foundation

// ADR 0014 D22
extension ModelArchive {
    /// Parakeet Unified as the release carries it, for a build without it in the bundle.
    public static let english = ModelArchive(
        name: "$UNIFIED", fileName: "$UNIFIED.aar",
        sha256: "$SHA",
        byteCount: $SIZE,
        url: URL(string: "$URL")!)
}
SWIFT
xcrun swift-format format --configuration "$ROOT_DIR/.swift-format" -i "$PIN"

echo "==> $ARCHIVE: $SIZE bytes, SHA-256 $SHA"
echo "==> pinned in ${PIN#"$ROOT_DIR/"}; to publish it:"
echo "    gh release create $TAG --repo $REPO --latest=false --title \"$UNIFIED ${SHA:0:12}\" --notes \"English model for builds without it in the bundle.\""
echo "    gh release upload $TAG \"$ARCHIVE\" --repo $REPO"
echo "    script/check-model-pin.sh"
