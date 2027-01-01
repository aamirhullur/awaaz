#!/usr/bin/env bash
# Prints small copies of pictures into the job's log, for a reader who can open the log but not the artifact.
#   blood/scripts/ci-print.sh PICTURE...
set -euo pipefail
small="$(mktemp -d)"
for picture in "$@"; do
  [ -f "$picture" ] || continue
  name="$(basename "$picture" .png)"
  sips -Z 1000 -s format jpeg -s formatOptions 55 "$picture" --out "$small/$name.jpg" > /dev/null
  echo "picture-begin $name.jpg"
  base64 -b 4000 -i "$small/$name.jpg"
  echo "picture-end $name.jpg"
done
