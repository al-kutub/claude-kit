#!/usr/bin/env bash
# Stop hook: extract decisions from turn into memory.db — non-blocking.
# Two independent triggers (either fires the extractor):
#   1. PostToolUse(Write|Edit) set the file-write flag this turn.
#   2. Recent user turns contain correction/confirmation language (feedback signal),
#      even with no file edit — regex is free, Haiku only fires if it hits.

set -u

# Recursion guard: the extractor runs `claude -p`, whose own Stop hook lands here again.
[ "${CLAUDE_KIT_IN_HOOK:-}" = 1 ] && exit 0
export CLAUDE_KIT_IN_HOOK=1

INPUT=$(cat)
TRANSCRIPT=$(echo "$INPUT" | jq -r '.transcript_path // empty' 2>/dev/null)
[[ -z "$TRANSCRIPT" || ! -f "$TRANSCRIPT" ]] && exit 0

WROTE_FILES=0
if [[ -f /tmp/claude-wrote-files ]]; then
  WROTE_FILES=1
  rm -f /tmp/claude-wrote-files
fi

FEEDBACK_SIGNAL=0
if [[ "$WROTE_FILES" -eq 0 ]]; then
  PATTERN='\bdon.?t\b|\bstop doing\b|\bno,? (that|don.?t)\b|\binstead\b|\byes exactly\b|\bperfect,? keep\b|\bconfirmed\b|\bkeep doing that\b'
  USER_TURNS=$(tail -c 100000 "$TRANSCRIPT" 2>/dev/null | jq -r '
    select(.type == "user") | .message.content[]? |
    if type == "string" then . elif .type == "text" then .text else empty end
  ' 2>/dev/null | tail -20)
  if echo "$USER_TURNS" | grep -qiE "$PATTERN"; then
    FEEDBACK_SIGNAL=1
  fi
fi

[[ "$WROTE_FILES" -eq 0 && "$FEEDBACK_SIGNAL" -eq 0 ]] && exit 0

nohup python3 ~/.claude/helpers/stop_memory_extract.py "$TRANSCRIPT" \
    > /tmp/memory-extract.log 2>&1 &
disown

exit 0
