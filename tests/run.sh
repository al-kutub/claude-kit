#!/usr/bin/env bash
# Installer + hook scenarios, each in a throwaway HOME. Usage: tests/run.sh [name-filter]
# Checks are single-quoted strings eval-ed later, on purpose.
# shellcheck disable=SC2016,SC2034,SC2012
set -u
KIT=$(cd "$(dirname "$0")/.." && pwd)
FILTER="${1:-}"
PASS=0 FAIL=0 FAILED=""
export CLAUDE_KIT_SKIP_CLI=1 CLAUDE_KIT_TTY=/nonexistent/tty

ok()   { PASS=$((PASS + 1)); }
bad()  { FAIL=$((FAIL + 1)); FAILED="$FAILED\n  $T: $1"; }
check() { if eval "$1"; then ok; else bad "$2"; fi; }

new_home() { HOME=$(mktemp -d); export HOME; }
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

E11='\n\n\n\n\n\n\n\n\n\n\n'  # accept all 11 optional-module defaults

t_confirm_apply() {
  ia "${E11}y\ny\n"; check '[ $? = 0 ]' "exit 0: $(tail -3 "$HOME/.out")"
  check '[ -L "$HOME/.claude/hooks/statusline.sh" ] && [ -L "$HOME/.claude/hooks/git-guard.sh" ]' "defaults installed: core + enforcers"
  check '[ ! -e "$HOME/.local/bin/pnpm-build" ]' "non-default module not installed"
  check 'grep -q "Planned changes" "$HOME/.pre-tty" && grep -q "Apply these changes" "$HOME/.pre-tty"' "plan shown, apply asked"
  check 'grep -q "\[1/11\] enforcers" "$HOME/.pre-tty" && grep -q "\[2/11\] rtk" "$HOME/.pre-tty" && grep -q "You selected" "$HOME/.pre-tty"' "one question per module, then summary"
}

t_confirm_decline_apply() {
  H0=$(tree_hash)
  ia "${E11}y\nn\n"; check '[ $? = 0 ]' "exit 0"
  check '[ "$(tree_hash)" = "$H0" ]' "nothing written"
  check '[ ! -e "$HOME/.claude-backups" ] && grep -q "Cancelled" "$HOME/.out"' "no backup, cancelled"
}

t_confirm_back_to_menu() {
  ia "${E11}n\n\n\ny\n\n\n\n\n\n\n\n\ny\ny\n"; check '[ $? = 0 ]' "exit 0: $(tail -3 "$HOME/.out")"
  check '[ -L "$HOME/.local/bin/pnpm-build" ]' "answer changed on second pass is applied"
  check '[ "$(grep -c "^\[1/11\]" "$HOME/.pre-tty")" = 2 ]' "questions asked again after declining"
}

t_confirm_junk_reprompts() {
  ia "maybe\n${E11}y\ny\n"; check '[ $? = 0 ]' "exit 0"
  check 'grep -q "Please answer y or n" "$HOME/.pre-tty" && [ -L "$HOME/.claude/hooks/statusline.sh" ]' "junk re-asked, then accepted"
}

t_confirm_eof_cancels() {
  H0=$(tree_hash)
  ia "${E11}y\n"; check '[ "$(tree_hash)" = "$H0" ] && grep -q "Input ended" "$HOME/.pre-tty"' "answers ran out at the apply prompt: cancelled, nothing written"
  ia '\n\n'; check '[ "$(tree_hash)" = "$H0" ] && grep -q "Input ended" "$HOME/.pre-tty"' "answers ran out mid-questions: cancelled, no loop"
}

t_confirm_cli_actions_asked() { # plugin/MCP/setup calls are part of the plan, even when no file changes
  mkdir -p "$HOME/bin"; printf '#!/bin/sh\necho "$@" >>"%s/claude.log"\n' "$HOME" >"$HOME/bin/claude"; chmod +x "$HOME/bin/claude"
  OLDP=$PATH; PATH="$HOME/bin:$PATH"; export CLAUDE_KIT_SKIP_CLI=
  install --yes; check 'awk "/plugin install/{f=1} END{exit !f}" "$HOME/claude.log"' "first run installs plugins via the CLI"
  : >"$HOME/claude.log"
  ia "${E11#??}y\nn\n"  # enforcers is already installed, so 10 questions
  check '[ ! -s "$HOME/claude.log" ]' "declined: the claude CLI was not called"
  check 'grep -q "would install plugin" "$HOME/.pre-tty" && grep -q "Cancelled" "$HOME/.out"' "plugin step listed and asked even with no file changes"
  PATH=$OLDP; export CLAUDE_KIT_SKIP_CLI=1
}

t_confirm_without_skips_question() {
  : >"$HOME/.pre-tty"; printf '\n\n\n\n\n\n\n\n\n\ny\ny\n' >"$HOME/.pre-ans"
  CLAUDE_KIT_TTY="$HOME/.pre-ans" CLAUDE_KIT_TTY_OUT="$HOME/.pre-tty" install --without enforcers
  check 'grep -q "skipped (--without)" "$HOME/.pre-tty" && ! grep -q "Install enforcers?" "$HOME/.pre-tty"' "--without module is not asked"
}

for t in fresh_install existing_preserved rerun_idempotent dry_run uninstall_existing uninstall_fresh \
  uninstall_after_user_edit invalid_settings no_tty_defaults without_enforcers missing_dep_skips_module \
  unknown_module rerun_keeps_edit_record missing_manifest_adopts partial_failure_undoable space_in_home replaced_link_reported git_guard enforcer_rules shipped_rules_parse stop_recursion_guard leak_grep \
  confirm_apply confirm_decline_apply confirm_back_to_menu confirm_junk_reprompts confirm_eof_cancels confirm_cli_actions_asked confirm_without_skips_question; do
  run "$t"
done
printf 'pass=%s fail=%s' "$PASS" "$FAIL"; [ "$FAIL" = 0 ] && echo || printf "%b\n" "$FAILED"
[ "$FAIL" = 0 ]
