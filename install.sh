#!/usr/bin/env bash
# claude-kit installer.
#   curl -fsSL https://raw.githubusercontent.com/al-kutub/claude-kit/main/install.sh | bash
#   curl -fsSL .../install.sh | bash -s -- --modules rtk,memory --yes
# Flags: --modules a,b (added to core+enforcers)  --without a,b  --yes  --dry-run  -h
set -Eeu

REPO_URL="${CLAUDE_KIT_REPO:-https://github.com/al-kutub/claude-kit.git}"

# Piped from curl: fetch the kit into ~/.claude-kit, then run the real copy.
SRC="${BASH_SOURCE[0]:-}"
if [ -z "$SRC" ] || [ ! -f "$SRC" ] || [ ! -d "$(dirname "$SRC")/modules" ]; then
  KIT_DIR="${KIT_DIR:-$HOME/.claude-kit}"
  case " $* " in *" --dry-run "*) [ -d "$KIT_DIR/.git" ] || KIT_DIR="$(mktemp -d)/claude-kit" ;; esac
  command -v git >/dev/null || { echo "error: git is required (run: xcode-select --install)" >&2; exit 1; }
  if [ -e "$KIT_DIR" ] && [ ! -d "$KIT_DIR/.git" ]; then
    echo "error: $KIT_DIR exists but is not a claude-kit clone. Move it aside and re-run. Nothing changed." >&2; exit 1
  elif [ -d "$KIT_DIR/.git" ]; then
    case " $* " in *" --dry-run "*) ;; *) git -C "$KIT_DIR" pull -q --ff-only || { echo "error: could not update $KIT_DIR (network?). Nothing changed." >&2; exit 1; } ;; esac
  else
    rm -rf "$KIT_DIR.partial"
    git clone -q --depth 1 "$REPO_URL" "$KIT_DIR.partial" || { echo "error: could not download claude-kit (network?). Nothing changed." >&2; exit 1; }
    mv "$KIT_DIR.partial" "$KIT_DIR"
  fi
  exec bash "$KIT_DIR/install.sh" "$@"
fi

KIT=$(cd "$(dirname "$SRC")" && pwd)
# shellcheck source=lib/common.sh
. "$KIT/lib/common.sh"

ORDER="core enforcers rtk pnpm dotnet memory semble wigolo firecrawl-local chrome-devtools plugins-extra dotfiles-autocommit"
WANT="" WITHOUT="" YES=0 DRY=0
usage() { sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//'; printf '\nModules:\n'; for m in $ORDER; do printf '  %-20s %s\n' "$m" "$(conf "$m" ABOUT)"; done; }
# shellcheck disable=SC1090
conf() { ( . "$KIT/modules/$1/module.conf"; eval "printf '%s' \"\${$2:-}\"" ); }
in_list() { case " $2 " in *" $1 "*) return 0 ;; esac; return 1; }

while [ $# -gt 0 ]; do
  case "$1" in
    --modules) WANT=$(printf '%s' "${2:?--modules needs a list}" | tr ',' ' '); shift 2 ;;
    --without) WITHOUT=$(printf '%s' "${2:?--without needs a list}" | tr ',' ' '); shift 2 ;;
    --yes|-y) YES=1; shift ;;
    --dry-run) DRY=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown flag: $1 (see --help)" ;;
  esac
done
for m in $WANT $WITHOUT; do in_list "$m" "$ORDER" || die "unknown module: $m (see --help)"; done

bold "claude-kit installer. Backing up your current setup first."
[ "$(uname)" = Darwin ] || warn "claude-kit targets macOS; continuing anyway."
command -v jq >/dev/null || die "jq is required. Install Homebrew (https://brew.sh) then: brew install jq"
SETTINGS="$CLAUDE_DIR/settings.json"
if [ -e "$SETTINGS" ] && ! jq empty "$SETTINGS" 2>/dev/null; then
  die "$SETTINGS is not valid JSON. Fix it first; nothing was changed."
fi

# ---- choose modules ----
PREV=$(manifest_lines module | cut -f2 | tr '\n' ' ')
# Start from defaults (or what an earlier run installed); --modules adds, --without removes.
if [ -n "$PREV" ]; then SEL="$PREV"
else SEL=""; for m in $ORDER; do [ "$(conf "$m" DEFAULT)" = 1 ] && SEL="$SEL $m"; done
fi
SEL="$SEL $WANT"
missing_for() { local d b out=""; for d in $(conf "$1" DEPS); do b=${d%%:*}; command -v "$b" >/dev/null || out="$out $b"; done; printf '%s' "${out# }"; }
choose() { # CHOSEN from SEL; previously installed modules stay (removing one = uninstall + reinstall)
  local m; for m in $PREV; do in_list "$m" "$SEL" || SEL="$SEL $m"; done
  CHOSEN=""; for m in $ORDER; do in_list "$m" "$SEL" && ! { in_list "$m" "$WITHOUT" && [ "$m" != core ]; } && CHOSEN="$CHOSEN $m"; done
  return 0
}
if [ -z "$WANT" ] && [ $YES = 0 ] && have_tty; then
  TOTAL=0; for m in $ORDER; do [ "$m" = core ] || TOTAL=$((TOTAL + 1)); done
  say ""; say "claude-kit setup: $TOTAL optional modules, one question each. Enter accepts the default shown in capitals."
  say "core (CLAUDE.md habits, statusline, hooks, skills) is always installed."
  while :; do
    n=0
    for m in $ORDER; do
      [ "$m" = core ] && continue; n=$((n + 1))
      say ""; say "[$n/$TOTAL] $m"; say "    $(conf "$m" ABOUT)"
      x=$(missing_for "$m"); [ -n "$x" ] && say "    needs: $x (not installed; you can install it with Homebrew next)"
      if in_list "$m" "$WITHOUT"; then say "    skipped (--without)"; continue; fi
      if in_list "$m" "$PREV"; then say "    already installed, kept"; continue; fi
      d=n; in_list "$m" "$SEL" && d=y
      if ask "    Install $m?" $d; then in_list "$m" "$SEL" || SEL="$SEL $m"
      else SEL=$(printf ' %s ' "$SEL" | sed "s/ $m / /"); fi
    done
    choose; say ""; say "You selected:"
    for m in $CHOSEN; do x=$(missing_for "$m"); say "  + $m$([ -n "$x" ] && printf '  (needs %s, not installed)' "$x")"; done
    ask "Continue with these modules?" y && break
    say "Starting over (your last answers are the new defaults)."
  done
fi
choose

# ---- prerequisites ----
formula() { local d; for d in $(conf "$1" DEPS); do [ "${d%%:*}" = "$2" ] && { printf '%s' "${d#*:}"; return; }; done; }
MISS="" FORMULAS=""
for m in $CHOSEN; do for b in $(missing_for "$m"); do in_list "$b" "$MISS" || { MISS="$MISS $b"; FORMULAS="$FORMULAS $(formula "$m" "$b")"; }; done; done
if [ -n "$MISS" ]; then
  if ! command -v brew >/dev/null; then
    warn "Missing:$MISS. Homebrew not found: install it from https://brew.sh, then: brew install$FORMULAS"
  elif [ $DRY = 0 ] && [ $YES = 0 ] && ask "Missing:$MISS. Run now: brew install$FORMULAS (before the final confirmation) ?" y; then
    # shellcheck disable=SC2086
    if brew install $FORMULAS; then BREWED=" Homebrew packages installed above were kept:$FORMULAS."; else warn "brew install failed"; fi
  else
    echo "Missing:$MISS. To add them later: brew install$FORMULAS"
  fi
fi
MODS="" SKIPPED=""
for m in $CHOSEN; do
  x=$(missing_for "$m"); if [ -n "$x" ]; then SKIPPED="$SKIPPED  $m (needs $x)\n"; else MODS="$MODS $m"; fi
done
in_list core "$MODS" || die "core needs: $(missing_for core)"

# ---- plan (nothing written yet) ----
STAGE=$(mktemp -d); trap 'rm -rf "$STAGE"' EXIT
PLAN="$STAGE/plan"; : >"$PLAN"
plan() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" >>"$PLAN"; }
managed() { manifest_lines path | cut -f2 | grep -qxF "$1"; }
ADOPT="$STAGE/adopt"; : >"$ADOPT"
# Already correct, but missing from the record (e.g. manifest deleted): track it so uninstall removes it.
link_or_adopt() {
  if [ "$(readlink "$1" 2>/dev/null)" = "$2" ]; then managed "$1" || echo "$1" >>"$ADOPT"
  else plan link "$1" "$2"; fi
}

for m in $MODS; do
  F="$KIT/modules/$m/files"
  if [ -d "$F" ]; then
    for d in "$F"/*/; do d=${d%/}; for e in "$d"/*; do [ -e "$e" ] || continue
      t="$CLAUDE_DIR/$(basename "$d")/$(basename "$e")"
      link_or_adopt "$t" "$e"
    done; done
  fi
  for e in "$KIT/modules/$m/bin"/*.sh; do [ -e "$e" ] || continue
    t="$HOME/.local/bin/$(basename "$e" .sh)"
    link_or_adopt "$t" "$e"
  done
done

# settings.json: kit keys only fill gaps; user values win; hooks deduped by (event, matcher, command)
set --; for m in $MODS; do [ -f "$KIT/modules/$m/settings.json" ] && set -- "$@" "$KIT/modules/$m/settings.json"; done
CUR="$STAGE/cur.json"; if [ -f "$SETTINGS" ]; then cp "$SETTINGS" "$CUR"; else echo '{}' >"$CUR"; fi
jq -s '
  def kmerge($f): if (type == "object") and ($f | type) == "object"
    then reduce ($f | keys_unsorted[]) as $k (.; if has($k) then .[$k] |= kmerge($f[$k]) else .[$k] = $f[$k] end)
    else . end;
  def addhooks($f): reduce ($f | to_entries[]) as $e (.; reduce $e.value[] as $m (.; reduce $m.hooks[] as $h (.;
    if any((.[$e.key] // [])[]; (.matcher // "") == ($m.matcher // "") and any(.hooks[]?; .command == $h.command)) then .
    else .[$e.key] = ((.[$e.key] // []) + [($m | del(.hooks)) + {hooks: [$h]}]) end)));
  reduce .[1:][] as $f (.[0]; kmerge($f | del(.hooks)) | if $f.hooks then .hooks = ((.hooks // {}) | addhooks($f.hooks)) else . end)
' "$CUR" "$@" >"$STAGE/settings.json"
jq empty "$STAGE/settings.json"
if [ ! -f "$SETTINGS" ] || ! cmp -s "$STAGE/settings.json" "$SETTINGS"; then plan write "$SETTINGS" "$STAGE/settings.json"; fi
KIT_SL=$(jq -r '.statusLine.command' "$KIT/modules/core/settings.json")
GOT_SL=$(jq -r '.statusLine.command // ""' "$STAGE/settings.json")
[ "$GOT_SL" = "$KIT_SL" ] || NOTE_SL="Kept your statusLine ($GOT_SL). Kit statusLine: set \"statusLine.command\" to \"$KIT_SL\"."

# CLAUDE.md = kit core + module snippets + @CLAUDE.local.md (your own rules, never overwritten)
MARK="<!-- Generated by claude-kit. Edit CLAUDE.local.md instead: this file is rebuilt on every install. -->"
CMD_MD="$CLAUDE_DIR/CLAUDE.md" LOCAL_MD="$CLAUDE_DIR/CLAUDE.local.md"
{ echo "$MARK"; echo; for m in $MODS; do [ -f "$KIT/modules/$m/CLAUDE.md" ] && { cat "$KIT/modules/$m/CLAUDE.md"; echo; echo "---"; echo; }; done; echo "@CLAUDE.local.md"; } >"$STAGE/CLAUDE.md"
if [ -f "$CMD_MD" ] && [ "$(head -1 "$CMD_MD")" != "$MARK" ]; then
  { [ -f "$LOCAL_MD" ] && { cat "$LOCAL_MD"; echo; }; cat "$CMD_MD"; } >"$STAGE/CLAUDE.local.md"
  plan write "$LOCAL_MD" "$STAGE/CLAUDE.local.md"
elif [ ! -e "$LOCAL_MD" ]; then
  echo "# Your own Claude Code rules (imported by CLAUDE.md, kept across claude-kit updates)" >"$STAGE/CLAUDE.local.md"
  plan write "$LOCAL_MD" "$STAGE/CLAUDE.local.md"
fi
if cmp -s "$STAGE/CLAUDE.md" "$CMD_MD" 2>/dev/null; then managed "$CMD_MD" || echo "$CMD_MD" >>"$ADOPT"
else plan write "$CMD_MD" "$STAGE/CLAUDE.md"; fi
[ -s "$ADOPT" ] && NOTE_ADOPT="No install record found for some kit files; they are now tracked (uninstall removes them, their pre-install state is unknown)."

# ---- review ----
cli_on() { [ -z "${CLAUDE_KIT_SKIP_CLI:-}" ] && command -v claude >/dev/null; }
show_plan() { # $1 = prefix for each line; remaining args = settings fragments
  local pre="$1"; shift
  while IFS="$TAB" read -r k t s; do
    if [ "$k" = link ]; then x="link $t -> $s"; else x="write $t"; fi
    { [ -e "$t" ] || [ -L "$t" ]; } && x="$x (current file backed up first)"
    echo "${pre}would $x"
  done <"$PLAN"
  for m in $MODS; do n=$(conf "$m" MCP_NAME); [ -n "$n" ] && echo "${pre}would add MCP server $n (user scope)"; done
  if cli_on; then
    jq -r '.enabledPlugins // {} | to_entries[] | select(.value == true) | .key' "$@" | while read -r q; do echo "${pre}would install plugin $q (if missing)"; done
    for m in $MODS; do q=$(conf "$m" POST); [ -n "$q" ] && echo "${pre}would run setup: $q"; done
  fi
  printf 'Modules: %s\n' "${MODS# }"; [ -n "$SKIPPED" ] && printf 'Skipped:\n%b' "$SKIPPED"
  return 0
}
if [ $DRY = 1 ]; then
  [ -s "$PLAN" ] || echo "Nothing to change."
  show_plan "[dry-run] " "$@"
  exit 0
fi
# Interactive runs see the full plan and must approve it; --yes or no terminal skips this.
if [ $YES = 0 ] && have_tty; then
  PLANTXT=$(show_plan "  " "$@")
  if [ -s "$PLAN" ] || printf '%s\n' "$PLANTXT" | awk '/would /{f=1} END{exit !f}'; then
    say ""; say "Planned changes (your current files are backed up first, undo: $KIT/uninstall.sh):"
    say "$PLANTXT"
    ask "Apply these changes?" y || { echo "Cancelled. Nothing changed in ~/.claude.${BREWED:-}"; exit 0; }
  fi
fi

# ---- apply ----
# Every change is recorded in the manifest (hash "?") before it is made, so a crash mid-way stays undoable.
BK=""
on_fail() { echo; bold "Install stopped before finishing. Undo what was done: $KIT/uninstall.sh"; [ -n "$BK" ] && bold "Backup saved: $BK/"; }
trap 'on_fail' ERR
: >"$STAGE/touched"
mkdir_tracked() { # mkdir -p that records each directory it creates, top-down
  local d="$1" list=""
  while [ ! -d "$d" ]; do list="$d
$list"; d=$(dirname "$d"); done
  printf '%s' "$list" | while IFS= read -r d; do
    [ -n "$d" ] && mkdir "$d" && printf 'mkdir\t%s\n' "$d" >>"$MANIFEST"
  done
}
[ -d "$CLAUDE_DIR" ] && [ -n "$(ls -A "$CLAUDE_DIR")" ] || EMPTY_BEFORE=1
mkdir_tracked "$CLAUDE_DIR"
while IFS= read -r p; do printf 'path\t%s\t-\t?\n' "$p" >>"$MANIFEST"; echo "$p" >>"$STAGE/touched"; done <"$ADOPT"

if [ -s "$PLAN" ]; then
  BK="$BACKUP_ROOT/$(date +%Y%m%d-%H%M%S)"; [ -e "$BK" ] && BK="$BK-$$"
  mkdir -p "$BK"
  [ -n "${EMPTY_BEFORE:-}" ] && echo "Nothing to back up (no existing ~/.claude)."
  bold "Backup saved: $BK/  (undo: $KIT/uninstall.sh)"
fi

REPLACED=""
while IFS="$TAB" read -r k t s; do
  prev=$(manifest_lines path | awk -F'\t' -v p="$t" '$2 == p {print $3; exit}')
  exists=0; { [ -e "$t" ] || [ -L "$t" ]; } && exists=1
  [ -z "$prev" ] && { if [ $exists = 1 ]; then prev="$BK"; else prev="-"; fi; }
  printf 'path\t%s\t%s\t?\n' "$t" "$prev" >>"$MANIFEST"; echo "$t" >>"$STAGE/touched"
  if [ $exists = 1 ]; then
    rel=${t#"$HOME"/}; mkdir -p "$BK/$(dirname "$rel")"
    if [ "$k" = link ]; then mv "$t" "$BK/$rel"; REPLACED="$REPLACED  $t\n"
    else cp -pPR "$t" "$BK/$rel"; fi
  fi
  mkdir_tracked "$(dirname "$t")"
  if [ "$k" = link ]; then ln -s "$s" "$t"
  else cp "$s" "$t.claude-kit.tmp"; mv "$t.claude-kit.tmp" "$t"; fi
done <"$PLAN"

# MCP servers + plugins go through the claude CLI (best effort: a failure skips that item only)
MCPS=""
if [ -z "${CLAUDE_KIT_SKIP_CLI:-}" ] && command -v claude >/dev/null; then
  for m in $MODS; do
    n=$(conf "$m" MCP_NAME); [ -n "$n" ] || continue
    if claude mcp get "$n" >/dev/null 2>&1; then :
    elif eval "claude mcp add -s user $(conf "$m" MCP_ADD)" >/dev/null 2>&1; then MCPS="$MCPS $n"
    else warn "could not add MCP server $n"; fi
  done
  jq -r '.extraKnownMarketplaces // {} | to_entries[] | .value.source.repo // .value.source.url // empty' "$@" | while read -r r; do
    claude plugin marketplace add "$r" >/dev/null 2>&1 || true; done
  jq -r '.enabledPlugins // {} | to_entries[] | select(.value == true) | .key' "$@" | while read -r p; do
    claude plugin install "$p" >/dev/null 2>&1 || warn "could not install plugin $p (marketplace unreachable?)"; done
  for m in $MODS; do p=$(conf "$m" POST); [ -n "$p" ] && { eval "$p" >/dev/null 2>&1 || warn "$m setup step failed: $p"; }; done
elif [ -z "${CLAUDE_KIT_SKIP_CLI:-}" ]; then
  warn "claude CLI not found: plugins install on next Claude Code start; MCP servers skipped. Re-run after installing Claude Code."
fi

# Finalize: first line per path keeps its original backup; only paths written this run get a fresh hash,
# so edits made between runs still count as "changed since install" at uninstall.
{
  manifest_lines mkdir; manifest_lines mcp
  for n in $MCPS; do printf 'mcp\t%s\n' "$n"; done
  for m in $MODS; do printf 'module\t%s\n' "$m"; done
  manifest_lines path | awk -F'\t' '!seen[$2]++' | while IFS="$TAB" read -r _ p b h; do
    grep -qxF "$p" "$STAGE/touched" && h=$(hash_path "$p")
    printf 'path\t%s\t%s\t%s\n' "$p" "$b" "$h"
  done
} | awk '!seen[$0]++' >"$STAGE/manifest.final"
cmp -s "$STAGE/manifest.final" "$MANIFEST" 2>/dev/null || cp "$STAGE/manifest.final" "$MANIFEST"
trap - ERR

# ---- summary ----
echo
[ -s "$PLAN" ] || echo "Nothing to change: already up to date."
printf 'Installed modules: %s\n' "${MODS# }"
[ -n "$SKIPPED" ] && printf 'Skipped:\n%b' "$SKIPPED"
[ -n "$REPLACED" ] && printf 'Replaced (originals in backup):\n%b' "$REPLACED"
[ -n "${NOTE_SL:-}" ] && echo "$NOTE_SL"
[ -n "${NOTE_ADOPT:-}" ] && echo "$NOTE_ADOPT"
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) [ -d "$HOME/.local/bin" ] && echo "Add wrappers to PATH: echo 'export PATH=\"\$HOME/.local/bin:\$PATH\"' >> ~/.zshrc" ;; esac
[ -n "$BK" ] && bold "Backup saved: $BK/  (undo: $KIT/uninstall.sh)"
bold "Restart Claude Code to load changes."
