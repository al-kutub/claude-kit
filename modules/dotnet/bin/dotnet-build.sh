#!/usr/bin/env bash
# dotnet-build - filtered dotnet build wrapper.
#
# Runs dotnet build from the current working directory and returns only
# error/warning/succeeded/failed lines. Preserves the underlying exit code.
#
# Usage:
#   dotnet-build                     # build whatever dotnet auto-detects in cwd
#   dotnet-build path/to.sln         # build a specific solution
#   dotnet-build path/to.csproj      # build a specific project
#   dotnet-build --no-restore        # skip NuGet restore (fast; use after first build)
#
# TDD fast loop: dotnet-build MyApp.Tests/ --no-restore  (~5s vs ~30s)
#
# The wrapper is project-agnostic: run it from the directory that contains
# your .sln/.csproj, or pass the path explicitly.

set -u

PROJECT=""
NO_RESTORE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --no-restore) NO_RESTORE="1"; shift ;;
    *)
      if [[ -z "$PROJECT" ]]; then PROJECT="$1"
      else echo "error: unexpected arg '$1'" >&2; exit 2
      fi
      shift
      ;;
  esac
done

ARGS=(build --nologo --verbosity quiet)
[[ -n "$PROJECT"    ]] && ARGS+=("$PROJECT")
[[ -n "$NO_RESTORE" ]] && ARGS+=(--no-restore)

# One compile at a time across all sessions: large solutions can peak at many GB of RAM,
# so concurrent builds push the machine into swap.
OUTPUT=$(lockf -k /tmp/dotnet-build.lock dotnet "${ARGS[@]}" 2>&1)
EXIT=$?

FILTERED=$(echo "$OUTPUT" \
  | grep -E "(error CS|error :|error MSB|error NU|error [A-Z]+[0-9]+|Build succeeded\.|Build FAILED|^\s*[0-9]+ Error\(s\)|Specify a project or solution|Unhandled exception)" \
  | tail -20)
[[ -n "$FILTERED" ]] && echo "$FILTERED"
[[ -z "$FILTERED" && $EXIT -eq 0 ]] && echo "dotnet-build: succeeded (exit 0)"

# A failure must never be silent. Everything below goes to STDOUT: callers (rtk) can hide stderr, which is
# how a killed build once looked like "exit 1, no output".
if [[ $EXIT -ne 0 ]] && ! echo "$OUTPUT" | grep -q "Build FAILED"; then
  echo "dotnet-build: FAILED exit=$EXIT with no compiler errors reported."
  if [[ $EXIT -gt 128 ]]; then
    echo "  exit>128 = the build was KILLED by signal $((EXIT - 128)) (9 = SIGKILL). Likely another session's"
    echo "  'pkill -9 dotnet' or an out-of-memory kill, not a compile error. Check 'pgrep -fl dotnet' and retry."
  fi
  if [[ -z "$OUTPUT" ]]; then
    echo "  dotnet printed nothing (a build killed early under --verbosity quiet looks like this)."
  else
    echo "--- build tail ---"
    echo "$OUTPUT" | tail -15
  fi
fi

exit $EXIT
