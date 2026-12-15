# claude-kit

A curated Claude Code setup for macOS: working habits in `CLAUDE.md`, a rate-limit statusline, the caveman + ponytail plugins, guard hooks, token-saving command wrappers, and opt-in memory, search and web tools. One command installs it, your current config is backed up first, and one command undoes it.

```bash
curl -fsSL https://raw.githubusercontent.com/al-kutub/claude-kit/main/install.sh | bash
```

Read the script before you pipe it to bash. In a terminal it first shows a checklist: `[*]` marks what will be installed, including any missing software your selection needs (Homebrew itself, jq, Node, Ollama, Docker Desktop, and so on). Move with the up/down arrows, press Space or Enter to tick or untick a row, then choose Continue (without a terminal you type row numbers instead). Next it lists the exact planned changes and asks "Apply these changes?" (Enter = yes). Say no and nothing is written to `~/.claude` (software ticked in the checklist is installed before that question and stays). Your files are backed up before anything changes. Re-running is safe: it only does what is still missing. Non-interactive (no prompts, no confirmation):

```bash
curl -fsSL https://raw.githubusercontent.com/al-kutub/claude-kit/main/install.sh | bash -s -- --yes --modules rtk,memory
```

| Flag | Effect |
|---|---|
| `--modules a,b` | Add modules (core and enforcers are on by default) |
| `--without a,b` | Leave modules out, e.g. `--without enforcers` |
| `--yes` | No menu or prompts; missing tools are reported, not installed |
| `--dry-run` | Print every change, write nothing |
| `--git-name N` `--git-email E` | Git identity for the github module, so nothing is asked |

## Modules

| Module | Default | What it adds | Needs |
|---|---|---|---|
| core | always | `CLAUDE.md` habits (TDD, risk tiers, action gate, git rules), statusline with 5h/7d usage bars, caveman + ponytail plugins, notify/lint/task hooks, skills (session handoff, scope interview, build-product, worktree merge, old-coder), `/ctx` | jq |
| enforcers | on | Denies raw commands that have an installed wrapper, commit/push on main, and Claude attribution in commits/PRs. Asks before Opus or a 4th+ subagent. Sets `includeCoAuthoredBy: false` | jq |
| rtk | off | [rtk](https://github.com/rtk-ai/rtk) output filter hook + `git-log`, `git-diff`, `find-files`, `env-safe` | rtk |
| pnpm | off | `pnpm-build/lint/test`, `npm-build/lint/test`, `tsc-check` wrappers | |
| dotnet | off | `dotnet-build/test/migration` wrappers | |
| memory | off | Local semantic memory (SQLite + Ollama): relevant notes injected per prompt, decisions extracted at turn end | ollama, python3 |
| semble | off | semble MCP code search | uv |
| wigolo | off | wigolo MCP web search/fetch | node |
| firecrawl-local | off | firecrawl MCP pointed at a self-hosted Firecrawl on `localhost:3002` ; the installer starts Docker and the stack, bound to localhost only, and it restarts with Docker | node, docker |
| chrome-devtools | off | chrome-devtools-mcp plugin | |
| plugins-extra | off | commit-commands, feature-dev, TypeScript + C# LSPs plugins | |
| dotfiles-autocommit | off | Auto-commits edits under `~/.claude` if it is a git repo (uses your git identity) | git |
| secrets | on | Installs the Bitwarden CLI (`bw`) and `with-secret VAR=bw://<item>[#field] -- <command>`: the secret reaches that one command's environment only, never in arguments or files. One-time setup: `bw login`, then in the terminal you start claude from, `export BW_SESSION=$(bw unlock --raw)`. With the enforcers module the hook also blocks raw `bw get` / `list` / `export` / `unlock`. A guard rail, not a sandbox: `BW_SESSION` in Claude's environment opens the whole vault (the hook blocks commands that mention it, but a script Claude writes could read it), Bitwarden does not mask a command that prints its environment, a long-running command's environment can be read with `ps eww`, and Claude can still edit the rules | bitwarden-cli |
| bws | off | Bitwarden Secrets Manager: downloads the pinned `bws` release into `~/.local/bin` (sha256 checked; Homebrew has no formula) and adds `with-bws-secret VAR=<secret-id> -- <command>`. Needs a machine-account token: `export BWS_ACCESS_TOKEN=...` in the terminal you start claude from, which also lets anything in that environment read every secret that account can see. The hook blocks raw `bws secret` / `run` / `project` and any mention of a `BWS_` variable (so the agent cannot point the helper at another server). Not masked if printed; a guard rail, not a sandbox | jq |
| github | on | Installs the GitHub CLI (`gh`) and sets your global git `user.name` and `user.email`. The installer asks for them up front, only for what git does not have yet (or pass `--git-name` and `--git-email`). It does not sign you in: run `gh auth login` afterwards. Uninstall leaves your git config alone. |

Missing tools: each gets its own row in the checklist. Untick one (or use `--yes`, which never installs software) and the modules needing it are skipped, with the reason.

## What changes on your machine

- `~/.claude-kit`: the kit itself (a git clone).
- `~/.claude/hooks`, `skills`, `commands`, `claude-kit-rules`: symlinks into the kit. A file already at a target path is moved to the backup.
- `~/.local/bin`: wrapper symlinks. Add `~/.local/bin` to your PATH if the summary asks you to.
- `~/.claude/settings.json`: **merged, never replaced**. Your values win. Kit hooks are added next to yours and deduplicated, so a re-run adds nothing twice. Your statusLine is kept if you have one.
- `~/.claude/CLAUDE.md`: generated (kit rules + installed module notes) and ends with `@CLAUDE.local.md`. Your previous `CLAUDE.md` moves to `CLAUDE.local.md`, which imports it, so nothing is lost. Put your own rules there: the installer never overwrites it.
- MCP servers are added at user scope via `claude mcp add` (stored in `~/.claude.json`, removed again by uninstall). Plugins and marketplaces the kit lists are installed via `claude plugin install`; uninstall disables them, the downloaded plugin cache under `~/.claude/plugins` stays. The memory module pulls two Ollama models, which also stay; if Ollama was stopped, it is started as a login service (`brew services stop ollama` to undo).
- firecrawl-local runs containers (`claude-kit-firecrawl`); uninstall stops and removes them and their volumes (starting Docker if needed), the downloaded images stay. If something Firecrawl already answers on port 3002, the kit uses it and starts nothing.
- Software installed from the checklist stays after uninstall. If the installer installs Homebrew, it adds its `shellenv` line to `~/.zprofile`.
- Not touched: history, projects, sessions, memory databases, credentials, `.env` files, model/effort/output-style settings.

## Update, backup, undo

- Update: re-run the one-liner. It pulls the kit, keeps your module choices, and makes a new backup only if something would change.
- Every run that changes something saves `~/.claude-backups/<timestamp>/` first and prints the path.
- Undo: `~/.claude-kit/uninstall.sh`. It restores every path the kit touched to its pre-install state. Kit-managed files you edited since installing are copied to `~/.claude-backups/<timestamp>-uninstall/` first. To drop one module: uninstall, then install without it.

## Suggested settings (not forced)

`/model`, effort level and output style are personal, so the kit leaves them alone. The habits in `CLAUDE.md` assume a strong model at high effort.

## Develop

```bash
docker build -t claude-kit-test -f tests/Dockerfile tests
docker run --rm -v "$PWD":/src:ro claude-kit-test          # scenarios, each in a throwaway HOME
docker run --rm -v "$PWD":/src:ro claude-kit-test mutate   # proves the tests catch regressions
ln -s ../../scripts/pre-commit .git/hooks/pre-commit        # gitleaks + personal-string check
```

The tests run in a container, so your real `~/.claude` is never touched. CI runs shellcheck, gitleaks over the full history, the personal-string check (private patterns come from the `LEAK_PATTERNS` secret) and the scenarios on `macos-latest`.

Module layout: `modules/<name>/` holds `module.conf` (about, default, deps, MCP), `settings.json` (fragment to merge), `CLAUDE.md` (snippet), `files/<dir>/*` (symlinked into `~/.claude/<dir>/`), and `bin/*.sh` (symlinked into `~/.local/bin`). Enforcer rules are data: `files/claude-kit-rules/<name>.rules`, one `binary<TAB>regex<TAB>message` per line, and a rule fires only when its wrapper is installed.

## License

MIT
