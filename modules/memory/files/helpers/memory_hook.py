#!/usr/bin/env python3
"""UserPromptSubmit hook — hybrid search (semantic + keyword), project + global."""
import json, signal, sys
sys.path.insert(0, str(__import__("pathlib").Path(__file__).parent))
from memory import multi_search

def main():
    query = " ".join(sys.argv[1:]).strip()
    if not query:
        return

    # Hook timeout is 5s; a cold Ollama embed can exceed it. Past 3s, drop to keyword-only (~ms).
    def _deadline(*_):
        raise TimeoutError
    signal.signal(signal.SIGALRM, _deadline)
    signal.alarm(3)
    try:
        buckets = multi_search(query, limit=5, mode="hybrid")
    except TimeoutError:
        buckets = multi_search(query, limit=5, mode="keyword")
    finally:
        signal.alarm(0)
    proj    = buckets["project"]
    glob    = buckets["global"]
    if not proj and not glob:
        return

    lines = ["## Memory: relevant context"]
    for r in proj:
        lines.append(f"↳ [{r['type']}] {r['chunk']}")
    for r in glob:
        lines.append(f"◦ [{r['type']}] {r['chunk']}")

    print(json.dumps({
        "hookSpecificOutput": {
            "hookEventName": "UserPromptSubmit",
            "additionalContext": "\n".join(lines),
        }
    }))

if __name__ == "__main__":
    main()
