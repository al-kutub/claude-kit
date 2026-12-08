#!/usr/bin/env bash
# pnpm-build - filtered pnpm/npm/next build wrapper.
#
# Runs the build script from the current working directory and returns only
# errors, warnings, and the final success/failure summary. Preserves exit code.
#
# Usage:
#   pnpm-build                    # run "pnpm build" in cwd
#   pnpm-build --npm              # run "npm run build" instead
#   pnpm-build --yarn             # run "yarn build" instead
#   pnpm-build -- <extra args>    # pass extra args through to the build tool
#
# Works with Next.js, Vite, webpack, tsup - anything whose failure signal
# matches /error|failed|Error:/ and success signal matches /compiled|built|success/.

set -u

PM="pnpm"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --npm)  PM="npm run"; shift ;;
    --yarn) PM="yarn"; shift ;;
    --)     shift; break ;;
    *)      break ;;
  esac
done

# npm only forwards script args that follow "--".
[[ "$PM" == "npm run" && $# -gt 0 ]] && set -- -- "$@"

OUTPUT=$($PM build "$@" 2>&1)
EXIT=$?

echo "$OUTPUT" \
  | grep -E "(error|Error:|Failed to compile|Build error|Type error|Module not found|Cannot find|ERR_|✓ Compiled|Compiled successfully|✓ built|built in|Build succeeded|Build failed|warn |Warning:|^Route |^├ |^└ )" \
  | grep -vE "(node_modules|npm warn|pnpm warn)" \
  | tail -40

if [[ $EXIT -ne 0 ]] && ! echo "$OUTPUT" | grep -qE "(error|Error|failed)"; then
  echo "--- build tail ---" >&2
  echo "$OUTPUT" | tail -15 >&2
fi

exit $EXIT
