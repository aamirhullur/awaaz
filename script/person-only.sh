#!/usr/bin/env bash
# ADR 0014 D119
person_only() {
  if [ ! -t 0 ]; then
    echo "error: $(basename "$0") $1. It is for a person at a terminal, so it did nothing." >&2
    exit 1
  fi
}

# ADR 0014 D137
may_build() {
  if [ "${GITHUB_ACTIONS:-}" != "true" ] && [ -z "${AWAAZ_BUILD_BY:-}" ]; then
    person_only "builds Awaaz on this Mac"
  fi
  export AWAAZ_BUILD_BY="${AWAAZ_BUILD_BY:-$(basename "$0")}"
}
