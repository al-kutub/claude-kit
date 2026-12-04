#!/usr/bin/env bash
# PostToolUse(Edit|Write): run ESLint on the single changed TS/JS file and
# inject capped errors back as additionalContext. Caps at 10 lines so it
# stays cheaper than LSP's unfiltered auto-report. Non-blocking.

set -u

INPUT=$(cat)
FILE=$(echo "$INPUT" | jq -r '.tool_input.file_path // empty' 2>/dev/null)
[[ -z "$FILE" ]] && exit 0
[[ ! -f "$FILE" ]] && exit 0

case "$FILE" in
  *.ts|*.tsx|*.js|*.jsx|*.mjs|*.cjs) ;;
  *) exit 0 ;;
esac

# Walk up to find a package.json that depends on eslint.
DIR=$(dirname "$FILE")
PKG_DIR=""
while [[ "$DIR" != "/" && -n "$DIR" ]]; do
  if [[ -f "$DIR/package.json" ]] && grep -q '"eslint"' "$DIR/package.json" 2>/dev/null; then
    PKG_DIR="$DIR"
    break
  fi
  DIR=$(dirname "$DIR")
done
[[ -z "$PKG_DIR" ]] && exit 0

ESLINT_BIN="$PKG_DIR/node_modules/.bin/eslint"
[[ ! -x "$ESLINT_BIN" ]] && exit 0

OUTPUT=$(cd "$PKG_DIR" && perl -e 'alarm shift; exec @ARGV' 10 "$ESLINT_BIN" --no-error-on-unmatched-pattern "$FILE" 2>&1)
EXIT=$?

[[ $EXIT -eq 0 ]] && exit 0

ERRS=$(echo "$OUTPUT" | grep -E '[0-9]+:[0-9]+[[:space:]]+(error|warning)' | head -10)
[[ -z "$ERRS" ]] && exit 0

jq -n --arg c "ESLint issues in $(basename "$FILE"):
$ERRS" '{
  hookSpecificOutput: {
    hookEventName: "PostToolUse",
    additionalContext: $c
  }
}'
exit 0
