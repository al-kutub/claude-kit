## Secrets (installed)

Never read a secret yourself: no `op read`, `op item get`, `op inject` or `op run`, and never put a secret in a command line, file or reply. When a command needs one, run it through the helper, which gives the secret to that one command's environment only:

`with-secret VAR=op://<vault>/<item>/<field> -- <command>` (for example `with-secret NPM_TOKEN=op://Private/npm/credential -- yarn publish`)

If it fails to sign in, ask the user to unlock 1Password (Touch ID prompt in the app). Do not run `env`, `printenv` or `echo` through it.
