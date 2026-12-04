#!/usr/bin/env bash
# dotnet-test - filtered dotnet test wrapper.
#
# Runs dotnet test from the current working directory and returns only the
# test summary, failing test names, assertion messages, and compile errors.
# Preserves the underlying exit code.
#
# Usage:
#   dotnet-test                              # run all tests auto-detected from cwd
#   dotnet-test -p path/to.csproj            # explicit test project
#   dotnet-test -f "ClassName"               # --filter shorthand
#   dotnet-test -p path/to.csproj -f "Name~Foo"
#   dotnet-test path/to.csproj "Name~Foo"    # positional: project then filter
#   dotnet-test --no-build                   # skip build (fast TDD loops — build first with dotnet-build)
#
# The wrapper is project-agnostic: invoke it from whichever directory contains
# your test project, or pass paths explicitly.

set -u

PROJECT=""
FILTER=""
NO_BUILD=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    -p|--project)  PROJECT="$2"; shift 2 ;;
    -f|--filter)   FILTER="$2";  shift 2 ;;
    --no-build)    NO_BUILD="1"; shift ;;
    -h|--help)
      sed -n '2,19p' "$0" | sed -E 's|^# ?||'
      exit 0
      ;;
    *)
      # positional fallback: first = project, second = filter
      if [[ -z "$PROJECT" ]]; then PROJECT="$1"
      elif [[ -z "$FILTER" ]]; then FILTER="$1"
      else echo "error: unexpected arg '$1'" >&2; exit 2
      fi
      shift
      ;;
  esac
done

ARGS=(test --nologo --verbosity normal)
[[ -n "$PROJECT"  ]] && ARGS+=("$PROJECT")
[[ -n "$FILTER"   ]] && ARGS+=(--filter "$FILTER")
[[ -n "$NO_BUILD" ]] && ARGS+=(--no-build)

# Share dotnet-build's lock when this run compiles (see dotnet-build.sh); --no-build runs skip it.
if [[ -n "$NO_BUILD" ]]; then OUTPUT=$(dotnet "${ARGS[@]}" 2>&1)
else OUTPUT=$(lockf -k /tmp/dotnet-build.lock dotnet "${ARGS[@]}" 2>&1)
fi
EXIT=$?

# Signal lines: test result summary, failing test names, assertion diffs,
# compile errors, "no test matches", build failures.
FILTERED=$(echo "$OUTPUT" \
  | grep -E "(^Passed!|^Failed!|^Skipped!|Passed: +[0-9]|Failed: +[0-9]|Skipped: +[0-9]|error CS|error MSB|No test matches|Build FAILED|^\s*Failed\s|\[FAIL\]|Assert\.|Expected:|Actual:|Specify a project or solution)" \
  | tail -40)
[[ -n "$FILTERED" ]] && echo "$FILTERED"

# Exception-based failures (no assertion text): show each failing test's "Error Message:" block.
if [[ $EXIT -ne 0 ]]; then
  ERRMSG=$(echo "$OUTPUT" | grep -E -A3 "Error Message:" | head -40)
  [[ -n "$ERRMSG" ]] && { echo "--- failure messages ---"; echo "$ERRMSG"; }
fi

# Everything below goes to STDOUT: callers (rtk) can hide stderr, which is how a killed build/test once looked
# like "exit 1, no output".
HAS_SUMMARY=$(echo "$OUTPUT" | grep -cE "(Passed!|Failed!|Passed:|Failed:)")
if [[ $EXIT -ne 0 && $HAS_SUMMARY -eq 0 ]]; then
  echo "dotnet-test: FAILED exit=$EXIT with no test summary."
  if [[ $EXIT -gt 128 ]]; then
    echo "  exit>128 = KILLED by signal $((EXIT - 128)) (9 = SIGKILL). Likely another session's 'pkill -9 dotnet'"
    echo "  or an out-of-memory kill, not a test failure. Check 'pgrep -fl dotnet' and retry."
  fi
  if [[ -z "$OUTPUT" ]]; then
    echo "  dotnet printed nothing."
  else
    echo "--- test tail ---"
    echo "$OUTPUT" | tail -15
  fi
fi

# Never end blank: a silent run (e.g. --no-build with no summary lines) is indistinguishable from "did not run".
if [[ -z "$FILTERED" && $HAS_SUMMARY -ne 0 || ( -z "$FILTERED" && $EXIT -eq 0 ) ]]; then
  echo "dotnet-test: exit=$EXIT, no test summary lines found. Raw tail:"
  echo "$OUTPUT" | tail -10
elif [[ $HAS_SUMMARY -eq 0 && $EXIT -eq 0 ]]; then
  echo "dotnet-test: exit=$EXIT, no pass/fail summary found (tests may not have run)."
fi

exit $EXIT
