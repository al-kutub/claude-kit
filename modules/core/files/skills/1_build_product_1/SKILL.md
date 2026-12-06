---
name: 1_build_product_1
description: GitHub-native execution loop for a backlog created by /1_build_product_0. Auto-picks the next unblocked open issue (respecting depends_on metadata), executes with auto-detected quality gates, empirically verifies acceptance criteria, opens a PR with an auto-populated description, and hands off session state via issue comments — no local TASK.md. Marks real progress on GitHub as it happens: assignee + project board Status move to In Progress when an issue starts, In Review when its PR ships, Done once the PR actually merges (reconciled at the start of the next run, never claimed early). Interactive mode (default, manual invocation): real plan-mode approval, one issue then stop. Autonomous mode (invoked under an active /goal session per /1_build_product_0's Gate 2 handoff): self-reviews the plan against CLAUDE.md instead of waiting, escalates invariant conflicts via a needs-human-decision label instead of self-amending, and loops through the whole unblocked backlog until done — same quality gates and empirical AC verification either way, autonomy only changes who approves the plan.
user_invocable: true
arguments:
  - name: repo
    description: owner/slug repo to work, e.g. my-org/uber-clone ({owner} below is its owner part). Optional if the current directory is already a clone of it.
    required: false
  - name: issue
    description: Specific issue number to work instead of auto-picking the next unblocked issue.
    required: false
---

## Overview

Executes one backlog issue end-to-end: plan → implement → verify → ship. The GitHub issue itself is the spec, the status tracker, and the session-handoff log — there is no local TASK.md (per `/1_build_product_0`'s GitHub-native backlog). Reads `CLAUDE.md` (binary invariants), `PRD.md`, `ARCHITECTURE.md`, `DESIGN_SPEC.md`, and `TECHNICAL_BLUEPRINT.md` at the start of every session so decisions never drift from what was scoped. Reflects real progress back to GitHub as it works — assignee + project board `Status` move when an issue starts and when it ships, not just at the very end.

**Default: one issue per invocation.** Don't chain multiple issues in a single run unless the user explicitly asks to loop — keeps each plan-mode approval meaningful and each PR reviewable.

**Mode: interactive vs autonomous.** Check whether this invocation is running under an active `/goal` session (the `◎ /goal active` indicator in context, or the invoking prompt says "autonomous mode" / "repeatedly run /1_build_product_1"). That's the only thing that changes:

- **Interactive (default, manual invocation):** Step 2's plan-mode gate is a real gate — `EnterPlanMode`, wait for the human to approve. One issue, then stop.
- **Autonomous (under `/goal`):** no human is watching this turn. Step 2 becomes a self-review against `CLAUDE.md`/`Technical Notes` instead of a wait — see Step 2 for the exact behavior. After Step 8's summary, loop back to Step 1 for the next unblocked issue instead of stopping, until none remain.

**Nothing else changes between modes.** Quality gates still run for real, Acceptance Criteria are still verified empirically, PRs are still opened not merged. Autonomy buys speed at the plan-approval step only — never at the cost of the checks that actually determine quality. Read `CLAUDE.md`/`PRD.md`/`ARCHITECTURE.md` once at the start of the run (Step 0), not re-fetched per issue — the content doesn't change mid-run except via an approved invariant amendment, which re-reads just that file.

---

## Step 0: Locate repo + load context

If `repo` arg given and the cwd isn't already that clone:
```bash
gh repo clone {repo} && cd {slug}
```
Otherwise assume cwd is the target repo; confirm with `git remote -v`.

Read, in order: `CLAUDE.md` (invariants — these are non-negotiable for this session), `PRD.md` (non-goals — do not build what's explicitly excluded), `ARCHITECTURE.md` (system design context), `DESIGN_SPEC.md` (FE work must match this, not invent its own look), `TECHNICAL_BLUEPRINT.md` (BE work must match this, not invent its own contracts).

If `CLAUDE.md`/`PRD.md`/`ARCHITECTURE.md` are missing, stop and tell the user this repo wasn't built with `/1_build_product_0` — offer to proceed without them (looser guardrails) or abort. `DESIGN_SPEC.md`/`TECHNICAL_BLUEPRINT.md` missing is non-fatal (older backlog) — note it and proceed with less design/API guidance.

**Project board lookup (once per session, not per issue):** if the repo has a project board, cache its number and the `Status` field's option IDs now — Step 1's start-marking and Step 6's ship-marking both need them:
```bash
gh project list --owner {owner} --format json -q '.projects[] | select(.title | test("{Product Name}")) | .number'
gh project field-list {project-number} --owner {owner} --format json
```
Parse the `Status` field's `id` and each option's `id` (`Backlog`/`In Progress`/`In Review`/`Done`) from the field-list output. If no project board exists, skip all board-status steps below — issue state/labels/assignee are still updated regardless, the board is a bonus view, not the source of truth.

---

## Step 1: Pick the next issue

If `issue` arg given, use it directly — skip auto-pick, but still run the dependency check below (warn, don't block, if the user explicitly named a blocked issue).

Otherwise:
```bash
gh issue list --repo {repo} --state open --json number,title,body,labels,milestone --paginate
```
Use `--paginate`, not a fixed `-L` cap — a backlog can exceed 200 issues and a hard limit silently drops candidates from consideration.
For each issue, parse the leading ` ```meta ` fenced block (`component`, `size`, `depends_on`, `files_likely_touched`). Build a candidate list:
1. Filter out any issue labeled `needs-human-decision` — those are parked pending a human call, not candidates.
2. Filter out any issue whose `depends_on` list contains a still-open issue number (check via `gh issue view {n} --json state`).
3. Among unblocked issues, sort by: earliest open milestone first, then `size:S` before `M` before `L` (small wins first for momentum), then issue number (stable tie-break).
4. Pick the first candidate.

For any issue that just became unblocked (all its `depends_on` are now closed) but still carries the `blocked` label, remove it:
```bash
gh issue edit {n} --repo {repo} --remove-label blocked
```

If no unblocked issue exists, report which open issues are blocked and on what (including any `needs-human-decision` issues), then stop. In autonomous mode under `/goal`, this is the run's natural end condition — print `BUILD_PRODUCT_RUN_COMPLETE` (or the run's stated completion marker) instead of just stopping silently.

**Reconcile pass (cheap, once per session, before picking):** GitHub is the only source of truth for whether a previously-shipped issue actually merged — this skill never merges, so a PR opened last session may have merged since. One bounded check, not a per-issue sweep, and only if a project board exists:
```bash
gh project item-list {project-number} --owner {owner} --format json -L 200
```
Inspect the actual JSON shape returned (don't assume a field name — `gh project item-list` output includes each item's linked issue, but confirm the exact path once per session before parsing). For any item whose linked issue is closed and whose `Status` isn't already `Done`, move it to `Done` (same `gh project item-edit` pattern as the ship step below). This is the only place a board item reaches `Done` — issue closure (PR merge) is the real completion signal, not anything this skill decides unilaterally.

**Mark the picked issue as started**, so GitHub reflects "someone/something is on this" the moment work begins, not only at the end:
```bash
gh issue edit {n} --repo {repo} --add-assignee @me
gh project item-edit --project-id {project-number} --id {item-id-for-issue-n} --field-id {status-field-id} --single-select-option-id {in-progress-option-id}
```
(Skip the `gh project item-edit` call if no project board exists per Step 0's lookup.) If this issue turns out blocked by a `CLAUDE.md` conflict in Step 2, the "skip and move on" path un-assigns it (`gh issue edit {n} --remove-assignee @me`) and leaves board status at `Backlog` — don't leave a false "in progress" signal on an issue nobody is actually working.

---

## Step 2: Plan-mode gate

Read the picked issue's `Technical Notes`, `Out of Scope`, `Acceptance Criteria`, and `Definition of Done` sections in full.

Enter plan mode (`EnterPlanMode`). Propose an implementation approach that:
- Is consistent with every `CLAUDE.md` invariant (cite which invariant governs each non-obvious choice)
- Matches the issue's `Technical Notes` (or explicitly flags where you're deviating and why)
- Respects `Out of Scope` — do not silently expand the story

**`CLAUDE.md` is authoritative over any issue's `Technical Notes`.** If the only viable implementation approach would violate a `CLAUDE.md` invariant, do not just deviate for this one issue — that erodes the invariant one issue at a time until it's meaningless.

**Interactive mode:** surface the conflict in the plan-mode proposal (which invariant, why it doesn't fit), propose amended wording, get explicit user approval before writing any code, then on approval edit `CLAUDE.md`, commit it (`git commit -m "Amend invariant: {summary}"`) separately from the issue's implementation commit, then proceed.

**Autonomous mode:** there's no one to approve an amendment. Do not self-amend `CLAUDE.md` unilaterally — that's exactly the drift this file exists to prevent. Instead:
```bash
echo "Autonomous execution hit a CLAUDE.md conflict: {which invariant}, {why it doesn't fit this issue}, {proposed amendment wording}. Needs a human decision before this issue can proceed." > /tmp/comment.md
gh issue comment {n} --repo {repo} --body-file /tmp/comment.md
gh issue edit {n} --repo {repo} --add-label needs-human-decision --remove-assignee @me
```
Also revert the board status Step 1 just set — this issue isn't actually being worked:
```bash
gh project item-edit --project-id {project-number} --id {item-id-for-issue-n} --field-id {status-field-id} --single-select-option-id {backlog-option-id}
```
Then skip this issue (do not implement it) and go back to Step 1 to pick the next unblocked candidate, excluding `needs-human-decision`-labeled issues from candidacy going forward.

Do not touch any files until the plan is approved (interactive) or self-review passes cleanly (autonomous). If the user re-scopes the story during interactive plan review, post the scope change as an issue comment before proceeding. Use `--body-file` for every `gh issue comment`/`gh issue edit`/`gh pr create` in this skill, never inline `--body` — comments and PR bodies quote issue prose and `git log` output, which routinely contain apostrophes and backticks that break shell quoting:
```bash
echo "Scope adjusted this session: {what changed and why}" > /tmp/comment.md
gh issue comment {n} --repo {repo} --body-file /tmp/comment.md
```

---

## Step 3: Execute

Implement per the approved plan.

**Quality gates — auto-detect, don't assume:**
- Node/JS: check `package.json` for `build`/`test`/`lint` scripts, run whatever exists (`npm run build`, etc.)
- Python: check `pyproject.toml`/`setup.cfg`/`Makefile` for equivalent targets
- .NET/other stacks: check for `Makefile`, CI workflow files (`.github/workflows/*.yml`) to infer the real gate commands the project already trusts
- If a gate script doesn't exist for this repo, skip it — don't invent one that isn't part of the project's own definition of "passing"

Never skip or suppress a failing gate to force a green run. Fix the root cause. If a gate fails for reasons outside this issue's scope (pre-existing breakage), stop and tell the user — don't silently work around it.

---

## Step 4: Verify Acceptance Criteria (empirically, not by assertion)

For each `- [ ]` line under Acceptance Criteria: actually exercise the behavior (run it, hit the endpoint, render the component) before checking it off. This mirrors the project's `verify` skill discipline — a passing build is not evidence the feature works.

**`gh issue edit --body` replaces the entire body, not just a section.** Never pass a partial or hand-reconstructed body — it silently wipes the `meta` block, Technical Notes, Test Scenarios, everything else you didn't retype. Read-modify-write the full body instead:

```bash
gh issue view {n} --repo {repo} --json body -q .body > /tmp/issue-body.md
# edit /tmp/issue-body.md in place: '- [ ]' → '- [x]' only for criteria you personally verified this session
gh issue edit {n} --repo {repo} --body-file /tmp/issue-body.md
```

Same quoting hazard as `/1_build_product_0`'s issue creation applies here — always `--body-file`, never inline `--body`, since the body contains a ` ```meta ` fence and prose with apostrophes.

Any criterion you couldn't verify this session (blocked on an external service, needs data you don't have) stays unchecked — note why in the Step 5 comment. Do not check a box you didn't verify.

---

## Step 5: Progress handoff comment

This comment **is** the session-handoff artifact — the next `/1_build_product_1` invocation (this session or a future one) reads it instead of a TASK.md notes field. Write it to a scratch file first, then `--body-file`:

```
## Session update
**Done:** {what was implemented/verified}
**Remaining:** {what's left, or 'none — ready to ship'}
**Decisions:** {anything non-obvious decided this session and why}
**Next:** {what the next session should pick up, or 'proceeding to PR'}
```

```bash
gh issue comment {n} --repo {repo} --body-file /tmp/session-update.md
```

---

## Step 6: Ship (only if every Acceptance Criteria is checked, and the Definition of Done items that *can* be true pre-ship are)

The template's Definition of Done is: implementation matches Technical Notes, all AC verified, quality gates pass. Those three are gate conditions checked *before* this step. (`/1_build_product_0`'s template deliberately excludes "PR opened referencing this issue" from the DoD list for exactly this reason — it can't be true until this step completes, so it's not a precondition for reaching this step, it's this step's outcome.)

If Acceptance Criteria are only partially done, skip this step entirely — Step 5's comment is the stopping point, issue stays open, no PR.

Otherwise:

```bash
BASE_BRANCH=$(gh repo view {repo} --json defaultBranchRef -q .defaultBranchRef.name)
git checkout -b feat/{issue-number}-{slug}
git add {changed files}
git commit -m "{concise summary}

Closes #{issue-number}"
git push -u origin feat/{issue-number}-{slug}
```

Open the PR with a description auto-populated from the issue, not hand-written from scratch. Write it to a scratch file first — same quoting hazard as issue bodies (git log output can contain backticks/quotes from commit messages):

```bash
cat > /tmp/pr-body.md << 'PRBODY'
Closes #{issue-number}

## Summary
{issue's Description section, condensed}

## Changes
{output of: git log --oneline $BASE_BRANCH..HEAD}

## Test plan
{issue's Test Scenarios section + how each was verified in Step 4}
PRBODY

gh pr create --repo {repo} \
  --title "{issue title}" \
  --body-file /tmp/pr-body.md \
  --base "$BASE_BRANCH"
```

Mark the board — PR opened, work is done, waiting on review/merge, not "in progress" anymore:
```bash
gh project item-edit --project-id {project-number} --id {item-id-for-issue-n} --field-id {status-field-id} --single-select-option-id {in-review-option-id}
```

Note: the issue auto-closes on PR **merge** (via `Closes #N`), not on PR creation — don't report the issue as closed until the PR actually merges (Step 1's reconcile pass catches this and moves the board to `Done` on a later run). If the repo requires review, say so and stop here; don't merge on the user's behalf without being asked.

---

## Step 7: Milestone check

```bash
gh api repos/{repo}/milestones/{milestone-number}
```
If `closed_issues == open_issues + closed_issues` (100%), report the milestone as complete and note the next milestone's first unblocked issue as a preview.

---

## Step 8: Summary

```
Issue worked:   #{n} — {title}
Outcome:        {shipped (PR #X) | partial progress, issue open | blocked, see comment | needs-human-decision}
Board status:   {In Progress | In Review | Backlog (reverted, needs-human-decision)}
Reconciled:     {N issues moved to Done this session (merged since last run)}
AC verified:    {checked}/{total}
Quality gates:  {which ran, pass/fail}
Milestone:      {name} — {closed}/{total} issues
Next unblocked: #{n} — {title} (run /1_build_product_1 again, or /1_build_product_1 {n} to target it directly)
```

**Interactive mode:** stop here.

**Autonomous mode:** if a next unblocked issue exists, loop back to Step 1 immediately — don't wait for a prompt. If none exists, run the final audit specified in the `/goal` condition (re-run quality gates repo-wide, spot-check a sample of closed issues' AC against their PRs, confirm milestone completion via `gh api`), then print `BUILD_PRODUCT_RUN_COMPLETE` with total issues shipped, milestone status, and the list of any `needs-human-decision` issues left for the human.

---

## Rules

- Never skip the plan-mode gate's *substance* — autonomous mode changes who approves it (self-review vs human), not whether the plan gets checked against `CLAUDE.md` and `Technical Notes` first.
- Never check an Acceptance Criteria box without empirically verifying it — in either mode.
- Never invent a quality gate the repo doesn't already define — in either mode.
- Never merge a PR without explicit user instruction — autonomous mode ships PRs, it does not merge them.
- Never self-amend `CLAUDE.md` in autonomous mode — label `needs-human-decision` and move on instead.
- One issue per invocation in interactive mode; loop through the whole unblocked backlog in autonomous mode. Never blend the two — check which mode applies once, at the start, not per issue.
- Reflect real status to GitHub as work happens, not just at the end: assignee + board `In Progress` when picked, `In Review` when shipped, `Done` only once the issue actually closes (never claim `Done` before that's true).
