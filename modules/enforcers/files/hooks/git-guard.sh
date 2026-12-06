#!/usr/bin/env bash
# PreToolUse(Bash): for git commit/push and gh pr create/edit only:
#   1. deny commit/push while on main/master, and pushes that target main/master
#   2. deny commit messages / PR bodies carrying Claude attribution
# Other commands pass untouched, so text like "claude.ai" elsewhere never trips it.
# Limit: messages read from a file (-F / --body-file) are not inspected.

set -u

CMD=$(jq -r '.tool_input.command // empty' 2>/dev/null)
[ -z "$CMD" ] && exit 0

deny() {
  jq -n --arg r "$1" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
  exit 0
}
unquote() { printf '%s' "$1" | sed -E "s/^['\"]//; s/['\"]$//"; }
on_main() { # dir -> 0 if that repo's current branch is main/master (works before the first commit too)
  case "$(git -C "$1" symbolic-ref --short HEAD 2>/dev/null)" in main|master) return 0 ;; esac; return 1
}

WD=. COMMIT=0 PR=0
while IFS= read -r SEG; do
  SEG=$(printf '%s\n' "$SEG" | sed -E 's/^[[:space:]]+//; s/^rtk[[:space:]]+(proxy[[:space:]]+)?//; s/^([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)+//')
  case "$SEG" in
    cd\ *) WD=$(unquote "$(printf '%s' "${SEG#cd }" | sed -E 's/[[:space:]]+$//')"); continue ;;
    gh\ *) printf '%s\n' "$SEG" | grep -qE '^gh[[:space:]]+pr[[:space:]]+(create|edit)([[:space:]]|$)' && PR=1; continue ;;
    git\ *) ;;
    *) continue ;;
  esac
  # Peel git's global options (-C dir, -c k=v, --long[=v]) to reach the subcommand.
  DIR="$WD" REST=${SEG#git}
  while :; do
    REST=$(printf '%s' "$REST" | sed -E 's/^[[:space:]]+//')
    case "$REST" in
      -C\ *) REST=${REST#-C }; a=${REST%%[[:space:]]*}; REST=${REST#"$a"}; a=$(unquote "$a")
             case "$a" in /*) DIR="$a" ;; *) DIR="$DIR/$a" ;; esac ;;
      -c\ *) REST=${REST#-c }; a=${REST%%[[:space:]]*}; REST=${REST#"$a"} ;;
      -*) a=${REST%%[[:space:]]*}; REST=${REST#"$a"} ;;
      *) break ;;
    esac
  done
  SUB=${REST%%[[:space:]]*}
  case "$SUB" in
    commit) COMMIT=1
      on_main "$DIR" && deny "Direct commit to main/master is blocked. Create a feature branch first: git checkout -b feat/<name>" ;;
    push)
      on_main "$DIR" && deny "Push from main/master is blocked. Create a feature branch and open a PR."
      printf ' %s ' "${REST#push}" | grep -qE '[[:space:]:+](refs/heads/)?(main|master)[[:space:]]' &&
        deny "Pushing to main/master is blocked. Push your feature branch and open a PR." ;;
  esac
done <<EOF
$(printf '%s\n' "$CMD" | awk '{gsub(/&&|\|\||;/, "\n")} 1')
EOF

if [ "$COMMIT$PR" != 00 ] && printf '%s\n' "$CMD" | grep -qiE 'co-authored-by:.*claude|claude-session:|claude\.ai/code|generated with \[?claude code'; then
  deny "Claude attribution found in the commit message / PR body. Remove Co-Authored-By: Claude, Claude-Session:, claude.ai/code links and 'Generated with Claude Code' lines."
fi

exit 0
