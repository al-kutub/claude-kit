#!/usr/bin/env bash
# Fails (exit 1) if personal data appears in a tree. Usage: leak-grep.sh [dir]
# Generic patterns live here; private ones (names, orgs, hosts) must never be
# committed, so they come from LEAK_PATTERNS (newline-separated, e.g. a CI
# secret) and/or LEAK_PATTERNS_FILE (default ~/.config/claude-kit/leak-patterns).
set -u
DIR="${1:-.}"
PFILE="${LEAK_PATTERNS_FILE:-$HOME/.config/claude-kit/leak-patterns}"
PATS=$(mktemp)
trap 'rm -f "$PATS"' EXIT

{
  printf '%s\n' '/Users/[[:alpha:]]' '/home/[[:alpha:]]+/'
  printf '%s\n' '[[:alnum:]._%+-]+@(gmail|googlemail|yahoo|hotmail|outlook|icloud|proton|protonmail)\.(com|me)'
  [ -f "$PFILE" ] && grep -v '^[[:space:]]*$' "$PFILE"
  [ -n "${LEAK_PATTERNS:-}" ] && printf '%s\n' "$LEAK_PATTERNS" | grep -v '^[[:space:]]*$'
} >"$PATS"

if grep -rnIiE -f "$PATS" --exclude-dir=.git "$DIR"; then
  echo "leak-grep: personal data found (see lines above)" >&2
  exit 1
fi
exit 0
