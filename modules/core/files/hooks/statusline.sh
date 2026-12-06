#!/bin/bash
# Caveman badge + remaining plan usage (session 5h / week 7d). Local only, costs no tokens.
IN=$(cat)
for f in "$HOME"/.claude/plugins/cache/caveman/caveman/*/hooks/caveman-statusline.sh; do
  [ -f "$f" ] && B="$f"
done
[ -n "$B" ] && bash "$B" <<<"$IN"

# rate_limits is absent before the first response / on non-subscription auth: then show nothing
# Each window may be absent on its own (Claude Code drops one once resets_at passes): handle separately
win() { jq -r --arg k "$1" '.rate_limits[$k] | select(.) | "\(.resets_at) \(.used_percentage)"' <<<"$IN" 2>/dev/null; }

# 20-cell bar (5% each, rounded up): dim slate = used, teal = left (coral when <20% left)
bar() {
  local n=$(( ($1 + 4) / 5 )) i out="" left=$'\033[38;2;86;182;194m'
  [ "$n" -gt 20 ] && n=20
  [ "$1" -gt 80 ] && left=$'\033[38;2;224;108;117m'
  for ((i = 0; i < 20; i++)); do
    if [ "$i" -lt "$n" ]; then out+=$'\033[38;2;59;66;82m█'; else out+="${left}█"; fi
  done
  printf '%s\033[0m' "$out"
}

seg() { # label, jq window key, date format
  local e u
  read -r e u <<<"$(win "$2")"
  [[ "$e" =~ ^[0-9]+$ && "$u" =~ ^[0-9]+(\.[0-9]+)?$ ]] || return
  u=${u%.*}
  local t
  if [ "$3" = left ]; then # countdown instead of a clock time
    local s=$((e - $(date +%s)))
    [ "$s" -lt 0 ] && s=0
    t="$((s / 3600))h $((s % 3600 / 60))m"
  else
    t=$(date -r "$e" "$3")
  fi
  printf '%s %s %s %s%% left' "$1" "$t" "$(bar "$u")" "$((100 - u))"
}

A=$(seg "H5 -" five_hour left)
B2=$(seg "W -" seven_day '+%a %-I:%M %p')
[ -n "$A" ] && printf ' %s' "$A"
[ -n "$A" ] && [ -n "$B2" ] && printf ' |'
[ -n "$B2" ] && printf ' %s' "$B2"
exit 0
