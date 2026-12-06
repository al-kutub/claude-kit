---
name: 1_worktree_merge
description: Commit the current worktree's changes, merge the worktree branch into the integration branch (`develop` if the repo has one, else the default branch), then delete the worktree. Use when work in a git worktree is done and ready to land.
user_invocable: true
arguments:
  - name: commit_message
    description: "Commit message for the worktree changes (format: '{Short Title} - {description}', imperative, no AI attribution)"
    required: true
---

# Worktree Merge

Land a finished worktree: commit, merge into the integration branch, delete the worktree. Integration branch = `develop` if it exists, else the repo's default branch (`git symbolic-ref --short refs/remotes/origin/HEAD`, minus `origin/`). Nothing else.

## Steps

### 1. Commit the worktree

- `git status --short` in the worktree - confirm what's changed.
- Stage the relevant files (not `-A` blindly if unrelated junk is present).
- Commit with the given message.

### 2. Merge into the integration branch

- Exit the worktree back to the main repo checkout (`ExitWorktree` with `action: "keep"` if this is an active EnterWorktree session).
- Checkout/confirm on the integration branch.
- `git merge --no-ff <worktree-branch> -m "Merge branch '<worktree-branch>' into <integration-branch>"`.
- If a merge conflict occurs, resolve it (keep both sides for anything additive like changelogs/lists; ask the user if the conflict is a genuine logic clash), stage, and `git commit --no-edit`.
- **Verify**: `git rev-parse HEAD` and `git log --oneline` to confirm the worktree branch's commit is actually an ancestor of the new integration-branch HEAD. "Already up to date" when real work was expected is a failure - stop and investigate, don't proceed.

### 3. Delete the worktree

- `git worktree remove <path>` then `git branch -d <worktree-branch>`.
- If already merged, `-d` (not `-D`) should succeed - if it refuses, stop and check why before forcing.

## Report

One line: commit SHA, merge SHA, confirmation the worktree/branch are gone.
