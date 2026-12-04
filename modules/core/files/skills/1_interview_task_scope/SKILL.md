---
name: 1_interview_task_scope
description: Confidence-driven requirements-and-scope interview before planning or building. Use when the user says "/1_interview_task_scope <idea>", "start interview to gather requirements and full scope", or wants a vague idea scoped out.
arguments:
  - name: task_description
    description: Short description of the task/feature/idea to scope. E.g. "notify users when their session gets kicked by another login".
    required: false
---

# Interview Task Scope

Turns a rough idea into a Scope Document through a short interview that stops on **confidence**, not round count. Output is a scope doc, not a plan and not code. Never implement, plan, or spawn subagents here.

While this skill runs, skip the global "enhance this prompt y/n" step: this interview replaces it.

Detail lives in `references/` (load only when named below):
- `references/template.md`: Scope Document template (Step 3).
- `references/checks.md`: edge-case probes and "fully functional" checks (Step 2).

---

## Step 0: Size the task, read context

1. Pick a tier as an expectation, not a cap: **S** (one-sentence change) ~1 round, **M** 2-3 rounds, **L** (cross-cutting) as many as needed. The stop rule, not the tier, ends the interview.
2. If the user supplied a spec or plan file, read it and run as a **gap-check**: score it against the dimensions, ask only about the holes.
3. Read context, max 3 searches (memory first if a memory tool is available, e.g. `local-llm-memory "<idea>"`, then one code/docs query, then one more only if the task says "like X": read X). Check `.claude/scope/` for prior docs. Never ask what code or memory answers.

## Step 1: Confirm findings (one batch)

Before any open question, ask ONE `AskUserQuestion` batch: "I found X, Y, Z (stack, existing pattern, prior decision). Confirm or correct?" Corrections drop the affected scores. Then interview only true unknowns.

---

## Step 2: Confidence loop

### Dimensions (score 0-100, internal)

| # | Dimension | Full confidence means |
|---|---|---|
| 1 | Problem, users, scope | Why now, every role, concrete in/out-of-scope, phase 1 vs later |
| 2 | Behaviour and flows | Exact triggers/results, literal user-facing copy, empty/loading/error states |
| 3 | Data and integrations | What is stored, lifecycle, systems touched, migrations/backfill |
| 4 | Edge cases and failure modes | Concurrency, repeats, offline, permissions, abuse, partial failure each answered |
| 5 | Constraints and rollout | Security, privacy, perf, a11y; deploy order, flags, rollback |
| 6 | Verification | Testable done-criteria; smallest check that proves it; what must not regress |
| 7 | Design inputs | UI tasks only (visual direction, components to match). Omit for non-UI |

A score means "if I built this today, how sure am I I'd build the right thing without asking again?" Raise it only for what an answer actually settled; vague answers raise it little. Contradictions drop the affected dimension until resolved.

**High-stakes flag:** any answer touching money, auth/permissions, PII, minors, deletion or migrations makes every dimension it touches require 100.

### Stop rule (all must hold)

1. Average ≥ 90, no dimension < 80, flagged high-stakes dimensions = 100.
2. Every dimension under 100 has a named gap listed under Open Questions (blocking or not). Nothing is silently "probably fine".
3. Every unknown is answered, cut to Out of Scope, or delegated ("you decide") and logged under Assumptions.
4. Read-back passed (below).

Never inflate a score to finish. **Early exit:** if the user says "that's enough", "just build it" or "proceed", stop at once, record remaining gaps under Assumptions and Open Questions, and state the final confidence honestly (it may be below the threshold).

### Each round

1. Print ONE line: `Lowest: <dim> <score>, <dim> <score>. Asking about those.` No table.
2. Ask up to 4 questions in one `AskUserQuestion`, lowest-score and highest-impact first, answer-changes-the-build first. Do not pad with filler; do not split one topic across calls.
3. Update scores, repeat until the stop rule holds. Load `references/checks.md` once the happy path is clear, to probe edge cases and "fully functional" gaps.

### How to ask well

- One decision per question, 2-4 options, recommendation first marked "(Recommended)" with the reason.
- Get literal wording for anything user-facing.
- Batch defaults: collect every item the user may delegate into ONE `multiSelect` question ("These are my defaults. Untick any you want changed."). Unticked items settle at full credit and are logged under Assumptions.
- Probe verification before closing: smallest proving check, what must not regress.

### Read-back gate

Write the Scope Document first (Step 3), then ask ONE `AskUserQuestion` ("Does this match intent?": Yes / Needs changes). Before it, show inline, in plain words: goal, in/out of scope, edge-case decisions, every assumption, every open gap. Corrections drop the affected dimensions and the loop resumes. Only a clean "Yes" ends it.

---

## Step 3: Write the Scope Document

Load `references/template.md`. The doc MUST include a complete, extensive `## Task list` (checkboxes derived from In Scope, Edge Cases and Verification; every edge case maps to a test box) so plan mode and execution can tick it off. Save to `.claude/scope/{kebab-slug}.md` without asking (create the directory if missing); overwrite only the same task's doc. Print the full scoreboard table once, plus overall %, below-100 dimensions and assumptions, then the read-back block above. Do NOT reprint the whole doc inline: path plus the read-back block is enough.

## Step 4: Hand off

The doc is on disk, so it survives `/clear`. Print the confidence line, then make the LAST line of the reply exactly this and nothing after it:
```
Scope captured at {NN}% confidence: .claude/scope/{slug}.md
/clear enter plan mode -> .claude/scope/{slug}.md
```
