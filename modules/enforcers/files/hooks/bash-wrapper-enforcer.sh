#!/usr/bin/env bash
# PreToolUse(Bash): deny raw noisy commands that have a token-saving wrapper.
#
# Rules are data: ~/.claude/claude-kit-rules/*.rules, one per line:
#   <required-binary><TAB><ERE matched against each command segment><TAB><message>
# Each installed module ships its own rules file. A rule only fires when its
# required binary is on PATH, so a missing wrapper never blocks anything.
#
# `rtk proxy <cmd>` is a raw passthrough: its payload is re-checked so proxying
# does not launder a banned command.

set -u

RULES_DIR="${CLAUDE_KIT_RULES_DIR:-$HOME/.claude/claude-kit-rules}"
CMD=$(jq -r '.tool_input.command // empty' 2>/dev/null)
[ -z "$CMD" ] && exit 0
ls "$RULES_DIR"/*.rules >/dev/null 2>&1 || exit 0

deny() {
  jq -n --arg r "$1" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
  exit 0
}

# Prints the message of the first matching rule whose binary exists; empty otherwise.
violation_for() {
  local seg="$1" need re msg
  cat "$RULES_DIR"/*.rules | while IFS="$(printf '\t')" read -r need re msg; do
    case "$need" in ''|'#'*) continue ;; esac
    command -v "$need" >/dev/null 2>&1 || continue
    if printf '%s\n' "$seg" | grep -qE -- "$re"; then
      printf '%s\n' "$msg"
      break
    fi
  done
}

# Check every segment of a && / || / ; chain, with and without its leading VAR=val prefixes.
while IFS= read -r SEG; do
  RAW=$(printf '%s\n' "$SEG" | sed -E 's/^[[:space:]]+//')
  SEG=$(printf '%s\n' "$RAW" | sed -E 's/^([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]+[[:space:]]+)+//')
  [ -z "$SEG" ] && continue
  MSG=$(violation_for "$SEG")
  # The stripped prefix can carry the risk too (BWS_SERVER_URL=... before a helper).
  [ -z "$MSG" ] && [ "$RAW" != "$SEG" ] && MSG=$(violation_for "$RAW")
  [ -n "$MSG" ] && deny "$MSG"
  if printf '%s\n' "$SEG" | grep -qE '^rtk[[:space:]]+proxy[[:space:]]+'; then
    INNER=$(printf '%s\n' "$SEG" | sed -E 's/^rtk[[:space:]]+proxy[[:space:]]+//')
    MSG=$(violation_for "$INNER")
    [ -n "$MSG" ] && deny "'$INNER' inside 'rtk proxy' is still the raw command. $MSG"
  fi
done <<EOF
$(printf '%s\n' "$CMD" | awk '{gsub(/&&|\|\||;/, "\n")} 1')
EOF

exit 0
