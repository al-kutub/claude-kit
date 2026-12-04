#!/usr/bin/env bash
# PostToolUse(Edit|Write): auto-commit ~/.claude/ dotfiles on every change.
# Guard: only fires when edited file is inside ~/.claude/.

set -u

INPUT=$(cat)
FILE=$(echo "$INPUT" | jq -r '.tool_input.file_path // empty' 2>/dev/null)

[[ -z "$FILE" ]] && exit 0

DOTFILES_DIR="$HOME/.claude"

# Only act on files inside ~/.claude/
case "$FILE" in
  "$DOTFILES_DIR"/*) ;;
  *) exit 0 ;;
esac

# Run in background — non-blocking
(
  cd "$DOTFILES_DIR" || exit 0

  # Must be a git repo
  git rev-parse --git-dir > /dev/null 2>&1 || exit 0

  git add "$FILE" 2>/dev/null

  # Skip if nothing staged
  git diff --cached --quiet && exit 0

  REL="${FILE#"$DOTFILES_DIR"/}"
  git commit -m "dotfiles: update $REL" --no-gpg-sign 2>/dev/null

  # Identity and push credentials come from the user's own git config.
  git push 2>/dev/null
) &

exit 0
