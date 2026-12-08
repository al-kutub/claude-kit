#!/usr/bin/env bash
# pnpm-lint - filtered pnpm/npm lint wrapper (ESLint).
#
# Runs the lint script from the current working directory and returns only
# files with errors/warnings and the final problem count. Preserves exit code.
#
# Usage:
#   pnpm-lint                 # run "pnpm lint" in cwd
#   pnpm-lint --npm           # run "npm run lint" instead
#   pnpm-lint --yarn          # run "yarn lint" instead
#   pnpm-lint -- <extra args> # pass extra args through to the lint tool
#
# ESLint output is naturally file-grouped: a path line followed by indented
# error/warning lines, blank, then next file. We keep only files that have
# at least one error/warning underneath, plus the final summary.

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

OUTPUT=$($PM lint "$@" 2>&1)
EXIT=$?

# Keep: file paths that precede a problem, indented error/warning lines,
# summary line ("X problems (Y errors, Z warnings)"), and fatal ESLint errors.
echo "$OUTPUT" \
  | awk '
    /^[^[:space:]].*\.(ts|tsx|js|jsx|mjs|cjs|vue|svelte)$/ { file=$0; printed=0; next }
    /error|warning/ && /^[[:space:]]+[0-9]+:[0-9]+/ {
      if (!printed) { print file; printed=1 }
      print
      next
    }
    /problems? \(/ { print; next }
    /ESLint:|Parsing error:|Configuration error/ { print; next }
  ' \
  | tail -60

if [[ $EXIT -ne 0 ]] && ! echo "$OUTPUT" | grep -qE "(problems? \(|error|warning)"; then
  echo "--- lint tail ---" >&2
  echo "$OUTPUT" | tail -15 >&2
fi

exit $EXIT
