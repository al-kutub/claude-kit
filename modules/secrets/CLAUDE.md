## Secrets (installed)

Never read a secret yourself: no `bw get`, `bw list`, `bw export`, `bw unlock` or `bw login`, and never put a secret or the `BW_SESSION` key in a command line, file or reply. When a command needs one, run it through the helper, which gives the secret to that one command's environment only:

`with-secret VAR=bw://<item name or id>[#field] -- <command>` (for example `with-secret NPM_TOKEN=bw://npm-registry -- yarn publish`; field is password by default, or username, totp, notes, uri)

If it says the vault is locked, ask the user to run `export BW_SESSION=$(bw unlock --raw)` in their terminal and restart claude from it. Do not run `env`, `printenv` or `echo` through the helper: Bitwarden does not mask output.

The `BW_SESSION` key in your environment opens the whole vault: never print, echo or pass it. Prefer an item id over a name for anything important.
