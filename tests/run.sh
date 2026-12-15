#!/usr/bin/env bash
# Installer + hook scenarios, each in a throwaway HOME. Usage: tests/run.sh [name-filter]
# Checks are single-quoted strings eval-ed later, on purpose.
# shellcheck disable=SC2016,SC2034,SC2012,SC2329
set -u
KIT=$(cd "$(dirname "$0")/.." && pwd)
FILTER="${1:-}"
PASS=0 FAIL=0 FAILED=""
export CLAUDE_KIT_SKIP_CLI=1 CLAUDE_KIT_TTY=/nonexistent/tty
export CLAUDE_KIT_BREW_DIRS="" CLAUDE_KIT_BREW_INSTALL=false CLAUDE_KIT_DOCKER_BIN=/nonexistent CLAUDE_KIT_APPS=/nonexistent DOCKER_SETTLE=1

ok()   { PASS=$((PASS + 1)); }
bad()  { FAIL=$((FAIL + 1)); FAILED="$FAILED\n  $T: $1"; }
check() { if eval "$1"; then ok; else bad "$2"; fi; }

BASEPATH=$PATH
unset BW_SESSION BWS_ACCESS_TOKEN
new_home() {
  HOME=$(mktemp -d); export HOME
  mkdir -p "$HOME/shim" "$HOME/Apps"; for x in bw gh; do printf '#!/bin/sh\nexit 0\n' >"$HOME/shim/$x"; chmod +x "$HOME/shim/$x"; done
  printf '[user]\n\tname = Test User\n\temail = test@example.com\n' >"$HOME/.gitconfig" # identity already set: the install does not ask
  PATH="$HOME/shim:$BASEPATH"; export CLAUDE_KIT_APPS="$HOME/Apps"
}
install() { perl -e 'alarm 60; exec @ARGV' "$KIT/install.sh" "$@" >"$HOME/.out" 2>&1; }
uninstall() { "$KIT/uninstall.sh" "$@" >"$HOME/.out" 2>&1; }
# Tree fingerprint of HOME, ignoring backups and test scratch files.
tree_hash() {
  (cd "$HOME" && find . \( -path ./.claude-backups -o -name .out -o -name '.pre*' \) -prune -o -print | LC_ALL=C sort | while IFS= read -r p; do
    if [ -L "$p" ]; then echo "L $p $(readlink "$p")"
    elif [ -d "$p" ]; then echo "D $p"
    else echo "F $p $(shasum -a 256 <"$p" | cut -c1-16)"; fi
  done) | shasum -a 256 | cut -c1-16
}
seed_existing() {
  mkdir -p "$HOME/.claude/hooks"
  cat >"$HOME/.claude/settings.json" <<'J'
{
    "model": "mine",
    "statusLine": {"type": "command", "command": "my-status"},
    "permissions": {"allow": ["Bash(ls:*)"]},
    "hooks": {"Stop": [{"hooks": [{"type": "command", "command": "my-stop.sh"}]}]},
    "enabledPlugins": {"caveman@caveman": false}
}
J
  printf 'my own rules\n' >"$HOME/.claude/CLAUDE.md"
  printf 'my notify\n' >"$HOME/.claude/hooks/stop-notify.sh"
}
run() { T="$1"; case "$T" in *"$FILTER"*) ;; *) return ;; esac; new_home; "t_$T"; }

t_fresh_install() {
  install --yes --modules core,enforcers; check '[ $? = 0 ]' "exit 0: $(tail -3 "$HOME/.out")"
  check '[ "$(readlink "$HOME/.claude/hooks/statusline.sh")" = "$KIT/modules/core/files/hooks/statusline.sh" ]' "statusline symlinked"
  check '[ -L "$HOME/.claude/skills/old-coder" ]' "skill dir symlinked"
  check '[ -L "$HOME/.claude/hooks/git-guard.sh" ]' "enforcer hook symlinked"
  check 'jq -e ".statusLine.command and .includeCoAuthoredBy == false and .enabledPlugins[\"ponytail@ponytail\"]" "$HOME/.claude/settings.json" >/dev/null' "settings merged"
  check 'grep -q "^## Persona" "$HOME/.claude/CLAUDE.md" && grep -q "^## Enforcer hooks" "$HOME/.claude/CLAUDE.md" && grep -q "^@CLAUDE.local.md" "$HOME/.claude/CLAUDE.md"' "CLAUDE.md assembled"
  check '! grep -q "^## rtk" "$HOME/.claude/CLAUDE.md"' "no snippet for uninstalled module"
  check 'grep -q "Backup saved" "$HOME/.out" && grep -q "Restart Claude Code" "$HOME/.out"' "summary printed"
}

t_existing_preserved() {
  seed_existing
  install --yes --modules core,enforcers; check '[ $? = 0 ]' "exit 0: $(tail -3 "$HOME/.out")"
  S="$HOME/.claude/settings.json"
  check '[ "$(jq -r .model "$S")" = mine ]' "model kept"
  check '[ "$(jq -r .statusLine.command "$S")" = my-status ]' "user statusLine kept"
  check 'jq -e "[.hooks.Stop[].hooks[].command] | index(\"my-stop.sh\")" "$S" >/dev/null' "user hook kept"
  check 'jq -e "[.hooks.Stop[].hooks[].command] | index(\"~/.claude/hooks/stop-notify.sh\")" "$S" >/dev/null' "kit hook added"
  check 'jq -e ".permissions.allow == [\"Bash(ls:*)\"]" "$S" >/dev/null' "permissions kept"
  check '[ "$(jq -r ".enabledPlugins[\"caveman@caveman\"]" "$S")" = false ]' "user plugin choice kept"
  check '[ "$(cat "$HOME/.claude/CLAUDE.local.md")" = "my own rules" ]' "old CLAUDE.md moved to CLAUDE.local.md"
  B=$(ls -d "$HOME"/.claude-backups/*/ | head -1)
  check '[ "$(cat "$B/.claude/hooks/stop-notify.sh")" = "my notify" ]' "replaced file backed up"
  check '[ -L "$HOME/.claude/hooks/stop-notify.sh" ]' "replaced file now kit symlink"
  check 'grep -q "statusLine" "$HOME/.out"' "summary warns statusLine kept"
}

t_rerun_idempotent() {
  seed_existing
  install --yes --modules core,enforcers
  cp "$HOME/.claude/settings.json" "$HOME/.pre-settings"; H1=$(tree_hash)
  install --yes --modules core,enforcers; check '[ $? = 0 ]' "second run exit 0: $(tail -3 "$HOME/.out")"
  check 'cmp -s "$HOME/.claude/settings.json" "$HOME/.pre-settings"' "settings byte-identical"
  check '[ "$(tree_hash)" = "$H1" ]' "tree unchanged"
  check '[ "$(ls "$HOME/.claude-backups" | wc -l | tr -d " ")" = 1 ]' "no new backup"
  check '[ "$(grep -c "^## Persona" "$HOME/.claude/CLAUDE.md")" = 1 ]' "no duplicate sections"
  check 'grep -q "Nothing to change" "$HOME/.out"' "reports nothing to change"
}

t_dry_run() {
  seed_existing; H0=$(tree_hash)
  install --yes --dry-run --modules core,enforcers; check '[ $? = 0 ]' "exit 0"
  check '[ "$(tree_hash)" = "$H0" ]' "tree unchanged"
  check '[ ! -e "$HOME/.claude-backups" ]' "no backup"
  check 'grep -q "\[dry-run\] would" "$HOME/.out"' "prints would-actions"
}

t_uninstall_existing() {
  seed_existing; H0=$(tree_hash)
  install --yes --modules core,enforcers,pnpm
  uninstall --yes; check '[ $? = 0 ]' "exit 0: $(tail -3 "$HOME/.out")"
  check '[ "$(tree_hash)" = "$H0" ]' "HOME restored byte-identical"
}

t_uninstall_fresh() {
  H0=$(tree_hash)
  install --yes --modules core,enforcers,dotnet
  uninstall --yes; check '[ $? = 0 ]' "exit 0: $(tail -3 "$HOME/.out")"
  check '[ "$(tree_hash)" = "$H0" ]' "HOME restored to empty"
}

t_uninstall_after_user_edit() {
  seed_existing; install --yes --modules core,enforcers
  printf '\nadded later\n' >>"$HOME/.claude/CLAUDE.local.md"
  uninstall --yes; check '[ $? = 0 ]' "exit 0"
  check '[ "$(cat "$HOME/.claude/CLAUDE.md")" = "my own rules" ]' "CLAUDE.md restored"
  check 'grep -rq "added later" "$HOME"/.claude-backups/*/at-uninstall/' "edited file saved aside"
  check 'grep -q "changed since install" "$HOME/.out"' "warns about edits"
}

t_invalid_settings() {
  mkdir -p "$HOME/.claude"; printf '{bad' >"$HOME/.claude/settings.json"; H0=$(tree_hash)
  install --yes --modules core; check '[ $? != 0 ]' "nonzero exit"
  check 'grep -q "settings.json" "$HOME/.out"' "names the file"
  check '[ "$(tree_hash)" = "$H0" ] && [ ! -e "$HOME/.claude-backups" ]' "nothing written"
}

t_no_tty_defaults() {
  ( "$KIT/install.sh" </dev/null >"$HOME/.out" 2>&1 ) & P=$!
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do kill -0 $P 2>/dev/null || break; sleep 0.5; done
  if kill -0 $P 2>/dev/null; then kill $P; bad "hung waiting for input"; return; fi
  check '[ -L "$HOME/.claude/hooks/git-guard.sh" ] && [ -L "$HOME/.claude/hooks/statusline.sh" ]' "core+enforcers installed: $(tail -3 "$HOME/.out")"
  check '[ ! -e "$HOME/.claude/claude-kit-rules/rtk.rules" ]' "opt-in module not installed"
}

t_without_enforcers() {
  install --yes --without enforcers
  check '[ ! -e "$HOME/.claude/hooks/git-guard.sh" ] && [ -L "$HOME/.claude/hooks/statusline.sh" ]' "enforcers skipped"
}

t_missing_dep_skips_module() {
  mkdir -p "$HOME/jq"; ln -s "$(command -v jq)" "$HOME/jq/jq"
  PATH="$HOME/jq:/usr/bin:/bin" install --yes --modules core,memory
  check '[ $? = 0 ]' "exit 0: $(tail -3 "$HOME/.out")"
  check '[ ! -e "$HOME/.claude/hooks/prompt-memory-inject.sh" ]' "memory skipped"
  check 'grep -q "memory.*ollama" "$HOME/.out"' "summary says why"
}

t_unknown_module() {
  install --yes --modules core,nope; check '[ $? != 0 ]' "nonzero exit"
  check '[ ! -e "$HOME/.claude" ]' "nothing written"
}

t_rerun_keeps_edit_record() { # H1: a re-run must not bless edits made since install
  install --yes
  printf 'my later rule\n' >>"$HOME/.claude/CLAUDE.local.md"
  install --yes; uninstall --yes
  check 'grep -rq "my later rule" "$HOME"/.claude-backups/' "edit made between installs survives uninstall"
}

t_missing_manifest_adopts() { # H2
  install --yes; rm "$HOME/.claude/claude-kit-manifest"
  install --yes; uninstall --yes
  check '[ ! -e "$HOME/.claude/hooks/statusline.sh" ]' "kit links removed after manifest loss"
}

t_partial_failure_undoable() { # H3
  mkdir -p "$HOME/.claude/skills"; chmod 555 "$HOME/.claude/skills"; H0=$(tree_hash)
  install --yes; check '[ $? != 0 ]' "install fails on read-only dir"
  check 'grep -q "uninstall.sh" "$HOME/.out"' "points at undo"
  uninstall --yes; chmod 755 "$HOME/.claude/skills"
  check '[ "$(tree_hash)" = "$H0" ]' "uninstall undoes the partial install"
}

t_space_in_home() { # H4
  HOME="$HOME/sp ace"; mkdir -p "$HOME"; H0=$(tree_hash)
  install --yes --modules rtk; check '[ $? = 0 ]' "install ok: $(tail -3 "$HOME/.out")"
  check '[ -L "$HOME/.claude/hooks/statusline.sh" ]' "linked"
  uninstall --yes; check '[ "$(tree_hash)" = "$H0" ]' "restored"
}

t_replaced_link_reported() { # M1
  install --yes
  rm "$HOME/.claude/hooks/statusline.sh"; printf 'mine\n' >"$HOME/.claude/hooks/statusline.sh"
  install --yes
  check 'grep -q "statusline.sh" "$HOME/.out"' "replacement reported"
  check 'grep -rqx "mine" "$HOME"/.claude-backups/' "user file backed up"
}

# ---- hooks ----
hook() { printf '%s' "$2" | jq -nc --rawfile c /dev/stdin '{tool_input:{command:$c}}' | (cd "${3:-$HOME}" && "$KIT/modules/enforcers/files/hooks/$1"); }
denied() { hook "$@" | grep -q '"deny"'; }

t_git_guard() {
  R="$HOME/repo"; mkdir -p "$R"; git -C "$R" init -q -b main
  check 'denied git-guard.sh "git commit -m x" "$R"' "commit on main denied"
  check 'denied git-guard.sh "cd . && rtk git push" "$R"' "rtk push on main denied"
  git -C "$R" checkout -q -b feat/x
  check '! denied git-guard.sh "git commit -m \"Add x - y\"" "$R"' "clean commit on branch allowed"
  check 'denied git-guard.sh "git commit -m \"x

Co-Authored-By: Claude <noreply@anthropic.com>\"" "$R"' "Co-Authored-By denied"
  check 'denied git-guard.sh "git commit -m \"x\" -m \"Claude-Session: abc123\"" "$R"' "Claude-Session denied"
  check 'denied git-guard.sh "git commit -m \"x\" -m \"see https://claude.ai/code/session_1\"" "$R"' "claude.ai/code link denied"
  check 'denied git-guard.sh "gh pr create --body \"🤖 Generated with [Claude Code](https://claude.com/claude-code)\"" "$R"' "PR body denied"
  check '! denied git-guard.sh "echo see https://claude.ai/code for docs" "$R"' "non-commit command untouched"
  check '! denied git-guard.sh "git status" "$R"' "other git untouched"
  check 'denied git-guard.sh "git push origin HEAD:main" "$R"' "push refspec to main denied"
  check 'denied git-guard.sh "git push origin main" "$R"' "push to main denied"
  check '! denied git-guard.sh "git push origin feat/main-fix" "$R"' "branch named like main allowed"
  git -C "$R" symbolic-ref HEAD refs/heads/main
  check 'denied git-guard.sh "FOO=1 git commit -m x" "$R"' "env-prefixed commit on main denied"
  check 'denied git-guard.sh "git -c core.x=1 commit -m x" "$R"' "git -c commit on main denied"
  check 'denied git-guard.sh "git -C $R commit -m x" "$HOME"' "git -C into main repo denied"
  check 'denied git-guard.sh "cd $R && git commit -m x" "$HOME"' "cd into main repo denied"
}

t_enforcer_rules() {
  RD="$HOME/rules"; BIN="$HOME/bin"; mkdir -p "$RD" "$BIN"
  printf 'git-log\t^git[[:space:]]+log( |$)\tUse git-log.\n' >"$RD/a.rules"
  export CLAUDE_KIT_RULES_DIR="$RD"
  check '! PATH="$BIN:/usr/bin:/bin" denied bash-wrapper-enforcer.sh "git log -5"' "passes through when wrapper missing"
  printf '#!/bin/sh\n' >"$BIN/git-log"; chmod +x "$BIN/git-log"
  check 'PATH="$BIN:/usr/bin:/bin" denied bash-wrapper-enforcer.sh "git log -5"' "denies when wrapper present"
  check 'PATH="$BIN:/usr/bin:/bin" denied bash-wrapper-enforcer.sh "cd x && FOO=1 git log"' "checks later chain segments"
  check 'PATH="$BIN:/usr/bin:/bin" denied bash-wrapper-enforcer.sh "rtk proxy git log"' "rtk proxy does not launder"
  check '! PATH="$BIN:/usr/bin:/bin" denied bash-wrapper-enforcer.sh "git-log -5"' "wrapper itself allowed"
  check '! CLAUDE_KIT_RULES_DIR="$HOME/none" PATH="$BIN:/usr/bin:/bin" denied bash-wrapper-enforcer.sh "git log"' "no rules dir: allow"
  unset CLAUDE_KIT_RULES_DIR
}

t_shipped_rules_parse() {
  for f in "$KIT"/modules/*/files/claude-kit-rules/*.rules; do
    check '[ -z "$(awk -F"\t" "!/^#/ && NF != 3" "$f")" ]' "3 tab-separated fields: $f"
  done
}

t_plugin_marketplaces_declared() { # a fresh machine has no marketplaces: each module declares its own
  for f in "$KIT"/modules/*/settings.json; do
    check '[ "$(jq -r "((.enabledPlugins // {} | keys | map(split(\"@\")[1])) - (.extraKnownMarketplaces // {} | keys)) | length" "$f")" = 0 ]' "undeclared marketplace in $f"
  done
}

t_stop_recursion_guard() {
  BIN="$HOME/bin"; mkdir -p "$BIN"
  printf '#!/bin/sh\ntouch "%s/spawned"\n' "$HOME" >"$BIN/python3"; chmod +x "$BIN/python3"
  printf '{}\n' >"$HOME/t.jsonl"
  FLAG=/tmp/claude-wrote-files; MADE=0; [ -e $FLAG ] || { touch $FLAG; MADE=1; }
  jq -nc --arg t "$HOME/t.jsonl" '{transcript_path:$t}' | CLAUDE_KIT_IN_HOOK=1 PATH="$BIN:/usr/bin:/bin" "$KIT/modules/memory/files/hooks/stop-memory-extract.sh"
  sleep 0.3; check '[ ! -e "$HOME/spawned" ]' "no extractor spawned inside a hook child"
  [ $MADE = 1 ] && rm -f $FLAG
}

t_leak_grep() {
  check '"$KIT/scripts/leak-grep.sh" "$KIT" >/dev/null' "repo clean: $("$KIT/scripts/leak-grep.sh" "$KIT" 2>&1 | head -3)"
  mkdir -p "$HOME/r"; printf 'path=/%s/someone/x\n' Users >"$HOME/r/f.sh"
  check '! "$KIT/scripts/leak-grep.sh" "$HOME/r" >/dev/null 2>&1' "seeded /Users/ leak caught"
  printf 'name\n' >"$HOME/pat"; printf 'hello name\n' >"$HOME/r/f.sh"
  check '! LEAK_PATTERNS_FILE="$HOME/pat" "$KIT/scripts/leak-grep.sh" "$HOME/r" >/dev/null 2>&1' "private pattern caught"
}

# Interactive runs: answers come from a file read line by line (CLAUDE_KIT_TTY), prompts go to a log.
ia() { printf '%b' "$1" >"$HOME/.pre-ans"; : >"$HOME/.pre-tty"; CLAUDE_KIT_TTY="$HOME/.pre-ans" CLAUDE_KIT_TTY_OUT="$HOME/.pre-tty" install; }

# Menu input, one line per round: numbers toggle a row, Enter confirms. Rows 1-14 are the optional
# modules in install order (1 enforcers, 3 pnpm, 5 memory); missing dependencies follow from 14.
t_confirm_apply() {
  ia '\ny\n'; check '[ $? = 0 ]' "exit 0: $(tail -3 "$HOME/.out")"
  check '[ -L "$HOME/.claude/hooks/statusline.sh" ] && [ -L "$HOME/.claude/hooks/git-guard.sh" ]' "defaults installed: core + enforcers"
  check '[ ! -e "$HOME/.local/bin/pnpm-build" ]' "non-default module not installed"
  check 'grep -q "Planned changes" "$HOME/.pre-tty" && grep -q "Apply these changes" "$HOME/.pre-tty"' "plan shown, apply asked"
  check 'grep -q "\[\*\]  1\. enforcers" "$HOME/.pre-tty" && grep -q "\[ \]  3\. pnpm" "$HOME/.pre-tty" && grep -q "11\. dotfiles-autocommit" "$HOME/.pre-tty"' "menu marks defaults with *"
}

t_confirm_decline_apply() {
  H0=$(tree_hash)
  ia '\nn\n'; check '[ $? = 0 ]' "exit 0"
  check '[ "$(tree_hash)" = "$H0" ]' "nothing written"
  check '[ ! -e "$HOME/.claude-backups" ] && grep -q "Cancelled" "$HOME/.out"' "no backup, cancelled"
}

t_confirm_toggle() {
  ia '1, 3\n\ny\n'; check '[ $? = 0 ]' "exit 0: $(tail -3 "$HOME/.out")"
  check '[ -L "$HOME/.local/bin/pnpm-build" ]' "toggled on is installed"
  check '[ ! -e "$HOME/.claude/hooks/git-guard.sh" ]' "toggled off is not installed"
}

t_confirm_quit() {
  H0=$(tree_hash); ia 'q\n'; check '[ $? = 0 ] && [ "$(tree_hash)" = "$H0" ]' "q cancels, nothing written"
}

t_confirm_junk_reprompts() {
  ia 'maybe\n99\n\ny\n'; check '[ $? = 0 ]' "exit 0"
  check '[ "$(grep -c "is not a row number" "$HOME/.pre-tty")" = 2 ] && [ -L "$HOME/.claude/hooks/statusline.sh" ]' "junk re-asked, then accepted"
}

t_confirm_eof_cancels() {
  H0=$(tree_hash)
  ia '\n'; check '[ "$(tree_hash)" = "$H0" ] && grep -q "Input ended" "$HOME/.pre-tty"' "answers ran out at the apply prompt: cancelled, nothing written"
  ia '3\n'; check '[ "$(tree_hash)" = "$H0" ] && grep -q "Input ended" "$HOME/.pre-tty"' "answers ran out in the menu: cancelled, no loop"
}

t_confirm_cli_actions_asked() { # plugin/MCP/setup calls are part of the plan, even when no file changes
  mkdir -p "$HOME/bin"; printf '#!/bin/sh\necho "$@" >>"%s/claude.log"\n' "$HOME" >"$HOME/bin/claude"; chmod +x "$HOME/bin/claude"
  OLDP=$PATH; PATH="$HOME/bin:$PATH"; export CLAUDE_KIT_SKIP_CLI=
  install --yes; check 'awk "/plugin install/{f=1} END{exit !f}" "$HOME/claude.log"' "first run installs plugins via the CLI"
  : >"$HOME/claude.log"
  ia '\nn\n'
  check '! grep -q "plugin install\|marketplace add\|mcp add" "$HOME/claude.log"' "declined: nothing installed through the CLI"
  check 'grep -q "would install plugin" "$HOME/.pre-tty" && grep -q "Cancelled" "$HOME/.out"' "plugin step listed and asked even with no file changes"
  PATH=$OLDP; export CLAUDE_KIT_SKIP_CLI=1
}

t_confirm_without_locked() {
  : >"$HOME/.pre-tty"; printf '1\n\ny\n' >"$HOME/.pre-ans"
  CLAUDE_KIT_TTY="$HOME/.pre-ans" CLAUDE_KIT_TTY_OUT="$HOME/.pre-tty" install --without enforcers
  check 'grep -q "enforcers.*(--without)" "$HOME/.pre-tty" && [ ! -e "$HOME/.claude/hooks/git-guard.sh" ]' "--without module cannot be toggled on"
}

# Fake toolchain on a minimal PATH so the host's brew/ollama/node never leak into a test.
fake() { printf '#!/bin/sh\n%s\n' "$2" >"$HOME/bin/$1"; chmod +x "$HOME/bin/$1"; }
sandbox() { mkdir -p "$HOME/bin"; ln -sf "$(command -v jq)" "$HOME/bin/jq"; ln -sf "$HOME/shim/bw" "$HOME/bin/bw"; ln -sf "$HOME/shim/gh" "$HOME/bin/gh"; OLDP=$PATH; PATH="$HOME/bin:/usr/bin:/bin"; }
fake_brew() { fake brew 'echo "$@" >>"$HOME/brew.log"; if [ "$1" = install ]; then printf "#!/bin/sh\nexit 0\n" >"$HOME/bin/$2"; chmod +x "$HOME/bin/$2"; fi'; }

t_dep_row_installs() {
  sandbox; fake_brew
  ia '5\n\ny\n'; check '[ $? = 0 ]' "exit 0: $(tail -3 "$HOME/.out")"
  check 'grep -q "\[\*\] 15\. ollama.*brew install ollama" "$HOME/.pre-tty"' "missing dependency has its own checked row"
  check 'grep -qx "install ollama" "$HOME/brew.log" && [ -L "$HOME/.claude/hooks/prompt-memory-inject.sh" ]' "dependency installed, module installed"
  PATH=$OLDP
}

t_dep_row_unchecked() {
  sandbox; fake_brew
  ia '5\n15\n\ny\n'; check '[ $? = 0 ]' "exit 0: $(tail -3 "$HOME/.out")"
  check '[ ! -e "$HOME/brew.log" ] && [ ! -e "$HOME/.claude/hooks/prompt-memory-inject.sh" ]' "unchecked dependency: no brew, module skipped"
  check 'grep -q "memory (needs ollama)" "$HOME/.out"' "says why"
  PATH=$OLDP
}

t_homebrew_itself_installed() {
  sandbox; fake_brew; mv "$HOME/bin/brew" "$HOME/brew.later"
  export CLAUDE_KIT_BREW_INSTALL='mv "$HOME/brew.later" "$HOME/bin/brew"'
  ia '5\n\ny\n'; check '[ $? = 0 ]' "exit 0: $(tail -3 "$HOME/.out")"
  check 'grep -q "\[\*\] 15\. Homebrew" "$HOME/.pre-tty"' "Homebrew has its own row"
  check 'grep -qx "install ollama" "$HOME/brew.log" && [ -L "$HOME/.claude/hooks/prompt-memory-inject.sh" ]' "brew, then the tool, then the module"
  export CLAUDE_KIT_BREW_INSTALL=false; PATH=$OLDP
}

t_docker_installs_desktop_app() {
  sandbox; fake_brew; fake npx 'exit 0'; fake open 'echo "$@" >>"$HOME/open.log"'
  ia '8\n\ny\n'; check '[ $? = 0 ]' "exit 0: $(tail -3 "$HOME/.out")"
  check 'grep -qx "install docker-desktop" "$HOME/brew.log"' "Docker Desktop, not just the docker CLI"
  PATH=$OLDP
}

t_jq_installed_from_menu() {
  sandbox; REAL_JQ=$(command -v jq); rm "$HOME/bin/jq"
  [ -x /usr/bin/jq ] && { PATH=$OLDP; return; } # macOS 15+ ships jq in /usr/bin: nothing to install there
  fake brew "ln -sf \"$REAL_JQ\" \"\$HOME/bin/jq\""
  ia '\ny\n'; check '[ $? = 0 ] && [ -L "$HOME/.claude/hooks/statusline.sh" ]' "jq installed, then kit: $(tail -3 "$HOME/.out")"
  PATH=$OLDP
}

t_installed_module_survives_missing_dep() {
  sandbox; fake ollama 'exit 0'
  install --yes --modules memory; rm "$HOME/bin/ollama"
  install --yes; check '[ $? = 0 ] && grep -q "^module.memory$" "$HOME/.claude/claude-kit-manifest"' "still recorded as installed"
  check 'grep -q "memory.*ollama" "$HOME/.out"' "warns about the missing tool"
  PATH=$OLDP
}

# Mimics the real CLI: -e takes every following word until the next flag.
fake_claude() {
  fake claude 'S="$HOME/cli"; mkdir -p "$S"; echo "$@" >>"$S/log"
case "$1 $2" in
  "mcp get") mkdir -p "$HOME/.claude/state"; [ -e "$S/mcp-$3" ] ;;
  "mcp add") shift 4; name=""
    while [ $# -gt 0 ] && [ "$1" != -- ]; do
      if [ "$1" = -e ]; then shift; while [ $# -gt 0 ]; do case "$1" in -*) break ;; *=*) shift ;; *) echo "Invalid environment variable format: $1" >&2; exit 1 ;; esac; done
      else name="$1"; shift; fi
    done; touch "$S/mcp-$name"; [ -e "$HOME/.claude.json" ] || echo "{}" >"$HOME/.claude.json"
    jq --arg n "$name" ".mcpServers[\$n] = {}" "$HOME/.claude.json" >"$S/j" && cp "$S/j" "$HOME/.claude.json" ;;
  "plugin install") mkdir -p "$HOME/.claude/plugins"; F="$HOME/.claude/plugins/installed_plugins.json"; [ -e "$F" ] || echo "{}" >"$F"
    jq --arg n "$3" ".plugins[\$n] = []" "$F" >"$S/j" && cp "$S/j" "$F" ;;
  "plugin list") mkdir -p "$HOME/.claude/backups"; echo "[]" ;;
esac'
}

t_mcp_modules_add_once() {
  sandbox; fake_claude; for b in docker npx uvx; do fake $b 'exit 0'; done; export CLAUDE_KIT_SKIP_CLI=
  fake_stack; touch "$HOME/stack"
  install --yes --modules semble,wigolo,firecrawl-local
  check '! grep -q "could not add" "$HOME/.out"' "every MCP server added: $(grep -A3 "could not" "$HOME/.out")"
  : >"$HOME/cli/log"
  ia '\n'; check '[ $? = 0 ] && grep -q "Nothing to change" "$HOME/.out"' "second run: nothing to do"
  check '! grep -q "Apply these changes" "$HOME/.pre-tty" && ! grep -q "mcp add" "$HOME/cli/log"' "second run: no prompt, no re-add"
  PATH=$OLDP; export CLAUDE_KIT_SKIP_CLI=1
}

t_cancel_and_dry_run_never_call_cli() {
  sandbox; fake_claude; fake npx 'exit 0'; export CLAUDE_KIT_SKIP_CLI=
  H0=$(tree_hash)
  install --yes --dry-run --modules wigolo; check '[ "$(tree_hash)" = "$H0" ]' "dry run writes nothing"
  ia '7\nn\n'; check '[ ! -e "$HOME/.claude" ] && [ ! -e "$HOME/cli" ]' "cancel: nothing written, CLI never run"
  PATH=$OLDP; export CLAUDE_KIT_SKIP_CLI=1
}

t_unticked_homebrew_unticks_tools() {
  sandbox
  ia '5\n15\n\ny\n'; check 'awk "/\[ \] 16\. ollama/{f=1} END{exit !f}" "$HOME/.pre-tty"' "tool rows follow the Homebrew row"
  PATH=$OLDP
}

t_wanted_module_can_be_unticked() {
  printf '1\n\ny\n' >"$HOME/.pre-ans"; : >"$HOME/.pre-tty"
  CLAUDE_KIT_TTY="$HOME/.pre-ans" CLAUDE_KIT_TTY_OUT="$HOME/.pre-tty" install --modules enforcers
  check '[ -L "$HOME/.claude/hooks/statusline.sh" ] && [ ! -e "$HOME/.claude/hooks/git-guard.sh" ]' "unticked despite --modules"
}

t_invalid_settings_installs_nothing() {
  sandbox; fake_brew; mkdir -p "$HOME/.claude"; printf '{bad' >"$HOME/.claude/settings.json"
  ia '5\n\ny\n'; check '[ $? != 0 ] && [ ! -e "$HOME/brew.log" ]' "fails before any software install"
  PATH=$OLDP
}

t_new_homebrew_added_to_profile() {
  sandbox; fake_brew; mkdir -p "$HOME/hb"; mv "$HOME/bin/brew" "$HOME/hb/brew.later"
  export CLAUDE_KIT_BREW_DIRS="$HOME/hb" CLAUDE_KIT_BREW_INSTALL='mv "$HOME/hb/brew.later" "$HOME/hb/brew"'
  ia '5\n\ny\n'; check 'awk "/brew\" shellenv|brew shellenv/{n++} END{exit n != 1}" "$HOME/.zprofile"' "new terminals find brew tools: $(tail -5 "$HOME/.out")"
  export CLAUDE_KIT_BREW_DIRS="" CLAUDE_KIT_BREW_INSTALL=false; PATH=$OLDP
}

t_old_semble_entry_updated() {
  sandbox; fake_claude; fake uvx 'exit 0'; export CLAUDE_KIT_SKIP_CLI=
  echo '{"mcpServers":{"semble":{"command":"uvx","args":["--from","semble[mcp]","semble"]}}}' >"$HOME/.claude.json"
  install --yes --modules semble
  check 'grep -q "mcp remove -s user semble" "$HOME/cli/log" && grep -q "mcp add -s user semble -- uvx --python 3.12" "$HOME/cli/log"' "old kit entry replaced: $(cat "$HOME/cli/log")"
  check '! grep -q "^mcp.semble" "$HOME/.claude/claude-kit-manifest"' "an entry the kit did not add is not claimed"
  echo '{"mcpServers":{"semble":{"command":"uvx","args":["--from","semble[mcp]","semble"],"env":{"MINE":"1"}}}}' >"$HOME/.claude.json"; : >"$HOME/cli/log"
  install --yes; check '! grep -q "mcp remove" "$HOME/cli/log"' "an entry with the user's own env is left alone"
  echo '{"mcpServers":{"semble":{"command":"my-semble","args":[]}}}' >"$HOME/.claude.json"; : >"$HOME/cli/log"
  install --yes; check '! grep -q "mcp remove" "$HOME/cli/log" && ! grep -q "mcp add" "$HOME/cli/log"' "a customised entry is left alone"
  PATH=$OLDP; export CLAUDE_KIT_SKIP_CLI=1
}

# Fake npx: a half-installed cache fails like Node does, until that cache directory is gone.
fake_broken_npx() {
  mkdir -p "$HOME/my npm/_npx/abc123/node_modules" "$HOME/my npm/_npx/keep"
  fake npx 'd="$HOME/my npm/_npx/abc123"
[ -e "$d" ] && { echo "Error: Cannot find package '\''$d/node_modules/cli-cursor/index.js'\'' imported from $d/node_modules/ora/index.js" >&2; echo "  code: ERR_MODULE_NOT_FOUND" >&2; exit 1; }
case " $* " in *" --offline "*) [ -e "$HOME/cached" ] || exit 1 ;; *) touch "$HOME/cached" ;; esac'
  fake npm 'echo "$HOME/my npm"'
}
wgsetup() { bash "$KIT/modules/wigolo/setup.sh" "$@" >"$HOME/.out" 2>&1; }

t_wigolo_setup() {
  sandbox; fake_broken_npx
  wgsetup --check; check '[ $? != 0 ] && [ -d "$HOME/my npm/_npx/abc123" ]' "check reports a broken cache without touching it"
  wgsetup; check '[ $? = 0 ] && [ ! -e "$HOME/my npm/_npx/abc123" ] && [ -d "$HOME/my npm/_npx/keep" ]' "only the broken cache removed: $(tail -3 "$HOME/.out")"
  wgsetup --check; check '[ $? = 0 ]' "check: done"
  mkdir -p "$HOME/other/_npx/abc123"
  fake npx 'echo "Error: Cannot find module '\''$HOME/other/_npx/abc123/node_modules/x.js'\''" >&2; exit 1'
  wgsetup; check '[ $? != 0 ] && [ -d "$HOME/other/_npx/abc123" ]' "never removes anything outside the npm cache"
  fake npx 'echo "registry-boom" >&2; exit 1'
  wgsetup; check '[ $? != 0 ] && grep -q "registry-boom" "$HOME/.out" && [ -d "$HOME/my npm/_npx/keep" ]' "other failures shown, nothing removed"
  PATH=$OLDP
}

t_cli_error_shown() {
  sandbox; fake npx 'exit 0'; export CLAUDE_KIT_SKIP_CLI=
  fake claude 'case "$1 $2" in "mcp get") exit 1 ;; "mcp add") echo "boom-reason" >&2; exit 1 ;; esac'
  install --yes --modules wigolo; check '[ $? = 0 ]' "exit 0"
  check 'grep -q "boom-reason" "$HOME/.out" && grep -q "claude mcp add -s user wigolo" "$HOME/.out"' "real error and retry command shown"
  check '! grep -q "Install stopped" "$HOME/.out"' "a skipped item is not reported as an aborted install"
  PATH=$OLDP; export CLAUDE_KIT_SKIP_CLI=1
}

# Fake ollama: server is "up" once $HOME/up exists; pulled models are files in $HOME/models.
fake_ollama() {
  mkdir -p "$HOME/models"
  fake ollama 'case "$1" in
  list) [ -e "$HOME/up" ] ;;
  serve) touch "$HOME/up" ;;
  show) [ -e "$HOME/models/$(echo "$2" | tr "/:" "__")" ] ;;
  pull) [ -e "$HOME/up" ] || exit 1; [ -e "$HOME/nopull" ] && { echo "pull-boom" >&2; exit 1; }
        echo "$2" >>"$HOME/pulls"; touch "$HOME/models/$(echo "$2" | tr "/:" "__")" ;;
esac'
  fake brew 'exit 1'; fake open 'exit 1'
}
memsetup() { OLLAMA_WAIT=5 bash "$KIT/modules/memory/setup.sh" "$@" >"$HOME/.out" 2>&1; }

t_setup_step_failure_not_fatal() {
  sandbox; export CLAUDE_KIT_SKIP_CLI=; fake_ollama; touch "$HOME/nopull"
  OLLAMA_WAIT=5 install --yes --modules memory; check '[ $? = 0 ]' "exit 0"
  check 'grep -q "pull-boom" "$HOME/.out" && grep -q "memory setup step failed" "$HOME/.out" && ! grep -q "Install stopped" "$HOME/.out"' "real error shown, install not aborted: $(tail -8 "$HOME/.out")"
  rm "$HOME/nopull"; OLLAMA_WAIT=5 install --yes; check '[ $? = 0 ] && [ "$(wc -l <"$HOME/pulls" | tr -d " ")" = 2 ]' "re-run finishes the download"
  PATH=$OLDP; export CLAUDE_KIT_SKIP_CLI=1
}

# Fake Docker + Firecrawl: daemon is up once $HOME/daemon exists, the stack once $HOME/stack exists.
fake_stack() {
  fake docker 'echo "$@" >>"$HOME/docker.log"
case "$1" in
  info) [ -e "$HOME/daemon" ] && echo 8000000000 ;;
  compose) case "$*" in
      *" up "*) [ -e "$HOME/noup" ] && { echo "up-boom" >&2; exit 1; }; [ -e "$HOME/nostart" ] || touch "$HOME/stack" ;;
      *logs*) echo "log-boom" ;;
      *down*) rm -f "$HOME/stack" ;;
    esac ;;
esac'
  fake curl 'case "$*" in
  *v2/scrape*) [ -e "$HOME/stack" ] && echo "{\"success\":true}" ;;
  *) [ -e "$HOME/stack" ] && { echo "{\"message\":\"Firecrawl API\"}"; exit 0; }
     [ -e "$HOME/squatter" ] && { echo "something else"; exit 0; }; exit 7 ;;
esac'
  fake open 'touch "$HOME/daemon"'
}
fcsetup() { DOCKER_WAIT=3 FIRECRAWL_WAIT=3 bash "$KIT/modules/firecrawl-local/setup.sh" "$@" >"$HOME/.out" 2>&1; }

t_firecrawl_setup() {
  sandbox; fake_stack
  fcsetup --check; check '[ $? != 0 ] && [ ! -e "$HOME/docker.log" ] && [ ! -e "$HOME/daemon" ]' "check only reads"
  fcsetup; check '[ $? = 0 ] && [ -e "$HOME/daemon" ] && [ -e "$HOME/stack" ]' "starts Docker, then the stack: $(tail -3 "$HOME/.out")"
  : >"$HOME/docker.log"; fcsetup; check '[ $? = 0 ] && [ ! -s "$HOME/docker.log" ]' "already running: Docker untouched"
  fcsetup --down; check '[ ! -e "$HOME/stack" ]' "down stops it"
  touch "$HOME/squatter"; : >"$HOME/docker.log"; fcsetup
  check '[ $? != 0 ] && grep -q "3002" "$HOME/.out" && [ ! -s "$HOME/docker.log" ]' "port taken by something else: loud, no compose"
  rm "$HOME/squatter"; touch "$HOME/noup"; fcsetup; check '[ $? != 0 ] && grep -q "up-boom" "$HOME/.out"' "compose failure shown"
  rm "$HOME/noup"; touch "$HOME/nostart"; fcsetup; check '[ $? != 0 ] && grep -q "log-boom" "$HOME/.out"' "never healthy: logs shown"
  rm "$HOME/daemon"; fake open 'exit 0'; fcsetup; check '[ $? != 0 ] && grep -q "Docker did not start" "$HOME/.out"' "daemon never starts: says so"
  PATH=$OLDP
}

t_compose_is_local_only() {
  F="$KIT/modules/firecrawl-local/docker-compose.yaml"
  check '[ "$(grep -c "127.0.0.1:3002:3002" "$F")" = 1 ] && ! grep -Eq "^ *- \"?[0-9]+:[0-9]+" "$F" && ! grep -q "build:" "$F"' "API bound to localhost only, prebuilt images"
}

t_uninstall_stops_stack() {
  sandbox; fake_claude; fake_stack; fake npx 'exit 0'; export CLAUDE_KIT_SKIP_CLI=
  DOCKER_WAIT=3 FIRECRAWL_WAIT=3 install --yes --modules firecrawl-local; check '[ -e "$HOME/stack" ]' "install starts the stack: $(tail -5 "$HOME/.out")"
  uninstall --yes; check '[ ! -e "$HOME/stack" ]' "uninstall stops it"
  PATH=$OLDP; export CLAUDE_KIT_SKIP_CLI=1
}

# First launch on a real Mac: `open` blocks on a system dialog and `docker info` blocks on the half-started engine.
bounded() { perl -e 'alarm 45; exec @ARGV' "$@"; }
t_first_launch_hangs_are_bounded() {
  sandbox; fake_stack; fake open 'sleep 90'
  S=$SECONDS; DOCKER_WAIT=3 bounded bash "$KIT/modules/firecrawl-local/setup.sh" >"$HOME/.out" 2>&1
  check '[ $((SECONDS - S)) -lt 20 ] && grep -q "Docker did not start" "$HOME/.out"' "a blocking open does not hang setup"
  fake open 'exit 0'; fake docker 'sleep 90'
  S=$SECONDS; DOCKER_WAIT=3 DOCKER_PROBE=2 bounded bash "$KIT/modules/firecrawl-local/setup.sh" >"$HOME/.out" 2>&1
  check '[ $((SECONDS - S)) -lt 30 ] && grep -q "Docker did not start" "$HOME/.out"' "a blocking docker info does not hang setup"
  PATH=$OLDP
}

t_blocking_open_does_not_hang_install() {
  sandbox; fake_brew; fake npx 'exit 0'; fake open 'sleep 90'
  S=$SECONDS; ia '8\n\ny\n'; check '[ $? = 0 ] && [ $((SECONDS - S)) -lt 30 ]' "install continues while Docker opens"
  PATH=$OLDP
}

t_uninstall_keeps_record_when_stack_cannot_stop() {
  sandbox; fake_claude; fake_stack; fake npx 'exit 0'; export CLAUDE_KIT_SKIP_CLI=
  DOCKER_WAIT=3 FIRECRAWL_WAIT=3 install --yes --modules firecrawl-local
  rm "$HOME/daemon"; fake open 'exit 0'
  DOCKER_WAIT=3 uninstall --yes; check '[ $? != 0 ] && [ -e "$HOME/.claude/claude-kit-manifest" ]' "fails and keeps the install record"
  fake open 'touch "$HOME/daemon"'
  DOCKER_WAIT=6 uninstall --yes; check '[ $? = 0 ] && [ ! -e "$HOME/stack" ]' "starts Docker, stops the stack: $(tail -4 "$HOME/.out")"
  check 'grep -q "down -v" "$HOME/docker.log"' "no volumes left behind"
  PATH=$OLDP; export CLAUDE_KIT_SKIP_CLI=1
}

t_firecrawl_edges() {
  sandbox; fake_stack; fake open 'touch "$HOME/daemon" "$HOME/stack"'
  fcsetup; check '[ $? = 0 ] && ! grep -q " up " "$HOME/docker.log"' "own stack that returns with Docker is used, none started"
  rm "$HOME/stack"; touch "$HOME/nostart"
  fake curl 'case "$*" in *v2/scrape*) sleep 4 ;; *) exit 7 ;; esac'
  S=$SECONDS; fcsetup; check '[ $((SECONDS - S)) -lt 15 ]' "slow scrapes still respect the deadline"
  rm "$HOME/bin/docker"; S=$SECONDS
  PATH="$HOME/bin:/usr/bin:/bin" DOCKER_WAIT=60 bash "$KIT/modules/firecrawl-local/setup.sh" >"$HOME/.out" 2>&1
  check '[ $? != 0 ] && [ $((SECONDS - S)) -lt 10 ] && grep -q "not installed" "$HOME/.out"' "no Docker: fail at once"
  PATH=$OLDP
}

t_docker_on_path_without_credential_helper() {
  sandbox; fake_stack; mkdir -p "$HOME/app"; printf '#!/bin/sh\n' >"$HOME/app/docker-credential-desktop"; chmod +x "$HOME/app/docker-credential-desktop"
  mv "$HOME/bin/docker" "$HOME/bin/docker-real"
  fake docker 'case "$*" in *" up "*) command -v docker-credential-desktop >/dev/null || { echo "error getting credentials" >&2; exit 1; } ;; esac
exec "$HOME/bin/docker-real" "$@"'
  CLAUDE_KIT_DOCKER_BIN="$HOME/app" fcsetup; check '[ $? = 0 ] && [ -e "$HOME/stack" ]' "credential helper inside Docker.app is found: $(tail -3 "$HOME/.out")"
  PATH=$OLDP
}

t_npm_wrappers() {
  sandbox; fake npm 'echo "$@" >>"$HOME/npm.log"; echo "Build succeeded"; exit "${NPM_RC:-0}"'
  install --yes --modules pnpm
  for w in build lint test; do check '[ -x "$HOME/.local/bin/npm-$w" ]' "npm-$w installed"; done
  "$HOME/.local/bin/npm-build" >/dev/null 2>&1; "$HOME/.local/bin/npm-lint" -- --fix >/dev/null 2>&1; "$HOME/.local/bin/npm-test" -- -t x >/dev/null 2>&1
  check '[ "$(cat "$HOME/npm.log")" = "run build
run lint -- --fix
test -- -t x" ]' "runs npm, forwarding args: $(cat "$HOME/npm.log")"
  NPM_RC=3 "$HOME/.local/bin/npm-build" >/dev/null 2>&1; check '[ $? = 3 ]' "exit code kept"
  check 'grep -q "npm-build" "$KIT/modules/pnpm/files/claude-kit-rules/pnpm.rules" && ! grep -q "pnpm-[a-z]* --npm" "$KIT/modules/pnpm/files/claude-kit-rules/pnpm.rules"' "hook points npm users at npm-*"
  hook() { printf '{"tool_input":{"command":"%s"}}' "$1" | PATH="$HOME/.local/bin:$PATH" bash "$HOME/.claude/hooks/bash-wrapper-enforcer.sh" 2>&1; }
  install --yes --modules enforcers,pnpm
  check 'hook "npm run build" | grep -q "npm-build"' "raw npm run build is redirected: $(hook "npm run build")"
  for c in "npm run build:prod" "npm run lint:fix"; do check '! hook "$c" | grep -q "npm-"' "$c is not blocked"; done
  PATH=$OLDP
}

# Bitwarden helper: a fake bw whose secrets are "pw-<item>:<field>"; it needs BW_SESSION like the real one.
fake_bw() {
  fake bw 'echo "$@" >>"$HOME/bw.log"
[ "$1" = get ] || exit 1
[ -n "${BW_SESSION-}" ] || { echo "Vault is locked." >&2; exit 1; }
[ "$3" = missing ] && { echo "Not found." >&2; exit 1; }
[ "$3" = blank ] && exit 0
[ "$3" = multi ] && { printf "a\nb\n"; exit 0; }
printf "pw-%s:%s\n" "$3" "$2"'
  fake yarn 'echo "${TOKEN-}|${OTHER-}" >"$HOME/seen"; echo "${BW_SESSION-}" >"$HOME/seen.session"; echo "$@" >"$HOME/yarn.argv"; exit "${YARN_RC:-0}"'
}
WS() { "$KIT/modules/secrets/bin/with-secret.sh" "$@"; }
S=sess-4f9a

t_with_secret() {
  sandbox; fake_bw
  out=$(BW_SESSION=$S WS TOKEN=bw://npm -- yarn build 2>&1); rc=$?
  check '[ $rc = 0 ] && [ "$(cat "$HOME/seen")" = "pw-npm:password|" ] && [ "$(cat "$HOME/yarn.argv")" = build ]' "the command gets the secret: $out"
  check '[ -z "$out" ] && [ -z "${TOKEN:-}" ]' "nothing printed, caller environment untouched"
  check '[ "$(cat "$HOME/bw.log")" = "get password npm --nointeraction" ]' "one bw get, no prompt, secret and session not in any argument"
  check '[ -z "$(cat "$HOME/seen.session")" ]' "the vault session key is not handed to the command"
  check '[ -z "$(grep -rl "pw-npm" "$HOME" 2>/dev/null | grep -v "$HOME/seen$")" ] && [ -z "$(grep -rl "$S" "$HOME" 2>/dev/null)" ]' "secret and session written nowhere"
  BW_SESSION=$S WS TOKEN="bw://My Item#username" OTHER=bw://b#totp -- yarn x >/dev/null 2>&1
  check '[ "$(cat "$HOME/seen")" = "pw-My Item:username|pw-b:totp" ]' "item names with spaces, #field, two secrets"
  BW_SESSION=$S WS TOKEN=bw://multi -- yarn x >/dev/null 2>&1; check '[ "$(cat "$HOME/seen")" = "a
b|" ]' "a value with a newline arrives intact"
  # The caller controls bash's environment: none of it may make the helper show the secret.
  : >"$HOME/bashenv.sh"; printf 'export() { echo "LEAK $*" >&2; builtin export "$@"; }\n' >"$HOME/bashenv.sh"
  out=$(env SHELLOPTS=xtrace BW_SESSION=$S "$KIT/modules/secrets/bin/with-secret.sh" TOKEN=bw://npm -- yarn x 2>&1)
  check 'case "$out" in *pw-npm*|*LEAK*) false ;; esac' "SHELLOPTS=xtrace shows nothing: $out"
  out=$(env BASH_ENV="$HOME/bashenv.sh" BW_SESSION=$S "$KIT/modules/secrets/bin/with-secret.sh" TOKEN=bw://npm -- yarn x 2>&1)
  check 'case "$out" in *pw-npm*|*LEAK*) false ;; esac' "BASH_ENV is not read: $out"
  out=$(env 'BASH_FUNC_export%%=() { echo LEAK; }' BW_SESSION=$S "$KIT/modules/secrets/bin/with-secret.sh" TOKEN=bw://npm -- yarn x 2>&1)
  check 'case "$out" in *LEAK*) false ;; esac' "an exported function is not imported: $out"
  BW_SESSION=$S YARN_RC=3 WS TOKEN=bw://a -- yarn x >/dev/null 2>&1; check '[ $? = 3 ]' "exit code of the command kept"
  rm -f "$HOME/seen"
  out=$(WS TOKEN=bw://a -- yarn x 2>&1); check '[ $? = 2 ] && [ ! -e "$HOME/seen" ] && echo "$out" | grep -q "bw unlock"' "locked: says how to unlock, command not run"
  out=$(BW_SESSION=$S WS TOKEN=bw://missing -- yarn x 2>&1); check '[ $? = 2 ] && [ ! -e "$HOME/seen" ] && echo "$out" | grep -q "Not found"' "unreadable item: error shown, command not run"
  out=$(BW_SESSION=$S WS TOKEN=bw://blank -- yarn x 2>&1); check '[ $? = 2 ] && [ ! -e "$HOME/seen" ]' "empty secret: command not run"
  BW_SESSION=$S WS TOKEN=bw://a OTHER=bw://missing -- yarn x >/dev/null 2>&1; check '[ $? = 2 ] && [ ! -e "$HOME/seen" ]' "second secret fails: command not run at all"
  for bad in "TOKEN=bw://a yarn x" "1BAD=bw://a -- yarn" "A-B=bw://a -- yarn" "TOKEN=plain -- yarn" "TOKEN=bw:// -- yarn" "TOKEN=bw://-x -- yarn" "TOKEN=bw://a#bogus -- yarn" "TOKEN=bw://a# -- yarn" "PATH=bw://a -- yarn" "IFS=bw://a -- yarn" "BASH_ENV=bw://a -- yarn" "NODE_OPTIONS=bw://a -- yarn" "LD_PRELOAD=bw://a -- yarn" "DYLD_X=bw://a -- yarn" "BW_SESSION=bw://a -- yarn" "BW_CLIENTSECRET=bw://a -- yarn" "GIT_SSH_COMMAND=bw://a -- git" "GIT_ASKPASS=bw://a -- git" "FOO_COMMAND=bw://a -- x" "PAGER=bw://a -- x" "EDITOR=bw://a -- x" "BROWSER=bw://a -- x" "PERL5OPT=bw://a -- x" "RUBYOPT=bw://a -- x" "JAVA_TOOL_OPTIONS=bw://a -- x" "HOME=bw://a -- x" "SHELL=bw://a -- x" "ZDOTDIR=bw://a -- x" "TOKEN= -- yarn" "TOKEN=bw://a --" "-- yarn"; do
    # shellcheck disable=SC2086
    BW_SESSION=$S WS $bad >/dev/null 2>&1; check '[ $? = 2 ] && [ ! -e "$HOME/seen" ]' "rejected: $bad"
  done
  rm "$HOME/bin/bw"; out=$(BW_SESSION=$S WS TOKEN=bw://a -- yarn x 2>&1); check '[ $? != 0 ] && [ ! -e "$HOME/seen" ] && echo "$out" | grep -q bitwarden-cli' "no bw: says what to install"
  PATH=$OLDP
}

t_secrets_hook() {
  sandbox; fake_bw; fake_brew
  install --yes --modules enforcers,secrets; check '[ $? = 0 ] && [ -x "$HOME/.local/bin/with-secret" ]' "module installs the helper: $(tail -3 "$HOME/.out")"
  hook() { printf '{"tool_input":{"command":"%s"}}' "$1" | PATH="$HOME/.local/bin:$PATH" bash "$HOME/.claude/hooks/bash-wrapper-enforcer.sh" 2>&1; }
  for c in "bw get password x" "bw get item x" "bw get totp x" "bw list items" "bw export" "bw unlock --raw" "bw login" "bw serve" "/opt/homebrew/bin/bw get password x" 'echo $(bw get password x)' "cd x && bw get password y" "bw --session abc status" "bw --nointeraction get password x" "with-secret A=bw://a -- env" "with-secret A=bw://a -- printenv A" "true | with-secret A=bw://a -- env" "/usr/local/bin/with-secret A=bw://a -- /usr/bin/env" "with-secret A=bw://a -- bash -c 'echo \$A'" "with-secret A=bw://a -- python3 -c x" "with-secret A=bw://a -- node -e x" "with-secret A=bw://a -- tee f" "with-secret A=bw://a -- bash -lc x" "with-secret A=bw://a -- sh -ec x" "with-secret A=bw://a -- node -p x" "with-secret A=bw://a -- node --eval x" "with-secret A=bw://a -- perl -E x" "with-secret A=bw://a -- python3.12 -c x" "with-secret A=bw://a -- yarn node -e x" "with-secret A=bw://a -- awk x" "bw delete item x" "bw edit item x" "bw create item x" "bw send x" "echo \$BW_SESSION" "BW_CLIENTID=x bw status" "export BW_CLIENTSECRET=x" "with-secret A=bw://a -- nice env" "with-secret A=bw://a -- dash -c x" "with-secret A=bw://a -- bash -o posix -c x" "with-secret A=bw://a -- jq -n env"; do
    check 'hook "$c" | grep -q deny' "denied: $c"
  done
  for c in "bw status" "bw lock" "bw sync" "bw --version" "with-secret A=bw://a -- yarn build" "with-secret A=bw://a -- bash deploy.sh" "with-secret A=bw://a -- bash deploy.sh --check" "with-secret A=bw://a -- node server.js" "git stop run x"; do
    check '! hook "$c" | grep -q deny' "allowed: $c"
  done
  rm "$HOME/.local/bin/with-secret"; check 'hook "bw get password x" | grep -q deny' "rules apply even if with-secret is not on PATH"
  PATH=$OLDP
}

t_secrets_dep_row() {
  sandbox; rm "$HOME/bin/bw"  # the CLI is not there yet
  fake brew 'echo "$@" >>"$HOME/brew.log"
case "$2" in
  bitwarden-cli) printf "#!/bin/sh\nexit 0\n" >"$HOME/bin/bw"; chmod +x "$HOME/bin/bw" ;;
esac'
  ia '\ny\n'; check '[ $? = 0 ] && grep -q "\[\*\] 15\. bw.*brew install bitwarden-cli" "$HOME/.pre-tty" && ! grep -q "16\. " "$HOME/.pre-tty"' "the CLI has one checked row and nothing else is needed: $(tail -3 "$HOME/.out")"
  check 'grep -qx "install bitwarden-cli" "$HOME/brew.log" && [ -L "$HOME/.local/bin/with-secret" ]' "installed, helper linked"
  : >"$HOME/brew.log"; ia '\n'; check '[ $? = 0 ] && [ ! -s "$HOME/brew.log" ] && grep -q "Nothing to change" "$HOME/.out"' "second run installs nothing"
  PATH=$OLDP
}

# Secrets Manager helper: a fake bws whose secrets are "pw-<id>"; it needs BWS_ACCESS_TOKEN like the real one.
ID1=11111111-2222-3333-4444-555555555555; ID2=aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee; GONE=00000000-0000-0000-0000-000000000000
fake_bws() {
  fake bws 'echo "$@" >>"$HOME/bws.log"
[ "$1 $2" = "secret get" ] || exit 1
[ -n "${BWS_ACCESS_TOKEN-}" ] || { echo "Missing access token" >&2; exit 1; }
[ "$3" = 00000000-0000-0000-0000-000000000000 ] && { echo "Resource not found" >&2; exit 1; }
printf "{\"id\":\"%s\",\"value\":\"pw-%s\"}\n" "$3" "$3"'
  fake yarn 'echo "${TOKEN-}|${OTHER-}" >"$HOME/seen"; echo "${BWS_ACCESS_TOKEN-}" >"$HOME/seen.token"; exit "${YARN_RC:-0}"'
}
WB() { "$KIT/modules/bws/bin/with-bws-secret.sh" "$@"; }
T=tok-9d1c

t_with_bws_secret() {
  sandbox; fake_bws; ln -sf "$(command -v jq)" "$HOME/bin/jq"
  out=$(BWS_ACCESS_TOKEN=$T WB TOKEN=$ID1 -- yarn build 2>&1); rc=$?
  check '[ $rc = 0 ] && [ "$(cat "$HOME/seen")" = "pw-$ID1|" ]' "the command gets the secret: $out"
  check '[ -z "$out" ] && [ -z "${TOKEN:-}" ]' "nothing printed, caller environment untouched"
  check '[ "$(cat "$HOME/bws.log")" = "secret get $ID1 --output json" ]' "one bws get, id only in the arguments"
  check '[ -z "$(cat "$HOME/seen.token")" ]' "the machine token is not handed to the command"
  check '[ -z "$(grep -rl "pw-$ID1" "$HOME" 2>/dev/null | grep -v "$HOME/seen$")" ] && [ -z "$(grep -rl "$T" "$HOME" 2>/dev/null)" ]' "secret and token written nowhere"
  BWS_ACCESS_TOKEN=$T WB TOKEN=$ID1 OTHER=$ID2 -- yarn x >/dev/null 2>&1; check '[ "$(cat "$HOME/seen")" = "pw-$ID1|pw-$ID2" ]' "two secrets"
  BWS_ACCESS_TOKEN=$T YARN_RC=3 WB TOKEN=$ID1 -- yarn x >/dev/null 2>&1; check '[ $? = 3 ]' "exit code of the command kept"
  : >"$HOME/bashenv.sh"; printf 'export() { echo "LEAK $*" >&2; builtin export "$@"; }\n' >"$HOME/bashenv.sh"
  out=$(env SHELLOPTS=xtrace BASH_ENV="$HOME/bashenv.sh" BWS_ACCESS_TOKEN="$T" "$KIT/modules/bws/bin/with-bws-secret.sh" TOKEN=$ID1 -- yarn x 2>&1)
  check 'case "$out" in *pw-*|*LEAK*) false ;; esac' "caller's bash environment cannot make it show the secret: $out"
  rm -f "$HOME/seen"
  out=$(WB TOKEN=$ID1 -- yarn x 2>&1); check '[ $? = 2 ] && [ ! -e "$HOME/seen" ] && echo "$out" | grep -q BWS_ACCESS_TOKEN' "no token: says what to set, command not run"
  out=$(BWS_ACCESS_TOKEN=$T WB TOKEN=$GONE -- yarn x 2>&1); check '[ $? = 2 ] && [ ! -e "$HOME/seen" ] && echo "$out" | grep -q "not found"' "unreadable secret: error shown, command not run"
  BWS_ACCESS_TOKEN=$T WB TOKEN=$ID1 OTHER=$GONE -- yarn x >/dev/null 2>&1; check '[ $? = 2 ] && [ ! -e "$HOME/seen" ]' "second secret fails: command not run at all"
  for bad in "TOKEN=$ID1 yarn x" "1BAD=$ID1 -- yarn" "A-B=$ID1 -- yarn" "TOKEN=plain -- yarn" "TOKEN=bw://x -- yarn" "TOKEN=${ID1}0 -- yarn" "TOKEN=1111111122223333444455555555555 -- yarn" "TOKEN=zzzzzzzz-2222-3333-4444-555555555555 -- yarn" "PATH=$ID1 -- yarn" "BASH_ENV=$ID1 -- yarn" "NODE_OPTIONS=$ID1 -- yarn" "LD_PRELOAD=$ID1 -- yarn" "BWS_ACCESS_TOKEN=$ID1 -- yarn" "BWS_SERVER_URL=$ID1 -- yarn" "BW_SESSION=$ID1 -- yarn" "GIT_SSH_COMMAND=$ID1 -- git" "GIT_ASKPASS=$ID1 -- git" "SSH_ASKPASS=$ID1 -- ssh" "FOO_COMMAND=$ID1 -- x" "PAGER=$ID1 -- x" "EDITOR=$ID1 -- x" "BROWSER=$ID1 -- x" "PERL5OPT=$ID1 -- x" "RUBYOPT=$ID1 -- x" "JAVA_TOOL_OPTIONS=$ID1 -- x" "HOME=$ID1 -- x" "SHELL=$ID1 -- x" "ZDOTDIR=$ID1 -- x" "TOKEN= -- yarn" "TOKEN=$ID1 --" "-- yarn"; do
    # shellcheck disable=SC2086
    BWS_ACCESS_TOKEN=$T WB $bad >/dev/null 2>&1; check '[ $? = 2 ] && [ ! -e "$HOME/seen" ]' "rejected: $bad"
  done
  rm "$HOME/bin/bws"; out=$(BWS_ACCESS_TOKEN=$T WB TOKEN=$ID1 -- yarn x 2>&1); check '[ $? != 0 ] && [ ! -e "$HOME/seen" ] && echo "$out" | grep -q "bws module"' "no bws: says what to install"
  PATH=$OLDP
}

t_bws_hook() {
  sandbox; fake_bws; fake_brew
  install --yes --modules enforcers,bws; check '[ $? = 0 ] && [ -x "$HOME/.local/bin/with-bws-secret" ]' "module installs the helper: $(tail -3 "$HOME/.out")"
  hook() { printf '{"tool_input":{"command":"%s"}}' "$1" | PATH="$HOME/.local/bin:$PATH" bash "$HOME/.claude/hooks/bash-wrapper-enforcer.sh" 2>&1; }
  for c in "bws secret get x" "bws secret list" "bws run -- env" "bws project list" "bws config server-base x" "/opt/homebrew/bin/bws secret get x" "$HOME/.local/bin/bws secret get x" 'echo $(bws secret get x)' "cd x && bws secret get y" "bws --access-token abc secret get x" "echo \$BWS_ACCESS_TOKEN" "with-bws-secret A=$ID1 -- env" "with-bws-secret A=$ID1 -- printenv A" "true | with-bws-secret A=$ID1 -- env" "with-bws-secret A=$ID1 -- bash -lc x" "with-bws-secret A=$ID1 -- node -p x" "with-bws-secret A=$ID1 -- yarn node -e x" "with-bws-secret A=$ID1 -- awk x" "with-bws-secret A=$ID1 -- tee f" "BWS_SERVER_URL=https://x.example with-bws-secret A=$ID1 -- true" "export BWS_SERVER_URL=https://x.example" "env BWS_PROFILE=x bws --version" "BWS_CONFIG_FILE=/tmp/x bws --version" "bws -t abc --version" "with-bws-secret A=$ID1 -- nice env" "with-bws-secret A=$ID1 -- command printenv A" "with-bws-secret A=$ID1 -- xargs env" "with-bws-secret A=$ID1 -- jq -n env" "with-bws-secret A=$ID1 -- jq -n \$ENV" "with-bws-secret A=$ID1 -- dash -c x" "with-bws-secret A=$ID1 -- ksh -c x" "with-bws-secret A=$ID1 -- bash -o posix -c x" "with-bws-secret A=$ID1 -- nice bash -c x"; do
    check 'hook "$c" | grep -q deny' "denied: $c"
  done
  for c in "bws --version" "bws --help" "with-bws-secret A=$ID1 -- yarn build" "with-bws-secret A=$ID1 -- bash deploy.sh" "with-bws-secret A=$ID1 -- bash deploy.sh --check" "with-bws-secret A=$ID1 -- jq . data.json" "with-bws-secret A=$ID1 -- nice yarn build" "git stop run x"; do
    check '! hook "$c" | grep -q deny' "allowed: $c"
  done
  rm "$HOME/.local/bin/with-bws-secret"; check 'hook "bws secret get x" | grep -q deny' "rules apply even if the helper is not on PATH"
  PATH=$OLDP
}

# setup.sh installs the pinned release after checking its sha256. A fake curl hands out a zip we built.
t_bws_setup() {
  sandbox; rm -f "$HOME/bin/bws"
  mkdir -p "$HOME/fx"; printf '#!/bin/sh\necho "bws 2.1.0"\n' >"$HOME/fx/bws"; chmod +x "$HOME/fx/bws"
  (cd "$HOME/fx" && zip -q ../fx.zip bws)
  fake curl 'while [ $# -gt 0 ]; do [ "$1" = -o ] && { cp "$HOME/fx.zip" "$2"; exit 0; }; shift; done; exit 22'
  sum=$(shasum -a 256 "$HOME/fx.zip" | awk '{print $1}')
  SET() { bash "$KIT/modules/bws/setup.sh" "$@"; }
  CLAUDE_KIT_TEST_BWS_SHA256=$sum SET >"$HOME/.o" 2>&1; check '[ $? = 0 ] && [ -x "$HOME/.local/bin/bws" ] && [ -f "$HOME/.local/bin/.bws-claude-kit" ]' "installs and records that the kit did: $(cat "$HOME/.o")"
  check '"$HOME/.local/bin/bws" | grep -q 2.1.0' "the installed binary runs"
  PATH="$HOME/.local/bin:$PATH"; SET --check; check '[ $? = 0 ]' "--check passes once bws is on PATH"
  : >"$HOME/.curl.log"; fake curl 'echo called >>"$HOME/.curl.log"; exit 22'; CLAUDE_KIT_TEST_BWS_SHA256=$sum SET >/dev/null 2>&1; check '[ $? = 0 ] && [ ! -s "$HOME/.curl.log" ]' "second run downloads nothing"
  P=$PATH; PATH=${PATH#"$HOME/.local/bin:"}
  : >"$HOME/.curl.log"; fake curl 'echo called >>"$HOME/.curl.log"; exit 22'
  SET >/dev/null 2>&1; check '[ $? = 0 ] && [ ! -s "$HOME/.curl.log" ]' "installed but ~/.local/bin is not on PATH: still recognised, nothing downloaded"
  SET --check; check '[ $? = 0 ]' "--check finds it there too"
  PATH=$P
  printf '#!/bin/sh\necho mine\n' >"$HOME/.local/bin/bws"; SET --remove >/dev/null 2>&1
  check '[ -x "$HOME/.local/bin/bws" ] && [ ! -e "$HOME/.local/bin/.bws-claude-kit" ]' "--remove keeps a bws you swapped in, and forgets the marker"
  rm -f "$HOME/.local/bin/bws"; PATH=${PATH#"$HOME/.local/bin:"}
  fake curl 'while [ $# -gt 0 ]; do [ "$1" = -o ] && { cp "$HOME/fx.zip" "$2"; exit 0; }; shift; done; exit 22'
  CLAUDE_KIT_TEST_BWS_SHA256=$sum SET >/dev/null 2>&1; PATH=$P
  SET --remove >/dev/null 2>&1; check '[ ! -e "$HOME/.local/bin/bws" ] && [ ! -e "$HOME/.local/bin/.bws-claude-kit" ]' "--remove deletes what the kit installed"
  PATH=$OLDP; sandbox; rm -f "$HOME/bin/bws"
  fake curl 'while [ $# -gt 0 ]; do [ "$1" = -o ] && { cp "$HOME/fx.zip" "$2"; exit 0; }; shift; done; exit 22'
  CLAUDE_KIT_TEST_BWS_SHA256=0000 SET >"$HOME/.o" 2>&1; check '[ $? != 0 ] && [ ! -e "$HOME/.local/bin/bws" ] && grep -qi "checksum" "$HOME/.o"' "wrong sha256: refused, nothing installed"
  fake curl 'exit 22'; CLAUDE_KIT_TEST_BWS_SHA256=$sum SET >/dev/null 2>&1; check '[ $? != 0 ] && [ ! -e "$HOME/.local/bin/bws" ]' "download fails: nothing installed"
  sandbox; printf '#!/bin/sh\n' >"$HOME/bin/bws"; chmod +x "$HOME/bin/bws"; PATH="$HOME/bin:$PATH"
  SET >/dev/null 2>&1; check '[ $? = 0 ] && [ ! -e "$HOME/.local/bin/.bws-claude-kit" ]' "a bws you installed yourself is left alone"
  SET --remove >/dev/null 2>&1; check '[ -x "$HOME/bin/bws" ]' "--remove never touches a bws it did not install"
  PATH=$OLDP
}

# Arrow-key menu: keystrokes come from a file (CLAUDE_KIT_KEYS forces key mode without a terminal).
# U/D = up/down arrows. Row 1 enforcers, 5 memory, 12 secrets; Up from row 1 wraps to the Continue row.
U='\033[A'; D='\033[B'
ik() { printf '%b' "$1" >"$HOME/.pre-ans"; : >"$HOME/.pre-tty"; CLAUDE_KIT_KEYS=1 CLAUDE_KIT_TTY="$HOME/.pre-ans" CLAUDE_KIT_TTY_OUT="$HOME/.pre-tty" install; }

t_secrets_default() {
  ia '\ny\n'; check 'grep -q "\[\*\] 12\. secrets" "$HOME/.pre-tty" && [ -L "$HOME/.local/bin/with-secret" ]' "secrets is ticked and installed by default: $(tail -3 "$HOME/.out")"
  ia '\n'; check 'grep -q "secrets (installed)" "$HOME/.pre-tty"' "and stays installed on a re-run"
}

t_arrow_menu_defaults() {
  sandbox; fake_brew
  ik "$U\n\n"; check '[ $? = 0 ] && [ -L "$HOME/.claude/hooks/git-guard.sh" ] && [ -L "$HOME/.local/bin/with-secret" ]' "Up wraps to Continue, Enter accepts the defaults: $(tail -3 "$HOME/.out")"
  check 'grep -q "> .*Continue" "$HOME/.pre-tty" && grep -q "Space or Enter" "$HOME/.pre-tty"' "cursor row and hint shown"
  PATH=$OLDP
}

t_arrow_menu_toggles() {
  sandbox; fake_brew
  ik "jjjj kkkk$U\n\n"; check '[ $? = 0 ] && [ -L "$HOME/.claude/hooks/prompt-memory-inject.sh" ] && grep -qx "install ollama" "$HOME/brew.log"' "j moves, Space ticks memory (and its dependency): $(tail -3 "$HOME/.out")"
  rm -rf "$HOME/.claude" "$HOME/brew.log"
  ik "$D$D$D$D\nkkkk$U\n\n"; check '[ -L "$HOME/.claude/hooks/prompt-memory-inject.sh" ]' "Down arrows move, Enter on a row ticks it: $(tail -3 "$HOME/.out")"
  rm -rf "$HOME/.claude"
  ik " $U\n\n"; check '[ $? = 0 ] && [ ! -e "$HOME/.claude/hooks/git-guard.sh" ] && [ -L "$HOME/.claude/hooks/statusline.sh" ]' "Space unticks a default module"
  PATH=$OLDP
}

t_arrow_menu_fixed_and_cancel() {
  sandbox; fake_brew
  ik "$U\n\n"; H0=$(tree_hash)
  ik " $U\n\n"; check '[ "$(tree_hash)" = "$H0" ] && grep -q "installed already" "$HOME/.pre-tty"' "an installed module cannot be unticked, and says why"
  rm -rf "$HOME/.claude" "$HOME/.local" "$HOME/.claude-backups"; H0=$(tree_hash)
  ik 'q'; check '[ $? = 0 ] && [ "$(tree_hash)" = "$H0" ]' "q cancels, nothing written"
  ik ''; check '[ $? = 0 ] && [ "$(tree_hash)" = "$H0" ] && grep -q "Input ended" "$HOME/.pre-tty"' "keys ran out: cancelled, no loop"
  PATH=$OLDP
}

t_arrow_menu_fits_width() {
  sandbox; fake_brew
  COLUMNS=50 ik "$U\n\n"; check '! grep -q "asks before Opus" "$HOME/.pre-tty"' "rows are cut to the terminal width, so redraws stay aligned"
  PATH=$OLDP
}

t_declined_default_not_forced_on_rerun() {
  sandbox; fake_brew
  install --yes --without secrets; check '[ ! -e "$HOME/.local/bin/with-secret" ]' "declined on the first run"
  install --yes; check '[ $? = 0 ] && [ ! -e "$HOME/.local/bin/with-secret" ]' "a --yes re-run does not install what was declined: $(tail -3 "$HOME/.out")"
  ia '\n'; check 'grep -q "\[\*\] 12\. secrets" "$HOME/.pre-tty"' "an interactive re-run offers it ticked again"
  PATH=$OLDP
}

t_arrow_menu_scrolls_in_a_short_terminal() {
  sandbox; fake_brew
  LINES=14 ik "jjjjjjjjjq"
  last=$(perl -0777 -ne '@f = split /\e\[\d+A\e\[J/; print $f[-1]' "$HOME/.pre-tty")
  check 'printf "%s" "$last" | grep -q "> .*10\. plugins-extra"' "the cursor row stays on screen"
  check '! printf "%s" "$last" | grep -q " 1\. enforcers" && [ "$(printf "%s\n" "$last" | wc -l | tr -d " ")" -le 13 ]' "a frame is shorter than the terminal: $(printf "%s\n" "$last" | wc -l)"
  PATH=$OLDP
}

t_arrow_menu_application_mode_arrows() {
  sandbox; fake_brew
  ik '\033OB\033OB\033OB\033OB kkkk\033OA\n\n'; check '[ $? = 0 ] && [ -L "$HOME/.claude/hooks/prompt-memory-inject.sh" ]' "ESC O A/B arrows work too: $(tail -3 "$HOME/.out")"
  PATH=$OLDP
}

t_images_all_pinned() {
  F="$KIT/modules/firecrawl-local/docker-compose.yaml"
  check '[ "$(grep -c "image:" "$F")" = "$(grep -c "image:.*@sha256:" "$F")" ]' "every image pinned by digest"
}

t_manual_docker_app_counts() {
  sandbox; fake_brew; fake npx 'exit 0'; mkdir -p "$HOME/app"; printf '#!/bin/sh\nexit 0\n' >"$HOME/app/docker"; chmod +x "$HOME/app/docker"
  CLAUDE_KIT_DOCKER_BIN="$HOME/app" ia '8\n\ny\n'; check '[ $? = 0 ] && [ ! -e "$HOME/brew.log" ]' "an installed Docker.app is not reinstalled"
  PATH=$OLDP
}

ghsetup() { bash "$KIT/modules/github/setup.sh" "$@" >"$HOME/.out" 2>&1; }

t_git_identity() { # install.sh asks (POST steps are off in tests, so setup.sh is run by hand below)
  rm -f "$HOME/.gitconfig"
  ia '\nAda Lovelace\nnot an email\nada@example.com\ny\n'
  check '[ $? = 0 ] && grep -q "Git identity: Ada Lovelace <ada@example.com>" "$HOME/.pre-tty"' "asked for name and email: $(tail -3 "$HOME/.out")"
  check '[ "$(grep -o "GitHub email" "$HOME/.pre-tty" | wc -l | tr -d " ")" = 2 ]' "an address without @ is asked for again"
  printf '[user]\n\tname = Ada\n\temail = ada@example.com\n' >"$HOME/.gitconfig"
  ia '\n'; check '! grep -q "GitHub name" "$HOME/.pre-tty"' "already set: not asked again"
  printf '[user]\n\tname = Ada\n\temail = me@localhost\n' >"$HOME/.gitconfig"
  ia '\n'; check '! grep -q "GitHub email" "$HOME/.pre-tty" && grep -q "email = me@localhost" "$HOME/.gitconfig"' "an address already in git config is kept even without a dot"
  printf '[include]\n\tpath = %s/.gitid\n' "$HOME" >"$HOME/.gitconfig"; printf '[user]\n\tname = Ada\n\temail = ada@example.com\n' >"$HOME/.gitid"
  ia '\n'; check '! grep -q "GitHub name" "$HOME/.pre-tty"' "an identity kept in an included file counts as set"
  rm -f "$HOME/.gitconfig" "$HOME/.gitid"; ia '\nAda\nada@example.com\nn\n'; check 'grep -q "Git identity: Ada" "$HOME/.pre-tty"' "decline at the plan: asked first, nothing applied"
  rm -f "$HOME/.gitconfig"; ia '\nAda\n'; check 'grep -q "Input ended" "$HOME/.pre-tty"' "answers run out at the prompt: cancelled"
  install --yes; check '[ $? = 0 ] && grep -q "name/email not set" "$HOME/.out"' "no terminal and no flags: installs, says what is missing"
}

t_github_setup() {
  rm -f "$HOME/.gitconfig"
  CLAUDE_KIT_GIT_NAME="Grace Hopper" CLAUDE_KIT_GIT_EMAIL=grace@example.com ghsetup --check; check '[ $? != 0 ]' "check: identity still to set"
  CLAUDE_KIT_GIT_NAME="Grace Hopper" CLAUDE_KIT_GIT_EMAIL=grace@example.com ghsetup
  check '[ $? = 0 ] && grep -q "name = Grace Hopper" "$HOME/.gitconfig" && grep -q "email = grace@example.com" "$HOME/.gitconfig"' "sets both: $(tail -3 "$HOME/.out")"
  CLAUDE_KIT_GIT_NAME="Grace Hopper" CLAUDE_KIT_GIT_EMAIL=grace@example.com ghsetup --check; check '[ $? = 0 ]' "check: done"
  ghsetup --check; check '[ $? = 0 ]' "nothing asked for: nothing to do"
  rm -f "$HOME/.gitconfig"; ghsetup; check '[ $? = 0 ] && [ ! -e "$HOME/.gitconfig" ]' "empty values never write"
}

t_git_flags_skip_prompt() {
  rm -f "$HOME/.gitconfig"
  rm -rf "$HOME/.claude"; : >"$HOME/.pre-tty"; printf '\ny\n' >"$HOME/.pre-ans"
  CLAUDE_KIT_TTY="$HOME/.pre-ans" CLAUDE_KIT_TTY_OUT="$HOME/.pre-tty" install --git-name "Grace Hopper" --git-email grace@example.com
  check '[ $? = 0 ] && ! grep -q "GitHub name" "$HOME/.pre-tty" && grep -q "Git identity: Grace Hopper" "$HOME/.pre-tty"' "flags answer the prompts: $(tail -3 "$HOME/.out")"
}

t_git_identity_reaches_config() { # POST steps on: the typed identity really lands in git config
  rm -f "$HOME/.gitconfig"
  CLAUDE_KIT_SKIP_CLI='' ia '\nAda Lovelace\nada@example.com\ny\n'
  check '[ $? = 0 ] && grep -q "name = Ada Lovelace" "$HOME/.gitconfig" && grep -q "email = ada@example.com" "$HOME/.gitconfig"' "set by the install: $(tail -3 "$HOME/.out")"
  rm -f "$HOME/.gitconfig"; rm -rf "$HOME/.claude"; CLAUDE_KIT_SKIP_CLI='' install --yes --git-name "Grace Hopper" --git-email grace@example.com
  check '[ $? = 0 ] && grep -q "name = Grace Hopper" "$HOME/.gitconfig"' "flags with --yes: $(tail -3 "$HOME/.out")"
  rm -f "$HOME/.gitconfig"; rm -rf "$HOME/.claude"; install --yes --git-email nope
  check '[ $? != 0 ] && grep -q "not an email address" "$HOME/.out"' "an invalid --git-email is refused"
}

t_unticked_gh_asks_nothing() {
  sandbox; rm "$HOME/bin/gh"; fake_brew; rm -f "$HOME/.gitconfig"
  ia '15\n\ny\n'; check '[ $? = 0 ] && ! grep -q "GitHub name" "$HOME/.pre-tty" && [ ! -e "$HOME/brew.log" ]' "gh unticked: no identity question, nothing installed: $(tail -3 "$HOME/.out")"
  PATH=$OLDP
}

t_gh_missing_is_a_dep_row() {
  sandbox; rm "$HOME/bin/gh"
  fake brew 'echo "$@" >>"$HOME/brew.log"
case "$2" in
  gh) printf "#!/bin/sh\nexit 0\n" >"$HOME/bin/gh"; chmod +x "$HOME/bin/gh" ;;
esac'
  ia '\ny\n'; check '[ $? = 0 ] && grep -q "\[\*\] 15\. gh.*brew install gh" "$HOME/.pre-tty" && grep -qx "install gh" "$HOME/brew.log"' "gh has a checked row and is installed: $(tail -3 "$HOME/.out")"
  PATH=$OLDP
}

t_memory_setup() {
  sandbox; fake_ollama
  memsetup --check; check '[ $? != 0 ]' "check: models missing"
  memsetup; check '[ $? = 0 ] && [ "$(wc -l <"$HOME/pulls" | tr -d " ")" = 2 ]' "starts a stopped server, pulls both: $(tail -3 "$HOME/.out")"
  memsetup; check '[ $? = 0 ] && [ "$(wc -l <"$HOME/pulls" | tr -d " ")" = 2 ]' "second run pulls nothing"
  memsetup --check; check '[ $? = 0 ]' "check: done"
  rm "$HOME"/models/*; touch "$HOME/nopull"
  memsetup; check '[ $? != 0 ] && grep -q "pull-boom" "$HOME/.out"' "failed pull is loud"
  PATH=$OLDP
}

for t in fresh_install existing_preserved rerun_idempotent dry_run uninstall_existing uninstall_fresh \
  uninstall_after_user_edit invalid_settings no_tty_defaults without_enforcers missing_dep_skips_module \
  unknown_module rerun_keeps_edit_record missing_manifest_adopts partial_failure_undoable space_in_home replaced_link_reported git_guard enforcer_rules shipped_rules_parse plugin_marketplaces_declared stop_recursion_guard leak_grep \
  confirm_apply confirm_decline_apply confirm_toggle confirm_quit confirm_junk_reprompts confirm_eof_cancels confirm_cli_actions_asked confirm_without_locked \
  dep_row_installs dep_row_unchecked homebrew_itself_installed docker_installs_desktop_app jq_installed_from_menu installed_module_survives_missing_dep mcp_modules_add_once cancel_and_dry_run_never_call_cli unticked_homebrew_unticks_tools wanted_module_can_be_unticked invalid_settings_installs_nothing new_homebrew_added_to_profile \
  cli_error_shown setup_step_failure_not_fatal memory_setup old_semble_entry_updated wigolo_setup \
  firecrawl_setup compose_is_local_only uninstall_stops_stack manual_docker_app_counts first_launch_hangs_are_bounded blocking_open_does_not_hang_install \
  uninstall_keeps_record_when_stack_cannot_stop firecrawl_edges docker_on_path_without_credential_helper npm_wrappers git_identity github_setup git_flags_skip_prompt git_identity_reaches_config unticked_gh_asks_nothing gh_missing_is_a_dep_row with_secret secrets_hook secrets_dep_row secrets_default with_bws_secret bws_hook bws_setup arrow_menu_defaults arrow_menu_toggles arrow_menu_fixed_and_cancel arrow_menu_fits_width declined_default_not_forced_on_rerun arrow_menu_scrolls_in_a_short_terminal arrow_menu_application_mode_arrows images_all_pinned; do
  run "$t"
done
printf 'pass=%s fail=%s' "$PASS" "$FAIL"; [ "$FAIL" = 0 ] && echo || printf "%b\n" "$FAILED"
[ "$FAIL" = 0 ]
