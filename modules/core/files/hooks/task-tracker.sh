#!/bin/bash
# Captures current task from TaskUpdate/TaskCreate into temp file for stop notification
INPUT=$(cat)
TITLE=$(echo "$INPUT" | jq -r '.tool_input.title // .tool_input.description // empty' 2>/dev/null)
STATUS=$(echo "$INPUT" | jq -r '.tool_input.status // empty' 2>/dev/null)

if [ -n "$TITLE" ]; then
  echo "$TITLE" > /tmp/claude-current-task.txt
fi

# Clear on completed so stop hook knows it's done
if [ "$STATUS" = "completed" ]; then
  echo "✓ $TITLE" > /tmp/claude-current-task.txt
fi
