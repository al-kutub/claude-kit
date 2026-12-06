#!/usr/bin/env bash
# Stop hook: refresh the project's full memory index if files changed this turn.
# Guard: only runs when PostToolUse(Write|Edit) set the flag this turn.
# Separate from stop-memory-extract.sh's flag so both hooks fire independently.

set -u

[[ ! -f /tmp/claude-index-pending ]] && exit 0
rm -f /tmp/claude-index-pending

PROJECT_DB=$(python3 ~/.claude/helpers/memory.py project-db 2>/dev/null)
[[ -z "$PROJECT_DB" ]] && exit 0

nohup python3 ~/.claude/helpers/memory.py index-project \
    --db "$PROJECT_DB" --source both \
    > /tmp/memory-index-stop.log 2>&1 &
disown

exit 0
