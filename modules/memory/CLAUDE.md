## Local memory (installed)

- Before a task: `local-llm-memory "<task description>"` pulls relevant decisions and history. Score >= 0.6: treat as the answer.
- After a task, write non-obvious findings (decisions, bug root causes, gotchas, user corrections):
  `python3 ~/.claude/helpers/memory.py write --type <type> --text "<finding>"`
  Types: `arch_decision`, `bug_fix`, `coding_style`, `decision_rationale`, `feedback`, `reference`, `project`, and others listed by `memory.py --help`.
- `feedback` (user corrections or confirmed approaches) is the highest-value type: write it immediately.
