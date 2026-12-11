#!/usr/bin/env bash
# with-secret - run ONE command with 1Password secrets in its environment, and nowhere else.
#
#   with-secret VAR=op://<vault>/<item>/<field> [VAR=op://... ...] -- <command> [args]
#   with-secret NPM_TOKEN=op://Private/npm/credential -- yarn publish
#
# Only the op:// reference (not a secret) is set here. `op run` resolves it and runs the command, so the
# value exists only in that command's environment, and 1Password hides it if the command prints it.
# It is never in an argument, a log or a file. Masking stays on: --no-masking is never passed.
set -u
die() { echo "with-secret: $*" >&2; exit 2; }

pairs=()
while [ $# -gt 0 ]; do
  case "$1" in
    --) shift; break ;;
    *=*) pairs+=("$1"); shift ;;
    *) die "expected VAR=op://<vault>/<item>/<field> before --, got '$1'" ;;
  esac
done
[ "${#pairs[@]}" -gt 0 ] && [ $# -gt 0 ] || die "Usage: with-secret VAR=op://<vault>/<item>/<field> [...] -- <command> [args]"
command -v op >/dev/null || die "the 1Password CLI is not installed (brew install 1password-cli)"

for p in "${pairs[@]}"; do
  var=${p%%=*} ref=${p#*=}
  case "$var" in ''|[0-9]*|*[!A-Za-z0-9_]*) die "'$var' is not a valid variable name" ;; esac
  # Variables that change how a shell, runtime or op itself behaves could turn a secret into code.
  case "$var" in PATH|IFS|ENV|BASH_ENV|PS4|PROMPT_COMMAND|SHELLOPTS|BASHOPTS|NODE_OPTIONS|PYTHONSTARTUP|PYTHONPATH|LD_*|DYLD_*|OP_*) die "$var cannot hold a secret" ;; esac
  case "$ref" in op://?*/?*/?*) ;; *) die "$var must be a secret reference like op://<vault>/<item>/<field>" ;; esac
  export "$var=$ref"
done
unset p var ref
exec op run -- "$@"
