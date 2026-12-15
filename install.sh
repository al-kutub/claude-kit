#!/usr/bin/env bash
# claude-kit installer.
#   curl -fsSL https://raw.githubusercontent.com/al-kutub/claude-kit/main/install.sh | bash
#   curl -fsSL .../install.sh | bash -s -- --modules rtk,memory --yes
# Flags: --modules a,b (added to core+enforcers)  --without a,b  --git-name N  --git-email E  --yes  --dry-run  -h
set -Eeu

REPO_URL="${CLAUDE_KIT_REPO:-https://github.com/al-kutub/claude-kit.git}"

# Piped from curl: fetch the kit into ~/.claude-kit, then run the real copy.
SRC="${BASH_SOURCE[0]:-}"
if [ -z "$SRC" ] || [ ! -f "$SRC" ] || [ ! -d "$(dirname "$SRC")/modules" ]; then
  KIT_DIR="${KIT_DIR:-$HOME/.claude-kit}"
  case " $* " in *" --dry-run "*) [ -d "$KIT_DIR/.git" ] || KIT_DIR="$(mktemp -d)/claude-kit" ;; esac
  # macOS ships a git stub that only works once the Command Line Tools are installed.
  if [ "$(uname)" = Darwin ] && ! xcode-select -p >/dev/null 2>&1; then
    case " $* " in *" --dry-run "*) ;; *) xcode-select --install 2>/dev/null ;; esac
    echo "error: Apple's Command Line Tools are needed. Finish the install window that opened, then re-run." >&2; exit 1
  fi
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

ORDER="core enforcers rtk pnpm dotnet memory semble wigolo firecrawl-local chrome-devtools plugins-extra dotfiles-autocommit secrets bws github"
WANT="" WITHOUT="" YES=0 DRY=0 GIT_NAME="" GIT_EMAIL=""
usage() { sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//'; printf '\nModules:\n'; for m in $ORDER; do printf '  %-20s %s\n' "$m" "$(conf "$m" ABOUT)"; done; }
# shellcheck disable=SC1090
conf() { ( . "$KIT/modules/$1/module.conf"; eval "printf '%s' \"\${$2:-}\"" ); }
in_list() { case " $2 " in *" $1 "*) return 0 ;; esac; return 1; }

while [ $# -gt 0 ]; do
  case "$1" in
    --modules) WANT=$(printf '%s' "${2:?--modules needs a list}" | tr ',' ' '); shift 2 ;;
    --without) WITHOUT=$(printf '%s' "${2:?--without needs a list}" | tr ',' ' '); shift 2 ;;
    --git-name) GIT_NAME=${2:?--git-name needs a value}; shift 2 ;;
    --git-email) GIT_EMAIL=${2:?--git-email needs a value}; shift 2 ;;
    --yes|-y) YES=1; shift ;;
    --dry-run) DRY=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown flag: $1 (see --help)" ;;
  esac
done
for m in $WANT $WITHOUT; do in_list "$m" "$ORDER" || die "unknown module: $m (see --help)"; done

bold "claude-kit installer. Backing up your current setup first."
[ "$(uname)" = Darwin ] || warn "claude-kit targets macOS; continuing anyway."
SETTINGS="$CLAUDE_DIR/settings.json"
check_settings() {
  if command -v jq >/dev/null && [ -e "$SETTINGS" ] && ! jq empty "$SETTINGS" 2>/dev/null; then
    die "$SETTINGS is not valid JSON. Fix it first; nothing was changed."
  fi
}
check_settings

# ---- choose modules ----
PREV=$(manifest_lines module | cut -f2 | tr '\n' ' ')
# Start from the defaults plus what an earlier run installed; --modules adds, --without removes.
INTERACTIVE=0; [ $YES = 0 ] && have_tty && INTERACTIVE=1
# Defaults are on for a first run and in the menu; a --yes re-run must not install what the user declined.
SEL="$PREV"
if [ -z "$PREV" ] || [ $INTERACTIVE = 1 ]; then
  for m in $ORDER; do [ "$(conf "$m" DEFAULT)" = 1 ] && ! in_list "$m" "$SEL" && SEL="$SEL $m"; done
fi
for m in $WANT; do case " $SEL " in *" $m "*) ;; *) SEL="$SEL $m" ;; esac; done
have() { case "$1" in /*) [ -e "$1" ] ;; *) command -v "$1" >/dev/null ;; esac; } # a /path is an app, anything else a command
missing_for() { local d b out=""; for d in $(conf "$1" DEPS); do b=${d%%:*}; have "$b" || out="$out $b"; done; printf '%s' "${out# }"; }
choose() { # CHOSEN from SEL; previously installed modules stay (removing one = uninstall + reinstall)
  local m; for m in $PREV; do in_list "$m" "$SEL" || SEL="$SEL $m"; done
  CHOSEN=""; for m in $ORDER; do in_list "$m" "$SEL" && ! { in_list "$m" "$WITHOUT" && [ "$m" != core ]; } && CHOSEN="$CHOSEN $m"; done
  return 0
}

# Homebrew installed but not on PATH yet (fresh install): appended, so the user's PATH still wins.
brew_path() {
  local d; command -v brew >/dev/null && return 0
  for d in ${CLAUDE_KIT_BREW_DIRS-/opt/homebrew/bin /usr/local/bin}; do [ -x "$d/brew" ] && PATH="$PATH:$d"; done
  return 0
}
brew_path
# Docker Desktop installed by hand but never opened has no docker command on PATH yet.
command -v docker >/dev/null || { d=${CLAUDE_KIT_DOCKER_BIN-/Applications/Docker.app/Contents/Resources/bin}; [ -x "$d/docker" ] && PATH="$PATH:$d"; }
formula() { local d; for d in $(conf "$1" DEPS); do [ "${d%%:*}" = "$2" ] && { printf '%s' "${d#*:}"; return; }; done; }
needed() { # NEEDED = missing tools of the chosen modules, as tool:formula
  local m b; NEEDED=""
  for m in $CHOSEN; do for b in $(missing_for "$m"); do
    case " $NEEDED " in *" $b:"*) ;; *) NEEDED="$NEEDED $b:$(formula "$m" "$b")" ;; esac
  done; done
  if [ -n "$NEEDED" ] && ! command -v brew >/dev/null; then NEEDED=" brew:homebrew$NEEDED"; fi
}

OFF="" # tools the user unticked
toggle() { # toggle <word> <list>
  if in_list "$1" "$2"; then printf ' %s ' "$2" | sed "s| $1 | |"; else printf '%s %s' "$2" "$1"; fi
}
KEYS=0 SHOWN=0 MSG="" COLS=80
out() { # out <text> [highlight 0|1]: one menu line. In key mode it is cut to the terminal width so redraws line up.
  local t="$1"
  if [ "$KEYS" = 1 ]; then
    t=${t:0:$((COLS - 1))}
    [ "${2:-0}" = 1 ] && t=$(printf '\033[7m%s\033[0m' "$t")
  fi
  say "$t"; SHOWN=$((SHOWN + 1))
}
row() { # row <ticked 0|1> <number> <text> [cursor here 0|1]
  local x=" " p="  "; [ "$1" = 1 ] && x="*"; [ "${4:-0}" = 1 ] && p="> "
  out "${p}[$x] $(printf '%2s' "$2"). $3" "${4:-0}"
}
tell() { if [ "$KEYS" = 1 ]; then MSG="$*"; else say "$*"; fi; }
pick_row() { # pick_row <m:module | d:tool>: tick or untick it
  local m
  case "$1" in
    m:*) m=${1#m:}
      if in_list "$m" "$WITHOUT" || in_list "$m" "$PREV"; then tell "$m is fixed (installed already, or --without)."
      else SEL=$(toggle "$m" "$SEL"); fi ;;
    d:*) OFF=$(toggle "${1#d:}" "$OFF") ;;
  esac
}
screen_size() { # sets ROWS and COLS: the terminal, else $LINES/$COLUMNS, else 24x80
  local sz; sz=$(stty size <"$TTY" 2>/dev/null) || sz=""
  ROWS=${sz% *}; COLS=${sz#* }
  case "$ROWS" in ''|*[!0-9]*|0) ROWS=${LINES:-24} ;; esac
  case "$COLS" in ''|*[!0-9]*|0) COLS=${COLUMNS:-80} ;; esac
}
menu() {
  local n m d b rows note on tok pick key rest cur=1 total here top=1 win last cc
  tty_open
  # A real terminal gets arrow keys; a pipe or file of answers gets typed row numbers.
  if [ -n "${CLAUDE_KIT_KEYS:-}" ] || [ -t 3 ]; then
    KEYS=1
    # Ctrl-C inside a silent read would leave the terminal without echo.
    trap 'stty echo icanon <&3 2>/dev/null; exit 130' INT TERM
  fi
  while :; do
    choose; needed; rows="" n=0
    # shellcheck disable=SC2086
    total=$(( $(printf '%s\n' $ORDER | awk 'END {print NR - 1}') + $(printf '%s\n' $NEEDED | awk 'NF {c++} END {print c + 0}') ))
    win=$total; top=1
    if [ "$KEYS" = 1 ]; then
      screen_size
      # Show only a window of rows when the list is taller than the screen, so a frame always fits.
      win=$((ROWS - 8)); [ "$win" -lt 3 ] && win=3; [ "$win" -gt "$total" ] && win=$total
      cc=$cur; [ "$cc" -gt "$total" ] && cc=$total
      [ "$cc" -lt "${TOP:-1}" ] && TOP=$cc
      [ "$cc" -ge $(( ${TOP:-1} + win )) ] && TOP=$((cc - win + 1))
      [ "${TOP:-1}" -gt $((total - win + 1)) ] && TOP=$((total - win + 1))
      top=${TOP:-1}
    fi
    # Redraw in place: back up over the lines drawn last time.
    [ "$KEYS" = 1 ] && [ "$SHOWN" -gt 0 ] && printf '\033[%dA\033[J' "$SHOWN" >>"$TTY_OUT"
    SHOWN=0
    out ""; out "claude-kit setup. [*] = will be installed. core (CLAUDE.md habits, statusline, hooks, skills) is always installed."
    [ "$KEYS" = 1 ] && out "Up/Down move, Space or Enter tick/untick. Choose Continue and press Enter when done. q quits."
    out "Modules:"
    for m in $ORDER; do
      [ "$m" = core ] && continue; n=$((n + 1)); rows="$rows m:$m"; note="" on=0 here=0
      in_list "$m" "$CHOSEN" && on=1
      [ "$KEYS" = 1 ] && [ "$cur" = "$n" ] && here=1
      if in_list "$m" "$WITHOUT"; then note=" (--without)"; elif in_list "$m" "$PREV"; then note=" (installed)"; fi
      if [ "$n" -ge "$top" ] && [ "$n" -lt $((top + win)) ]; then row $on $n "$m$note - $(conf "$m" ABOUT)" $here; fi
    done
    [ -n "$NEEDED" ] && out "Software your selection needs:"
    for d in $NEEDED; do
      b=${d%%:*}; n=$((n + 1)); rows="$rows d:$b"; on=1; here=0; in_list "$b" "$OFF" && on=0
      case "$NEEDED" in *brew:*) in_list brew "$OFF" && on=0 ;; esac
      [ "$KEYS" = 1 ] && [ "$cur" = "$n" ] && here=1
      [ "$n" -ge "$top" ] && [ "$n" -lt $((top + win)) ] || continue
      if [ "$b" = brew ]; then row $on $n "Homebrew - installs the tools below (may ask for your password)" $here
      else row $on $n "$b - brew install ${d#*:}" $here; fi
    done
    if [ "$KEYS" = 1 ]; then
      [ "$cur" -gt $((total + 1)) ] && cur=$((total + 1))
      last=""; [ "$win" -lt "$total" ] && last=" (rows $top-$((top + win - 1)) of $total)"
      if [ "$cur" = $((total + 1)) ]; then out "> Continue$last" 1; else out "  Continue$last"; fi
      [ -n "$MSG" ] && { out "$MSG"; MSG=""; }
      IFS= read -rsn1 key <&3 || { say "Input ended. Cancelled, nothing changed."; exit 0; }
      case "$key" in
        "$(printf '\033')") IFS= read -rsn2 -t 1 rest <&3 || rest=""
          case "$rest" in '[A'|OA) cur=$((cur - 1)) ;; '[B'|OB) cur=$((cur + 1)) ;; esac ;;
        k) cur=$((cur - 1)) ;;
        j) cur=$((cur + 1)) ;;
        q|Q) echo "Cancelled. Nothing changed."; exit 0 ;;
        ' '|'') if [ "$cur" -gt "$total" ]; then trap - INT TERM; return 0; fi
          set -f
          # shellcheck disable=SC2086
          pick=$(printf '%s\n' $rows | awk -v n="$cur" 'NR == n')
          set +f
          pick_row "$pick" ;;
      esac
      [ "$cur" -lt 1 ] && cur=$((total + 1))
      [ "$cur" -gt $((total + 1)) ] && cur=1
      continue
    fi
    tty_read "Type numbers to tick/untick, Enter to continue, q to quit: " || { say "Input ended. Cancelled, nothing changed."; exit 0; }
    [ -z "$REPLY" ] && return 0
    case "$REPLY" in q|Q) echo "Cancelled. Nothing changed."; exit 0 ;; esac
    set -f
    for tok in $(printf '%s\n' "$REPLY" | tr ',' ' '); do
      # shellcheck disable=SC2086
      pick=$(printf '%s\n' $rows | awk -v n="$tok" 'n ~ /^[0-9]+$/ && NR == n + 0')
      case "$pick" in
        m:*|d:*) pick_row "$pick" ;;
        *) say "'$tok' is not a row number." ;;
      esac
    done
    set +f
  done
}
choose
[ $INTERACTIVE = 1 ] && menu
choose

# ---- prerequisites ----
needed
if [ -n "$NEEDED" ] && [ $INTERACTIVE = 1 ] && [ $DRY = 0 ]; then
  for d in $NEEDED; do
    b=${d%%:*} f=${d#*:}
    in_list "$b" "$OFF" && continue
    if [ "$b" = brew ]; then
      say "Installing Homebrew..."
      # The official installer is interactive: give it the terminal, not this script's pipe.
      # shellcheck disable=SC2016
      # shellcheck disable=SC2016
      # shellcheck disable=SC2016
      HB=${CLAUDE_KIT_BREW_INSTALL-'/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"'}
      eval "$HB" <"$TTY" || warn "Homebrew install failed. See https://brew.sh, then re-run."
      brew_path
      # Homebrew's own "next step": without it new terminals (and Claude Code) cannot find the tools.
      # shellcheck disable=SC2016
      hb=$(command -v brew) && ! grep -q 'brew shellenv' "$HOME/.zprofile" 2>/dev/null &&
        printf '\neval "$(%s shellenv)"\n' "$hb" >>"$HOME/.zprofile" &&
        NOTE_HB="Added Homebrew to ~/.zprofile. Open a new terminal before starting Claude Code."
      continue
    fi
    command -v brew >/dev/null || continue
    say "Installing $f..."
    # Casks may ask for a password: give brew the terminal.
    if brew install "$f" <"$TTY"; then
      BREWED="${BREWED:- Homebrew packages installed above were kept:} $f"
      # In the background: on first launch `open` blocks until a system dialog is answered.
      [ "$f" = docker-desktop ] && { open -a Docker >/dev/null 2>&1 & }
      brew_path
    else
      warn "brew install $f failed"
      [ "$f" = docker-desktop ] && warn "if Docker.app is already installed, open it once so the docker command appears, then re-run"
    fi
  done
  hash -r
fi
MODS="" SKIPPED=""
for m in $CHOSEN; do
  x=$(missing_for "$m")
  if [ -z "$x" ]; then MODS="$MODS $m"
  elif in_list "$m" "$PREV"; then MODS="$MODS $m"; warn "$m is installed but $x is missing: brew install $(for b in $x; do formula "$m" "$b"; printf ' '; done)"
  else SKIPPED="$SKIPPED  $m (needs $x)\n"; fi
done
# ---- git identity (github module): asked before anything is written, only for what is not set yet ----
# Only runs when the module will really install (gh present or being installed): no point asking otherwise.
ok_email() { case "$1" in *[[:space:]]*) return 1 ;; ?*@?*.?*) return 0 ;; esac; return 1; }
if in_list github "$MODS"; then
  CFG_EMAIL=0
  [ -n "$GIT_NAME" ] || GIT_NAME=$(git config --global --includes user.name 2>/dev/null || true)
  [ -n "$GIT_EMAIL" ] || { GIT_EMAIL=$(git config --global --includes user.email 2>/dev/null || true); [ -n "$GIT_EMAIL" ] && CFG_EMAIL=1; }
  if [ $INTERACTIVE = 1 ] && [ $DRY = 0 ]; then
    while [ -z "$GIT_NAME" ]; do
      tty_read "Your GitHub name (for git commits): " || { say "Input ended. Cancelled, nothing changed."; exit 0; }
      GIT_NAME=$REPLY
    done
    # An address already in git config is kept as it is; only typed or flagged ones are checked.
    while [ "$CFG_EMAIL" = 0 ] && ! ok_email "$GIT_EMAIL"; do
      tty_read "Your GitHub email (for git commits): " || { say "Input ended. Cancelled, nothing changed."; exit 0; }
      GIT_EMAIL=$REPLY
    done
    say "Git identity: $GIT_NAME <$GIT_EMAIL>"
  else
    [ -z "$GIT_EMAIL" ] || [ "$CFG_EMAIL" = 1 ] || ok_email "$GIT_EMAIL" || die "--git-email '$GIT_EMAIL' is not an email address"
    { [ -z "$GIT_NAME" ] || [ -z "$GIT_EMAIL" ]; } && warn "git name/email not set: pass --git-name and --git-email, or run git config --global user.name/user.email"
  fi
  export CLAUDE_KIT_GIT_NAME="$GIT_NAME" CLAUDE_KIT_GIT_EMAIL="$GIT_EMAIL"
elif [ -n "$GIT_NAME$GIT_EMAIL" ] && ! in_list github "$PREV"; then
  warn "--git-name/--git-email ignored: the github module is not being installed (gh missing or module off)"
fi

command -v jq >/dev/null || die "jq is required. Install Homebrew (https://brew.sh) then: brew install jq"
in_list core "$MODS" || die "core needs: $(missing_for core)"
check_settings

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
has_mcp() { jq -e --arg n "$1" '.mcpServers[$n] != null' "$HOME/.claude.json" >/dev/null 2>&1; }
has_plugin() { jq -e --arg n "$1" '.plugins[$n] != null' "$CLAUDE_DIR/plugins/installed_plugins.json" >/dev/null 2>&1; }
old_mcp() { # old_mcp <module>: its server is still the entry an earlier kit version added
  local o; o=$(conf "$1" MCP_OLD); [ -n "$o" ] &&
    jq -e --arg n "$(conf "$1" MCP_NAME)" --arg o "$o" '.mcpServers[$n] | ([.command] + (.args // []) | join(" ")) == $o and (.env // {}) == {}' "$HOME/.claude.json" >/dev/null 2>&1
}
show_plan() { # $1 = prefix for each line; remaining args = settings fragments
  local pre="$1"; shift
  while IFS="$TAB" read -r k t s; do
    if [ "$k" = link ]; then x="link $t -> $s"; else x="write $t"; fi
    { [ -e "$t" ] || [ -L "$t" ]; } && x="$x (current file backed up first)"
    echo "${pre}would $x"
  done <"$PLAN"
  if cli_on; then
    for m in $MODS; do n=$(conf "$m" MCP_NAME); [ -n "$n" ] || continue
      if old_mcp "$m"; then echo "${pre}would update MCP server $n"
      else has_mcp "$n" || echo "${pre}would add MCP server $n (user scope)"; fi; done
    jq -r '.enabledPlugins // {} | to_entries[] | select(.value == true) | .key' "$@" | while read -r q; do
      has_plugin "$q" || echo "${pre}would install plugin $q"; done
  fi
  if [ -z "${CLAUDE_KIT_SKIP_CLI:-}" ]; then
    for m in $MODS; do q=$(conf "$m" POST); [ -n "$q" ] || continue
      c=$(conf "$m" POST_CHECK); { [ -n "$c" ] && eval "$c" >/dev/null 2>&1; } || echo "${pre}would run setup: $m"; done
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
failed() { # failed <what> <command> <output>
  warn "$1"
  printf '%s\n' "$3" | tail -5 | sed 's/^/    /' >&2
  printf '    retry: %s\n' "$2" >&2
}
# These failures are expected and handled: they must not fire the "Install stopped" trap.
trap - ERR
MCPS=""
if cli_on; then
  for m in $MODS; do
    n=$(conf "$m" MCP_NAME); [ -n "$n" ] || continue
    c="claude mcp add -s user $(conf "$m" MCP_ADD)"
    update=0
    if old_mcp "$m"; then
      update=1
      out=$(claude mcp remove -s user "$n" </dev/null 2>&1) || { failed "could not update MCP server $n" "claude mcp remove -s user $n && $c" "$out"; continue; }
    elif has_mcp "$n"; then continue
    fi
    # An update keeps whatever the record already says about who added the server.
    if out=$(eval "$c" </dev/null 2>&1); then [ $update = 1 ] || MCPS="$MCPS $n"; else failed "could not add MCP server $n" "$c" "$out"; fi
  done
  jq -r '.extraKnownMarketplaces // {} | to_entries[] | .value.source.repo // .value.source.url // empty' "$@" | while read -r r; do
    out=$(claude plugin marketplace add "$r" </dev/null 2>&1) || failed "could not add plugin marketplace $r" "claude plugin marketplace add $r" "$out"; done
  jq -r '.enabledPlugins // {} | to_entries[] | select(.value == true) | .key' "$@" | while read -r p; do
    out=$(claude plugin install "$p" </dev/null 2>&1) || failed "could not install plugin $p" "claude plugin install $p" "$out"; done
elif [ -z "${CLAUDE_KIT_SKIP_CLI:-}" ]; then
  warn "claude CLI not found: plugins install on next Claude Code start; MCP servers skipped. Re-run after installing Claude Code."
fi
# Module setup steps need no claude CLI. Output streams: downloads are slow and errors must be visible.
if [ -z "${CLAUDE_KIT_SKIP_CLI:-}" ]; then
  for m in $MODS; do p=$(conf "$m" POST); [ -n "$p" ] || continue
    c=$(conf "$m" POST_CHECK); [ -n "$c" ] && eval "$c" >/dev/null 2>&1 && continue
    echo "Setting up $m..."
    ( eval "$p" </dev/null ) || warn "$m setup step failed (error above). Retry by re-running the installer."
  done
fi
trap 'on_fail' ERR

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
[ -n "${NOTE_HB:-}" ] && echo "$NOTE_HB"
[ -n "${NOTE_ADOPT:-}" ] && echo "$NOTE_ADOPT"
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) [ -d "$HOME/.local/bin" ] && echo "Add wrappers to PATH: echo 'export PATH=\"\$HOME/.local/bin:\$PATH\"' >> ~/.zshrc" ;; esac
[ -n "$BK" ] && bold "Backup saved: $BK/  (undo: $KIT/uninstall.sh)"
bold "Restart Claude Code to load changes."
