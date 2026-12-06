#!/usr/bin/env bash
# git-diff - filtered git diff wrapper.
#
# Truncates massive diffs (> 300 lines) and prepends --stat summary.
# Passes all args through. Strips ANSI color codes.
#
# Usage:
#   git-diff                         # working tree vs index
#   git-diff HEAD                    # working tree vs HEAD
#   git-diff HEAD~1 HEAD             # between commits
#   git-diff HEAD~1 HEAD --stat      # stat only (no truncation)
#   git-diff -C /path/to/repo HEAD   # specific repo

set -u

GIT_PRE=()   # args before subcommand: -C, --git-dir, etc.
GIT_ARGS=()  # args after subcommand
STAT_ONLY=0

i=1
while [[ $i -le $# ]]; do
  arg="${!i}"
  case "$arg" in
    -C|--git-dir|--work-tree)
      i=$((i+1)); next="${!i}"
      GIT_PRE+=("$arg" "$next") ;;
    -C*)
      GIT_PRE+=("$arg") ;;
    --stat|--numstat|--shortstat|--name-only|--name-status)
      STAT_ONLY=1; GIT_ARGS+=("$arg") ;;
    *) GIT_ARGS+=("$arg") ;;
  esac
  i=$((i+1))
done

# Strip ANSI
strip_ansi() { sed 's/\x1B\[[0-9;]*[mK]//g'; }

if [[ $STAT_ONLY -eq 1 ]]; then
  git "${GIT_PRE[@]+"${GIT_PRE[@]}"}" diff "${GIT_ARGS[@]+"${GIT_ARGS[@]}"}" 2>&1 | strip_ansi
  exit $?
fi

# Always prepend --stat summary so scope is visible even when diff is truncated
STAT=$(git "${GIT_PRE[@]+"${GIT_PRE[@]}"}" diff --stat "${GIT_ARGS[@]+"${GIT_ARGS[@]}"}" 2>&1 | strip_ansi)
OUTPUT=$(git "${GIT_PRE[@]+"${GIT_PRE[@]}"}" diff "${GIT_ARGS[@]+"${GIT_ARGS[@]}"}" 2>&1 | strip_ansi)
EXIT=$?

LINES=$(echo "$OUTPUT" | wc -l | tr -d ' ')

if [[ $LINES -gt 300 ]]; then
  echo "=== diff stat ==="
  echo "$STAT"
  echo "=== diff (truncated at 300 / $LINES lines) ==="
  echo "$OUTPUT" | head -300
  echo "... $((LINES - 300)) more lines truncated. Use --stat for summary or specify files."
else
  echo "$OUTPUT"
fi

exit $EXIT
