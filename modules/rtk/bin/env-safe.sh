#!/usr/bin/env bash
# env-safe - filtered env wrapper.
#
# Prints env vars with secrets masked and terminal/system noise stripped.
# Subagents use env dumps for orientation — this keeps it < 30 lines typical.
#
# Usage:
#   env-safe              # all non-secret vars
#   env-safe AWS          # filter to vars matching pattern
#
# Masks values (shows KEY=***) for: TOKEN, SECRET, KEY, PASSWORD, PASSWD,
#   AUTH, CREDENTIAL, PRIVATE, CERT, DSN, DATABASE_URL, WEBHOOK
# Strips entirely: terminal control vars, shell internals, _, SHLVL noise

set -u

PATTERN="${1:-}"

output=$(env | sort)

# Strip terminal/shell internals
output=$(echo "$output" | awk '!/^(LESS_TERMCAP|LS_COLORS|_=|SHLVL=|OLDPWD=|TERM_PROGRAM_VERSION=)/')

# Mask secrets — show key name but not value
output=$(echo "$output" | awk -F= '
  tolower($1) ~ /(token|secret|key|password|passwd|auth|credential|private|cert|dsn|database_url|webhook)/ {
    print $1 "=***"
    next
  }
  { print }
')

if [[ -n "$PATTERN" ]]; then
  output=$(echo "$output" | awk -v p="$PATTERN" 'tolower($0) ~ tolower(p)')
fi

TOTAL=$(echo "$output" | wc -l | tr -d ' ')
echo "$output"
echo "--- $TOTAL vars ---"
