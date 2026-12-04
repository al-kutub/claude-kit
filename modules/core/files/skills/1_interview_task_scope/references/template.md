# Scope Document template

```markdown
# Scope: {Task Name}

Confidence: {NN}% (gaps: {dimension names, or "none"})

## Goal
{1-2 sentences: what this achieves and why it matters now.}

## Context
{Stack, existing code and data this builds on, prior art, Step 0 findings.}

## Users & Roles
| Role | What changes for them |
|---|---|
| {Role} | {Behavior} |

## Constraints
- {Existing pattern/component to reuse}
- {Hard technical, security, privacy, performance or compliance constraint}

## Tools
- {Modules, libraries, services, skills, commands to use}

## In Scope
- {Concrete capability}

## Out of Scope
- {Explicit cut: adjacent things NOT included}

## Behavior Detail
{Exact trigger -> exact result. Literal copy for anything user-facing.}

## Edge Cases
- {Edge case} -> {expected behavior}

## Definition of done
- [ ] {Testable, user-facing}

## Verification
- {Commands, tests, browser checks, prod checks, negative checks}

## Task list
Complete checkbox list the plan copies and execution ticks off. Group by phase; every box is one verifiable action. Include only phases that apply.
- [ ] Pre-flight: blocking open questions, worktree, issue, data/precondition checks, design gate (UI)
- [ ] Tests first: one box per behaviour, edge case and negative/tenant/permission case above
- [ ] Implementation: data/migration, domain logic, API, each reused component named
- [ ] Frontend (UI only): types, hooks with error toasts, screens, mobile + desktop, route rules, feature flag/ring, changelog
- [ ] Verification: each command/check from Verification, with evidence expected
- [ ] Wrap-up: memory write, scope doc update, deploy notes

## Stop when
- {Conditions to stop building and ask instead, or to declare finished}

## Assumptions
- {Defaults adopted when the user deferred; each is a revisit point}

## Open Questions
- {Every dimension below 100 must appear here with its named gap; mark blocking ones}
```

If final confidence is below threshold (user stopped early), say so on the Confidence line and list exactly what would reach it. Flag high-stakes areas (money, auth, PII, minors, deletion, migrations) in Constraints.
