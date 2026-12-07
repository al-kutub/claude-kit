#!/usr/bin/env bash
# Start Ollama if needed and pull the two memory models. Safe to re-run. --check: exit 0 if nothing to do.
set -u
MODELS="nomic-embed-text ExpedientFalcon/qwen3-reranker:0.6b-q4_k_m"
have() { ollama show "$1" >/dev/null 2>&1; }

if [ "${1:-}" = --check ]; then
  for m in $MODELS; do have "$m" || exit 1; done
  exit 0
fi

if ! ollama list >/dev/null 2>&1; then
  echo "Starting Ollama..."
  { brew list --formula ollama >/dev/null 2>&1 && brew services start ollama >/dev/null 2>&1 &&
    echo "Ollama now starts at login (undo: brew services stop ollama)."; } ||
    open -a Ollama >/dev/null 2>&1 ||
    { nohup ollama serve >/dev/null 2>&1 & }
  i=0
  until ollama list >/dev/null 2>&1; do
    i=$((i + 1))
    [ "$i" -ge "${OLLAMA_WAIT:-30}" ] && { echo "error: Ollama did not start. Run 'ollama serve', then re-run." >&2; exit 1; }
    sleep 1
  done
fi

for m in $MODELS; do
  have "$m" || ollama pull "$m" || exit 1
done
