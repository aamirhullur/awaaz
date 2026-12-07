# ADR 0013 D338
# shellcheck shell=bash

e2e_scratch() {
  local root real_root wanted real tracked
  root="$1"
  real_root="$(cd "$root" && pwd -P)" || return 2
  wanted="${AWAAZ_SCRATCH_PATH:-.build-e2e}"
  case "$wanted" in /*) ;; *) wanted="$real_root/$wanted" ;; esac
  real="$(python3 -I -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$wanted")" || return 2
  if [ "$real" = "$real_root" ] || [ "${real#"$real_root"/}" = "$real" ]; then
    echo "error: AWAAZ_SCRATCH_PATH must name a folder inside $real_root, not $real" >&2
    return 2
  fi
  if [ "$real" = "$real_root/.git" ] || [ "${real#"$real_root/.git/"}" != "$real" ]; then
    echo "error: AWAAZ_SCRATCH_PATH must not be inside .git: $real" >&2
    return 2
  fi
  if ! tracked="$(git -C "$real_root" ls-files -- ":(literal)$real" 2>/dev/null)"; then
    echo "error: git could not say whether AWAAZ_SCRATCH_PATH holds tracked files: $real" >&2
    return 2
  fi
  if [ -n "$tracked" ]; then
    echo "error: AWAAZ_SCRATCH_PATH must not hold tracked files: $real" >&2
    return 2
  fi
  printf '%s\n' "$real"
}

e2e_pids() {
  local prefix pid command
  prefix="$1/Contents/MacOS/"
  ps -axo pid=,comm= | while read -r pid command; do
    if [ "${command#"$prefix"}" != "$command" ]; then
      printf '%s\n' "$pid"
    fi
  done
  return 0
}

e2e_remove_inside() {
  local dir inside real
  dir="$1"
  inside="$2"
  [ -d "$dir" ] && [ ! -L "$dir" ] || return 0
  real="$(cd "$dir" && pwd -P)" || return 0
  [ "${real#"$inside"/}" != "$real" ] || return 0
  rm -rf "$real"
}

# ADR 0013 D349
e2e_build_inputs() {
  local input
  for input in Sources Resources Package.swift Package.resolved script/build.sh script/signing.sh \
    script/model-layout.sh; do
    if [ -e "$1/$input" ]; then printf '%s\0' "$1/$input"; fi
  done
}
