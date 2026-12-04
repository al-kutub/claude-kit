#!/bin/bash
# Read last tracked task; fall back to session generic message
TASK=""
if [ -f /tmp/claude-current-task.txt ]; then
  TASK=$(cat /tmp/claude-current-task.txt)
fi

MSG="${TASK:-Turn complete}"

CHANNEL=$(python3 -c "import json; print(json.load(open('$HOME/.claude/settings.json')).get('preferredNotifChannel',''))" 2>/dev/null)
# Stop fires on every turn end (loops, bg-task wakeups): ring once per 30s burst.
STAMP=/tmp/claude-notify-last
NOW=$(date +%s)
LAST=$(cat "$STAMP" 2>/dev/null || echo 0)
if [ "$CHANNEL" != "notifications_disabled" ] && [ $((NOW - LAST)) -ge 30 ]; then
  echo "$NOW" >"$STAMP"
  nohup afplay -v 2 /System/Library/Sounds/Ping.aiff >/dev/null 2>&1 &
  printf '\a'
  P=$(basename "$PWD")
  # hooks have no controlling tty: write to the parent claude process's tty
  T=$(ps -o tty= -p "${CLAUDE_PID:-$PPID}" 2>/dev/null | tr -d ' ')
  if [ "$TERM_PROGRAM" = ghostty ] && [ -n "$T" ] && [ "$T" != "??" ] && [ -w "/dev/$T" ]; then
    # OSC 777: Ghostty banner (click focuses this tab/split); Ghostty hides it while its window is focused.
    # No osascript fallback by design: it opens Script Editor and fires for headless sessions.
    printf '\e]777;notify;Claude - %s;%s\a' "$P" "$MSG" >"/dev/$T"
  fi
fi
