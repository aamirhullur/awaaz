#!/usr/bin/env bash
# ADR 0013 D306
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

# ADR 0013 D307
JOIN=0.3
PAD=0.1
# ADR 0013 D308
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

spans() {
  if [ -n "$FROM" ] || [ -n "$TO" ]; then
    echo "${FROM:-0} ${TO:-$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$RECORDING")}"
    return
  fi
  # ADR 0013 D309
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
  # ADR 0013 D310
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
