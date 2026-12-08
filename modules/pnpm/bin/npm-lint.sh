#!/usr/bin/env bash
# npm-lint - pnpm-lint for npm projects. Extra args: npm-lint -- <args>
self=$(readlink "$0" || echo "$0")
exec bash "$(dirname "$self")/pnpm-lint.sh" --npm "$@"
