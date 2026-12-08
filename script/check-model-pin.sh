#!/usr/bin/env bash
# ADR 0014 D122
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

ERR="$(mktemp "${TMPDIR:-/tmp}/awaaz-pin.XXXXXX")"
trap 'rm -f "$ERR"' EXIT
if ! ASSET="$(gh api "repos/$REPO/releases/tags/$TAG" \
  --jq ".assets[] | select(.name == \"$NAME\") | \"\(.size) \(.digest)\"" 2>"$ERR")"; then
  if grep -q 'HTTP 404' "$ERR"; then
    echo "error: release $TAG is missing from $REPO, so a build that downloads its model gets a 404" >&2
  else
    cat "$ERR" >&2
  fi
  exit 1
fi
if [ "$ASSET" != "$SIZE sha256:$SHA" ]; then
  echo "error: $REPO release $TAG serves ${ASSET:-no $NAME}, the pin wants $SIZE sha256:$SHA" >&2
  exit 1
fi

if ! RANGE="$(curl -fsSL -r 0-0 -o /dev/null -D - "$URL" | tr -d '\r' | sed -nE 's#^content-range: bytes 0-0/([0-9]+)$#\1#Ip')"; then
  echo "error: $URL does not download without signing in" >&2
  exit 1
fi
if [ "$RANGE" != "$SIZE" ]; then
  echo "error: $URL downloads ${RANGE:-an unknown size} bytes without signing in, the pin wants $SIZE" >&2
  exit 1
fi
echo "==> $URL serves the pinned $SIZE bytes, SHA-256 $SHA, without signing in"
