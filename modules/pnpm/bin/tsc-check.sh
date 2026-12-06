#!/usr/bin/env bash
# tsc-check - filtered TypeScript type-check wrapper.
#
# Runs "tsc --noEmit" (or a custom tsc command) from the current working
# directory and returns only error lines and the final count. Preserves exit
# code.
#
# Usage:
#   tsc-check                       # tsc --noEmit in cwd (uses local tsconfig.json)
#   tsc-check -p path/to/tsconfig   # explicit tsconfig
#   tsc-check -- <extra args>       # pass extra args through to tsc
#
# Prefers local ./node_modules/.bin/tsc if present, falls back to global tsc.

set -u

TSC="tsc"
if [[ -x "./node_modules/.bin/tsc" ]]; then
  TSC="./node_modules/.bin/tsc"
fi

PROJECT=""
PASSTHROUGH=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    -p|--project) PROJECT="$2"; shift 2 ;;
    --) shift; PASSTHROUGH+=("$@"); break ;;
    *)  PASSTHROUGH+=("$1"); shift ;;
  esac
done

ARGS=(--noEmit)
[[ -n "$PROJECT" ]] && ARGS+=(-p "$PROJECT")
[[ ${#PASSTHROUGH[@]} -gt 0 ]] && ARGS+=("${PASSTHROUGH[@]}")

OUTPUT=$($TSC "${ARGS[@]}" 2>&1)
EXIT=$?

# tsc output is already signal-dense: each line is "file(L,C): error TSxxxx: msg"
# or final "Found N errors". Just grep error lines + final count.
echo "$OUTPUT" \
  | grep -E "(error TS[0-9]+|Found [0-9]+ error|error: Cannot find|Watching for file changes|\.ts\([0-9]+,[0-9]+\):)" \
  | tail -60

if [[ $EXIT -ne 0 ]] && ! echo "$OUTPUT" | grep -qE "error TS"; then
  echo "--- tsc tail ---" >&2
  echo "$OUTPUT" | tail -15 >&2
fi

exit $EXIT
