#!/usr/bin/env bash
# local-llm-memory - semantic search over project memory via Ollama + SQLite FTS5.
# Usage: local-llm-memory "your query"
#        local-llm-memory --mode [hybrid|fts|semantic] "query"
#        local-llm-memory --project-only "query"   (skip global DB)
#
# Searches project DB first (independent limit), then global DB.
# Project results always appear before global results.
#
# Wraps: python3 ~/.claude/helpers/memory.py search --query "..." --mode hybrid

set -euo pipefail

MEMORY_PY="$HOME/.claude/helpers/memory.py"

if [[ ! -f "$MEMORY_PY" ]]; then
  echo "ERROR: $MEMORY_PY not found" >&2
  exit 1
fi

if [[ $# -eq 0 ]]; then
  echo "Usage: local-llm-memory \"your query\"" >&2
  echo "       local-llm-memory --mode [hybrid|fts|semantic] \"query\"" >&2
  echo "       local-llm-memory --project-only \"query\"" >&2
  exit 1
fi

MODE="hybrid"
PROJECT_ONLY=""

# Parse optional flags
while [[ "${1:-}" == --* ]]; do
  case "${1}" in
    --mode)
      MODE="${2:?'--mode requires an argument'}"
      shift 2
      ;;
    --project-only)
      PROJECT_ONLY="--project-only"
      shift
      ;;
    *)
      echo "Unknown flag: $1" >&2
      exit 1
      ;;
  esac
done

QUERY="$*"

if [[ -z "$QUERY" ]]; then
  echo "ERROR: query cannot be empty" >&2
  exit 1
fi

python3 "$MEMORY_PY" search --query "$QUERY" --mode "$MODE" $PROJECT_ONLY
