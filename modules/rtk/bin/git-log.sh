#!/usr/bin/env bash
# git-log - compact git log wrapper.
#
# Defaults to --oneline --decorate. Passes all args through.
# Caps output at 100 lines unless -n/--max-count already specified.
#
# Usage:
#   git-log                          # last 100 commits, oneline
#   git-log -n 20                    # last 20
#   git-log --all                    # all branches, oneline
#   git-log -C /path/to/repo         # specific repo
#   git-log -- src/foo.ts            # file history
#   git-log --stat                   # with file stats (full format, no oneline)
#   git-log --format="%h %s" -n 10   # custom format, no oneline injection

set -u

GIT_PRE=()   # args before subcommand: -C, --git-dir, etc.
GIT_ARGS=()  # args after subcommand
HAS_N=0
HAS_FORMAT=0
HAS_STAT=0
HAS_PATCH=0

i=1
while [[ $i -le $# ]]; do
  arg="${!i}"
  case "$arg" in
    -C|--git-dir|--work-tree)
      i=$((i+1)); next="${!i}"
      GIT_PRE+=("$arg" "$next") ;;
    -C*)
      GIT_PRE+=("$arg") ;;
    -n|--max-count|-n[0-9]*|--max-count=*) HAS_N=1; GIT_ARGS+=("$arg") ;;
    --format=*|--pretty=*|--oneline) HAS_FORMAT=1; GIT_ARGS+=("$arg") ;;
    --stat|--numstat|--shortstat|--name-only|--name-status) HAS_STAT=1; GIT_ARGS+=("$arg") ;;
    -p|--patch|-u) HAS_PATCH=1; GIT_ARGS+=("$arg") ;;
    *) GIT_ARGS+=("$arg") ;;
  esac
  i=$((i+1))
done

CMD=(git "${GIT_PRE[@]+"${GIT_PRE[@]}"}" log)

# Inject --oneline only when no conflicting format flag
if [[ $HAS_FORMAT -eq 0 && $HAS_STAT -eq 0 && $HAS_PATCH -eq 0 ]]; then
  CMD+=(--oneline --decorate)
fi

# Cap at 100 when no explicit limit
if [[ $HAS_N -eq 0 ]]; then
  CMD+=(-n 100)
fi

CMD+=("${GIT_ARGS[@]+"${GIT_ARGS[@]}"}")

OUTPUT=$("${CMD[@]}" 2>&1)
EXIT=$?
LINES=$(echo "$OUTPUT" | wc -l | tr -d ' ')

echo "$OUTPUT"

if [[ $LINES -ge 100 && $HAS_N -eq 0 ]]; then
  echo "... capped at 100 (pass -n N for more)"
fi

exit $EXIT
