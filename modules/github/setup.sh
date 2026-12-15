#!/usr/bin/env bash
# Set the global git identity from CLAUDE_KIT_GIT_NAME / CLAUDE_KIT_GIT_EMAIL. Safe to re-run.
#   --check   exit 0 when there is nothing to set
set -u
cur() { git config --global --includes "$1" 2>/dev/null || true; }
want() { [ -n "$2" ] && [ "$(cur "$1")" != "$2" ]; } # want <key> <value>: asked for and not set yet
N=${CLAUDE_KIT_GIT_NAME:-} E=${CLAUDE_KIT_GIT_EMAIL:-}
if [ "${1:-}" = --check ]; then want user.name "$N" || want user.email "$E" || exit 0; exit 1; fi
rc=0
if want user.name "$N"; then git config --global user.name "$N" && echo "git user.name = $N" || rc=1; fi
if want user.email "$E"; then git config --global user.email "$E" && echo "git user.email = $E" || rc=1; fi
command -v gh >/dev/null && ! gh auth status >/dev/null 2>&1 && echo "gh is not signed in yet: run  gh auth login"
exit $rc
