#!/bin/bash -p
# with-secret - run ONE command with Bitwarden secrets in its environment, and nowhere else.
#
#   with-secret VAR=bw://<item name or id>[#field] [VAR=bw://... ...] -- <command> [args]
#   with-secret NPM_TOKEN=bw://npm-registry -- yarn publish
#   with-secret DB_USER='bw://prod db#username' -- ./migrate.sh
#
# field is password (default), username, totp, notes or uri. Needs an unlocked vault: BW_SESSION must be
# set in the environment (export BW_SESSION=$(bw unlock --raw) in your own terminal).
# Each value is read with `bw get`, held in a shell variable (never an argument, a log or a file) and
# exported to the one command. The vault session key is removed from that command's environment.
# Unlike `op run`, bw does not hide the value if the command prints it, so never run a command that does.
# `bw://name` finds an item by name and fails if several match: use the item id for anything important.
# A name that contains # needs an explicit field: bw://C#key#password.
# -p: ignore SHELLOPTS, BASHOPTS, BASH_ENV and exported functions from the caller, which could otherwise
# trace or hook this script and print the secret. set +x covers a trace switched on some other way.
set -u +x
die() { echo "with-secret: $*" >&2; exit 2; }

pairs=()
while [ $# -gt 0 ]; do
  case "$1" in
    --) shift; break ;;
    *=*) pairs+=("$1"); shift ;;
    *) die "expected VAR=bw://<item>[#field] before --, got '$1'" ;;
  esac
done
[ "${#pairs[@]}" -gt 0 ] && [ $# -gt 0 ] || die "Usage: with-secret VAR=bw://<item>[#field] [...] -- <command> [args]"
command -v bw >/dev/null || die "the Bitwarden CLI is not installed (brew install bitwarden-cli)"
[ -n "${BW_SESSION:-}" ] || die "the vault is locked: in your own terminal run: export BW_SESSION=\$(bw unlock --raw), then start claude from it"

# Resolve everything first, so a failure on the second secret runs nothing.
vars=() vals=()
for p in "${pairs[@]}"; do
  var=${p%%=*} ref=${p#*=}
  case "$var" in ''|[0-9]*|*[!A-Za-z0-9_]*) die "'$var' is not a valid variable name" ;; esac
  # Variables that change how a shell, runtime or bw itself behaves could turn a secret into code.
  case "$var" in PATH|IFS|ENV|BASH_ENV|PS4|PROMPT_COMMAND|SHELLOPTS|BASHOPTS|NODE_OPTIONS|PYTHONSTARTUP|PYTHONPATH|LD_*|DYLD_*|GIT_*|*_COMMAND|*ASKPASS|PAGER|*_PAGER|EDITOR|VISUAL|BROWSER|PERL5OPT|RUBYOPT|JAVA_TOOL_OPTIONS|_JAVA_OPTIONS|HOME|ZDOTDIR|SHELL|BW_*|BITWARDENCLI_*) die "$var cannot hold a secret" ;; esac
  case "$ref" in bw://?*) ;; *) die "$var must be a secret reference like bw://<item name or id>[#field]" ;; esac
  item=${ref#bw://} field=password
  case "$item" in *'#'*) field=${item##*#}; item=${item%'#'*} ;; esac
  case "$field" in password|username|totp|notes|uri) ;; *) die "$var: field must be password, username, totp, notes or uri" ;; esac
  case "$item" in ''|-*) die "$var: bad item name" ;; esac
  val=$(env -u NODE_OPTIONS bw get "$field" "$item" --nointeraction) || die "could not read the secret for $var"
  [ -n "$val" ] || die "the secret for $var is empty"
  vars+=("$var") vals+=("$val")
done
unset BW_SESSION
for i in "${!vars[@]}"; do export "${vars[$i]}=${vals[$i]}"; done
unset p var ref item field val vals vars i pairs
exec "$@"
