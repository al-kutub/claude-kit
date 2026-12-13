#!/bin/bash -p
# with-bws-secret - run ONE command with Bitwarden Secrets Manager secrets in its environment, and nowhere else.
#
#   with-bws-secret VAR=<secret-id> [VAR=<secret-id> ...] -- <command> [args]
#   with-bws-secret API_KEY=3f2a9c1e-0000-4000-8000-000000000000 -- ./deploy.sh
#
# Needs BWS_ACCESS_TOKEN (a machine-account token) in the environment: export it in your own terminal
# before starting claude. Each value is read with `bws secret get`, held in a shell variable (never an
# argument, a log or a file) and exported to the one command. The token is removed from its environment.
# bws does not hide the value if the command prints it, so never run a command that does.
# -p: ignore SHELLOPTS, BASHOPTS, BASH_ENV and exported functions from the caller, which could otherwise
# trace or hook this script and print the secret. set +x covers a trace switched on some other way.
set -u +x
die() { echo "with-bws-secret: $*" >&2; exit 2; }

pairs=()
while [ $# -gt 0 ]; do
  case "$1" in
    --) shift; break ;;
    *=*) pairs+=("$1"); shift ;;
    *) die "expected VAR=<secret-id> before --, got '$1'" ;;
  esac
done
[ "${#pairs[@]}" -gt 0 ] && [ $# -gt 0 ] || die "Usage: with-bws-secret VAR=<secret-id> [...] -- <command> [args]"
command -v bws >/dev/null || die "bws is not installed (enable the bws module in claude-kit)"
command -v jq >/dev/null || die "jq is not installed (brew install jq)"
[ -n "${BWS_ACCESS_TOKEN:-}" ] || die "BWS_ACCESS_TOKEN is not set: in your own terminal export a machine-account token, then start claude from it"

# Resolve everything first, so a failure on the second secret runs nothing.
vars=() vals=()
for p in "${pairs[@]}"; do
  var=${p%%=*} id=${p#*=}
  case "$var" in ''|[0-9]*|*[!A-Za-z0-9_]*) die "'$var' is not a valid variable name" ;; esac
  # Variables that change how a shell, runtime or bws itself behaves could turn a secret into code.
  case "$var" in PATH|IFS|ENV|BASH_ENV|PS4|PROMPT_COMMAND|SHELLOPTS|BASHOPTS|NODE_OPTIONS|PYTHONSTARTUP|PYTHONPATH|LD_*|DYLD_*|GIT_*|*_COMMAND|*ASKPASS|PAGER|*_PAGER|EDITOR|VISUAL|BROWSER|PERL5OPT|RUBYOPT|JAVA_TOOL_OPTIONS|_JAVA_OPTIONS|HOME|ZDOTDIR|SHELL|BW_*|BWS_*|BITWARDENCLI_*) die "$var cannot hold a secret" ;; esac
  case "$id" in
    ????????-????-????-????-????????????) case "$id" in *[!0-9a-fA-F-]*) die "$var must be a secret id (a UUID)" ;; esac ;;
    *) die "$var must be a secret id (a UUID like 3f2a9c1e-0000-4000-8000-000000000000)" ;;
  esac
  raw=$(bws secret get "$id" --output json) || die "could not read the secret for $var"
  val=$(printf '%s' "$raw" | jq -er .value) || die "the secret for $var has no value"
  [ -n "$val" ] || die "the secret for $var is empty"
  vars+=("$var") vals+=("$val")
done
unset BWS_ACCESS_TOKEN
for i in "${!vars[@]}"; do export "${vars[$i]}=${vals[$i]}"; done
unset p var id raw val vals vars i pairs
exec "$@"
