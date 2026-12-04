#!/usr/bin/env bash
# find-files - filtered find wrapper.
#
# Runs find from cwd (or given path), strips high-noise dirs so Claude context
# doesn't fill with node_modules/bin/obj/dist garbage.
#
# Usage:
#   find-files                          # all files from cwd
#   find-files src/                     # specific path
#   find-files . -name "*.cs"           # pass extra find args
#   find-files . -type d                # dirs only
#
# Hard-strips: .git, node_modules, dist, build, .next, bin, obj, __pycache__,
#              .venv, coverage, .nuxt, .turbo, out, .cache
# Truncates at 500 lines — prints count if truncated.

set -u

SEARCH_PATH="."
EXTRA_ARGS=()

if [[ $# -gt 0 && "$1" != -* ]]; then
  SEARCH_PATH="$1"
  shift
fi

while [[ $# -gt 0 ]]; do
  EXTRA_ARGS+=("$1")
  shift
done

OUTPUT=$(find "$SEARCH_PATH" \
  ! -path '*/.git/*' \
  ! -path '*/node_modules/*' \
  ! -path '*/dist/*' \
  ! -path '*/build/*' \
  ! -path '*/.next/*' \
  ! -path '*/bin/*' \
  ! -path '*/obj/*' \
  ! -path '*/__pycache__/*' \
  ! -path '*/.venv/*' \
  ! -path '*/coverage/*' \
  ! -path '*/.nuxt/*' \
  ! -path '*/.turbo/*' \
  ! -path '*/out/*' \
  ! -path '*/.cache/*' \
  "${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"}" 2>&1)

TOTAL=$(echo "$OUTPUT" | wc -l | tr -d ' ')

if [[ "$TOTAL" -gt 500 ]]; then
  echo "$OUTPUT" | head -500
  echo "... truncated ($TOTAL total, showing 500)"
else
  echo "$OUTPUT"
fi
