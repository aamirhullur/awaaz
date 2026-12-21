#!/usr/bin/env bash
# ADR 0019 D10
set -euo pipefail

usage() {
  echo "usage: script/install-cuts-model.sh [--dev] [--dry-run] <cleanup-cuts-1.aar | model folder>" >&2
  echo "       script/install-cuts-model.sh [--dev] [--dry-run] --remove" >&2
  echo "  Installs the cut tagger into the app's models folder, or takes it out with --remove." >&2
  echo "  --dev uses the Awaaz Dev app's folder; AWAAZ_MODELS_DIR names another models folder." >&2
  echo "  --dry-run says what it would do and changes nothing." >&2
}

NAME="cleanup-cuts-1"
REQUIRED=(Tagger.mlpackage tokenizer.json runtime.json)
APP="Awaaz"
DRY=0
REMOVE=0
SOURCE=""
for arg in "$@"; do
  case "$arg" in
    --dev) APP="Awaaz Dev" ;;
    --dry-run) DRY=1 ;;
    --remove) REMOVE=1 ;;
    -h|--help) usage; exit 0 ;;
    -*) usage; exit 2 ;;
    *) [ -z "$SOURCE" ] || { usage; exit 2; }; SOURCE="$arg" ;;
  esac
done
if [ "$REMOVE" = 1 ] && [ -n "$SOURCE" ]; then usage; exit 2; fi
if [ "$REMOVE" = 0 ] && [ -z "$SOURCE" ]; then usage; exit 2; fi

MODELS="${AWAAZ_MODELS_DIR:-$HOME/Library/Application Support/$APP/models}"
FINAL="$MODELS/$NAME"
ASIDE="$MODELS/.$NAME.old-$$"

if [ "$REMOVE" = 1 ]; then
  if [ ! -e "$FINAL" ]; then
    echo "==> no cut model in $MODELS"
    exit 0
  fi
  if [ "$DRY" = 1 ]; then
    echo "==> would remove $FINAL"
    exit 0
  fi
  mv "$FINAL" "$ASIDE"
  rm -rf "$ASIDE"
  echo "==> removed $FINAL; takes keep every word from the next take on"
  exit 0
fi

if [ -d "$SOURCE" ]; then
  KIND="folder"
elif [ -f "$SOURCE" ] && [ "${SOURCE##*.}" = "aar" ]; then
  KIND="archive"
else
  echo "error: $SOURCE is neither a model folder nor an .aar file" >&2
  exit 1
fi
if [ "$DRY" = 1 ]; then
  echo "==> would install the $KIND $SOURCE as $FINAL"
  exit 0
fi

mkdir -p "$MODELS"
STAGING="$MODELS/.$NAME.installing-$$"
trap 'rm -rf "$STAGING"' EXIT
rm -rf "$STAGING"
if [ "$KIND" = "archive" ]; then
  mkdir "$STAGING"
  aa extract -d "$STAGING" -i "$SOURCE"
else
  mkdir "$STAGING"
  for item in "${REQUIRED[@]}" LICENSE NOTICE; do
    [ -e "$SOURCE/$item" ] && cp -R "$SOURCE/$item" "$STAGING/"
  done
fi
for item in "${REQUIRED[@]}"; do
  [ -e "$STAGING/$item" ] || {
    echo "error: $SOURCE has no $item; expected ${REQUIRED[*]} (and LICENSE, NOTICE) at its top level" >&2
    exit 1
  }
done
rm -rf "$STAGING/Tagger.mlmodelc"
find "$STAGING" -type d -exec chmod 700 {} +
find "$STAGING" -type f -exec chmod 600 {} +

if [ -e "$FINAL" ]; then
  mv "$FINAL" "$ASIDE"
fi
if ! mv "$STAGING" "$FINAL"; then
  if [ -e "$ASIDE" ] && mv "$ASIDE" "$FINAL"; then
    echo "error: could not move the new model into place; the old model is back at $FINAL" >&2
  elif [ -e "$ASIDE" ]; then
    echo "error: could not move the new model into place, nor the old one back; it is at $ASIDE" >&2
  else
    echo "error: could not move the new model into place" >&2
  fi
  exit 1
fi
rm -rf "$ASIDE"
echo "==> installed the cut model as $FINAL; Awaaz loads it at the next English dictation take, no restart needed"
