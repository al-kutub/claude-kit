#!/usr/bin/env bash
# npm-test - pnpm-test for npm projects. Extra args: npm-test -- <args>
self=$(readlink "$0" || echo "$0")
exec bash "$(dirname "$self")/pnpm-test.sh" --npm "$@"
