#!/usr/bin/env bash
# Undo claude-kit: restore every path it touched to its pre-install state.
# Files you changed after installing are saved aside first, never lost.
# Flags: --yes (no prompt)  --dry-run
set -eu
KIT=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/common.sh
. "$KIT/lib/common.sh"

YES=0 DRY=0
for a in "$@"; do
  case "$a" in
    --yes|-y) YES=1 ;; --dry-run) DRY=1 ;;
    -h|--help) sed -n '2,4p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "unknown flag: $a" ;;
  esac
done

[ -f "$MANIFEST" ] || { echo "Nothing to undo: no claude-kit install found in $CLAUDE_DIR."; exit 0; }
if [ $YES = 0 ] && [ $DRY = 0 ]; then
  ask "Remove claude-kit and restore your previous ~/.claude setup?" || { echo "Cancelled."; exit 0; }
fi

ASIDE="$BACKUP_ROOT/$(date +%Y%m%d-%H%M%S)-uninstall/at-uninstall"
run() { if [ $DRY = 1 ]; then echo "[dry-run] would $*"; else "$@"; fi; }

# Stop what a module started (each module.conf says how).
if [ -z "${CLAUDE_KIT_SKIP_CLI:-}" ]; then
  for m in $(manifest_lines module | cut -f2); do
    # shellcheck disable=SC1090
    u=$([ -f "$KIT/modules/$m/module.conf" ] && . "$KIT/modules/$m/module.conf" && printf '%s' "${UNDO:-}")
    [ -z "$u" ] && continue
    if [ $DRY = 1 ]; then echo "[dry-run] would stop $m"; else eval "$u" || die "could not stop $m (see above). Nothing was uninstalled; fix it and re-run."; fi
  done
fi

if [ -z "${CLAUDE_KIT_SKIP_CLI:-}" ] && command -v claude >/dev/null; then
  manifest_lines mcp | cut -f2 | while IFS= read -r n; do
    run claude mcp remove -s user "$n" >/dev/null 2>&1 || warn "could not remove MCP server $n"
  done
fi

CHANGED=""
# Reverse order so later changes are undone first.
UNDO=$(mktemp); trap 'rm -f "$UNDO"' EXIT
manifest_lines path | awk '{a[NR]=$0} END {for (i = NR; i > 0; i--) print a[i]}' >"$UNDO"
while IFS="$TAB" read -r _ p b h; do
  rel=${p#"$HOME"/}
  if { [ -e "$p" ] || [ -L "$p" ]; } && [ "$(hash_path "$p")" != "$h" ]; then
    CHANGED="$CHANGED  $p\n"
    run mkdir -p "$ASIDE/$(dirname "$rel")"
    run cp -pPR "$p" "$ASIDE/$rel"
  fi
  { [ -e "$p" ] || [ -L "$p" ]; } && run rm -rf "$p"
  if [ "$b" != "-" ]; then
    if [ -e "$b/$rel" ] || [ -L "$b/$rel" ]; then run cp -pPR "$b/$rel" "$p"
    else warn "backup copy missing: $b/$rel"; fi
  fi
done <"$UNDO"
DIRS=$(manifest_lines mkdir | cut -f2 | awk '{a[NR]=$0} END {for (i = NR; i > 0; i--) print a[i]}')
run rm -f "$MANIFEST"
printf '%s\n' "$DIRS" | while IFS= read -r d; do
  [ -n "$d" ] && [ -d "$d" ] && [ -z "$(ls -A "$d")" ] && run rmdir "$d"
  :
done

if [ -n "$CHANGED" ]; then
  printf 'These kit-managed files changed since install; your versions are saved in %s:\n%b' "$ASIDE" "$CHANGED"
fi
echo "claude-kit removed. Backups are kept in $BACKUP_ROOT. Restart Claude Code to load changes."
