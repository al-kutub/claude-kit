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

have_tty() { { : <"$TTY"; } 2>/dev/null; }
# ask "<question>" -> 0 on y/yes. No tty -> no.
ask() {
  have_tty || return 1
  local a; printf '%s [y/N] ' "$1" >"$TTY"; read -r a <"$TTY" || return 1
  case "$a" in y|Y|yes|YES) return 0 ;; esac; return 1
}

# Fingerprint of a path's current state: L:<target> | F:<sha> | D:<sha of listing> | -
hash_path() {
  if [ -L "$1" ]; then printf 'L:%s' "$(readlink "$1")"
  elif [ -f "$1" ]; then printf 'F:%s' "$(shasum -a 256 <"$1" | cut -c1-64)"
  elif [ -d "$1" ]; then printf 'D:%s' "$( (cd "$1" && find . -type f -exec shasum -a 256 {} + | LC_ALL=C sort) | shasum -a 256 | cut -c1-64)"
  else printf -- '-'; fi
}

manifest_lines() { [ -f "$MANIFEST" ] && awk -F'\t' -v k="$1" '$1 == k' "$MANIFEST"; return 0; }
