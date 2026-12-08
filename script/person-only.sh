#!/usr/bin/env bash
# ADR 0014 D119
person_only() {
  if [ ! -t 0 ]; then
    echo "error: $(basename "$0") $1. It is for a person at a terminal, so it did nothing." >&2
    exit 1
  fi
}
