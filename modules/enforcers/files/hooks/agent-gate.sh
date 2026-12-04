#!/bin/bash
# PreToolUse(Agent): ask before any Opus spawn, and before the 4th+ agent in a session.
in=$(cat)
ask() { jq -nc --arg r "$1" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"ask",permissionDecisionReason:$r}}'; exit 0; }
jq -e '(.tool_input.model // "") | test("opus"; "i")' <<<"$in" >/dev/null && ask "Opus subagent needs explicit approval (token cost)."
sid=$(jq -r '.session_id // empty' <<<"$in"); [ -z "$sid" ] && exit 0
f=/tmp/claude-agent-count-$sid
n=$(( $(cat "$f" 2>/dev/null || echo 0) + 1 )); echo "$n" >"$f"
[ "$n" -gt 3 ] && ask "Agent #$n this session. Each spawn costs ~41k tokens: batch the remaining work into ONE agent."
exit 0
