# Shared by install.sh and uninstall.sh. Bash 3.2 compatible (macOS default).
# shellcheck shell=bash disable=SC2034

CLAUDE_DIR="$HOME/.claude"
BACKUP_ROOT="$HOME/.claude-backups"
# One line per change, tab-separated:
#   path  <abs path> <backup dir or -> <hash after install>   (pre-install state lives in backup; - = was absent)
#   mkdir <abs dir>                                           (created by the kit, removed if empty)
#   mcp   <name>                                              (user-scope MCP server added by the kit)
#   module <name>                                             (installed module)
MANIFEST="$CLAUDE_DIR/claude-kit-manifest"
TAB=$(printf '\t')
TTY="${CLAUDE_KIT_TTY:-/dev/tty}"

bold() { printf '\033[1m%s\033[0m\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die()  { printf 'error: %s\n' "$*" >&2; exit 1; }

TTY_OUT="${CLAUDE_KIT_TTY_OUT:-$TTY}"
[ -f "$TTY" ] && [ -z "${CLAUDE_KIT_TTY_OUT:-}" ] && TTY_OUT=/dev/null  # never write prompts into an answers file
have_tty() { { : <"$TTY"; } 2>/dev/null; }
say() { printf '%s\n' "$*" >>"$TTY_OUT"; }
# Opened once on fd 3 so a scripted answers file is read line by line.
tty_open() { have_tty && { [ -n "${TTY_OPEN:-}" ] || { exec 3<"$TTY"; TTY_OPEN=1; }; }; }
tty_read() { # tty_read <prompt> -> $REPLY; 1 on EOF
  tty_open || return 1
  printf '%s' "$1" >>"$TTY_OUT"; read -r REPLY <&3
}
# ask "<question>" [default y|n] -> 0 on yes. Re-asks on junk; no tty or EOF -> no (safe).
ask() {
  local d="${2:-n}" hint="[y/N]"; [ "$d" = y ] && hint="[Y/n]"
  while tty_read "$1 $hint " || { have_tty && { say "Input ended. Cancelled, nothing changed."; exit 0; }; false; }; do
    case "$REPLY" in
      y|Y|yes|YES) return 0 ;; n|N|no|NO) return 1 ;;
      "") [ "$d" = y ] && return 0; return 1 ;;
    esac
    say "Please answer y or n."
  done
  return 1
}

# Fingerprint of a path's current state: L:<target> | F:<sha> | D:<sha of listing> | -
hash_path() {
  if [ -L "$1" ]; then printf 'L:%s' "$(readlink "$1")"
  elif [ -f "$1" ]; then printf 'F:%s' "$(shasum -a 256 <"$1" | cut -c1-64)"
  elif [ -d "$1" ]; then printf 'D:%s' "$( (cd "$1" && find . -type f -exec shasum -a 256 {} + | LC_ALL=C sort) | shasum -a 256 | cut -c1-64)"
  else printf -- '-'; fi
}

manifest_lines() { [ -f "$MANIFEST" ] && awk -F'\t' -v k="$1" '$1 == k' "$MANIFEST"; return 0; }
