#!/usr/bin/env bash
# npm-build - pnpm-build for npm projects. Extra args: npm-build -- <args>
self=$(readlink "$0" || echo "$0")
exec bash "$(dirname "$self")/pnpm-build.sh" --npm "$@"
