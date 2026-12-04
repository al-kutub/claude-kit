#!/usr/bin/env bash
# dotnet-migration - filtered dotnet ef migrations / database CLI.
#
# Wraps `dotnet ef` and compresses noisy build + EF chatter into just the
# lines that matter (success/fail, migration names, applied migrations, SQL
# errors). Preserves exit code.
#
# Usage:
#   dotnet-migration list       [-p project] [-s startup]
#   dotnet-migration add <Name> [-p project] [-s startup]
#   dotnet-migration remove     [-p project] [-s startup]
#   dotnet-migration update     [TargetName] [-p project] [-s startup]
#   dotnet-migration script     <from> <to>  [-p project] [-s startup]
#   dotnet-migration status     [-p project] [-s startup]
#   dotnet-migration help
#
# -p / --project     --project arg for dotnet ef (where migrations live)
# -s / --startup     --startup-project arg (has DbContext + config)
#
# Project args fall back to env vars DOTNET_EF_PROJECT / DOTNET_EF_STARTUP.
# If both the arg and env are empty, dotnet-ef uses its own auto-detect.
#
# The wrapper is project-agnostic: invoke it from whichever directory contains
# your solution, or pass explicit --project and --startup paths.

set -u

EF_PROJECT="${DOTNET_EF_PROJECT:-}"
EF_STARTUP="${DOTNET_EF_STARTUP:-}"

ensure_tool() {
  if ! command -v dotnet >/dev/null 2>&1; then
    echo "error: dotnet not on PATH" >&2; exit 3
  fi
  if ! dotnet ef --version >/dev/null 2>&1; then
    echo "error: dotnet-ef not installed. Run: dotnet tool install --global dotnet-ef" >&2
    exit 3
  fi
}

# Separate non-flag positionals from flag args. Flags consumed here set
# EF_PROJECT/EF_STARTUP; everything else stays in POS[].
POS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    -p|--project)  EF_PROJECT="$2"; shift 2 ;;
    -s|--startup)  EF_STARTUP="$2"; shift 2 ;;
    -h|--help|help)
      sed -n '2,28p' "$0" | sed -E 's|^# ?||'
      exit 0
      ;;
    *) POS+=("$1"); shift ;;
  esac
done

common_args() {
  local out=()
  [[ -n "$EF_PROJECT" ]] && out+=(--project "$EF_PROJECT")
  [[ -n "$EF_STARTUP" ]] && out+=(--startup-project "$EF_STARTUP")
  printf '%s\n' "${out[@]+"${out[@]}"}"
}

run_ef() {
  local -a extra=()
  while IFS= read -r line; do extra+=("$line"); done < <(common_args)
  dotnet ef "$@" "${extra[@]+"${extra[@]}"}" 2>&1
}

sub="${POS[0]:-help}"
rest=("${POS[@]:1}")

case "$sub" in
  list)
    ensure_tool
    OUTPUT=$(run_ef migrations list)
    EXIT=$?
    echo "$OUTPUT" \
      | grep -E '^[0-9]{14,}_' \
      | awk '
        / \(Pending\)$/ { sub(/ \(Pending\)$/, "", $0); printf "[P] %s\n", $0; next }
        { printf "[A] %s\n", $0 }
      '
    if ! echo "$OUTPUT" | grep -qE '^[0-9]{14,}_'; then
      echo "--- dotnet ef tail ---" >&2
      echo "$OUTPUT" | tail -10 >&2
    fi
    exit $EXIT
    ;;

  add)
    ensure_tool
    NAME="${rest[0]:-}"
    if [[ -z "$NAME" ]]; then
      echo "usage: dotnet-migration add <Name>" >&2; exit 2
    fi
    OUTPUT=$(run_ef migrations add "$NAME")
    EXIT=$?
    echo "$OUTPUT" \
      | grep -E "(Done\.|error|Build FAILED|error CS|error MSB|Build succeeded)" \
      | tail -20
    if [[ $EXIT -eq 0 ]]; then
      echo "scaffolded: $NAME"
      echo "REMINDER: add migrationBuilder.Sql(...) to Up() BEFORE running 'dotnet-migration update' if this is a data-fix migration."
    fi
    exit $EXIT
    ;;

  remove)
    ensure_tool
    OUTPUT=$(run_ef migrations remove)
    EXIT=$?
    echo "$OUTPUT" \
      | grep -E "(Removing migration|Reverting|Done\.|error|already been applied|Build FAILED)" \
      | tail -20
    exit $EXIT
    ;;

  update)
    ensure_tool
    TARGET="${rest[0]:-}"
    if [[ -n "$TARGET" ]]; then
      OUTPUT=$(run_ef database update "$TARGET")
    else
      OUTPUT=$(run_ef database update)
    fi
    EXIT=$?
    echo "$OUTPUT" \
      | grep -E "(Applying migration|Reverting migration|Done\.|error|Build FAILED|Npgsql\.|Microsoft\.EntityFrameworkCore\.Database)" \
      | tail -30
    exit $EXIT
    ;;

  script)
    ensure_tool
    FROM="${rest[0]:-0}"
    TO="${rest[1]:-}"
    if [[ -z "$TO" ]]; then
      echo "usage: dotnet-migration script <from> <to>" >&2; exit 2
    fi
    OUTPUT=$(run_ef migrations script "$FROM" "$TO")
    EXIT=$?
    echo "$OUTPUT" | sed -n '/^BEGIN;/,$p'
    if [[ $EXIT -ne 0 ]]; then
      echo "--- error tail ---" >&2
      echo "$OUTPUT" | tail -10 >&2
    fi
    exit $EXIT
    ;;

  status)
    "$0" list ${EF_PROJECT:+-p "$EF_PROJECT"} ${EF_STARTUP:+-s "$EF_STARTUP"}
    echo "---"
    if command -v git-sql-migration-check >/dev/null 2>&1; then
      git-sql-migration-check
    else
      echo "(git-sql-migration-check not on PATH)"
    fi
    ;;

  help|"")
    sed -n '2,28p' "$0" | sed -E 's|^# ?||'
    exit 0
    ;;

  *)
    echo "unknown subcommand: $sub" >&2
    echo "run: dotnet-migration help" >&2
    exit 2
    ;;
esac
