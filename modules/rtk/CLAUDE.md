## rtk (installed)

Prefix every Bash command with `rtk` (e.g. `rtk git status`, `rtk ls`); rtk filters output to save tokens. `rtk proxy <cmd>` runs a command raw (debugging only). `rtk gain` shows savings.

| Raw | Wrapper |
|---|---|
| `git log` | `git-log` (`--oneline` default, capped 100 lines) |
| `git diff` | `git-diff` (prepends `--stat`, truncates at 300 lines) |
| `find . -type f` | `find-files` (skips `.git/node_modules/dist/bin/obj`) |
| `env` / `printenv` | `env-safe` (masks secrets) |
