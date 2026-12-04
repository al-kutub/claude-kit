#!/usr/bin/env python3
"""Background worker: extract memorable decisions from turn transcript → memory.db."""
import json, os, re, subprocess, sys
sys.path.insert(0, str(__import__("pathlib").Path(__file__).parent))
from memory import open_db, write_entry, resolve_db, TYPES

def last_turns_text(transcript_path: str, n_turns: int = 6) -> str:
    """Last n_turns of user+assistant text, interleaved in order, role-tagged."""
    messages = []
    try:
        with open(transcript_path) as f:
            for line in f:
                line = line.strip()
                if not line:
                    continue
                try:
                    obj = json.loads(line)
                    role = obj.get("type")
                    if role not in ("user", "assistant"):
                        continue
                    for block in obj.get("message", {}).get("content", []):
                        if isinstance(block, dict) and block.get("type") == "text":
                            messages.append((role, block["text"]))
                        elif isinstance(block, str):
                            messages.append((role, block))
                except Exception:
                    pass
    except Exception:
        pass
    tail = messages[-n_turns:]
    return "\n---\n".join(f"[{role}] {text}" for role, text in tail)[:4000]

def extract_via_haiku(content: str) -> list:
    prompt = f"""Extract memory entries from this Claude Code conversation excerpt (user + assistant turns, role-tagged).

<turn>
{content}
</turn>

Return ONLY non-obvious things worth remembering across future sessions:
- arch_decision: tech/design choices made
- decision_rationale: WHY a choice was made ("we used X because Y")
- bug_fix: bugs found and how fixed
- coding_style: patterns established
- naming_convention: names/conventions decided
- feedback: how the user wants Claude to work — corrections ("no, don't do X, do Y") or
  confirmations ("yes exactly", "that worked, keep doing that") found in the USER's turns.
  Write feedback entries as: the rule/preference, then a "Why:" clause if the user gave a reason.

Skip: obvious things, file listings, code output, generic statements, pleasantries.
Return JSON array, [] if nothing worth saving:
[{{"type": "...", "text": "one sentence, or rule + Why: for feedback"}}]"""

    try:
        result = subprocess.run(
            ["claude", "-p", prompt, "--model", "haiku"],
            capture_output=True, text=True, timeout=30
        )
        text = result.stdout.strip()
        match = re.search(r'\[.*\]', text, re.DOTALL)
        return json.loads(match.group(0)) if match else []
    except Exception:
        return []

def main():
    transcript = sys.argv[1] if len(sys.argv) > 1 else ""
    if not transcript or not os.path.exists(transcript):
        return

    content = last_turns_text(transcript)
    if not content.strip():
        return

    items = extract_via_haiku(content)
    if not items:
        return

    db = resolve_db()
    conn = open_db(db)
    for item in items:
        t    = item.get("type", "arch_decision")
        text = item.get("text", "").strip()
        if t not in TYPES:
            t = "arch_decision"
        if text:
            saved = write_entry(conn, text, t, with_embed=True)
            status = "saved" if saved else "dup-skip"
            print(f"{status} [{t}] {text[:60]}", flush=True)
    conn.close()

if __name__ == "__main__":
    main()
