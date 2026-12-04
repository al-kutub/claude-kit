## Enforcer hooks (installed)

- Raw commands that have an installed wrapper are denied with the wrapper to use instead.
- `git commit` / `git push` on main or master are denied: branch first.
- Commit messages and PR bodies with Claude attribution are denied.
- Spawning an Opus subagent, or a 4th+ subagent in a session, asks first.
