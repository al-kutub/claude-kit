#!/usr/bin/env bash
# pnpm-test - filtered pnpm/npm test wrapper (Jest / Vitest).
#
# Runs the test script from the current working directory and returns only
# FAIL file lines, assertion failures, and the final summary. Preserves exit code.
#
# Usage:
#   pnpm-test                      # run "pnpm test" in cwd
#   pnpm-test --npm                # run "npm test" instead
#   pnpm-test --yarn               # run "yarn test" instead
#   pnpm-test -- -t "pattern"      # pass extra args to jest/vitest
#   pnpm-test -- path/to.test.ts   # run a specific test file
#
# Drops: PASS lines for passing files (there can be hundreds), console.log
# output, coverage tables, snapshot noise.
# Keeps: FAIL lines, expected/actual diffs, final Tests/Snapshots/Time summary.

set -u

PM="pnpm"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --npm)  PM="npm"; shift ;;
    --yarn) PM="yarn"; shift ;;
    --)     shift; break ;;
    *)      break ;;
  esac
done

if [[ "$PM" == "pnpm" ]]; then
  OUTPUT=$(pnpm test "$@" 2>&1)
elif [[ "$PM" == "npm" ]]; then
  OUTPUT=$(npm test -- "$@" 2>&1)
else
  OUTPUT=$(yarn test "$@" 2>&1)
fi
EXIT=$?

echo "$OUTPUT" \
  | grep -E "(^FAIL |^PASS .*\(.*skipped.*\)|✕|✖|●|Expected:|Received:|Tests: |Test Suites:|Snapshots: |Time: |error TS|SyntaxError:|TypeError:|ReferenceError:|Cannot find module|No tests found|Ran all test suites)" \
  | tail -50

if [[ $EXIT -ne 0 ]] && ! echo "$OUTPUT" | grep -qE "(Tests: |Test Suites:|FAIL )"; then
  echo "--- test tail ---" >&2
  echo "$OUTPUT" | tail -20 >&2
fi

exit $EXIT
