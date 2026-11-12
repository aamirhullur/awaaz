#!/usr/bin/env bash
# Turns a screen recording into frame strips: numbered frames left to right, top to bottom, each
# labelled with its time in the recording, so a motion can be read frame by frame. A motion bug
# lives between frames and no snapshot holds it (2026-11-12: two captions were drawn over each
# other for about 100 ms during Writing to Copied, and every test passed).
#
# With no --from or --to it finds where the picture changes (every frame that differs from the
# last, inside the crop when one is given) and writes one strip per burst of change; with
# them, one strip of that span. Frames are taken at the recording's own rate, at most 60 a second, unless --fps.
#
# Usage: script/motion-strip.sh <recording> [--crop w:h:x:y] [--from <s>] [--to <s>] [--fps <n>]
#   [--scale <n>]   (scale 1 by default: a Retina recording is already 2x)
# Strips go to .build/motion-strip/, one path printed per strip. Needs ffmpeg.
set -euo pipefail

usage() {
  echo "usage: script/motion-strip.sh <recording> [--crop w:h:x:y] [--from <s>] [--to <s>] [--fps <n>] [--scale <n>]" >&2
  exit 64
}

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
[ $# -ge 1 ] || usage
RECORDING="$1"
shift
CROP=""
FROM=""
TO=""
FPS=""
SCALE=1
while [ $# -gt 0 ]; do
  case "$1" in
    --crop) CROP="$2"; shift 2 ;;
    --from) FROM="$2"; shift 2 ;;
    --to) TO="$2"; shift 2 ;;
    --fps) FPS="$2"; shift 2 ;;
    --scale) SCALE="$2"; shift 2 ;;
    *) usage ;;
  esac
done
[ -f "$RECORDING" ] || { echo "no such recording: $RECORDING" >&2; exit 66; }
if ! command -v ffmpeg >/dev/null || ! command -v ffprobe >/dev/null; then
  echo "motion-strip needs ffmpeg: brew install ffmpeg" >&2
  exit 69
fi

# Bursts closer than this are one; each strip starts and ends this far outside its burst, so the
# still frames on either side of the change are in it.
JOIN=0.3
PAD=0.1
# A strip longer than this many frames is split, so each stays readable.
PER_STRIP=48

if [ -z "$FPS" ]; then
  rate="$(ffprobe -v error -select_streams v:0 -show_entries stream=r_frame_rate -of csv=p=0 "$RECORDING")"
  FPS="$(awk -v r="$rate" 'BEGIN { split(r, p, "/"); f = (p[2] > 0) ? p[1] / p[2] : p[1]; if (f > 60) f = 60; printf "%d", f + 0.5 }')"
fi
filter_prefix="${CROP:+crop=$CROP,}"

TOOL="$("$ROOT/script/sheet/build.sh")"
NAME="$(basename "${RECORDING%.*}" | tr -cs 'A-Za-z0-9.' '-' | sed 's/-*$//')"
OUT="$ROOT/.build/motion-strip"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$OUT"

# "<from> <to>" lines, one per span to strip.
spans() {
  if [ -n "$FROM" ] || [ -n "$TO" ]; then
    echo "${FROM:-0} ${TO:-$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$RECORDING")}"
    return
  fi
  # mpdecimate keeps each frame that differs from the last one kept, so a steady fade or spring
  # shows end to end; a scene score only catches cuts and kept one frame of a 0.6 s fade. Its
  # default thresholds skip a faint change in a small area (a 32 pt square fading 24 levels lost
  # both ends), so any changed block counts. It always keeps the first frame, which is not a change.
  ffmpeg -nostdin -hide_banner -nostats -i "$RECORDING" -an \
    -vf "${filter_prefix}mpdecimate=hi=1:lo=1:frac=0,showinfo" -f null - 2>&1 \
    | sed -n 's/.*pts_time:\([0-9.]*\).*/\1/p' \
    | tail -n +2 \
    | awk -v join="$JOIN" -v pad="$PAD" '
        NR == 1 { start = $1; last = $1; next }
        $1 - last > join { print start, last; start = $1 }
        { last = $1 }
        END { if (NR > 0) print start, last }' \
    | awk -v pad="$PAD" '{ a = $1 - pad; if (a < 0) a = 0; printf "%.3f %.3f\n", a, $2 + pad }'
}

count=0
while read -r from to; do
  frames="$WORK/$from"
  mkdir -p "$frames"
  # -copyts keeps each frame's time in the recording, which showinfo prints in output order.
  ffmpeg -nostdin -hide_banner -nostats -ss "$from" -to "$to" -copyts -i "$RECORDING" -an \
    -vf "${filter_prefix}fps=$FPS,showinfo" "$frames/%04d.png" 2>&1 \
    | sed -n 's/.*pts_time:\([0-9.]*\).*/\1/p' >"$frames/times.txt"
  pngs=("$frames"/*.png)
  [ -e "${pngs[0]}" ] || continue
  times=()
  while IFS= read -r t; do times+=("$(printf '%.3f s' "$t")"); done <"$frames/times.txt"
  part=0
  for ((first = 0; first < ${#pngs[@]}; first += PER_STRIP)); do
    part=$((part + 1))
    pairs=()
    for ((i = first; i < first + PER_STRIP && i < ${#pngs[@]}; i++)); do
      pairs+=("${pngs[$i]}" "${times[$i]:-frame $((i + 1))}")
    done
    strip="$OUT/$NAME-$from-$to-$part.png"
    "$TOOL" strip "$strip" "$NAME  $from to $to s  ($FPS fps)" "$SCALE" "${pairs[@]}"
    echo "$strip"
    count=$((count + 1))
  done
done < <(spans)

[ "$count" -gt 0 ] || echo "no change found in $RECORDING" >&2
