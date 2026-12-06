---
name: 1_session_handoff
description: Synthesize the current conversation into a dense handoff brief and write it to .session_handoff/{N}_{title}.md in the project root. Checks uncommitted git changes; everything else from session context. Use before /clear or when switching to a new chat.
user_invocable: true
allowed-tools:
  - Bash
  - Write
---

# Session Handoff

## Step 1: Get current state

```bash
git status --short && git diff --stat HEAD
ls .session_handoff/ 2>/dev/null | sort -V | tail -1
```

The `ls` output is the last handoff filename (e.g. `3_some-title.md`). Parse the leading number — next file is N+1. If dir is empty or missing, start at 1.

## Step 2: Synthesize brief

Use git output + conversation context. Do NOT read any other files.

Brief format — skip sections with nothing to say (omit header too):

```
# Session Handoff — {DATE}

## Project / Branch
{repo} | {branch} | {deploy state if relevant}

## What Happened
{Bullets — specific, technical, chronological. File paths, function names, commit hashes where known.}

## Current State
**Uncommitted:** {files + one-line description each, or "none"}
**Pending / blocked:** {unfinished work, open questions, blockers}

## Decisions Made
{Non-obvious choices — why X over Y, ruled-out approaches, hard-won discoveries. Skip the obvious.}

## Next Steps
{Priority-ordered concrete actions. "Fix X in Y" not "continue work".}

## Must-Know for New Window
{Max 5 bullets. Only what a fresh Claude would get wrong. Skip anything already in CLAUDE.md.}
```

## Step 3: Write to file

1. Pick a succinct kebab-case title from the session's main theme (e.g. `invoice-cancel-fix`, `gradebook-modal-backdrop`, `sticky-filter-bar`)
2. Determine next increment N from the `ls` output (or 1 if none)
3. Write the brief to `.session_handoff/{N}_{title}.md` — create the dir if needed via the Write tool path

## Rules

- Specific beats vague. "Removed redundant `refetch()` at page.tsx:1639" not "fixed a bug."
- Under 40 lines total.
- After writing, print: `Saved → .session_handoff/{filename}` — nothing else.
