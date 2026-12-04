---
name: 1_build_product_0
description: Take a few-word product idea (e.g. "Build a Uber Clone"), interview for the material unknowns (stack, integrations, scope, audience), then role-play a full cross-functional team (CEO, PO, TPM, Architect, FE/BE Devs, QA, DevOps) to draft an unambiguous PRD, architecture, invariants, and a full-spec backlog — gated by a falsifiability + coverage-completeness self-critique and two human checkpoints (plan review before anything touches GitHub, backlog review before autonomous execution) — then create the GitHub repo, roadmap (milestones), and GitHub Issues/Project board, and hand off a ready-to-paste /goal line that drives /1_build_product_1 through the entire backlog autonomously. Hands off scoping-phase continuation via /loop when a run is rate-limited or too large for one sitting.
user_invocable: true
arguments:
  - name: goal
    description: Short product goal, e.g. "Build a Uber Clone" or "Build a Notion clone for recipes".
    required: false
---

## Overview

Idea in → GitHub repo out, fully and unambiguously scoped, with a ready-to-paste `/goal` line that drives the whole backlog to completion autonomously. No code is scaffolded by this skill — it defines scope with zero ambiguity; `/1_build_product_1` executes it, one issue at a time or under `/goal`.

Issue format: a `## Description` + `## Acceptance Criteria` pattern, beefed up into a full mini-spec per issue (see `scripts/create_backlog.py`'s issue schema, used in Steps 4-6).

**Ambiguity is the enemy.** Every epic must trace back to a PRD scope line or success criterion — no orphan scope. Every issue must be independently understandable by an agent with zero conversation history: it will be picked up cold, in a fresh session, by `/1_build_product_1`.

**Division of labor:** `PRD.md` / `ARCHITECTURE.md` / `CLAUDE.md` are static reference (why/what/how, written once, rarely changes) — `CLAUDE.md` auto-loads every Claude Code session, the other two are read explicitly by `/1_build_product_1`. GitHub Issues are dynamic state (what's next, blocked-on-what, session handoff via comments) — no local TASK.md duplicates that job. `CLAUDE.md` is authoritative: if implementing an issue would require violating an invariant, the invariant gets amended (with user approval) before the issue proceeds, not silently overridden per-issue.

**Two human gates, no more.** Gate 1 (below, after the draft is self-critiqued, before anything touches GitHub) and Gate 2 (after the backlog is fully created, before autonomous execution starts). Between and after those, this skill and `/1_build_product_1` run unsupervised.

---

## Step 0: Auth + input

```bash
gh auth refresh -h github.com -s project,read:project
```

The `project`/`read:project` scopes aren't on a default `gh` token — the backlog script's `gh project create` call (Steps 4-6) fails silently without them, so refresh up front.

Pick `{owner}`, the GitHub user or org that will own the repo: ask via `AskUserQuestion`, offering the active `gh` user (`gh api user -q .login`) and its orgs (`gh api user/orgs -q '.[].login'`). Use it everywhere `{owner}` appears below.

If `goal` argument missing, ask for it directly (one question, no AskUserQuestion needed for a single free-text ask).

Derive a kebab-case slug from the goal (max 4 words, drop filler like "build a"). E.g. "Build a Uber Clone" → `uber-clone`.

Confirm the slug (and let the user edit it) via `AskUserQuestion` before creating anything — never create the repo silently.

---

## Step 0.5: Interview (fill the material gaps, don't ask what's already known)

A few-word goal under-specifies everything the personas in Step 1 need to avoid inventing unstated assumptions. Walk this checklist and ask about whatever the goal string + memory don't already answer:

| Category | Why it matters here |
|---|---|
| **Target platform/surface** | Web, mobile, both, admin-only — forks the Architect's stack choice and the FE stories entirely. |
| **Stack/framework preference** | Any existing preference (React vs Vue, Next.js vs plain, Postgres vs Mongo) — otherwise the Architect persona picks and that choice becomes a `CLAUDE.md` invariant no one asked for. |
| **Integration anchors** | Auth provider, payments, maps/geo, notifications, hosting target — these lock in real epics and DevOps issues. |
| **Product ambition** | How wide the feature set is — directly sizes the PO's epic list. Every epic that makes the list ships at production quality; there's no thin cut. If the goal is genuinely broad (e.g. a full rideshare platform), the backlog is long and phased by build order, not shrunk to a "V1." |
| **Primary audience** | Solo/internal tool vs public consumer product — drives auth rigor, onboarding, error tolerance in every story's AC. |
| **Performance/scale constraints** | Only ask if non-trivial for this kind of product (e.g. real-time matching for a rideshare clone is not optional context). |
| **Known unknowns** | Anything the user already knows they're unsure about — surface it explicitly so it becomes a PRD open question, not a silent assumption. |

**Process:** for each category, check if the goal string or memory already answers it (query `local-llm-memory` first if it is installed). Only the genuine gaps become questions. Ask in **one batch of up to 4** via `AskUserQuestion`; a second batch only if the goal is unusually thin. If truly nothing is missing, say "No clarifying questions — proceeding from your goal + memory" and move on. Never pad questions the goal already answered.

Everything answered here gets fed into the CEO/PO/Architect prompts in Step 1 as given constraints, not decisions those personas have to invent.

---

## Step 1: Persona synthesis (single pass, sequential role-play)

Nothing is written anywhere yet — this and Step 2 are pure in-context drafting. Work through each persona in order, in-context, each building on the prior persona's output. Do not spawn subagents for this — stay in one thread and write as each persona.

### CEO
Mission: maximize business value, growth, customer success. Decision style: data-driven, strategic, comfortable with incomplete information, impact over implementation.
Produce: 2-3 sentence vision, target users, 3-5 measurable success metrics, one-line competitive angle.

### Product Owner (PO)
Mission: build the right product by maximizing customer value. Decision style: customer-first, says no to low-value work.
Produce jointly with CEO, **before** any epic breakdown, a **PRD** (written to file in Step 3):
- Problem statement (what pain, for whom)
- Audience (primary user roles)
- In-scope (what this product does, top-level)
- **Non-goals** (explicit exclusions — things a reasonable reader might assume are in scope but aren't; this is the ambiguity killer)
- Success criteria (testable, tied to CEO's metrics)
- Constraints (timeline, platform, budget-of-effort signals if any)

Then produce 5-10 epics (scale to goal complexity), each with a user-value statement and a **one-line pointer to which PRD scope line or success criterion it satisfies**. Any epic that can't point to a PRD line gets cut or the PRD gets amended — never leave an orphan epic. Every epic that survives is in scope for production — this is not an MVP exercise; if the goal calls for a full-featured product, the epic list reflects that in full, not a trimmed-down first cut.

### Technical Program Manager (TPM)
Mission: deliver complex initiatives on time with minimal risk. Decision style: process-oriented, risk-aware.
Produce: sequence the PO's epics into **3-5 phases** (milestone candidates, e.g. Foundation / Core / Extended / Hardening) — number and names driven by goal complexity, not fixed. **Phases are build order, not scope reduction** — every epic in every phase ships at full production quality; a later phase means "built after its dependencies exist," not "cut for later" or "nice to have." Flag cross-epic dependencies and top 2-3 delivery risks per phase.

### Software Architect
Mission: design scalable, secure, maintainable systems. Decision style: long-term thinking, prefers simplicity over unnecessary complexity.
Produce: system design — services/components, data model sketch, key APIs, tech stack choice with rationale, scalability/security notes. This becomes `ARCHITECTURE.md`. Also produce a handful of architecture-level backlog issues (e.g. "Define data model for X", "Stand up API gateway") labeled `persona:architecture`.

Additionally, distill the stack/pattern decisions into **5-10 binary invariants** — `NEVER [X]` / `ALWAYS [Y]` rules, not prose (e.g. "NEVER use Redux — use Zustand for simpler API and smaller bundle", "ALWAYS access the DB through the service layer, never directly from route handlers"). These become `CLAUDE.md` (Step 3) so any downstream execution agent (`/1_build_product_1`) inherits the decisions instead of re-deriving or drifting from them.

### Senior Frontend Developer
Mission: build intuitive/performant UI. Decision style: user-centric, pragmatic.

First, identify the design system: check memory and the Step 0.5 interview answers for an existing preference (a specific component library, an internal design system, a tweakcn theme, shadcn, Ant Design, etc). If one applies, adopt it explicitly and name it — don't reinvent tokens a real library already provides. If nothing applies (genuinely new visual identity, or the interview didn't surface a preference), define one from scratch — invoke this environment's `design-system` skill to do it properly (it references tweakcn.com's theme editor, falls back to Ant Design principles) rather than improvising tokens inline.

Produce first, before any FE stories: a full **`DESIGN_SPEC.md`** (written to file in Step 3) — not a vibe, an actual spec:
- Design system: which one (named library/theme, or "custom" with rationale) and why it fits this product
- Design tokens: color palette, typography scale, spacing/grid system — pulled from the chosen design system where one applies, defined fresh only where it doesn't
- Component inventory: every reusable component this product needs, with states (default/hover/loading/disabled/error/empty) — flag which come from the design system as-is vs need custom work
- Screen-by-screen layout: every screen implied by the epics — structure, key elements, responsive/breakpoint behavior
- Core user flows: step-by-step through each epic's primary flow (what the user sees at each step)
- Accessibility notes: contrast, keyboard nav, screen-reader concerns specific to this product

Then break every FE-facing epic into concrete implementable stories. Each story's `Technical Notes` must cite the specific `DESIGN_SPEC.md` screen/component/flow it implements — not a vague "match the design," the actual section name.

### Senior Backend Developer (with Software Architect)
Mission: build reliable/scalable services. Decision style: reliability-first, pragmatic.

Produce jointly with the Architect, before any BE stories: a full **`TECHNICAL_BLUEPRINT.md`** (written to file in Step 3) — this elaborates `ARCHITECTURE.md`'s system-level design into implementation-level detail:
- Every API endpoint: method, path, request schema, response schema, status codes, auth requirement
- Every data entity: fields, types, constraints, indexes, relationships
- Key service-to-service call sequences for the product's core flows (who calls whom, in what order, what can fail)
- Error handling & retry strategy for external dependencies
- Auth/session flow, concretely (token type, expiry, refresh mechanism)
- Non-functional targets that matter for this product (latency, throughput, consistency guarantees)

Then break every BE-facing epic into concrete implementable stories. Each story's `Technical Notes` must cite the specific `TECHNICAL_BLUEPRINT.md` endpoint/entity/sequence it implements.

**Both personas' stories are full mini-specs** (see `scripts/create_backlog.py`'s issue schema, used in Steps 4-6): a `temp_id`, title, component, size, `depends_on`, `files_likely_touched`, Description, Technical Notes, Out of Scope, Test Scenarios, Acceptance Criteria. Component is `frontend` or `backend`, size label:
- `size:S` — < 2 files, < 1 hour
- `size:M` — 3-5 files, 1-3 hours
- `size:L` — 5+ files, 3+ hours (consider splitting into multiple stories instead of shipping as one L issue)

Identify inter-story dependencies explicitly (e.g. "story B needs story A's API contract") — these become `depends_on` entries in the metadata block.

### QA Engineer
Mission: prevent defects, ensure quality. Decision style: detail-oriented, evidence-based, quality-first without unnecessarily blocking delivery.
Produce: augment Test Scenarios on critical-path stories with edge cases and error states; add dedicated cross-cutting QA issues (e.g. "E2E test: rider requests + driver accepts trip") labeled `persona:qa`, `type:feature` or `type:chore`, using the same full mini-spec template.

### DevOps Engineer
Mission: reliable, secure, automated delivery pipelines. Decision style: automation-first, operational excellence.
Produce: infra/CI-CD backlog issues (repo CI pipeline, environments, deployment target, monitoring/observability) labeled `persona:devops`, `type:infra`, same template. Place these in the first phase/milestone so delivery infra lands early and other stories can depend on it (e.g. a story needing CI to verify its AC lists the CI issue as `depends_on`).

**Coverage rule:** no fixed issue-count cap. Aim for genuinely full coverage of the epics generated in the PO step. If something is deliberately left out for scope reasons, it must appear in the PRD's Non-goals — say so in the final summary rather than silently dropping it.

---

## Step 2: Self-critique pass (production-ready gate)

Still nothing written to GitHub. Before Gate 1, run **one** self-critique pass and fix what it finds in place. This is what separates "a pile of tickets" from what a real software house would actually ship as a backlog.

**1. Falsifiability.** Scan every PRD success criterion and every issue's Acceptance Criteria + Definition of Done. Flag anything that reads as a vibe, not a test: "works", "good", "ready", "correct", "properly", "handles X well", "is fast", "is secure". Rewrite each flagged line as a yes/no predicate (e.g. "search is fast" → "search returns results in < 300ms for a 10k-row table").

**2. No orphan scope.** Every epic must still trace to a PRD line (re-check the pointers added in the PO step). Every story must trace to an epic. Anything that doesn't → cut it or fix the trace, don't leave it dangling.

**3. Coverage completeness (the "real software house" bar).** For every epic, confirm it has: at least one backend or frontend story (whichever applies), at least one QA test-scenario or dedicated QA issue on its critical path, and — if it introduces new infra/deploy surface — a DevOps issue covering it. An epic with stories but zero QA coverage, or an infra-touching epic with no DevOps issue, is incomplete. Fix it now, not in a later session. Additionally: every FE story must cite a real `DESIGN_SPEC.md` section in its Technical Notes, every BE story must cite a real `TECHNICAL_BLUEPRINT.md` section — a story citing nothing, or citing something that doesn't exist in either doc, means the doc is incomplete or the story is guessing. Fix the doc, not the story.

**4. Dependency graph sanity.** Build the `depends_on` graph across all draft issues (using draft placeholder IDs). Check for cycles (A depends on B depends on A) and dangling references (depends_on pointing at nothing). A cycle means the stories are actually one story, or the split is wrong — resolve before creating anything.

**Output before proceeding:**
```
Self-critique: {clean | N findings}
  - {finding + the in-place fix applied}
  ...
```
If clean, say so and move on — don't manufacture findings for theater. If there are findings, apply the fixes to the in-context draft, then re-run this check once. Do not proceed to Gate 1 with unresolved findings.

---

## Gate 1: Plan review (human checkpoint — nothing has touched GitHub yet)

This is the cheap moment to correct course. Print a scannable summary:

```
Vision: {CEO one-liner}
Epics ({count}, all in scope for production — no MVP cut):
  1. {epic name} — phase {N}
  ...
Phases/Milestones: {names}
Estimated issues: ~{count} ({FE}/{BE}/{arch}/{qa}/{devops})
Self-critique: {clean | N findings fixed}
Key assumptions from the interview: {list}
```

Then `AskUserQuestion`, header "Proceed?":
- **Create repo + write full backlog to GitHub (Recommended)** — proceeds to Step 3
- **Adjust scope** — which epic/phase to change; apply the edit to the in-context draft, re-run Step 2, re-show this gate
- **Abort** — stop here, nothing written

Do not proceed past this gate without an explicit "Create repo + write full backlog" answer.

---

## Step 3: Repo creation + docs

Check for a resume-in-progress first — if a prior run failed partway (network blip, rate limit), re-running should pick up where it left off, not duplicate the repo:

```bash
gh repo view {owner}/{slug} 2>/dev/null && echo EXISTS || echo MISSING
```

If MISSING:
```bash
gh repo create {owner}/{slug} --private --add-readme --clone
cd {slug}
```
If EXISTS, `gh repo clone {owner}/{slug} && cd {slug}` instead (skip creation) — you're now inside the repo either way, which is where the backlog script (Steps 4-6) runs from.

Write the docs:
- `PRD.md` from the CEO+PO joint output (problem, audience, in-scope, non-goals, success criteria, constraints).
- `README.md`: CEO vision section (vision, users, success metrics, competitive angle) + links to `PRD.md`, `ARCHITECTURE.md`, `DESIGN_SPEC.md`, `TECHNICAL_BLUEPRINT.md`, and the roadmap/project board (fill in the project board URL after Steps 4-6 return it).
- `ARCHITECTURE.md` from the Architect persona's output.
- `DESIGN_SPEC.md` from the Senior Frontend Developer persona's output (design tokens, component inventory, screen layouts, core flows, accessibility notes).
- `TECHNICAL_BLUEPRINT.md` from the Senior Backend Developer + Architect joint output (API contracts, data entities, service call sequences, error handling, auth flow, non-functional targets).
- `CLAUDE.md` from the Architect persona's binary invariants — plain `NEVER [X]` / `ALWAYS [Y]` bullet list, no prose padding. This is what `/1_build_product_1` reads first every session, so keep it short and testable.

```bash
git add README.md PRD.md ARCHITECTURE.md DESIGN_SPEC.md TECHNICAL_BLUEPRINT.md CLAUDE.md
git commit -m "Initial product scope: PRD, vision, architecture, design spec, technical blueprint, invariants, roadmap"
git push
```

---

## Steps 4-6: Labels, milestones, project board, and backlog issues — via script, not hand-written gh calls

`scripts/create_backlog.py` (in this skill's directory) does the mechanical GitHub setup: labels, milestones, project board + Status field, and every issue as a full mini-spec, topologically sorted so `depends_on` resolves to real issue numbers, rate-limit backoff built in, resumable if interrupted. This exists because hand-writing ~10 `gh` calls per issue is exactly where the quoting and rate-limit bugs get made — the script gets those right once instead of every run.

**Serialize the self-critiqued draft** (all epics' stories, plus the architecture/QA/DevOps issues) into a single JSON file matching the schema documented at the top of `scripts/create_backlog.py` — one object per issue with `temp_id`, `title`, `component`, `size`, `depends_on` (list of *other issues'* `temp_id`s, not numbers — the script resolves those), `files_likely_touched`, `milestone`, `description`, `technical_notes`, `out_of_scope`, `test_scenarios`, `acceptance_criteria`. Include the TPM's phases as the `milestones` array and `{"repo": "{owner}/{slug}", "product_name": "{Product Name}"}` at the top level. Write it with the `Write` tool to `/tmp/backlog.json` — this is structured data, not a shell string, so none of Step 3's quoting hazards apply here.

Then run it from inside the repo:

```bash
python3 ~/.claude/skills/1_build_product_0/scripts/create_backlog.py /tmp/backlog.json
```

It prints a JSON summary (counts by component/size, dependency chain count, the `temp_id` → real issue number map, milestone numbers, project URL) — use that directly for Step 7 and Gate 2's numbers instead of recounting by hand.

**If the run gets interrupted** (rate limit exhausted retries, network drop, session ends mid-way): the script writes `.backlog_state.json` in the repo as it goes and is safe to re-run — it skips anything already created (by cached temp_id first, by exact title match as a fallback) and resumes from there. If a single invocation can't finish in one sitting for a very large backlog, print a ready-to-paste `/loop` line and stop rather than pushing through indefinitely:

```
/loop "Resume backlog creation for {owner}/{slug}: cd into the repo and re-run 'python3 ~/.claude/skills/1_build_product_0/scripts/create_backlog.py /tmp/backlog.json' — it's resumable via .backlog_state.json and skips anything already created. Keep re-running (it self-paces its own rate-limit backoff) until it completes without error and prints the final JSON summary. Report the summary and stop — do not proceed to Gate 2 or dispatch /goal, that needs a live human."
```

The `needs-human-decision` label the script creates isn't used by this skill directly — `/1_build_product_1` applies it when autonomous execution hits an unresolvable `CLAUDE.md` conflict.

---

## Gate 2: Backlog review (human checkpoint, before autonomous execution)

Print the completion summary (Step 7) plus:

```
Ready for autonomous execution: {issue count} issues across {milestone count} milestones.
```

Then `AskUserQuestion`, header "Start execution?":
- **Start autonomous execution (Recommended)** — print the `/goal` handoff below
- **Review issues first** — stop here, tell the user how to browse the backlog (`gh issue list --repo {owner}/{slug}`, project board URL); they re-invoke this gate later by running `/1_build_product_1` manually or asking to resume
- **Not yet** — stop, no handoff printed

On "Start autonomous execution," print a ready-to-paste `/goal` line (per this session's `supergoal`-plugin convention: slash commands only fire from user input, so this is a one-paste handoff, not an auto-dispatch):

```
/goal "Working in {owner}/{slug}, repeatedly run /1_build_product_1 in autonomous mode: auto-pick the next unblocked issue, self-review the plan against CLAUDE.md invariants and auto-proceed if consistent (if an invariant conflict is found, do not amend unilaterally — label the issue needs-human-decision, comment the proposed amendment, skip it, move on), implement, run the repo's real quality gates, empirically verify every Acceptance Criteria checkbox, ship via a PR referencing the issue (never merge). Read CLAUDE.md/PRD.md/ARCHITECTURE.md once at the start, not per issue. Repeat until gh issue list --repo {owner}/{slug} --state open returns only needs-human-decision-labeled issues, or none. Then run a final audit: re-run quality gates repo-wide, spot-check a sample of closed issues' Acceptance Criteria against their merged/open PRs, confirm milestone completion percentages via gh api. Print BUILD_PRODUCT_RUN_COMPLETE with shipped-PR count, milestone status, and any needs-human-decision issues. Done when BUILD_PRODUCT_RUN_COMPLETE appears with zero open issues that aren't needs-human-decision."
```

Follow it with exactly this instruction: **Paste the `/goal` line above to start autonomous execution.** From there it runs unsupervised — one issue at a time, real quality gates, real verification, real PRs — until the whole backlog is done or every remaining issue needs a human call.

---

## Step 7: Summary

Report to the user:

```
Repo:      https://github.com/{owner}/{slug}
Self-critique: {clean | N findings fixed}
PRD:       PRD.md — {N} non-goals, {N} success criteria
Design:    DESIGN_SPEC.md — {N} components, {N} screens
Blueprint: TECHNICAL_BLUEPRINT.md — {N} endpoints, {N} data entities
Invariants: CLAUDE.md — {count} binary rules
Project:   {project board URL}
Milestones: {count} — {names}
Issues:     {total count} ({count} frontend, {count} backend, {count} architecture, {count} qa, {count} devops) — sized {S count}/{M count}/{L count}
Dependency chains: {count} issues with depends_on set
Deliberately out of scope: {list from PRD non-goals, or "none"}
```

Do not scaffold application code. This skill only produces the repo shell + PRD + architecture + design spec + technical blueprint + roadmap + full-spec backlog, plus the Gate 2 handoff to autonomous execution.
