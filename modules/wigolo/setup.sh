#!/usr/bin/env bash
# Download wigolo now, so Claude Code's first start is not cut off mid-install. Safe to re-run.
#   --check  exit 0 if it already starts from the npx cache (no download, no repair)
set -u
# With stdin closed the server exits as soon as it has loaded.
start() { perl -e 'alarm shift; exec @ARGV; exit 127' "${WIGOLO_WAIT:-600}" npx "$@" -y wigolo </dev/null 2>&1; }

if [ "${1:-}" = --check ]; then start --offline >/dev/null; exit; fi

echo "Downloading wigolo..."
out=$(start) && exit 0
# An interrupted download leaves a cache entry that npx reuses forever: remove that entry only.
bad=$(printf '%s\n' "$out" | sed -n "s|.*Cannot find [a-z]* '\(/[^']*/_npx/[0-9a-f]\{1,\}\)/node_modules/.*|\1|p" | head -1)
cache=$(npm config get cache 2>/dev/null)
if [ -n "$cache" ] && [ "${bad%/*}" = "$cache/_npx" ] && [ -d "$bad" ]; then
  echo "Removing a broken download: $bad"
  rm -rf "$bad"
  out=$(start) && exit 0
fi
printf '%s\n' "$out" | tail -15 >&2
exit 1
