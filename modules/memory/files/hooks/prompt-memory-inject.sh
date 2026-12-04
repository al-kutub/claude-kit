#!/usr/bin/env bash
# UserPromptSubmit: query memory store, inject top-5 relevant chunks.
# Cost: ~1ms SQLite FTS5. No API calls.

set -u

INPUT=$(cat)
PROMPT=$(echo "$INPUT" | jq -r '.prompt // empty' 2>/dev/null)
[[ -z "$PROMPT" ]] && exit 0

python3 ~/.claude/helpers/memory_hook.py "${PROMPT:0:300}"
