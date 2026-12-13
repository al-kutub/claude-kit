## Secrets Manager (installed)

Never read a Secrets Manager secret yourself: no `bws secret get/list`, `bws run`, `bws project`, and never put a secret or the `BWS_ACCESS_TOKEN` in a command line, file or reply. When a command needs one, run it through the helper, which gives the secret to that one command's environment only:

`with-bws-secret VAR=<secret-id> -- <command>` (for example `with-bws-secret API_KEY=3f2a9c1e-0000-4000-8000-000000000000 -- ./deploy.sh`)

If it says the token is not set, ask the user to export a machine-account `BWS_ACCESS_TOKEN` in their terminal and restart claude from it. Do not run `env`, `printenv` or `echo` through the helper: bws does not mask output. The token in your environment can read every secret that machine account may see: never print it.
