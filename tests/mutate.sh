#!/bin/bash
# shellcheck disable=SC2016
# Each mutation must make tests/run.sh fail; prints SURVIVED otherwise. Run inside the test container.
SRC=$(cd "$(dirname "$0")/.." && pwd)
fail=0
mut() { # name file python-replace-old python-replace-new
  D=$(mktemp -d); cp -R "$SRC/." "$D/"
  python3 - "$D/$2" "$3" "$4" <<'PY'
import sys; p,a,b=sys.argv[1:]; t=open(p).read(); assert a in t, a; open(p,'w').write(t.replace(a,b,1))
PY
  if bash "$D/tests/run.sh" >"$D/.res" 2>&1; then echo "SURVIVED: $1"; fail=1; else echo "killed: $1 ($(head -1 "$D/.res"))"; fi
}
mut user-wins install.sh 'if has($k) then .[$k] |= kmerge($f[$k]) else' 'if false then . else'
mut no-hook-dedupe install.sh 'and any(.hooks[]?; .command == $h.command)) then .' 'and false) then .'
mut no-backup-mv install.sh 'then mv "$t" "$BK/$rel";' 'then rm -rf "$t";'
mut no-local-md install.sh 'plan write "$LOCAL_MD" "$STAGE/CLAUDE.local.md"
elif' ':
elif'
mut no-apply-confirm install.sh 'ask "Apply these changes?" y ||' 'ask "Apply these changes?" y || true ||'
mut no-menu install.sh '[ $INTERACTIVE = 1 ] && menu' ':'
mut mcp-name-after-env modules/firecrawl-local/module.conf 'MCP_ADD="firecrawl-local -e FIRECRAWL_API_URL=http://localhost:3002' 'MCP_ADD="-e FIRECRAWL_API_URL=http://localhost:3002 firecrawl-local'
mut memory-no-skip modules/memory/setup.sh 'have "$m" || ollama pull' 'ollama pull'
mut dry-run-writes install.sh 'if [ $DRY = 1 ]; then' 'if false; then'
mut no-invalid-check install.sh 'if [ -e "$SETTINGS" ] && ! jq empty "$SETTINGS" 2>/dev/null; then' 'if false; then'
mut uninstall-no-restore uninstall.sh 'then run cp -pPR "$b/$rel" "$p"' 'then :'
mut uninstall-no-rmdir uninstall.sh '&& run rmdir "$d"' '&& :'
mut uninstall-no-aside uninstall.sh 'run cp -pPR "$p" "$ASIDE/$rel"' ':'
mut guard-no-attrib modules/enforcers/files/hooks/git-guard.sh 'claude-session:|' 'zzz-nope:|'
mut enforcer-no-proxy modules/enforcers/files/hooks/bash-wrapper-enforcer.sh '[ -n "$MSG" ] && deny "'"'"'$INNER' ':; [ -n "" ] && deny "'"'"'$INNER'
mut enforcer-ignores-binary modules/enforcers/files/hooks/bash-wrapper-enforcer.sh 'command -v "$need" >/dev/null 2>&1 || continue' ':'
mut no-recursion-guard modules/memory/files/hooks/stop-memory-extract.sh '[ "${CLAUDE_KIT_IN_HOOK:-}" = 1 ] && exit 0' ':'
mut leak-no-users scripts/leak-grep.sh "'/Users/[[:alpha:]]' " ''
exit $fail
