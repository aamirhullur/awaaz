#!/usr/bin/env bash
# ADR 0014 D109
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PIN="${1:-$ROOT_DIR/Sources/AwaazParakeet/Download/PinnedModel.swift}"

SHA="$(sed -nE 's/.*sha256: "([0-9a-f]{64})".*/\1/p' "$PIN")"
SIZE="$(sed -nE 's/.*byteCount: ([0-9]+).*/\1/p' "$PIN")"
URL="$(sed -nE 's#.*"(https://github\.com/[^"]+)".*#\1#p' "$PIN")"
if [ -z "$SHA" ] || [ -z "$SIZE" ] || [ -z "$URL" ]; then
  echo "error: could not read sha256, byteCount and url from $PIN" >&2
  exit 1
fi

if [[ ! "$URL" =~ ^https://github\.com/([^/]+/[^/]+)/releases/download/([^/]+)/([^/]+)$ ]]; then
  echo "error: $URL is not a GitHub release download link" >&2
  exit 1
fi
REPO="${BASH_REMATCH[1]}"
TAG="${BASH_REMATCH[2]}"
NAME="${BASH_REMATCH[3]}"

if ! ASSET="$(gh api "repos/$REPO/releases/tags/$TAG" \
  --jq ".assets[] | select(.name == \"$NAME\") | \"\(.size) \(.digest)\"")"; then
  echo "error: release $TAG is missing from $REPO, so a build that downloads its model gets a 404" >&2
  exit 1
fi
if [ "$ASSET" != "$SIZE sha256:$SHA" ]; then
  echo "error: $REPO release $TAG serves ${ASSET:-no $NAME}, the pin wants $SIZE sha256:$SHA" >&2
  exit 1
fi
echo "==> $URL serves the pinned $SIZE bytes, SHA-256 $SHA"
